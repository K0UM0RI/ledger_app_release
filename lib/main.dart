import 'package:flutter/material.dart';
import 'screens/home_screen.dart';
import 'services/storage_service.dart';
import 'theme/ledger_theme.dart';

// --- ENTRY POINT ---
void main() => runApp(const MyApp());

// --- ROOT APP ---
class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  bool _isDark = false;
  final SettingsStorage _settingsStorage = SettingsStorage();

  @override
  void initState() {
    super.initState();
    _loadTheme();
  }

  void _loadTheme() async {
    bool savedTheme = await _settingsStorage.readDarkMode();
    if (!mounted) return;
    setState(() {
      _isDark = savedTheme;
    });
  }

  void _onThemeToggle(bool value) {
    setState(() {
      _isDark = value;
    });
    _settingsStorage.writeDarkMode(value);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Ledger App',
      theme: _isDark ? LedgerTheme.dark() : LedgerTheme.light(),
      home: LedgerHome(isDark: _isDark, onThemeChanged: _onThemeToggle),
    );
  }
}
