import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/core/localization/locale_provider.dart';
import 'package:vertexdoxs/core/theme/app_theme.dart';
import 'package:vertexdoxs/core/theme/theme_provider.dart';
import 'package:vertexdoxs/features/admin/screens/admin_dashboard_screen.dart';
import 'package:vertexdoxs/features/admin/services/admin_api_service.dart';
import 'package:vertexdoxs/features/auth/models/user_model.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/auth/screens/login_screen.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/splash/screens/splash_screen.dart';

class _StubAuthProvider extends AuthProvider {
  UserModel? _stubUser;
  final bool _authResult;
  _StubAuthProvider(this._stubUser, {bool authResult = true})
    : _authResult = authResult;

  @override
  UserModel? get currentUser => _stubUser;

  @override
  bool get isAuthenticated => _stubUser != null;

  @override
  Future<bool> initializeAuth() async => _authResult && _stubUser != null;

  @override
  Future<bool> login({required String email, required String password}) async {
    return _stubUser != null;
  }

  @override
  Future<void> logout() async {
    _stubUser = null;
    notifyListeners();
  }
}

class _FakeAdminApiService implements AdminApiService {
  bool createCalled = false;
  String? createdRole;
  List<String>? createdPermissions;
  bool updatePermsCalled = false;
  List<String>? updatedPermissions;
  bool failStats = false;
  Duration statsDelay = Duration.zero;
  List<Map<String, dynamic>> stubRecentActivity = const [];
  bool stubPresenceEnabled = false;
  int loginHistoryCalls = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<AdminDashboardStats> getDashboardStats({int days = 30}) async {
    if (statsDelay > Duration.zero) {
      await Future.delayed(statsDelay);
    }
    if (failStats) {
      throw Exception('Network timeout');
    }
    return AdminDashboardStats(
      totalUsers: 50,
      activeUsers: 48,
      suspendedUsers: 2,
      newRegistrations: 4,
      freeUsers: 40,
      premiumUsers: 10,
      verifiedRevenuePaise: 19900,
      successfulPayments: 2,
      failedPayments: 0,
      totalDocuments: 80,
      totalStorageBytes: 1024000,
      completedDocumentOps: 20,
      failedDocumentOps: 0,
      aiRequests: 10,
      databaseStatus: 'ONLINE',
      aiStatus: 'ONLINE',
      storageStatus: 'LOCAL_ONLY',
      uptimeSeconds: 100,
      nodeVersion: 'v22.0.0',
      recentActivity: stubRecentActivity,
    );
  }

