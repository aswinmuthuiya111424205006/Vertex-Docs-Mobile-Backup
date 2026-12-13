import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/core/constants/app_colors.dart';
import 'package:vertexdoxs/core/constants/app_constants.dart';
import 'package:vertexdoxs/core/localization/app_localizations.dart';
import 'package:vertexdoxs/core/localization/locale_provider.dart';
import 'package:vertexdoxs/core/storage/preference_storage.dart';
import 'package:vertexdoxs/core/theme/app_theme.dart';
import 'package:vertexdoxs/core/theme/theme_provider.dart';
import 'package:vertexdoxs/features/ai_assistant/providers/ai_assistant_provider.dart';
import 'package:vertexdoxs/features/auth/models/user_model.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/payments/providers/payment_provider.dart';
import 'package:vertexdoxs/features/profile/models/user_login_history_model.dart';
import 'package:vertexdoxs/features/profile/models/user_profile_model.dart';
import 'package:vertexdoxs/features/profile/models/user_session_model.dart';
import 'package:vertexdoxs/features/profile/screens/account_security_screen.dart';
import 'package:vertexdoxs/features/profile/screens/account_settings_screen.dart';
import 'package:vertexdoxs/features/profile/screens/active_sessions_screen.dart';
import 'package:vertexdoxs/features/profile/screens/edit_profile_screen.dart';
import 'package:vertexdoxs/features/profile/screens/login_history_screen.dart';
import 'package:vertexdoxs/features/profile/screens/support_center_screen.dart';
import 'package:vertexdoxs/features/profile/widgets/profile_avatar_widget.dart';
import 'package:vertexdoxs/features/subscription/providers/subscription_provider.dart';

class _TestAuthProvider extends AuthProvider {
  UserModel? _stubUser;

  _TestAuthProvider(UserModel user) : _stubUser = user;

  @override
  UserModel? get currentUser => _stubUser;

  @override
  bool get isAuthenticated => _stubUser != null;

  @override
  Future<void> updateLocalProfile({
    String? fullName,
    String? phoneNumber,
    bool clearPhoneNumber = false,
    String? avatarUrl,
    bool clearAvatarUrl = false,
  }) async {
    if (_stubUser == null) return;
    _stubUser = _stubUser!.copyWith(
      fullName: fullName,
      phoneNumber: phoneNumber,
      clearPhoneNumber: clearPhoneNumber,
      avatarUrl: avatarUrl,
      clearAvatarUrl: clearAvatarUrl,
    );
    notifyListeners();
  }

