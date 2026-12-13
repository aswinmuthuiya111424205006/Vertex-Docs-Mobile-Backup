import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/core/storage/preference_storage.dart';
import 'package:vertexdoxs/core/theme/theme_provider.dart';
import 'package:vertexdoxs/features/auth/models/user_model.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/models/document_model.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/core/localization/locale_provider.dart';
import 'package:vertexdoxs/features/splash/screens/splash_screen.dart';

class _StubAuthProvider extends AuthProvider {
  _StubAuthProvider(this._user, {required this.authResult});

  final UserModel? _user;
  final bool authResult;

  @override
  UserModel? get currentUser => _user;

  @override
  bool get isAuthenticated => _user != null && authResult;

  @override
  Future<bool> initializeAuth() async => authResult;
}

UserModel _makeUser({required String id, required String role}) {
  return UserModel(
    id: id,
    email: '$id@example.test',
    fullName: 'Test User',
    role: role,
    storageQuotaBytes: 100 * 1024 * 1024,
    storageUsedBytes: 0,
    createdAt: DateTime(2026, 1, 1),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'SplashScreen navigates to /login promptly without artificial 350ms delay when unauthenticated',
    (tester) async {
      String? landed;
      final auth = _StubAuthProvider(null, authResult: false);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ChangeNotifierProvider(create: (_) => LocaleProvider()),
            ChangeNotifierProvider(create: (_) => DocumentProvider()),
          ],
          child: MaterialApp(
            home: const SplashScreen(),
            routes: {
              '/login': (_) {
                landed = '/login';
                return const Scaffold(body: Text('Login Screen'));
              },
              '/dashboard': (_) {
                landed = '/dashboard';
                return const Scaffold(body: Text('Dashboard'));
              },
            },
          ),
        ),
      );

      // Post-frame callback runs initializeAuth() and triggers navigation immediately
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();

      expect(landed, '/login');
    },
  );

  testWidgets(
    'SplashScreen routes cached SUPER_ADMIN to /admin and USER to /dashboard without 350ms wait',
    (tester) async {
      Future<String?> runSplash(UserModel user) async {
        String? landed;
        final auth = _StubAuthProvider(user, authResult: true);
        await tester.pumpWidget(
          MultiProvider(
            key: UniqueKey(),
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              ChangeNotifierProvider(create: (_) => ThemeProvider()),
              ChangeNotifierProvider(create: (_) => LocaleProvider()),
              ChangeNotifierProvider(create: (_) => DocumentProvider()),
            ],
            child: MaterialApp(
              home: const SplashScreen(),
              routes: {
                '/dashboard': (_) {
                  landed = '/dashboard';
                  return const Scaffold(body: Text('User Dashboard'));
                },
                '/admin': (_) {
                  landed = '/admin';
                  return const Scaffold(body: Text('Admin Dashboard'));
                },
                '/login': (_) {
                  landed = '/login';
                  return const Scaffold(body: Text('Login'));
                },
              },
            ),
          ),
        );

        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpAndSettle();
        return landed;
      }

      expect(await runSplash(_makeUser(id: 'u1', role: 'USER')), '/dashboard');
      expect(
        await runSplash(_makeUser(id: 'a1', role: 'SUPER_ADMIN')),
        '/admin',
      );
    },
  );

  test('DocumentProvider.loadDocuments checks file existence asynchronously and reconciles missing local files', () async {
    final tempDir = await Directory.systemTemp.createTemp('phase7b_docs_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => tempDir.path,
        );
    try {
      final existingFile = File('${tempDir.path}/present.pdf');
      await existingFile.writeAsBytes([0x25, 0x50, 0x44, 0x46]);

      final presentDoc = DocumentModel(
        id: 'doc-present',
        title: 'Present PDF',
        fileName: 'present.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: 4,
        storagePath: existingFile.path,
        syncStatus: SyncStatus.localOnly,
        createdAt: DateTime(2026, 12, 1),
        updatedAt: DateTime(2026, 12, 1),
      );

      final missingCloudBackedDoc = DocumentModel(
        id: 'doc-missing',
        title: 'Missing Local Cloud PDF',
        fileName: 'missing.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: 120,
        storagePath: '${tempDir.path}/does_not_exist.pdf',
        storageKey: 'cloud/doc-missing.pdf',
        syncStatus: SyncStatus.synced,
        createdAt: DateTime(2026, 12, 1),
        updatedAt: DateTime(2026, 12, 1),
      );

      await PreferenceStorage.saveLocalDrafts([
        presentDoc.toJson(),
        missingCloudBackedDoc.toJson(),
      ], 'user-7b');

      final provider = DocumentProvider();
      await provider.loadDocuments('user-7b');

      final loadedPresent = provider.documents.firstWhere(
        (d) => d.id == 'doc-present',
      );
      final loadedMissing = provider.documents.firstWhere(
        (d) => d.id == 'doc-missing',
      );

      expect(loadedPresent.storagePath, existingFile.path);
      expect(loadedPresent.syncStatus, SyncStatus.localOnly);
      expect(loadedMissing.syncStatus, SyncStatus.cloudOnly);
    } finally {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            null,
          );
      await tempDir.delete(recursive: true);
    }
  });
}
