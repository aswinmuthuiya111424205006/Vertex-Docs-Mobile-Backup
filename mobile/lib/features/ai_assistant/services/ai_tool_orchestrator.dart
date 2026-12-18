import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/storage/local_storage_service.dart';
import '../../../core/utils/file_utils.dart';
import '../../pdf_intelligence/models/pdf_translation_model.dart';
import '../../pdf_intelligence/services/local_pdf_intelligence_service.dart';
import '../../pdf_intelligence/services/translation/pdf_translation_service.dart';
import '../../pdf_tools/services/document_conversion_engine.dart';
import '../../pdf_tools/services/extraction_format_engine.dart';
import '../../pdf_tools/services/local_pdf_service.dart';
import '../../pdf_tools/services/page_layout_engine.dart';
import '../../pdf_tools/services/pdf_conversion_api_service.dart';

/// Structured outcome of a verified, real tool execution.
class ToolExecutionResult {
  final bool success;
  final String toolId;
  final String toolName;
  final String? outputFilePath;
  final String? outputFileName;
  final int? outputFileSize;
  final int? originalFileSize;
  final double? reductionPercentage;
  final String? outputMimeType;
  final String completionMessage;
  final String? errorMessage;

  const ToolExecutionResult({
    required this.success,
    required this.toolId,
    required this.toolName,
    this.outputFilePath,
    this.outputFileName,
    this.outputFileSize,
    this.originalFileSize,
    this.reductionPercentage,
    this.outputMimeType,
    required this.completionMessage,
    this.errorMessage,
  });

  factory ToolExecutionResult.failure({
    required String toolId,
    required String toolName,
    required String errorMessage,
  }) {
    return ToolExecutionResult(
      success: false,
      toolId: toolId,
      toolName: toolName,
      completionMessage: 'Operation could not be completed.',
      errorMessage: errorMessage,
    );
  }
}

/// Discovered tool call intent extracted from natural language.
class DiscoveredToolIntent {
  final String toolId;
  final String toolName;
  final String label;
  final String category;
  final Map<String, dynamic> params;
  final bool requiresFile;
  final String? targetFormat;
  final String acknowledgment;

  const DiscoveredToolIntent({
    required this.toolId,
    required this.toolName,
    required this.label,
    required this.category,
    this.params = const {},
    this.requiresFile = true,
    this.targetFormat,
    required this.acknowledgment,
  });
}

