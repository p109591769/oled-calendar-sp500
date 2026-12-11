import 'package:flutter/material.dart';

import '../models/stock_models.dart';
import '../services/notification_service.dart';
import '../services/sp500_service.dart';
import '../services/storage_service.dart';
import '../widgets/center_toast.dart';
import '../widgets/wheel_time_picker.dart';

enum _MaFilter { all, pinnedOnly, aboveMa520, belowMa520, changesOnly }

class Sp500Tab extends StatefulWidget {
  final VoidCallback onBackupRestored;

  const Sp500Tab({super.key, required this.onBackupRestored});

  @override
  State<Sp500Tab> createState() => _Sp500TabState();
}

class _Sp500TabState extends State<Sp500Tab> {
  final TextEditingController _searchCtrl = TextEditingController();

  Sp500Snapshot? _snapshot;
  Set<String> _pinned = {};
  String _remoteUrl = StorageService.defaultSp500Url;
  StockAlertConfig _alertConfig = StockAlertConfig.defaultConfig();

  StockSortField _sortField = StockSortField.change12m;
  bool _sortDescending = true;
  _MaFilter _filter = _MaFilter.all;
  String _searchQuery = '';
  bool _searchExpanded = false;
  bool _loading = true;
  bool _refreshing = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _initData();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  /// Market sync cycle key shifted by -7 hours so opening the app after midnight
  /// (before US market close at ~05:00-06:30 HK/TW) does not block auto-sync after 07:00.
  String _marketCycleKey() {
    final shifted = DateTime.now().subtract(const Duration(hours: 7));
    return '${shifted.year.toString().padLeft(4, '0')}-'
        '${shifted.month.toString().padLeft(2, '0')}-'
        '${shifted.day.toString().padLeft(2, '0')}';
  }

  Future<void> _initData() async {
    final snapshot = await Sp500Service.instance.loadInitialSnapshot();
    final pinned = await StorageService.instance.loadPinnedSymbols();
    final url = await StorageService.instance.loadSp500Url();
    final alertConfig = await StorageService.instance.loadStockAlertConfig();
    final lastSyncDate = await StorageService.instance.loadLastSp500SyncDate();

    if (!mounted) return;
    setState(() {
      _snapshot = snapshot;
      _pinned = pinned;
      _remoteUrl = url;
      _alertConfig = alertConfig;
      _loading = false;
    });

    if (alertConfig.enabled) {
      await NotificationService.instance
          .scheduleDailyTopGainerAlert(alertConfig, snapshot);
    }

    // Auto-sync silently in background once per market cycle (resets daily at 07:00 local time)
    if (lastSyncDate != _marketCycleKey()) {
      _refreshRemote(silent: true);
    }
  }

