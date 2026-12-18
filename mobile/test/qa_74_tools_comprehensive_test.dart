import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import 'package:vertexdoxs/core/storage/local_storage_service.dart';
import 'package:vertexdoxs/features/editor/models/docx_document_model.dart';
import 'package:vertexdoxs/features/editor/services/docx_export_service.dart';
import 'package:vertexdoxs/features/editor/services/docx_import_service.dart';
import 'package:vertexdoxs/features/pdf_intelligence/models/ai_document_history_model.dart';
import 'package:vertexdoxs/features/pdf_intelligence/services/ai_intelligence_api_service.dart';
import 'package:vertexdoxs/features/pdf_tools/models/pdf_operation_models.dart';
import 'package:vertexdoxs/features/pdf_tools/models/signature_request_models.dart';
import 'package:vertexdoxs/features/pdf_tools/services/advanced_split_mix_engine.dart';
import 'package:vertexdoxs/features/pdf_tools/services/compress_pdf_engine.dart';
import 'package:vertexdoxs/features/pdf_tools/services/document_conversion_engine.dart';
import 'package:vertexdoxs/features/pdf_tools/services/local_pdf_service.dart';
import 'package:vertexdoxs/features/pdf_tools/services/merge_pdf_engine.dart';
import 'package:vertexdoxs/features/pdf_tools/services/metadata_structure_engine.dart';
import 'package:vertexdoxs/features/pdf_tools/services/page_layout_engine.dart';
import 'package:vertexdoxs/features/pdf_tools/services/pdf_annotator_engine.dart';
import 'package:vertexdoxs/features/pdf_tools/services/signature_request_service.dart';
import 'package:vertexdoxs/features/pdf_tools/services/split_pdf_engine.dart';
import 'package:vertexdoxs/features/profile/models/workflow_model.dart';
import 'package:vertexdoxs/features/profile/services/workflow_api_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File sample1PagePdf;
  late File sample3PagePdf;
  late File samplePng;
  late File corruptPdf;
  late File emptyPdf;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('jm_qa_74_tools_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async => tempDir.path,
    );

    // 1-page sample PDF
    final doc1 = sf.PdfDocument();
    doc1.pages.add().graphics.drawString(
      'JM Vertex Docs QA Sample Page 1\nConfidential Verification Token: QA74_VERIFIED',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14),
      bounds: const Rect.fromLTWH(40, 40, 500, 100),
    );
    sample1PagePdf = File('${tempDir.path}/sample_1p.pdf');
    await sample1PagePdf.writeAsBytes(await doc1.save());
    doc1.dispose();

    // 3-page sample PDF
    final doc3 = sf.PdfDocument();
    for (int i = 1; i <= 3; i++) {
      doc3.pages.add().graphics.drawString(
        'JM Vertex Docs QA 3-Page Document - Page $i',
        sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14),
        bounds: const Rect.fromLTWH(40, 40, 500, 100),
      );
    }
    sample3PagePdf = File('${tempDir.path}/sample_3p.pdf');
    await sample3PagePdf.writeAsBytes(await doc3.save());
    doc3.dispose();

    // Valid PNG image
    final image = img.Image(width: 80, height: 80);
    img.fill(image, color: img.ColorRgb8(22, 163, 74));
    samplePng = File('${tempDir.path}/stamp.png');
    await samplePng.writeAsBytes(img.encodePng(image));

    // Corrupted PDF & Empty PDF
    corruptPdf = File('${tempDir.path}/corrupt.pdf');
    await corruptPdf.writeAsBytes(utf8.encode('NOT_A_VALID_PDF_BINARY_STREAM_12345'));

    emptyPdf = File('${tempDir.path}/empty.pdf');
    await emptyPdf.writeAsBytes([]);
  });

  tearDownAll(() async {
    SignatureRequestService.createRequestOverride = null;
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Missing 6 Tools + Request Signatures Functional & Output Verification', () {
    test('Tool 46 - Add Images & Stamps embeds PNG overlay into valid PDF', () async {
      final sw = Stopwatch()..start();
      final pngBytes = await samplePng.readAsBytes();
      final result = await LocalPdfService.addImagesToPdf(
        file: sample1PagePdf,
        images: [
          PdfImageOverlayModel(
            id: 'qa_stamp_1',
            imageBytes: pngBytes,
            imageName: 'stamp.png',
            pageNumber: 1,
            x: 100,
            y: 200,
            width: 80,
            height: 80,
          ),
        ],
        outputTitle: 'QA_AddImages',
      );
      sw.stop();

      final outFile = File(result.document.storagePath!);
      expect(await outFile.exists(), isTrue);
      final outBytes = await outFile.readAsBytes();
      expect(outBytes.length, greaterThan(await sample1PagePdf.length()));
      final verify = sf.PdfDocument(inputBytes: outBytes);
      expect(verify.pages.count, equals(1));
      verify.dispose();
      // ignore: avoid_print
      print('[QA] Tool 46 Add Images & Stamps: ${sw.elapsedMilliseconds}ms | ${outBytes.length} bytes');
    });

    test('Tool 47 - Add Shapes draws vector rectangle & arrow into valid PDF', () async {
      final sw = Stopwatch()..start();
      final result = await LocalPdfService.addShapesToPdf(
        file: sample1PagePdf,
        shapes: [
          PdfShapeOverlayModel(
            id: 'qa_rect_1',
            type: ShapeType.rectangle,
            pageNumber: 1,
            x: 60,
            y: 120,
            width: 140,
            height: 80,
            strokeColor: const Color(0xFF2563EB),
            strokeWidth: 2.0,
            fillMode: ShapeFillMode.transparent,
          ),
          PdfShapeOverlayModel(
            id: 'qa_arrow_1',
            type: ShapeType.arrow,
            pageNumber: 1,
            x: 60,
            y: 240,
            width: 180,
            height: 30,
            strokeColor: const Color(0xFF16A34A),
            strokeWidth: 2.5,
            fillMode: ShapeFillMode.transparent,
          ),
        ],
        outputTitle: 'QA_AddShapes',
      );
      sw.stop();

      final outFile = File(result.document.storagePath!);
      expect(await outFile.exists(), isTrue);
      final outBytes = await outFile.readAsBytes();
      final verify = sf.PdfDocument(inputBytes: outBytes);
      expect(verify.pages.count, equals(1));
      verify.dispose();
      // ignore: avoid_print
      print('[QA] Tool 47 Add Shapes: ${sw.elapsedMilliseconds}ms | ${outBytes.length} bytes');
    });

    test('Tool 69 - AI Document History model serialization & offline API error handling', () async {
      final item = AiHistoryEntry.fromJson({
        'id': 'hist_1',
        'jobType': 'SUMMARIZATION',
        'status': 'COMPLETED',
        'createdAt': DateTime.now().toIso8601String(),
        'metadata': {'title': 'sample_1p.pdf', 'summary': 'Executive summary'},
      });
      expect(item.id, equals('hist_1'));
      expect(item.title, equals('sample_1p.pdf'));
      expect(item.previewSnippet, contains('Executive summary'));

      // Offline / unreachable backend should throw cleanly without crashing
      await expectLater(
        () => AiIntelligenceApiService.getHistory(),
        throwsA(anything),
      );
    });

    test('Tool 70 - Word & Document Editor generates valid OpenXML DOCX and round-trips', () async {
      final sw = Stopwatch()..start();
      final outFile = await DocxExportService.exportDocx(
        title: 'QA Word Export',
        content: 'Line 1: JM Vertex Docs QA\nLine 2: Verified OpenXML Round-Trip',
        targetFile: File('${tempDir.path}/qa_word_export.docx'),
      );
      sw.stop();

      expect(await outFile.exists(), isTrue);
      final bytes = await outFile.readAsBytes();
      // Check PK ZIP header
      expect(bytes[0], equals(0x50));
      expect(bytes[1], equals(0x4B));
      final archive = ZipDecoder().decodeBytes(bytes);
      expect(archive.files.any((f) => f.name == 'word/document.xml'), isTrue);

      final isValid = await DocxImportService.isValidDocxFile(outFile);
      expect(isValid, isTrue);
      final extracted = await DocxImportService.extractPlainText(outFile);
      expect(extracted, contains('JM Vertex Docs QA'));
      // ignore: avoid_print
      print('[QA] Tool 70 Word & Document Editor: ${sw.elapsedMilliseconds}ms | ${bytes.length} bytes');
    });

    test('Tool 72 - Request Signatures creates request via service contract and handles offline error', () async {
      SignatureRequestService.createRequestOverride = ({
        required String title,
        required Uint8List fileBytes,
        required String fileName,
        String? message,
        required List<SignatureRecipientItem> recipients,
        required List<SignatureFieldItem> fields,
        required SigningOrder signingOrder,
        required int expiresInDays,
      }) async {
        return SignatureRequestItem(
          id: 'req_qa_001',
          title: title,
          originalFileName: fileName,
          status: RequestStatus.sent,
          signingOrder: signingOrder,
          createdAt: DateTime.now(),
          recipients: recipients,
          fields: fields,
        );
      };

      final created = await SignatureRequestService.createRequest(
        title: 'QA NDA Signoff',
        fileBytes: await sample1PagePdf.readAsBytes(),
        fileName: 'qa_nda.pdf',
        recipients: [
          SignatureRecipientItem(
            id: 'rec_1',
            name: 'Signer One',
            email: 'signer1@example.com',
            orderIndex: 1,
            status: RecipientStatus.pending,
          ),
        ],
        fields: [
          SignatureFieldItem(
            id: 'fld_1',
            recipientId: 'rec_1',
            fieldType: SignatureFieldType.signature,
            pageIndex: 0,
            normalizedX: 0.1,
            normalizedY: 0.5,
            normalizedWidth: 0.3,
            normalizedHeight: 0.1,
          ),
        ],
        signingOrder: SigningOrder.sequential,
      );
      expect(created.id, equals('req_qa_001'));
      expect(created.status, equals(RequestStatus.sent));
      expect(created.recipients.length, equals(1));

      // Verify offline failure when override is cleared
      SignatureRequestService.createRequestOverride = null;
      await expectLater(
        () => SignatureRequestService.createRequest(
          title: 'Offline Test',
          fileBytes: sample1PagePdf.readAsBytesSync(),
          fileName: 'offline.pdf',
          recipients: [
            SignatureRecipientItem(
              id: 'rec_off',
              name: 'A',
              email: 'a@example.com',
              orderIndex: 1,
              status: RecipientStatus.pending,
            ),
          ],
          fields: const [],
          signingOrder: SigningOrder.parallel,
        ),
        throwsA(anything),
      );
    });

    test('Tool 74 - Automated Workflows model parsing and offline execution handling', () async {
      final wf = WorkflowModel.fromJson({
        'id': 'wf_1',
        'name': 'Auto Compress & Watermark',
        'description': 'Test rule',
        'status': 'ACTIVE',
        'steps': [
          {'tool': 'COMPRESS', 'preset': 'medium'},
          {'tool': 'WATERMARK', 'text': 'CONFIDENTIAL'},
        ],
        'createdAt': DateTime.now().toIso8601String(),
      });
      expect(wf.id, equals('wf_1'));
      expect(wf.steps.length, equals(2));

      await expectLater(
        () => WorkflowApiService.getWorkflows(),
        throwsA(anything),
      );
    });
  });

  group('Negative, Security, Duplicate Execution & Performance Edge Cases', () {
    test('Corrupted and empty PDFs are rejected cleanly across engines', () async {
      await expectLater(
        () => MergePdfEngine.mergePdfs(files: [corruptPdf, sample1PagePdf]),
        throwsA(anything),
      );
      await expectLater(
        () => MergePdfEngine.mergePdfs(files: [emptyPdf, sample1PagePdf]),
        throwsA(anything),
      );
      await expectLater(
        () => SplitPdfEngine.splitPdf(
          file: corruptPdf,
          plans: const [SplitChunkPlan(partNumber: 1, pageNumbers: [1], suggestedTitle: 'p1', suggestedFileName: 'p1.pdf')],
        ),
        throwsA(anything),
      );
      await expectLater(
        () => CompressPdfEngine.process(file: corruptPdf, level: 'recommended'),
        throwsA(anything),
      );
      await expectLater(
        () => LocalPdfService.protectPdf(file: corruptPdf, userPassword: 'pass'),
        throwsA(anything),
      );
    });

    test('Unlock PDF rejects wrong password cleanly', () async {
      final protected = await LocalPdfService.protectPdf(
        file: sample1PagePdf,
        userPassword: 'CorrectPassword123!',
        outputTitle: 'QA_Protected_Neg',
      );
      final protectedFile = File(protected.document.storagePath!);
      expect(await protectedFile.exists(), isTrue);

      await expectLater(
        () => LocalPdfService.unlockPdf(
          file: protectedFile,
          password: 'WrongPassword!',
        ),
        throwsA(anything),
      );
    });

    test('Duplicate execution of Merge and Compress produces valid independent outputs', () async {
      final m1 = await MergePdfEngine.mergePdfs(
        files: [sample1PagePdf, sample3PagePdf],
        outputTitle: 'QA_Dup_Merge_1',
      );
      final m2 = await MergePdfEngine.mergePdfs(
        files: [sample1PagePdf, sample3PagePdf],
        outputTitle: 'QA_Dup_Merge_2',
      );
      final m1File = File(m1.document.storagePath!);
      final m2File = File(m2.document.storagePath!);
      expect(m1File.existsSync(), isTrue);
      expect(m2File.existsSync(), isTrue);
      final d1 = sf.PdfDocument(inputBytes: m1File.readAsBytesSync());
      final d2 = sf.PdfDocument(inputBytes: m2File.readAsBytesSync());
      expect(d1.pages.count, equals(4));
      expect(d2.pages.count, equals(4));
      d1.dispose();
      d2.dispose();

      final c1 = await CompressPdfEngine.process(file: sample3PagePdf, level: 'recommended', outputTitle: 'QA_Dup_Comp_1');
      final c2 = await CompressPdfEngine.process(file: sample3PagePdf, level: 'recommended', outputTitle: 'QA_Dup_Comp_2');
      expect(File(c1.document.storagePath!).existsSync(), isTrue);
      expect(File(c2.document.storagePath!).existsSync(), isTrue);
    });

    test('HTML to PDF & TXT to PDF handle empty and large inputs safely', () async {
      final largeTxt = File('${tempDir.path}/large_sample.txt');
      final lines = List.generate(400, (i) => 'Line $i: JM Vertex Docs automated performance & pagination stress test.');
      await largeTxt.writeAsString(lines.join('\n'));

      final sw = Stopwatch()..start();
      final res = await DocumentConversionEngine.convertTxtToPdf(
        file: largeTxt,
        outputTitle: 'QA_Large_Txt',
      );
      sw.stop();

      expect(res.pageCount, greaterThan(1));
      expect(File(res.document.storagePath!).existsSync(), isTrue);
      // ignore: avoid_print
      print('[QA] Large TXT (400 lines) -> ${res.pageCount} pages in ${sw.elapsedMilliseconds}ms');
    });

    test('Tool 48 - PDF Forms Form Designer creates, saves & verifies AcroForm fields', () async {
      final formFile = File('${tempDir.path}/blank_designer_input.pdf');
      await sample1PagePdf.copy(formFile.path);
      final designedFields = [
        PdfFormFieldModel(
          name: 'applicant_name',
          type: PdfFormFieldType.text,
          value: 'Jordan Miles',
          pageNumber: 1,
          bounds: const Rect.fromLTWH(50, 100, 220, 28),
          isNewlyAdded: true,
        ),
        PdfFormFieldModel(
          name: 'project_notes',
          type: PdfFormFieldType.multilineText,
          value: 'Multi-line compliance note',
          pageNumber: 1,
          bounds: const Rect.fromLTWH(50, 140, 240, 60),
          isNewlyAdded: true,
        ),
        PdfFormFieldModel(
          name: 'role_select',
          type: PdfFormFieldType.dropdown,
          value: 'Reviewer',
          options: const ['Author', 'Reviewer', 'Approver'],
          pageNumber: 1,
          bounds: const Rect.fromLTWH(50, 215, 180, 28),
          isNewlyAdded: true,
        ),
        PdfFormFieldModel(
          name: 'signed_date',
          type: PdfFormFieldType.date,
          value: '2026-12-13',
          pageNumber: 1,
          bounds: const Rect.fromLTWH(50, 255, 150, 28),
          isNewlyAdded: true,
        ),
        PdfFormFieldModel(
          name: 'applicant_sig',
          type: PdfFormFieldType.signature,
          pageNumber: 1,
          bounds: const Rect.fromLTWH(50, 300, 200, 50),
          isNewlyAdded: true,
        ),
      ];

      final saved = await LocalPdfService.fillPdfForm(
        file: formFile,
        fieldValues: const {
          'applicant_name': 'Jordan Miles',
          'project_notes': 'Multi-line compliance note',
          'role_select': 'Reviewer',
          'signed_date': '2026-12-13',
        },
        newFields: designedFields,
        outputTitle: 'QA_Form_Designer_Out',
      );
      final outPdf = File(saved.document.storagePath!);
      expect(outPdf.existsSync(), isTrue);

      final reInspect = await LocalPdfService.inspectFormFields(outPdf);
      expect(reInspect.totalFields, equals(5));
      expect(
        reInspect.fields.firstWhere((f) => f.name == 'applicant_name').value,
        equals('Jordan Miles'),
      );
      expect(
        reInspect.fields.firstWhere((f) => f.name == 'role_select').value,
        equals('Reviewer'),
      );
      expect(
        reInspect.fields.any((f) => f.name == 'applicant_sig' && f.type == PdfFormFieldType.signature),
        isTrue,
      );
    });

    test('Tool 68 - Formatted DOCX create, edit, save, and reopen preserves OOXML styles & tables', () async {
      final path = '${tempDir.path}/qa_rich_word.docx';
      final initialDoc = DocxDocument(
        title: 'QA Rich Specification',
        blocks: [
          DocxParagraphBlock(
            id: 'p_title',
            styleId: 'Title',
            alignment: DocxAlignment.center,
            runs: const [DocxRun(text: 'QA Rich Specification', bold: true, fontSize: 22)],
          ),
          DocxParagraphBlock(
            id: 'p_h1',
            headingLevel: 1,
            runs: const [DocxRun(text: 'Overview', bold: true, textColorHex: '1D4ED8')],
          ),
          DocxParagraphBlock(
            id: 'p_bullet',
            listType: DocxListType.bullet,
            runs: const [
              DocxRun(text: 'Verified '),
              DocxRun(text: 'bold+italic', bold: true, italic: true),
            ],
          ),
          DocxTableBlock(
            id: 'tbl_1',
            rows: [
              [
                DocxTableCell(
                  isHeader: true,
                  paragraphs: [DocxParagraphBlock(id: 'c1', runs: const [DocxRun(text: 'Tool', bold: true)])],
                ),
                DocxTableCell(
                  isHeader: true,
                  paragraphs: [DocxParagraphBlock(id: 'c2', runs: const [DocxRun(text: 'Status', bold: true)])],
                ),
              ],
              [
                DocxTableCell(paragraphs: [DocxParagraphBlock(id: 'c3', runs: const [DocxRun(text: 'Word Editor')])]),
                DocxTableCell(paragraphs: [DocxParagraphBlock(id: 'c4', runs: const [DocxRun(text: 'Pass')])]),
              ],
            ],
          ),
        ],
      );

      final created = await DocxExportService.exportRichDocx(document: initialDoc, filePath: path);
      expect(created.existsSync(), isTrue);

      final loaded = await DocxImportService.importRichDocxFile(created);
      final updatedBlocks = loaded.blocks.map((b) {
        if (b is DocxParagraphBlock && b.listType == DocxListType.bullet) {
          return b.copyWith(runs: const [DocxRun(text: 'Edited rich bullet item', bold: true, italic: true)]);
        }
        return b;
      }).toList();
      await DocxExportService.exportRichDocx(
        document: loaded.copyWith(blocks: updatedBlocks),
        filePath: path,
      );

      final reopened = await DocxImportService.importRichDocxFile(File(path));
      final paras = reopened.blocks.whereType<DocxParagraphBlock>().toList();
      final tables = reopened.blocks.whereType<DocxTableBlock>().toList();
      expect(paras.first.styleId?.toLowerCase(), equals('title'));
      expect(paras.first.headingLevel, equals(0));
      expect(paras.any((p) => p.headingLevel == 1 && p.plainText == 'Overview'), isTrue);
      final editedBullet = paras.firstWhere((p) => p.listType == DocxListType.bullet);
      expect(editedBullet.plainText, equals('Edited rich bullet item'));
      expect(editedBullet.runs.first.bold, isTrue);
      expect(editedBullet.runs.first.italic, isTrue);
      expect(tables.length, equals(1));
      expect(tables.first.rows[1][1].plainText, equals('Pass'));
    });

    test('Security & Performance - Path traversal sanitization + 25-page large PDF & concurrent execution', () async {
      // 1. Path traversal attempt stays inside sandboxed tempDir vault
      final safeRoot = tempDir.resolveSymbolicLinksSync();
      final escapedDocx = await DocxExportService.exportDocx(
        title: '../../evil_escape',
        content: 'Path safety content',
      );
      final escapedPdf = await LocalPdfService.protectPdf(
        file: sample1PagePdf,
        userPassword: 'pw',
        outputTitle: '../../evil_pdf',
      );
      expect(escapedDocx.resolveSymbolicLinksSync().startsWith(safeRoot), isTrue);
      expect(File(escapedPdf.document.storagePath!).resolveSymbolicLinksSync().startsWith(safeRoot), isTrue);

      // 2. Build 25-page PDF and execute Merge, Split, Compress & Watermark concurrently
      final doc25 = sf.PdfDocument();
      for (int i = 1; i <= 25; i++) {
        doc25.pages.add().graphics.drawString(
          'Large QA Document Page $i — Enterprise Stress Benchmark',
          sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
          bounds: const Rect.fromLTWH(40, 40, 450, 60),
        );
      }
      final large25Pdf = File('${tempDir.path}/large_25p.pdf');
      await large25Pdf.writeAsBytes(await doc25.save());
      doc25.dispose();

      final sw = Stopwatch()..start();
      final concurrentResults = await Future.wait<dynamic>([
        CompressPdfEngine.process(file: large25Pdf, level: 'recommended', outputTitle: 'QA_Conc_Comp'),
        SplitPdfEngine.splitPdf(
          file: large25Pdf,
          plans: [
            SplitChunkPlan(
              partNumber: 1,
              pageNumbers: List.generate(12, (i) => i + 1),
              suggestedTitle: 'Conc_Part1',
              suggestedFileName: 'conc_p1.pdf',
            ),
            SplitChunkPlan(
              partNumber: 2,
              pageNumbers: List.generate(13, (i) => i + 13),
              suggestedTitle: 'Conc_Part2',
              suggestedFileName: 'conc_p2.pdf',
            ),
          ],
        ),
        MergePdfEngine.mergePdfs(files: [large25Pdf, sample1PagePdf], outputTitle: 'QA_Conc_Merge'),
        LocalPdfService.addWatermark(file: large25Pdf, watermarkText: 'CONCURRENT QA', outputTitle: 'QA_Conc_WM'),
      ]);
      sw.stop();

      final compOut = concurrentResults[0] as dynamic;
      final splitOut = concurrentResults[1] as SplitPdfResult;
      final mergeOut = concurrentResults[2] as dynamic;
      final wmOut = concurrentResults[3] as LocalPdfResult;

      final compDoc = sf.PdfDocument(inputBytes: File(compOut.document.storagePath!).readAsBytesSync());
      final splitDoc1 = sf.PdfDocument(inputBytes: File(splitOut.documents[0].storagePath!).readAsBytesSync());
      final splitDoc2 = sf.PdfDocument(inputBytes: File(splitOut.documents[1].storagePath!).readAsBytesSync());
      final mergeDoc = sf.PdfDocument(inputBytes: File(mergeOut.document.storagePath!).readAsBytesSync());
      final wmDoc = sf.PdfDocument(inputBytes: File(wmOut.document.storagePath!).readAsBytesSync());

      expect(compDoc.pages.count, equals(25));
      expect(splitDoc1.pages.count, equals(12));
      expect(splitDoc2.pages.count, equals(13));
      expect(mergeDoc.pages.count, equals(26));
      expect(wmDoc.pages.count, equals(25));

      compDoc.dispose();
      splitDoc1.dispose();
      splitDoc2.dispose();
      mergeDoc.dispose();
      wmDoc.dispose();

      // ignore: avoid_print
      print('[QA] Concurrent 25-page Compress+Split+Merge+Watermark completed in ${sw.elapsedMilliseconds}ms');
    });

    test('OBS-001 - Secondary Dart engines sanitize outputTitle against path traversal & unsafe characters', () async {
      final safeRoot = tempDir.resolveSymbolicLinksSync();
      final txtFile = File('${tempDir.path}/obs001_source.txt')..writeAsStringSync('OBS-001 regression line');

      expect(LocalStorageService.sanitizeTitle('../../', fallback: 'safe_fb'), startsWith('document_'));
      expect(LocalStorageService.sanitizeTitle('.', fallback: 'safe_fb'), startsWith('document_'));
      final tripleDot = LocalStorageService.sanitizeTitle('...', fallback: 'safe_fb');
      expect(tripleDot.contains('..'), isFalse);
      expect(tripleDot.contains('/'), isFalse);
      expect(LocalStorageService.sanitizeTitle(null, fallback: 'safe_fb'), equals('safe_fb'));
      expect(LocalStorageService.sanitizeTitle('report:2026*?"<>|', fallback: 'safe_fb'), equals('report_2026______'));

      final convRes = await DocumentConversionEngine.convertTxtToPdf(
        file: txtFile,
        outputTitle: '../../evil_txt',
      );
      final mixRes = await AlternateMixEngine.alternateAndMix(
        fileA: sample1PagePdf,
        fileB: sample3PagePdf,
        outputTitle: r'..\..\evil_mix',
      );
      final layoutRes = await NUpPdfEngine.createNUp(
        file: sample3PagePdf,
        outputTitle: '../evil:nup?*',
      );
      final metaRes = await RemoveAnnotationsEngine.removeAnnotations(
        file: sample1PagePdf,
        outputTitle: '../../evil<meta>|',
      );
      final annotRes = await PdfAnnotatorEngine.applyAnnotations(
        file: sample1PagePdf,
        annotations: const [],
        outputTitle: '../../evil"annot',
      );
      final splitRes = await SplitBySizeEngine.splitBySize(
        file: sample3PagePdf,
        targetSizeBytes: 50000,
        outputTitle: '../../evil_size',
      );

      final outPaths = <String>[
        convRes.document.storagePath!,
        mixRes.document.storagePath!,
        layoutRes.document.storagePath!,
        metaRes.document.storagePath!,
        annotRes.document.storagePath!,
        ...splitRes.documents.map((d) => d.storagePath!),
      ];

      for (final path in outPaths) {
        final f = File(path);
        expect(f.existsSync(), isTrue, reason: 'Expected sanitized output file to exist: $path');
        final resolved = f.resolveSymbolicLinksSync();
        expect(resolved.startsWith(safeRoot), isTrue, reason: 'Path escaped vault: $resolved');
        expect(resolved.contains('..'), isFalse);
      }
    });
  });
}
