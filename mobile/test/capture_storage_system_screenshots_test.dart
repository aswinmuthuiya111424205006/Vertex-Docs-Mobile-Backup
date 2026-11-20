import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/core/localization/app_localizations.dart';
import 'package:vertexdoxs/core/localization/locale_provider.dart';
import 'package:vertexdoxs/core/storage/preference_storage.dart';
import 'package:vertexdoxs/core/theme/app_theme.dart';
import 'package:vertexdoxs/core/theme/theme_provider.dart';
import 'package:vertexdoxs/features/auth/models/user_model.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/models/document_model.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/documents/screens/documents_screen.dart';
import 'package:vertexdoxs/features/documents/widgets/cloud_migration_sheet.dart';
import 'package:vertexdoxs/features/documents/widgets/storage_limit_dialog.dart';
import 'package:vertexdoxs/features/subscription/models/subscription_plan_model.dart';
import 'package:vertexdoxs/features/subscription/providers/subscription_provider.dart';
import 'package:vertexdoxs/features/subscription/screens/cloud_storage_upgrade_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('Capture 100MB Storage Bar, Cloud Upgrade, and Migration UI', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final outDir = Directory(r'C:\Users\aswin\.gemini\antigravity\brain\0eb76e04-b0b2-4ab6-b382-c03f64ce9ebe');
    if (!outDir.existsSync()) {
      outDir.createSync(recursive: true);
    }

    final localeProvider = LocaleProvider(initialLocale: const Locale('en'));
    final themeProvider = ThemeProvider(initialMode: ThemeMode.light);

    // Mock User
    final testUser = UserModel(
      id: 'test_user_storage',
      email: 'alex@vertexdocs.com',
      fullName: 'Alex Vance',
      role: 'USER',
      storageQuotaBytes: 104857600, // 100 MB
      storageUsedBytes: 34603008, // ~33 MB
      storagePlan: 'FREE',
    );

    // Mock Documents
    final now = DateTime.now();
    final docs = <DocumentModel>[
      DocumentModel(
        id: 'doc_1',
        userId: 'test_user_storage',
        title: 'Quarterly_Financial_Report_2026.pdf',
        fileName: 'Quarterly_Financial_Report_2026.pdf',
        fileSizeBytes: 14680064, // 14 MB
        mimeType: 'application/pdf',
        storagePath: '/vault_documents/test_user_storage/Quarterly_Financial_Report_2026.pdf',
        createdAt: now.subtract(const Duration(hours: 2)),
        updatedAt: now.subtract(const Duration(hours: 2)),
      ),
      DocumentModel(
        id: 'doc_2',
        userId: 'test_user_storage',
        title: 'Board_Meeting_Minutes_Compressed.pdf',
        fileName: 'Board_Meeting_Minutes_Compressed.pdf',
        fileSizeBytes: 8388608, // 8 MB
        mimeType: 'application/pdf',
        storagePath: '/vault_documents/test_user_storage/Board_Meeting_Minutes_Compressed.pdf',
        createdAt: now.subtract(const Duration(hours: 5)),
        updatedAt: now.subtract(const Duration(hours: 5)),
      ),
      DocumentModel(
        id: 'doc_3',
        userId: 'test_user_storage',
        title: 'Signed_Partnership_Agreement.pdf',
        fileName: 'Signed_Partnership_Agreement.pdf',
        fileSizeBytes: 11534336, // 11 MB
        mimeType: 'application/pdf',
        storagePath: '/vault_documents/test_user_storage/Signed_Partnership_Agreement.pdf',
        createdAt: now.subtract(const Duration(days: 1)),
        updatedAt: now.subtract(const Duration(days: 1)),
      ),
    ];

    await PreferenceStorage.saveLocalUploadedDocs(
      docs.map((d) => d.toJson()).toList(),
      testUser.id,
    );

    final docProvider = DocumentProvider();
    docProvider.setDocumentsForTesting(docs);

    final subProvider = SubscriptionProvider();
    subProvider.setPlansForTesting([
      const SubscriptionPlanModel(
        id: 'plan_pro_monthly',
        name: 'Pro Monthly',
        description: 'Ideal for everyday power users and PDF workflows',
        price: 49,
        pricePaise: 4900,
        currency: 'INR',
        billingCycle: 'monthly',
        durationDays: 30,
        storageQuotaBytes: 5368709120, // 5 GB
        storageQuotaLabel: '5 GB Cloud Vault',
        features: ['5 GB Private Cloud Vault', 'Multi-device automatic sync', 'Full 72 PDF Operations', 'Priority AI processing'],
      ),
      const SubscriptionPlanModel(
        id: 'plan_pro_yearly',
        name: 'Pro Yearly',
        description: 'Best value for professionals and document teams',
        price: 499,
        pricePaise: 49900,
        currency: 'INR',
        billingCycle: 'yearly',
        durationDays: 365,
        storageQuotaBytes: 5368709120, // 5 GB
        storageQuotaLabel: '5 GB Cloud Vault',
        popular: true,
        savingsBadge: 'Save 15%',
        features: ['5 GB Private Cloud Vault', 'Multi-device automatic sync', 'Full 72 PDF Operations', 'Priority AI processing', 'Save 15% with annual billing'],
      ),
    ]);

    final authProvider = AuthProvider()..setCurrentUserForTesting(testUser);

    // 1. Capture Documents Screen with 100 MB Local Storage Bar
    final key1 = GlobalKey();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: themeProvider),
          ChangeNotifierProvider.value(value: localeProvider),
          ChangeNotifierProvider.value(value: authProvider),
          ChangeNotifierProvider.value(value: docProvider),
          ChangeNotifierProvider.value(value: subProvider),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: RepaintBoundary(
            key: key1,
            child: const Scaffold(body: DocumentsScreen()),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.runAsync(() async {
      final boundary = key1.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      final bytes = byteData!.buffer.asUint8List();
      final file = File('${outDir.path}\\jm_doxs_documents_screen_100mb_vault.png');
      await file.writeAsBytes(bytes);
    });

    // 2. Capture Cloud Storage Upgrade Screen
    final key2 = GlobalKey();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: themeProvider),
          ChangeNotifierProvider.value(value: localeProvider),
          ChangeNotifierProvider.value(value: authProvider),
          ChangeNotifierProvider.value(value: docProvider),
          ChangeNotifierProvider.value(value: subProvider),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: RepaintBoundary(
            key: key2,
            child: const CloudStorageUpgradeScreen(),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.runAsync(() async {
      final boundary = key2.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      final bytes = byteData!.buffer.asUint8List();
      final file = File('${outDir.path}\\jm_doxs_cloud_storage_upgrade_screen.png');
      await file.writeAsBytes(bytes);
    });

    // 3. Capture Cloud Migration Sheet
    final key3 = GlobalKey();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: themeProvider),
          ChangeNotifierProvider.value(value: localeProvider),
          ChangeNotifierProvider.value(value: authProvider),
          ChangeNotifierProvider.value(value: docProvider),
          ChangeNotifierProvider.value(value: subProvider),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: RepaintBoundary(
              key: key3,
              child: Center(
                child: CloudMigrationSheet(documentsToUpload: docs),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.runAsync(() async {
      final boundary = key3.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      final bytes = byteData!.buffer.asUint8List();
      final file = File('${outDir.path}\\jm_doxs_cloud_migration_sheet.png');
      await file.writeAsBytes(bytes);
    });

    // 4. Capture Storage Limit Dialog
    final key4 = GlobalKey();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: themeProvider),
          ChangeNotifierProvider.value(value: localeProvider),
          ChangeNotifierProvider.value(value: authProvider),
          ChangeNotifierProvider.value(value: docProvider),
          ChangeNotifierProvider.value(value: subProvider),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: RepaintBoundary(
              key: key4,
              child: const Center(
                child: StorageLimitDialog(
                  currentUsageBytes: 98000000,
                  requiredBytes: 15000000,
                  quotaBytes: 104857600,
                  isPostExecutionWarning: false,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.runAsync(() async {
      final boundary = key4.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      final bytes = byteData!.buffer.asUint8List();
      final file = File('${outDir.path}\\jm_doxs_storage_limit_dialog.png');
      await file.writeAsBytes(bytes);
    });
  });
}
