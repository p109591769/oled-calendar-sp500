import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oled_calendar_sp500/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Fresh install can add tags via both 添加標籤 and 管理標籤 and open full action menu', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const OledCalendarSp500App());
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();

    expect(find.text('月曆'), findsOneWidget);
    expect(find.text('S&P 500'), findsOneWidget);
    expect(find.text('TS'), findsOneWidget);

    // 1. Add a new tag via 「添加標籤」 on fresh install (tests mutable _tags list)
    await tester.tap(find.text('添加標籤'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '夜班');
    await tester.tap(find.text('儲存標籤'));
    await tester.pumpAndSettle();

    expect(find.text('夜班'), findsAtLeastNWidgets(1));

    // 2. Add another new tag via 「管理標籤」 on fresh install
    await tester.tap(find.text('管理標籤'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '休假');
    await tester.tap(find.text('新增標籤'));
    await tester.pumpAndSettle();

    expect(find.text('休假'), findsOneWidget);

    // 3. Tap active tag on bottom bar to verify all 6 action menu items appear cleanly
    await tester.tap(find.text('夜班').last);
    await tester.pumpAndSettle();

    expect(find.text('編輯標籤'), findsOneWidget);
    expect(find.text('複製標籤（單日 / 多選）'), findsOneWidget);
    expect(find.text('複製至固定月份'), findsOneWidget);
    expect(find.text('僅刪除當天標籤'), findsOneWidget);
    expect(find.text('永久刪除此標籤'), findsOneWidget);
    expect(find.textContaining('刪除全部相同名稱的標籤'), findsOneWidget);
  });
}
