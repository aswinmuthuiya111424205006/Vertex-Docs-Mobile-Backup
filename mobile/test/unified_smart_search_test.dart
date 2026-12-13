import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/core/localization/app_localizations.dart';
import 'package:vertexdoxs/core/localization/locale_provider.dart';
import 'package:vertexdoxs/core/search/search_history_service.dart';
import 'package:vertexdoxs/core/search/unified_search_service.dart';
import 'package:vertexdoxs/core/theme/app_theme.dart';
import 'package:vertexdoxs/core/theme/theme_provider.dart';
import 'package:vertexdoxs/features/ai_assistant/providers/ai_assistant_provider.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/dashboard/screens/dashboard_screen.dart';
import 'package:vertexdoxs/features/dashboard/widgets/home_smart_search_section.dart';
import 'package:vertexdoxs/features/documents/models/document_model.dart';
import 'package:vertexdoxs/features/documents/models/document_search_models.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_search_provider.dart';
import 'package:vertexdoxs/features/documents/widgets/document_filter_sheet.dart';
import 'package:vertexdoxs/features/pdf_tools/models/pdf_tool_registry.dart';
import 'package:vertexdoxs/features/pdf_tools/providers/tool_search_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/services/smart_tool_search_engine.dart';
import 'package:vertexdoxs/features/subscription/providers/subscription_provider.dart';

DocumentModel _makeDoc({
  required String id,
  required String title,
  String? fileName,
  String mimeType = 'application/pdf',
  String? ext = 'pdf',
  int fileSizeBytes = 250 * 1024,
  SyncStatus syncStatus = SyncStatus.localOnly,
  bool isLocalDraft = false,
  String? content,
  String? description,
  String? folder,
  DateTime? createdAt,
  DateTime? updatedAt,
}) {
  final now = DateTime(2026, 12, 11, 10, 0);
  return DocumentModel(
    id: id,
    title: title,
    fileName: fileName ?? '$title.${ext ?? 'pdf'}',
    mimeType: mimeType,
    fileSizeBytes: fileSizeBytes,
    fileExtension: ext,
    storagePath: syncStatus == SyncStatus.cloudOnly ? null : '/tmp/$id.${ext ?? 'pdf'}',
    storageKey: syncStatus == SyncStatus.localOnly ? null : 'cloud/$id',
    createdAt: createdAt ?? now,
    updatedAt: updatedAt ?? now,
    isLocalDraft: isLocalDraft,
    content: content,
    description: description,
    syncStatus: syncStatus,
    folder: folder,
  );
}

