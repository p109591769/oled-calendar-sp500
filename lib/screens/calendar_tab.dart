import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/calendar_models.dart';
import '../services/notification_service.dart';
import '../services/storage_service.dart';
import '../widgets/center_toast.dart';
import '../widgets/wheel_time_picker.dart';

class CalendarTab extends StatefulWidget {
  final int reloadToken;

  const CalendarTab({super.key, required this.reloadToken});

  @override
  State<CalendarTab> createState() => _CalendarTabState();
}

class _CalendarTabState extends State<CalendarTab> {
  static const List<int> _presetTagColors = [
    0xFF1E3A8A, // 深藍
    0xFF0891B2, // 鮮青藍
    0xFF10B981, // 鮮翠綠
    0xFF65A30D, // 萊姆綠
    0xFFEAB308, // 亮黃色
    0xFFD97706, // 鮮琥珀
    0xFFEA580C, // 亮橘紅
    0xFFEF4444, // 鮮紅
    0xFFEC4899, // 亮桃粉
    0xFF9333EA, // 鮮紫
    0xFF4F46E5, // 靛藍紫
    0xFF4B5563, // 經典深灰（保留一種灰色）
  ];

  static const List<String> _weekdayNames = [
    '週日',
    '週一',
    '週二',
    '週三',
    '週四',
    '週五',
    '週六',
  ];

  DateTime _focusedMonth = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime _selectedDate = DateTime(
    DateTime.now().year,
    DateTime.now().month,
    DateTime.now().day,
  );

