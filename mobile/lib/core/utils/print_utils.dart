import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:printing/printing.dart';

/// PDF printing and direct OS hardware print spooler integration.
class PrintUtils {
  /// Spools a local PDF file to the system printer dialog
  static Future<bool> printFile(File file, {String? documentName}) async {
    try {
      if (!await file.exists()) return false;
      final bytes = await file.readAsBytes();
      return await printBytes(
        bytes,
        documentName: documentName ?? file.path.split('/').last,
      );
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[PrintUtils] Print file error: $e');
      }
      return false;
    }
  }

  /// Spools in-memory PDF bytes to the system printer
  static Future<bool> printBytes(
    Uint8List bytes, {
    String? documentName,
  }) async {
    try {
      return await Printing.layoutPdf(
        name: documentName ?? 'Vertex_Document.pdf',
        onLayout: (format) async => bytes,
      );
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[PrintUtils] Layout PDF error: $e');
      }
      return false;
    }
  }

  /// Exports and shares PDF document via system share sheet
  static Future<bool> sharePdfBytes(
    Uint8List bytes, {
    String filename = 'Vertex_Document.pdf',
    String? subject,
  }) async {
    try {
      return await Printing.sharePdf(
        bytes: bytes,
        filename: filename,
        subject: subject,
      );
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[PrintUtils] Share PDF error: $e');
      }
      return false;
    }
  }
}