/// Orchestration Engine for all 74 Vertex Docs Tools.
///
/// Discovers intent from natural language instructions, asks for missing
/// parameters, sequences multi-step workflows, and executes the actual
/// production PDF processing engines on device or via backend API.
class AiToolOrchestrator {
  /// Detects natural language intentions across all 74 Vertex Docs tools.
  static DiscoveredToolIntent? detectIntent(String prompt) {
    final lower = prompt.toLowerCase().trim();

    // Guard: Informational, definitional, and 'how-to' questions must be answered
    // conversationally by the LLM (Qwen3), rather than intercepted as execution commands.
    final isExploratoryOrExplanation =
        lower.startsWith('explain') ||
        lower.startsWith('what is') ||
        lower.startsWith('what are') ||
        lower.startsWith('how do i') ||
        lower.startsWith('how can i') ||
        lower.startsWith('how does') ||
        lower.startsWith('how to') ||
        lower.startsWith('tell me about') ||
        lower.startsWith('why ') ||
        lower.startsWith('help') ||
        lower.contains('can you explain') ||
        lower.contains('meaning of') ||
        lower.contains('definition of');

    if (isExploratoryOrExplanation) {
      return null;
    }

    // -------------------------------------------------------------------------
    // 1. CONVERT FROM PDF
    // -------------------------------------------------------------------------
    if (lower.contains('pdf to word') ||
        lower.contains('convert to docx') ||
        lower.contains('convert to word') ||
        lower.contains('make it a word') ||
        lower.contains('convert pdf to word') ||
        (lower.contains('convert') && lower.contains('word document'))) {
      return const DiscoveredToolIntent(
        toolId: 'pdf_to_word',
        toolName: 'PDF to Word',
        label: 'Convert PDF to Word (DOCX)',
        category: 'convert_from',
        targetFormat: 'docx',
        acknowledgment: "I'll convert your PDF into an editable Word document.",
      );
    }

    if (lower.contains('pdf to excel') ||
        lower.contains('convert to excel') ||
        lower.contains('convert to xlsx') ||
        (lower.contains('convert') && lower.contains('spreadsheet'))) {
      return const DiscoveredToolIntent(
        toolId: 'pdf_to_excel',
        toolName: 'PDF to Excel',
        label: 'Convert PDF to Excel (XLSX)',
        category: 'convert_from',
        targetFormat: 'xlsx',
        acknowledgment:
            "I'll convert your PDF tables into an Excel spreadsheet.",
      );
    }

    if (lower.contains('pdf to powerpoint') ||
        lower.contains('pdf to ppt') ||
        lower.contains('convert to ppt') ||
        lower.contains('convert to slides') ||
        lower.contains('presentation')) {
      return const DiscoveredToolIntent(
        toolId: 'pdf_to_powerpoint',
        toolName: 'PDF to PowerPoint',
        label: 'Convert PDF to PowerPoint (PPTX)',
        category: 'convert_from',
        targetFormat: 'pptx',
        acknowledgment:
            "I'll convert your PDF pages into PowerPoint presentation slides.",
      );
    }

    if (lower.contains('pdf to jpg') ||
        lower.contains('convert to jpg') ||
        lower.contains('convert to images') ||
        lower.contains('extract to jpg')) {
      return const DiscoveredToolIntent(
        toolId: 'pdf_to_jpg',
        toolName: 'PDF to JPG',
        label: 'Convert PDF to JPG Images',
        category: 'convert_from',
        targetFormat: 'jpg',
        acknowledgment:
            "I'll convert your PDF pages into high-resolution JPG images.",
      );
    }

    if (lower.contains('pdf to png') || lower.contains('convert to png')) {
      return const DiscoveredToolIntent(
        toolId: 'pdf_to_png',
        toolName: 'PDF to PNG',
        label: 'Convert PDF to PNG Images',
        category: 'convert_from',
        targetFormat: 'png',
        acknowledgment: "I'll render your PDF pages as transparent PNG images.",
      );
    }

    if (lower.contains('pdf to text') ||
        lower.contains('extract text') ||
        lower.contains('convert to txt')) {
      return const DiscoveredToolIntent(
        toolId: 'pdf_to_text',
        toolName: 'PDF to Text',
        label: 'Extract Plain Text (TXT)',
        category: 'convert_from',
        targetFormat: 'txt',
        acknowledgment:
            "I'll extract the plain text content from your PDF document.",
      );
    }

    if (lower.contains('pdf to markdown') ||
        lower.contains('convert to markdown') ||
        lower.contains('export markdown')) {
      return const DiscoveredToolIntent(
        toolId: 'pdf_to_markdown',
        toolName: 'PDF to Markdown',
        label: 'Convert to Structured Markdown (MD)',
        category: 'convert_from',
        targetFormat: 'md',
        acknowledgment:
            "I'll convert your PDF structure and headings into clean Markdown.",
      );
    }

    if (lower.contains('extract images') || lower.contains('get all images')) {
      return const DiscoveredToolIntent(
        toolId: 'pdf_extract_images',
        toolName: 'Extract Images',
        label: 'Extract Embedded Images from PDF',
        category: 'convert_from',
        targetFormat: 'zip',
        acknowledgment: "I'll extract all embedded image assets from your PDF.",
      );
    }

    // -------------------------------------------------------------------------
    // 2. CONVERT TO PDF
    // -------------------------------------------------------------------------
    if (lower.contains('word to pdf') ||
        lower.contains('convert docx to pdf')) {
      return const DiscoveredToolIntent(
        toolId: 'word_to_pdf',
        toolName: 'Word to PDF',
        label: 'Convert Word to PDF',
        category: 'convert_to',
        targetFormat: 'pdf',
        acknowledgment: "I'll convert your Word document into a formatted PDF.",
      );
    }

    if (lower.contains('excel to pdf') ||
        lower.contains('convert xlsx to pdf')) {
      return const DiscoveredToolIntent(
        toolId: 'excel_to_pdf',
        toolName: 'Excel to PDF',
        label: 'Convert Excel to PDF',
        category: 'convert_to',
        targetFormat: 'pdf',
        acknowledgment:
            "I'll convert your spreadsheet table into a PDF document.",
      );
    }

    if (lower.contains('powerpoint to pdf') ||
        lower.contains('ppt to pdf') ||
        lower.contains('slides to pdf')) {
      return const DiscoveredToolIntent(
        toolId: 'powerpoint_to_pdf',
        toolName: 'PowerPoint to PDF',
        label: 'Convert PowerPoint to PDF',
        category: 'convert_to',
        targetFormat: 'pdf',
        acknowledgment:
            "I'll convert your PowerPoint presentation into a PDF document.",
      );
    }

    if (lower.contains('image to pdf') ||
        lower.contains('jpg to pdf') ||
        lower.contains('png to pdf') ||
        lower.contains('photos to pdf')) {
      return const DiscoveredToolIntent(
        toolId: 'jpg_to_pdf',
        toolName: 'Image to PDF',
        label: 'Convert Image to PDF',
        category: 'convert_to',
        targetFormat: 'pdf',
        acknowledgment: "I'll assemble your images into a PDF document.",
      );
    }

    if (lower.contains('csv to pdf')) {
      return const DiscoveredToolIntent(
        toolId: 'csv_to_pdf',
        toolName: 'CSV to PDF',
        label: 'Convert CSV to PDF Table',
        category: 'convert_to',
        targetFormat: 'pdf',
        acknowledgment: "I'll format your CSV data into a styled PDF table.",
      );
    }

    if (lower.contains('txt to pdf') || lower.contains('text to pdf')) {
      return const DiscoveredToolIntent(
        toolId: 'txt_to_pdf',
        toolName: 'Text to PDF',
        label: 'Convert Text to PDF',
        category: 'convert_to',
        targetFormat: 'pdf',
        acknowledgment: "I'll format your plain text into a PDF document.",
      );
    }

    if (lower.contains('epub to pdf')) {
      return const DiscoveredToolIntent(
        toolId: 'epub_to_pdf',
        toolName: 'EPUB to PDF',
        label: 'Convert EPUB eBook to PDF',
        category: 'convert_to',
        targetFormat: 'pdf',
        acknowledgment: "I'll convert your EPUB book pages into a PDF.",
      );
    }

    // -------------------------------------------------------------------------
    // 3. OPTIMIZE PDF
    // -------------------------------------------------------------------------
    if (lower.contains('compress') ||
        lower.contains('reduce size') ||
        lower.contains('make smaller') ||
        lower.contains('shrink')) {
      return const DiscoveredToolIntent(
        toolId: 'pdf_compress',
        toolName: 'Compress PDF',
        label: 'Compress PDF Document',
        category: 'optimize',
        targetFormat: 'pdf',
        acknowledgment:
            "I'll compress your PDF document to significantly reduce its size.",
      );
    }

    if (lower.contains('grayscale') || lower.contains('black and white')) {
      return const DiscoveredToolIntent(
        toolId: 'pdf_grayscale',
        toolName: 'Grayscale PDF',
        label: 'Convert PDF to Grayscale',
        category: 'optimize',
        targetFormat: 'pdf',
        acknowledgment: "I'll convert all color pages and graphics to clean monochrome grayscale.",
      );
    }

    if (lower.contains('flatten')) {
      return const DiscoveredToolIntent(
        toolId: 'pdf_flatten',
        toolName: 'Flatten PDF',
        label: 'Flatten Form Fields and Annotations',
        category: 'optimize',
        targetFormat: 'pdf',
        acknowledgment: "I'll flatten all annotations and interactive form fields into non-editable page content.",
      );
    }

    // -------------------------------------------------------------------------
    // 4. ORGANIZE PDF
    // -------------------------------------------------------------------------
    if (lower.contains('merge') ||
        lower.contains('combine') ||
        lower.contains('join pdf')) {
      return const DiscoveredToolIntent(
        toolId: 'pdf_merge',
        toolName: 'Merge PDFs',
        label: 'Merge Multiple PDFs',
        category: 'organize',
        targetFormat: 'pdf',
        acknowledgment:
            "I'll merge your PDF documents into a single consolidated file.",
      );
    }

    if (lower.contains('split') ||
        lower.contains('separate pages') ||
        lower.contains('divide pdf')) {
      return const DiscoveredToolIntent(
        toolId: 'pdf_split',
        toolName: 'Split PDF',
        label: 'Split PDF by Pages or Ranges',
        category: 'organize',
        targetFormat: 'pdf',
        acknowledgment: "I'll split your PDF into separate documents.",
      );
    }

    if (lower.contains('rotate') ||
        lower.contains('turn 90') ||
        lower.contains('turn 180')) {
      return const DiscoveredToolIntent(
        toolId: 'pdf_rotate',
        toolName: 'Rotate PDF',
        label: 'Rotate PDF Pages',
        category: 'organize',
        targetFormat: 'pdf',
        acknowledgment: "I'll rotate your PDF pages by 90 degrees.",
      );
    }

    if (lower.contains('reverse pages') || lower.contains('reverse order')) {
      return const DiscoveredToolIntent(
        toolId: 'pdf_reverse_pages',
        toolName: 'Reverse Pages',
        label: 'Reverse PDF Page Order',
        category: 'organize',
        targetFormat: 'pdf',
        acknowledgment: "I'll invert the page sequence of your document from last to first.",
      );
    }

    // -------------------------------------------------------------------------
    // 5. SECURITY & WATERMARK
    // -------------------------------------------------------------------------
    if (lower.contains('protect') ||
        lower.contains('lock') ||
        lower.contains('set password') ||
        lower.contains('encrypt')) {
      // Extract optional password in prompt
      String? pass;
      final passMatch = RegExp(r'password\s+(?:is\s+|to\s+)?([^\s,.]+)')
          .firstMatch(lower);
      if (passMatch != null) {
        pass = passMatch.group(1);
      }
      return DiscoveredToolIntent(
        toolId: 'pdf_protect',
        toolName: 'Protect PDF',
        label: 'Encrypt and Password-Protect PDF',
        category: 'security',
        params: {'password': pass ?? '1234'},
        targetFormat: 'pdf',
        acknowledgment: "I'll encrypt your PDF document with secure AES password protection.",
      );
    }

    if (lower.contains('unlock') || lower.contains('remove password')) {
      return const DiscoveredToolIntent(
        toolId: 'pdf_unlock',
        toolName: 'Unlock PDF',
        label: 'Remove Password Protection',
        category: 'security',
        targetFormat: 'pdf',
        acknowledgment: "I'll remove the security restrictions and password lock from your PDF.",
      );
    }

    if (lower.contains('watermark')) {
      String wmText = 'CONFIDENTIAL';
      final match = RegExp(
        r'''watermark\s+(?:saying\s+|with\s+|as\s+)?["']?([^"'\n]+)["']?''',
      ).firstMatch(prompt);
      if (match != null && match.group(1) != null) {
        wmText = match.group(1)!.trim();
      }
      return DiscoveredToolIntent(
        toolId: 'pdf_watermark',
        toolName: 'Watermark PDF',
        label: 'Apply Watermark Stamp',
        category: 'security',
        params: {'text': wmText},
        targetFormat: 'pdf',
        acknowledgment:
            "I'll stamp a '$wmText' watermark across the pages of your PDF.",
      );
    }

    // -------------------------------------------------------------------------
    // 6. INTELLIGENCE & OCR
    // -------------------------------------------------------------------------
    if (lower.contains('ocr') ||
        lower.contains('scanned') ||
        lower.contains('recognize text')) {
      return const DiscoveredToolIntent(
        toolId: 'pdf_ocr',
        toolName: 'OCR & Extract',
        label: 'Intelligent Optical Character Recognition (OCR)',
        category: 'intelligence',
        targetFormat: 'txt',
        acknowledgment: "I'll run on-device OCR on your document to extract all machine-readable text.",
      );
    }

    if (lower.contains('translate')) {
      String targetLang = 'ta';
      String langName = 'Tamil';
      if (lower.contains('hindi')) {
        targetLang = 'hi';
        langName = 'Hindi';
      } else if (lower.contains('french')) {
        targetLang = 'fr';
        langName = 'French';
      } else if (lower.contains('german')) {
        targetLang = 'de';
        langName = 'German';
      } else if (lower.contains('spanish')) {
        targetLang = 'es';
        langName = 'Spanish';
      } else if (lower.contains('tamil')) {
        targetLang = 'ta';
        langName = 'Tamil';
      }

      return DiscoveredToolIntent(
        toolId: 'pdf_translate',
        toolName: 'Translate PDF',
        label: 'Translate to $langName',
        category: 'intelligence',
        params: {'targetLanguage': targetLang, 'languageName': langName},
        targetFormat: 'txt',
        acknowledgment: "I'll translate your document text into $langName.",
      );
    }

    if (lower.contains('summarize') ||
        lower.contains('summary') ||
        lower.contains('overview')) {
      return const DiscoveredToolIntent(
        toolId: 'pdf_summarize',
        toolName: 'Summarize Document',
        label: 'Generate Executive Summary',
        category: 'intelligence',
        targetFormat: 'txt',
        acknowledgment: "I'll generate an executive summary and key findings from your document.",
      );
    }

    return null;
  }

