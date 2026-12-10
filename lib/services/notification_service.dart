import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../models/calendar_models.dart';
import '../models/stock_models.dart';

class NotificationService {
  NotificationService._();
  static final NotificationService instance = NotificationService._();

  static const int dailyStockAlertId = 900001;
  static const String _calendarChannelId = 'calendar_reminders';
  static const String _stockChannelId = 'sp500_top_gainer';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;

    tz_data.initializeTimeZones();
    _configureLocalTimeZone();

    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidSettings);
    await _plugin.initialize(settings: initSettings);

    final androidImpl = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidImpl != null) {
      await androidImpl.requestNotificationsPermission();
      await androidImpl.requestExactAlarmsPermission();
    }

    _initialized = true;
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

  Future<void> scheduleEventReminder(CalendarEventItem item) async {
    await init();
    await _plugin.cancel(id: item.notificationId);

    if (!item.reminderEnabled || item.reminderAt == null) return;
    final target = item.reminderAt!;
    if (target.isBefore(DateTime.now())) return;

    final scheduledDate = tz.TZDateTime.from(target, tz.local);
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        _calendarChannelId,
        '行事曆提醒',
        channelDescription: '個人行事曆與重要行程本地提醒',
        importance: Importance.max,
        priority: Priority.high,
      ),
    );

    final title = '📅 ${item.title}';
    final body = item.note.trim().isNotEmpty
        ? '${item.dateKey} · ${item.note.trim()}'
        : '行程日期：${item.dateKey}';

    try {
      await _plugin.zonedSchedule(
        id: item.notificationId,
        title: title,
        body: body,
        scheduledDate: scheduledDate,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      );
    } catch (_) {
      await _plugin.zonedSchedule(
        id: item.notificationId,
        title: title,
        body: body,
        scheduledDate: scheduledDate,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }

  Future<void> cancelNotification(int id) async {
    await init();
    await _plugin.cancel(id: id);
  }

  Future<void> scheduleDailyTopGainerAlert(
    StockAlertConfig config,
    Sp500Snapshot? snapshot,
  ) async {
    await init();
    await _plugin.cancel(id: dailyStockAlertId);

    if (!config.enabled) return;

    final now = tz.TZDateTime.now(tz.local);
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

    final leader = snapshot?.topGainerFor(config.period);
    final title = '🏆 S&P 500 ${config.period.label}漲幅最高';
    final body = leader == null
        ? '請開啟 App 更新最新 S&P 500 報價資料'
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

    try {
      await _plugin.zonedSchedule(
        id: dailyStockAlertId,
        title: title,
        body: body,
        scheduledDate: scheduled,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.time,
      );
    } catch (_) {
      await _plugin.zonedSchedule(
        id: dailyStockAlertId,
        title: title,
        body: body,
        scheduledDate: scheduled,
        notificationDetails: details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.time,
      );
    }
  }

  Future<void> showTopGainerTestNotification(
    StockAlertConfig config,
    Sp500Snapshot? snapshot,
  ) async {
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

  String _formatLeaderBody(StockQuote leader, LookbackPeriod period) {
    final pct = leader.pctForPeriod(period) ?? 0.0;
    final sign = pct >= 0 ? '+' : '';
    final maText = leader.aboveMa520 == null
        ? ''
        : (leader.aboveMa520! ? ' · 站上520MA' : ' · 低於520MA');
    return '${leader.symbol} (${leader.name}) $sign${pct.toStringAsFixed(2)}% | 收盤 \$${leader.close.toStringAsFixed(2)}$maText';
  }
}
