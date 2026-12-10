import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/calendar_models.dart';
import '../services/notification_service.dart';
import '../services/storage_service.dart';

class CalendarTab extends StatefulWidget {
  final int reloadToken;

  const CalendarTab({super.key, required this.reloadToken});

  @override
  State<CalendarTab> createState() => _CalendarTabState();
}

class _CalendarTabState extends State<CalendarTab> {
  static const List<int> _presetTagColors = [
    0xFF1E3A8A, // 深藍
    0xFF374151, // 深灰
    0xFF4B5563, // 中深灰
    0xFF065F46, // 深綠
    0xFF7F1D1D, // 深紅
    0xFF78350F, // 深琥珀
    0xFF4C1D95, // 深紫
    0xFF0F766E, // 深青
    0xFF831843, // 深莓紅
    0xFF1F2937, // 炭黑灰
  ];

  DateTime _focusedMonth = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime _selectedDate = DateTime(
    DateTime.now().year,
    DateTime.now().month,
    DateTime.now().day,
  );

  List<QuickTag> _tags = [];
  Map<String, List<String>> _dayTags = {};
  List<CalendarEventItem> _events = [];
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
    final tags = await StorageService.instance.loadTags();
    final dayTags = await StorageService.instance.loadDayTags();
    final events = await StorageService.instance.loadEvents();
    if (!mounted) return;
    setState(() {
      _tags = tags;
      _dayTags = dayTags;
      _events = events;
      _loading = false;
    });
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

  Future<void> _toggleTagOnSelectedDay(QuickTag tag) async {
    final key = _dateKey(_selectedDate);
    final current = List<String>.from(_dayTags[key] ?? const []);
    if (current.contains(tag.id)) {
      current.remove(tag.id);
    } else {
      current.add(tag.id);
    }
    setState(() {
      if (current.isEmpty) {
        _dayTags.remove(key);
      } else {
        _dayTags[key] = current;
      }
    });
    await StorageService.instance.saveDayTags(_dayTags);
  }

  List<DateTime> _buildGridDays() {
    final firstOfMonth = DateTime(_focusedMonth.year, _focusedMonth.month, 1);
    // DateTime.weekday: Mon=1..Sun=7 -> Sunday=0 offset
    final leadingDays = firstOfMonth.weekday % 7;
    final gridStart = firstOfMonth.subtract(Duration(days: leadingDays));
    return List.generate(42, (i) => gridStart.add(Duration(days: i)));
  }

  List<CalendarEventItem> _eventsForDay(DateTime dt) {
    final key = _dateKey(dt);
    return _events.where((e) => e.dateKey == key).toList();
  }

  QuickTag? _findTag(String id) {
    for (final t in _tags) {
      if (t.id == id) return t;
    }
    return null;
  }

