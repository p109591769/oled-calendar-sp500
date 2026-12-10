import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/calendar_models.dart';
import '../models/stock_models.dart';

class StorageService {
  StorageService._();
  static final StorageService instance = StorageService._();

  static const _keyTags = 'calendar_quick_tags_v1';
  static const _keyDayTags = 'calendar_day_tags_v1';
  static const _keyEvents = 'calendar_events_v1';
  static const _keyPinned = 'sp500_pinned_symbols_v1';
  static const _keySp500Url = 'sp500_json_url_v1';
  static const _keySp500Cache = 'sp500_cached_json_v1';
  static const _keyStockAlert = 'sp500_alert_config_v1';
  static const _keyNextNotifId = 'calendar_next_notif_id_v1';

  static const String defaultSp500Url =
      'https://raw.githubusercontent.com/p109591769/oled-calendar-sp500/main/data/sp500.json';

  static List<QuickTag> defaultTags() => const [
        QuickTag(id: 'tag_ts', name: 'TS', colorValue: 0xFF1E3A8A),
        QuickTag(id: 'tag_guard', name: '國際警衛', colorValue: 0xFF374151),
        QuickTag(id: 'tag_za', name: '眾安', colorValue: 0xFF4B5563),
      ];

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  Future<List<QuickTag>> loadTags() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_keyTags);
    if (raw == null || raw.isEmpty) {
      final defaults = defaultTags();
      await saveTags(defaults);
      return defaults;
    }
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(QuickTag.fromJson)
          .toList();
    } catch (_) {
      return defaultTags();
    }
  }

  Future<void> saveTags(List<QuickTag> tags) async {
    final prefs = await _prefs;
    await prefs.setString(
      _keyTags,
      jsonEncode(tags.map((e) => e.toJson()).toList()),
    );
  }

  Future<Map<String, List<String>>> loadDayTags() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_keyDayTags);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return decoded.map(
        (key, value) => MapEntry(
          key,
          (value as List<dynamic>).map((e) => e.toString()).toList(),
        ),
      );
    } catch (_) {
      return {};
    }
  }

  Future<void> saveDayTags(Map<String, List<String>> dayTags) async {
    final prefs = await _prefs;
    await prefs.setString(_keyDayTags, jsonEncode(dayTags));
  }

  Future<List<CalendarEventItem>> loadEvents() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_keyEvents);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(CalendarEventItem.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveEvents(List<CalendarEventItem> events) async {
    final prefs = await _prefs;
    await prefs.setString(
      _keyEvents,
      jsonEncode(events.map((e) => e.toJson()).toList()),
    );
  }

  Future<int> allocateNotificationId() async {
    final prefs = await _prefs;
    final next = prefs.getInt(_keyNextNotifId) ?? 1000;
    await prefs.setInt(_keyNextNotifId, next + 1);
    return next;
  }

  Future<Set<String>> loadPinnedSymbols() async {
    final prefs = await _prefs;
    final list = prefs.getStringList(_keyPinned) ?? const [];
    return list.toSet();
  }

  Future<void> savePinnedSymbols(Set<String> symbols) async {
    final prefs = await _prefs;
    await prefs.setStringList(_keyPinned, symbols.toList()..sort());
  }

  Future<String> loadSp500Url() async {
    final prefs = await _prefs;
    return prefs.getString(_keySp500Url) ?? defaultSp500Url;
  }

  Future<void> saveSp500Url(String url) async {
    final prefs = await _prefs;
    await prefs.setString(_keySp500Url, url.trim());
  }

  Future<String?> loadSp500CacheRaw() async {
    final prefs = await _prefs;
    return prefs.getString(_keySp500Cache);
  }

  Future<void> saveSp500CacheRaw(String rawJson) async {
    final prefs = await _prefs;
    await prefs.setString(_keySp500Cache, rawJson);
  }

  Future<StockAlertConfig> loadStockAlertConfig() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_keyStockAlert);
    if (raw == null || raw.isEmpty) return StockAlertConfig.defaultConfig();
    try {
      return StockAlertConfig.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return StockAlertConfig.defaultConfig();
    }
  }

  Future<void> saveStockAlertConfig(StockAlertConfig config) async {
    final prefs = await _prefs;
    await prefs.setString(_keyStockAlert, jsonEncode(config.toJson()));
  }

  Future<String> exportFullBackupJson() async {
    final tags = await loadTags();
    final dayTags = await loadDayTags();
    final events = await loadEvents();
    final pinned = await loadPinnedSymbols();
    final url = await loadSp500Url();
    final alertConfig = await loadStockAlertConfig();

    final payload = {
      'version': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'tags': tags.map((e) => e.toJson()).toList(),
      'dayTags': dayTags,
      'events': events.map((e) => e.toJson()).toList(),
      'pinnedSymbols': pinned.toList()..sort(),
      'sp500Url': url,
      'stockAlertConfig': alertConfig.toJson(),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  Future<void> importFullBackupJson(String rawJson) async {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('無效的 JSON 備份格式');
    }

    if (decoded['tags'] is List) {
      final tags = (decoded['tags'] as List)
          .whereType<Map<String, dynamic>>()
          .map(QuickTag.fromJson)
          .toList();
      await saveTags(tags);
    }

    if (decoded['dayTags'] is Map) {
      final rawMap = decoded['dayTags'] as Map<String, dynamic>;
      final dayTags = rawMap.map(
        (k, v) => MapEntry(
          k,
          (v as List<dynamic>).map((e) => e.toString()).toList(),
        ),
      );
      await saveDayTags(dayTags);
    }

    if (decoded['events'] is List) {
      final events = (decoded['events'] as List)
          .whereType<Map<String, dynamic>>()
          .map(CalendarEventItem.fromJson)
          .toList();
      await saveEvents(events);
    }

    if (decoded['pinnedSymbols'] is List) {
      final pinned = (decoded['pinnedSymbols'] as List)
          .map((e) => e.toString())
          .toSet();
      await savePinnedSymbols(pinned);
    }

    if (decoded['sp500Url'] is String &&
        (decoded['sp500Url'] as String).trim().isNotEmpty) {
      await saveSp500Url(decoded['sp500Url'] as String);
    }

    if (decoded['stockAlertConfig'] is Map<String, dynamic>) {
      await saveStockAlertConfig(
        StockAlertConfig.fromJson(
          decoded['stockAlertConfig'] as Map<String, dynamic>,
        ),
      );
    }
  }
}
