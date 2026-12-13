import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'package:vertexdoxs/core/storage/local_storage_service.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/image_to_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/jpg_to_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/pdf_to_jpg_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/services/extraction_format_engine.dart';
import 'package:vertexdoxs/features/pdf_tools/services/local_pdf_service.dart';
import 'package:vertexdoxs/features/pdf_tools/services/offline_image_pdf_service.dart';
import 'package:vertexdoxs/features/pdf_tools/services/pdf_conversion_api_service.dart';

Future<File> _createSamplePdf(
  Directory dir,
  String name, {
  int pages = 1,
}) async {
  final doc = sf.PdfDocument();
  final font = sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14);
  for (int i = 1; i <= pages; i++) {
    final page = doc.pages.add();
    page.graphics.drawString(
      'Vertex Docs Phase 6B Page $i',
      font,
      bounds: const Rect.fromLTWH(40, 40, 400, 40),
    );
  }
  final bytes = await doc.save();
  doc.dispose();
  final file = File('${dir.path}${Platform.pathSeparator}$name');
  await file.writeAsBytes(bytes, flush: true);
  return file;
}

File _createRasterFile(
  Directory dir,
  String name, {
  required int width,
  required int height,
  required String format,
  int red = 20,
  int green = 160,
  int blue = 90,
}) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(red, green, blue));
  img.fillRect(
    image,
    x1: 0,
    y1: 0,
    x2: width ~/ 2,
    y2: height ~/ 2,
    color: img.ColorRgb8(240, 240, 240),
  );
  final Uint8List encoded;
  if (format == 'webp') {
    encoded = img.encodeWebP(image);
  } else if (format == 'png') {
    encoded = Uint8List.fromList(img.encodePng(image));
  } else {
    encoded = Uint8List.fromList(img.encodeJpg(image, quality: 92));
  }
  final file = File('${dir.path}${Platform.pathSeparator}$name');
  file.writeAsBytesSync(encoded, flush: true);
  return file;
}