  List<QuickTag> _tags = [];
  List<DayTagEntry> _entries = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  @override
  void didUpdateWidget(covariant CalendarTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reloadToken != widget.reloadToken) {
      _loadAll();
    }
  }

  Future<void> _loadAll() async {
    final loadedTags =
        List<QuickTag>.from(await StorageService.instance.loadTags());
    final entries =
        List<DayTagEntry>.from(await StorageService.instance.loadTagEntries());

    // One-time migration on upgrade: if tags have no recency yet, order by most recently used in entries
    bool migratedOrder = false;
    if (loadedTags.isNotEmpty &&
        loadedTags.every((t) => t.lastActiveAt == 0) &&
        entries.isNotEmpty) {
      final List<QuickTag> ordered = [];
      final Set<String> seenIds = {};
      int ts = DateTime.now().microsecondsSinceEpoch;
      for (final ev in entries.reversed) {
        final match = loadedTags
            .where((t) =>
                !seenIds.contains(t.id) &&
                (t.id == ev.tagId || t.name == ev.title))
            .firstOrNull;
        if (match != null) {
          seenIds.add(match.id);
          ordered.add(match.copyWith(lastActiveAt: ts--));
        }
      }
      for (final t in loadedTags) {
        if (!seenIds.contains(t.id)) {
          ordered.add(t);
        }
      }
      loadedTags
        ..clear()
        ..addAll(ordered);
      migratedOrder = true;
    } else if (loadedTags.any((t) => t.lastActiveAt > 0)) {
      loadedTags.sort((a, b) => b.lastActiveAt.compareTo(a.lastActiveAt));
    }

    if (migratedOrder) {
      await StorageService.instance.saveTags(loadedTags);
    }

    if (!mounted) return;
    setState(() {
      _tags = loadedTags;
      _entries = entries;
      _loading = false;
    });
  }

  /// Move a modified or used tag to position #1 so empty days always show
  /// the last-modified tag first (or last-used tag if none was modified since).
  void _promoteTagInMemory({String? tagId, String? name}) {
    final idx = _tags.indexWhere(
      (t) =>
          (tagId != null && t.id == tagId) ||
          (name != null && t.name == name),
    );
    if (idx < 0) return;
    final promoted = _tags.removeAt(idx).copyWith(
          lastActiveAt: DateTime.now().microsecondsSinceEpoch,
        );
    _tags.insert(0, promoted);
  }

  String _dateKey(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  String _monthTitle(DateTime dt) {
    final m = dt.month.toString().padLeft(2, '0');
    return '${dt.year}年$m月';
  }

  void _prevMonth() {
    setState(() {
      _focusedMonth = DateTime(_focusedMonth.year, _focusedMonth.month - 1);
    });
  }

  void _nextMonth() {
    setState(() {
      _focusedMonth = DateTime(_focusedMonth.year, _focusedMonth.month + 1);
    });
  }

  void _jumpToToday() {
    final now = DateTime.now();
    setState(() {
      _focusedMonth = DateTime(now.year, now.month);
      _selectedDate = DateTime(now.year, now.month, now.day);
    });
  }

  List<DateTime?> _buildGridDays() {
    final firstOfMonth = DateTime(_focusedMonth.year, _focusedMonth.month, 1);
    final leadingBlanks = firstOfMonth.weekday % 7;
    final daysInMonth =
        DateTime(_focusedMonth.year, _focusedMonth.month + 1, 0).day;
    final totalSlots = leadingBlanks + daysInMonth;
    final rowCount = (totalSlots / 7).ceil();
    final cellCount = rowCount * 7;

    return List.generate(cellCount, (i) {
      final dayNum = i - leadingBlanks + 1;
      if (dayNum < 1 || dayNum > daysInMonth) return null;
      return DateTime(_focusedMonth.year, _focusedMonth.month, dayNum);
    });
  }

  List<DayTagEntry> _entriesForDay(DateTime dt) {
    final key = _dateKey(dt);
    return _entries.where((e) => e.dateKey == key).toList();
  }

  Future<void> _quickAddPresetTag(QuickTag tag) async {
    final key = _dateKey(_selectedDate);
    final nid = await StorageService.instance.allocateNotificationId();

    // Inherit note & reminder settings if another date already uses this tag
    final template = _entries
        .where((e) => e.tagId == tag.id || e.title == tag.name)
        .lastOrNull;
    DateTime? inheritedReminder;
    if (template != null &&
        template.reminderEnabled &&
        template.reminderAt != null) {
      final tplBase = DateTime.parse(template.dateKey);
      final dayDiff = _selectedDate.difference(tplBase);
      inheritedReminder = template.reminderAt!.add(dayDiff);
    }

    final entry = DayTagEntry(
      id: '${DateTime.now().microsecondsSinceEpoch}_${tag.id}',
      dateKey: key,
      title: tag.name,
      note: template?.note ?? '',
      tagId: tag.id,
      colorValue: tag.colorValue,
      reminderEnabled: template?.reminderEnabled ?? false,
      reminderAt: inheritedReminder,
      notificationId: nid,
    );
    setState(() {
      _entries.add(entry);
      _promoteTagInMemory(tagId: tag.id, name: tag.name);
    });
    await StorageService.instance.saveTagEntries(_entries);
    await StorageService.instance.saveTags(_tags);
    if (entry.reminderEnabled) {
      await NotificationService.instance.scheduleTagReminder(entry);
    }
  }

  // ==================== 標籤操作選單 ====================
  Future<void> _openTagActionMenu(DayTagEntry entry) async {
    final sameNameCount =
        _entries.where((e) => e.title == entry.title).length;
    final rem = entry.reminderAt;
    final remLabel = (entry.reminderEnabled && rem != null)
        ? '⏰ ${rem.month}/${rem.day} ${rem.hour.toString().padLeft(2, '0')}:${rem.minute.toString().padLeft(2, '0')}'
        : null;

    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        final navPad = MediaQuery.of(ctx).viewPadding.bottom;
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 24 + navPad),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: Color(entry.colorValue),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        entry.title,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: remLabel != null
                          ? Text(
                              remLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFFF3F4F6),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                if (entry.note.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 8),
                    child: Text(
                      '備註：${entry.note}',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                        color: Color(0xFFE5E7EB),
                      ),
                    ),
                  ),
                const SizedBox(height: 4),
                ListTile(
                  dense: true,
                  visualDensity: VisualDensity.compact,
                  leading: const Icon(Icons.edit_outlined,
                      color: Color(0xFF60A5FA)),
                  title: const Text('編輯標籤'),
                  onTap: () => Navigator.pop(ctx, 'edit'),
                ),
                ListTile(
                  dense: true,
                  visualDensity: VisualDensity.compact,
                  leading:
                      const Icon(Icons.copy_all, color: Color(0xFF34D399)),
                  title: const Text('複製標籤（單日 / 多選）'),
                  onTap: () => Navigator.pop(ctx, 'copy_multi'),
                ),
                ListTile(
                  dense: true,
                  visualDensity: VisualDensity.compact,
                  leading: const Icon(Icons.event_repeat,
                      color: Color(0xFFA78BFA)),
                  title: const Text('複製至固定月份'),
                  onTap: () => Navigator.pop(ctx, 'copy_rec'),
                ),
                const Divider(color: Color(0xFF262626), height: 12),
                ListTile(
                  dense: true,
                  visualDensity: VisualDensity.compact,
                  leading: const Icon(Icons.remove_circle_outline,
                      color: Color(0xFFFBBF24)),
                  title: const Text('僅刪除當天標籤'),
                  onTap: () => Navigator.pop(ctx, 'del_single'),
                ),
                ListTile(
                  dense: true,
                  visualDensity: VisualDensity.compact,
                  leading: const Icon(Icons.delete_forever,
                      color: Color(0xFFF87171)),
                  title: const Text('永久刪除此標籤'),
                  onTap: () => Navigator.pop(ctx, 'del_perm'),
                ),
                ListTile(
                  dense: true,
                  visualDensity: VisualDensity.compact,
                  leading: const Icon(Icons.delete_sweep,
                      color: Color(0xFFEF4444)),
                  title: Text('刪除全部相同名稱的標籤（共 $sameNameCount 筆）'),
                  onTap: () => Navigator.pop(ctx, 'del_all'),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (!mounted || action == null) return;
    switch (action) {
      case 'edit':
        await _openTagEntryEditor(existing: entry);
        break;
      case 'copy_multi':
        await _openMultiDateCopyDialog(entry);
        break;
      case 'copy_rec':
        await _openRecurringCopyDialog(entry);
        break;
      case 'del_single':
        await _deleteSingleEntry(entry);
        break;
      case 'del_perm':
        await _confirmPermanentlyDeleteTag(entry);
        break;
      case 'del_all':
        await _confirmDeleteAllSameTitle(entry.title, sameNameCount);
        break;
    }
  }

  // ==================== (a) 添加 / 編輯標籤（含備註與本地通知提醒）====================
  Future<void> _openTagEntryEditor({DayTagEntry? existing}) async {
    final date = existing != null
        ? DateTime.parse(existing.dateKey)
        : _selectedDate;
    final key = existing?.dateKey ?? _dateKey(date);
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final noteCtrl = TextEditingController(text: existing?.note ?? '');
    String? selectedTagId = existing?.tagId;
    int selectedColor = existing?.colorValue ?? _presetTagColors.first;
    bool reminderEnabled = existing?.reminderEnabled ?? false;
    DateTime reminderAt = existing?.reminderAt ??
        DateTime(date.year, date.month, date.day, 7, 30);

    // Order quick tags to match main screen bottom bar (selected day's tags first, then MRU order)
    final dayEntriesForOrder = _entriesForDay(date);
    final List<QuickTag> orderedQuickTags = [];
    final Set<String> seenTagIds = {};
    for (final e in dayEntriesForOrder) {
      final match = _tags
          .where((t) =>
              !seenTagIds.contains(t.id) &&
              (t.id == e.tagId || t.name == e.title))
          .firstOrNull;
      if (match != null) {
        seenTagIds.add(match.id);
        orderedQuickTags.add(match);
      }
    }
    for (final t in _tags) {
      if (!seenTagIds.contains(t.id)) {
        orderedQuickTags.add(t);
      }
    }

    final result = await showModalBottomSheet<DayTagEntry?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final padBottom = MediaQuery.of(ctx).viewInsets.bottom +
                MediaQuery.of(ctx).viewPadding.bottom;
            final baseDayObj = DateTime(date.year, date.month, date.day);
            final remDayObj =
                DateTime(reminderAt.year, reminderAt.month, reminderAt.day);
            final dayPrefix = remDayObj.isBefore(baseDayObj) ? '前一天' : '當天';
            final remTimeBigStr =
                '$dayPrefix ${reminderAt.hour.toString().padLeft(2, '0')}:${reminderAt.minute.toString().padLeft(2, '0')}';

            Future<void> openTimeWheel() async {
              final initOffset = remDayObj.isBefore(baseDayObj) ? -1 : 0;
              final picked = await showWheelTimePicker(
                ctx,
                initialHour: reminderAt.hour,
                initialMinute: reminderAt.minute,
                initialDayOffset: initOffset,
                showDayOffsetToggle: true,
              );
              if (picked == null) return;
              final targetDay = baseDayObj.add(
                Duration(days: picked.dayOffset),
              );
              setModalState(() {
                reminderEnabled = true;
                reminderAt = DateTime(
                  targetDay.year,
                  targetDay.month,
                  targetDay.day,
                  picked.hour,
                  picked.minute,
                );
              });
            }

            return SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + padBottom),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            existing == null ? '添加標籤 · $key' : '編輯標籤 · $key',
                            style: const TextStyle(
                              fontSize: 17,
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
                      const SizedBox(height: 6),
                      const Text(
                        '選擇快速標籤或自行輸入標題：',
                        style: TextStyle(fontSize: 12, color: Color(0xFF9CA3AF)),
                      ),
                      const SizedBox(height: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 76),
                        child: SingleChildScrollView(
                          physics: const BouncingScrollPhysics(),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: orderedQuickTags.map((tag) {
                              final isChosen = selectedTagId == tag.id ||
                                  titleCtrl.text.trim() == tag.name;
                              return GestureDetector(
                                onTap: () {
                                  setModalState(() {
                                    selectedTagId = tag.id;
                                    selectedColor = tag.colorValue;
                                    titleCtrl.text = tag.name;
                                  });
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isChosen
                                        ? Color(tag.colorValue)
                                        : Color(tag.colorValue)
                                            .withValues(alpha: 0.28),
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                      color: isChosen
                                          ? Colors.white
                                          : Colors.white.withValues(alpha: 0.18),
                                      width: isChosen ? 1.5 : 1,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (isChosen) ...[
                                        const Icon(Icons.check,
                                            size: 13, color: Colors.white),
                                        const SizedBox(width: 4),
                                      ],
                                      Text(
                                        tag.name,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: titleCtrl,
                        onChanged: (_) =>
                            setModalState(() => selectedTagId = null),
                        decoration: InputDecoration(
                          labelText: '標籤標題',
                          hintText: '例如：聚會、通知1、備註2',
                          filled: true,
                          fillColor: const Color(0xFF1C1C1C),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: _presetTagColors.map((c) {
                          final selected = c == selectedColor;
                          return GestureDetector(
                            onTap: () =>
                                setModalState(() => selectedColor = c),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 120),
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: Color(c),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: selected
                                      ? Colors.white
                                      : Colors.white.withValues(alpha: 0.18),
                                  width: selected ? 2.5 : 1,
                                ),
                                boxShadow: selected
                                    ? [
                                        BoxShadow(
                                          color: Colors.white
                                              .withValues(alpha: 0.55),
                                          blurRadius: 6,
                                          spreadRadius: 1,
                                        ),
                                      ]
                                    : null,
                              ),
                              child: selected
                                  ? const Icon(Icons.check,
                                      size: 16, color: Colors.white)
                                  : null,
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: noteCtrl,
                        maxLines: 2,
                        decoration: InputDecoration(
                          labelText: '備註（選填）',
                          filled: true,
                          fillColor: const Color(0xFF1C1C1C),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () async {
                          if (!reminderEnabled) {
                            setModalState(() => reminderEnabled = true);
                          }
                          await openTimeWheel();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF181818),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: reminderEnabled
                                  ? const Color(0xFF3B82F6)
                                      .withValues(alpha: 0.6)
                                  : const Color(0xFF262626),
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      '開啟本地通知提醒',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.white,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      reminderEnabled
                                          ? '⏰ $remTimeBigStr'
                                          : '不發送本地通知',
                                      style: TextStyle(
                                        fontSize: reminderEnabled ? 18 : 13,
                                        fontWeight: reminderEnabled
                                            ? FontWeight.w700
                                            : FontWeight.normal,
                                        color: reminderEnabled
                                            ? const Color(0xFF60A5FA)
                                            : const Color(0xFF9CA3AF),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Switch(
                                value: reminderEnabled,
                                onChanged: (v) async {
                                  setModalState(() => reminderEnabled = v);
                                  if (v) {
                                    await openTimeWheel();
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          icon: const Icon(Icons.check),
                          label: const Text('儲存標籤'),
                          onPressed: () async {
                            final title = titleCtrl.text.trim();
                            if (title.isEmpty) {
                              showCenterToast(ctx, '請輸入或選擇標籤標題');
                              return;
                            }
                            final notifId = existing?.notificationId ??
                                await StorageService.instance
                                    .allocateNotificationId();
                            final item = DayTagEntry(
                              id: existing?.id ??
                                  DateTime.now()
                                      .microsecondsSinceEpoch
                                      .toString(),
                              dateKey: key,
                              title: title,
                              note: noteCtrl.text.trim(),
                              tagId: selectedTagId,
                              colorValue: selectedColor,
                              reminderEnabled: reminderEnabled,
                              reminderAt: reminderEnabled ? reminderAt : null,
                              notificationId: notifId,
                            );
                            if (ctx.mounted) Navigator.pop(ctx, item);
                          },
                        ),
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

    if (result == null) return;

    // Ensure preset tag exists and stays synced in name & color
    var savedEntry = result;
    final originalTitle = existing?.title ?? result.title;
    final originalTagId = existing?.tagId ?? result.tagId;

    final nowTs = DateTime.now().microsecondsSinceEpoch;
    final presetIdx = _tags.indexWhere(
      (t) =>
          (originalTagId != null && t.id == originalTagId) ||
          t.name == originalTitle ||
          t.name == result.title,
    );
    if (presetIdx >= 0) {
      final updatedPreset = _tags.removeAt(presetIdx).copyWith(
            name: result.title,
            colorValue: result.colorValue,
            lastActiveAt: nowTs,
          );
      _tags.insert(0, updatedPreset);
      savedEntry = result.copyWith(tagId: updatedPreset.id);
    } else {
      final newPreset = QuickTag(
        id: 'tag_$nowTs',
        name: result.title,
        colorValue: result.colorValue,
        lastActiveAt: nowTs,
      );
      _tags.insert(0, newPreset);
      savedEntry = result.copyWith(tagId: newPreset.id);
    }
    await StorageService.instance.saveTags(_tags);

    // Sync color, note, reminder (enable/disable + relative time), and title across ALL dates with this same tag
    final srcBaseDate = DateTime.parse(savedEntry.dateKey);
    final Duration? relReminderOffset =
        (savedEntry.reminderEnabled && savedEntry.reminderAt != null)
            ? savedEntry.reminderAt!.difference(srcBaseDate)
            : null;

    final List<DayTagEntry> toReschedule = [];
    setState(() {
      final idx = _entries.indexWhere((e) => e.id == savedEntry.id);
      if (idx >= 0) {
        _entries[idx] = savedEntry;
      } else {
        _entries.add(savedEntry);
      }
      toReschedule.add(savedEntry);

      for (int i = 0; i < _entries.length; i++) {
        final other = _entries[i];
        if (other.id == savedEntry.id) continue;
        final isSameTag = (originalTagId != null &&
                other.tagId == originalTagId) ||
            other.title == originalTitle ||
            (savedEntry.tagId != null && other.tagId == savedEntry.tagId);
        if (!isSameTag) continue;

        final otherBase = DateTime.parse(other.dateKey);
        final syncedReminder =
            (savedEntry.reminderEnabled && relReminderOffset != null)
                ? otherBase.add(relReminderOffset)
                : null;

        final updatedOther = other.copyWith(
          title: savedEntry.title,
          tagId: savedEntry.tagId,
          colorValue: savedEntry.colorValue,
          note: savedEntry.note,
          reminderEnabled: savedEntry.reminderEnabled,
          reminderAt: syncedReminder,
        );
        _entries[i] = updatedOther;
        toReschedule.add(updatedOther);
      }
    });

    await StorageService.instance.saveTagEntries(_entries);
    for (final item in toReschedule) {
      await NotificationService.instance.scheduleTagReminder(item);
    }
  }

  // ==================== (b) 複製標籤（單日 / 連續多選多天）====================
  Future<void> _openMultiDateCopyDialog(DayTagEntry source) async {
    DateTime pickerMonth = DateTime(_focusedMonth.year, _focusedMonth.month);
    final Set<String> selectedKeys = {};

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            final first = DateTime(pickerMonth.year, pickerMonth.month, 1);
            final leadingBlanks = first.weekday % 7;
            final daysInMonth =
                DateTime(pickerMonth.year, pickerMonth.month + 1, 0).day;
            final cellCount = ((leadingBlanks + daysInMonth) / 7).ceil() * 7;
            final cells = List.generate(cellCount, (i) {
              final d = i - leadingBlanks + 1;
              if (d < 1 || d > daysInMonth) return null;
              return DateTime(pickerMonth.year, pickerMonth.month, d);
            });

            return AlertDialog(
              title: Text('複製「${source.title}」到多選日期'),
              content: SizedBox(
                width: 340,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.chevron_left),
                          onPressed: () => setDlgState(() {
                            pickerMonth = DateTime(
                                pickerMonth.year, pickerMonth.month - 1);
                          }),
                        ),
                        Text(
                          _monthTitle(pickerMonth),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        IconButton(
                          icon: const Icon(Icons.chevron_right),
                          onPressed: () => setDlgState(() {
                            pickerMonth = DateTime(
                                pickerMonth.year, pickerMonth.month + 1);
                          }),
                        ),
                      ],
                    ),
                    Row(
                      children: const ['日', '一', '二', '三', '四', '五', '六']
                          .map((w) => Expanded(
                                child: Center(
                                  child: Text(
                                    w,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFF9CA3AF),
                                    ),
                                  ),
                                ),
                              ))
                          .toList(),
                    ),
                    const SizedBox(height: 6),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: cells.length,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 7,
                        mainAxisSpacing: 4,
                        crossAxisSpacing: 4,
                      ),
                      itemBuilder: (_, idx) {
                        final dt = cells[idx];
                        if (dt == null) return const SizedBox.shrink();
                        final key = _dateKey(dt);
                        final picked = selectedKeys.contains(key);
                        return GestureDetector(
                          onTap: () {
                            setDlgState(() {
                              if (picked) {
                                selectedKeys.remove(key);
                              } else {
                                selectedKeys.add(key);
                              }
                            });
                          },
                          child: Container(
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: picked
                                  ? Color(source.colorValue)
                                  : const Color(0xFF1B1B1B),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: picked
                                    ? Colors.white
                                    : const Color(0xFF2C2C2C),
                              ),
                            ),
                            child: Text(
                              '${dt.day}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: picked
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '已選擇 ${selectedKeys.length} 天（可切換月份繼續連選）',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF9CA3AF),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: selectedKeys.isEmpty
                      ? null
                      : () async {
                          await _copyEntryToDateKeys(source, selectedKeys);
                          if (ctx.mounted) Navigator.pop(ctx);
                        },
                  child: Text('貼上到 ${selectedKeys.length} 天'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // ==================== (c) 複製至固定月份的某天（週期 / 批量排班）====================
  Future<void> _openRecurringCopyDialog(DayTagEntry source) async {
    final now = DateTime.now();
    final List<DateTime> monthOptions = List.generate(
      12,
      (i) => DateTime(now.year, now.month + i, 1),
    );
    final Set<int> selectedMonthIndices = {0};
    bool byWeekday = false;
    final srcDate = DateTime.parse(source.dateKey);
    final Set<int> selectedDaysOfMonth = {srcDate.day};
    final Set<int> selectedWeekdays = {srcDate.weekday % 7};

    Set<String> computeTargetKeys() {
      final Set<String> keys = {};
      for (final mIdx in selectedMonthIndices) {
        final mStart = monthOptions[mIdx];
        final daysInMonth = DateTime(mStart.year, mStart.month + 1, 0).day;
        for (int d = 1; d <= daysInMonth; d++) {
          final dt = DateTime(mStart.year, mStart.month, d);
          if (!byWeekday) {
            if (selectedDaysOfMonth.contains(d)) keys.add(_dateKey(dt));
          } else {
            if (selectedWeekdays.contains(dt.weekday % 7)) {
              keys.add(_dateKey(dt));
            }
          }
        }
      }
      return keys;
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            final targets = computeTargetKeys();
            return AlertDialog(
              title: Text('批量複製「${source.title}」'),
              content: SizedBox(
                width: 350,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '1. 選擇目標月份（可複選）：',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: monthOptions.asMap().entries.map((entry) {
                          final idx = entry.key;
                          final dt = entry.value;
                          final sel = selectedMonthIndices.contains(idx);
                          return FilterChip(
                            label: Text('${dt.year}/${dt.month}月',
                                style: const TextStyle(fontSize: 11)),
                            selected: sel,
                            onSelected: (v) {
                              setDlgState(() {
                                if (v) {
                                  selectedMonthIndices.add(idx);
                                } else {
                                  selectedMonthIndices.remove(idx);
                                }
                              });
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        '2. 選擇排班規則：',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: ChoiceChip(
                              label: const Text('每月特定日期'),
                              selected: !byWeekday,
                              onSelected: (_) =>
                                  setDlgState(() => byWeekday = false),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: ChoiceChip(
                              label: const Text('每週固定星期'),
                              selected: byWeekday,
                              onSelected: (_) =>
                                  setDlgState(() => byWeekday = true),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (!byWeekday)
                        Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: List.generate(31, (i) => i + 1).map((d) {
                            final sel = selectedDaysOfMonth.contains(d);
                            return GestureDetector(
                              onTap: () => setDlgState(() {
                                if (sel) {
                                  selectedDaysOfMonth.remove(d);
                                } else {
                                  selectedDaysOfMonth.add(d);
                                }
                              }),
                              child: Container(
                                width: 34,
                                height: 30,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: sel
                                      ? Color(source.colorValue)
                                      : const Color(0xFF1D1D1D),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: sel
                                        ? Colors.white
                                        : const Color(0xFF2D2D2D),
                                  ),
                                ),
                                child: Text('$d',
                                    style: const TextStyle(fontSize: 12)),
                              ),
                            );
                          }).toList(),
                        )
                      else
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: List.generate(7, (wd) {
                            final sel = selectedWeekdays.contains(wd);
                            return FilterChip(
                              label: Text(_weekdayNames[wd]),
                              selected: sel,
                              onSelected: (v) {
                                setDlgState(() {
                                  if (v) {
                                    selectedWeekdays.add(wd);
                                  } else {
                                    selectedWeekdays.remove(wd);
                                  }
                                });
                              },
                            );
                          }).toList(),
                        ),
                      const SizedBox(height: 10),
                      Text(
                        '預計複製至 ${targets.length} 個日期',
                        style: const TextStyle(
                            fontSize: 12, color: Color(0xFF60A5FA)),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: targets.isEmpty
                      ? null
                      : () async {
                          await _copyEntryToDateKeys(source, targets);
                          if (ctx.mounted) Navigator.pop(ctx);
                        },
                  child: Text('批量複製 (${targets.length})'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _copyEntryToDateKeys(
    DayTagEntry source,
    Iterable<String> targetKeys,
  ) async {
    int added = 0;
    for (final key in targetKeys) {
      final nid = await StorageService.instance.allocateNotificationId();
      DateTime? shiftedReminder;
      if (source.reminderEnabled && source.reminderAt != null) {
        final srcBase = DateTime.parse(source.dateKey);
        final tgtBase = DateTime.parse(key);
        shiftedReminder = source.reminderAt!.add(tgtBase.difference(srcBase));
      }

      final copy = DayTagEntry(
        id: '${DateTime.now().microsecondsSinceEpoch}_$added',
        dateKey: key,
        title: source.title,
        note: source.note,
        tagId: source.tagId,
        colorValue: source.colorValue,
        reminderEnabled: source.reminderEnabled,
        reminderAt: shiftedReminder,
        notificationId: nid,
      );
      _entries.add(copy);
      await NotificationService.instance.scheduleTagReminder(copy);
      added++;
    }
    _promoteTagInMemory(tagId: source.tagId, name: source.title);
    await StorageService.instance.saveTagEntries(_entries);
    await StorageService.instance.saveTags(_tags);
    if (mounted) {
      setState(() {});
      showCenterToast(context, '已將「${source.title}」複製到 $added 個日期');
    }
  }

  // ==================== (d) 刪除標籤（當天 / 永久刪除 / 全部相同名稱二次確認）====================
  Future<void> _deleteSingleEntry(DayTagEntry entry) async {
    setState(() {
      _entries.removeWhere((e) => e.id == entry.id);
    });
    await StorageService.instance.saveTagEntries(_entries);
    await NotificationService.instance.cancelNotification(entry.notificationId);
  }

  Future<void> _confirmPermanentlyDeleteTag(DayTagEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('確認永久刪除標籤'),
        content: Text(
          '確定要永久刪除標籤「${entry.title}」嗎？\n（將從常用標籤列表中永久移除，並刪除此筆標籤與提醒，無法復原）',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('確認永久刪除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() {
      _entries.removeWhere((e) => e.id == entry.id);
      _tags.removeWhere(
        (t) => t.id == entry.tagId || t.name == entry.title,
      );
    });
    await StorageService.instance.saveTagEntries(_entries);
    await StorageService.instance.saveTags(_tags);
    await NotificationService.instance.cancelNotification(entry.notificationId);
    if (mounted) {
      showCenterToast(context, '已永久刪除標籤「${entry.title}」');
    }
  }

  Future<void> _confirmDeleteAllSameTitle(String title, int count) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('確認批量刪除'),
        content: Text(
          '確定要刪除全部 $count 筆「$title」標籤嗎？\n（此操作將一併清除所有同款排班與其提醒，無法復原）',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('確認全部刪除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final toRemove = _entries.where((e) => e.title == title).toList();
    setState(() {
      _entries.removeWhere((e) => e.title == title);
    });
    await StorageService.instance.saveTagEntries(_entries);
    for (final ev in toRemove) {
      await NotificationService.instance.cancelNotification(ev.notificationId);
    }
    if (mounted) {
      showCenterToast(context, '已刪除全部 ${toRemove.length} 筆「$title」');
    }
  }

  // ==================== 管理當天標籤（與操作選單相同大小，返回自動回到此頁）====================
  Future<void> _openTagManager() async {
    while (mounted) {
      final selectedEntry = await showModalBottomSheet<DayTagEntry?>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (ctx) {
          return StatefulBuilder(
            builder: (ctx, setSheetState) {
              final navPad = MediaQuery.of(ctx).viewPadding.bottom;
              final dayEntries = _entriesForDay(_selectedDate);

              return SafeArea(
                top: false,
                child: SizedBox(
                  height: 345 + navPad,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + navPad),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              '管理標籤（${_selectedDate.month}/${_selectedDate.day}）',
                              style: const TextStyle(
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
                        const Divider(color: Color(0xFF242424), height: 1),
                        const SizedBox(height: 8),
                        Expanded(
                          child: dayEntries.isEmpty
                              ? Center(
                                  child: Text(
                                    '${_selectedDate.month}/${_selectedDate.day} 目前沒有標籤',
                                    style: const TextStyle(
                                      fontSize: 15,
                                      color: Color(0xFF6B7280),
                                    ),
                                  ),
                                )
                              : ListView.builder(
                                  itemCount: dayEntries.length,
                                  itemBuilder: (_, idx) {
                                    final entry = dayEntries[idx];
                                    final rem = entry.reminderAt;
                                    String? remText;
                                    if (entry.reminderEnabled && rem != null) {
                                      final base =
                                          DateTime.parse(entry.dateKey);
                                      final isPrevDay = DateTime(
                                              rem.year, rem.month, rem.day)
                                          .isBefore(DateTime(
                                              base.year, base.month, base.day));
                                      final hhmm =
                                          '${rem.hour.toString().padLeft(2, '0')}:${rem.minute.toString().padLeft(2, '0')}';
                                      remText =
                                          isPrevDay ? '⏰ 前一天 $hhmm' : '⏰ $hhmm';
                                    }
                                    final noteText = entry.note.trim();

                                    return Container(
                                      margin: const EdgeInsets.only(bottom: 8),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF181818),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: Color(entry.colorValue),
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: InkWell(
                                              borderRadius:
                                                  const BorderRadius.horizontal(
                                                left: Radius.circular(12),
                                              ),
                                              onTap: () =>
                                                  Navigator.pop(ctx, entry),
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 12,
                                                  vertical: 11,
                                                ),
                                                child: Row(
                                                  children: [
                                                    Container(
                                                      width: 14,
                                                      height: 14,
                                                      decoration: BoxDecoration(
                                                        color: Color(
                                                            entry.colorValue),
                                                        shape: BoxShape.circle,
                                                      ),
                                                    ),
                                                    const SizedBox(width: 8),
                                                    Text(
                                                      entry.title,
                                                      style: const TextStyle(
                                                        fontSize: 14,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color: Colors.white,
                                                      ),
                                                    ),
                                                    const SizedBox(width: 10),
                                                    Expanded(
                                                      child: (remText != null ||
                                                              noteText
                                                                  .isNotEmpty)
                                                          ? Column(
                                                              crossAxisAlignment:
                                                                  CrossAxisAlignment
                                                                      .start,
                                                              mainAxisSize:
                                                                  MainAxisSize
                                                                      .min,
                                                              children: [
                                                                if (remText !=
                                                                    null)
                                                                  Text(
                                                                    remText,
                                                                    maxLines: 1,
                                                                    overflow:
                                                                        TextOverflow
                                                                            .ellipsis,
                                                                    style:
                                                                        const TextStyle(
                                                                      fontSize:
                                                                          14,
                                                                      fontWeight:
                                                                          FontWeight
                                                                              .w500,
                                                                      color: Color(
                                                                          0xFFFBBF24),
                                                                    ),
                                                                  ),
                                                                if (remText !=
                                                                        null &&
                                                                    noteText
                                                                        .isNotEmpty)
                                                                  const SizedBox(
                                                                      height:
                                                                          2),
                                                                if (noteText
                                                                    .isNotEmpty)
                                                                  Text(
                                                                    noteText,
                                                                    maxLines: 1,
                                                                    overflow:
                                                                        TextOverflow
                                                                            .ellipsis,
                                                                    style:
                                                                        const TextStyle(
                                                                      fontSize:
                                                                          14,
                                                                      color: Color(
                                                                          0xFFD1D5DB),
                                                                    ),
                                                                  ),
                                                              ],
                                                            )
                                                          : const SizedBox
                                                              .shrink(),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                          IconButton(
                                            visualDensity:
                                                VisualDensity.compact,
                                            tooltip:
                                                '從 ${_selectedDate.month}/${_selectedDate.day} 移除',
                                            icon: const Icon(
                                              Icons.delete_outline,
                                              size: 20,
                                              color: Color(0xFFEF4444),
                                            ),
                                            onPressed: () async {
                                              await NotificationService.instance
                                                  .cancelNotification(
                                                      entry.notificationId);
                                              setState(() {
                                                _entries.removeWhere(
                                                    (e) => e.id == entry.id);
                                              });
                                              setSheetState(() {});
                                              await StorageService.instance
                                                  .saveTagEntries(_entries);
                                            },
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                                ),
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

      if (!mounted || selectedEntry == null) break;
      await _openTagActionMenu(selectedEntry);
    }
  }

  Future<void> _openBackupDialog() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        final navPad = MediaQuery.of(ctx).viewPadding.bottom;
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(20, 20, 20, 28 + navPad),
            child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '本地 JSON 備份與還原',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              const Text(
                '所有自訂標籤、排班與提醒、以及 S&P 500 自選設定皆儲存在本機，可離線匯出或還原。',
                style: TextStyle(fontSize: 12, color: Color(0xFF9CA3AF)),
              ),
              const SizedBox(height: 16),
              if (!kIsWeb)
                ListTile(
                  leading: const Icon(Icons.share, color: Color(0xFF60A5FA)),
                  title: const Text('匯出 JSON 備份檔案（分享 / 儲存）'),
                  onTap: () async {
                    final jsonStr =
                        await StorageService.instance.exportFullBackupJson();
                    final dir = await getTemporaryDirectory();
                    final file = File(
                      '${dir.path}/oled_calendar_backup_${_dateKey(DateTime.now())}.json',
                    );
                    await file.writeAsString(jsonStr);
                    if (ctx.mounted) Navigator.pop(ctx);
                    await SharePlus.instance.share(
                      ShareParams(
                        files: [XFile(file.path)],
                        text: 'OLED 行事曆 & S&P 500 備份檔',
                      ),
                    );
                  },
                ),
              ListTile(
                leading: const Icon(Icons.copy, color: Color(0xFF34D399)),
                title: const Text('複製備份 JSON 到剪貼簿'),
                onTap: () async {
                  final jsonStr =
                      await StorageService.instance.exportFullBackupJson();
                  await Clipboard.setData(ClipboardData(text: jsonStr));
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (mounted) {
                    showCenterToast(context, '已複製完整 JSON 備份到剪貼簿');
                  }
                },
              ),
              ListTile(
                leading: const Icon(Icons.file_open, color: Color(0xFFFBBF24)),
                title: const Text('從 JSON 檔案匯入還原'),
                onTap: () async {
                  final files = await FilePicker.pickFiles(
                    type: FileType.custom,
                    allowedExtensions: ['json', 'txt'],
                  );
                  if (files.isEmpty || files.first.path == null) return;
                  final content = await File(files.first.path!).readAsString();
                  try {
                    await StorageService.instance.importFullBackupJson(content);
                    await _loadAll();
                    for (final ev in _entries) {
                      await NotificationService.instance
                          .scheduleTagReminder(ev);
                    }
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (mounted) {
                      showCenterToast(context, '已從 JSON 檔案成功還原資料');
                    }
                  } catch (e) {
                    if (mounted) {
                      showCenterToast(context, '匯入失敗：$e');
                    }
                  }
                },
              ),
              ListTile(
                leading: const Icon(Icons.paste, color: Color(0xFFA78BFA)),
                title: const Text('貼上 JSON 文字還原'),
                onTap: () async {
                  Navigator.pop(ctx);
                  await _openPasteJsonImportDialog();
                },
              ),
            ],
          ),
          ),
        );
      },
    );
  }

  Future<void> _openPasteJsonImportDialog() async {
    final ctrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('貼上備份 JSON'),
          content: TextField(
            controller: ctrl,
            maxLines: 8,
            decoration: const InputDecoration(
              hintText: '{"version": 3, ...}',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () async {
                try {
                  jsonDecode(ctrl.text);
                  await StorageService.instance.importFullBackupJson(ctrl.text);
                  await _loadAll();
                  for (final ev in _entries) {
                    await NotificationService.instance.scheduleTagReminder(ev);
                  }
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (mounted) {
                    showCenterToast(context, 'JSON 還原成功');
                  }
                } catch (e) {
                  if (mounted) {
                    showCenterToast(context, '格式錯誤：$e');
                  }
                }
              },
              child: const Text('匯入'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    final days = _buildGridDays();
    final selectedKey = _dateKey(_selectedDate);
    final selectedEntries = _entriesForDay(_selectedDate);
    final todayKey = _dateKey(DateTime.now());

    // Preset tags not yet placed on the selected day
    final unusedPresetTags = _tags.where((tag) {
      return !selectedEntries.any(
        (e) => e.tagId == tag.id || e.title == tag.name,
      );
    }).toList();

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 48,
        titleSpacing: 6,
        title: Row(
          children: [
            IconButton(
              icon: const Icon(Icons.chevron_left),
              onPressed: _prevMonth,
              tooltip: '上個月',
            ),
            Text(
              _monthTitle(_focusedMonth),
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
              ),
            ),
            IconButton(
              icon: const Icon(Icons.chevron_right),
              onPressed: _nextMonth,
              tooltip: '下個月',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: _jumpToToday,
            child: const Text('今天', style: TextStyle(color: Color(0xFF60A5FA))),
          ),
          IconButton(
            icon: const Icon(Icons.save_alt_rounded),
            tooltip: '匯出 / 匯入 JSON 備份',
            onPressed: _openBackupDialog,
          ),
        ],
      ),
      body: Column(
        children: [
          // Weekday Header (Sunday to Saturday, Sunday in red)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Row(
              children: const [
                _WeekdayLabel('週日', color: Color(0xFFEF4444)),
                _WeekdayLabel('週一'),
                _WeekdayLabel('週二'),
                _WeekdayLabel('週三'),
                _WeekdayLabel('週四'),
                _WeekdayLabel('週五'),
                _WeekdayLabel('週六', color: Color(0xFF94A3B8)),
              ],
            ),
          ),

          // Calendar Grid (current month only, tall cells showing 3+ full tags clearly)
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final rowCount = (days.length / 7).ceil();
                final cellW = (constraints.maxWidth - 4) / 7;
                final cellH = (constraints.maxHeight - 4) / rowCount;
                final aspect = cellH > 0 ? cellW / cellH : 0.65;

                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: GridView.builder(
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: days.length,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 7,
                      childAspectRatio: aspect,
                    ),
                    itemBuilder: (context, index) {
                      final dt = days[index];
                      if (dt == null) {
                        return Container(
                          margin: const EdgeInsets.all(1),
                          decoration: BoxDecoration(
                            color: const Color(0xFF030303),
                            borderRadius: BorderRadius.circular(7),
                          ),
                        );
                      }

                      final key = _dateKey(dt);
                      final isSunday = dt.weekday == DateTime.sunday;
                      final isToday = key == todayKey;
                      final isSelected = key == selectedKey;
                      final dayEntries = _entriesForDay(dt);
                      final hasReminder =
                          dayEntries.any((e) => e.reminderEnabled);
                      final shownEntries = dayEntries.take(4).toList();
                      final extraCount =
                          dayEntries.length - shownEntries.length;

                      Color dayTextColor;
                      if (isSunday) {
                        dayTextColor = const Color(0xFFEF4444);
                      } else if (dt.weekday == DateTime.saturday) {
                        dayTextColor = const Color(0xFFCBD5E1);
                      } else {
                        dayTextColor = Colors.white;
                      }

                      return GestureDetector(
                        onTap: () => setState(() => _selectedDate = dt),
                        child: Container(
                          margin: const EdgeInsets.all(1),
                          padding: const EdgeInsets.fromLTRB(2, 2, 2, 2),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? const Color(0xFF172554).withValues(alpha: 0.45)
                                : const Color(0xFF070707),
                            borderRadius: BorderRadius.circular(7),
                            border: Border.all(
                              color: isSelected
                                  ? const Color(0xFF60A5FA)
                                  : isToday
                                      ? const Color(0xFF10B981)
                                      : const Color(0xFF181818),
                              width: isSelected ? 1.4 : 0.7,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    '${dt.day}',
                                    style: TextStyle(
                                      fontSize: rowCount >= 6 ? 11 : 12,
                                      height: 1.05,
                                      fontWeight: isToday || isSelected
                                          ? FontWeight.bold
                                          : FontWeight.w500,
                                      color: dayTextColor,
                                    ),
                                  ),
                                  if (hasReminder) ...[
                                    const SizedBox(width: 2),
                                    Container(
                                      width: 5,
                                      height: 5,
                                      decoration: const BoxDecoration(
                                        color: Color(0xFFF59E0B),
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 1.5),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    ...shownEntries.map((ev) {
                                      return Flexible(
                                        child: Container(
                                          margin: const EdgeInsets.only(
                                            bottom: 1.5,
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 2,
                                            vertical: 1,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Color(ev.colorValue),
                                            borderRadius:
                                                BorderRadius.circular(4),
                                          ),
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Text(
                                              ev.title,
                                              maxLines: 1,
                                              textAlign: TextAlign.center,
                                              style: const TextStyle(
                                                fontSize: 9.5,
                                                height: 1.05,
                                                color: Colors.white,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        ),
                                      );
                                    }),
                                    if (extraCount > 0)
                                      Text(
                                        '+$extraCount',
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          fontSize: 8.5,
                                          height: 1.0,
                                          color: Color(0xFF9CA3AF),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),

          // Compact Bottom Tag Bar (never blocks calendar dates; tap active tag for edit/copy/batch/delete)
          Container(
            decoration: const BoxDecoration(
              color: Color(0xFF0A0A0A),
              border: Border(top: BorderSide(color: Color(0xFF1F1F1F))),
            ),
            padding: const EdgeInsets.fromLTRB(12, 7, 12, 9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Text(
                      '${_selectedDate.month}/${_selectedDate.day} 標籤：',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFD1D5DB),
                      ),
                    ),
                    const Spacer(),
                    InkWell(
                      onTap: () => _openTagEntryEditor(),
                      borderRadius: BorderRadius.circular(8),
                      child: const Padding(
                        padding:
                            EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        child: Row(
                          children: [
                            Icon(Icons.add_circle_outline,
                                size: 14, color: Color(0xFF34D399)),
                            SizedBox(width: 3),
                            Text(
                              '添加標籤',
                              style: TextStyle(
                                fontSize: 12,
                                color: Color(0xFF34D399),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      onTap: _openTagManager,
                      borderRadius: BorderRadius.circular(8),
                      child: const Padding(
                        padding:
                            EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        child: Row(
                          children: [
                            Icon(Icons.tune, size: 14, color: Color(0xFF60A5FA)),
                            SizedBox(width: 3),
                            Text(
                              '管理標籤',
                              style: TextStyle(
                                fontSize: 12,
                                color: Color(0xFF60A5FA),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                SizedBox(
                  height: 76,
                  width: double.infinity,
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        // Already-placed tags on selected day: tap to open (a)(b)(c)(d) menu!
                        ...selectedEntries.map((entry) {
                          return GestureDetector(
                            onTap: () => _openTagActionMenu(entry),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: Color(entry.colorValue),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: Colors.white,
                                  width: 1.4,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.check,
                                      size: 13, color: Colors.white),
                                  const SizedBox(width: 4),
                                  Text(
                                    entry.title,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white,
                                    ),
                                  ),
                                  if (entry.reminderEnabled) ...[
                                    const SizedBox(width: 3),
                                    const Icon(Icons.alarm,
                                        size: 12, color: Color(0xFFFBBF24)),
                                  ],
                                  const SizedBox(width: 3),
                                  const Icon(Icons.more_horiz,
                                      size: 14, color: Colors.white70),
                                ],
                              ),
                            ),
                          );
                        }),

                        // Unused preset tags (ordered by last modified / last used first)
                        ...unusedPresetTags.map((tag) {
                          return GestureDetector(
                            onTap: () => _quickAddPresetTag(tag),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: Color(tag.colorValue)
                                    .withValues(alpha: 0.35),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.16),
                                  width: 1,
                                ),
                              ),
                              child: Text(
                                tag.name,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WeekdayLabel extends StatelessWidget {
  final String text;
  final Color color;

  const _WeekdayLabel(this.text, {this.color = const Color(0xFF9CA3AF)});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Center(
        child: Text(
          text,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ),
    );
  }
}