  Future<void> _refreshRemote({bool silent = false}) async {
    if (_refreshing) return;
    final prevMarketDate = _snapshot?.marketDate;
    final prevUpdatedAt = _snapshot?.updatedAt;
    if (mounted) {
      setState(() {
        _refreshing = true;
        if (!silent) _statusMessage = null;
      });
    }

    try {
      final latest = await Sp500Service.instance.fetchRemoteSnapshot(_remoteUrl);
      await StorageService.instance.saveLastSp500SyncDate(_marketCycleKey());
      if (!mounted) return;
      final hasNewerData = latest.marketDate != prevMarketDate ||
          latest.updatedAt != prevUpdatedAt;
      setState(() {
        _snapshot = latest;
        _statusMessage = '已同步 ${latest.stocks.length} 檔';
      });
      if (!silent) {
        showCenterToast(
          context,
          hasNewerData
              ? '已更新至收盤日 ${latest.marketDate}（共 ${latest.stocks.length} 檔）'
              : '已是最新雲端資料（收盤日 ${latest.marketDate}）',
        );
      }
      if (_alertConfig.enabled) {
        await NotificationService.instance
            .scheduleDailyTopGainerAlert(_alertConfig, latest);
      }

      final changes = latest.constituentChanges;
      if (changes != null && changes.hasChanges) {
        final lastSig = await StorageService.instance.loadLastChangesSignature();
        if (lastSig != changes.signature) {
          await StorageService.instance
              .saveLastChangesSignature(changes.signature);
          await NotificationService.instance
              .showConstituentChangesNotification(changes);
        }
      }
    } catch (e) {
      if (!mounted || silent) return;
      showCenterToast(context, '更新失敗：$e');
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _togglePin(String symbol) async {
    setState(() {
      if (_pinned.contains(symbol)) {
        _pinned.remove(symbol);
      } else {
        _pinned.add(symbol);
      }
    });
    await StorageService.instance.savePinnedSymbols(_pinned);
  }

  void _selectSort(StockSortField field) {
    setState(() {
      if (_sortField == field) {
        _sortDescending = !_sortDescending;
      } else {
        _sortField = field;
        _sortDescending = field != StockSortField.symbol;
      }
    });
  }

  List<StockQuote> _filteredAndSortedStocks() {
    final all = _snapshot?.stocks ?? const [];
    final q = _searchQuery.trim().toLowerCase();

    final filtered = all.where((s) {
      if (q.isNotEmpty) {
        final matchSym = s.symbol.toLowerCase().contains(q);
        final matchName = s.name.toLowerCase().contains(q);
        if (!matchSym && !matchName) return false;
      }
      switch (_filter) {
        case _MaFilter.all:
          return true;
        case _MaFilter.pinnedOnly:
          return _pinned.contains(s.symbol);
        case _MaFilter.aboveMa520:
          return s.aboveMa520 == true;
        case _MaFilter.belowMa520:
          return s.aboveMa520 == false;
        case _MaFilter.changesOnly:
          return s.isAdded || s.isRemoved;
      }
    }).toList();

    int compareBase(StockQuote a, StockQuote b) {
      int cmp;
      switch (_sortField) {
        case StockSortField.symbol:
          cmp = a.symbol.compareTo(b.symbol);
          break;
        case StockSortField.change1d:
          final av = a.change1dPct ?? -99999;
          final bv = b.change1dPct ?? -99999;
          cmp = av.compareTo(bv);
          break;
        case StockSortField.change12m:
          final av = a.change12mPct ?? -99999;
          final bv = b.change12mPct ?? -99999;
          cmp = av.compareTo(bv);
          break;
      }
      return _sortDescending ? -cmp : cmp;
    }

    filtered.sort((a, b) {
      final aPinned = _pinned.contains(a.symbol);
      final bPinned = _pinned.contains(b.symbol);
      if (aPinned != bPinned) return aPinned ? -1 : 1;
      return compareBase(a, b);
    });

    return filtered;
  }

  Future<void> _openUrlSettingsDialog() async {
    final ctrl = TextEditingController(text: _remoteUrl);
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('遠端 S&P 500 JSON 網址'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '請填入託管在 GitHub Raw 的 data/sp500.json 網址，下拉更新即可載入全市場 ~500 檔報價與成分股異動偵測。',
                style: TextStyle(fontSize: 12, color: Color(0xFF9CA3AF)),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'JSON URL',
                  hintText:
                      'https://raw.githubusercontent.com/p109591769/oled-calendar-sp500/main/data/sp500.json',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () async {
                final nextUrl = ctrl.text.trim();
                await StorageService.instance.saveSp500Url(nextUrl);
                setState(() => _remoteUrl = nextUrl);
                if (ctx.mounted) Navigator.pop(ctx);
                await _refreshRemote();
              },
              child: const Text('儲存並立即同步'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _openTopGainerAlertSheet() async {
    var draft = _alertConfig;

    Future<void> openSchedulePicker(
      BuildContext sheetCtx,
      StateSetter setSheetState,
    ) async {
      var tempMode = draft.mode;
      var tempMonths = Set<int>.from(draft.months);
      var tempDay = draft.dayOfMonth;

      final updated = await showDialog<StockAlertConfig>(
        context: sheetCtx,
        builder: (dlgCtx) {
          return StatefulBuilder(
            builder: (dlgCtx, setDlgState) {
              return AlertDialog(
                title: const Text('提醒週期與日期'),
                content: SizedBox(
                  width: 340,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ChoiceChip(
                              label: const Text('停用'),
                              selected: tempMode == StockAlertMode.off,
                              onSelected: (_) => setDlgState(
                                () => tempMode = StockAlertMode.off,
                              ),
                            ),
                            ChoiceChip(
                              label: const Text('每月 1 日'),
                              selected: tempMode == StockAlertMode.monthly &&
                                  tempDay == 1,
                              onSelected: (_) => setDlgState(() {
                                tempMode = StockAlertMode.monthly;
                                tempDay = 1;
                              }),
                            ),
                            ChoiceChip(
                              label: const Text('1,5,8,11月 1日'),
                              selected:
                                  tempMode == StockAlertMode.customMonths &&
                                      tempMonths.length == 4 &&
                                      tempMonths.containsAll(const [1, 5, 8, 11]) &&
                                      tempDay == 1,
                              onSelected: (_) => setDlgState(() {
                                tempMode = StockAlertMode.customMonths;
                                tempMonths = {1, 5, 8, 11};
                                tempDay = 1;
                              }),
                            ),
                            ChoiceChip(
                              label: const Text('自訂月份'),
                              selected: tempMode == StockAlertMode.customMonths,
                              onSelected: (_) => setDlgState(() {
                                tempMode = StockAlertMode.customMonths;
                                if (tempMonths.isEmpty) {
                                  tempMonths = {1, 5, 8, 11};
                                }
                              }),
                            ),
                            ChoiceChip(
                              label: const Text('每日'),
                              selected: tempMode == StockAlertMode.daily,
                              onSelected: (_) => setDlgState(
                                () => tempMode = StockAlertMode.daily,
                              ),
                            ),
                          ],
                        ),
                        if (tempMode == StockAlertMode.customMonths) ...[
                          const SizedBox(height: 12),
                          const Text(
                            '選擇月份（可複選）：',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: List.generate(12, (i) => i + 1).map((m) {
                              final sel = tempMonths.contains(m);
                              return FilterChip(
                                label: Text('$m月',
                                    style: const TextStyle(fontSize: 11.5)),
                                selected: sel,
                                onSelected: (v) => setDlgState(() {
                                  if (v) {
                                    tempMonths.add(m);
                                  } else if (tempMonths.length > 1) {
                                    tempMonths.remove(m);
                                  }
                                }),
                              );
                            }).toList(),
                          ),
                        ],
                        if (tempMode == StockAlertMode.monthly ||
                            tempMode == StockAlertMode.customMonths) ...[
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              const Text(
                                '每月日期：',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(width: 8),
                              DropdownButton<int>(
                                value: tempDay,
                                dropdownColor: const Color(0xFF1A1A1A),
                                items: List.generate(28, (i) => i + 1)
                                    .map((d) => DropdownMenuItem(
                                          value: d,
                                          child: Text('$d 號'),
                                        ))
                                    .toList(),
                                onChanged: (v) {
                                  if (v != null) {
                                    setDlgState(() => tempDay = v);
                                  }
                                },
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dlgCtx),
                    child: const Text('取消'),
                  ),
                  FilledButton(
                    onPressed: () {
                      Navigator.pop(
                        dlgCtx,
                        draft.copyWith(
                          mode: tempMode,
                          months: (tempMonths.toList()..sort()),
                          dayOfMonth: tempDay,
                        ),
                      );
                    },
                    child: const Text('確定'),
                  ),
                ],
              );
            },
          );
        },
      );

      if (updated != null) {
        setSheetState(() => draft = updated);
      }
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final topList =
                _snapshot?.topGainersFor(draft.period, limit: 5) ?? const [];
            final timeStr =
                '${draft.hour.toString().padLeft(2, '0')}:${draft.minute.toString().padLeft(2, '0')}';
            final navPad = MediaQuery.of(ctx).viewPadding.bottom;

            return SafeArea(
              top: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(18, 16, 18, 28 + navPad),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Text(
                            '🏆 漲幅冠軍定時提醒',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const Spacer(),
                          IconButton(
                            icon: const Icon(Icons.close),
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          const Icon(Icons.access_time,
                              color: Color(0xFF60A5FA), size: 20),
                          const SizedBox(width: 8),
                          const Text(
                            '提醒時間',
                            style: TextStyle(fontSize: 14),
                          ),
                          const Spacer(),
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                            ),
                            onPressed: () =>
                                openSchedulePicker(ctx, setSheetState),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  draft.scheduleSummary,
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                                const SizedBox(width: 2),
                                const Icon(Icons.arrow_drop_down, size: 18),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                            ),
                            onPressed: () async {
                              final picked = await showWheelTimePicker(
                                ctx,
                                initialHour: draft.hour,
                                initialMinute: draft.minute,
                              );
                              if (picked == null) return;
                              setSheetState(() {
                                draft = draft.copyWith(
                                  hour: picked.hour,
                                  minute: picked.minute,
                                );
                              });
                            },
                            child: Text(timeStr),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        '統計區間（至最新收盤日）',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: LookbackPeriod.values.map((p) {
                          final selected = draft.period == p;
                          return ChoiceChip(
                            label: Text(p.label),
                            selected: selected,
                            onSelected: (_) => setSheetState(
                              () => draft = draft.copyWith(period: p),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        '目前 ${draft.period.label} 漲幅前 5 名',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFFD1D5DB),
                        ),
                      ),
                      const SizedBox(height: 6),
                      ...topList.asMap().entries.map((entry) {
                        final rank = entry.key + 1;
                        final s = entry.value;
                        final pct = s.pctForPeriod(draft.period) ?? 0;
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 24,
                                child: Text(
                                  '#$rank',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: rank == 1
                                        ? const Color(0xFFFBBF24)
                                        : const Color(0xFF9CA3AF),
                                  ),
                                ),
                              ),
                              Text(
                                s.symbol,
                                style:
                                    const TextStyle(fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  s.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF9CA3AF),
                                  ),
                                ),
                              ),
                              Text(
                                '${pct >= 0 ? '+' : ''}${pct.toStringAsFixed(2)}%',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: pct >= 0
                                      ? const Color(0xFF10B981)
                                      : const Color(0xFFEF4444),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              icon:
                                  const Icon(Icons.notifications_active_outlined),
                              label: const Text('測試通知'),
                              onPressed: () async {
                                await NotificationService.instance
                                    .showTopGainerTestNotification(
                                  draft,
                                  _snapshot,
                                );
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton.icon(
                              icon: const Icon(Icons.save),
                              label: const Text('儲存排程'),
                              onPressed: () async {
                                setState(() => _alertConfig = draft);
                                await StorageService.instance
                                    .saveStockAlertConfig(draft);
                                await NotificationService.instance
                                    .scheduleDailyTopGainerAlert(
                                  draft,
                                  _snapshot,
                                );
                                if (ctx.mounted) Navigator.pop(ctx);
                                if (mounted) {
                                  showCenterToast(
                                    context,
                                    draft.enabled
                                        ? '已設定 ${draft.scheduleSummary} $timeStr 提醒「${draft.period.label}」漲幅最高股票'
                                        : '已關閉漲幅定時提醒',
                                  );
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _openStockDetail(StockQuote s) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        final navPad = MediaQuery.of(ctx).viewPadding.bottom;
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(18, 18, 18, 28 + navPad),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      s.symbol,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (s.isAdded)
                      _StatusBadge('新納入', const Color(0xFF1D4ED8)),
                    if (s.isRemoved)
                      _StatusBadge(
                        '已剔除${s.removedAt != null ? ' (${s.removedAt})' : ''}',
                        const Color(0xFF991B1B),
                      ),
                    const SizedBox(width: 6),
                    if (s.aboveMa520 != null)
                      _StatusBadge(
                        s.aboveMa520! ? '站上 520 均線' : '低於 520 均線',
                        s.aboveMa520!
                            ? const Color(0xFF065F46)
                            : const Color(0xFF7F1D1D),
                      ),
                    const Spacer(),
                    Text(
                      '\$${s.close.toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${s.name}${s.sector.isNotEmpty ? ' · ${s.sector}' : ''}',
                  style: const TextStyle(fontSize: 13, color: Color(0xFF9CA3AF)),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    _MetricBox('今日 1D', s.change1dPct),
                    _MetricBox('1 個月', s.change1mPct),
                    _MetricBox('3 個月', s.change3mPct),
                    _MetricBox('6 個月', s.change6mPct),
                    _MetricBox('12 個月', s.change12mPct),
                    _MetricBox('年初至今', s.changeYtdPct),
                  ],
                ),
                if (s.ma520 != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1A1A1A),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '520 均線：\$${s.ma520!.toStringAsFixed(2)}  '
                      '(乖離 ${s.ma520DiffPct != null ? '${s.ma520DiffPct! >= 0 ? '+' : ''}${s.ma520DiffPct!.toStringAsFixed(2)}%' : '--'})',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    final stocks = _filteredAndSortedStocks();
    final leader = _snapshot?.topGainerFor(_alertConfig.period);
    final changes = _snapshot?.constituentChanges;
    final totalCount = _snapshot?.stocks.length ?? 0;

    return Scaffold(
      appBar: AppBar(
        title: _searchExpanded
            ? TextField(
                controller: _searchCtrl,
                autofocus: true,
                onChanged: (v) => setState(() => _searchQuery = v),
                style: const TextStyle(fontSize: 15, color: Colors.white),
                decoration: InputDecoration(
                  hintText: '搜尋代號或公司名稱...',
                  hintStyle: const TextStyle(color: Color(0xFF9CA3AF)),
                  border: InputBorder.none,
                  isDense: true,
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    tooltip: '關閉搜尋',
                    onPressed: () {
                      _searchCtrl.clear();
                      setState(() {
                        _searchQuery = '';
                        _searchExpanded = false;
                      });
                    },
                  ),
                ),
              )
            : const Text(
                'S&P 500 看板',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
        actions: [
          if (!_searchExpanded)
            IconButton(
              icon: Icon(
                Icons.search,
                color: _searchQuery.isNotEmpty
                    ? const Color(0xFF60A5FA)
                    : null,
              ),
              tooltip: '搜尋股票',
              onPressed: () => setState(() => _searchExpanded = true),
            ),
          IconButton(
            icon: Icon(
              _alertConfig.enabled
                  ? Icons.notifications_active
                  : Icons.notifications_none,
              color: _alertConfig.enabled ? const Color(0xFFFBBF24) : null,
            ),
            tooltip: '漲幅最高股票定時提醒',
            onPressed: _openTopGainerAlertSheet,
          ),
          IconButton(
            icon: _refreshing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
            tooltip: '手動更新報價',
            onPressed: _refreshRemote,
          ),
          IconButton(
            icon: const Icon(Icons.link),
            tooltip: '設定遠端 JSON 網址',
            onPressed: _openUrlSettingsDialog,
          ),
        ],
      ),
      body: Column(
        children: [
          // Top Gainer Banner
          GestureDetector(
            onTap: _openTopGainerAlertSheet,
            child: Container(
              margin: const EdgeInsets.fromLTRB(12, 4, 12, 6),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFF111827),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF1F2937)),
              ),
              child: Row(
                children: [
                  const Text('🏆', style: TextStyle(fontSize: 18)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          leader == null
                              ? '尚無漲幅冠軍資料'
                              : '${_alertConfig.period.label}冠軍：${leader.symbol} (${_fmtPct(leader.pctForPeriod(_alertConfig.period))})',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          '收盤日：${_snapshot?.marketDate ?? '--'} · 共 $totalCount 檔'
                          '${totalCount < 50 ? ' (目前為內建測試資料，請跑 GitHub Update 腳本後按右上↻更新)' : ''}'
                          '${_statusMessage != null ? ' · $_statusMessage' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF9CA3AF),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: Color(0xFF9CA3AF)),
                ],
              ),
            ),
          ),

          // Constituent Changes Banner (S&P 500 新增 / 剔除偵測)
          if (changes != null && changes.hasChanges)
            GestureDetector(
              onTap: () => setState(() {
                _filter = _filter == _MaFilter.changesOnly
                    ? _MaFilter.all
                    : _MaFilter.changesOnly;
              }),
              child: Container(
                margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFF161326),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: _filter == _MaFilter.changesOnly
                        ? const Color(0xFFA78BFA)
                        : const Color(0xFF2E264C),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.sync_alt,
                        size: 16, color: Color(0xFFA78BFA)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '成分股異動 (${changes.checkedAt})：'
                        '${changes.added.isNotEmpty ? ' +新納入 ${changes.added.join(", ")}' : ''}'
                        '${changes.removed.isNotEmpty ? '  -已剔除 ${changes.removed.join(", ")}' : ''}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFFE5E7EB),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _filter == _MaFilter.changesOnly ? '顯示全部' : '篩選查看',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFA78BFA),
                      ),
                    ),
                  ],
                ),
              ),
            ),

          const SizedBox(height: 2),

          // Sort & Filter Controls
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                _SortChip(
                  label: '依代號',
                  active: _sortField == StockSortField.symbol,
                  descending: _sortDescending,
                  onTap: () => _selectSort(StockSortField.symbol),
                ),
                const SizedBox(width: 6),
                _SortChip(
                  label: '日漲跌幅',
                  active: _sortField == StockSortField.change1d,
                  descending: _sortDescending,
                  onTap: () => _selectSort(StockSortField.change1d),
                ),
                const SizedBox(width: 6),
                _SortChip(
                  label: '12個月漲幅',
                  active: _sortField == StockSortField.change12m,
                  descending: _sortDescending,
                  onTap: () => _selectSort(StockSortField.change12m),
                ),
                const SizedBox(width: 10),
                FilterChip(
                  label: const Text('僅自選 ★'),
                  selected: _filter == _MaFilter.pinnedOnly,
                  onSelected: (v) => setState(
                    () => _filter = v ? _MaFilter.pinnedOnly : _MaFilter.all,
                  ),
                ),
                const SizedBox(width: 6),
                FilterChip(
                  label: const Text('成分股異動'),
                  selected: _filter == _MaFilter.changesOnly,
                  onSelected: (v) => setState(
                    () => _filter = v ? _MaFilter.changesOnly : _MaFilter.all,
                  ),
                ),
                const SizedBox(width: 6),
                FilterChip(
                  label: const Text('站上520MA'),
                  selected: _filter == _MaFilter.aboveMa520,
                  onSelected: (v) => setState(
                    () => _filter = v ? _MaFilter.aboveMa520 : _MaFilter.all,
                  ),
                ),
                const SizedBox(width: 6),
                FilterChip(
                  label: const Text('低於520MA'),
                  selected: _filter == _MaFilter.belowMa520,
                  onSelected: (v) => setState(
                    () => _filter = v ? _MaFilter.belowMa520 : _MaFilter.all,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 6),

          // Stock List with Pull-to-Refresh
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refreshRemote,
              child: stocks.isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: const [
                        SizedBox(height: 80),
                        Center(
                          child: Text(
                            '找不到符合條件的股票',
                            style: TextStyle(color: Color(0xFF9CA3AF)),
                          ),
                        ),
                      ],
                    )
                  : ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
                      itemCount: stocks.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: (context, idx) {
                        final s = stocks[idx];
                        final isPinned = _pinned.contains(s.symbol);
                        final d1 = s.change1dPct;
                        final m12 = s.change12mPct;

                        return InkWell(
                          onTap: () => _openStockDetail(s),
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: s.isRemoved
                                  ? const Color(0xFF1A0F12)
                                  : isPinned
                                      ? const Color(0xFF141824)
                                      : const Color(0xFF0E0E0E),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: s.isRemoved
                                    ? const Color(0xFF7F1D1D)
                                    : isPinned
                                        ? const Color(0xFF3B82F6)
                                            .withValues(alpha: 0.45)
                                        : const Color(0xFF1E1E1E),
                              ),
                            ),
                            child: Row(
                              children: [
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 32,
                                    minHeight: 32,
                                  ),
                                  icon: Icon(
                                    isPinned ? Icons.star : Icons.star_border,
                                    color: isPinned
                                        ? const Color(0xFFF59E0B)
                                        : const Color(0xFF6B7280),
                                    size: 22,
                                  ),
                                  onPressed: () => _togglePin(s.symbol),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Text(
                                            s.symbol,
                                            style: const TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          if (s.isAdded) ...[
                                            _StatusBadge(
                                              '新納入',
                                              const Color(0xFF1D4ED8),
                                            ),
                                            const SizedBox(width: 4),
                                          ],
                                          if (s.isRemoved) ...[
                                            _StatusBadge(
                                              '已剔除',
                                              const Color(0xFF991B1B),
                                            ),
                                            const SizedBox(width: 4),
                                          ],
                                          if (s.aboveMa520 != null)
                                            _StatusBadge(
                                              s.aboveMa520!
                                                  ? '520MA↑'
                                                  : '520MA↓',
                                              s.aboveMa520!
                                                  ? const Color(0xFF064E3B)
                                                  : const Color(0xFF7F1D1D),
                                            ),
                                        ],
                                      ),
                                      Text(
                                        s.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: Color(0xFF9CA3AF),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      '\$${s.close.toStringAsFixed(2)}',
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          '日 ${_fmtPct(d1)}',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: _pctColor(d1),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          '12月 ${_fmtPct(m12)}',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: _pctColor(m12),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }

  static String _fmtPct(double? v) {
    if (v == null) return '--';
    final sign = v >= 0 ? '+' : '';
    return '$sign${v.toStringAsFixed(2)}%';
  }

  static Color _pctColor(double? v) {
    if (v == null) return const Color(0xFF9CA3AF);
    return v >= 0 ? const Color(0xFF10B981) : const Color(0xFFEF4444);
  }
}

class _StatusBadge extends StatelessWidget {
  final String text;
  final Color color;

  const _StatusBadge(this.text, this.color);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
    );
  }
}

class _SortChip extends StatelessWidget {
  final String label;
  final bool active;
  final bool descending;
  final VoidCallback onTap;

  const _SortChip({
    required this.label,
    required this.active,
    required this.descending,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF1E3A8A) : const Color(0xFF161616),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: active ? const Color(0xFF60A5FA) : const Color(0xFF2B2B2B),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: active ? Colors.white : const Color(0xFFD1D5DB),
              ),
            ),
            if (active) ...[
              const SizedBox(width: 3),
              Icon(
                descending ? Icons.arrow_downward : Icons.arrow_upward,
                size: 13,
                color: Colors.white,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MetricBox extends StatelessWidget {
  final String label;
  final double? pct;

  const _MetricBox(this.label, this.pct);

  @override
  Widget build(BuildContext context) {
    final val = pct;
    final color = val == null
        ? const Color(0xFF9CA3AF)
        : (val >= 0 ? const Color(0xFF10B981) : const Color(0xFFEF4444));
    final text = val == null
        ? '--'
        : '${val >= 0 ? '+' : ''}${val.toStringAsFixed(2)}%';

    return Container(
      width: 102,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1A1A),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF2A2A2A)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 11, color: Color(0xFF9CA3AF)),
          ),
          const SizedBox(height: 3),
          Text(
            text,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
