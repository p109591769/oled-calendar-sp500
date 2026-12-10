enum StockSortField { symbol, change1d, change12m }

enum LookbackPeriod { d1, m1, m3, m6, m12, ytd }

extension LookbackPeriodExt on LookbackPeriod {
  String get key {
    switch (this) {
      case LookbackPeriod.d1:
        return '1d';
      case LookbackPeriod.m1:
        return '1m';
      case LookbackPeriod.m3:
        return '3m';
      case LookbackPeriod.m6:
        return '6m';
      case LookbackPeriod.m12:
        return '12m';
      case LookbackPeriod.ytd:
        return 'ytd';
    }
  }

  String get label {
    switch (this) {
      case LookbackPeriod.d1:
        return '今日 (1D)';
      case LookbackPeriod.m1:
        return '過去 1 個月';
      case LookbackPeriod.m3:
        return '過去 3 個月';
      case LookbackPeriod.m6:
        return '過去 6 個月';
      case LookbackPeriod.m12:
        return '過去 12 個月';
      case LookbackPeriod.ytd:
        return '年初至今 (YTD)';
    }
  }

  static LookbackPeriod fromKey(String? key) {
    return LookbackPeriod.values.firstWhere(
      (e) => e.key == key,
      orElse: () => LookbackPeriod.m12,
    );
  }
}

class ConstituentChanges {
  final String checkedAt;
  final List<String> added;
  final List<String> removed;

  const ConstituentChanges({
    required this.checkedAt,
    required this.added,
    required this.removed,
  });

  bool get hasChanges => added.isNotEmpty || removed.isNotEmpty;

  String get signature =>
      '$checkedAt|${added.join(',')}|${removed.join(',')}';

