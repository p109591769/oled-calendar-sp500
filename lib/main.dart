import 'package:flutter/material.dart';

import 'screens/calendar_tab.dart';
import 'screens/sp500_tab.dart';
import 'services/notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.instance.init();
  runApp(const OledCalendarSp500App());
}

class OledCalendarSp500App extends StatelessWidget {
  const OledCalendarSp500App({super.key});

  @override
  Widget build(BuildContext context) {
    const oledBlack = Color(0xFF000000);
    const surfaceDark = Color(0xFF111111);
    const cardDark = Color(0xFF161616);

    return MaterialApp(
      title: '500 日曆',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        useMaterial3: true,
        scaffoldBackgroundColor: oledBlack,
        canvasColor: oledBlack,
        cardColor: cardDark,
        colorScheme: const ColorScheme.dark(
          surface: surfaceDark,
          primary: Color(0xFF3B82F6),
          secondary: Color(0xFF10B981),
          error: Color(0xFFEF4444),
          onSurface: Colors.white,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: oledBlack,
          foregroundColor: Colors.white,
          elevation: 0,
          scrolledUnderElevation: 0,
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: const Color(0xFF141414),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: Color(0xFF262626)),
          ),
        ),
        bottomSheetTheme: const BottomSheetThemeData(
          backgroundColor: Color(0xFF121212),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
        ),
        snackBarTheme: SnackBarThemeData(
          backgroundColor: const Color(0xEB1C1C22),
          contentTextStyle: const TextStyle(color: Color(0xFFF3F4F6)),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: Color(0xFF353542)),
          ),
        ),
      ),
      home: const HomeShell(),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _currentIndex = 0;

  // Incrementing key forces CalendarTab to reload after backup import in either tab
  int _calendarReloadToken = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: [
          CalendarTab(reloadToken: _calendarReloadToken),
          Sp500Tab(
            onBackupRestored: () {
              setState(() => _calendarReloadToken++);
            },
          ),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Color(0xFF060606),
          border: Border(top: BorderSide(color: Color(0xFF1F1F1F), width: 1)),
        ),
        child: NavigationBar(
          height: 64,
          backgroundColor: const Color(0xFF060606),
          indicatorColor: const Color(0xFF1E3A8A).withValues(alpha: 0.45),
          selectedIndex: _currentIndex,
          onDestinationSelected: (idx) => setState(() => _currentIndex = idx),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.calendar_month_outlined),
              selectedIcon: Icon(Icons.calendar_month, color: Color(0xFF60A5FA)),
              label: '月曆',
            ),
            NavigationDestination(
              icon: Icon(Icons.candlestick_chart_outlined),
              selectedIcon:
                  Icon(Icons.candlestick_chart, color: Color(0xFF34D399)),
              label: 'S&P 500',
            ),
          ],
        ),
      ),
    );
  }
}
