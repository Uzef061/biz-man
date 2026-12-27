import 'package:flutter/material.dart';
import '../../data/services/preferences_service.dart';

class ThemeProvider extends ChangeNotifier {
  ThemeProvider({PreferencesService? prefs})
      : _prefs = prefs ?? PreferencesService.instance;

  final PreferencesService _prefs;
  ThemeMode _themeMode = ThemeMode.light;

  ThemeMode get themeMode => _themeMode;
  bool get isDark => _themeMode == ThemeMode.dark;

  Future<void> load() async {
    final saved = await _prefs.getThemeMode();
    _themeMode = saved == 'dark' ? ThemeMode.dark : ThemeMode.light;
    notifyListeners();
  }

  Future<void> setDark(bool dark) async {
    _themeMode = dark ? ThemeMode.dark : ThemeMode.light;
    await _prefs.setThemeMode(dark ? 'dark' : 'light');
    notifyListeners();
  }

  Future<void> toggle() => setDark(!isDark);
}
