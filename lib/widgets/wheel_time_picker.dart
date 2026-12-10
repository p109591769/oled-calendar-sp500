import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

class WheelTimeResult {
  final int hour;
  final int minute;
  final int dayOffset; // 0 = 當天, -1 = 前一天

  const WheelTimeResult({
    required this.hour,
    required this.minute,
    this.dayOffset = 0,
  });
}

Future<WheelTimeResult?> showWheelTimePicker(
  BuildContext context, {
  required int initialHour,
  required int initialMinute,
  int initialDayOffset = 0,
  bool showDayOffsetToggle = false,
}) async {
  int selectedHour = initialHour.clamp(0, 23);
  int selectedMinute = initialMinute.clamp(0, 59);
  int selectedDayOffset = initialDayOffset;

  final hourCtrl = FixedExtentScrollController(initialItem: selectedHour);
  final minCtrl = FixedExtentScrollController(initialItem: selectedMinute);

  final result = await showModalBottomSheet<WheelTimeResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: const Color(0xFF101010),
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          final navPad = MediaQuery.of(ctx).viewPadding.bottom;
          return SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, 14, 16, 20 + navPad),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text(
                          '取消',
                          style: TextStyle(color: Color(0xFF9CA3AF)),
                        ),
                      ),
                      const Spacer(),
                      const Text(
                        '選擇提醒時間',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () => Navigator.pop(
                          ctx,
                          WheelTimeResult(
                            hour: selectedHour,
                            minute: selectedMinute,
                            dayOffset: selectedDayOffset,
                          ),
                        ),
                        child: const Text(
                          '確定',
                          style: TextStyle(
                            color: Color(0xFF60A5FA),
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (showDayOffsetToggle) ...[
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        ChoiceChip(
                          label: const Text('當天'),
                          selected: selectedDayOffset == 0,
                          onSelected: (_) =>
                              setSheetState(() => selectedDayOffset = 0),
                        ),
                        const SizedBox(width: 12),
                        ChoiceChip(
                          label: const Text('前一天'),
                          selected: selectedDayOffset == -1,
                          onSelected: (_) =>
                              setSheetState(() => selectedDayOffset = -1),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 190,
                    child: Row(
                      children: [
                        Expanded(
                          child: CupertinoPicker(
                            scrollController: hourCtrl,
                            itemExtent: 46,
                            looping: true,
                            selectionOverlay: Container(
                              decoration: const BoxDecoration(
                                border: Border.symmetric(
                                  horizontal: BorderSide(
                                    color: Color(0xFF2A2A2A),
                                  ),
                                ),
                              ),
                            ),
                            onSelectedItemChanged: (idx) =>
                                setSheetState(() => selectedHour = idx),
                            children: List.generate(24, (h) {
                              final active = h == selectedHour;
                              return Center(
                                child: Text(
                                  h.toString().padLeft(2, '0'),
                                  style: TextStyle(
                                    fontSize: active ? 28 : 22,
                                    fontWeight: active
                                        ? FontWeight.bold
                                        : FontWeight.w500,
                                    color: active
                                        ? Colors.white
                                        : const Color(0xFF6B7280),
                                  ),
                                ),
                              );
                            }),
                          ),
                        ),
                        const Text(
                          ':',
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF6B7280),
                          ),
                        ),
                        Expanded(
                          child: CupertinoPicker(
                            scrollController: minCtrl,
                            itemExtent: 46,
                            looping: true,
                            selectionOverlay: Container(
                              decoration: const BoxDecoration(
                                border: Border.symmetric(
                                  horizontal: BorderSide(
                                    color: Color(0xFF2A2A2A),
                                  ),
                                ),
                              ),
                            ),
                            onSelectedItemChanged: (idx) =>
                                setSheetState(() => selectedMinute = idx),
                            children: List.generate(60, (m) {
                              final active = m == selectedMinute;
                              return Center(
                                child: Text(
                                  m.toString().padLeft(2, '0'),
                                  style: TextStyle(
                                    fontSize: active ? 28 : 22,
                                    fontWeight: active
                                        ? FontWeight.bold
                                        : FontWeight.w500,
                                    color: active
                                        ? const Color(0xFFA78BFA)
                                        : const Color(0xFF6B7280),
                                  ),
                                ),
                              );
                            }),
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
      );
    },
  );

  hourCtrl.dispose();
  minCtrl.dispose();
  return result;
}