  Future<void> _openEventEditor({
    DateTime? targetDate,
    CalendarEventItem? existing,
  }) async {
    final date = targetDate ?? _selectedDate;
    final key = existing?.dateKey ?? _dateKey(date);
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final noteCtrl = TextEditingController(text: existing?.note ?? '');
    bool reminderEnabled = existing?.reminderEnabled ?? true;
    DateTime reminderAt = existing?.reminderAt ??
        DateTime(date.year, date.month, date.day, 7, 30);

    final result = await showModalBottomSheet<CalendarEventItem?>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final padBottom = MediaQuery.of(ctx).viewInsets.bottom;
            final remDateStr =
                '${reminderAt.year}/${reminderAt.month.toString().padLeft(2, '0')}/${reminderAt.day.toString().padLeft(2, '0')} '
                '${reminderAt.hour.toString().padLeft(2, '0')}:${reminderAt.minute.toString().padLeft(2, '0')}';

            return Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + padBottom),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          existing == null ? '新增行程 · $key' : '編輯行程 · $key',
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
                    const SizedBox(height: 10),
                    TextField(
                      controller: titleCtrl,
                      autofocus: existing == null,
                      decoration: InputDecoration(
                        labelText: '行程標題',
                        hintText: '例如：早班報到、繳交報告...',
                        filled: true,
                        fillColor: const Color(0xFF1C1C1C),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: noteCtrl,
                      maxLines: 3,
                      decoration: InputDecoration(
                        labelText: '備註（選填）',
                        filled: true,
                        fillColor: const Color(0xFF1C1C1C),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('開啟本地推送提醒'),
                      subtitle: Text(
                        reminderEnabled ? '提醒時間：$remDateStr' : '不發送本地通知',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF9CA3AF),
                        ),
                      ),
                      value: reminderEnabled,
                      onChanged: (v) =>
                          setModalState(() => reminderEnabled = v),
                    ),
                    if (reminderEnabled) ...[
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ActionChip(
                            label: const Text('當天 07:30'),
                            onPressed: () {
                              final base = DateTime.parse(key);
                              setModalState(() {
                                reminderAt = DateTime(
                                    base.year, base.month, base.day, 7, 30);
                              });
                            },
                          ),
                          ActionChip(
                            label: const Text('前一天 21:00'),
                            onPressed: () {
                              final base = DateTime.parse(key)
                                  .subtract(const Duration(days: 1));
                              setModalState(() {
                                reminderAt = DateTime(
                                    base.year, base.month, base.day, 21, 0);
                              });
                            },
                          ),
                          ActionChip(
                            avatar: const Icon(Icons.edit_calendar, size: 16),
                            label: const Text('自訂日期時間'),
                            onPressed: () async {
                              final pickedDate = await showDatePicker(
                                context: ctx,
                                initialDate: reminderAt,
                                firstDate: DateTime(2020),
                                lastDate: DateTime(2035),
                              );
                              if (pickedDate == null || !ctx.mounted) return;
                              final pickedTime = await showTimePicker(
                                context: ctx,
                                initialTime: TimeOfDay.fromDateTime(reminderAt),
                              );
                              if (pickedTime == null) return;
                              setModalState(() {
                                reminderAt = DateTime(
                                  pickedDate.year,
                                  pickedDate.month,
                                  pickedDate.day,
                                  pickedTime.hour,
                                  pickedTime.minute,
                                );
                              });
                            },
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        icon: const Icon(Icons.check),
                        label: const Text('儲存行程'),
                        onPressed: () async {
                          final title = titleCtrl.text.trim();
                          if (title.isEmpty) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(content: Text('請輸入行程標題')),
                            );
                            return;
                          }
                          final notifId = existing?.notificationId ??
                              await StorageService.instance
                                  .allocateNotificationId();
                          final item = CalendarEventItem(
                            id: existing?.id ??
                                DateTime.now()
                                    .microsecondsSinceEpoch
                                    .toString(),
                            dateKey: key,
                            title: title,
                            note: noteCtrl.text.trim(),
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
            );
          },
        );
      },
    );

    if (result == null) return;

    setState(() {
      final idx = _events.indexWhere((e) => e.id == result.id);
      if (idx >= 0) {
        _events[idx] = result;
      } else {
        _events.add(result);
      }
    });
    await StorageService.instance.saveEvents(_events);
    await NotificationService.instance.scheduleEventReminder(result);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.reminderEnabled
                ? '已儲存「${result.title}」並排程本地通知'
                : '已儲存「${result.title}」',
          ),
        ),
      );
    }
  }

  Future<void> _deleteEvent(CalendarEventItem item) async {
    setState(() {
      _events.removeWhere((e) => e.id == item.id);
    });
    await StorageService.instance.saveEvents(_events);
    await NotificationService.instance.cancelNotification(item.notificationId);
  }

  Future<void> _openTagManager() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            Future<void> addOrEditTag([QuickTag? existing]) async {
              final nameCtrl =
                  TextEditingController(text: existing?.name ?? '');
              int pickedColor = existing?.colorValue ?? _presetTagColors.first;

              final saved = await showDialog<QuickTag>(
                context: ctx,
                builder: (innerCtx) {
                  return StatefulBuilder(
                    builder: (innerCtx, setInner) {
                      return AlertDialog(
                        title: Text(existing == null ? '新增快速標籤' : '編輯標籤'),
                        content: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextField(
                              controller: nameCtrl,
                              decoration: const InputDecoration(
                                labelText: '標籤名稱',
                                hintText: '例如：TS、休假、夜班',
                              ),
                            ),
                            const SizedBox(height: 14),
                            Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              children: _presetTagColors.map((c) {
                                final selected = c == pickedColor;
                                return GestureDetector(
                                  onTap: () => setInner(() => pickedColor = c),
                                  child: Container(
                                    width: 30,
                                    height: 30,
                                    decoration: BoxDecoration(
                                      color: Color(c),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: selected
                                            ? Colors.white
                                            : Colors.transparent,
                                        width: 2.5,
                                      ),
                                    ),
                                    child: selected
                                        ? const Icon(Icons.check,
                                            size: 16, color: Colors.white)
                                        : null,
                                  ),
                                );
                              }).toList(),
                            ),
                          ],
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(innerCtx),
                            child: const Text('取消'),
                          ),
                          FilledButton(
                            onPressed: () {
                              final name = nameCtrl.text.trim();
                              if (name.isEmpty) return;
                              Navigator.pop(
                                innerCtx,
                                QuickTag(
                                  id: existing?.id ??
                                      'tag_${DateTime.now().millisecondsSinceEpoch}',
                                  name: name,
                                  colorValue: pickedColor,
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

              if (saved == null) return;
              setState(() {
                final idx = _tags.indexWhere((t) => t.id == saved.id);
                if (idx >= 0) {
                  _tags[idx] = saved;
                } else {
                  _tags.add(saved);
                }
              });
              setDialogState(() {});
              await StorageService.instance.saveTags(_tags);
            }

            return AlertDialog(
              title: const Text('管理快速標籤'),
              content: SizedBox(
                width: double.maxFinite,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: _tags.length,
                        itemBuilder: (_, i) {
                          final tag = _tags[i];
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: CircleAvatar(
                              radius: 12,
                              backgroundColor: Color(tag.colorValue),
                            ),
                            title: Text(tag.name),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.edit, size: 18),
                                  onPressed: () => addOrEditTag(tag),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline,
                                      size: 18, color: Color(0xFFEF4444)),
                                  onPressed: () async {
                                    setState(() {
                                      _tags.removeWhere((t) => t.id == tag.id);
                                      _dayTags.forEach((_, list) {
                                        list.remove(tag.id);
                                      });
                                    });
                                    setDialogState(() {});
                                    await StorageService.instance
                                        .saveTags(_tags);
                                    await StorageService.instance
                                        .saveDayTags(_dayTags);
                                  },
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.add),
                        label: const Text('新增自訂標籤'),
                        onPressed: () => addOrEditTag(),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('完成'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _openBackupDialog() async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.all(20),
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
                '所有標籤、月曆排程、事件與自選股皆儲存在手機本地，無需網路即可完整匯出或還原。',
                style: TextStyle(fontSize: 12, color: Color(0xFF9CA3AF)),
              ),
              const SizedBox(height: 16),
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
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('已複製完整 JSON 備份到剪貼簿')),
                    );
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
                    for (final ev in _events) {
                      await NotificationService.instance
                          .scheduleEventReminder(ev);
                    }
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('已從 JSON 檔案成功還原資料')),
                      );
                    }
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('匯入失敗：$e')),
                      );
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
              hintText: '{"version": 1, ...}',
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
                  for (final ev in _events) {
                    await NotificationService.instance
                        .scheduleEventReminder(ev);
                  }
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('JSON 還原成功')),
                    );
                  }
                } catch (e) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('格式錯誤：$e')),
                    );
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
    final selectedTagIds = _dayTags[selectedKey] ?? const [];
    final dayEvents = _eventsForDay(_selectedDate);
    final todayKey = _dateKey(DateTime.now());

    return Scaffold(
      appBar: AppBar(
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
      floatingActionButton: FloatingActionButton(
        backgroundColor: const Color(0xFF2563EB),
        foregroundColor: Colors.white,
        onPressed: () => _openEventEditor(targetDate: _selectedDate),
        tooltip: '新增行程提醒',
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: [
          // Weekday Header (Sunday to Saturday, Sunday in red)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(
              children: const [
                _WeekdayLabel('日', color: Color(0xFFEF4444)),
                _WeekdayLabel('一'),
                _WeekdayLabel('二'),
                _WeekdayLabel('三'),
                _WeekdayLabel('四'),
                _WeekdayLabel('五'),
                _WeekdayLabel('六', color: Color(0xFF94A3B8)),
              ],
            ),
          ),

          // Calendar 6x7 Grid
          Expanded(
            flex: 5,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: GridView.builder(
                physics: const NeverScrollableScrollPhysics(),
                itemCount: days.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  childAspectRatio: 0.78,
                ),
                itemBuilder: (context, index) {
                  final dt = days[index];
                  final key = _dateKey(dt);
                  final inMonth = dt.month == _focusedMonth.month;
                  final isSunday = dt.weekday == DateTime.sunday;
                  final isToday = key == todayKey;
                  final isSelected = key == selectedKey;
                  final tagIds = _dayTags[key] ?? const [];
                  final hasEvents = _events.any((e) => e.dateKey == key);

                  Color dayTextColor;
                  if (isSunday) {
                    dayTextColor = const Color(0xFFEF4444);
                  } else if (dt.weekday == DateTime.saturday) {
                    dayTextColor = const Color(0xFFCBD5E1);
                  } else {
                    dayTextColor = Colors.white;
                  }
                  if (!inMonth) {
                    dayTextColor = dayTextColor.withValues(alpha: 0.30);
                  }

                  return GestureDetector(
                    onTap: () {
                      setState(() {
                        _selectedDate = dt;
                        if (dt.month != _focusedMonth.month ||
                            dt.year != _focusedMonth.year) {
                          _focusedMonth = DateTime(dt.year, dt.month);
                        }
                      });
                    },
                    onDoubleTap: () {
                      setState(() => _selectedDate = dt);
                      _openEventEditor(targetDate: dt);
                    },
                    child: Container(
                      margin: const EdgeInsets.all(1.5),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 3,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? const Color(0xFF172554).withValues(alpha: 0.55)
                            : const Color(0xFF0A0A0A),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: isSelected
                              ? const Color(0xFF60A5FA)
                              : isToday
                                  ? const Color(0xFF10B981)
                                  : const Color(0xFF1B1B1B),
                          width: isSelected ? 1.4 : 0.8,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '${dt.day}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: isToday || isSelected
                                      ? FontWeight.bold
                                      : FontWeight.w500,
                                  color: dayTextColor,
                                ),
                              ),
                              if (hasEvents)
                                Container(
                                  width: 5,
                                  height: 5,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFF59E0B),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Expanded(
                            child: SingleChildScrollView(
                              physics: const NeverScrollableScrollPhysics(),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: tagIds.take(3).map((tid) {
                                  final tag = _findTag(tid);
                                  if (tag == null) return const SizedBox();
                                  return Container(
                                    margin: const EdgeInsets.only(bottom: 2),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 3,
                                      vertical: 1,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Color(tag.colorValue),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      tag.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        fontSize: 9,
                                        height: 1.15,
                                        color: Colors.white,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),

          // Quick Tag Selector Bar + Selected Day Events
          Container(
            decoration: const BoxDecoration(
              color: Color(0xFF0A0A0A),
              border: Border(top: BorderSide(color: Color(0xFF202020))),
            ),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Text(
                      '快速標籤 · ${_selectedDate.month}/${_selectedDate.day}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFD1D5DB),
                      ),
                    ),
                    const Spacer(),
                    InkWell(
                      onTap: _openTagManager,
                      borderRadius: BorderRadius.circular(8),
                      child: const Padding(
                        padding:
                            EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        child: Row(
                          children: [
                            Icon(Icons.tune, size: 14, color: Color(0xFF60A5FA)),
                            SizedBox(width: 4),
                            Text(
                              '自訂標籤',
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
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: _tags.map((tag) {
                      final active = selectedTagIds.contains(tag.id);
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: GestureDetector(
                          onTap: () => _toggleTagOnSelectedDay(tag),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: active
                                  ? Color(tag.colorValue)
                                  : Color(tag.colorValue)
                                      .withValues(alpha: 0.35),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: active
                                    ? Colors.white
                                    : Colors.white.withValues(alpha: 0.15),
                                width: active ? 1.5 : 1,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (active) ...[
                                  const Icon(Icons.check,
                                      size: 13, color: Colors.white),
                                  const SizedBox(width: 4),
                                ],
                                Text(
                                  tag.name,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 112),
                  child: dayEvents.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.symmetric(vertical: 6),
                          child: Text(
                            '本日無行程，雙擊日期或點右下角「+」新增提醒',
                            style: TextStyle(
                              fontSize: 12,
                              color: Color(0xFF6B7280),
                            ),
                          ),
                        )
                      : ListView.separated(
                          shrinkWrap: true,
                          itemCount: dayEvents.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 6),
                          itemBuilder: (_, idx) {
                            final ev = dayEvents[idx];
                            final rem = ev.reminderAt;
                            final remText = (ev.reminderEnabled && rem != null)
                                ? '⏰ ${rem.month}/${rem.day} ${rem.hour.toString().padLeft(2, '0')}:${rem.minute.toString().padLeft(2, '0')}'
                                : '無提醒';
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF151515),
                                borderRadius: BorderRadius.circular(10),
                                border:
                                    Border.all(color: const Color(0xFF262626)),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          ev.title,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          ev.note.isNotEmpty
                                              ? '$remText · ${ev.note}'
                                              : remText,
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
                                  IconButton(
                                    icon: const Icon(Icons.edit_outlined,
                                        size: 18),
                                    onPressed: () =>
                                        _openEventEditor(existing: ev),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.delete_outline,
                                        size: 18, color: Color(0xFFEF4444)),
                                    onPressed: () => _deleteEvent(ev),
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
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ),
    );
  }
}