Set<String> _listStagingDirs(Directory stagingRoot) {
  try {
    if (!stagingRoot.existsSync()) return <String>{};
    return stagingRoot
        .listSync(followLinks: false)
        .whereType<Directory>()
        .where((d) {
          final name = d.uri.pathSegments.where((s) => s.isNotEmpty).last;
          return name.startsWith('vertex_pdf_to_img_') ||
              name.startsWith('vertex_pdf_to_png_') ||
              name.startsWith('vertex_vault_stage_');
        })
        .map((d) => d.path)
        .toSet();
  } catch (_) {
    return <String>{};
  }
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() predicate, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!predicate() && DateTime.now().isBefore(deadline)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory rootTempDir;
  late Directory sourceDir;
  late Directory stagingRoot;
  int userCounter = 0;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    LocalStorageService.resetQuotaToDefault();
    OfflineImagePdfService.pageRasterOverride = null;
    PdfConversionApiService.multipartPostOverride = null;
    PdfConversionApiService.downloadBytesOverride = null;

    userCounter++;
    LocalStorageService.setActiveUserId(
      'p6b_user_${userCounter}_${DateTime.now().microsecondsSinceEpoch}',
    );

    rootTempDir = await Directory.systemTemp.createTemp('vertex_p6b_suite_');
    sourceDir = Directory(
      '${rootTempDir.path}${Platform.pathSeparator}sources',
    );
    stagingRoot = Directory(
      '${rootTempDir.path}${Platform.pathSeparator}staging',
    );
    await sourceDir.create(recursive: true);
    await stagingRoot.create(recursive: true);
    LocalStorageService.stagingParentDirectoryOverride = stagingRoot;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (MethodCall call) async => rootTempDir.path,
        );
  });

  tearDown(() async {
    OfflineImagePdfService.pageRasterOverride = null;
    PdfConversionApiService.multipartPostOverride = null;
    PdfConversionApiService.downloadBytesOverride = null;
    LocalStorageService.stagingParentDirectoryOverride = null;
    LocalStorageService.resetQuotaToDefault();
    LocalStorageService.setActiveUserId(null);

    if (await rootTempDir.exists()) {
      try {
        await rootTempDir.delete(recursive: true);
      } catch (_) {}
    }
  });

  group('Phase 6B — Offline Image & PDF Conversions', () {
    test('1. Genuine PDF-to-JPG produces real decodable JPEG bytes without fake headers', () async {
      final pdf = await _createSamplePdf(
        sourceDir,
        'sample_single.pdf',
        pages: 1,
      );

      // Simulate native RGBA raster frame via test override to verify real
      // Printing.raster RGBA -> white composite -> JPEG encoding end-to-end.
      final rgbaPixels = Uint8List(4 * 80 * 100);
      for (int p = 0; p < 80 * 100; p++) {
        final offset = p * 4;
        if (p < 4000) {
          // Transparent PDF canvas area must composite to opaque white
          rgbaPixels[offset] = 0;
          rgbaPixels[offset + 1] = 0;
          rgbaPixels[offset + 2] = 0;
          rgbaPixels[offset + 3] = 0;
        } else {
          // Solid green content band
          rgbaPixels[offset] = 0;
          rgbaPixels[offset + 1] = 168;
          rgbaPixels[offset + 2] = 68;
          rgbaPixels[offset + 3] = 255;
        }
      }

      OfflineImagePdfService.pageRasterOverride = (bytes, pageIdx, dpi) async =>
          PdfRasterPageData(width: 80, height: 100, rgbaPixels: rgbaPixels);

      final result = await LocalPdfService.pdfToJpg(
        pdf,
        format: 'jpg',
        quality: 88,
        asZip: false,
        outputTitle: 'GenuineJpg',
      );

      expect(result.totalImages, equals(1));
      expect(result.imageFiles.length, equals(1));

      final jpgFile = result.imageFiles.first;
      expect(jpgFile.existsSync(), isTrue);
      final jpgBytes = jpgFile.readAsBytesSync();

      // Genuine JPEG SOI marker and full decodability (NOT PDF bytes with prepended JFIF header)
      expect(jpgBytes.sublist(0, 3), equals([0xFF, 0xD8, 0xFF]));
      expect(String.fromCharCodes(jpgBytes).contains('%PDF-'), isFalse);

      final decoded = img.decodeJpg(jpgBytes);
      expect(decoded, isNotNull);
      expect(decoded!.width, equals(80));
      expect(decoded.height, equals(100));

      // Top transparent canvas composited to bright white rather than black
      final topPixel = decoded.getPixel(10, 5);
      expect(topPixel.r, greaterThan(240));
      expect(topPixel.g, greaterThan(240));
      expect(topPixel.b, greaterThan(240));
    });

    test(
      '2. Genuine PDF-to-PNG outputs opaque decodable PNGs sequentially',
      () async {
        final pdf = await _createSamplePdf(
          sourceDir,
          'png_verify.pdf',
          pages: 2,
        );
        final seenPages = <int>[];

        OfflineImagePdfService
            .pageRasterOverride = (bytes, pageIdx, dpi) async {
          seenPages.add(pageIdx);
          return PdfRasterPageData(
            width: 60,
            height: 80,
            rgbaPixels: Uint8List.fromList(
              List<int>.generate(60 * 80 * 4, (idx) => (idx % 4 == 3) ? 0 : 0),
            ),
          );
        };

        final res = await ExtractionFormatEngine.pdfToPng(
          file: pdf,
          dpi: 150,
          asZip: false,
          outputTitle: 'SequentialPng',
        );

        expect(seenPages, equals([0, 1]));
        expect(res.totalPages, equals(2));
        for (final info in res.imageInfos) {
          final pngBytes = info.file.readAsBytesSync();
          expect(
            pngBytes.take(8),
            equals([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
          );
          final decoded = img.decodePng(pngBytes);
          expect(decoded, isNotNull);
          expect(decoded!.getPixel(5, 5).a, equals(255));
          expect(
            info.checksumSha256,
            equals(sha256.convert(pngBytes).toString()),
          );
        }
      },
    );

    test('3. Multipage PDF-to-JPG & ZIP export preserves page order without vault orphans', () async {
      final pdf = await _createSamplePdf(
        sourceDir,
        'multipage_4.pdf',
        pages: 4,
      );
      final vaultDir = await LocalStorageService.getLocalVaultDirectory();

      // Mode A: Individual JPGs
      final individualRes = await LocalPdfService.pdfToJpg(
        pdf,
        format: 'jpg',
        quality: 85,
        asZip: false,
        outputTitle: 'Deck',
      );

      expect(individualRes.totalImages, equals(4));
      expect(individualRes.imageFiles.length, equals(4));
      for (int i = 0; i < 4; i++) {
        final f = individualRes.imageFiles[i];
        expect(f.path, contains('_page_${i + 1}.jpg'));
        expect(img.decodeJpg(f.readAsBytesSync()), isNotNull);
        expect(
          individualRes.imageChecksums[f.path],
          equals(sha256.convert(f.readAsBytesSync()).toString()),
        );
      }

      // Mode B: ZIP export in a fresh isolated vault -> must leave NO unregistered
      // page images in managed vault_documents/.
      LocalStorageService.setActiveUserId(
        'zip_clean_user_${DateTime.now().microsecondsSinceEpoch}',
      );
      final cleanVaultDir = await LocalStorageService.getLocalVaultDirectory();

      final zipRes = await LocalPdfService.pdfToJpg(
        pdf,
        format: 'jpg',
        quality: 85,
        asZip: true,
        deleteTempImagesAfterZip: true,
        outputTitle: 'DeckZip',
      );

      expect(zipRes.totalImages, equals(4));
      expect(zipRes.zipFile, isNotNull);
      expect(zipRes.zipFile!.existsSync(), isTrue);
      expect(zipRes.imageFiles, isEmpty);

      final archive = ZipDecoder().decodeBytes(
        zipRes.zipFile!.readAsBytesSync(),
      );
      expect(archive.files.length, equals(4));
      for (int i = 0; i < 4; i++) {
        expect(archive.files[i].name, equals('DeckZip_page_${i + 1}.jpg'));
        final pageBytes = Uint8List.fromList(
          archive.files[i].content as List<int>,
        );
        expect(img.decodeJpg(pageBytes), isNotNull);
      }

      // Only the ZIP archive should live inside managed vault_documents
      final vaultFiles = cleanVaultDir.listSync().whereType<File>().toList();
      expect(vaultFiles.length, equals(1));
      expect(vaultFiles.single.path, endsWith('.zip'));
      expect(vaultDir.existsSync(), isTrue);
    });

    test(
      '4. WEBP, PNG, and JPG images convert to valid multipage PDF cleanly',
      () async {
        final webpImg = _createRasterFile(
          sourceDir,
          'photo.webp',
          width: 320,
          height: 160,
          format: 'webp',
          red: 12,
          green: 140,
          blue: 220,
        );
        final pngImg = _createRasterFile(
          sourceDir,
          'diagram.png',
          width: 200,
          height: 300,
          format: 'png',
        );
        final jpgImg = _createRasterFile(
          sourceDir,
          'scan.jpg',
          width: 240,
          height: 240,
          format: 'jpg',
        );

        // Verify WEBP preparation explicitly
        final preparedWebp = await OfflineImagePdfService.prepareImageForPdf(
          webpImg,
        );
        expect(preparedWebp.width, equals(320));
        expect(preparedWebp.height, equals(160));
        expect(preparedWebp.encodedFormat, equals('png'));
        expect(img.decodePng(preparedWebp.bytes), isNotNull);

        // Verify PNG & unrotated JPG pass through without lossy re-encoding
        final preparedPng = await OfflineImagePdfService.prepareImageForPdf(
          pngImg,
        );
        expect(preparedPng.bytes, equals(pngImg.readAsBytesSync()));
        final preparedJpg = await OfflineImagePdfService.prepareImageForPdf(
          jpgImg,
        );
        expect(preparedJpg.bytes, equals(jpgImg.readAsBytesSync()));

        final pdfRes = await LocalPdfService.jpgToPdf(
          [webpImg, pngImg, jpgImg],
          orientation: 'auto',
          pageSize: 'a4',
          margins: 'small',
          fit: 'contain',
          outputTitle: 'MixedFormats',
        );

        expect(pdfRes.pageCount, equals(3));
        final outFile = File(pdfRes.document.storagePath!);
        expect(outFile.existsSync(), isTrue);

        final verifyDoc = sf.PdfDocument(inputBytes: outFile.readAsBytesSync());
        expect(verifyDoc.pages.count, equals(3));
        // Page 1 (320x160 wide WEBP) with auto orientation is landscape (w > h)
        expect(
          verifyDoc.pages[0].size.width,
          greaterThan(verifyDoc.pages[0].size.height),
        );
        // Page 2 (200x300 tall PNG) with auto orientation is portrait (h > w)
        expect(
          verifyDoc.pages[1].size.height,
          greaterThan(verifyDoc.pages[1].size.width),
        );
        verifyDoc.dispose();
      },
    );

    test('5. Image aspect ratio and fit scaling (contain, cover, original) preserve exact geometry', () async {
      // Wide 4:1 banner on 500x700 container
      final containLayout = OfflineImagePdfService.computeFittedImageRect(
        imageWidth: 800,
        imageHeight: 200,
        containerWidth: 500,
        containerHeight: 700,
        fit: 'contain',
      );
      expect(containLayout.requiresClip, isFalse);
      expect(containLayout.rect.width, closeTo(500.0, 0.01));
      expect(containLayout.rect.height, closeTo(125.0, 0.01));
      expect(
        containLayout.rect.width / containLayout.rect.height,
        closeTo(4.0, 0.001),
      );
      expect(containLayout.rect.top, closeTo((700.0 - 125.0) / 2, 0.01));

      // Cover fills full container height (700) without distorting 4:1 ratio -> width 2800 + clipped
      final coverLayout = OfflineImagePdfService.computeFittedImageRect(
        imageWidth: 800,
        imageHeight: 200,
        containerWidth: 500,
        containerHeight: 700,
        fit: 'cover',
      );
      expect(coverLayout.requiresClip, isTrue);
      expect(coverLayout.rect.height, closeTo(700.0, 0.01));
      expect(coverLayout.rect.width, closeTo(2800.0, 0.01));
      expect(
        coverLayout.rect.width / coverLayout.rect.height,
        closeTo(4.0, 0.001),
      );

      // Original keeps exact pixel size
      final origLayout = OfflineImagePdfService.computeFittedImageRect(
        imageWidth: 320,
        imageHeight: 160,
        containerWidth: 500,
        containerHeight: 700,
        fit: 'original',
      );
      expect(origLayout.requiresClip, isFalse);
      expect(origLayout.rect.width, equals(320.0));
      expect(origLayout.rect.height, equals(160.0));

      // Cover and custom sizing end-to-end in LocalPdfService.jpgToPdf
      final wideWebp = _createRasterFile(
        sourceDir,
        'wide.webp',
        width: 400,
        height: 100,
        format: 'webp',
      );
      final coverPdf = await LocalPdfService.jpgToPdf(
        [wideWebp],
        fit: 'cover',
        pageSize: 'a4',
        margins: 'none',
        outputTitle: 'WideCover',
      );
      expect(File(coverPdf.document.storagePath!).existsSync(), isTrue);

      final customPdf = await LocalPdfService.jpgToPdf(
        [wideWebp],
        pageSize: 'custom',
        margins: 'none',
        outputTitle: 'WideCustom',
      );
      final doc = sf.PdfDocument(
        inputBytes: File(customPdf.document.storagePath!).readAsBytesSync(),
      );
      expect(doc.pages[0].size.width, closeTo(400.0, 1.0));
      expect(doc.pages[0].size.height, closeTo(100.0, 1.0));
      doc.dispose();
    });

    test('6. Duplicate filenames use collision-safe naming and never overwrite sources', () async {
      final sampleImg = _createRasterFile(
        sourceDir,
        'photo.png',
        width: 120,
        height: 120,
        format: 'png',
      );

      final r1 = await LocalPdfService.jpgToPdf([
        sampleImg,
      ], outputTitle: 'Receipt');
      final r2 = await LocalPdfService.jpgToPdf([
        sampleImg,
      ], outputTitle: 'Receipt');
      final r3 = await LocalPdfService.jpgToPdf([
        sampleImg,
      ], outputTitle: 'Receipt');

      expect(r1.document.storedFileName, equals('Receipt.pdf'));
      expect(r2.document.storedFileName, equals('Receipt (1).pdf'));
      expect(r3.document.storedFileName, equals('Receipt (2).pdf'));

      expect(File(r1.document.storagePath!).existsSync(), isTrue);
      expect(File(r2.document.storagePath!).existsSync(), isTrue);
      expect(File(r3.document.storagePath!).existsSync(), isTrue);
      expect(sampleImg.existsSync(), isTrue);

      // Even if source file sits inside managed vault and target name collides with it,
      // original file bytes remain untouched.
      final vaultDir = await LocalStorageService.getLocalVaultDirectory();
      final srcInVault = await _createSamplePdf(
        vaultDir,
        'Report.pdf',
        pages: 1,
      );
      final originalSrcBytes = srcInVault.readAsBytesSync();

      final imgPdfRes = await LocalPdfService.jpgToPdf([
        sampleImg,
      ], outputTitle: 'Report');
      expect(imgPdfRes.document.storedFileName, equals('Report (1).pdf'));
      expect(srcInVault.readAsBytesSync(), equals(originalSrcBytes));
    });

    test(
      '7. Storage quota exceeded throws cleanly and writes zero partial files',
      () async {
        final sampleImg = _createRasterFile(
          sourceDir,
          'quota_img.png',
          width: 240,
          height: 240,
          format: 'png',
        );
        final samplePdf = await _createSamplePdf(
          sourceDir,
          'quota_doc.pdf',
          pages: 2,
        );
        final vaultDir = await LocalStorageService.getLocalVaultDirectory();

        LocalStorageService.localVaultQuotaBytes =
            500; // 500 bytes — guaranteed exceeded

        await expectLater(
          () =>
              LocalPdfService.jpgToPdf([sampleImg], outputTitle: 'BlockedPdf'),
          throwsA(isA<StorageQuotaExceededException>()),
        );
        await expectLater(
          () => LocalPdfService.pdfToJpg(
            samplePdf,
            asZip: true,
            outputTitle: 'BlockedZip',
          ),
          throwsA(isA<StorageQuotaExceededException>()),
        );
        await expectLater(
          () => ExtractionFormatEngine.pdfToPng(
            file: samplePdf,
            outputTitle: 'BlockedPng',
          ),
          throwsA(isA<StorageQuotaExceededException>()),
        );

        expect(vaultDir.listSync().whereType<File>(), isEmpty);
      },
    );

    test(
      '8. Checksum SHA-256 and file-size metadata match actual files on disk',
      () async {
        final imgFile = _createRasterFile(
          sourceDir,
          'checksum_src.webp',
          width: 180,
          height: 120,
          format: 'webp',
        );

        final res = await LocalPdfService.jpgToPdf([
          imgFile,
        ], outputTitle: 'ChecksumDoc');
        final outFile = File(res.document.storagePath!);
        final diskBytes = outFile.readAsBytesSync();
        final expectedSha = sha256.convert(diskBytes).toString();

        expect(res.document.fileSizeBytes, equals(diskBytes.length));
        expect(res.sizeBytes, equals(diskBytes.length));
        expect(res.document.checksumSha256, isNotNull);
        expect(res.document.checksumSha256, equals(expectedSha));
        expect(res.document.fileExtension, equals('pdf'));
        expect(res.document.storedFileName, equals('ChecksumDoc.pdf'));
        expect(res.document.importedAt, isNotNull);
      },
    );

    test(
      '9. Temporary staging files are cleaned up on both success and failure',
      () async {
        final beforeStaging = _listStagingDirs(stagingRoot);
        final validPdf = await _createSamplePdf(
          sourceDir,
          'cleanup_test.pdf',
          pages: 2,
        );

        // Success with deleteTempImagesAfterZip: true
        final res = await LocalPdfService.pdfToJpg(
          validPdf,
          asZip: true,
          deleteTempImagesAfterZip: true,
          outputTitle: 'CleanupSuccess',
        );
        expect(res.zipFile!.existsSync(), isTrue);
        expect(
          _listStagingDirs(stagingRoot).difference(beforeStaging),
          isEmpty,
        );

        // Failure path (quota exceeded after rasterizing / before commit)
        LocalStorageService.localVaultQuotaBytes = 800;
        await expectLater(
          () => LocalPdfService.pdfToJpg(
            validPdf,
            asZip: false,
            outputTitle: 'CleanupFailure',
          ),
          throwsA(isA<StorageQuotaExceededException>()),
        );
        expect(
          _listStagingDirs(stagingRoot).difference(beforeStaging),
          isEmpty,
        );
      },
    );

    test('10. PdfConversionApiService never auto-uploads or calls /pdf/conversion-jobs', () async {
      final samplePdf = await _createSamplePdf(
        sourceDir,
        'private_doc.pdf',
        pages: 1,
      );
      final vaultDir = await LocalStorageService.getLocalVaultDirectory();
      final sampleDocx = await LocalPdfService.convertPdfToWordOnDevice(
        file: samplePdf,
        outputTitle: 'PrivateWordSrc',
      );

      final attemptedEndpoints = <String>[];
      PdfConversionApiService.multipartPostOverride =
          (path, {required files, fields}) async {
            attemptedEndpoints.add(path);
            throw StateError(
              'Network call forbidden without explicit user opt-in: $path',
            );
          };
      PdfConversionApiService.downloadBytesOverride = (path) async {
        attemptedEndpoints.add(path);
        throw StateError(
          'Download forbidden without explicit user opt-in: $path',
        );
      };

      // Default calls MUST stay 100% offline with zero network invocations
      final wordOut = await PdfConversionApiService.convertPdfToWord(
        file: samplePdf,
        outputTitle: 'OfflineOnlyWord',
      );
      expect(wordOut.isBackendGenerated, isFalse);
      expect(wordOut.outputFile.existsSync(), isTrue);

      final pptOut = await PdfConversionApiService.convertPdfToPowerpoint(
        file: samplePdf,
        outputTitle: 'OfflineOnlyPpt',
      );
      expect(pptOut.isBackendGenerated, isFalse);

      final pdfFromWord = await PdfConversionApiService.convertWordToPdf(
        file: sampleDocx.outputFile,
        outputTitle: 'OfflineOnlyWordToPdf',
      );
      expect(File(pdfFromWord.document.storagePath!).existsSync(), isTrue);
      expect(attemptedEndpoints, isEmpty);

      // Deprecated /pdf/conversion-jobs wrapper must fail with UnsupportedError without calling network
      await expectLater(
        () => PdfConversionApiService.startAsyncConversionJob(
          file: samplePdf,
          target: 'docx',
          mode: ConversionMode.editableContent,
          outputTitle: 'BlockedAsync',
        ),
        throwsA(isA<UnsupportedError>()),
      );
      expect(attemptedEndpoints, isEmpty);

      // Explicit user opt-in (allowCloudUpload: true) uses supported endpoint and stores checksummed output
      PdfConversionApiService.multipartPostOverride =
          (path, {required files, fields}) async {
            expect(path, equals('/pdf/pdf-to-word'));
            return {
              'document': {'id': 'cloud-doc-42'},
              'totalParagraphs': 5,
            };
          };
      PdfConversionApiService.downloadBytesOverride = (path) async {
        expect(path, equals('/documents/cloud-doc-42/download'));
        return sampleDocx.outputFile.readAsBytesSync();
      };

      final cloudOut = await PdfConversionApiService.convertPdfToWord(
        file: samplePdf,
        outputTitle: 'ExplicitCloudWord',
        allowCloudUpload: true,
        fallbackToLocalOnError: false,
      );
      expect(cloudOut.isBackendGenerated, isTrue);
      expect(cloudOut.document.checksumSha256, isNotEmpty);
      expect(vaultDir.existsSync(), isTrue);
    });

    testWidgets(
      '11. PdfToJpgScreen ZIP export registers only ZIP and leaves zero vault page orphans',
      (tester) async {
        final pdf = await tester.runAsync(
          () => _createSamplePdf(sourceDir, 'widget_pdf_to_jpg.pdf', pages: 3),
        );
        final docProvider = DocumentProvider();

        await tester.pumpWidget(
          ChangeNotifierProvider<DocumentProvider>.value(
            value: docProvider,
            child: MaterialApp(
              home: PdfToJpgScreen(
                initialFile: pdf!,
                initialFileName: 'widget_pdf_to_jpg.pdf',
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        await tester.tap(find.text('Convert 3 Pages to JPG'));
        await _pumpUntil(tester, () => docProvider.documents.isNotEmpty);

        final vaultDir = (await tester.runAsync(
          () => LocalStorageService.getLocalVaultDirectory(),
        ))!;
        final vaultFiles = vaultDir.listSync().whereType<File>().toList();

        expect(vaultFiles.length, equals(1));
        expect(vaultFiles.single.path, endsWith('.zip'));
        expect(docProvider.documents.length, equals(1));
        expect(
          docProvider.documents.single.mimeType,
          equals('application/zip'),
        );
        expect(docProvider.documents.single.checksumSha256, isNotEmpty);
      },
    );

    testWidgets(
      '12. ImageToPdfScreen converts WEBP into valid vault PDF with checksum',
      (tester) async {
        final webpImg = _createRasterFile(
          sourceDir,
          'ui_sample.webp',
          width: 160,
          height: 120,
          format: 'webp',
        );
        final docProvider = DocumentProvider();

        await tester.pumpWidget(
          ChangeNotifierProvider<DocumentProvider>.value(
            value: docProvider,
            child: MaterialApp(
              home: ImageToPdfScreen(initialImages: [webpImg]),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        await tester.ensureVisible(find.text('Convert to PDF Now'));
        await tester.tap(find.text('Convert to PDF Now'));
        await _pumpUntil(tester, () => docProvider.documents.isNotEmpty);

        expect(docProvider.documents.length, equals(1));
        final savedDoc = docProvider.documents.single;
        expect(savedDoc.mimeType, equals('application/pdf'));
        expect(savedDoc.checksumSha256, isNotNull);
        expect(savedDoc.checksumSha256, isNotEmpty);
        expect(File(savedDoc.storagePath!).existsSync(), isTrue);
      },
    );

    testWidgets(
      '13. JpgToPdfScreen converts WEBP via Original Size & registers PDF metadata',
      (tester) async {
        final webpImg = _createRasterFile(
          sourceDir,
          'jpg_screen_sample.webp',
          width: 240,
          height: 120,
          format: 'webp',
        );
        final docProvider = DocumentProvider();

        await tester.pumpWidget(
          ChangeNotifierProvider<DocumentProvider>.value(
            value: docProvider,
            child: MaterialApp(home: JpgToPdfScreen(initialImages: [webpImg])),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        await tester.tap(find.text('Convert 1 Image(s) to PDF'));
        await _pumpUntil(tester, () => docProvider.documents.isNotEmpty);

        expect(docProvider.documents.length, equals(1));
        final savedDoc = docProvider.documents.single;
        expect(savedDoc.mimeType, equals('application/pdf'));
        expect(savedDoc.checksumSha256, isNotEmpty);
        expect(File(savedDoc.storagePath!).existsSync(), isTrue);
      },
    );
  });
}