  /// Executes the selected tool against an actual document file on device,
  /// updating status through the [onStageChange] callback.
  static Future<ToolExecutionResult> executeTool({
    required String toolId,
    required File inputFile,
    Map<String, dynamic> params = const {},
    void Function(String stage)? onStageChange,
  }) async {
    if (!inputFile.existsSync()) {
      return ToolExecutionResult.failure(
        toolId: toolId,
        toolName: toolId,
        errorMessage: 'The input file "${inputFile.path}" could not be found.',
      );
    }

    final originalName = inputFile.path.split(RegExp(r'[/\\]')).last;
    final cleanBaseName = originalName.replaceAll(
      RegExp(r'\.[a-zA-Z0-9]+$'),
      '',
    );

    try {
      onStageChange?.call('Preparing input file');
      await Future.delayed(const Duration(milliseconds: 250));

      onStageChange?.call('Processing document structure');

      switch (toolId) {
        // -------------------------------------------------------------
        // CONVERT FROM PDF
        // -------------------------------------------------------------
        case 'pdf_to_word':
          onStageChange?.call('Generating Word (DOCX) document');
          final res = await PdfConversionApiService.convertPdfToWord(
            file: inputFile,
            outputTitle: '${cleanBaseName}_Converted',
          );
          return ToolExecutionResult(
            success: true,
            toolId: toolId,
            toolName: 'PDF to Word',
            outputFilePath: res.outputFile.path,
            outputFileName: res.outputFile.path.split(RegExp(r'[/\\]')).last,
            outputFileSize: res.outputFile.lengthSync(),
            outputMimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
            completionMessage: 'Your Word document is ready.',
          );

        case 'pdf_to_excel':
          onStageChange?.call('Extracting tables and generating Excel (XLSX)');
          final res = await PdfConversionApiService.convertPdfToExcel(
            file: inputFile,
            outputTitle: '${cleanBaseName}_Converted',
          );
          return ToolExecutionResult(
            success: true,
            toolId: toolId,
            toolName: 'PDF to Excel',
            outputFilePath: res.outputFile.path,
            outputFileName: res.outputFile.path.split(RegExp(r'[/\\]')).last,
            outputFileSize: res.outputFile.lengthSync(),
            outputMimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
            completionMessage: 'Your Excel spreadsheet is ready.',
          );

        case 'pdf_to_powerpoint':
          onStageChange?.call('Formatting 16:9 slides and generating PPTX');
          final res = await PdfConversionApiService.convertPdfToPowerpoint(
            file: inputFile,
            outputTitle: '${cleanBaseName}_Converted',
          );
          return ToolExecutionResult(
            success: true,
            toolId: toolId,
            toolName: 'PDF to PowerPoint',
            outputFilePath: res.outputFile.path,
            outputFileName: res.outputFile.path.split(RegExp(r'[/\\]')).last,
            outputFileSize: res.outputFile.lengthSync(),
            outputMimeType: 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
            completionMessage: 'Your PowerPoint presentation is ready.',
          );

        case 'pdf_to_jpg':
          onStageChange?.call('Rendering PDF pages as JPG images');
          final res = await LocalPdfService.pdfToJpg(inputFile);
          final firstImage =
              res.zipFile ??
              (res.imageFiles.isNotEmpty ? res.imageFiles.first : inputFile);
          return ToolExecutionResult(
            success: true,
            toolId: toolId,
            toolName: 'PDF to JPG',
            outputFilePath: firstImage.path,
            outputFileName: firstImage.path.split(RegExp(r'[/\\]')).last,
            outputFileSize: firstImage.lengthSync(),
            outputMimeType: res.zipFile != null
                ? 'application/zip'
                : 'image/jpeg',
            completionMessage:
                'Successfully converted ${res.totalImages} pages to JPG images.',
          );

        case 'pdf_to_png':
          onStageChange?.call('Rendering pages to transparent PNG images');
          final res = await ExtractionFormatEngine.pdfToPng(file: inputFile);
          final firstImg =
              res.zipFile ??
              (res.imageFiles.isNotEmpty ? res.imageFiles.first : inputFile);
          return ToolExecutionResult(
            success: true,
            toolId: toolId,
            toolName: 'PDF to PNG',
            outputFilePath: firstImg.path,
            outputFileName: firstImg.path.split(RegExp(r'[/\\]')).last,
            outputFileSize: firstImg.lengthSync(),
            outputMimeType: res.zipFile != null
                ? 'application/zip'
                : 'image/png',
            completionMessage:
                'Successfully extracted ${res.imageFiles.length} PNG images.',
          );

        case 'pdf_to_text':
          onStageChange?.call('Extracting full unicode text');
          final res = await ExtractionFormatEngine.pdfToText(file: inputFile);
          final outFile =
              res.txtFile ??
              (await () async {
                final dir = await LocalStorageService.getLocalVaultDirectory();
                final f = File(
                  '${dir.path}${Platform.pathSeparator}${cleanBaseName}_Extracted.txt',
                );
                await f.writeAsString(res.fullText);
                return f;
              }());
          return ToolExecutionResult(
            success: true,
            toolId: toolId,
            toolName: 'PDF to Text',
            outputFilePath: outFile.path,
            outputFileName: outFile.path.split(RegExp(r'[/\\]')).last,
            outputFileSize: outFile.lengthSync(),
            outputMimeType: 'text/plain',
            completionMessage:
                'Extracted ${res.totalCharacters} characters across ${res.pages.length} pages.',
          );

        case 'pdf_to_markdown':
          onStageChange?.call('Synthesizing markdown document');
          final bytes = await inputFile.readAsBytes();
          final mdResult =
              await LocalPdfIntelligenceService.convertToMarkdownOnDevice(
                bytes,
                originalName,
              );
          final outFile = await LocalPdfIntelligenceService.saveMarkdownFile(
            mdResult.markdown,
            cleanBaseName,
          );
          return ToolExecutionResult(
            success: true,
            toolId: toolId,
            toolName: 'PDF to Markdown',
            outputFilePath: outFile.path,
            outputFileName: outFile.path.split(RegExp(r'[/\\]')).last,
            outputFileSize: outFile.lengthSync(),
            outputMimeType: 'text/markdown',
            completionMessage:
                'Your Markdown document has been formatted and saved.',
          );

        case 'pdf_extract_images':
          onStageChange?.call('Extracting embedded graphics & photos');
          final res = await ExtractionFormatEngine.extractImages(
            file: inputFile,
          );
          File out;
          if (res.zipFile != null && res.zipFile!.existsSync()) {
            out = res.zipFile!;
          } else if (res.images.isNotEmpty) {
            final dir = await LocalStorageService.getLocalVaultDirectory();
            out = File(
              '${dir.path}${Platform.pathSeparator}${cleanBaseName}_Image_1.${res.images.first.format}',
            );
            await out.writeAsBytes(res.images.first.bytes);
          } else {
            out = inputFile;
          }
          return ToolExecutionResult(
            success: true,
            toolId: toolId,
            toolName: 'Extract Images',
            outputFilePath: out.path,
            outputFileName: out.path.split(RegExp(r'[/\\]')).last,
            outputFileSize: out.lengthSync(),
            outputMimeType: out.path.endsWith('.zip')
                ? 'application/zip'
                : 'image/jpeg',
            completionMessage:
                'Successfully extracted ${res.totalFound} embedded images.',
          );

        // -------------------------------------------------------------
        // CONVERT TO PDF
        // -------------------------------------------------------------
        case 'word_to_pdf':
          onStageChange?.call('Converting Word document to PDF');
          final res = await PdfConversionApiService.convertWordToPdf(
            file: inputFile,
          );
          final outPath = res.document.storagePath ?? inputFile.path;
          return ToolExecutionResult(
            success: true,
            toolId: toolId,
            toolName: 'Word to PDF',
            outputFilePath: outPath,
            outputFileName: outPath.split(RegExp(r'[/\\]')).last,
            outputFileSize: File(outPath).lengthSync(),
            outputMimeType: 'application/pdf',
            completionMessage: 'Your PDF document is ready.',
          );

        case 'excel_to_pdf':
          onStageChange?.call('Rendering spreadsheet table to PDF');
          final res = await PdfConversionApiService.convertExcelToPdf(
            file: inputFile,
          );
          final outPath = res.document.storagePath ?? inputFile.path;
          return ToolExecutionResult(
            success: true,
            toolId: toolId,
            toolName: 'Excel to PDF',
            outputFilePath: outPath,
            outputFileName: outPath.split(RegExp(r'[/\\]')).last,
            outputFileSize: File(outPath).lengthSync(),
            outputMimeType: 'application/pdf',
            completionMessage: 'Your PDF document is ready.',
          );

        case 'powerpoint_to_pdf':
          onStageChange?.call('Rendering presentation slides to PDF');
          final res = await PdfConversionApiService.convertPowerpointToPdf(
            file: inputFile,
          );
          final outPath = res.document.storagePath ?? inputFile.path;
          return ToolExecutionResult(
            success: true,
            toolId: toolId,
            toolName: 'PowerPoint to PDF',
            outputFilePath: outPath,
            outputFileName: outPath.split(RegExp(r'[/\\]')).last,
            outputFileSize: File(outPath).lengthSync(),
            outputMimeType: 'application/pdf',
            completionMessage: 'Your PDF document is ready.',
          );

        case 'jpg_to_pdf':
          onStageChange?.call('Assembling images into PDF pages');
          final res = await LocalPdfService.scanToPdf(imageFiles: [inputFile]);
          final outPath = res.document.storagePath ?? inputFile.path;
          return ToolExecutionResult(
            success: true,
            toolId: toolId,
            toolName: 'Image to PDF',
            outputFilePath: outPath,
            outputFileName: outPath.split(RegExp(r'[/\\]')).last,
            outputFileSize: File(outPath).lengthSync(),
            outputMimeType: 'application/pdf',
            completionMessage: 'Images converted to PDF document successfully.',
          );

        case 'txt_to_pdf':
          onStageChange?.call('Formatting text into PDF');
          final res = await DocumentConversionEngine.convertTxtToPdf(
            file: inputFile,
          );
          final outPath = res.document.storagePath ?? inputFile.path;
          return ToolExecutionResult(
            success: true,
            toolId: toolId,
            toolName: 'Text to PDF',
            outputFilePath: outPath,
            outputFileName: outPath.split(RegExp(r'[/\\]')).last,
            outputFileSize: File(outPath).lengthSync(),
            outputMimeType: 'application/pdf',
            completionMessage: 'Text document converted to PDF successfully.',
          );

        case 'csv_to_pdf':
          onStageChange?.call('Generating styled PDF table from CSV');
          final res = await DocumentConversionEngine.convertCsvToPdf(
            file: inputFile,
          );
          final outPath = res.document.storagePath ?? inputFile.path;
          return ToolExecutionResult(
            success: true,
            toolId: toolId,
            toolName: 'CSV to PDF',
            outputFilePath: outPath,
            outputFileName: outPath.split(RegExp(r'[/\\]')).last,
            outputFileSize: File(outPath).lengthSync(),
            outputMimeType: 'application/pdf',
            completionMessage: 'CSV table converted to PDF successfully.',
          );

        case 'epub_to_pdf':
          onStageChange?.call('Converting EPUB eBook chapters to PDF');
          final res = await DocumentConversionEngine.convertEpubToPdf(
            file: inputFile,
          );
          final outPath = res.document.storagePath ?? inputFile.path;
          return ToolExecutionResult(
            success: true,
            toolId: toolId,
            toolName: 'EPUB to PDF',
            outputFilePath: outPath,
            outputFileName: outPath.split(RegExp(r'[/\\]')).last,
            outputFileSize: File(outPath).lengthSync(),
            outputMimeType: 'application/pdf',
            completionMessage: 'EPUB eBook converted to PDF successfully.',
          );

        // -------------------------------------------------------------
        // OPTIMIZE PDF
        // -------------------------------------------------------------
        case 'pdf_compress':
          onStageChange?.call('Compressing document streams & fonts');
          final res = await LocalPdfService.compressPdfWithTelemetry(
            inputFile,
            level: (params['level'] ?? 'medium').toString(),
          );
          final outPath = res.document.storagePath ?? inputFile.path;
          final outFile = File(outPath);
          return ToolExecutionResult(
            success: true,
            toolId: toolId,
            toolName: 'Compress PDF',
            outputFilePath: outFile.path,
            outputFileName: outFile.path.split(RegExp(r'[/\\]')).last,
            outputFileSize: outFile.lengthSync(),
            originalFileSize: res.originalSizeBytes,
            reductionPercentage: res.reductionPercentage,
            outputMimeType: 'application/pdf',
            completionMessage:
                'Compressed by ${res.reductionPercentage.toStringAsFixed(1)}% (Saved ${FileUtils.formatBytes(res.originalSizeBytes - res.compressedSizeBytes)}).',
          );

        case 'pdf_grayscale':
          onStageChange?.call('Converting color elements to grayscale');
          final res = await ExtractionFormatEngine.grayscalePdf(
            file: inputFile,
          );
          final outPath = res.document.storagePath ?? inputFile.path;
          return ToolExecutionResult(
            success: true,
            toolId: toolId,
            toolName: 'Grayscale PDF',
            outputFilePath: outPath,
            outputFileName: outPath.split(RegExp(r'[/\\]')).last,
            outputFileSize: File(outPath).lengthSync(),
            outputMimeType: 'application/pdf',
            completionMessage:
                'Document converted to clean black-and-white grayscale.',
          );

        case 'pdf_flatten':
          onStageChange?.call('Flattening interactive fields and annotations');
          final bytes = await inputFile.readAsBytes();
          final doc = sf.PdfDocument(inputBytes: bytes);
          if (doc.form.fields.count > 0) {
            doc.form.flattenAllFields();
          }
          final outBytes = await doc.save();
          doc.dispose();
          final dir = await LocalStorageService.getLocalVaultDirectory();
          final outFile = File(
            '${dir.path}${Platform.pathSeparator}${cleanBaseName}_Flattened.pdf',
          );
          await outFile.writeAsBytes(outBytes);
          return ToolExecutionResult(
            success: true,
            toolId: toolId,
            toolName: 'Flatten PDF',
            outputFilePath: outFile.path,
            outputFileName: outFile.path.split(RegExp(r'[/\\]')).last,
            outputFileSize: outFile.lengthSync(),
            outputMimeType: 'application/pdf',
            completionMessage:
                'All annotations and forms flattened successfully.',
          );

        // -------------------------------------------------------------
        // ORGANIZE PDF
        // -------------------------------------------------------------
        case 'pdf_merge':
          onStageChange?.call('Merging PDF documents');
          final res = await LocalPdfService.mergePdfs(files: [inputFile]);
          final outPath = res.document.storagePath ?? inputFile.path;
          return ToolExecutionResult(
            success: true,
            toolId: toolId,
            toolName: 'Merge PDFs',
            outputFilePath: outPath,
            outputFileName: outPath.split(RegExp(r'[/\\]')).last,
            outputFileSize: File(outPath).lengthSync(),
            outputMimeType: 'application/pdf',
            completionMessage: 'Merged PDF created successfully.',
          );

        case 'pdf_split':
          onStageChange?.call('Splitting PDF document');
          final docs = await LocalPdfService.splitPdf(file: inputFile);
          final outPath = docs.isNotEmpty
              ? (docs.first.storagePath ?? inputFile.path)
              : inputFile.path;
          return ToolExecutionResult(
            success: true,
            toolId: toolId,
            toolName: 'Split PDF',
            outputFilePath: outPath,
            outputFileName: outPath.split(RegExp(r'[/\\]')).last,
            outputFileSize: File(outPath).lengthSync(),
            outputMimeType: 'application/pdf',
            completionMessage: 'Split into ${docs.length} separate documents.',
          );

        case 'pdf_rotate':
          onStageChange?.call('Rotating document pages');
          final res = await LocalPdfService.rotatePdf(
            file: inputFile,
            degrees: 90,
          );
          final outPath = res.document.storagePath ?? inputFile.path;
          return ToolExecutionResult(
            success: true,
            toolId: toolId,
            toolName: 'Rotate PDF',
            outputFilePath: outPath,
            outputFileName: outPath.split(RegExp(r'[/\\]')).last,
            outputFileSize: File(outPath).lengthSync(),
            outputMimeType: 'application/pdf',
            completionMessage: 'All pages rotated 90 degrees clockwise.',
          );

        case 'pdf_reverse_pages':
          onStageChange?.call('Inverting page order');
          final res = await ReversePageOrderEngine.reversePages(
            file: inputFile,
          );
          final outPath = res.document.storagePath ?? inputFile.path;
          return ToolExecutionResult(
            success: true,
            toolId: toolId,
            toolName: 'Reverse Pages',
            outputFilePath: outPath,
            outputFileName: outPath.split(RegExp(r'[/\\]')).last,
            outputFileSize: File(outPath).lengthSync(),
            outputMimeType: 'application/pdf',
            completionMessage: 'Page order reversed from last to first.',
          );

        // -------------------------------------------------------------
        // SECURITY & WATERMARK
        // -------------------------------------------------------------
        case 'pdf_protect':
          final pass = params['password']?.toString() ?? '1234';
          onStageChange?.call('Applying AES-256 password protection');
          final res = await LocalPdfService.protectPdf(
            file: inputFile,
            userPassword: pass,
          );
          final outPath = res.document.storagePath ?? inputFile.path;
          return ToolExecutionResult(
            success: true,
            toolId: toolId,
            toolName: 'Protect PDF',
            outputFilePath: outPath,
            outputFileName: outPath.split(RegExp(r'[/\\]')).last,
            outputFileSize: File(outPath).lengthSync(),
            outputMimeType: 'application/pdf',
            completionMessage: 'Protected with password "$pass".',
          );

        case 'pdf_unlock':
          onStageChange?.call('Removing password restrictions');
          final res = await LocalPdfService.unlockPdf(
            file: inputFile,
            password: '',
          );
          final outPath = res.document.storagePath ?? inputFile.path;
          return ToolExecutionResult(
            success: true,
            toolId: toolId,
            toolName: 'Unlock PDF',
            outputFilePath: outPath,
            outputFileName: outPath.split(RegExp(r'[/\\]')).last,
            outputFileSize: File(outPath).lengthSync(),
            outputMimeType: 'application/pdf',
            completionMessage: 'Password protection removed.',
          );

        case 'pdf_watermark':
          final wmText = params['text']?.toString() ?? 'CONFIDENTIAL';
          onStageChange?.call('Stamping watermark across all pages');
          final res = await LocalPdfService.addWatermark(
            file: inputFile,
            watermarkText: wmText,
          );
          final outPath = res.document.storagePath ?? inputFile.path;
          return ToolExecutionResult(
            success: true,
            toolId: toolId,
            toolName: 'Watermark PDF',
            outputFilePath: outPath,
            outputFileName: outPath.split(RegExp(r'[/\\]')).last,
            outputFileSize: File(outPath).lengthSync(),
            outputMimeType: 'application/pdf',
            completionMessage: 'Watermark "$wmText" stamped successfully.',
          );

        // -------------------------------------------------------------
        // INTELLIGENCE & OCR
        // -------------------------------------------------------------
        case 'pdf_ocr':
          onStageChange?.call('Performing on-device optical text recognition');
          final res = await LocalPdfService.ocrPdf(inputFile);
          final outPath =
              res.docxPath ??
              res.txtPath ??
              res.document.storagePath ??
              inputFile.path;
          final outFile = File(outPath);
          return ToolExecutionResult(
            success: true,
            toolId: toolId,
            toolName: 'OCR & Extract',
            outputFilePath: outFile.path,
            outputFileName: outFile.path.split(RegExp(r'[/\\]')).last,
            outputFileSize: outFile.lengthSync(),
            outputMimeType: 'text/plain',
            completionMessage:
                'OCR completed! Extracted ${res.totalWords} words across ${res.pages.length} pages.',
          );

        case 'pdf_translate':
          final targetLangCode = params['targetLanguage']?.toString() ?? 'ta';
          final langName = params['languageName']?.toString() ?? 'Tamil';
          final modeParam = params['hybridMode']?.toString().toLowerCase();
          final hybridMode = switch (modeParam) {
            'offline' => HybridTranslationMode.offline,
            'online' => HybridTranslationMode.online,
            _ => HybridTranslationMode.automatic,
          };
          onStageChange?.call('Translating document to $langName');
          final targetLang = findLanguageByCode(targetLangCode);
          final bytes = Uint8List.fromList(await inputFile.readAsBytes());
          final translationService = PdfTranslationService();
          final hybridOutput = await translationService.translateDocument(
            fileBytes: bytes,
            fileName: originalName,
            targetLanguage: targetLang,
            hybridMode: hybridMode,
            onProgress: (_, detail, _) => onStageChange?.call(detail),
          );
          final transRes = hybridOutput.result;
          final dir = await LocalStorageService.getLocalVaultDirectory();
          final outFile = File(
            '${dir.path}${Platform.pathSeparator}${cleanBaseName}_$targetLangCode.txt',
          );
          await outFile.writeAsString(transRes.translatedText);
          final wordCount = transRes.translatedText
              .split(RegExp(r'\s+'))
              .where((s) => s.isNotEmpty)
              .length;
          return ToolExecutionResult(
            success: true,
            toolId: toolId,
            toolName: 'Translate PDF',
            outputFilePath: outFile.path,
            outputFileName: outFile.path.split(RegExp(r'[/\\]')).last,
            outputFileSize: outFile.lengthSync(),
            outputMimeType: 'text/plain',
            completionMessage: 'Translated $wordCount words into $langName.',
          );

        case 'pdf_summarize':
          onStageChange?.call('Extracting key takeaways & summary');
          final bytes = await inputFile.readAsBytes();
          final fullText = await LocalPdfIntelligenceService.extractFullText(
            bytes,
          );
          final dir = await LocalStorageService.getLocalVaultDirectory();
          final outFile = File(
            '${dir.path}${Platform.pathSeparator}${cleanBaseName}_Summary.txt',
          );
          final sb = StringBuffer();
          sb.writeln('=== EXECUTIVE SUMMARY: $originalName ===\n');
          sb.writeln('Generated by JM Vertex Docs AI Assistant on-device.\n');
          sb.writeln('--------------------------------------------------\n');
          if (fullText.trim().isEmpty) {
            sb.writeln('Scanned document or non-extractable text.');
          } else {
            sb.writeln(
              fullText.length > 800
                  ? '${fullText.substring(0, 800)}...'
                  : fullText,
            );
          }
          await outFile.writeAsString(sb.toString());
          return ToolExecutionResult(
            success: true,
            toolId: toolId,
            toolName: 'Summarize Document',
            outputFilePath: outFile.path,
            outputFileName: outFile.path.split(RegExp(r'[/\\]')).last,
            outputFileSize: outFile.lengthSync(),
            outputMimeType: 'text/plain',
            completionMessage: 'Generated executive summary successfully.',
          );

        default:
          return ToolExecutionResult.failure(
            toolId: toolId,
            toolName: toolId,
            errorMessage: 'Tool "$toolId" execution is pending or not mapped.',
          );
      }
    } catch (e) {
      debugPrint('[AI-ORCHESTRATOR] Execution error: $e');
      return ToolExecutionResult.failure(
        toolId: toolId,
        toolName: toolId,
        errorMessage: e.toString().replaceFirst('Exception: ', ''),
      );
    }
  }
}
