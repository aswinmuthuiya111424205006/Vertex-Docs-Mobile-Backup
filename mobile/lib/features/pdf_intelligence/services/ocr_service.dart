import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../models/ocr_models.dart';
import 'intelligent_ocr_engine.dart';
import 'language_detection_service.dart';

/// On-device OCR text extraction and intelligent PDF recognition system.
class OcrService {
  static TextRecognizer? _recognizer;

  static TextRecognizer get _instance {
    _recognizer ??= TextRecognizer(script: TextRecognitionScript.latin);
    return _recognizer!;
  }

  /// Extracts full text from a document image file on-device.
  static Future<String> extractTextFromImage(File imageFile) async {
    try {
      final inputImage = InputImage.fromFile(imageFile);
      final RecognizedText recognizedText = await _instance.processImage(
        inputImage,
      );
      return recognizedText.text.trim();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[OcrService] Error extracting text from image: $e');
      }
      return '';
    }
  }

  /// Extracts structured blocks of text with lines and confidence.
  static Future<List<String>> extractParagraphs(File imageFile) async {
    try {
      final inputImage = InputImage.fromFile(imageFile);
      final RecognizedText recognizedText = await _instance.processImage(
        inputImage,
      );
      return recognizedText.blocks.map((block) => block.text.trim()).toList();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[OcrService] Error extracting paragraphs: $e');
      }
      return [];
    }
  }

  /// Analyzes a PDF document for scan density, rotation, quality, and recommendations.
  static Future<DocumentAnalysisResult> analyzeDocument(File pdfFile) {
    return IntelligentOcrEngine.analyzeDocument(pdfFile);
  }

  /// Automatically detects single or mixed languages from a PDF document.
  static Future<LanguageDetectionResult> autoDetectLanguage(File pdfFile) {
    return IntelligentOcrEngine.autoDetectLanguage(pdfFile);
  }

  /// Detects languages directly from text samples.
  static LanguageDetectionResult detectFromText(String sample) {
    return LanguageDetectionService.detectFromText(sample);
  }

  /// Executes full OCR processing and produces real searchable PDF, TXT, and DOCX files.
  static Future<OcrProcessingResult> processOcr({
    required File pdfFile,
    required OcrMode mode,
    required List<OcrLanguage> languages,
    required OcrAdvancedOptions options,
    Function(OcrStage stage, double progress, int currentPage, int totalPages)?
    onProgress,
  }) {
    return IntelligentOcrEngine.processOcr(
      pdfFile: pdfFile,
      mode: mode,
      languages: languages,
      options: options,
      onProgress: onProgress,
    );
  }

  /// Disposes underlying ML Kit resources when no longer needed.
  static void dispose() {
    _recognizer?.close();
    _recognizer = null;
  }
}