  @override
  Future<void> logout() async {
    _stubUser = null;
    notifyListeners();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final sampleUser = UserModel(
    id: 'user-1',
    email: 'jordan.miles@vertexdocs.io',
    fullName: 'Jordan Miles',
    phoneNumber: '+1 415 555 0142',
    role: 'USER',
    authProvider: 'EMAIL',
    hasPassword: true,
    googleLinked: false,
    storagePlan: 'PRO_MONTHLY',
    subscriptionStatus: 'ACTIVE',
    storageQuotaBytes: 1024 * 1024 * 1024,
    storageUsedBytes: 120 * 1024 * 1024,
    hasCloudAccess: true,
    createdAt: DateTime(2026, 2, 14),
  );

  setUp(() async {
    PreferenceStorage.resetForTesting();
    SharedPreferences.setMockInitialValues({});
  });

  Widget wrapWithProviders(Widget home, {AuthProvider? authProvider}) {
    final auth = authProvider ?? _TestAuthProvider(sampleUser);
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ChangeNotifierProvider(
          create: (_) => LocaleProvider(initialLocale: const Locale('en')),
        ),
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ChangeNotifierProvider(create: (_) => DocumentProvider()),
        ChangeNotifierProvider(create: (_) => SubscriptionProvider()),
        ChangeNotifierProvider(create: (_) => AiAssistantProvider()),
        ChangeNotifierProvider(create: (_) => PaymentProvider()),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        themeMode: ThemeMode.light,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        routes: {
          '/login': (_) => const Scaffold(body: Center(child: Text('LOGIN_ROUTE'))),
          '/legal/privacy': (_) => const Scaffold(body: Center(child: Text('PRIVACY_ROUTE'))),
          '/legal/terms': (_) => const Scaffold(body: Center(child: Text('TERMS_ROUTE'))),
        },
        home: home,
      ),
    );
  }

  group('Light Mode Migration & Enforcement', () {
    test('Users with saved "dark" or "system" preferences migrate automatically to Light Mode', () async {
      for (final legacyValue in ['dark', 'system']) {
        PreferenceStorage.resetForTesting();
        SharedPreferences.setMockInitialValues({
          AppConstants.keyThemeMode: legacyValue,
        });

        await PreferenceStorage.enforceLightModeMigration();
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.containsKey(AppConstants.keyThemeMode), isFalse);

        final mode = await PreferenceStorage.getThemeMode();
        expect(mode, ThemeMode.light);
      }
    });

    test('Profile preferences persistence does not store or emit dark mode', () async {
      await PreferenceStorage.setDefaultDocumentOpenMode('reading_mode');
      await PreferenceStorage.setDefaultStorageMode('cloud_vault');
      await PreferenceStorage.setAutoSyncEnabled(false);

      expect(await PreferenceStorage.getDefaultDocumentOpenMode(), 'reading_mode');
      expect(await PreferenceStorage.getDefaultStorageMode(), 'cloud_vault');
      expect(await PreferenceStorage.getAutoSyncEnabled(), isFalse);
      expect(await PreferenceStorage.getThemeMode(), ThemeMode.light);
    });
  });

  group('Profile & Session Models Serialization', () {
    test('UserProfileModel parses phoneNumber, authProvider, hasPassword, googleLinked and preserves copyWith', () {
      final profile = UserProfileModel.fromJson({
        'id': 'u1',
        'email': 'u1@example.com',
        'fullName': 'Alex Mercer',
        'phoneNumber': '+91 98765 43210',
        'authProvider': 'GOOGLE',
        'hasPassword': false,
        'googleLinked': true,
        'twoFactorSupported': false,
        'storagePlan': 'PRO_MONTHLY',
        'subscriptionStatus': 'ACTIVE',
        'storageQuotaBytes': 5368709120,
        'storageUsedBytes': 52428800,
        'hasCloudAccess': true,
        'preferences': {'theme': 'light', 'autoSync': true},
        'createdAt': '2026-01-10T10:00:00.000Z',
      });

      expect(profile.phoneNumber, '+91 98765 43210');
      expect(profile.authProvider, 'GOOGLE');
      expect(profile.hasPassword, isFalse);
      expect(profile.googleLinked, isTrue);
      expect(profile.twoFactorSupported, isFalse);
      expect(profile.accountTypeBadge, 'PRO');

      final cleared = profile.copyWith(clearPhoneNumber: true, clearAvatar: true);
      expect(cleared.phoneNumber, isNull);
      expect(cleared.avatarUrl, isNull);
    });

    test('UserSessionModel derives deviceName and deviceType from deviceInfo', () {
      final mobileSession = UserSessionModel.fromJson({
        'id': 's1',
        'deviceInfo': 'Pixel 8 Pro (Android 15)',
        'createdAt': '2026-12-10T09:00:00Z',
        'lastActiveAt': '2026-12-11T09:00:00Z',
        'isCurrent': true,
      });
      final webSession = UserSessionModel.fromJson({
        'id': 's2',
        'deviceInfo': 'Chrome on Windows 11',
        'createdAt': '2026-12-10T09:00:00Z',
        'lastActiveAt': '2026-12-11T09:00:00Z',
        'isCurrent': false,
      });

      expect(mobileSession.deviceType, 'Mobile');
      expect(mobileSession.isCurrent, isTrue);
      expect(webSession.deviceType, 'Web / Desktop');
    });

    test('UserLoginHistoryModel formats events and device summary safely', () {
      final entry = UserLoginHistoryModel.fromJson({
        'id': 'lh-1',
        'success': false,
        'failureReason': 'WRONG_PASSWORD',
        'ipAddress': '203.0.113.10',
        'userAgent': 'Dart/3.6 (dart:io) Android',
        'createdAt': '2026-12-11T08:00:00Z',
      });

      expect(entry.eventLabel, 'Failed Attempt (Wrong Password)');
      expect(entry.deviceSummary, 'Android Device');
    });
  });

  group('Redesigned Account Settings & Light UI Verification', () {
    testWidgets('AccountSettingsScreen renders all 7 sections and zero dark/system theme controls', (tester) async {
      tester.view.physicalSize = const Size(540, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        wrapWithProviders(const AccountSettingsScreen(autoFetch: false)),
      );
      await tester.pumpAndSettle();

      final ctx = tester.element(find.byType(Scaffold).first);
      expect(Theme.of(ctx).brightness, Brightness.light);
      expect(AppColors.isDarkMode(ctx), isFalse);

      // No Dark Mode or System Theme controls
      expect(find.text('Theme Mode'), findsNothing);
      expect(find.text('Dark Theme'), findsNothing);
      expect(find.text('Dark Mode'), findsNothing);
      expect(find.text('System Theme'), findsNothing);

      // Section A: Profile Hero
      expect(find.text('Jordan Miles'), findsOneWidget);
      expect(find.text('jordan.miles@vertexdocs.io'), findsOneWidget);
      expect(find.text('+1 415 555 0142'), findsOneWidget);
      expect(find.text('PRO'), findsOneWidget);
      expect(find.byKey(const ValueKey('account_settings_edit_profile_btn')), findsOneWidget);

      // Section B: Account Preferences
      expect(find.text('ACCOUNT PREFERENCES'), findsOneWidget);
      expect(find.byKey(const ValueKey('account_settings_language_tile')), findsOneWidget);
      expect(find.byKey(const ValueKey('account_settings_open_mode_tile')), findsOneWidget);
      expect(find.byKey(const ValueKey('account_settings_storage_pref_tile')), findsOneWidget);

      // Scroll down for Security & Privacy, Subscription & Billing, Storage Management, Support & Sign Out
      await tester.scrollUntilVisible(
        find.text('SECURITY & PRIVACY'),
        350,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Change Password'), findsOneWidget);
      expect(find.text('Active Devices & Sessions'), findsOneWidget);
      expect(find.text('Login History'), findsOneWidget);
      expect(find.text('Two-Factor Authentication'), findsOneWidget);
      expect(find.text('Privacy Settings'), findsOneWidget);
      expect(find.text('Manage Connected Accounts'), findsOneWidget);
      expect(find.text('Sign Out From All Devices'), findsAtLeastNWidgets(1));

      await tester.scrollUntilVisible(
        find.text('STORAGE MANAGEMENT'),
        350,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Local Vault (On-Device)'), findsOneWidget);
      expect(find.text('Cloud Vault (Server Sync)'), findsOneWidget);
      expect(find.byKey(const ValueKey('account_settings_cleanup_tile')), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('account_settings_sign_out_btn')),
        350,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Help Center'), findsOneWidget);
      expect(find.text('Contact Support'), findsOneWidget);
      expect(find.text('Report a Problem'), findsOneWidget);
      expect(find.text('Privacy Policy'), findsOneWidget);
      expect(find.text('Terms and Conditions'), findsOneWidget);
      expect(find.text('About Vertex Docs'), findsOneWidget);
      expect(find.byKey(const ValueKey('account_settings_sign_out_btn')), findsOneWidget);
    });

    testWidgets('EditProfileScreen validates full name & phone and has Cancel without theme options', (tester) async {
      tester.view.physicalSize = const Size(540, 1100);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        wrapWithProviders(const EditProfileScreen(autoFetch: false)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Theme Mode'), findsNothing);
      expect(find.text('Jordan Miles'), findsOneWidget);
      expect(find.text('+1 415 555 0142'), findsOneWidget);
      expect(find.text('jordan.miles@vertexdocs.io'), findsOneWidget);
      expect(find.byKey(const ValueKey('edit_profile_save_btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('edit_profile_cancel_btn')), findsOneWidget);

      // Invalid phone check
      await tester.enterText(
        find.byKey(const ValueKey('edit_profile_phone_field')),
        'abc',
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('edit_profile_save_btn')),
      );
      await tester.tap(find.byKey(const ValueKey('edit_profile_save_btn')));
      await tester.pump();

      expect(
        find.text('Enter a valid phone number (7–20 digits)'),
        findsOneWidget,
      );

      // Empty name validation
      await tester.enterText(
        find.byKey(const ValueKey('edit_profile_name_field')),
        '',
      );
      await tester.tap(find.byKey(const ValueKey('edit_profile_save_btn')));
      await tester.pump();
      expect(find.text('Full name is required'), findsOneWidget);
    });

    testWidgets('ProfileAvatarWidget decodes valid data URI image cleanly without throwing', (tester) async {
      final tinyPng = base64Encode(const <int>[
        137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1,
        0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 10, 73, 68, 65, 84,
        120, 156, 99, 0, 1, 0, 0, 5, 0, 1, 13, 10, 45, 180, 0, 0, 0, 0, 73, 69,
        78, 68, 174, 66, 96, 130,
      ]);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Center(
              child: ProfileAvatarWidget(
                avatarUrl: 'data:image/png;base64,$tinyPng',
                displayName: 'Jordan Miles',
                email: 'jordan@vertexdocs.io',
                size: 72,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(Image), findsOneWidget);
    });

    testWidgets('Sign Out confirmation dialog signs out and navigates to login route', (tester) async {
      tester.view.physicalSize = const Size(540, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final auth = _TestAuthProvider(sampleUser);
      await tester.pumpWidget(
        wrapWithProviders(
          const AccountSettingsScreen(autoFetch: false),
          authProvider: auth,
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('account_settings_sign_out_btn')),
        350,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const ValueKey('account_settings_sign_out_btn')));
      await tester.pumpAndSettle();

      expect(find.text('Sign Out?'), findsOneWidget);
      final confirmBtn = find.widgetWithText(ElevatedButton, 'Sign Out').last;
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      expect(auth.isAuthenticated, isFalse);
      expect(find.text('LOGIN_ROUTE'), findsOneWidget);
    });

    testWidgets('LoginHistoryScreen, SupportCenterScreen, AccountSecurityScreen & ActiveSessionsScreen render cleanly in Light Mode', (tester) async {
      for (final widget in <Widget>[
        const LoginHistoryScreen(),
        const SupportCenterScreen(),
        const AccountSecurityScreen(),
        const ActiveSessionsScreen(),
      ]) {
        await tester.pumpWidget(wrapWithProviders(widget));
        await tester.pump(const Duration(milliseconds: 100));
        final ctx = tester.element(find.byType(Scaffold).first);
        expect(Theme.of(ctx).brightness, Brightness.light);
        expect(tester.takeException(), isNull);
      }
    });
  });
}
