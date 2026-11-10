import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// On-device OCR text extraction using Google ML Kit.
///
/// Processes document images, extracts clean searchable text,
/// blocks, and metadata with zero server transmission required.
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
      final RecognizedText recognizedText = await _instance.processImage(inputImage);
      return recognizedText.text.trim();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[OcrService] Error extracting text from image: $e');
      }
      return '';
    }
  }

  /// Extracts structured blocks of text with lines and confidence
  static Future<List<String>> extractParagraphs(File imageFile) async {
    try {
      final inputImage = InputImage.fromFile(imageFile);
      final RecognizedText recognizedText = await _instance.processImage(inputImage);
      return recognizedText.blocks.map((block) => block.text.trim()).toList();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[OcrService] Error extracting paragraphs: $e');
      }
      return [];
    }
  }

  /// Disposes underlying ML Kit resources when no longer needed
  static void dispose() {
    _recognizer?.close();
    _recognizer = null;
  }
}
