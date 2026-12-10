import 'package:flutter_test/flutter_test.dart';
import 'package:oled_calendar_sp500/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Renders calendar and S&P 500 navigation tabs', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const OledCalendarSp500App());
    await tester.pumpAndSettle();

    expect(find.text('月曆'), findsOneWidget);
    expect(find.text('S&P 500'), findsOneWidget);
    expect(find.text('TS'), findsOneWidget);
    expect(find.text('國際警衛'), findsOneWidget);
    expect(find.text('眾安'), findsOneWidget);
  });
}
