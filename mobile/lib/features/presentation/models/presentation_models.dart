import 'dart:typed_data';
import 'dart:ui';

/// Operating mode for the PowerPoint presentation experience.
enum PresentationMode { view, edit, slideshow }

/// Supported slide transition effects.
enum SlideTransitionType {
  none,
  fade,
  push,
  wipe;

  String get label => switch (this) {
    SlideTransitionType.none => 'None',
    SlideTransitionType.fade => 'Fade',
    SlideTransitionType.push => 'Push',
    SlideTransitionType.wipe => 'Wipe',
  };
}

/// Built-in slide layouts.
enum SlideLayoutType {
  title,
  titleAndContent,
  twoContent,
  blank;

  String get label => switch (this) {
    SlideLayoutType.title => 'Title Slide',
    SlideLayoutType.titleAndContent => 'Title & Content',
    SlideLayoutType.twoContent => 'Two Content',
    SlideLayoutType.blank => 'Blank',
  };
}

/// Type of object placed on a presentation slide.
enum SlideObjectType { textBox, image, shape, table }

/// Geometric shape variants.
enum SlideShapeKind {
  rectangle,
  roundedRect,
  ellipse,
  line,
  arrow;

  String get label => switch (this) {
    SlideShapeKind.rectangle => 'Rectangle',
    SlideShapeKind.roundedRect => 'Rounded Rect',
    SlideShapeKind.ellipse => 'Circle / Oval',
    SlideShapeKind.line => 'Line',
    SlideShapeKind.arrow => 'Arrow',
  };
}

/// A single editable object on a slide (coordinates are in logical slide points).
class SlideObject {
  final String id;
  final SlideObjectType type;
  final double x;
  final double y;
  final double width;
  final double height;
  final double rotationDeg;

  // Text properties
  final String text;
  final String fontFamily;
  final double fontSize;
  final bool bold;
  final bool italic;
  final bool underline;
  final Color textColor;
  final TextAlign textAlign;
  final bool bulleted;
  final double lineSpacing;
  final bool isTitle;

  // Shape properties
  final SlideShapeKind shapeKind;
  final Color? fillColor;
  final Color borderColor;
  final double borderWidth;

  // Image properties
  final Uint8List? imageBytes;
  final String? imageExt;
  final String? imageRelPath;

  // Table properties
  final List<List<String>> tableRows;

  const SlideObject({
    required this.id,
    required this.type,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.rotationDeg = 0.0,
    this.text = '',
    this.fontFamily = 'Calibri',
    this.fontSize = 18.0,
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.textColor = const Color(0xFF111827),
    this.textAlign = TextAlign.left,
    this.bulleted = false,
    this.lineSpacing = 1.2,
    this.isTitle = false,
    this.shapeKind = SlideShapeKind.rectangle,
    this.fillColor,
    this.borderColor = const Color(0xFF1B4332),
    this.borderWidth = 1.5,
    this.imageBytes,
    this.imageExt,
    this.imageRelPath,
    this.tableRows = const [],
  });