  @override
  Future<Map<String, dynamic>> getDocumentAnalytics({int days = 30}) async {
    return {
      'operationsByTool': [
        {'tool': 'MERGE_PDF', 'success': 12, 'failed': 0, 'avgDurationMs': 240},
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> getAiManagement() async {
    return {
      'configuredModel': 'qwen2.5:7b',
      'ollama': {'isOnline': true, 'latencyMs': 45},
      'metrics': {
        'totalRequests': 10,
        'dailyRequests': 4,
        'monthlyRequests': 10,
        'failedRequests': 0,
        'consentedUsers': 8,
        'nonConsentedUsers': 2,
      },
    };
  }

  @override
  Future<Map<String, dynamic>> getStorageOverview() async {
    return {
      'totals': {'totalDocumentBytes': 1024000, 'totalDocuments': 80},
      'service': {'driver': 'local', 'region': 'local', 'reachable': true},
    };
  }

  @override
  Future<Map<String, dynamic>> getSystemHealth() async {
    return {
      'services': [
        {'name': 'PostgreSQL', 'details': 'Connected', 'status': 'ONLINE'},
      ],
    };
  }

  @override
  Future<List<AdminAuditLogItem>> getAuditLogs({int limit = 50}) async {
    return [
      AdminAuditLogItem(
        id: 'log_1',
        action: 'ADMIN_LOGIN_SUCCESS',
        actorEmail: 'sa@example.com',
        actorRole: 'SUPER_ADMIN',
        result: 'SUCCESS',
        createdAt: DateTime(2026, 12, 2, 14, 0),
      ),
      AdminAuditLogItem(
        id: 'log_2',
        action: 'USER_STATUS_UPDATED',
        actorEmail: 'sa@example.com',
        actorRole: 'SUPER_ADMIN',
        result: 'SUCCESS',
        createdAt: DateTime(2026, 12, 2, 14, 5),
      ),
    ];
  }

  @override
  Future<Map<String, dynamic>> getRolesMatrix() async {
    return {
      'roles': [
        {
          'role': 'OPERATIONS_ADMIN',
          'label': 'Operations Administrator',
          'description': 'Ops role',
          'permissions': ['DASHBOARD_VIEW', 'USERS_VIEW', 'USERS_MANAGE'],
        },
        {
          'role': 'FINANCE_ADMIN',
          'label': 'Finance Administrator',
          'description': 'Finance role',
          'permissions': ['DASHBOARD_VIEW', 'PAYMENTS_VIEW', 'PAYMENTS_REFUND'],
        },
        {
          'role': 'SUPPORT_ADMIN',
          'label': 'Support Administrator',
          'description': 'Support role',
          'permissions': ['DASHBOARD_VIEW', 'USERS_VIEW', 'SUPPORT_VIEW'],
        },
      ],
    };
  }

  @override
  Future<List<AdminUserItem>> listUsers({
    int page = 1,
    int limit = 20,
    String? search,
    String? role,
    String? status,
  }) async {
    return [
      AdminUserItem(
        id: 'ops_1',
        email: 'ops@example.com',
        fullName: 'Ops Admin',
        role: 'OPERATIONS_ADMIN',
        isActive: true,
        storagePlan: 'FREE',
        subscriptionStatus: 'FREE',
        storageUsedBytes: '0',
        useCustomPermissions: true,
        customPermissions: const ['DASHBOARD_VIEW', 'USERS_VIEW'],
      ),
    ];
  }

  @override
  Future<Map<String, dynamic>> createAdmin({
    required String fullName,
    required String email,
    required String password,
    required String role,
    List<String>? permissions,
  }) async {
    createCalled = true;
    createdRole = role;
    createdPermissions = permissions;
    return {'id': 'new_admin_1', 'email': email, 'role': role};
  }

  @override
  Future<Map<String, dynamic>> updateAdminPermissions(
    String userId, {
    required List<String> permissions,
    bool useCustomPermissions = true,
  }) async {
    updatePermsCalled = true;
    updatedPermissions = permissions;
    return {'id': userId, 'effectivePermissions': permissions};
  }

  @override
  Future<List<AdminLoginHistoryItem>> getLoginHistory({
    int limit = 50,
    String? success,
  }) async {
    loginHistoryCalls += 1;
    return [
      AdminLoginHistoryItem(
        id: 'lh_1',
        email: 'user@example.com',
        role: 'USER',
        success: true,
        failureReason: null,
        createdAt: DateTime(2026, 12, 8, 15, 0),
      ),
      AdminLoginHistoryItem(
        id: 'lh_2',
        email: 'sa@example.com',
        role: 'SUPER_ADMIN',
        success: true,
        failureReason: 'LOGOUT',
        createdAt: DateTime(2026, 12, 8, 15, 5),
      ),
    ];
  }

  @override
  Future<Map<String, dynamic>> getPresence() async {
    if (!stubPresenceEnabled) {
      throw UnimplementedError('Presence stub disabled for legacy snapshot test');
    }
    return {
      'onlineCount': 1,
      'offlineCount': 49,
      'activeSessionsCount': 1,
      'onlineUsers': [
        {
          'id': 'u_1',
          'fullName': 'Live User',
          'email': 'liveuser@example.com',
          'role': 'USER',
          'activeSessionCount': 1,
        },
      ],
      'recentAuthEvents': [
        {
          'id': 'ev_1',
          'eventType': 'LOGOUT',
          'email': 'liveuser@example.com',
          'role': 'USER',
          'createdAt': '2026-12-08T10:00:00Z',
        },
      ],
    };
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  group('Flutter Admin Control Center RBAC & UI', () {
    test(
      'UserModel recognizes canonical and legacy admin roles & permissions',
      () {
        final regularUser = UserModel(
          id: '1',
          email: 'u@example.com',
          role: 'USER',
        );
        expect(regularUser.isAdmin, isFalse);
        expect(regularUser.hasAdminPermission('DASHBOARD_VIEW'), isFalse);

        final superAdmin = UserModel(
          id: '2',
          email: 'sa@example.com',
          role: 'SUPER_ADMIN',
        );
        expect(superAdmin.isAdmin, isTrue);
        expect(superAdmin.isSuperAdmin, isTrue);
        expect(superAdmin.hasAdminPermission('ROLES_MANAGE'), isTrue);

        final supportAdmin = UserModel(
          id: '3',
          email: 'sup@example.com',
          role: 'SUPPORT_ADMIN',
          adminPermissions: const [
            'DASHBOARD_VIEW',
            'USERS_VIEW',
            'SUPPORT_VIEW',
          ],
        );
        expect(supportAdmin.isAdmin, isTrue);
        expect(supportAdmin.isSuperAdmin, isFalse);
        expect(supportAdmin.hasAdminPermission('SUPPORT_VIEW'), isTrue);
        expect(supportAdmin.hasAdminPermission('PAYMENTS_VIEW'), isFalse);
      },
    );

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

    testWidgets('Normal USER is blocked from AdminDashboardScreen', (
      tester,
    ) async {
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

    testWidgets(
      'SUPER_ADMIN renders AdminDashboardScreen in Dark and Light mode and captures screenshots',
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

        await tester.runAsync(
          () => themeProvider.setThemeMode(ThemeMode.light),
        );
        await tester.pumpAndSettle();
        expect(find.text('Overview'), findsOneWidget);

        final outDir = Directory(
          r'C:\Users\aswin\.gemini\antigravity\brain\dede5056-190e-480c-b4c0-4f79389703fe\screenshots',
        );
        if (outDir.existsSync()) {
          await tester.runAsync(() async {
            final boundaryLight =
                key.currentContext!.findRenderObject() as RenderRepaintBoundary;
            final imgLight = await boundaryLight.toImage(pixelRatio: 1.0);
            final bytesLight = await imgLight.toByteData(
              format: ui.ImageByteFormat.png,
            );
            File('${outDir.path}\\admin_mobile_light.png')
                .writeAsBytesSync(bytesLight!.buffer.asUint8List());
          });

          await tester.runAsync(
            () => themeProvider.setThemeMode(ThemeMode.dark),
          );
          await tester.pumpAndSettle();
          await tester.runAsync(() async {
            final boundaryDark =
                key.currentContext!.findRenderObject() as RenderRepaintBoundary;
            final imgDark = await boundaryDark.toImage(pixelRatio: 1.0);
            final bytesDark = await imgDark.toByteData(
              format: ui.ImageByteFormat.png,
            );
            File('${outDir.path}\\admin_mobile_dark.png')
                .writeAsBytesSync(bytesDark!.buffer.asUint8List());
          });
        }
      },
    );

    test('UserModel.toJson and fromJson preserve adminPermissions across cold-start cache', () {
      final original = UserModel(
        id: 'adm1',
        email: 'restricted@example.com',
        role: 'OPERATIONS_ADMIN',
        adminPermissions: const ['DASHBOARD_VIEW', 'USERS_VIEW'],
      );
      final restored = UserModel.fromJson(original.toJson());
      expect(restored.isAdmin, isTrue);
      expect(restored.isSuperAdmin, isFalse);
      expect(restored.adminPermissions, ['DASHBOARD_VIEW', 'USERS_VIEW']);
      expect(restored.hasAdminPermission('USERS_VIEW'), isTrue);
      expect(restored.hasAdminPermission('USERS_MANAGE'), isFalse);
    });

    testWidgets(
      'LoginScreen routes USER to /dashboard and SUPER_ADMIN / restricted admin to /admin',
      (tester) async {
        tester.view.physicalSize = const Size(540, 1280);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        Future<String?> runLoginRouting(UserModel user) async {
          String? navigatedTo;
          final auth = _StubAuthProvider(user);
          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider<AuthProvider>.value(value: auth),
                ChangeNotifierProvider(create: (_) => ThemeProvider()),
                ChangeNotifierProvider(create: (_) => LocaleProvider()),
                ChangeNotifierProvider(create: (_) => DocumentProvider()),
              ],
              child: MaterialApp(
                home: const LoginScreen(),
                routes: {
                  '/dashboard': (_) {
                    navigatedTo = '/dashboard';
                    return const Scaffold(body: Text('User Dashboard'));
                  },
                  '/admin': (_) {
                    navigatedTo = '/admin';
                    return const Scaffold(body: Text('Admin Dashboard'));
                  },
                },
              ),
            ),
          );
          await tester.pump();
          await tester.enterText(find.byType(TextFormField).at(0), user.email);
          await tester.enterText(
            find.byType(TextFormField).at(1),
            'Password123!',
          );
          await tester.ensureVisible(find.text('Sign In'));
          await tester.pump();
          await tester.tap(find.text('Sign In'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          // Clear widget tree before next sub-run
          await tester.pumpWidget(const SizedBox.shrink());
          return navigatedTo;
        }

        expect(
          await runLoginRouting(
            UserModel(id: 'u1', email: 'u@example.com', role: 'USER'),
          ),
          '/dashboard',
        );
        expect(
          await runLoginRouting(
            UserModel(id: 's1', email: 's@example.com', role: 'SUPER_ADMIN'),
          ),
          '/admin',
        );
        expect(
          await runLoginRouting(
            UserModel(
              id: 'r1',
              email: 'r@example.com',
              role: 'SUPPORT_ADMIN',
              adminPermissions: const ['DASHBOARD_VIEW', 'SUPPORT_VIEW'],
            ),
          ),
          '/admin',
        );
      },
    );

    testWidgets(
      'SplashScreen cold-start routes authenticated SUPER_ADMIN to /admin and USER to /dashboard',
      (tester) async {
        Future<String?> runSplash(UserModel user) async {
          String? landed;
          final auth = _StubAuthProvider(user, authResult: true);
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
          await tester.pump(const Duration(milliseconds: 500));
          await tester.pump(const Duration(milliseconds: 300));
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          return landed;
        }

        expect(
          await runSplash(
            UserModel(id: 'sa1', email: 'sa@example.com', role: 'SUPER_ADMIN'),
          ),
          '/admin',
        );
        expect(
          await runSplash(
            UserModel(id: 'u1', email: 'u@example.com', role: 'USER'),
          ),
          '/dashboard',
        );
      },
    );

    testWidgets(
      'Restricted admin sees only permitted drawer modules and cannot see Roles & Permissions',
      (tester) async {
        final auth = _StubAuthProvider(
          UserModel(
            id: 'sup1',
            email: 'sup@example.com',
            role: 'SUPPORT_ADMIN',
            adminPermissions: const ['DASHBOARD_VIEW', 'SUPPORT_VIEW'],
          ),
        );
        final fakeApi = _FakeAdminApiService();

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ],
            child: MaterialApp(
              home: AdminDashboardScreen(
                enableAutoRefresh: false,
                apiService: fakeApi,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open drawer
        await tester.tap(find.byTooltip('Open navigation menu'));
        await tester.pumpAndSettle();

        expect(find.text('Overview'), findsWidgets);
        expect(find.text('Support Tickets'), findsOneWidget);
        expect(find.text('Roles & Permissions'), findsNothing);
        expect(find.text('Payments'), findsNothing);
      },
    );

    testWidgets(
      'SUPER_ADMIN can create restricted admin and edit existing admin permissions',
      (tester) async {
        final auth = _StubAuthProvider(
          UserModel(id: 'sa1', email: 'sa@example.com', role: 'SUPER_ADMIN'),
        );
        final fakeApi = _FakeAdminApiService();

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ],
            child: MaterialApp(
              home: AdminDashboardScreen(
                enableAutoRefresh: false,
                apiService: fakeApi,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open drawer and tap Roles & Permissions
        await tester.tap(find.byTooltip('Open navigation menu'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Roles & Permissions'));
        await tester.pumpAndSettle();

        expect(find.text('Create Administrator'), findsOneWidget);
        expect(
          find.text('ops@example.com • OPERATIONS_ADMIN (Restricted)'),
          findsOneWidget,
        );

        // Test Create Administrator dialog
        await tester.tap(find.text('Create Administrator'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).at(0), 'New Ops');
        await tester.enterText(
          find.byType(TextField).at(1),
          'newops@example.com',
        );
        await tester.enterText(find.byType(TextField).at(2), 'StrongPass123!');
        await tester.tap(find.text('Create Admin'));
        await tester.pumpAndSettle();

        expect(fakeApi.createCalled, isTrue);
        expect(fakeApi.createdRole, 'OPERATIONS_ADMIN');
        expect(fakeApi.createdPermissions, isNotEmpty);

        // Test Edit Permissions dialog
        await tester.tap(find.text('Permissions').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save Permissions'));
        await tester.pumpAndSettle();

        expect(fakeApi.updatePermsCalled, isTrue);
        expect(fakeApi.updatedPermissions, contains('DASHBOARD_VIEW'));
      },
    );

    testWidgets(
      'Session expiry / logout revokes AdminDashboardScreen access immediately',
      (tester) async {
        final auth = _StubAuthProvider(
          UserModel(id: 'sa1', email: 'sa@example.com', role: 'SUPER_ADMIN'),
        );
        final fakeApi = _FakeAdminApiService();

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ],
            child: MaterialApp(
              home: AdminDashboardScreen(
                enableAutoRefresh: false,
                apiService: fakeApi,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Overview'), findsOneWidget);

        await auth.logout();
        await tester.pumpAndSettle();
        expect(find.text('Access Restricted'), findsOneWidget);
      },
    );

    testWidgets(
      'Super Admin Overview renders branded header, welcome card, stats, quick actions, and bottom nav',
      (tester) async {
        tester.view.physicalSize = const Size(540, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final auth = _StubAuthProvider(
          UserModel(
            id: 'sa1',
            email: 'sa@example.com',
            fullName: 'Super Admin',
            role: 'SUPER_ADMIN',
          ),
        );
        final fakeApi = _FakeAdminApiService()
          ..stubRecentActivity = [
            {
              'action': 'ADMIN_LOGIN_SUCCESS',
              'actorEmail': 'sa@example.com',
              'actorRole': 'SUPER_ADMIN',
              'result': 'SUCCESS',
              'createdAt': '2026-12-02T08:30:00Z',
            },
          ];

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: AdminDashboardScreen(
                enableAutoRefresh: false,
                apiService: fakeApi,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('JM Vertex Docs'), findsOneWidget);
        expect(find.text('Admin Dashboard'), findsOneWidget);
        expect(find.text('SUPER ADMIN'), findsOneWidget);
        expect(find.text('Welcome, Super Admin!'), findsOneWidget);
        expect(find.text('Manage your platform efficiently.'), findsOneWidget);
        expect(find.text('Total Users'), findsOneWidget);
        expect(find.text('Verified Revenue'), findsOneWidget);
        expect(find.text('Subscriptions'), findsOneWidget);
        expect(find.text('Storage Used'), findsOneWidget);
        expect(find.text('Manage Users'), findsOneWidget);
        expect(find.text('View Documents'), findsOneWidget);
        expect(find.text('View Analytics'), findsOneWidget);
        expect(find.text('Settings'), findsWidgets);
        expect(find.text('Recent Admin Activity'), findsOneWidget);
        expect(find.text('ADMIN_LOGIN_SUCCESS'), findsOneWidget);
        expect(find.byType(NavigationBar), findsOneWidget);

        // Test bottom navigation switching: Analytics -> Logs (with Login History filter) -> Settings -> Overview
        await tester.tap(find.text('Analytics'));
        await tester.pumpAndSettle();
        expect(find.text('MERGE_PDF'), findsOneWidget);

        await tester.tap(find.text('Logs'));
        await tester.pumpAndSettle();
        expect(find.text('All Audit Logs'), findsOneWidget);
        expect(find.text('Login History'), findsOneWidget);
        expect(find.text('USER_STATUS_UPDATED'), findsOneWidget);

        await tester.tap(find.text('Login History'));
        await tester.pumpAndSettle();
        expect(fakeApi.loginHistoryCalls, greaterThanOrEqualTo(1));
        expect(find.text('LOGIN'), findsOneWidget);
        expect(find.text('LOGOUT'), findsWidgets);
        expect(find.textContaining('user@example.com'), findsOneWidget);
        expect(find.text('USER_STATUS_UPDATED'), findsNothing);

        await tester.tap(find.text('Settings').last);
        await tester.pumpAndSettle();
        expect(find.text('Administrator Profile'), findsOneWidget);
      },
    );

    testWidgets(
      'Restricted admin only sees permitted bottom nav tabs and cannot access restricted modules',
      (tester) async {
        final auth = _StubAuthProvider(
          UserModel(
            id: 'sup1',
            email: 'support@example.com',
            role: 'SUPPORT_ADMIN',
            adminPermissions: const [
              'DASHBOARD_VIEW',
              'USERS_VIEW',
              'SUPPORT_VIEW',
            ],
          ),
        );
        final fakeApi = _FakeAdminApiService();

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: AdminDashboardScreen(
                enableAutoRefresh: false,
                apiService: fakeApi,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(NavigationBar), findsOneWidget);
        expect(find.text('Overview'), findsOneWidget);
        expect(find.text('Users'), findsOneWidget);
        expect(find.text('Analytics'), findsNothing);
        expect(find.text('Logs'), findsNothing);
      },
    );

    testWidgets(
      'AdminDashboardScreen handles loading, error + retry, and empty states cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(540, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final auth = _StubAuthProvider(
          UserModel(id: 'sa1', email: 'sa@example.com', role: 'SUPER_ADMIN'),
        );
        final fakeApi = _FakeAdminApiService()
          ..statsDelay = const Duration(milliseconds: 80)
          ..failStats = true;

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: AdminDashboardScreen(
                enableAutoRefresh: false,
                apiService: fakeApi,
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        await tester.pump(const Duration(milliseconds: 120));
        await tester.pumpAndSettle();
        expect(find.text('Retry'), findsOneWidget);

        fakeApi.failStats = false;
        await tester.tap(find.text('Retry'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        await tester.pumpAndSettle();
        expect(find.text('No recent activity recorded.'), findsOneWidget);
      },
    );

    testWidgets(
      'Overview displays live presence and recent login/logout events when presence is available',
      (tester) async {
        tester.view.physicalSize = const Size(540, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final auth = _StubAuthProvider(
          UserModel(id: 'sa1', email: 'sa@example.com', role: 'SUPER_ADMIN'),
        );
        final fakeApi = _FakeAdminApiService()..stubPresenceEnabled = true;

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              ChangeNotifierProvider(create: (_) => ThemeProvider()),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: AdminDashboardScreen(
                enableAutoRefresh: false,
                apiService: fakeApi,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Live Presence & Sessions'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Live Presence & Sessions'), findsOneWidget);
        expect(find.text('Online: 1'), findsOneWidget);
        expect(find.text('Active Sessions: 1'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('Recent Login / Logout Events'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('Recent Login / Logout Events'), findsOneWidget);
        expect(find.text('LOGOUT'), findsOneWidget);
      },
    );
  });
}
