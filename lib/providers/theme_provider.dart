// Author: Sreeraj P
// Description: A provider to manage and persist theme settings (light, dark, system) using SharedPreferences.

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sreerajp_authenticator/utils/theme.dart';

class ThemeProvider extends ChangeNotifier {
  /// Saved theme mode (a [ThemeMode] index). Also the key that sync checks
  /// to see whether this device has already chosen a theme.
  static const String themeModeKey = 'theme_mode';
  static const String _accentKey = 'accent_color';
  ThemeMode _themeMode = ThemeMode.system;
  AppAccent _accent = AppAccent.blue;

  ThemeMode get themeMode => _themeMode;
  AppAccent get accent => _accent;

  /// Pass [prefs] (read before `runApp`) so the first frame already has the
  /// saved theme and never flashes the wrong one. Without it, the theme is
  /// read in the background.
  ThemeProvider({SharedPreferences? prefs}) {
    if (prefs != null) {
      _readFrom(prefs);
    } else {
      _loadTheme();
    }
  }

  /// A saved index that is missing or out of range falls back to system.
  static ThemeMode themeModeFromIndex(int? index) =>
      index != null && index >= 0 && index < ThemeMode.values.length
      ? ThemeMode.values[index]
      : ThemeMode.system;

  void _readFrom(SharedPreferences prefs) {
    _themeMode = themeModeFromIndex(prefs.getInt(themeModeKey));
    _accent = AppAccent.fromName(prefs.getString(_accentKey));
  }

  Future<void> _loadTheme() async {
    _readFrom(await SharedPreferences.getInstance());
    notifyListeners();
  }

  /// Read the saved theme again, after all app data was deleted.
  Future<void> reload() => _loadTheme();

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(themeModeKey, mode.index);
    notifyListeners();
  }

  Future<void> setAccent(AppAccent accent) async {
    _accent = accent;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_accentKey, accent.name);
    notifyListeners();
  }

  bool get isDarkMode {
    if (_themeMode == ThemeMode.system) {
      return WidgetsBinding.instance.platformDispatcher.platformBrightness ==
          Brightness.dark;
    }
    return _themeMode == ThemeMode.dark;
  }
}
