import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/core/localization/app_localizations.dart';
import 'package:vertexdoxs/core/localization/locale_provider.dart';
import 'package:vertexdoxs/core/storage/preference_storage.dart';
import 'package:vertexdoxs/core/theme/theme_provider.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/dashboard/screens/dashboard_screen.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/profile/screens/edit_profile_screen.dart';
import 'package:vertexdoxs/features/profile/screens/profile_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    PreferenceStorage.resetForTesting();
    SharedPreferences.setMockInitialValues({});
  });

  group('Checkpoint 3A: Translation Resolution Tests (en, ta, hi)', () {
    test('English translations resolved accurately', () {
      final loc = AppLocalizations(const Locale('en'));
      expect(loc.tabHome, 'Home');
      expect(loc.tabDocuments, 'Documents');
      expect(loc.tabCreate, 'Create');
      expect(loc.tabTools, 'Tools');
      expect(loc.tabProfile, 'Profile');
      expect(loc.welcomeBack, 'Welcome back,');
      expect(loc.quickActions, 'Quick Actions');
      expect(loc.uploadFile, 'Upload File');
      expect(loc.imageToPdf, 'Image to PDF');
      expect(loc.newDocument, 'New Document');
      expect(loc.mergePdf, 'Merge PDF');
      expect(loc.pdfToolCategories, 'PDF Tool Categories');
      expect(loc.localVaultStorage, 'Local Vault Storage');
      expect(loc.cloudVaultStorage, 'Cloud Vault Storage');
      expect(loc.recentDocuments, 'Recent Documents');
      expect(loc.profileSettings, 'Profile & Settings');
      expect(loc.accountSettings, 'Account Settings');
      expect(loc.securityAndPrivacy, 'Security & Privacy');
      expect(loc.changePassword, 'Change Password');
      expect(loc.activeSessionsAndDevices, 'Active Sessions & Devices');
      expect(loc.backendConnectivity, 'Backend Connectivity');
      expect(loc.signOut, 'Sign Out');
    });

    test('Tamil (தமிழ்) translations resolved accurately', () {
      final loc = AppLocalizations(const Locale('ta'));
      expect(loc.tabHome, 'முகப்பு');
      expect(loc.tabDocuments, 'ஆவணங்கள்');
      expect(loc.tabCreate, 'உருவாக்கு');
      expect(loc.tabTools, 'கருவிகள்');
      expect(loc.tabProfile, 'சுயவிவரம்');
      expect(loc.welcomeBack, 'மீண்டும் வருக,');
      expect(loc.quickActions, 'விரைவுச் செயல்கள்');
      expect(loc.uploadFile, 'கோப்பைப் பதிவேற்று');
      expect(loc.imageToPdf, 'படத்தை PDF ஆக மாற்று');
      expect(loc.newDocument, 'புதிய ஆவணம்');
      expect(loc.mergePdf, 'PDF இணைக்க');
      expect(loc.pdfToolCategories, 'PDF கருவி வகைகள்');
      expect(loc.localVaultStorage, 'உள்ளூர் வால்ட் சேமிப்பகம்');
      expect(loc.cloudVaultStorage, 'மேகக்கணி வால்ட் சேமிப்பகம்');
      expect(loc.recentDocuments, 'சமீபத்திய ஆவணங்கள்');
      expect(loc.profileSettings, 'சுயவிவரம் & அமைப்புகள்');
      expect(loc.accountSettings, 'கணக்கு அமைப்புகள்');
      expect(loc.securityAndPrivacy, 'பாதுகாப்பு & தனியுரிமை');
      expect(loc.changePassword, 'கடவுச்சொல்லை மாற்றவும்');
      expect(loc.activeSessionsAndDevices, 'செயலில் உள்ள அமர்வுகள் & சாதனங்கள்');
      expect(loc.backendConnectivity, 'பின்தள இணைப்பு');
      expect(loc.signOut, 'வெளியேறு');
    });

    test('Hindi (हिन्दी) translations resolved accurately', () {
      final loc = AppLocalizations(const Locale('hi'));
      expect(loc.tabHome, 'होम');
      expect(loc.tabDocuments, 'दस्तावेज़');
      expect(loc.tabCreate, 'बनाएं');
      expect(loc.tabTools, 'उपकरण');
      expect(loc.tabProfile, 'प्रोफ़ाइल');
      expect(loc.welcomeBack, 'वापसी पर स्वागत है,');
      expect(loc.quickActions, 'त्वरित कार्रवाइयां');
      expect(loc.uploadFile, 'फ़ाइल अपलोड करें');
      expect(loc.imageToPdf, 'छवि से PDF');
      expect(loc.newDocument, 'नया दस्तावेज़');
      expect(loc.mergePdf, 'PDF मर्ज करें');
      expect(loc.pdfToolCategories, 'PDF उपकरण श्रेणियां');
      expect(loc.localVaultStorage, 'स्थानीय वॉल्ट स्टोरेज');
      expect(loc.cloudVaultStorage, 'क्लाउड वॉल्ट स्टोरेज');
      expect(loc.recentDocuments, 'हाल के दस्तावेज़');
      expect(loc.profileSettings, 'प्रोफ़ाइल और सेटिंग्स');
      expect(loc.accountSettings, 'खाता सेटिंग्स');
      expect(loc.securityAndPrivacy, 'सुरक्षा और गोपनीयता');
      expect(loc.changePassword, 'पासवर्ड बदलें');
      expect(loc.activeSessionsAndDevices, 'सक्रिय सत्र और उपकरण');
      expect(loc.backendConnectivity, 'बैकएंड कनेक्टिविटी');
      expect(loc.signOut, 'साइन आउट');
    });

    test('Parameterized translation formatters work across languages', () {
      final en = AppLocalizations(const Locale('en'));
      final ta = AppLocalizations(const Locale('ta'));
      final hi = AppLocalizations(const Locale('hi'));

      expect(en.viewAllWithCount(7), 'View All (7)');
      expect(ta.viewAllWithCount(7), 'அனைத்தும் (7)');
      expect(hi.viewAllWithCount(7), 'सभी देखें (7)');

      expect(en.toolsCount(5), '5 Tools');
      expect(ta.toolsCount(5), '5 கருவிகள்');
      expect(hi.toolsCount(5), '5 उपकरण');

      expect(en.filesCount(3), '3 files');
      expect(ta.filesCount(3), '3 கோப்புகள்');
      expect(hi.filesCount(3), '3 फ़ाइलें');

      expect(en.usedText('12 MB'), '12 MB used');
      expect(ta.usedText('12 MB'), '12 MB பயன்படுத்தப்பட்டது');
      expect(hi.usedText('12 MB'), '12 MB उपयोग किया गया');

      expect(en.ofQuotaText('12 MB', '100 MB'), '12 MB of 100 MB');
      expect(ta.ofQuotaText('12 MB', '100 MB'), '100 MB இல் 12 MB');
      expect(hi.ofQuotaText('12 MB', '100 MB'), '100 MB में से 12 MB');
    });
  });

  group('Checkpoint 3A: Live Widget Translation Switching', () {
    testWidgets('Dashboard Bottom Navigation updates dynamically when locale switches', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final themeProvider = ThemeProvider(initialMode: ThemeMode.light);
      final localeProvider = LocaleProvider(initialLocale: const Locale('en'));

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: themeProvider),
            ChangeNotifierProvider.value(value: localeProvider),
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => DocumentProvider()),
          ],
          child: Consumer2<ThemeProvider, LocaleProvider>(
            builder: (context, theme, locale, _) {
              return MaterialApp(
                locale: locale.locale,
                themeMode: theme.themeMode,
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                home: const DashboardScreen(),
              );
            },
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 200));

      // English verification
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Documents'), findsOneWidget);
      expect(find.text('Create'), findsOneWidget);
      expect(find.text('Tools'), findsOneWidget);
      expect(find.text('Profile'), findsOneWidget);

      // Switch to Tamil
      await localeProvider.setLanguageCode('ta');
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('முகப்பு'), findsOneWidget);
      expect(find.text('ஆவணங்கள்'), findsOneWidget);
      expect(find.text('உருவாக்கு'), findsOneWidget);
      expect(find.text('கருவிகள்'), findsOneWidget);
      expect(find.text('சுயவிவரம்'), findsOneWidget);

      // Switch to Hindi
      await localeProvider.setLanguageCode('hi');
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('होम'), findsOneWidget);
      expect(find.text('दस्तावेज़'), findsOneWidget);
      expect(find.text('बनाएं'), findsOneWidget);
      expect(find.text('उपकरण'), findsOneWidget);
      expect(find.text('प्रोफ़ाइल'), findsOneWidget);
    });

    testWidgets('ProfileScreen options update immediately across en, ta, hi', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final themeProvider = ThemeProvider(initialMode: ThemeMode.light);
      final localeProvider = LocaleProvider(initialLocale: const Locale('en'));

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: themeProvider),
            ChangeNotifierProvider.value(value: localeProvider),
            ChangeNotifierProvider(create: (_) => AuthProvider()),
            ChangeNotifierProvider(create: (_) => DocumentProvider()),
          ],
          child: Consumer2<ThemeProvider, LocaleProvider>(
            builder: (context, theme, locale, _) {
              return MaterialApp(
                locale: locale.locale,
                themeMode: theme.themeMode,
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                home: const ProfileScreen(),
              );
            },
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 200));

      // English verification
      expect(find.text('Profile & Settings'), findsOneWidget);
      expect(find.text('Account Settings'), findsOneWidget);
      expect(find.text('Team & Workspace'), findsOneWidget);
      expect(find.text('Signatures & Stamps'), findsOneWidget);
      expect(find.text('Automated Workflows'), findsOneWidget);
      expect(find.text('Sign Out'), findsOneWidget);

      // Switch to Tamil
      await localeProvider.setLanguageCode('ta');
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('சுயவிவரம் & அமைப்புகள்'), findsOneWidget);
      expect(find.text('கணக்கு அமைப்புகள்'), findsOneWidget);
      expect(find.text('குழு & பணியிடம்'), findsOneWidget);
      expect(find.text('கையொப்பங்கள் & முத்திரைகள்'), findsOneWidget);
      expect(find.text('தானியங்கி பணிப்பாய்வுகள்'), findsOneWidget);
      expect(find.text('வெளியேறு'), findsOneWidget);

      // Switch to Hindi
      await localeProvider.setLanguageCode('hi');
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('प्रोफ़ाइल और सेटिंग्स'), findsOneWidget);
      expect(find.text('खाता सेटिंग्स'), findsOneWidget);
      expect(find.text('टीम और कार्यक्षेत्र'), findsOneWidget);
      expect(find.text('हस्ताक्षर और मुहरें'), findsOneWidget);
      expect(find.text('स्वचालित वर्कफ़्लो'), findsOneWidget);
      expect(find.text('साइन आउट'), findsOneWidget);
    });

    testWidgets('EditProfileScreen labels update dynamically across en, ta, hi', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final themeProvider = ThemeProvider(initialMode: ThemeMode.light);
      final localeProvider = LocaleProvider(initialLocale: const Locale('en'));

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: themeProvider),
            ChangeNotifierProvider.value(value: localeProvider),
            ChangeNotifierProvider(create: (_) => AuthProvider()),
          ],
          child: Consumer2<ThemeProvider, LocaleProvider>(
            builder: (context, theme, locale, _) {
              return MaterialApp(
                locale: locale.locale,
                themeMode: theme.themeMode,
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                home: const EditProfileScreen(autoFetch: false),
              );
            },
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 200));

      // English
      expect(find.text('Edit Profile'), findsOneWidget);
      expect(find.text('Personal Info'), findsOneWidget);
      expect(find.text('Full Name'), findsOneWidget);
      expect(find.text('Application Preferences'), findsOneWidget);
      expect(find.text('Save Profile Changes'), findsOneWidget);

      // Tamil
      await localeProvider.setLanguageCode('ta');
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('சுயவிவரத்தைத் திருத்து'), findsOneWidget);
      expect(find.text('தனிப்பட்ட தகவல்'), findsOneWidget);
      expect(find.text('முழுப் பெயர்'), findsOneWidget);
      expect(find.text('பயன்பாட்டு விருப்பத்தேர்வுகள்'), findsOneWidget);
      expect(find.text('சுயவிவர மாற்றங்களைச் சேமி'), findsOneWidget);

      // Hindi
      await localeProvider.setLanguageCode('hi');
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('प्रोफ़ाइल संपादित करें'), findsOneWidget);
      expect(find.text('व्यक्तिगत जानकारी'), findsOneWidget);
      expect(find.text('पूरा नाम'), findsOneWidget);
      expect(find.text('एप्लिकेशन प्राथमिकताएं'), findsOneWidget);
      expect(find.text('प्रोफ़ाइल परिवर्तन सहेजें'), findsOneWidget);
    });
  });
}
