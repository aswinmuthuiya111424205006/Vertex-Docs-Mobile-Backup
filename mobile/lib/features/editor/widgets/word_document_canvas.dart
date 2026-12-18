import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/jm_editor_theme.dart';
import '../controllers/rich_paragraph_controller.dart';
import '../models/docx_document_model.dart';

class WordDocumentCanvas extends StatefulWidget {
  final DocxDocument document;
  final WordEditorMode mode;
  final bool isPageView;
  final double zoomScale;
  final String? activeBlockId;
  final String searchQuery;
  final String? activeSearchBlockId;

  final RichParagraphController Function(DocxParagraphBlock block)
  controllerForBlock;
  final FocusNode Function(String blockId) focusNodeForBlock;

  final ValueChanged<String> onBlockFocused;
  final void Function(String blockId, List<DocxRun> runs)
  onParagraphRunsChanged;
  final ValueChanged<String> onParagraphSubmitted;
  final ValueChanged<String> onBackspaceAtStart;
  final void Function(String tableId, int row, int col, String text)
  onTableCellChanged;
  final ValueChanged<String> onAddTableRow;
  final ValueChanged<String> onDeleteBlock;
  final void Function(String imageId, double widthPt, double heightPt)
  onResizeImage;
  final void Function(String imageId, DocxAlignment alignment) onAlignImage;
  final ValueChanged<String>? onOpenHyperlink;
  final ValueChanged<double>? onZoomScaleChanged;
  final void Function(double fitWidthScale, double fitPageScale)?
  onViewportScalesChanged;
  final TextEditingController Function(
    String tableId,
    int row,
    int col,
    String text,
  )?
  controllerForTableCell;

  const WordDocumentCanvas({
    super.key,
    required this.document,
    required this.mode,
    required this.isPageView,
    required this.zoomScale,
    required this.activeBlockId,
    required this.searchQuery,
    required this.activeSearchBlockId,
    required this.controllerForBlock,
    required this.focusNodeForBlock,
    required this.onBlockFocused,
    required this.onParagraphRunsChanged,
    required this.onParagraphSubmitted,
    required this.onBackspaceAtStart,
    required this.onTableCellChanged,
    required this.onAddTableRow,
    required this.onDeleteBlock,
    required this.onResizeImage,
    required this.onAlignImage,
    this.onOpenHyperlink,
    this.onZoomScaleChanged,
    this.onViewportScalesChanged,
    this.controllerForTableCell,
  });

  /// Splits [document.blocks] into logical pages based on explicit
  /// [DocxPageBreakBlock]s, `pageBreakBefore`, and estimated vertical height
  /// against [DocxPageSettings.contentHeightPt].
  static List<List<DocxBlock>> paginateBlocks(DocxDocument doc) {
    final maxH = doc.pageSettings.contentHeightPt;
    final pages = <List<DocxBlock>>[];
    var current = <DocxBlock>[];
    double usedH = 0.0;

    for (final block in doc.blocks) {
      if (block is DocxPageBreakBlock) {
        current.add(block);
        pages.add(current);
        current = <DocxBlock>[];
        usedH = 0.0;
        continue;
      }

      if (block is DocxParagraphBlock &&
          block.pageBreakBefore &&
          current.isNotEmpty) {
        pages.add(current);
        current = <DocxBlock>[];
        usedH = 0.0;
      }

      final estH = _estimateBlockHeight(block, doc);
      if (current.isNotEmpty && usedH + estH > maxH) {
        pages.add(current);
        current = <DocxBlock>[];
        usedH = 0.0;
      }
      current.add(block);
      usedH += estH;
    }

    if (current.isNotEmpty || pages.isEmpty) {
      pages.add(current);
    }
    return pages;
  }

  static double _estimateBlockHeight(DocxBlock block, DocxDocument doc) {
    final contentWidth = doc.pageSettings.contentWidthPt;
    if (block is DocxParagraphBlock) {
      double maxFontSize = block.hasResolvedHeadingStyle
          ? doc.defaultFontSize
          : (block.headingLevel > 0 ? 18.0 : doc.defaultFontSize);
      for (final run in block.runs) {
        if (run.fontSize != null && run.fontSize! > maxFontSize) {
          maxFontSize = run.fontSize!;
        }
      }
      final avgCharWidth = (maxFontSize * 0.52).clamp(4.0, 22.0);
      final effectiveW =
          (contentWidth - (block.indentLeftPt ?? (block.indentLevel * 18.0)))
              .clamp(120.0, contentWidth);
      final charsPerLine = (effectiveW / avgCharWidth).clamp(16.0, 160.0);

      final rawLines = block.plainText.split('\n');
      int totalVisualLines = 0;
      for (final line in rawLines) {
        totalVisualLines += math.max(1, (line.length / charsPerLine).ceil());
      }
      totalVisualLines = totalVisualLines.clamp(1, 80);

      return totalVisualLines * maxFontSize * block.lineSpacing * 1.25 +
          block.spaceBeforePt +
          block.spaceAfterPt +
          4.0;
    }
    if (block is DocxTableBlock) {
      double total = 16.0;
      for (final row in block.rows) {
        int maxLines = 1;
        for (final cell in row) {
          final lines = math.max(
            cell.paragraphs.length,
            (cell.plainText.length / 22.0).ceil(),
          );
          if (lines > maxLines) maxLines = lines;
        }
        total += (maxLines * 16.0) + 14.0;
      }
      return total;
    }
    if (block is DocxImageBlock) {
      return block.heightPt + 20.0;
    }
    return 32.0;
  }