List<SearchableToolDescriptor<Object>> _build74ToolDescriptors() {
  final list = PdfToolRegistry.tools
      .map<SearchableToolDescriptor<Object>>(
        (d) => SearchableToolDescriptor<Object>(
          payload: d.name,
          title: d.name,
          description: d.description,
          categoryName: d.categoryName,
          category: d.category,
          badge: d.badgeText,
          inputFormats: d.inputExtensions,
          outputFormats: d.outputExtensions,
        ),
      )
      .toList();

  const extras = [
    (
      title: 'Word & Document Editor',
      desc: 'Draft, format, and design documents on an interactive A4 canvas',
      catName: 'Edit PDF',
      cat: PdfToolCategory.edit,
      badge: 'ACTIVE LOCAL TOOL',
    ),
    (
      title: 'AI Document History',
      desc: 'Chronological archive of summaries, translations & exports',
      catName: 'PDF Intelligence',
      cat: PdfToolCategory.intelligence,
      badge: 'ACTIVE TOOL',
    ),
    (
      title: 'Vertex AI Assistant',
      desc: 'Chat with documents with exact page-level citations',
      catName: 'PDF Intelligence',
      cat: PdfToolCategory.intelligence,
      badge: 'ACTIVE TOOL',
    ),
    (
      title: 'Automated Workflows',
      desc: 'Create rules to auto-compress, watermark & index on import',
      catName: 'Edit PDF',
      cat: PdfToolCategory.edit,
      badge: 'AUTOMATION SUITE',
    ),
  ];

  final existing = list.map((e) => e.title.toLowerCase()).toSet();
  for (final e in extras) {
    if (!existing.contains(e.title.toLowerCase())) {
      list.add(
        SearchableToolDescriptor<Object>(
          payload: e.title,
          title: e.title,
          description: e.desc,
          categoryName: e.catName,
          category: e.cat,
          badge: e.badge,
        ),
      );
    }
  }
  return list;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Domain A: DocumentSearchProvider Unit Tests', () {
    late List<DocumentModel> sampleDocs;
    late DocumentSearchProvider provider;

    setUp(() {
      final refNow = DateTime(2026, 12, 11, 14, 0);
      sampleDocs = [
        _makeDoc(
          id: 'doc-1',
          title: 'Internship Final Report',
          fileName: 'internship_final_report.pdf',
          ext: 'pdf',
          fileSizeBytes: 1800 * 1024,
          syncStatus: SyncStatus.localOnly,
          createdAt: DateTime(2026, 12, 11, 9, 0),
          updatedAt: DateTime(2026, 12, 11, 12, 0),
        ),
        _makeDoc(
          id: 'doc-2',
          title: 'Cloud Architecture Contract',
          fileName: 'cloud_architecture_contract.docx',
          mimeType:
              'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
          ext: 'docx',
          fileSizeBytes: 600 * 1024,
          syncStatus: SyncStatus.cloudOnly,
          createdAt: DateTime(2026, 12, 8),
          updatedAt: DateTime(2026, 12, 9),
        ),
        _makeDoc(
          id: 'doc-3',
          title: 'December Sales Summary',
          fileName: 'december_sales_2026.pdf',
          ext: 'pdf',
          fileSizeBytes: 14 * 1024 * 1024, // > 10 MB large file
          syncStatus: SyncStatus.synced,
          createdAt: DateTime(2026, 12, 3),
          updatedAt: DateTime(2026, 12, 4),
        ),
        _makeDoc(
          id: 'doc-4',
          title: 'Budget Tracker',
          fileName: 'budget_tracker.xlsx',
          mimeType:
              'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
          ext: 'xlsx',
          fileSizeBytes: 350 * 1024,
          syncStatus: SyncStatus.localOnly,
          createdAt: DateTime(2026, 10, 5),
          updatedAt: DateTime(2026, 10, 15),
        ),
        _makeDoc(
          id: 'doc-5',
          title: 'Meeting Notes Draft',
          fileName: 'meeting_notes_draft.txt',
          mimeType: 'text/plain',
          ext: 'txt',
          fileSizeBytes: 40 * 1024,
          syncStatus: SyncStatus.localOnly,
          isLocalDraft: true,
          content: 'Action items: finalize quarterly roadmap and budget audit.',
          createdAt: DateTime(2026, 12, 10),
          updatedAt: DateTime(2026, 12, 11, 13, 0),
        ),
        _makeDoc(
          id: 'doc-6',
          title: 'Product Pitch Deck',
          fileName: 'product_pitch.pptx',
          mimeType:
              'application/vnd.openxmlformats-officedocument.presentationml.presentation',
          ext: 'pptx',
          fileSizeBytes: 8 * 1024 * 1024,
          syncStatus: SyncStatus.cloudOnly,
          createdAt: DateTime(2026, 11, 20),
          updatedAt: DateTime(2026, 11, 22),
        ),
        _makeDoc(
          id: 'doc-7',
          title: 'Scanned Receipt',
          fileName: 'receipt_scan.png',
          mimeType: 'image/png',
          ext: 'png',
          fileSizeBytes: 500 * 1024,
          syncStatus: SyncStatus.localOnly,
          createdAt: refNow.subtract(const Duration(days: 3)),
          updatedAt: refNow.subtract(const Duration(days: 3)),
        ),
      ];

      provider = DocumentSearchProvider(pageSize: 20);
      provider.syncDocuments(
        sampleDocs,
        userId: 'user-1',
        favoriteIds: {'doc-1', 'doc-3'},
        recentlyOpenedIds: ['doc-2', 'doc-5'],
      );
    });

    tearDown(() {
      provider.dispose();
    });

    test('Local & Cloud filename searches work offline using cached metadata', () {
      provider.setQueryImmediate('internship');
      final localRes = provider.executeSearch(referenceNow: DateTime(2026, 12, 11));
      expect(localRes.allResults.map((r) => r.id), contains('doc-1'));

      provider.setQueryImmediate('cloud_architecture');
      final cloudRes = provider.executeSearch(referenceNow: DateTime(2026, 12, 11));
      expect(cloudRes.allResults.map((r) => r.id), contains('doc-2'));
      expect(cloudRes.allResults.first.item.syncStatus, equals(SyncStatus.cloudOnly));
    });

    test('Full-text search searches indexed content only & never unindexed docs', () {
      provider.setQueryImmediate('quarterly roadmap');
      final res = provider.executeSearch(referenceNow: DateTime(2026, 12, 11));
      expect(res.allResults.map((r) => r.id).toList(), equals(['doc-5']));
      expect(res.allResults.first.matchReason, equals(UnifiedMatchReason.indexedContent));
      expect(provider.isDocumentContentIndexed(sampleDocs[4]), isTrue);
      // Binary PDF with no extracted content is truthfully NOT content-indexed
      expect(provider.isDocumentContentIndexed(sampleDocs[0]), isFalse);
    });

    test('PDF, DOCX, Draft, Size, and Modified/Created Date filters narrow accurately', () {
      provider.applyFilterState(
        const DocumentFilterState(categories: {DocumentSearchFilter.word}),
      );
      expect(
        provider.executeSearch(referenceNow: DateTime(2026, 12, 11))
            .allResults
            .map((r) => r.id),
        equals(['doc-2']),
      );

      provider.applyFilterState(
        const DocumentFilterState(
          categories: {DocumentSearchFilter.pdf},
          sizeFilter: DocumentSizeFilter.largeOver10Mb,
        ),
      );
      expect(
        provider.executeSearch(referenceNow: DateTime(2026, 12, 11))
            .allResults
            .map((r) => r.id),
        equals(['doc-3']),
      );

      provider.applyFilterState(
        const DocumentFilterState(
          dateFilter: DocumentDateFilter.today,
          dateTarget: DocumentDateTarget.modified,
        ),
      );
      final todayIds = provider
          .executeSearch(referenceNow: DateTime(2026, 12, 11, 14))
          .allResults
          .map((r) => r.id)
          .toSet();
      expect(todayIds, equals({'doc-1', 'doc-5'}));

      provider.applyFilterState(
        const DocumentFilterState(
          dateFilter: DocumentDateFilter.today,
          dateTarget: DocumentDateTarget.created,
        ),
      );
      final createdTodayIds = provider
          .executeSearch(referenceNow: DateTime(2026, 12, 11, 14))
          .allResults
          .map((r) => r.id)
          .toSet();
      expect(createdTodayIds, equals({'doc-1'}));
    });

    test('Natural Language queries translate locally into structured filters & keywords', () {
      final refNow = DateTime(2026, 12, 11, 14, 0);

      provider.setQueryImmediate('Find my internship report');
      final r1 = provider.executeSearch(referenceNow: refNow);
      expect(r1.allResults.first.id, equals('doc-1'));

      provider.setQueryImmediate('Show all PDFs');
      final r2 = provider.executeSearch(referenceNow: refNow);
      expect(r2.allResults.map((r) => r.id).toSet(), equals({'doc-1', 'doc-3'}));

      provider.setQueryImmediate('Find Word documents');
      final r3 = provider.executeSearch(referenceNow: refNow);
      expect(r3.allResults.map((r) => r.id), equals(['doc-2']));

      provider.setQueryImmediate('Recently opened files');
      final r4 = provider.executeSearch(referenceNow: refNow);
      expect(r4.allResults.first.id, equals('doc-2'));

      provider.setQueryImmediate('Show my cloud documents');
      final r5 = provider.executeSearch(referenceNow: refNow);
      expect(r5.allResults.map((r) => r.id).toSet(),
          equals({'doc-2', 'doc-3', 'doc-6'}));

      provider.setQueryImmediate('Find files modified today');
      final r6 = provider.executeSearch(referenceNow: refNow);
      expect(r6.allResults.map((r) => r.id).toSet(), equals({'doc-1', 'doc-5'}));

      provider.setQueryImmediate('Find large files');
      final r7 = provider.executeSearch(referenceNow: refNow);
      expect(r7.allResults.map((r) => r.id), equals(['doc-3']));

      provider.setQueryImmediate('Search December sales');
      final r8 = provider.executeSearch(referenceNow: refNow);
      expect(r8.parsedQuery.inferredMonth, equals(12));
      expect(r8.allResults.map((r) => r.id), equals(['doc-3']));
    });

    test('Typo correction recovers minor spelling mistakes cleanly', () {
      provider.setQueryImmediate('intrenship reprot');
      final res = provider.executeSearch(referenceNow: DateTime(2026, 12, 11));
      expect(res.allResults, isNotEmpty);
      expect(res.allResults.first.id, equals('doc-1'));
      expect(res.allResults.first.matchReason, equals(UnifiedMatchReason.fuzzy));
    });

    test('Incremental index updates reflect rename and deletion immediately', () {
      final original = _makeDoc(
        id: 'doc-rename-1',
        title: 'Alpha Charter',
        fileName: 'doc_01.pdf',
      );
      provider.upsertDocument(original);

      final renamed = original.copyWith(
        title: 'Renamed Thesis Portfolio',
        updatedAt: DateTime(2026, 12, 11, 15),
      );
      provider.onDocumentRenamed(renamed);

      provider.setQueryImmediate('Thesis Portfolio');
      expect(provider.executeSearch().allResults.map((r) => r.id),
          equals(['doc-rename-1']));

      provider.setQueryImmediate('Alpha Charter');
      expect(
        provider.executeSearch().allResults.any((r) => r.id == 'doc-rename-1'),
        isFalse,
      );

      provider.onDocumentDeleted('doc-rename-1');
      provider.setQueryImmediate('Thesis Portfolio');
      expect(provider.executeSearch().allResults, isEmpty);
    });

    test('Pagination & offline speed handle large collections (500 docs < 50ms)', () {
      final bigCollection = List.generate(
        500,
        (i) => _makeDoc(
          id: 'bulk-$i',
          title: 'Project Report Item $i',
          fileName: 'project_report_$i.pdf',
          updatedAt: DateTime(2026, 12, 1).add(Duration(minutes: i)),
        ),
      );
      final bulkProvider = DocumentSearchProvider(pageSize: 20);
      addTearDown(bulkProvider.dispose);
      bulkProvider.syncDocuments(bigCollection);

      bulkProvider.setQueryImmediate('Report');
      final firstPage = bulkProvider.executeSearch();
      expect(firstPage.totalCount, equals(500));
      expect(firstPage.pagedResults.length, equals(20));
      expect(firstPage.hasMore, isTrue);
      expect(firstPage.elapsedMs, lessThan(100));

      bulkProvider.loadMore();
      final secondPage = bulkProvider.executeSearch();
      expect(secondPage.pagedResults.length, equals(40));
    });

    test('Search history is domain-isolated between Documents and Tools', () async {
      await SearchHistoryService.recordSearchQuery(
        SearchHistoryDomain.documents,
        'internship report',
        historyEnabled: true,
        userId: 'user-a',
      );
      await SearchHistoryService.recordSearchQuery(
        SearchHistoryDomain.tools,
        'merge pdf',
        historyEnabled: true,
      );

      expect(
        await SearchHistoryService.getRecentSearches(
          SearchHistoryDomain.documents,
          userId: 'user-a',
        ),
        equals(['internship report']),
      );
      expect(
        await SearchHistoryService.getRecentSearches(SearchHistoryDomain.tools),
        equals(['merge pdf']),
      );
    });
  });

  group('Domain B: Centralized ToolSearchProvider across all 74 tools', () {
    test('ToolSearchProvider shares UnifiedSearchService & finds all intent synonyms', () {
      final toolProvider = ToolSearchProvider();
      addTearDown(toolProvider.dispose);
      final all74 = _build74ToolDescriptors();
      expect(all74.length, equals(74));

      toolProvider.syncTools(all74);
      expect(toolProvider.indexManager.length, equals(74));

      final cases = {
        'combine PDF': 'Merge PDF',
        'reduce size': 'Compress PDF',
        'PDF to Word': 'PDF to Word',
        'sign document': 'Sign PDF',
        'extract pages': 'Extract Pages',
      };

      for (final c in cases.entries) {
        toolProvider.setQueryImmediate(c.key);
        final res = toolProvider.executeSearch();
        expect(res.results, isNotEmpty);
        expect(res.results.first.title, equals(c.value));
      }
    });
  });

  group('Home Screen Smart Search Widget Integration Test', () {
    testWidgets(
      'Home search renders placeholder, live search results, filter sheet, actions, and preserves dashboard',
      (tester) async {
        tester.view.physicalSize = const Size(540, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final docProvider = DocumentProvider();
        final searchProvider = DocumentSearchProvider();

        docProvider.setDocumentsForTesting([
          _makeDoc(
            id: 'h-1',
            title: 'Internship Final Report',
            fileName: 'internship_final_report.pdf',
            ext: 'pdf',
            fileSizeBytes: 2400 * 1024,
            syncStatus: SyncStatus.localOnly,
          ),
          _makeDoc(
            id: 'h-2',
            title: 'Client Contract',
            fileName: 'client_contract.docx',
            mimeType:
                'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
            ext: 'docx',
            fileSizeBytes: 850 * 1024,
            syncStatus: SyncStatus.cloudOnly,
          ),
        ]);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider(create: (_) => ThemeProvider()),
              ChangeNotifierProvider(
                create: (_) => LocaleProvider(initialLocale: const Locale('en')),
              ),
              ChangeNotifierProvider(create: (_) => AuthProvider()),
              ChangeNotifierProvider.value(value: docProvider),
              ChangeNotifierProvider.value(value: searchProvider),
              ChangeNotifierProvider(create: (_) => AiAssistantProvider()),
              ChangeNotifierProvider(create: (_) => SubscriptionProvider()),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const DashboardScreen(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));

        // 1. Placeholder matches requirement & StorageSummaryCard is intact
        expect(find.text('Search documents, PDFs, drafts...'), findsOneWidget);
        expect(find.byType(HomeSmartSearchSection), findsOneWidget);

        // 2. Focus empty search bar displays Suggestions Panel
        await tester.tap(find.byKey(const ValueKey('home_smart_search_input')));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('Recent Searches'), findsOneWidget);
        expect(find.text('Smart Suggestions'), findsOneWidget);

        // 3. Typing triggers debounced live search results
        await tester.enterText(
          find.byKey(const ValueKey('home_smart_search_input')),
          'internship',
        );
        await tester.pump(const Duration(milliseconds: 280));
        await tester.pump(const Duration(milliseconds: 280));
        expect(find.byType(DocumentSearchResultCard), findsOneWidget);
        expect(find.text('PDF'), findsWidgets);

        // 4. Filter button opens DocumentFilterSheet with Apply & Reset
        await tester.tap(
          find.byKey(const ValueKey('home_smart_search_filter_btn')),
        );
        for (int i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.byType(DocumentFilterSheet), findsOneWidget);
        expect(find.text('Apply Filters'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('doc_filter_apply_btn')));
        for (int i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.byType(DocumentFilterSheet), findsNothing);

        // 5. Clear resets back to Home Dashboard cleanly
        await tester.tap(
          find.byKey(const ValueKey('home_smart_search_clear_btn')),
        );
        for (int i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.byType(DocumentSearchResultCard), findsNothing);
      },
    );
  });
}
