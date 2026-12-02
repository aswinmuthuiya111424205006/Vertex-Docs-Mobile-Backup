import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'core/constants/app_colors.dart';
import 'core/services/external_pdf_intent_service.dart';
import 'core/storage/preference_storage.dart';
import 'features/notifications/services/notification_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize external PDF intent bridge (Open With / Share Sheet)
  try {
    await ExternalPdfIntentService.instance.initialize();
  } catch (_) {}

  // Initialize background notification handling
  try {
    await NotificationService.initialize();
  } catch (_) {}

  // Load persisted theme mode and language to avoid startup flicker
  ThemeMode initialThemeMode = ThemeMode.system;
  Locale initialLocale = const Locale('en');
  try {
    initialThemeMode = await PreferenceStorage.getThemeMode();
    final langCode = await PreferenceStorage.getLanguageCode();
    initialLocale = Locale(langCode);
  } catch (_) {}

  // Set system UI styling matching initial theme mode
  final isDarkInitial = initialThemeMode == ThemeMode.dark;
  SystemChrome.setSystemUIOverlayStyle(
    SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDarkInitial ? Brightness.light : Brightness.dark,
      systemNavigationBarColor: isDarkInitial ? AppColors.darkSurface : AppColors.surfaceWhite,
      systemNavigationBarIconBrightness: isDarkInitial ? Brightness.light : Brightness.dark,
    ),
  );

  runApp(
    VertexDocsApp(
      initialThemeMode: initialThemeMode,
      initialLocale: initialLocale,
    ),
  );
}
