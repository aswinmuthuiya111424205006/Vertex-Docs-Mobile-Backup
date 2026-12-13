import 'package:flutter/material.dart';

import '../storage/preference_storage.dart';

/// Permanent Light-Mode Theme Provider for JM Vertex Docs Mobile.
///
/// Dark Mode and System Theme switching have been permanently removed so all
/// screens, dialogs, sheets, viewers, and editors render consistently with
/// the Light Material 3 theme. Any legacy saved preference is automatically
/// migrated to Light Mode on initialization.
class ThemeProvider with ChangeNotifier {
  bool _isInitialized = false;

  ThemeMode get themeMode => ThemeMode.light;
  bool get isInitialized => _isInitialized;
  String get themeModeName => 'light';

  ThemeProvider() {
    _migrateLegacyPreference();
  }

  Future<void> _migrateLegacyPreference() async {
    try {
      await PreferenceStorage.enforceLightModeMigration();
    } catch (_) {}
    _isInitialized = true;
    notifyListeners();
  }

  bool isDarkMode(BuildContext context) => false;
}
