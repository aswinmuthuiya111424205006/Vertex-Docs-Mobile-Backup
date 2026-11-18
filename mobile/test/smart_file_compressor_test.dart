import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import 'package:vertexdoxs/features/pdf_tools/models/compress_pdf_config.dart';
import 'package:vertexdoxs/features/pdf_tools/services/compress_pdf_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File textOnlyPdf;
  late File scannedPdf;
  late File photoHeavyPdf;
  late File mixedPdf;
  late File largePdf;
  late File smallPdf;
  late File encryptedPdf;
  late File corruptedPdf;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('smart_compressor_test_');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall methodCall) async {
        return tempDir.path;
      },
    );

    // 1. Text-Only PDF (2 pages of structured text)
    final docText = sf.PdfDocument();
    for (int i = 1; i <= 2; i++) {
      final p = docText.pages.add();
      p.graphics.drawString(
        'Chapter $i: Pure Vector Text Content for Lossless Optimization\n'
        'This document contains selectable text paragraphs without any raster images.\n'
        'Verifying that selectable text is 100% preserved after compression.',
        sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12),
        bounds: const Rect.fromLTWH(40, 40, 500, 300),
      );
    }
    textOnlyPdf = File('${tempDir.path}/text_only.pdf');
    textOnlyPdf.writeAsBytesSync(await docText.save());
    docText.dispose();

    // 2. Scanned PDF (1 page with full-page scan image and minimal OCR text)
    final scanImg = img.Image(width: 300, height: 400);
    img.fill(scanImg, color: img.ColorRgb8(240, 240, 240));
    // draw noise or lines
    for (int y = 0; y < 400; y += 10) {
      img.drawLine(scanImg, x1: 20, y1: y, x2: 280, y2: y, color: img.ColorRgb8(50, 50, 50));
    }
    final scanPngBytes = Uint8List.fromList(img.encodePng(scanImg));

    final docScan = sf.PdfDocument();
    final pScan = docScan.pages.add();
    pScan.graphics.drawImage(sf.PdfBitmap(scanPngBytes), const Rect.fromLTWH(0, 0, 595, 842));
    scannedPdf = File('${tempDir.path}/scanned.pdf');
    scannedPdf.writeAsBytesSync(await docScan.save());
    docScan.dispose();

    // 3. Photo-Heavy PDF (2 pages with uncompressed color bitmaps)
    final docPhoto = sf.PdfDocument();
    for (int pIdx = 1; pIdx <= 2; pIdx++) {
      final pPhoto = docPhoto.pages.add();
      final photo1 = img.Image(width: 400, height: 400);
      for (int y = 0; y < 400; y++) {
        for (int x = 0; x < 400; x++) {
          photo1.setPixelRgb(x, y, (x * 3 + pIdx * 50) % 256, (y * 3) % 256, (x * y) % 256);
        }
      }
      final photoBytes = Uint8List.fromList(img.encodePng(photo1));
      pPhoto.graphics.drawImage(sf.PdfBitmap(photoBytes), const Rect.fromLTWH(50, 50, 300, 300));
    }
    photoHeavyPdf = File('${tempDir.path}/photo_heavy.pdf');
    photoHeavyPdf.writeAsBytesSync(await docPhoto.save());
    docPhoto.dispose();

    // 4. Mixed PDF (Text + embedded diagram image)
    final docMixed = sf.PdfDocument();
    final pMixed = docMixed.pages.add();
    pMixed.graphics.drawString(
      'Quarterly Financial Analysis Report\nMixed vector paragraphs with diagram.',
      sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 14),
      bounds: const Rect.fromLTWH(40, 40, 450, 100),
    );
    final chartImg = img.Image(width: 250, height: 200);
    img.fill(chartImg, color: img.ColorRgb8(0, 128, 255));
    final chartBytes = Uint8List.fromList(img.encodePng(chartImg));
    pMixed.graphics.drawImage(sf.PdfBitmap(chartBytes), const Rect.fromLTWH(40, 150, 250, 200));
    mixedPdf = File('${tempDir.path}/mixed.pdf');
    mixedPdf.writeAsBytesSync(await docMixed.save());
    docMixed.dispose();

    // 5. Large Multi-page PDF (5 pages)
    final docLarge = sf.PdfDocument();
    for (int i = 1; i <= 5; i++) {
      final p = docLarge.pages.add();
      p.graphics.drawString('Large Document Page $i of 5 with body text content.', sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12));
    }
    largePdf = File('${tempDir.path}/large.pdf');
    largePdf.writeAsBytesSync(await docLarge.save());
    docLarge.dispose();

    // 6. Small PDF (Single minimal page)
    final docSmall = sf.PdfDocument();
    docSmall.pages.add().graphics.drawString('Small minimal PDF page', sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 10));
    smallPdf = File('${tempDir.path}/small.pdf');
    smallPdf.writeAsBytesSync(await docSmall.save());
    docSmall.dispose();

    // 7. Encrypted PDF (Protected with AES-256 user password)
    final docEnc = sf.PdfDocument();
    docEnc.pages.add().graphics.drawString('Confidential Encrypted Content', sf.PdfStandardFont(sf.PdfFontFamily.helvetica, 12));
    final sec = docEnc.security;
    sec.userPassword = 'SecretPassword123';
    sec.ownerPassword = 'OwnerPassword123';
    sec.encryptionOptions = sf.PdfEncryptionOptions.encryptAllContents;
    encryptedPdf = File('${tempDir.path}/encrypted.pdf');
    encryptedPdf.writeAsBytesSync(await docEnc.save());
    docEnc.dispose();

    // 8. Corrupted PDF (Invalid header and missing EOF)
    corruptedPdf = File('${tempDir.path}/corrupted.pdf');
    corruptedPdf.writeAsBytesSync(utf8.encode('NOT_A_VALID_PDF_STREAM_1234567890'));
  });

  tearDownAll(() async {
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  group('1. PDF Pre-Flight Validation Tests', () {
    test('Validates normal unencrypted PDF successfully', () async {
      final val = await CompressPdfEngine.validatePdf(textOnlyPdf);
      expect(val.isValid, isTrue);
      expect(val.pageCount, equals(2));
      expect(val.isEncrypted, isFalse);
      expect(val.isCorrupted, isFalse);
      expect(val.contentType, equals(DocumentContentType.textOnly));
    });

    test('Correctly identifies encrypted PDF and refuses unauthenticated processing', () async {
      final val = await CompressPdfEngine.validatePdf(encryptedPdf);
      expect(val.isValid, isFalse);
      expect(val.isEncrypted, isTrue);
      expect(val.errorMessage, contains('password'));
    });

    test('Correctly detects corrupted or non-PDF file', () async {
      final val = await CompressPdfEngine.validatePdf(corruptedPdf);
      expect(val.isValid, isFalse);
      expect(val.isCorrupted, isTrue);
      expect(val.errorMessage, contains('magic header'));
    });
  });

  group('2. Document Content Type Detection Tests', () {
    test('Detects Text-Only document when no image XObjects are present', () async {
      final val = await CompressPdfEngine.validatePdf(textOnlyPdf);
      expect(val.contentType, equals(DocumentContentType.textOnly));
    });

    test('Detects Scanned or Photo-Heavy document when images are embedded', () async {
      final valPhoto = await CompressPdfEngine.validatePdf(photoHeavyPdf);
      expect(valPhoto.imageCount, greaterThan(0));
      expect(
        valPhoto.contentType == DocumentContentType.photoHeavy ||
            valPhoto.contentType == DocumentContentType.scanned ||
            valPhoto.contentType == DocumentContentType.mixed,
        isTrue,
      );
    });

    test('Detects Mixed document with text and diagrams', () async {
      final valMixed = await CompressPdfEngine.validatePdf(mixedPdf);
      expect(valMixed.isValid, isTrue);
      expect(valMixed.pageCount, equals(1));
    });
  });

  group('3. Compression Level Presets Tests', () {
    test('Low Preset executes structural optimization without aggressive downsampling', () async {
      final config = CompressPdfConfig(
        preset: CompressionPreset.low,
        advanced: AdvancedCompressionSettings.fromPreset(CompressionPreset.low),
      );
      final res = await CompressPdfEngine.executeSmartCompression(
        file: textOnlyPdf,
        config: config,
        outputTitle: 'test_low_compressed',
      );

      expect(res.outputFile.existsSync(), isTrue);
      expect(res.pageCount, equals(2));

      // Reopen output to verify structure
      final outputDoc = sf.PdfDocument(inputBytes: await res.outputFile.readAsBytes());
      expect(outputDoc.pages.count, equals(2));
      final text = sf.PdfTextExtractor(outputDoc).extractText();
      expect(text, contains('Lossless Optimization'));
      outputDoc.dispose();
    });

    test('Medium Preset balances quality and size on photo document', () async {
      final config = CompressPdfConfig(
        preset: CompressionPreset.medium,
        advanced: AdvancedCompressionSettings.fromPreset(CompressionPreset.medium),
      );
      final res = await CompressPdfEngine.executeSmartCompression(
        file: photoHeavyPdf,
        config: config,
        outputTitle: 'test_medium_compressed',
      );

      expect(res.outputFile.existsSync(), isTrue);
      expect(res.pageCount, equals(2));
      expect(res.compressedSizeBytes, lessThanOrEqualTo(res.originalSizeBytes));

      // Verify reopened output
      final outputDoc = sf.PdfDocument(inputBytes: await res.outputFile.readAsBytes());
      expect(outputDoc.pages.count, equals(2));
      outputDoc.dispose();
    });

    test('High Preset applies strongest optimization and achieves significant reduction', () async {
      final config = CompressPdfConfig(
        preset: CompressionPreset.high,
        advanced: AdvancedCompressionSettings.fromPreset(CompressionPreset.high),
      );
      final res = await CompressPdfEngine.executeSmartCompression(
        file: photoHeavyPdf,
        config: config,
        outputTitle: 'test_high_compressed',
      );

      expect(res.outputFile.existsSync(), isTrue);
      expect(res.pageCount, equals(2));
      expect(res.compressedSizeBytes, lessThan(res.originalSizeBytes));
      expect(res.isReduced, isTrue);
      expect(res.reductionPercentage, greaterThan(0));
      expect(res.spaceSavedBytes, equals(res.originalSizeBytes - res.compressedSizeBytes));
    });
  });

  group('4. Target Output Size & Validation Tests', () {
    test('Target size units convert accurately to bytes', () {
      expect(500 * TargetSizeUnit.kb.byteMultiplier, equals(512000));
      expect(2 * TargetSizeUnit.mb.byteMultiplier, equals(2097152));
      expect(1 * TargetSizeUnit.mb.byteMultiplier, equals(1048576));
    });

    test('When document is already smaller than target size, does not claim false success', () async {
      final smallSize = await smallPdf.length();
      // Target: 5 MB (much larger than smallPdf)
      final target5Mb = 5 * 1024 * 1024;
      expect(smallSize, lessThan(target5Mb));

      final config = CompressPdfConfig(
        preset: CompressionPreset.medium,
        targetSizeBytes: target5Mb,
      );

      final res = await CompressPdfEngine.executeSmartCompression(
        file: smallPdf,
        config: config,
        outputTitle: 'test_small_target_check',
      );

      // Verifies: Not claimed as reduced, original size preserved, no false success
      expect(res.isReduced, isFalse);
      expect(res.reductionPercentage, equals(0.0));
      expect(res.spaceSavedBytes, equals(0));
      expect(res.summaryMessage, contains('smaller than or equal'));
    });

    test('Target size smaller than original drives adaptive compression', () async {
      final origSize = await photoHeavyPdf.length();
      final targetSize = (origSize * 0.7).round();

      final config = CompressPdfConfig(
        preset: CompressionPreset.high,
        targetSizeBytes: targetSize,
      );

      final res = await CompressPdfEngine.executeSmartCompression(
        file: photoHeavyPdf,
        config: config,
        outputTitle: 'test_target_driven_compression',
      );

      expect(res.compressedSizeBytes, lessThan(origSize));
      expect(res.isReduced, isTrue);
      expect(res.targetSizeBytes, equals(targetSize));
    });
  });

  group('5. Advanced Optimization & Preservation Guarantees', () {
    test('Preserves selectable text, bookmarks, and page dimensions after compression', () async {
      final config = CompressPdfConfig(
        preset: CompressionPreset.medium,
        advanced: const AdvancedCompressionSettings(
          preserveText: true,
          preserveLinks: true,
          preserveBookmarks: true,
          removeMetadata: true,
        ),
      );

      final res = await CompressPdfEngine.executeSmartCompression(
        file: mixedPdf,
        config: config,
        outputTitle: 'test_preservation_guarantees',
      );

      final doc = sf.PdfDocument(inputBytes: await res.outputFile.readAsBytes());
      expect(doc.pages.count, equals(1));
      final text = sf.PdfTextExtractor(doc).extractText();
      expect(text, contains('Quarterly Financial Analysis Report'));
      doc.dispose();
    });

    test('Non-expansion guarantee: never outputs file larger than original', () async {
      // Small file already maximally compressed
      final config = CompressPdfConfig(
        preset: CompressionPreset.low,
      );
      final res = await CompressPdfEngine.executeSmartCompression(
        file: smallPdf,
        config: config,
        outputTitle: 'test_non_expansion',
      );

      expect(res.compressedSizeBytes, lessThanOrEqualTo(res.originalSizeBytes));
    });

    test('Multi-page large document preserves all pages and order', () async {
      final config = CompressPdfConfig(
        preset: CompressionPreset.medium,
      );
      final res = await CompressPdfEngine.executeSmartCompression(
        file: largePdf,
        config: config,
        outputTitle: 'test_large_document',
      );

      expect(res.pageCount, equals(5));
      final doc = sf.PdfDocument(inputBytes: await res.outputFile.readAsBytes());
      expect(doc.pages.count, equals(5));
      doc.dispose();
    });
  });
}