  SlideObject copyWith({
    String? id,
    SlideObjectType? type,
    double? x,
    double? y,
    double? width,
    double? height,
    double? rotationDeg,
    String? text,
    String? fontFamily,
    double? fontSize,
    bool? bold,
    bool? italic,
    bool? underline,
    Color? textColor,
    TextAlign? textAlign,
    bool? bulleted,
    double? lineSpacing,
    bool? isTitle,
    SlideShapeKind? shapeKind,
    Color? fillColor,
    bool clearFillColor = false,
    Color? borderColor,
    double? borderWidth,
    Uint8List? imageBytes,
    String? imageExt,
    String? imageRelPath,
    List<List<String>>? tableRows,
  }) {
    return SlideObject(
      id: id ?? this.id,
      type: type ?? this.type,
      x: x ?? this.x,
      y: y ?? this.y,
      width: width ?? this.width,
      height: height ?? this.height,
      rotationDeg: rotationDeg ?? this.rotationDeg,
      text: text ?? this.text,
      fontFamily: fontFamily ?? this.fontFamily,
      fontSize: fontSize ?? this.fontSize,
      bold: bold ?? this.bold,
      italic: italic ?? this.italic,
      underline: underline ?? this.underline,
      textColor: textColor ?? this.textColor,
      textAlign: textAlign ?? this.textAlign,
      bulleted: bulleted ?? this.bulleted,
      lineSpacing: lineSpacing ?? this.lineSpacing,
      isTitle: isTitle ?? this.isTitle,
      shapeKind: shapeKind ?? this.shapeKind,
      fillColor: clearFillColor ? null : (fillColor ?? this.fillColor),
      borderColor: borderColor ?? this.borderColor,
      borderWidth: borderWidth ?? this.borderWidth,
      imageBytes: imageBytes ?? this.imageBytes,
      imageExt: imageExt ?? this.imageExt,
      imageRelPath: imageRelPath ?? this.imageRelPath,
      tableRows: tableRows ?? this.tableRows,
    );
  }
}

/// Represents a single slide in a presentation.
class PresentationSlide {
  final String id;
  final SlideLayoutType layout;
  final Color backgroundColor;
  final SlideTransitionType transition;
  final bool isHidden;
  final List<SlideObject> objects;

  const PresentationSlide({
    required this.id,
    this.layout = SlideLayoutType.titleAndContent,
    this.backgroundColor = const Color(0xFFFFFFFF),
    this.transition = SlideTransitionType.none,
    this.isHidden = false,
    this.objects = const [],
  });

  String get displayTitle {
    for (final o in objects) {
      if (o.type == SlideObjectType.textBox && o.text.trim().isNotEmpty) {
        return o.text.trim().split('\n').first;
      }
    }
    return 'Untitled Slide';
  }

  PresentationSlide copyWith({
    String? id,
    SlideLayoutType? layout,
    Color? backgroundColor,
    SlideTransitionType? transition,
    bool? isHidden,
    List<SlideObject>? objects,
  }) {
    return PresentationSlide(
      id: id ?? this.id,
      layout: layout ?? this.layout,
      backgroundColor: backgroundColor ?? this.backgroundColor,
      transition: transition ?? this.transition,
      isHidden: isHidden ?? this.isHidden,
      objects: objects ?? this.objects,
    );
  }

  PresentationSlide deepCopy() {
    return PresentationSlide(
      id: id,
      layout: layout,
      backgroundColor: backgroundColor,
      transition: transition,
      isHidden: isHidden,
      objects: objects
          .map(
            (o) => o.copyWith(
              tableRows: o.tableRows.map((r) => List<String>.from(r)).toList(),
            ),
          )
          .toList(),
    );
  }
}

/// Complete presentation deck model.
class PresentationDeck {
  final String fileName;
  final String sourceFormat; // 'pptx' | 'ppt'
  final double slideWidth;
  final double slideHeight;
  final List<PresentationSlide> slides;
  int activeSlideIndex;
  final Uint8List? originalArchiveBytes;

  PresentationDeck({
    required this.fileName,
    required this.sourceFormat,
    this.slideWidth = 960.0,
    this.slideHeight = 540.0,
    required this.slides,
    this.activeSlideIndex = 0,
    this.originalArchiveBytes,
  });

  double get aspectRatio =>
      slideHeight > 0 ? slideWidth / slideHeight : (16.0 / 9.0);

  PresentationSlide get activeSlide =>
      slides[activeSlideIndex.clamp(0, slides.length - 1)];

  PresentationDeck deepCopy() {
    return PresentationDeck(
      fileName: fileName,
      sourceFormat: sourceFormat,
      slideWidth: slideWidth,
      slideHeight: slideHeight,
      slides: slides.map((s) => s.deepCopy()).toList(),
      activeSlideIndex: activeSlideIndex,
      originalArchiveBytes: originalArchiveBytes,
    );
  }
}
