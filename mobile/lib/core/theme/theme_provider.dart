import 'package:flutter/material.dart';

import '../storage/preference_storage.dart';

/// Centralized Theme Provider for Vertex Docs Mobile.
///
/// Single source of truth for application theme mode:
/// - Light ([ThemeMode.light])
/// - Dark ([ThemeMode.dark])
/// - System ([ThemeMode.system])
///
/// Automatically persists user selection to [PreferenceStorage]
/// and notifies listening widgets across the entire app.
class ThemeProvider with ChangeNotifier {
  ThemeMode _themeMode = ThemeMode.system;
  bool _isInitialized = false;

  ThemeMode get themeMode => _themeMode;
  bool get isInitialized => _isInitialized;

  ThemeProvider({ThemeMode? initialMode}) {
    if (initialMode != null) {
      _themeMode = initialMode;
      _isInitialized = true;
    } else {
      _loadThemeMode();
    }
  }

  /// Loads saved theme mode from [PreferenceStorage] asynchronously.
  Future<void> _loadThemeMode() async {
    try {
      _themeMode = await PreferenceStorage.getThemeMode();
    } catch (_) {
      _themeMode = ThemeMode.system;
    }
    _isInitialized = true;
    notifyListeners();
  }

  /// Sets the application theme mode, notifies listeners immediately,
  /// and persists the setting across app restarts.
  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
    try {
      await PreferenceStorage.setThemeMode(mode);
    } catch (_) {}
  }

  /// String representation compatible with API preferences: 'system', 'light', 'dark'.
  String get themeModeName {
    switch (_themeMode) {
      case ThemeMode.light:
        return 'light';
      case ThemeMode.dark:
        return 'dark';
      case ThemeMode.system:
        return 'system';
    }
  }

  /// Convenience method to set theme mode using a string identifier.
  Future<void> setThemeModeByName(String name) async {
    switch (name.toLowerCase()) {
      case 'light':
        await setThemeMode(ThemeMode.light);
        break;
      case 'dark':
        await setThemeMode(ThemeMode.dark);
        break;
      case 'system':
      default:
        await setThemeMode(ThemeMode.system);
        break;
    }
  }

  /// Determines whether the active interface is dark, accounting for system mode.
  bool isDarkMode(BuildContext context) {
    if (_themeMode == ThemeMode.dark) return true;
    if (_themeMode == ThemeMode.light) return false;
    return MediaQuery.platformBrightnessOf(context) == Brightness.dark;
  }
}
