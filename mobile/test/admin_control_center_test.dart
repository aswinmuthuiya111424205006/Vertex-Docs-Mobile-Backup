import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/core/theme/app_theme.dart';
import 'package:vertexdoxs/core/theme/theme_provider.dart';
import 'package:vertexdoxs/features/admin/screens/admin_dashboard_screen.dart';
import 'package:vertexdoxs/features/admin/services/admin_api_service.dart';
import 'package:vertexdoxs/features/auth/models/user_model.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';

class _StubAuthProvider extends AuthProvider {
  UserModel? _stubUser;
  _StubAuthProvider(this._stubUser);

  @override
  UserModel? get currentUser => _stubUser;

  @override
  bool get isAuthenticated => _stubUser != null;

  @override
  Future<void> logout() async {
    _stubUser = null;
    notifyListeners();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  group('Flutter Admin Control Center RBAC & UI', () {
    test('UserModel recognizes canonical and legacy admin roles & permissions', () {
      final regularUser = UserModel(id: '1', email: 'u@example.com', role: 'USER');
      expect(regularUser.isAdmin, isFalse);
      expect(regularUser.hasAdminPermission('DASHBOARD_VIEW'), isFalse);

      final superAdmin = UserModel(id: '2', email: 'sa@example.com', role: 'SUPER_ADMIN');
      expect(superAdmin.isAdmin, isTrue);
      expect(superAdmin.isSuperAdmin, isTrue);
      expect(superAdmin.hasAdminPermission('ROLES_MANAGE'), isTrue);

      final supportAdmin = UserModel(
        id: '3',
        email: 'sup@example.com',
        role: 'SUPPORT_ADMIN',
        adminPermissions: const ['DASHBOARD_VIEW', 'USERS_VIEW', 'SUPPORT_VIEW'],
      );
      expect(supportAdmin.isAdmin, isTrue);
      expect(supportAdmin.isSuperAdmin, isFalse);
      expect(supportAdmin.hasAdminPermission('SUPPORT_VIEW'), isTrue);
      expect(supportAdmin.hasAdminPermission('PAYMENTS_VIEW'), isFalse);
    });

    test('AdminDashboardStats parses backend /api/admin/dashboard JSON', () {
      final stats = AdminDashboardStats.fromJson({
        'generatedAt': '2026-11-29T12:00:00Z',
        'kpis': {
          'totalUsers': 90,
          'activeUsers': 88,
          'suspendedUsers': 2,
          'newRegistrations': 5,
          'freeSubscriptions': 80,
          'premiumSubscriptions': 10,
          'verifiedRevenuePaise': 49900,
          'successfulPayments': 3,
          'failedPayments': 1,
          'totalDocuments': 120,
          'totalStorageBytes': 2048000,
          'completedDocumentOps': 40,
          'failedDocumentOps': 2,
          'aiRequests': 15,
        },
        'system': {
          'databaseStatus': 'ONLINE',
          'aiStatus': 'OFFLINE',
          'storageStatus': 'LOCAL_ONLY',
          'uptimeSeconds': 300,
          'nodeVersion': 'v22.0.0',
        },
        'recentActivity': [],
      });
      expect(stats.totalUsers, 90);
      expect(stats.verifiedRevenuePaise, 49900);
      expect(stats.databaseStatus, 'ONLINE');
      expect(stats.aiStatus, 'OFFLINE');
    });

    testWidgets('Normal USER is blocked from AdminDashboardScreen', (tester) async {
      final auth = _StubAuthProvider(
        UserModel(id: 'u1', email: 'normal@example.com', role: 'USER'),
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            home: const AdminDashboardScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Administrator privileges required'), findsOneWidget);
      expect(find.text('Access Restricted'), findsOneWidget);
    });

    testWidgets('SUPER_ADMIN renders AdminDashboardScreen in Dark and Light mode and captures screenshots',
        (tester) async {
      tester.view.physicalSize = const Size(540, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final auth = _StubAuthProvider(
        UserModel(
          id: 'sa1',
          email: 'aswinmuthuiya111424205006@prathyusha.edu.in',
          role: 'SUPER_ADMIN',
        ),
      );
      final key = GlobalKey();
      final themeProvider = ThemeProvider();

      final sampleOverview = AdminDashboardStats(
        totalUsers: 90,
        activeUsers: 88,
        suspendedUsers: 2,
        newRegistrations: 5,
        freeUsers: 80,
        premiumUsers: 10,
        verifiedRevenuePaise: 49900,
        successfulPayments: 3,
        failedPayments: 0,
        totalDocuments: 120,
        totalStorageBytes: 2048000,
        completedDocumentOps: 40,
        failedDocumentOps: 1,
        aiRequests: 15,
        databaseStatus: 'ONLINE',
        aiStatus: 'ONLINE',
        storageStatus: 'ONLINE',
        uptimeSeconds: 300,
        nodeVersion: 'v22.0.0',
        recentActivity: const [],
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider<ThemeProvider>.value(value: themeProvider),
          ],
          child: Consumer<ThemeProvider>(
            builder: (_, tp, _) => RepaintBoundary(
              key: key,
              child: MaterialApp(
                theme: AppTheme.lightTheme,
                darkTheme: AppTheme.darkTheme,
                themeMode: tp.themeMode,
                home: AdminDashboardScreen(
                  enableAutoRefresh: false,
                  initialOverview: sampleOverview,
                ),
              ),
            ),
          ),
        ),
      );

      await tester.runAsync(() => themeProvider.setThemeMode(ThemeMode.light));
      await tester.pumpAndSettle();
      expect(find.text('Overview'), findsOneWidget);

      final outDir = Directory(
        r'C:\Users\aswin\.gemini\antigravity\brain\dede5056-190e-480c-b4c0-4f79389703fe\screenshots',
      );
      if (outDir.existsSync()) {
        await tester.runAsync(() async {
          final boundaryLight = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
          final imgLight = await boundaryLight.toImage(pixelRatio: 1.0);
          final bytesLight = await imgLight.toByteData(format: ui.ImageByteFormat.png);
          File('${outDir.path}\\admin_mobile_light.png').writeAsBytesSync(bytesLight!.buffer.asUint8List());
        });

        await tester.runAsync(() => themeProvider.setThemeMode(ThemeMode.dark));
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          final boundaryDark = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
          final imgDark = await boundaryDark.toImage(pixelRatio: 1.0);
          final bytesDark = await imgDark.toByteData(format: ui.ImageByteFormat.png);
          File('${outDir.path}\\admin_mobile_dark.png').writeAsBytesSync(bytesDark!.buffer.asUint8List());
        });
      }
    });
  });
}
