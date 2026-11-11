import 'package:flutter/material.dart';

import '../storage/preference_storage.dart';

/// Centralized Locale Provider for Vertex Docs Mobile.
///
/// Single source of truth for the application's active language:
/// - English (`en`)
/// - Tamil (`ta`)
/// - Hindi (`hi`)
///
/// Automatically notifies [MaterialApp] and persists user selection
/// in [PreferenceStorage] across application restarts.
class LocaleProvider with ChangeNotifier {
  Locale _locale = const Locale('en');
  bool _isInitialized = false;

  Locale get locale => _locale;
  String get languageCode => _locale.languageCode;
  bool get isInitialized => _isInitialized;

  LocaleProvider({Locale? initialLocale}) {
    if (initialLocale != null) {
      _locale = initialLocale;
      _isInitialized = true;
    } else {
      _loadLocale();
    }
  }

  /// Loads saved language code asynchronously from [PreferenceStorage].
  Future<void> _loadLocale() async {
    try {
      final code = await PreferenceStorage.getLanguageCode();
      _locale = _normalizeLocale(code);
    } catch (_) {
      _locale = const Locale('en');
    }
    _isInitialized = true;
    notifyListeners();
  }

  /// Sets active locale, notifies listeners immediately, and persists.
  Future<void> setLocale(Locale newLocale) async {
    if (_locale.languageCode == newLocale.languageCode) return;
    _locale = newLocale;
    notifyListeners();
    try {
      await PreferenceStorage.setLanguageCode(newLocale.languageCode);
    } catch (_) {}
  }

  /// Sets active locale by language code ('en', 'ta', 'hi').
  Future<void> setLanguageCode(String code) async {
    final newLocale = _normalizeLocale(code);
    await setLocale(newLocale);
  }

  static Locale _normalizeLocale(String code) {
    switch (code.trim().toLowerCase()) {
      case 'ta':
        return const Locale('ta');
      case 'hi':
        return const Locale('hi');
      case 'en':
      default:
        return const Locale('en');
    }
  }

  /// Native display label for the currently active language.
  String get currentLanguageName {
    switch (_locale.languageCode) {
      case 'ta':
        return 'தமிழ் (Tamil)';
      case 'hi':
        return 'हिन्दी (Hindi)';
      case 'en':
      default:
        return 'English';
    }
  }
}
