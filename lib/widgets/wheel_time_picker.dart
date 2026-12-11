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
    backgroundColor: const Color(0xFF0A0A0A),
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          final navPad = MediaQuery.of(ctx).viewPadding.bottom;
          return SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 24 + navPad),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text(
                          '取消',
                          style: TextStyle(
                            fontSize: 16,
                            color: Color(0xFF9CA3AF),
                          ),
                        ),
                      ),
                      const Spacer(),
                      const Text(
                        '選擇提醒時間',
                        style: TextStyle(
                          fontSize: 17,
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
                            fontSize: 16,
                            color: Color(0xFF60A5FA),
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (showDayOffsetToggle) ...[
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        ChoiceChip(
                          label: const Text('當天', style: TextStyle(fontSize: 15)),
                          selected: selectedDayOffset == 0,
                          onSelected: (_) =>
                              setSheetState(() => selectedDayOffset = 0),
                        ),
                        const SizedBox(width: 14),
                        ChoiceChip(
                          label:
                              const Text('前一天', style: TextStyle(fontSize: 15)),
                          selected: selectedDayOffset == -1,
                          onSelected: (_) =>
                              setSheetState(() => selectedDayOffset = -1),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 270,
                    child: Row(
                      children: [
                        Expanded(
                          child: CupertinoPicker(
                            scrollController: hourCtrl,
                            itemExtent: 84,
                            diameterRatio: 1.35,
                            squeeze: 0.95,
                            looping: true,
                            selectionOverlay: const SizedBox.shrink(),
                            onSelectedItemChanged: (idx) =>
                                setSheetState(() => selectedHour = idx),
                            children: List.generate(24, (h) {
                              final active = h == selectedHour;
                              return Center(
                                child: Text(
                                  h.toString().padLeft(2, '0'),
                                  style: TextStyle(
                                    fontSize: active ? 48 : 36,
                                    fontWeight: active
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: active
                                        ? Colors.white
                                        : const Color(0xFF4B5563),
                                  ),
                                ),
                              );
                            }),
                          ),
                        ),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 6),
                          child: Text(
                            ':',
                            style: TextStyle(
                              fontSize: 44,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        Expanded(
                          child: CupertinoPicker(
                            scrollController: minCtrl,
                            itemExtent: 84,
                            diameterRatio: 1.35,
                            squeeze: 0.95,
                            looping: true,
                            selectionOverlay: const SizedBox.shrink(),
                            onSelectedItemChanged: (idx) =>
                                setSheetState(() => selectedMinute = idx),
                            children: List.generate(60, (m) {
                              final active = m == selectedMinute;
                              return Center(
                                child: Text(
                                  m.toString().padLeft(2, '0'),
                                  style: TextStyle(
                                    fontSize: active ? 48 : 36,
                                    fontWeight: active
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: active
                                        ? Colors.white
                                        : const Color(0xFF4B5563),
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