  factory ConstituentChanges.fromJson(Map<String, dynamic> json) {
    return ConstituentChanges(
      checkedAt: (json['checked_at'] ?? '').toString(),
      added: (json['added'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
      removed: (json['removed'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList(),
    );
  }
}

class StockQuote {
  final String symbol;
  final String name;
  final String sector;
  final double close;
  final double? change1dPct;
  final double? change1mPct;
  final double? change3mPct;
  final double? change6mPct;
  final double? change12mPct;
  final double? changeYtdPct;
  final double? ma520;
  final double? ma520DiffPct;
  final bool? aboveMa520;
  final String status; // active | added | removed
  final String? removedAt;

  const StockQuote({
    required this.symbol,
    required this.name,
    required this.sector,
    required this.close,
    this.change1dPct,
    this.change1mPct,
    this.change3mPct,
    this.change6mPct,
    this.change12mPct,
    this.changeYtdPct,
    this.ma520,
    this.ma520DiffPct,
    this.aboveMa520,
    this.status = 'active',
    this.removedAt,
  });

  bool get isAdded => status == 'added';
  bool get isRemoved => status == 'removed';

  static double? _toDouble(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString());
  }

  factory StockQuote.fromJson(Map<String, dynamic> json) {
    return StockQuote(
      symbol: (json['symbol'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      sector: (json['sector'] ?? '').toString(),
      close: _toDouble(json['close']) ?? 0.0,
      change1dPct: _toDouble(json['change_1d_pct']),
      change1mPct: _toDouble(json['change_1m_pct']),
      change3mPct: _toDouble(json['change_3m_pct']),
      change6mPct: _toDouble(json['change_6m_pct']),
      change12mPct: _toDouble(json['change_12m_pct']),
      changeYtdPct: _toDouble(json['change_ytd_pct']),
      ma520: _toDouble(json['ma520']),
      ma520DiffPct: _toDouble(json['ma520_diff_pct']),
      aboveMa520: json['above_ma520'] as bool?,
      status: (json['status'] ?? 'active').toString(),
      removedAt: json['removed_at']?.toString(),
    );
  }

  double? pctForPeriod(LookbackPeriod period) {
    switch (period) {
      case LookbackPeriod.d1:
        return change1dPct;
      case LookbackPeriod.m1:
        return change1mPct;
      case LookbackPeriod.m3:
        return change3mPct;
      case LookbackPeriod.m6:
        return change6mPct;
      case LookbackPeriod.m12:
        return change12mPct;
      case LookbackPeriod.ytd:
        return changeYtdPct;
    }
  }
}

class Sp500Snapshot {
  final String updatedAt;
  final String? marketDate;
  final ConstituentChanges? constituentChanges;
  final List<StockQuote> stocks;

  const Sp500Snapshot({
    required this.updatedAt,
    required this.marketDate,
    this.constituentChanges,
    required this.stocks,
  });

  factory Sp500Snapshot.fromJson(Map<String, dynamic> json) {
    final rawStocks = (json['stocks'] as List<dynamic>? ?? []);
    final changesRaw = json['constituent_changes'];
    return Sp500Snapshot(
      updatedAt: (json['updated_at'] ?? '').toString(),
      marketDate: json['market_date']?.toString(),
      constituentChanges: changesRaw is Map<String, dynamic>
          ? ConstituentChanges.fromJson(changesRaw)
          : null,
      stocks: rawStocks
          .whereType<Map<String, dynamic>>()
          .map(StockQuote.fromJson)
          .toList(),
    );
  }

  StockQuote? topGainerFor(LookbackPeriod period) {
    StockQuote? best;
    double bestPct = -double.infinity;
    for (final s in stocks) {
      if (s.isRemoved) continue;
      final val = s.pctForPeriod(period);
      if (val != null && val > bestPct) {
        bestPct = val;
        best = s;
      }
    }
    return best;
  }

  List<StockQuote> topGainersFor(LookbackPeriod period, {int limit = 5}) {
    final list = stocks
        .where((s) => !s.isRemoved && s.pctForPeriod(period) != null)
        .toList();
    list.sort((a, b) =>
        (b.pctForPeriod(period) ?? -9999).compareTo(a.pctForPeriod(period) ?? -9999));
    return list.take(limit).toList();
  }
}

enum StockAlertMode { off, monthly, customMonths, daily }

extension StockAlertModeExt on StockAlertMode {
  String get key {
    switch (this) {
      case StockAlertMode.off:
        return 'off';
      case StockAlertMode.monthly:
        return 'monthly';
      case StockAlertMode.customMonths:
        return 'custom_months';
      case StockAlertMode.daily:
        return 'daily';
    }
  }

  static StockAlertMode fromKey(String? key) {
    return StockAlertMode.values.firstWhere(
      (e) => e.key == key,
      orElse: () => StockAlertMode.off,
    );
  }
}

class StockAlertConfig {
  final StockAlertMode mode;
  final List<int> months; // 1..12 for customMonths
  final int dayOfMonth; // 1..28
  final int hour;
  final int minute;
  final LookbackPeriod period;

  const StockAlertConfig({
    required this.mode,
    required this.months,
    required this.dayOfMonth,
    required this.hour,
    required this.minute,
    required this.period,
  });

  bool get enabled => mode != StockAlertMode.off;

  String get scheduleSummary {
    switch (mode) {
      case StockAlertMode.off:
        return '停用';
      case StockAlertMode.monthly:
        return '每月$dayOfMonth日';
      case StockAlertMode.customMonths:
        final sorted = List<int>.from(months)..sort();
        if (sorted.isEmpty) return '停用';
        return '${sorted.join(",")}月$dayOfMonth日';
      case StockAlertMode.daily:
        return '每日';
    }
  }

  factory StockAlertConfig.defaultConfig() => const StockAlertConfig(
        mode: StockAlertMode.off,
        months: [1, 5, 8, 11],
        dayOfMonth: 1,
        hour: 8,
        minute: 30,
        period: LookbackPeriod.m12,
      );

  factory StockAlertConfig.fromJson(Map<String, dynamic> json) {
    StockAlertMode parsedMode;
    if (json['mode'] is String) {
      parsedMode = StockAlertModeExt.fromKey(json['mode'] as String);
    } else {
      final legacyEnabled = (json['enabled'] as bool?) ?? false;
      parsedMode = legacyEnabled ? StockAlertMode.monthly : StockAlertMode.off;
    }

    final rawMonths = (json['months'] as List<dynamic>?)
        ?.map((e) => int.tryParse(e.toString()))
        .whereType<int>()
        .where((m) => m >= 1 && m <= 12)
        .toList();

    return StockAlertConfig(
      mode: parsedMode,
      months: (rawMonths == null || rawMonths.isEmpty)
          ? const [1, 5, 8, 11]
          : rawMonths,
      dayOfMonth: ((json['dayOfMonth'] as int?) ?? 1).clamp(1, 28),
      hour: (json['hour'] as int?) ?? 8,
      minute: (json['minute'] as int?) ?? 30,
      period: LookbackPeriodExt.fromKey(json['period'] as String?),
    );
  }

  Map<String, dynamic> toJson() => {
        'mode': mode.key,
        'enabled': enabled,
        'months': months,
        'dayOfMonth': dayOfMonth,
        'hour': hour,
        'minute': minute,
        'period': period.key,
      };

  StockAlertConfig copyWith({
    StockAlertMode? mode,
    List<int>? months,
    int? dayOfMonth,
    int? hour,
    int? minute,
    LookbackPeriod? period,
  }) {
    return StockAlertConfig(
      mode: mode ?? this.mode,
      months: months ?? this.months,
      dayOfMonth: dayOfMonth ?? this.dayOfMonth,
      hour: hour ?? this.hour,
      minute: minute ?? this.minute,
      period: period ?? this.period,
    );
  }
}
