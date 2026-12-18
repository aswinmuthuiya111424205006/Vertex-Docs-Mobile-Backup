import 'dart:ui';

/// Supported types of PDF annotations in Vertex Docs Mobile.
enum PdfAnnotationType {
  highlight,
  underline,
  strikeOut,
  pen,
  arrow,
  rectangle,
  circle,
  line,
  stickyNote,
}

/// Represents an individual annotation on a specific PDF page.
class PdfAnnotationItem {
  final String id;
  final PdfAnnotationType type;
  final int pageNumber; // 1-based index
  final Rect rect; // PDF coordinate space (points, 72 DPI)
  final List<Offset> points; // For freehand ink or line endpoints
  final Color color;
  final double strokeWidth;
  final double opacity;
  final String? text; // For sticky notes, comments, or extracted text
  final String? author;
  final DateTime createdAt;

  const PdfAnnotationItem({
    required this.id,
    required this.type,
    required this.pageNumber,
    required this.rect,
    this.points = const [],
    this.color = const Color(0xFFFFD54F), // default amber highlight
    this.strokeWidth = 2.0,
    this.opacity = 1.0,
    this.text,
    this.author,
    required this.createdAt,
  });

  PdfAnnotationItem copyWith({
    String? id,
    PdfAnnotationType? type,
    int? pageNumber,
    Rect? rect,
    List<Offset>? points,
    Color? color,
    double? strokeWidth,
    double? opacity,
    String? text,
    String? author,
    DateTime? createdAt,
  }) {
    return PdfAnnotationItem(
      id: id ?? this.id,
      type: type ?? this.type,
      pageNumber: pageNumber ?? this.pageNumber,
      rect: rect ?? this.rect,
      points: points ?? this.points,
      color: color ?? this.color,
      strokeWidth: strokeWidth ?? this.strokeWidth,
      opacity: opacity ?? this.opacity,
      text: text ?? this.text,
      author: author ?? this.author,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type.name,
    'pageNumber': pageNumber,
    'left': rect.left,
    'top': rect.top,
    'width': rect.width,
    'height': rect.height,
    'points': points.map((p) => {'x': p.dx, 'y': p.dy}).toList(),
    'color': color.toARGB32(),
    'strokeWidth': strokeWidth,
    'opacity': opacity,
    'text': text,
    'author': author,
    'createdAt': createdAt.toIso8601String(),
  };

  factory PdfAnnotationItem.fromJson(Map<String, dynamic> json) {
    return PdfAnnotationItem(
      id: json['id'] as String,
      type: PdfAnnotationType.values.firstWhere(
        (e) => e.name == json['type'],
        orElse: () => PdfAnnotationType.highlight,
      ),
      pageNumber: json['pageNumber'] as int? ?? 1,
      rect: Rect.fromLTWH(
        (json['left'] as num).toDouble(),
        (json['top'] as num).toDouble(),
        (json['width'] as num).toDouble(),
        (json['height'] as num).toDouble(),
      ),
      points:
          (json['points'] as List<dynamic>?)
              ?.map(
                (pt) => Offset(
                  (pt['x'] as num).toDouble(),
                  (pt['y'] as num).toDouble(),
                ),
              )
              .toList() ??
          const [],
      color: Color(json['color'] as int? ?? 0xFFFFD54F),
      strokeWidth: (json['strokeWidth'] as num?)?.toDouble() ?? 2.0,
      opacity: (json['opacity'] as num?)?.toDouble() ?? 1.0,
      text: json['text'] as String?,
      author: json['author'] as String?,
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
    );
  }
}

/// Converts coordinates between rendered canvas space, zoomed viewport space,
/// and PDF-page-relative point space (72 DPI, top-left origin).
class PdfCoordinateTransform {
  static const Size defaultA4PageSize = Size(595.0, 842.0);

  /// Returns a valid non-zero PDF page size, falling back to A4.
  static Size safePageSize(Size? pageSize) {
    if (pageSize == null || pageSize.width <= 0 || pageSize.height <= 0) {
      return defaultA4PageSize;
    }
    return pageSize;
  }

  /// Maps a point in rendered [canvasSize] coordinates to PDF page coordinates.
  static Offset canvasToPdf(Offset canvasPos, Size canvasSize, Size pageSize) {
    final safePage = safePageSize(pageSize);
    if (canvasSize.width <= 0 || canvasSize.height <= 0) {
      return Offset.zero;
    }
    final pdfX = ((canvasPos.dx / canvasSize.width) * safePage.width).clamp(
      0.0,
      safePage.width,
    );
    final pdfY = ((canvasPos.dy / canvasSize.height) * safePage.height).clamp(
      0.0,
      safePage.height,
    );
    return Offset(pdfX, pdfY);
  }

  /// Maps a point in PDF page coordinates to rendered [canvasSize] coordinates.
  static Offset pdfToCanvas(Offset pdfPos, Size canvasSize, Size pageSize) {
    final safePage = safePageSize(pageSize);
    if (canvasSize.width <= 0 || canvasSize.height <= 0) {
      return Offset.zero;
    }
    final cx = (pdfPos.dx / safePage.width) * canvasSize.width;
    final cy = (pdfPos.dy / safePage.height) * canvasSize.height;
    return Offset(cx, cy);
  }

  /// Maps a rectangle in PDF page coordinates to rendered [canvasSize] coordinates.
  static Rect rectPdfToCanvas(Rect pdfRect, Size canvasSize, Size pageSize) {
    final safePage = safePageSize(pageSize);
    if (canvasSize.width <= 0 || canvasSize.height <= 0) {
      return Rect.zero;
    }
    final scaleX = canvasSize.width / safePage.width;
    final scaleY = canvasSize.height / safePage.height;
    return Rect.fromLTWH(
      pdfRect.left * scaleX,
      pdfRect.top * scaleY,
      pdfRect.width * scaleX,
      pdfRect.height * scaleY,
    );
  }

  /// Maps a rectangle in rendered [canvasSize] coordinates to PDF page coordinates.
  static Rect rectCanvasToPdf(Rect canvasRect, Size canvasSize, Size pageSize) {
    final safePage = safePageSize(pageSize);
    if (canvasSize.width <= 0 || canvasSize.height <= 0) {
      return Rect.zero;
    }
    final scaleX = safePage.width / canvasSize.width;
    final scaleY = safePage.height / canvasSize.height;
    return Rect.fromLTWH(
      canvasRect.left * scaleX,
      canvasRect.top * scaleY,
      canvasRect.width * scaleX,
      canvasRect.height * scaleY,
    );
  }

  /// Maps a zoomed/panned screen point to rendered canvas space using [zoom] and [panOffset].
  static Offset zoomedScreenToCanvas(
    Offset screenPos, {
    required double zoom,
    Offset panOffset = Offset.zero,
  }) {
    final safeZoom = zoom <= 0 ? 1.0 : zoom;
    return Offset(
      (screenPos.dx - panOffset.dx) / safeZoom,
      (screenPos.dy - panOffset.dy) / safeZoom,
    );
  }

  /// Maps a rendered canvas point to zoomed/panned screen space.
  static Offset canvasToZoomedScreen(
    Offset canvasPos, {
    required double zoom,
    Offset panOffset = Offset.zero,
  }) {
    final safeZoom = zoom <= 0 ? 1.0 : zoom;
    return Offset(
      canvasPos.dx * safeZoom + panOffset.dx,
      canvasPos.dy * safeZoom + panOffset.dy,
    );
  }
}
