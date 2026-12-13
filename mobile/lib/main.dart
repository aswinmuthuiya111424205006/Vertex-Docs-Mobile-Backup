import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'core/constants/app_colors.dart';
import 'core/services/external_pdf_intent_service.dart';
import 'core/storage/preference_storage.dart';
import 'features/notifications/services/notification_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Run independent startup initializers concurrently while preserving
  // migration -> language-read ordering and per-task error isolation.
  Locale initialLocale = const Locale('en');
  await Future.wait<void>([
    () async {
      try {
        await ExternalPdfIntentService.instance.initialize();
      } catch (_) {}
    }(),
    () async {
      try {
        await NotificationService.initialize();
      } catch (_) {}
    }(),
    () async {
      try {
        await PreferenceStorage.enforceLightModeMigration();
        final langCode = await PreferenceStorage.getLanguageCode();
        initialLocale = Locale(langCode);
      } catch (_) {}
    }(),
  ]);

  // Set system UI styling permanently to Light Mode
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: AppColors.surfaceWhite,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );

  runApp(VertexDocsApp(initialLocale: initialLocale));
}
