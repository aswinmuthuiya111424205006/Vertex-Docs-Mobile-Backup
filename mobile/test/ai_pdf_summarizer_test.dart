import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vertexdoxs/features/documents/models/document_model.dart';
import 'package:vertexdoxs/features/pdf_intelligence/models/ai_document_history_model.dart';
import 'package:vertexdoxs/features/pdf_intelligence/models/ai_summary_model.dart';
import 'package:vertexdoxs/features/pdf_intelligence/screens/ai_pdf_summarizer_screen.dart';
import 'package:vertexdoxs/features/pdf_intelligence/screens/ai_summary_results_screen.dart';

void main() {
  group('AI PDF Summarizer Models', () {
    test('parseFailureCategory maps backend failure codes accurately', () {
      expect(
        parseFailureCategory('SCANNED_PDF'),
        PdfFailureCategory.scannedPdf,
      );
      expect(
        parseFailureCategory('PASSWORD_PROTECTED'),
        PdfFailureCategory.passwordProtected,
      );
      expect(
        parseFailureCategory('CORRUPTED_PDF'),
        PdfFailureCategory.corruptedPdf,
      );
      expect(parseFailureCategory('EMPTY_PDF'), PdfFailureCategory.emptyPdf);
      expect(
        parseFailureCategory('UNSUPPORTED_ENCODING'),
        PdfFailureCategory.unsupportedEncoding,
      );
      expect(
        parseFailureCategory('PARTIAL_EXTRACTION'),
        PdfFailureCategory.partialExtraction,
      );
    });

    test('AiSummaryResult.fromHistoryEntry preserves reopened summary data', () {
      final entry = AiHistoryEntry(
        id: 'job-123',
        jobType: 'SUMMARIZATION',
        status: 'COMPLETED',
        createdAt: DateTime(2026, 12, 16),
        metadata: {
          'title': 'Quarterly Report.pdf',
          'totalPages': 6,
          'summary': 'Revenue increased 24% YoY.',
          'keyTopics': ['Revenue', 'Margin'],
          'importantFindings': ['Growth led by enterprise [Page 2]'],
          'importantDefinitions': [
            {
              'term': 'ARR',
              'definition': 'Annual Recurring Revenue',
              'page': 1,
            },
          ],
          'conclusion': 'Strong fiscal trajectory.',
          'pageReferences': [
            {'page': 2, 'topic': 'Revenue breakdown'},
          ],
        },
      );

      final reopened = AiSummaryResult.fromHistoryEntry(entry);
      expect(reopened.documentTitle, 'Quarterly Report.pdf');
      expect(reopened.totalPages, 6);
      expect(reopened.jobId, 'job-123');
      expect(reopened.importantDefinitions.single.term, 'ARR');
      expect(reopened.conclusion, 'Strong fiscal trajectory.');
    });
  });

  group('AI PDF Summarizer Screens', () {
    testWidgets('AiPdfSummarizerScreen renders document card and mode options', (
      tester,
    ) async {
      final doc = DocumentModel(
        id: 'doc-1',
        title: 'Architecture Spec',
        fileName: 'spec.pdf',
        mimeType: 'application/pdf',
        fileSizeBytes: 20480,
        createdAt: DateTime(2026, 12, 16),
        updatedAt: DateTime(2026, 12, 16),
      );

      await tester.pumpWidget(
        MaterialApp(home: AiPdfSummarizerScreen(initialDocument: doc)),
      );

      expect(find.text('spec.pdf'), findsOneWidget);
      expect(find.text('Executive'), findsOneWidget);
      expect(find.text('Chapter-wise'), findsOneWidget);
    });

    testWidgets('AiSummaryResultsScreen renders partial disclosure and sections', (
      tester,
    ) async {
      const result = AiSummaryResult(
        documentTitle: 'Architecture.pdf',
        totalPages: 4,
        overview: 'System architecture summary.',
        summary: '## Overview\nSystem architecture summary [Page 1].',
        keyTopics: ['Architecture'],
        importantFindings: ['Zero downtime deployment [Page 2]'],
        importantDefinitions: [
          DefinitionItem(
            term: 'SLA',
            definition: 'Service Level Agreement',
            page: 1,
          ),
        ],
        chapterSummaries: [
          ChapterSummaryItem(
            chapterTitle: 'Chapter 1',
            pageRange: 'Pages 1-2',
            summary: 'Core platform overview.',
          ),
        ],
        conclusion: 'Production ready.',
        pageReferences: [PageReference(page: 1, topic: 'Intro')],
        partialDisclosure:
            'Partial extraction: summarized 3 of 4 pages. Page 4 had no extractable text.',
        durationMs: 1200,
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: AiSummaryResultsScreen(result: result, extractedPages: []),
        ),
      );

      expect(find.text('Architecture.pdf'), findsWidgets);
      expect(find.textContaining('Partial extraction'), findsOneWidget);
      expect(find.text('Production ready.'), findsOneWidget);
    });
  });
}
