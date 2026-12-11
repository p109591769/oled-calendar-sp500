import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oled_calendar_sp500/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Tag editor, tag manager action menu, MRU ordering, and center toast work', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const OledCalendarSp500App());
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();

    expect(find.text('月曆'), findsOneWidget);
    expect(find.text('S&P 500'), findsOneWidget);
    expect(find.text('TS'), findsOneWidget);

    // 1. Open 「添加標籤」, verify center toast on empty save, then add tag with note
    await tester.tap(find.text('添加標籤'));
    await tester.pumpAndSettle();
    expect(find.text('當天 07:30'), findsNothing);
    expect(find.text('前一天 21:00'), findsNothing);

    await tester.tap(find.text('儲存標籤'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('請輸入或選擇標籤標題'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 3));
    expect(find.text('請輸入或選擇標籤標題'), findsNothing);

    await tester.enterText(find.byType(TextField).at(0), '夜班');
    await tester.enterText(find.byType(TextField).at(1), '記得帶卡');
    await tester.tap(find.text('儲存標籤'));
    await tester.pumpAndSettle();

    expect(find.text('夜班'), findsAtLeastNWidgets(1));

    // 2. Open 「管理標籤」: no add-tag form, shows note, tapping tag opens full 6-item menu
    await tester.tap(find.text('管理標籤'));
    await tester.pumpAndSettle();
    expect(find.text('新增標籤'), findsNothing);
    expect(find.text('記得帶卡'), findsOneWidget);

    await tester.tap(find.text('記得帶卡'));
    await tester.pumpAndSettle();

    expect(find.text('編輯標籤'), findsOneWidget);
    expect(find.text('複製標籤（單日 / 多選）'), findsOneWidget);
    expect(find.text('複製至固定月份'), findsOneWidget);
    expect(find.text('僅刪除當天標籤'), findsOneWidget);
    expect(find.text('永久刪除此標籤'), findsOneWidget);
    expect(find.textContaining('刪除全部相同名稱的標籤'), findsOneWidget);
    expect(find.text('備註：記得帶卡'), findsOneWidget);

    // 3. Close action menu -> must return to 「管理標籤」 pop-out dialog (not main screen!)
    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pumpAndSettle();
    expect(find.textContaining('管理標籤（'), findsOneWidget);
    expect(find.text('記得帶卡'), findsOneWidget);

    // Now close 「管理標籤」 pop-out -> back to main screen & verify MRU order
    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pumpAndSettle();
    expect(find.textContaining('管理標籤（'), findsNothing);

    final emptyDay = DateTime.now().day == 15 ? '16' : '15';
    await tester.tap(find.text(emptyDay).first);
    await tester.pumpAndSettle();

    final posNight = tester.getTopLeft(find.text('夜班').last);
    final posTs = tester.getTopLeft(find.text('TS').last);
    expect(
      posNight.dy < posTs.dy ||
          (posNight.dy == posTs.dy && posNight.dx < posTs.dx),
      isTrue,
    );

    // Tap '眾安' to use it without modifying -> next empty day puts '眾安' first
    await tester.tap(find.text('眾安').last);
    await tester.pumpAndSettle();

    final nextEmptyDay = DateTime.now().day == 17 ? '18' : '17';
    await tester.tap(find.text(nextEmptyDay).first);
    await tester.pumpAndSettle();

    final posZa = tester.getTopLeft(find.text('眾安').last);
    final posNight2 = tester.getTopLeft(find.text('夜班').last);
    expect(
      posZa.dy < posNight2.dy ||
          (posZa.dy == posNight2.dy && posZa.dx < posNight2.dx),
      isTrue,
    );
  });
}
