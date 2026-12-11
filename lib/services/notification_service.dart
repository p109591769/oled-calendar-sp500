import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show Color;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../models/calendar_models.dart';
import '../models/stock_models.dart';

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  static const int dailyStockAlertId = 900001;
  static const int constituentChangeNotifId = 900010;
  static const String _tagChannelId = 'tag_reminders';
  static const String _stockChannelId = 'sp500_top_gainer';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;

    try {
      tz_data.initializeTimeZones();
      _configureLocalTimeZone();

      const androidSettings =
          AndroidInitializationSettings('@mipmap/ic_launcher');
      const initSettings = InitializationSettings(android: androidSettings);
      await _plugin.initialize(settings: initSettings);

      final androidImpl = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (androidImpl != null) {
        await androidImpl.requestNotificationsPermission();
        await androidImpl.requestExactAlarmsPermission();
      }

      _initialized = true;
    } catch (_) {
      // Ignore in unsupported / headless test environments
    }
  }

  void _configureLocalTimeZone() {
    final now = DateTime.now();
    final offset = now.timeZoneOffset;

    if (offset == const Duration(hours: 8)) {
      tz.setLocalLocation(tz.getLocation('Asia/Taipei'));
      return;
    }

    for (final entry in tz.timeZoneDatabase.locations.entries) {
      if (entry.value.currentTimeZone.offset == offset) {
        tz.setLocalLocation(entry.value);
        return;
      }
    }
    tz.setLocalLocation(tz.UTC);
  }

  Future<void> scheduleTagReminder(DayTagEntry entry) async {
    if (kIsWeb) return;
    await init();
    if (!_initialized) return;
    await _plugin.cancel(id: entry.notificationId);

    if (!entry.reminderEnabled || entry.reminderAt == null) return;
    final target = entry.reminderAt!;
    if (target.isBefore(DateTime.now())) return;

    final scheduledDate = tz.TZDateTime.from(target, tz.local);
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        _tagChannelId,
        '標籤排班提醒',
        channelDescription: '月曆標籤與排班本地提醒通知',
        importance: Importance.max,
        priority: Priority.high,
        color: Color(entry.colorValue),
      ),
    );

    final colorDot = _colorCircleFor(entry.colorValue);
    final title = '$colorDot ${entry.title}';
    final trimmedNote = entry.note.trim();
    final String? body = trimmedNote.isNotEmpty ? trimmedNote : null;

    try {
      await _plugin.zonedSchedule(
        id: entry.notificationId,
        title: title,
        body: body,
        scheduledDate: scheduledDate,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      );
    } catch (_) {
      await _plugin.zonedSchedule(
        id: entry.notificationId,
        title: title,
        body: body,
        scheduledDate: scheduledDate,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }

  Future<void> cancelNotification(int id) async {
    if (kIsWeb) return;
    await init();
    if (!_initialized) return;
    await _plugin.cancel(id: id);
  }

  Future<void> scheduleDailyTopGainerAlert(
    StockAlertConfig config,
    Sp500Snapshot? snapshot,
  ) async {
    if (kIsWeb) return;
    await init();
    if (!_initialized) return;

    // Cancel all previous stock alert slots (base + 12 monthly slots)
    await _plugin.cancel(id: dailyStockAlertId);
    for (int m = 1; m <= 12; m++) {
      await _plugin.cancel(id: dailyStockAlertId + 100 + m);
    }

    if (!config.enabled) return;

    final leader = snapshot?.topGainerFor(config.period);
    final title = '🏆 S&P 500 ${config.period.label}漲幅最高';
    final body = leader == null
        ? '請開啟 App 更新最新 S&P 500 報價資料'
        : _formatLeaderBody(leader, config.period);

    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        _stockChannelId,
        'S&P 500 漲幅冠軍提醒',
        channelDescription: '依排程提醒指定區間漲幅最高的 S&P 500 成分股',
        importance: Importance.high,
        priority: Priority.high,
      ),
    );

    final now = tz.TZDateTime.now(tz.local);

    Future<void> scheduleOne({
      required int id,
      required tz.TZDateTime when,
      required DateTimeComponents match,
    }) async {
      try {
        await _plugin.zonedSchedule(
          id: id,
          title: title,
          body: body,
          scheduledDate: when,
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          matchDateTimeComponents: match,
        );
      } catch (_) {
        await _plugin.zonedSchedule(
          id: id,
          title: title,
          body: body,
          scheduledDate: when,
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          matchDateTimeComponents: match,
        );
      }
    }

    switch (config.mode) {
      case StockAlertMode.off:
        return;
      case StockAlertMode.daily:
        var scheduled = tz.TZDateTime(
          tz.local,
          now.year,
          now.month,
          now.day,
          config.hour,
          config.minute,
        );
        if (!scheduled.isAfter(now)) {
          scheduled = scheduled.add(const Duration(days: 1));
        }
        await scheduleOne(
          id: dailyStockAlertId,
          when: scheduled,
          match: DateTimeComponents.time,
        );
        break;
      case StockAlertMode.monthly:
        var scheduled = tz.TZDateTime(
          tz.local,
          now.year,
          now.month,
          config.dayOfMonth,
          config.hour,
          config.minute,
        );
        if (!scheduled.isAfter(now)) {
          scheduled = tz.TZDateTime(
            tz.local,
            now.year,
            now.month + 1,
            config.dayOfMonth,
            config.hour,
            config.minute,
          );
        }
        await scheduleOne(
          id: dailyStockAlertId,
          when: scheduled,
          match: DateTimeComponents.dayOfMonthAndTime,
        );
        break;
      case StockAlertMode.customMonths:
        for (final m in config.months) {
          var scheduled = tz.TZDateTime(
            tz.local,
            now.year,
            m,
            config.dayOfMonth,
            config.hour,
            config.minute,
          );
          if (!scheduled.isAfter(now)) {
            scheduled = tz.TZDateTime(
              tz.local,
              now.year + 1,
              m,
              config.dayOfMonth,
              config.hour,
              config.minute,
            );
          }
          await scheduleOne(
            id: dailyStockAlertId + 100 + m,
            when: scheduled,
            match: DateTimeComponents.dateAndTime,
          );
        }
        break;
    }
  }

  Future<void> showTopGainerTestNotification(
    StockAlertConfig config,
    Sp500Snapshot? snapshot,
  ) async {
    if (kIsWeb) return;
    await init();
    final leader = snapshot?.topGainerFor(config.period);
    final title = '🏆 S&P 500 ${config.period.label}漲幅最高';
    final body = leader == null
        ? '目前尚未載入股票資料'
        : _formatLeaderBody(leader, config.period);

    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        _stockChannelId,
        'S&P 500 漲幅冠軍提醒',
        channelDescription: '每日定時提醒指定區間漲幅最高的 S&P 500 成分股',
        importance: Importance.high,
        priority: Priority.high,
      ),
    );

    await _plugin.show(
      id: dailyStockAlertId + 1,
      title: title,
      body: body,
      notificationDetails: details,
    );
  }

  Future<void> showConstituentChangesNotification(
    ConstituentChanges changes,
  ) async {
    if (kIsWeb || !changes.hasChanges) return;
    await init();
    final parts = <String>[];
    if (changes.added.isNotEmpty) {
      parts.add('新納入 +: ${changes.added.join(', ')}');
    }
    if (changes.removed.isNotEmpty) {
      parts.add('已剔除 -: ${changes.removed.join(', ')}');
    }

    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        _stockChannelId,
        'S&P 500 成分股異動提醒',
        channelDescription: 'S&P 500 新增或剔除成分股時發出本地通知',
        importance: Importance.high,
        priority: Priority.high,
      ),
    );

    await _plugin.show(
      id: constituentChangeNotifId,
      title: '🔔 S&P 500 成分股異動（${changes.checkedAt}）',
      body: parts.join(' | '),
      notificationDetails: details,
    );
  }

  String _colorCircleFor(int colorValue) {
    switch (colorValue) {
      case 0xFF2563EB:
      case 0xFF1E3A8A:
      case 0xFF0891B2:
        return '🔵';
      case 0xFF10B981:
      case 0xFF65A30D:
        return '🟢';
      case 0xFFEAB308:
        return '🟡';
      case 0xFFD97706:
      case 0xFFEA580C:
        return '🟠';
      case 0xFFEF4444:
      case 0xFF7F1D1D:
        return '🔴';
      case 0xFFEC4899:
      case 0xFF9333EA:
      case 0xFF4F46E5:
      case 0xFF4C1D95:
      case 0xFF831843:
        return '🟣';
      case 0xFF4B5563:
      case 0xFF374151:
        return '🔘';
      default:
        // Fallback by dominant RGB channel for any custom color
        final r = (colorValue >> 16) & 0xFF;
        final g = (colorValue >> 8) & 0xFF;
        final b = colorValue & 0xFF;
        if ((r - g).abs() < 25 && (g - b).abs() < 25) return '🔘';
        if (r >= g && r >= b) {
          if (g > 110) return '🟠';
          if (b > 120) return '🟣';
          return '🔴';
        }
        if (g >= r && g >= b) return '🟢';
        return '🔵';
    }
  }

  String _formatLeaderBody(StockQuote leader, LookbackPeriod period) {
    final pct = leader.pctForPeriod(period) ?? 0.0;
    final sign = pct >= 0 ? '+' : '';
    final maText = leader.aboveMa520 == null
        ? ''
        : (leader.aboveMa520! ? ' · 站上520MA' : ' · 低於520MA');
    return '${leader.symbol} (${leader.name}) $sign${pct.toStringAsFixed(2)}% | 收盤 \$${leader.close.toStringAsFixed(2)}$maText';
  }
}