  @override
  State<WordDocumentCanvas> createState() => _WordDocumentCanvasState();
}

class _WordDocumentCanvasState extends State<WordDocumentCanvas>
    with SingleTickerProviderStateMixin {
  final ScrollController _verticalController = ScrollController();
  final ScrollController _horizontalController = ScrollController();

  // Multi-touch pinch & double-tap zoom state
  final Map<int, Offset> _activePointers = {};
  double? _pinchStartDistance;
  double _pinchStartScale = 1.0;
  Offset? _doubleTapPosition;
  double _lastReportedFitWidth = -1;
  double _lastReportedFitPage = -1;

  late final AnimationController _zoomAnimController;
  Animation<double>? _zoomAnimation;

  @override
  void initState() {
    super.initState();
    _zoomAnimController =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 210),
        )..addListener(() {
          final anim = _zoomAnimation;
          if (anim != null && widget.onZoomScaleChanged != null) {
            widget.onZoomScaleChanged!(anim.value.clamp(0.5, 3.0));
          }
        });
  }

  @override
  void didUpdateWidget(covariant WordDocumentCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.zoomScale <= 1.03 && oldWidget.zoomScale > 1.03) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _horizontalController.hasClients &&
            _horizontalController.offset != 0.0) {
          _horizontalController.jumpTo(0.0);
        }
      });
    }
  }

  @override
  void dispose() {
    _zoomAnimController.dispose();
    _verticalController.dispose();
    _horizontalController.dispose();
    super.dispose();
  }

  void _animateZoomTo(double targetScale, {Offset? focalLocal}) {
    final target = targetScale.clamp(0.5, 3.0);
    final start = widget.zoomScale.clamp(0.5, 3.0);
    if ((target - start).abs() < 0.01) {
      widget.onZoomScaleChanged?.call(target);
      return;
    }
    _zoomAnimation = Tween<double>(begin: start, end: target).animate(
      CurvedAnimation(parent: _zoomAnimController, curve: Curves.easeOutCubic),
    );
    _zoomAnimController.forward(from: 0.0);

    if (focalLocal != null && target > start) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final ratio = target / start;
        if (_horizontalController.hasClients &&
            _horizontalController.position.maxScrollExtent > 0) {
          final desiredX =
              ((_horizontalController.offset + focalLocal.dx) * ratio -
                      focalLocal.dx)
                  .clamp(0.0, _horizontalController.position.maxScrollExtent);
          _horizontalController.jumpTo(desiredX);
        }
        if (_verticalController.hasClients &&
            _verticalController.position.maxScrollExtent > 0) {
          final desiredY =
              ((_verticalController.offset + focalLocal.dy) * ratio -
                      focalLocal.dy)
                  .clamp(0.0, _verticalController.position.maxScrollExtent);
          _verticalController.jumpTo(desiredY);
        }
      });
    }
  }

  void _handleDoubleTap() {
    if (widget.mode != WordEditorMode.reading) return;
    final nextZoom = widget.zoomScale > 1.25 ? 1.0 : 2.0;
    _animateZoomTo(nextZoom, focalLocal: _doubleTapPosition);
  }

  void _onPointerDown(PointerDownEvent event) {
    _activePointers[event.pointer] = event.position;
    if (_activePointers.length == 2) {
      _zoomAnimController.stop();
      final pts = _activePointers.values.toList();
      _pinchStartDistance = (pts[0] - pts[1]).distance;
      _pinchStartScale = widget.zoomScale;
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_activePointers.containsKey(event.pointer)) return;
    _activePointers[event.pointer] = event.position;
    if (_activePointers.length == 2 &&
        _pinchStartDistance != null &&
        _pinchStartDistance! > 12.0 &&
        widget.onZoomScaleChanged != null) {
      final pts = _activePointers.values.toList();
      final currentDist = (pts[0] - pts[1]).distance;
      final nextScale =
          (_pinchStartScale * (currentDist / _pinchStartDistance!)).clamp(
            0.5,
            3.0,
          );
      if ((nextScale - widget.zoomScale).abs() >= 0.008) {
        widget.onZoomScaleChanged!(nextScale);
      }
    }
  }

  void _onPointerUpOrCancel(PointerEvent event) {
    _activePointers.remove(event.pointer);
    if (_activePointers.length < 2) {
      _pinchStartDistance = null;
    }
  }

  /// Computes formatted bullet / numbered list prefix strings per paragraph ID
  /// respecting separate OOXML `numId` streams, `ilvl` hierarchy, `listStart`,
  /// and OOXML `numFmt` (`decimal`, `lowerLetter`, `upperLetter`, `lowerRoman`,
  /// `upperRoman`, `bullet`).
  Map<String, String> _computeListMarkers(List<DocxBlock> blocks) {
    final markers = <String, String>{};
    final countersByNumId = <String, Map<int, int>>{};
    String? prevNumId;
    int prevLevel = -1;

    for (final b in blocks) {
      if (b is! DocxParagraphBlock || b.listType == DocxListType.none) {
        prevNumId = null;
        prevLevel = -1;
        continue;
      }

      if (b.listType == DocxListType.bullet) {
        final rawTemplate = (b.listMarker ?? '').trim();
        String bulletChar;
        if (rawTemplate.isNotEmpty &&
            !rawTemplate.contains('%') &&
            rawTemplate.runes.length == 1) {
          final cp = rawTemplate.runes.first;
          // Map common Wingdings/Symbol private-use bullets cleanly
          if (cp >= 0xF000) {
            bulletChar = switch (b.indentLevel % 3) {
              0 => '•',
              1 => '◦',
              _ => '▪',
            };
          } else {
            bulletChar = rawTemplate;
          }
        } else {
          bulletChar = switch (b.indentLevel % 3) {
            0 => '•',
            1 => '◦',
            _ => '▪',
          };
        }
        markers[b.id] = '$bulletChar ';
        prevNumId = null;
        prevLevel = -1;
        continue;
      }

      // Numbered list item
      final streamKey = b.numId ?? '__implicit_numbered__';
      final lvl = b.indentLevel.clamp(0, 8);
      if (prevNumId != streamKey && b.numId == null) {
        countersByNumId.remove(streamKey);
      }
      final levelMap = countersByNumId.putIfAbsent(streamKey, () => {});
      if (prevLevel > lvl) {
        levelMap.removeWhere((k, _) => k > lvl);
      }
      final current = levelMap.containsKey(lvl)
          ? levelMap[lvl]! + 1
          : b.listStart;
      levelMap[lvl] = current;

      final formatted = _formatCounterValue(current, b.listFormat ?? 'decimal');
      final template = (b.listMarker ?? '').trim();
      String resolved;
      if (template.contains('%')) {
        resolved = template.replaceAllMapped(RegExp(r'%(\d+)'), (m) {
          final targetIdx = (int.tryParse(m.group(1) ?? '1') ?? 1) - 1;
          final targetVal = levelMap[targetIdx] ?? current;
          return targetIdx == lvl ? formatted : '$targetVal';
        });
      } else {
        resolved = '$formatted.';
      }
      markers[b.id] = '$resolved ';
      prevNumId = streamKey;
      prevLevel = lvl;
    }

    return markers;
  }

  static String _formatCounterValue(int n, String fmt) {
    switch (fmt) {
      case 'lowerLetter':
        return _toAlpha(n, uppercase: false);
      case 'upperLetter':
        return _toAlpha(n, uppercase: true);
      case 'lowerRoman':
        return _toRoman(n).toLowerCase();
      case 'upperRoman':
        return _toRoman(n);
      default:
        return '$n';
    }
  }

  static String _toAlpha(int n, {required bool uppercase}) {
    if (n <= 0) return '$n';
    final code = 'a'.codeUnitAt(0) + ((n - 1) % 26);
    final ch = String.fromCharCode(code);
    return uppercase ? ch.toUpperCase() : ch;
  }

  static String _toRoman(int n) {
    if (n <= 0 || n > 3999) return '$n';
    const values = [1000, 900, 500, 400, 100, 90, 50, 40, 10, 9, 5, 4, 1];
    const numerals = [
      'M',
      'CM',
      'D',
      'CD',
      'C',
      'XC',
      'L',
      'XL',
      'X',
      'IX',
      'V',
      'IV',
      'I',
    ];
    var rem = n;
    final sb = StringBuffer();
    for (int i = 0; i < values.length; i++) {
      while (rem >= values[i]) {
        sb.write(numerals[i]);
        rem -= values[i];
      }
    }
    return sb.toString();
  }

  @override
  Widget build(BuildContext context) {
    final ps = widget.document.pageSettings;
    final pages = widget.isPageView
        ? WordDocumentCanvas.paginateBlocks(widget.document)
        : [widget.document.blocks];
    final totalPages = pages.length;
    final markers = _computeListMarkers(widget.document.blocks);
    final zoom = widget.zoomScale.clamp(0.5, 3.0);

    return Container(
      // Neutral light-grey document reader surface (Microsoft Word style)
      color: const Color(0xFFE5E7EB),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final viewportW = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : MediaQuery.of(context).size.width;
          final viewportH = constraints.maxHeight.isFinite
              ? constraints.maxHeight
              : MediaQuery.of(context).size.height;

          final baseCardW = (viewportW - 24).clamp(
            math.min(280.0, viewportW),
            ps.effectiveWidthPt,
          );
          final baseScaleFactor = baseCardW / ps.effectiveWidthPt;
          final basePageH = widget.isPageView
              ? ps.effectiveHeightPt * baseScaleFactor
              : 420.0;

          final rawFitWidth = ((viewportW - 20) / baseCardW).clamp(0.5, 3.0);
          final fitWidthScale = (rawFitWidth - 1.0).abs() <= 0.03
              ? 1.0
              : rawFitWidth;
          final fitPageScale = math
              .min(
                (viewportW - 24) / baseCardW,
                (viewportH - 36) / math.max(1.0, basePageH),
              )
              .clamp(0.5, 2.0);

          if (widget.onViewportScalesChanged != null &&
              ((fitWidthScale - _lastReportedFitWidth).abs() > 0.01 ||
                  (fitPageScale - _lastReportedFitPage).abs() > 0.01)) {
            _lastReportedFitWidth = fitWidthScale;
            _lastReportedFitPage = fitPageScale;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                widget.onViewportScalesChanged?.call(
                  fitWidthScale,
                  fitPageScale,
                );
              }
            });
          }

          final Widget pageColumn = Container(
            width: viewportW,
            padding: EdgeInsets.fromLTRB(
              12,
              16,
              12,
              widget.mode == WordEditorMode.reading ? 84 : 28,
            ),
            child: Column(
              children: [
                for (int pageIdx = 0; pageIdx < pages.length; pageIdx++)
                  _buildPageCard(
                    context,
                    viewportW: viewportW,
                    pageNumber: pageIdx + 1,
                    totalPages: totalPages,
                    blocks: pages[pageIdx],
                    ps: ps,
                    markers: markers,
                  ),
              ],
            ),
          );

          final Widget themedPageColumn = widget.mode == WordEditorMode.editing
              ? Theme(
                  data: Theme.of(context).copyWith(
                    inputDecorationTheme: const InputDecorationTheme(
                      filled: false,
                      fillColor: Colors.transparent,
                      isDense: true,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      disabledBorder: InputBorder.none,
                      errorBorder: InputBorder.none,
                      focusedErrorBorder: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                  child: pageColumn,
                )
              : pageColumn;

          final zoomedContent = zoom == 1.0
              ? themedPageColumn
              : Align(
                  alignment: Alignment.topLeft,
                  widthFactor: zoom,
                  heightFactor: zoom,
                  child: Transform.scale(
                    scale: zoom,
                    alignment: Alignment.topLeft,
                    child: themedPageColumn,
                  ),
                );

          return Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: _onPointerDown,
            onPointerMove: _onPointerMove,
            onPointerUp: _onPointerUpOrCancel,
            onPointerCancel: _onPointerUpOrCancel,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onDoubleTapDown: widget.mode == WordEditorMode.reading
                  ? (d) => _doubleTapPosition = d.localPosition
                  : null,
              onDoubleTap: widget.mode == WordEditorMode.reading
                  ? _handleDoubleTap
                  : null,
              child: SingleChildScrollView(
                controller: _verticalController,
                physics: _activePointers.length >= 2
                    ? const NeverScrollableScrollPhysics()
                    : null,
                child: SingleChildScrollView(
                  controller: _horizontalController,
                  scrollDirection: Axis.horizontal,
                  physics: zoom > 1.03
                      ? const ClampingScrollPhysics()
                      : const NeverScrollableScrollPhysics(),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minWidth: viewportW),
                    child: Center(child: zoomedContent),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildPageCard(
    BuildContext context, {
    required double viewportW,
    required int pageNumber,
    required int totalPages,
    required List<DocxBlock> blocks,
    required DocxPageSettings ps,
    required Map<String, String> markers,
  }) {
    final maxCardW = (viewportW - 24).clamp(280.0, ps.effectiveWidthPt);
    final scaleFactor = maxCardW / ps.effectiveWidthPt;
    final minCardH = widget.isPageView
        ? ps.effectiveHeightPt * scaleFactor
        : 420.0;

    final borderCol =
        DocxRun.parseHexColor(ps.pageBorderColorHex) ??
        JmEditorTheme.forestGreen;
    final borderWidth = switch (ps.pageBorderStyle) {
      DocxBorderStyle.none => 0.0,
      DocxBorderStyle.single => 1.0,
      DocxBorderStyle.doubleLine => 2.0,
      DocxBorderStyle.thick => 3.0,
    };

    final resolvedHeader = widget.document.headerText
        .replaceAll('{page}', '$pageNumber')
        .replaceAll('{total}', '$totalPages');

    final bool hasRealFooter =
        widget.document.footerText.trim().isNotEmpty ||
        widget.document.showPageNumbers;
    final rawFooter = widget.document.footerText.trim().isNotEmpty
        ? widget.document.footerText
        : (widget.document.showPageNumbers ? 'Page {page} of {total}' : '');
    final resolvedFooter = rawFooter
        .replaceAll('{page}', '$pageNumber')
        .replaceAll('{total}', '$totalPages');

    final padLeft = (ps.marginLeftPt * scaleFactor).clamp(14.0, 72.0);
    final padTop = (ps.marginTopPt * scaleFactor).clamp(16.0, 64.0);
    final padRight = (ps.marginRightPt * scaleFactor).clamp(14.0, 72.0);
    final padBottom = (ps.marginBottomPt * scaleFactor).clamp(16.0, 64.0);
    final contentWidth = (maxCardW - padLeft - padRight).clamp(120.0, maxCardW);

    final headerColor =
        DocxRun.parseHexColor(widget.document.headerTextColorHex) ??
        const Color(0xFF475569);
    final footerColor =
        DocxRun.parseHexColor(widget.document.footerTextColorHex) ??
        const Color(0xFF475569);

    return Container(
      width: maxCardW,
      constraints: BoxConstraints(minHeight: minCardH),
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(2),
        border: borderWidth > 0
            ? Border.all(color: borderCol, width: borderWidth)
            : Border.all(color: const Color(0xFFD1D5DB), width: 0.75),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1E000000),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(padLeft, padTop, padRight, padBottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (resolvedHeader.trim().isNotEmpty) ...[
              Container(
                padding: const EdgeInsets.only(bottom: 6),
                margin: const EdgeInsets.only(bottom: 10),
                decoration: const BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: Color(0xFFE5E7EB), width: 0.6),
                  ),
                ),
                child: Text(
                  resolvedHeader,
                  textAlign: widget.document.headerAlignment.toFlutter(),
                  style: TextStyle(
                    fontSize: 9.5,
                    color: headerColor,
                    fontFamily: widget.document.defaultFontFamily,
                  ),
                ),
              ),
            ],
            for (final block in blocks)
              _buildBlockWidget(
                context,
                block,
                listMarker: markers[block.id] ?? '',
                contentWidth: contentWidth,
                scaleFactor: scaleFactor,
              ),
            if (hasRealFooter && resolvedFooter.trim().isNotEmpty) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.only(top: 6),
                decoration: const BoxDecoration(
                  border: Border(
                    top: BorderSide(color: Color(0xFFE5E7EB), width: 0.6),
                  ),
                ),
                child: Text(
                  resolvedFooter,
                  textAlign: widget.document.footerAlignment.toFlutter(),
                  style: TextStyle(
                    fontSize: 9.5,
                    color: footerColor,
                    fontFamily: widget.document.defaultFontFamily,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBlockWidget(
    BuildContext context,
    DocxBlock block, {
    required String listMarker,
    required double contentWidth,
    required double scaleFactor,
  }) {
    if (block is DocxParagraphBlock) {
      return _buildParagraphBlock(
        context,
        block,
        listMarker: listMarker,
        scaleFactor: scaleFactor,
      );
    }
    if (block is DocxTableBlock) {
      return _buildTableBlock(context, block, scaleFactor: scaleFactor);
    }
    if (block is DocxImageBlock) {
      return _buildImageBlock(context, block, contentWidth: contentWidth);
    }
    if (block is DocxPageBreakBlock) {
      return _buildPageBreakBlock(block);
    }
    if (block is DocxUnknownBlock) {
      if (widget.mode == WordEditorMode.reading) {
        return const SizedBox.shrink();
      }
      return Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFFCBD5E1)),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.extension_outlined,
              size: 16,
              color: Color(0xFF64748B),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${block.summaryLabel} (preserved on save)',
                style: const TextStyle(fontSize: 11, color: Color(0xFF475569)),
              ),
            ),
          ],
        ),
      );
    }
    return const SizedBox.shrink();
  }

  Widget _buildParagraphBlock(
    BuildContext context,
    DocxParagraphBlock block, {
    required String listMarker,
    required double scaleFactor,
  }) {
    // Compute horizontal indentation faithfully from OOXML twips (capped gently so
    // mobile screens never wrap down to 1 word per line)
    double leftIndent;
    if (block.indentLeftPt != null) {
      final raw = block.indentLeftPt! * scaleFactor.clamp(0.7, 1.0);
      if (block.listType != DocxListType.none &&
          block.firstLineIndentPt != null &&
          block.firstLineIndentPt! < 0) {
        leftIndent = math.max(
          0.0,
          raw + (block.firstLineIndentPt! * scaleFactor),
        );
      } else {
        leftIndent = raw;
      }
      leftIndent = leftIndent.clamp(0.0, 96.0);
    } else {
      leftIndent =
          (block.indentLevel * 18.0) +
          (block.listType != DocxListType.none ? 4.0 : 0.0);
    }
    final double rightIndent = (block.indentRightPt != null)
        ? (block.indentRightPt! * scaleFactor.clamp(0.7, 1.0)).clamp(0.0, 64.0)
        : 0.0;

    final paragraphBg = DocxRun.parseHexColor(block.backgroundColorHex);
    final bottomBorderCol = DocxRun.parseHexColor(block.bottomBorderColorHex);

    if (widget.mode == WordEditorMode.reading) {
      final isTitlePara = (block.styleId ?? '').toLowerCase() == 'title';
      final fallbackHeadingSize = isTitlePara
          ? 22.0
          : switch (block.headingLevel) {
              1 => 20.0,
              2 => 16.0,
              3 => 13.5,
              4 => 12.0,
              _ => widget.document.defaultFontSize,
            };
      final baseSize = block.hasResolvedHeadingStyle
          ? widget.document.defaultFontSize
          : fallbackHeadingSize;

      final spans = <InlineSpan>[];
      if (block.listType == DocxListType.none &&
          block.firstLineIndentPt != null &&
          block.firstLineIndentPt! > 1.0) {
        spans.add(
          WidgetSpan(
            child: SizedBox(
              width: (block.firstLineIndentPt! * scaleFactor).clamp(4.0, 48.0),
            ),
          ),
        );
      }

      spans.addAll(_buildRichTextSpans(block, baseSize: baseSize));

      final textWidget = SelectableText.rich(
        TextSpan(children: spans),
        textAlign: block.alignment.toFlutter(),
      );

      final firstRun = block.runs.isNotEmpty ? block.runs.first : null;
      final markerColor =
          DocxRun.parseHexColor(firstRun?.textColorHex) ??
          const Color(0xFF111827);
      final markerFontSize = firstRun?.fontSize ?? baseSize;
      final markerFontFamily =
          firstRun?.fontFamily ?? widget.document.defaultFontFamily;

      final Widget body = listMarker.isEmpty
          ? textWidget
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 18),
                  child: Text(
                    listMarker,
                    style: TextStyle(
                      fontFamily: markerFontFamily,
                      fontFamilyFallback:
                          RichParagraphController.resolveFontFallback(
                            markerFontFamily,
                          ),
                      fontSize: markerFontSize,
                      fontWeight: FontWeight.normal,
                      color: markerColor,
                      height: block.lineSpacing * 1.15,
                    ),
                  ),
                ),
                Expanded(child: textWidget),
              ],
            );

      return Container(
        margin: EdgeInsets.only(
          left: leftIndent,
          right: rightIndent,
          top: block.spaceBeforePt,
          bottom: block.spaceAfterPt,
        ),
        padding: paragraphBg != null
            ? const EdgeInsets.symmetric(horizontal: 6, vertical: 3)
            : (bottomBorderCol != null
                  ? const EdgeInsets.only(bottom: 4)
                  : EdgeInsets.zero),
        decoration: (paragraphBg != null || bottomBorderCol != null)
            ? BoxDecoration(
                color: paragraphBg,
                border: bottomBorderCol != null
                    ? Border(
                        bottom: BorderSide(color: bottomBorderCol, width: 1.0),
                      )
                    : null,
              )
            : null,
        child: body,
      );
    }

    // Editing mode: live RichParagraphController per paragraph block
    final controller = widget.controllerForBlock(block);
    controller.syncFromRuns(
      block.runs,
      headingLevel: block.headingLevel,
      hasResolvedHeadingStyle: block.hasResolvedHeadingStyle,
      defaultFontFamily: widget.document.defaultFontFamily,
      defaultFontSize: widget.document.defaultFontSize,
      searchQuery: widget.searchQuery,
      isActiveSearchBlock: widget.activeSearchBlockId == block.id,
    );
    final focusNode = widget.focusNodeForBlock(block.id);
    final isFocused = widget.activeBlockId == block.id;
    final firstRun = block.runs.isNotEmpty ? block.runs.first : null;
    final isTitlePara = (block.styleId ?? '').toLowerCase() == 'title';
    final fallbackHeadingSize = isTitlePara
        ? 22.0
        : switch (block.headingLevel) {
            1 => 20.0,
            2 => 16.0,
            3 => 13.5,
            4 => 12.0,
            _ => widget.document.defaultFontSize,
          };
    final baseSize = block.hasResolvedHeadingStyle
        ? widget.document.defaultFontSize
        : fallbackHeadingSize;
    final markerColor =
        DocxRun.parseHexColor(firstRun?.textColorHex) ??
        const Color(0xFF111827);
    final markerFontSize = firstRun?.fontSize ?? baseSize;
    final markerFontFamily =
        firstRun?.fontFamily ?? widget.document.defaultFontFamily;

    return Container(
      margin: EdgeInsets.only(
        left: leftIndent,
        right: rightIndent,
        top: block.spaceBeforePt,
        bottom: block.spaceAfterPt,
      ),
      padding: paragraphBg != null
          ? const EdgeInsets.symmetric(horizontal: 6, vertical: 3)
          : (bottomBorderCol != null
                ? const EdgeInsets.only(bottom: 4)
                : EdgeInsets.zero),
      decoration: BoxDecoration(
        color: paragraphBg,
        border: Border(
          left: isFocused
              ? const BorderSide(color: JmEditorTheme.emerald, width: 2.5)
              : BorderSide.none,
          bottom: bottomBorderCol != null
              ? BorderSide(color: bottomBorderCol, width: 1.0)
              : BorderSide.none,
        ),
      ),
      child: KeyboardListener(
        focusNode: FocusNode(skipTraversal: true),
        onKeyEvent: (event) {
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.backspace &&
              controller.selection.isCollapsed &&
              controller.selection.baseOffset == 0) {
            widget.onBackspaceAtStart(block.id);
          }
        },
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (listMarker.isNotEmpty)
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 18),
                child: Text(
                  listMarker,
                  style: TextStyle(
                    fontFamily: markerFontFamily,
                    fontFamilyFallback:
                        RichParagraphController.resolveFontFallback(
                          markerFontFamily,
                        ),
                    fontSize: markerFontSize,
                    fontWeight: FontWeight.normal,
                    color: markerColor,
                    height: block.lineSpacing * 1.15,
                  ),
                ),
              ),
            Expanded(
              child: Padding(
                padding: isFocused
                    ? const EdgeInsets.only(left: 6)
                    : EdgeInsets.zero,
                child: TextField(
                  key: ValueKey('para_field_${block.id}'),
                  controller: controller,
                  focusNode: focusNode,
                  maxLines: null,
                  keyboardType: TextInputType.text,
                  textInputAction: TextInputAction.next,
                  textAlign: block.alignment.toFlutter(),
                  style: TextStyle(
                    fontFamily: widget.document.defaultFontFamily,
                    fontFamilyFallback:
                        RichParagraphController.resolveFontFallback(
                          widget.document.defaultFontFamily,
                        ),
                    fontSize: baseSize,
                    color: const Color(0xFF111827),
                    height: block.lineSpacing * 1.15,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    errorBorder: InputBorder.none,
                    focusedErrorBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                    hintText:
                        (widget.document.blocks.length == 1 &&
                            block.id == widget.document.blocks.first.id &&
                            block.plainText.isEmpty)
                        ? 'Tap here to begin drafting your document...'
                        : '',
                    hintStyle: const TextStyle(color: Color(0xFF9CA3AF)),
                  ),
                  onTap: () => widget.onBlockFocused(block.id),
                  onChanged: (_) {
                    widget.onBlockFocused(block.id);
                    final updatedRuns = controller.reconcileTextChange();
                    widget.onParagraphRunsChanged(block.id, updatedRuns);
                  },
                  onSubmitted: (_) => widget.onParagraphSubmitted(block.id),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<TextSpan> _buildRichTextSpans(
    DocxParagraphBlock block, {
    required double baseSize,
  }) {
    final isTitlePara = (block.styleId ?? '').toLowerCase() == 'title';
    final bool forceFallbackBold =
        isTitlePara ||
        (block.headingLevel > 0 && !block.hasResolvedHeadingStyle);
    return block.runs.map((run) {
      final decs = <TextDecoration>[];
      if (run.underline || run.hyperlinkUrl != null) {
        decs.add(TextDecoration.underline);
      }
      if (run.strikethrough) decs.add(TextDecoration.lineThrough);
      final fg =
          DocxRun.parseHexColor(run.textColorHex) ??
          (run.hyperlinkUrl != null
              ? const Color(0xFF1D4ED8)
              : const Color(0xFF111827));
      final bg = DocxRun.parseHexColor(run.highlightColorHex);
      final effectiveFamily =
          run.fontFamily ?? widget.document.defaultFontFamily;

      return TextSpan(
        text: run.text,
        recognizer: (run.hyperlinkUrl != null && widget.onOpenHyperlink != null)
            ? (TapGestureRecognizer()
                ..onTap = () => widget.onOpenHyperlink!(run.hyperlinkUrl!))
            : null,
        style: TextStyle(
          fontFamily: effectiveFamily,
          fontFamilyFallback: RichParagraphController.resolveFontFallback(
            effectiveFamily,
          ),
          fontSize:
              (run.fontSize ?? baseSize) *
              (run.superscript || run.subscript ? 0.78 : 1.0),
          fontWeight: (run.bold || forceFallbackBold)
              ? FontWeight.bold
              : FontWeight.normal,
          fontStyle: run.italic ? FontStyle.italic : FontStyle.normal,
          decoration: decs.isEmpty
              ? TextDecoration.none
              : TextDecoration.combine(decs),
          color: fg,
          backgroundColor: bg,
          height: block.lineSpacing * 1.15,
        ),
      );
    }).toList();
  }

  Widget _buildTableBlock(
    BuildContext context,
    DocxTableBlock table, {
    required double scaleFactor,
  }) {
    if (table.rows.isEmpty) return const SizedBox.shrink();

    final maxCols = table.rows.fold<int>(
      0,
      (prev, r) => r.length > prev ? r.length : prev,
    );
    if (maxCols == 0) return const SizedBox.shrink();

    final borderCol =
        DocxRun.parseHexColor(table.borderColorHex) ?? const Color(0xFFCBD5E1);
    final tableBorder = table.showBorders
        ? TableBorder.all(color: borderCol, width: table.borderWidthPt)
        : const TableBorder();

    Map<int, TableColumnWidth>? columnWidths;
    if (table.columnWidthsPt != null &&
        table.columnWidthsPt!.length == maxCols) {
      columnWidths = {
        for (int i = 0; i < maxCols; i++)
          i: FlexColumnWidth(math.max(10.0, table.columnWidthsPt![i])),
      };
    }

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Table(
            border: tableBorder,
            columnWidths: columnWidths,
            defaultVerticalAlignment: TableCellVerticalAlignment.top,
            children: [
              for (int r = 0; r < table.rows.length; r++)
                TableRow(
                  children: [
                    for (int c = 0; c < maxCols; c++)
                      c < table.rows[r].length
                          ? _buildTableCell(
                              table,
                              r,
                              c,
                              table.rows[r][c],
                              scaleFactor: scaleFactor,
                            )
                          : const SizedBox.shrink(),
                  ],
                ),
            ],
          ),
          if (widget.mode == WordEditorMode.editing)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton.icon(
                    onPressed: () => widget.onAddTableRow(table.id),
                    icon: const Icon(Icons.add_rounded, size: 14),
                    label: const Text(
                      'Add Row',
                      style: TextStyle(fontSize: 11),
                    ),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: JmEditorTheme.forestGreen,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => widget.onDeleteBlock(table.id),
                    icon: const Icon(Icons.delete_outline_rounded, size: 14),
                    label: const Text(
                      'Remove Table',
                      style: TextStyle(fontSize: 11),
                    ),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: Colors.redAccent,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTableCell(
    DocxTableBlock table,
    int row,
    int col,
    DocxTableCell cell, {
    required double scaleFactor,
  }) {
    // Only apply background color when specified in the DOCX (zero hardcoded green!)
    final bg = DocxRun.parseHexColor(cell.backgroundColorHex);
    final vAlign = switch ((cell.verticalAlign ?? '').toLowerCase()) {
      'center' => TableCellVerticalAlignment.middle,
      'bottom' => TableCellVerticalAlignment.bottom,
      _ => TableCellVerticalAlignment.top,
    };

    if (widget.mode == WordEditorMode.reading) {
      return TableCell(
        verticalAlignment: vAlign,
        child: Container(
          color: bg,
          padding: EdgeInsets.symmetric(
            horizontal: (cell.paddingHorizontalPt * scaleFactor).clamp(
              3.0,
              10.0,
            ),
            vertical: (cell.paddingVerticalPt * scaleFactor).clamp(2.5, 8.0),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (int pIdx = 0; pIdx < cell.paragraphs.length; pIdx++)
                Padding(
                  padding: EdgeInsets.only(
                    bottom: pIdx < cell.paragraphs.length - 1 ? 3.0 : 0.0,
                  ),
                  child: SelectableText.rich(
                    TextSpan(
                      children: _buildRichTextSpans(
                        cell.paragraphs[pIdx],
                        baseSize: cell.paragraphs[pIdx].hasResolvedHeadingStyle
                            ? widget.document.defaultFontSize
                            : (cell.paragraphs[pIdx].headingLevel > 0
                                  ? 14.0
                                  : widget.document.defaultFontSize),
                      ),
                    ),
                    textAlign: cell.paragraphs[pIdx].alignment.toFlutter(),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    final firstPara = cell.paragraphs.isNotEmpty ? cell.paragraphs.first : null;
    final firstRun = (firstPara != null && firstPara.runs.isNotEmpty)
        ? firstPara.runs.first
        : null;
    final cellFontFamily =
        firstRun?.fontFamily ?? widget.document.defaultFontFamily;
    final cellFontSize = firstRun?.fontSize ?? widget.document.defaultFontSize;
    final cellColor =
        DocxRun.parseHexColor(firstRun?.textColorHex) ??
        const Color(0xFF111827);
    final cellController = widget.controllerForTableCell?.call(
      table.id,
      row,
      col,
      cell.plainText,
    );

    final cellStyle = TextStyle(
      fontSize: cellFontSize,
      fontFamily: cellFontFamily,
      fontFamilyFallback: RichParagraphController.resolveFontFallback(
        cellFontFamily,
      ),
      fontWeight:
          (firstRun?.bold ?? false) ||
              cell.paragraphs.any((p) => p.runs.any((r) => r.bold))
          ? FontWeight.w700
          : FontWeight.normal,
      fontStyle: (firstRun?.italic ?? false)
          ? FontStyle.italic
          : FontStyle.normal,
      decoration: (firstRun?.underline ?? false)
          ? TextDecoration.underline
          : TextDecoration.none,
      color: cellColor,
      height: (firstPara?.lineSpacing ?? 1.15) * 1.15,
    );

    const cellInputDecoration = InputDecoration(
      isDense: true,
      filled: false,
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      disabledBorder: InputBorder.none,
      errorBorder: InputBorder.none,
      focusedErrorBorder: InputBorder.none,
      contentPadding: EdgeInsets.zero,
    );

    return TableCell(
      verticalAlignment: vAlign,
      child: Container(
        color: bg,
        padding: EdgeInsets.symmetric(
          horizontal: (cell.paddingHorizontalPt * scaleFactor).clamp(3.0, 10.0),
          vertical: (cell.paddingVerticalPt * scaleFactor).clamp(2.5, 8.0),
        ),
        child: cellController != null
            ? TextField(
                key: ValueKey('cell_${table.id}_${row}_$col'),
                controller: cellController,
                maxLines: null,
                textAlign: firstPara?.alignment.toFlutter() ?? TextAlign.left,
                style: cellStyle,
                decoration: cellInputDecoration,
                onChanged: (val) =>
                    widget.onTableCellChanged(table.id, row, col, val),
              )
            : TextFormField(
                key: ValueKey('cell_${table.id}_${row}_$col'),
                initialValue: cell.plainText,
                maxLines: null,
                textAlign: firstPara?.alignment.toFlutter() ?? TextAlign.left,
                style: cellStyle,
                decoration: cellInputDecoration,
                onChanged: (val) =>
                    widget.onTableCellChanged(table.id, row, col, val),
              ),
      ),
    );
  }

  Widget _buildImageBlock(
    BuildContext context,
    DocxImageBlock img, {
    required double contentWidth,
  }) {
    final displayW = img.widthPt.clamp(48.0, contentWidth);
    final ratio = img.widthPt > 0 ? img.heightPt / img.widthPt : 0.65;
    final displayH = (displayW * ratio).clamp(40.0, 420.0);

    final align = switch (img.alignment) {
      DocxAlignment.left => Alignment.centerLeft,
      DocxAlignment.right => Alignment.centerRight,
      _ => Alignment.center,
    };

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: align,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: Image.memory(
                img.imageBytes,
                width: displayW,
                height: displayH,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => Container(
                  width: displayW,
                  height: 80,
                  color: const Color(0xFFF1F5F9),
                  alignment: Alignment.center,
                  child: Text(
                    img.fileName,
                    style: const TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                ),
              ),
            ),
          ),
          if (widget.mode == WordEditorMode.editing)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  iconSize: 16,
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Align Left',
                  icon: const Icon(Icons.format_align_left_rounded),
                  onPressed: () =>
                      widget.onAlignImage(img.id, DocxAlignment.left),
                ),
                IconButton(
                  iconSize: 16,
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Center',
                  icon: const Icon(Icons.format_align_center_rounded),
                  onPressed: () =>
                      widget.onAlignImage(img.id, DocxAlignment.center),
                ),
                IconButton(
                  iconSize: 16,
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Smaller',
                  icon: const Icon(Icons.zoom_out_rounded),
                  onPressed: () => widget.onResizeImage(
                    img.id,
                    (img.widthPt * 0.8).clamp(60.0, 520.0),
                    (img.heightPt * 0.8).clamp(45.0, 420.0),
                  ),
                ),
                IconButton(
                  iconSize: 16,
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Larger',
                  icon: const Icon(Icons.zoom_in_rounded),
                  onPressed: () => widget.onResizeImage(
                    img.id,
                    (img.widthPt * 1.2).clamp(60.0, 520.0),
                    (img.heightPt * 1.2).clamp(45.0, 420.0),
                  ),
                ),
                IconButton(
                  iconSize: 16,
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Remove Image',
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    color: Colors.redAccent,
                  ),
                  onPressed: () => widget.onDeleteBlock(img.id),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildPageBreakBlock(DocxPageBreakBlock block) {
    if (widget.mode == WordEditorMode.reading) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          const Expanded(
            child: Divider(color: Color(0xFF94A3B8), thickness: 1),
          ),
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 8),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'PAGE BREAK',
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF64748B),
                  ),
                ),
                const SizedBox(width: 4),
                InkWell(
                  onTap: () => widget.onDeleteBlock(block.id),
                  child: const Icon(
                    Icons.close_rounded,
                    size: 12,
                    color: Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          ),
          const Expanded(
            child: Divider(color: Color(0xFF94A3B8), thickness: 1),
          ),
        ],
      ),
    );
  }
}
