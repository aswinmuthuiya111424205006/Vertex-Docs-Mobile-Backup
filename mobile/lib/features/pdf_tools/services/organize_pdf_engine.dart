import 'dart:io';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'local_pdf_service.dart';

/// Comprehensive metadata and validation model for a PDF page in the organizer
class OrganizePageDetail {
  final int index;
  final int originalPageIndex;
  final double width;
  final double height;
  final int rotation;
  final bool isDeleted;
  final bool isDuplicate;

  const OrganizePageDetail({
    required this.index,
    required this.originalPageIndex,
    required this.width,
    required this.height,
    required this.rotation,
    required this.isDeleted,
    required this.isDuplicate,
  });

  bool get isLandscape => width > height;
}

/// Dedicated processing engine for PDF page organization, rotation, duplication,
/// reordering, and selective removal.
class OrganizePdfEngine {
  /// Analyzes a PDF file and returns details for each page
  static Future<List<OrganizePageDetail>> inspectPages(File file) async {
    final bytes = file.existsSync() ? file.readAsBytesSync() : await file.readAsBytes();
    final sf.PdfDocument doc = sf.PdfDocument(inputBytes: bytes);
    final count = doc.pages.count;

    final List<OrganizePageDetail> result = [];
    for (int i = 0; i < count; i++) {
      final page = doc.pages[i];
      final size = page.size;
      int rot = 0;
      switch (page.rotation) {
        case sf.PdfPageRotateAngle.rotateAngle90:
          rot = 90;
          break;
        case sf.PdfPageRotateAngle.rotateAngle180:
          rot = 180;
          break;
        case sf.PdfPageRotateAngle.rotateAngle270:
          rot = 270;
          break;
        case sf.PdfPageRotateAngle.rotateAngle0:
          rot = 0;
          break;
      }

      result.add(OrganizePageDetail(
        index: i,
        originalPageIndex: i,
        width: size.width,
        height: size.height,
        rotation: rot,
        isDeleted: false,
        isDuplicate: false,
      ));
    }
    doc.dispose();
    return result;
  }

  /// Executes page organization with verified disk persistence and rotation checks
  static Future<LocalPdfResult> process({
    required File file,
    required List<OrganizePageItem> pages,
    String? outputTitle,
    void Function(double progress, String step)? onProgress,
  }) async {
    onProgress?.call(0.1, 'Analyzing document structure...');
    final result = await LocalPdfService.organizePdf(
      file: file,
      pages: pages,
      outputTitle: outputTitle,
    );
    onProgress?.call(1.0, 'Organization complete.');
    return result;
  }
}
