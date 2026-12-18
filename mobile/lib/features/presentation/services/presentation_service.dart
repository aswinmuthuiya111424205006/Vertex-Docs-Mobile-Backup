import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/presentation_models.dart';

/// Preset slide themes (background + primary text + accent colors).
class SlideThemePreset {
  final String name;
  final Color backgroundColor;
  final Color titleColor;
  final Color bodyColor;
  final Color accentColor;

  const SlideThemePreset({
    required this.name,
    required this.backgroundColor,
    required this.titleColor,
    required this.bodyColor,
    required this.accentColor,
  });

  static const List<SlideThemePreset> presets = [
    SlideThemePreset(
      name: 'Classic White',
      backgroundColor: Color(0xFFFFFFFF),
      titleColor: Color(0xFF111827),
      bodyColor: Color(0xFF374151),
      accentColor: Color(0xFF1B4332),
    ),
    SlideThemePreset(
      name: 'Vertex Mint',
      backgroundColor: Color(0xFFF0FDF4),
      titleColor: Color(0xFF14532D),
      bodyColor: Color(0xFF1F2937),
      accentColor: Color(0xFF16A34A),
    ),
    SlideThemePreset(
      name: 'Slate Cream',
      backgroundColor: Color(0xFFF8FAFC),
      titleColor: Color(0xFF0F172A),
      bodyColor: Color(0xFF334155),
      accentColor: Color(0xFF0284C7),
    ),
    SlideThemePreset(
      name: 'Warm Sand',
      backgroundColor: Color(0xFFFFFBEB),
      titleColor: Color(0xFF78350F),
      bodyColor: Color(0xFF451A03),
      accentColor: Color(0xFFD97706),
    ),
    SlideThemePreset(
      name: 'Executive Navy',
      backgroundColor: Color(0xFF0F172A),
      titleColor: Color(0xFFF8FAFC),
      bodyColor: Color(0xFFE2E8F0),
      accentColor: Color(0xFF34D399),
    ),
  ];
}

class _DeckSnapshot {
  final PresentationDeck deck;
  final String? selectedObjectId;

  _DeckSnapshot({required this.deck, required this.selectedObjectId});
}

/// Search match inside a presentation deck.
class PresentationSearchMatch {
  final int slideIndex;
  final String objectId;
  final String snippet;

  const PresentationSearchMatch({
    required this.slideIndex,
    required this.objectId,
    required this.snippet,
  });
}

/// Stateful controller for PowerPoint View, Edit, and Slideshow modes.
///
/// Maintains a 40-step undo/redo stack, active slide selection, selected object
/// state, and dirty tracking for safe Save / Save As flows.
class PresentationService extends ChangeNotifier {
  static const int maxUndoSteps = 40;

  PresentationDeck _deck;
  PresentationMode _mode = PresentationMode.view;
  String? _selectedObjectId;
  bool _isDirty = false;
  double _zoom = 1.0;
  int _idCounter = 0;

  final List<_DeckSnapshot> _undoStack = [];
  final List<_DeckSnapshot> _redoStack = [];

  PresentationService({required PresentationDeck deck})
    : _deck = deck.deepCopy();

  PresentationDeck get deck => _deck;
  PresentationMode get mode => _mode;
  String? get selectedObjectId => _selectedObjectId;
  bool get isDirty => _isDirty;
  double get zoom => _zoom;

  int get slideCount => _deck.slides.length;
  int get activeSlideIndex => _deck.slides.isEmpty
      ? 0
      : _deck.activeSlideIndex.clamp(0, slideCount - 1);
  PresentationSlide get activeSlide => _deck.activeSlide;

  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;

  SlideObject? get selectedObject {
    final id = _selectedObjectId;
    if (id == null) return null;
    for (final obj in activeSlide.objects) {
      if (obj.id == id) return obj;
    }
    return null;
  }

  String _nextId(String prefix) {
    _idCounter += 1;
    return '${prefix}_${DateTime.now().microsecondsSinceEpoch}_$_idCounter';
  }

  void _pushUndo({bool markDirty = true}) {
    _undoStack.add(
      _DeckSnapshot(
        deck: _deck.deepCopy(),
        selectedObjectId: _selectedObjectId,
      ),
    );
    if (_undoStack.length > maxUndoSteps) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
    if (markDirty) {
      _isDirty = true;
    }
  }

  void replaceDeck(PresentationDeck newDeck, {bool resetDirty = true}) {
    _deck = newDeck.deepCopy();
    _selectedObjectId = null;
    _undoStack.clear();
    _redoStack.clear();
    if (resetDirty) {
      _isDirty = false;
    }
    notifyListeners();
  }

  void markSaved() {
    _isDirty = false;
    notifyListeners();
  }

  void setMode(PresentationMode newMode) {
    if (_mode == newMode) return;
    _mode = newMode;
    if (newMode != PresentationMode.edit) {
      _selectedObjectId = null;
    }
    notifyListeners();
  }

  void setZoom(double value) {
    final clamped = value.clamp(0.5, 3.0);
    if ((_zoom - clamped).abs() < 0.001) return;
    _zoom = clamped;
    notifyListeners();
  }

  void selectSlide(int index) {
    if (_deck.slides.isEmpty) return;
    final clamped = index.clamp(0, _deck.slides.length - 1);
    if (_deck.activeSlideIndex == clamped && _selectedObjectId == null) return;
    _deck.activeSlideIndex = clamped;
    _selectedObjectId = null;
    notifyListeners();
  }

  void nextSlide() {
    if (activeSlideIndex < slideCount - 1) {
      selectSlide(activeSlideIndex + 1);
    }
  }

  void previousSlide() {
    if (activeSlideIndex > 0) {
      selectSlide(activeSlideIndex - 1);
    }
  }

  void selectObject(String? objectId) {
    if (_selectedObjectId == objectId) return;
    _selectedObjectId = objectId;
    notifyListeners();
  }

  void undo() {
    if (_undoStack.isEmpty) return;
    _redoStack.add(
      _DeckSnapshot(
        deck: _deck.deepCopy(),
        selectedObjectId: _selectedObjectId,
      ),
    );
    final prev = _undoStack.removeLast();
    _deck = prev.deck;
    _selectedObjectId = prev.selectedObjectId;
    _isDirty = true;
    notifyListeners();
  }

  void redo() {
    if (_redoStack.isEmpty) return;
    _undoStack.add(
      _DeckSnapshot(
        deck: _deck.deepCopy(),
        selectedObjectId: _selectedObjectId,
      ),
    );
    final next = _redoStack.removeLast();
    _deck = next.deck;
    _selectedObjectId = next.selectedObjectId;
    _isDirty = true;
    notifyListeners();
  }

  void _replaceActiveSlide(PresentationSlide updated) {
    _deck.slides[activeSlideIndex] = updated;
  }

  // ---------------------------------------------------------------------------
  // Slide Management
  // ---------------------------------------------------------------------------

  void addSlide({
    SlideLayoutType layout = SlideLayoutType.titleAndContent,
    int? insertAt,
  }) {
    _pushUndo();
    final targetIndex = (insertAt ?? (activeSlideIndex + 1)).clamp(
      0,
      _deck.slides.length,
    );
    final newSlide = _createSlideFromLayout(layout);
    _deck.slides.insert(targetIndex, newSlide);
    _deck.activeSlideIndex = targetIndex;
    _selectedObjectId = null;
    notifyListeners();
  }

  PresentationSlide _createSlideFromLayout(SlideLayoutType layout) {
    final w = _deck.slideWidth;
    final h = _deck.slideHeight;
    final bg = activeSlide.backgroundColor;
    final objects = <SlideObject>[];

    switch (layout) {
      case SlideLayoutType.title:
        objects.add(
          SlideObject(
            id: _nextId('txt'),
            type: SlideObjectType.textBox,
            x: w * 0.08,
            y: h * 0.28,
            width: w * 0.84,
            height: h * 0.18,
            text: 'Presentation Title',
            fontSize: 36,
            bold: true,
            isTitle: true,
            textAlign: TextAlign.center,
          ),
        );
        objects.add(
          SlideObject(
            id: _nextId('txt'),
            type: SlideObjectType.textBox,
            x: w * 0.14,
            y: h * 0.50,
            width: w * 0.72,
            height: h * 0.14,
            text: 'Tap to add subtitle',
            fontSize: 20,
            textColor: const Color(0xFF4B5563),
            textAlign: TextAlign.center,
          ),
        );
        break;
      case SlideLayoutType.titleAndContent:
        objects.add(
          SlideObject(
            id: _nextId('txt'),
            type: SlideObjectType.textBox,
            x: w * 0.06,
            y: h * 0.07,
            width: w * 0.88,
            height: h * 0.14,
            text: 'Slide Title',
            fontSize: 28,
            bold: true,
            isTitle: true,
          ),
        );
        objects.add(
          SlideObject(
            id: _nextId('txt'),
            type: SlideObjectType.textBox,
            x: w * 0.06,
            y: h * 0.25,
            width: w * 0.88,
            height: h * 0.62,
            text: 'Tap to add bullet points or notes',
            fontSize: 18,
            bulleted: true,
          ),
        );
        break;
      case SlideLayoutType.twoContent:
        objects.add(
          SlideObject(
            id: _nextId('txt'),
            type: SlideObjectType.textBox,
            x: w * 0.06,
            y: h * 0.07,
            width: w * 0.88,
            height: h * 0.14,
            text: 'Comparison Title',
            fontSize: 28,
            bold: true,
            isTitle: true,
          ),
        );
        objects.add(
          SlideObject(
            id: _nextId('txt'),
            type: SlideObjectType.textBox,
            x: w * 0.06,
            y: h * 0.25,
            width: w * 0.42,
            height: h * 0.62,
            text: 'Left column content',
            fontSize: 18,
            bulleted: true,
          ),
        );
        objects.add(
          SlideObject(
            id: _nextId('txt'),
            type: SlideObjectType.textBox,
            x: w * 0.52,
            y: h * 0.25,
            width: w * 0.42,
            height: h * 0.62,
            text: 'Right column content',
            fontSize: 18,
            bulleted: true,
          ),
        );
        break;
      case SlideLayoutType.blank:
        break;
    }

    return PresentationSlide(
      id: _nextId('slide'),
      layout: layout,
      backgroundColor: bg,
      objects: objects,
    );
  }

  void duplicateSlide([int? index]) {
    if (_deck.slides.isEmpty) return;
    _pushUndo();
    final idx = (index ?? activeSlideIndex).clamp(0, _deck.slides.length - 1);
    final copy = _deck.slides[idx].deepCopy().copyWith(id: _nextId('slide'));
    final reIdObjects = copy.objects
        .map((o) => o.copyWith(id: _nextId('obj')))
        .toList();
    _deck.slides.insert(idx + 1, copy.copyWith(objects: reIdObjects));
    _deck.activeSlideIndex = idx + 1;
    _selectedObjectId = null;
    notifyListeners();
  }

  bool deleteSlide([int? index]) {
    if (_deck.slides.length <= 1) return false;
    _pushUndo();
    final idx = (index ?? activeSlideIndex).clamp(0, _deck.slides.length - 1);
    _deck.slides.removeAt(idx);
    if (_deck.activeSlideIndex >= _deck.slides.length) {
      _deck.activeSlideIndex = _deck.slides.length - 1;
    }
    _selectedObjectId = null;
    notifyListeners();
    return true;
  }

  void reorderSlide(int oldIndex, int newIndex) {
    if (oldIndex == newIndex ||
        oldIndex < 0 ||
        oldIndex >= _deck.slides.length) {
      return;
    }
    _pushUndo();
    var targetIndex = newIndex;
    if (targetIndex > oldIndex) {
      targetIndex -= 1;
    }
    targetIndex = targetIndex.clamp(0, _deck.slides.length - 1);

    final activeId = activeSlide.id;
    final moved = _deck.slides.removeAt(oldIndex);
    _deck.slides.insert(targetIndex, moved);
    final updatedActiveIdx = _deck.slides.indexWhere((s) => s.id == activeId);
    if (updatedActiveIdx >= 0) {
      _deck.activeSlideIndex = updatedActiveIdx;
    }
    notifyListeners();
  }

  void toggleHideSlide([int? index]) {
    final idx = (index ?? activeSlideIndex).clamp(0, _deck.slides.length - 1);
    _pushUndo();
    final slide = _deck.slides[idx];
    _deck.slides[idx] = slide.copyWith(isHidden: !slide.isHidden);
    notifyListeners();
  }

  void setSlideBackground(Color color, {bool applyToAll = false}) {
    _pushUndo();
    if (applyToAll) {
      for (var i = 0; i < _deck.slides.length; i++) {
        _deck.slides[i] = _deck.slides[i].copyWith(backgroundColor: color);
      }
    } else {
      _replaceActiveSlide(activeSlide.copyWith(backgroundColor: color));
    }
    notifyListeners();
  }

  void applyThemePreset(SlideThemePreset preset, {bool applyToAll = true}) {
    _pushUndo();
    final indices = applyToAll
        ? List<int>.generate(_deck.slides.length, (i) => i)
        : [activeSlideIndex];
    for (final idx in indices) {
      final slide = _deck.slides[idx];
      final updatedObjects = slide.objects.map((o) {
        if (o.type == SlideObjectType.textBox) {
          return o.copyWith(
            textColor: o.isTitle ? preset.titleColor : preset.bodyColor,
          );
        }
        if (o.type == SlideObjectType.shape) {
          return o.copyWith(borderColor: preset.accentColor);
        }
        return o;
      }).toList();
      _deck.slides[idx] = slide.copyWith(
        backgroundColor: preset.backgroundColor,
        objects: updatedObjects,
      );
    }
    notifyListeners();
  }

  void setSlideTransition(
    SlideTransitionType transition, {
    bool applyToAll = false,
  }) {
    _pushUndo();
    if (applyToAll) {
      for (var i = 0; i < _deck.slides.length; i++) {
        _deck.slides[i] = _deck.slides[i].copyWith(transition: transition);
      }
    } else {
      _replaceActiveSlide(activeSlide.copyWith(transition: transition));
    }
    notifyListeners();
  }

  void applySlideLayout(SlideLayoutType layout) {
    _pushUndo();
    final template = _createSlideFromLayout(layout);
    _replaceActiveSlide(
      activeSlide.copyWith(layout: layout, objects: template.objects),
    );
    _selectedObjectId = null;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Object Creation & Editing
  // ---------------------------------------------------------------------------

  SlideObject addTextBox({String text = 'New text box', bool isTitle = false}) {
    _pushUndo();
    final w = _deck.slideWidth;
    final h = _deck.slideHeight;
    final obj = SlideObject(
      id: _nextId('txt'),
      type: SlideObjectType.textBox,
      x: w * 0.14,
      y: h * 0.32,
      width: w * 0.65,
      height: h * 0.16,
      text: text,
      fontSize: isTitle ? 28 : 18,
      bold: isTitle,
      isTitle: isTitle,
    );
    final updated = List<SlideObject>.from(activeSlide.objects)..add(obj);
    _replaceActiveSlide(activeSlide.copyWith(objects: updated));
    _selectedObjectId = obj.id;
    notifyListeners();
    return obj;
  }

  SlideObject addImage({required Uint8List bytes, String ext = 'png'}) {
    _pushUndo();
    final w = _deck.slideWidth;
    final h = _deck.slideHeight;
    final obj = SlideObject(
      id: _nextId('img'),
      type: SlideObjectType.image,
      x: w * 0.22,
      y: h * 0.20,
      width: w * 0.42,
      height: h * 0.48,
      imageBytes: bytes,
      imageExt: ext,
    );
    final updated = List<SlideObject>.from(activeSlide.objects)..add(obj);
    _replaceActiveSlide(activeSlide.copyWith(objects: updated));
    _selectedObjectId = obj.id;
    notifyListeners();
    return obj;
  }

  SlideObject addShape(SlideShapeKind kind) {
    _pushUndo();
    final w = _deck.slideWidth;
    final h = _deck.slideHeight;
    final isLine = kind == SlideShapeKind.line || kind == SlideShapeKind.arrow;
    final obj = SlideObject(
      id: _nextId('shp'),
      type: SlideObjectType.shape,
      x: w * 0.28,
      y: h * 0.30,
      width: w * 0.30,
      height: isLine ? 28 : h * 0.26,
      shapeKind: kind,
      fillColor: isLine ? null : const Color(0xFFD1FAE5),
      borderColor: const Color(0xFF1B4332),
      borderWidth: 2.0,
    );
    final updated = List<SlideObject>.from(activeSlide.objects)..add(obj);
    _replaceActiveSlide(activeSlide.copyWith(objects: updated));
    _selectedObjectId = obj.id;
    notifyListeners();
    return obj;
  }

  SlideObject addTable({int rows = 3, int cols = 3}) {
    _pushUndo();
    final w = _deck.slideWidth;
    final h = _deck.slideHeight;
    final tableRows = List<List<String>>.generate(
      rows,
      (r) => List<String>.generate(
        cols,
        (c) => r == 0 ? 'Header ${c + 1}' : 'Cell $r,${c + 1}',
      ),
    );
    final obj = SlideObject(
      id: _nextId('tbl'),
      type: SlideObjectType.table,
      x: w * 0.12,
      y: h * 0.26,
      width: w * 0.76,
      height: h * 0.45,
      tableRows: tableRows,
      borderColor: const Color(0xFFCBD5E1),
    );
    final updated = List<SlideObject>.from(activeSlide.objects)..add(obj);
    _replaceActiveSlide(activeSlide.copyWith(objects: updated));
    _selectedObjectId = obj.id;
    notifyListeners();
    return obj;
  }

  void updateObject(
    String objectId,
    SlideObject Function(SlideObject current) updater, {
    bool recordUndo = true,
  }) {
    final idx = activeSlide.objects.indexWhere((o) => o.id == objectId);
    if (idx < 0) return;
    if (recordUndo) {
      _pushUndo();
    } else {
      _isDirty = true;
    }
    final updated = List<SlideObject>.from(activeSlide.objects);
    updated[idx] = updater(updated[idx]);
    _replaceActiveSlide(activeSlide.copyWith(objects: updated));
    notifyListeners();
  }

  void moveObject(
    String objectId,
    double dx,
    double dy, {
    bool recordUndo = false,
  }) {
    updateObject(
      objectId,
      (o) => o.copyWith(
        x: (o.x + dx).clamp(-o.width * 0.5, _deck.slideWidth - 20),
        y: (o.y + dy).clamp(-o.height * 0.5, _deck.slideHeight - 20),
      ),
      recordUndo: recordUndo,
    );
  }

  void resizeObject(
    String objectId,
    double dw,
    double dh, {
    bool recordUndo = false,
  }) {
    updateObject(
      objectId,
      (o) => o.copyWith(
        width: (o.width + dw).clamp(40.0, _deck.slideWidth),
        height: (o.height + dh).clamp(24.0, _deck.slideHeight),
      ),
      recordUndo: recordUndo,
    );
  }

  void rotateObject(String objectId, double deltaDeg) {
    updateObject(
      objectId,
      (o) => o.copyWith(rotationDeg: (o.rotationDeg + deltaDeg) % 360.0),
    );
  }

  void replaceImage(String objectId, Uint8List newBytes, {String ext = 'png'}) {
    updateObject(
      objectId,
      (o) => o.copyWith(imageBytes: newBytes, imageExt: ext),
    );
  }

  void updateTableCell(String objectId, int row, int col, String value) {
    updateObject(objectId, (o) {
      if (row < 0 ||
          row >= o.tableRows.length ||
          col < 0 ||
          col >= o.tableRows[row].length) {
        return o;
      }
      final nextRows = o.tableRows.map((r) => List<String>.from(r)).toList();
      nextRows[row][col] = value;
      return o.copyWith(tableRows: nextRows);
    });
  }

  void addTableRow(String objectId) {
    updateObject(objectId, (o) {
      final cols = o.tableRows.isEmpty ? 3 : o.tableRows.first.length;
      final nextRows = o.tableRows.map((r) => List<String>.from(r)).toList()
        ..add(List<String>.filled(cols, ''));
      return o.copyWith(tableRows: nextRows);
    });
  }

  void deleteTableRow(String objectId) {
    updateObject(objectId, (o) {
      if (o.tableRows.length <= 1) return o;
      final nextRows = o.tableRows.map((r) => List<String>.from(r)).toList()
        ..removeLast();
      return o.copyWith(tableRows: nextRows);
    });
  }

  void addTableColumn(String objectId) {
    updateObject(objectId, (o) {
      if (o.tableRows.isEmpty) return o;
      final nextRows = o.tableRows
          .map((r) => List<String>.from(r)..add(''))
          .toList();
      return o.copyWith(tableRows: nextRows);
    });
  }

  void deleteTableColumn(String objectId) {
    updateObject(objectId, (o) {
      if (o.tableRows.isEmpty || o.tableRows.first.length <= 1) return o;
      final nextRows = o.tableRows
          .map((r) => List<String>.from(r)..removeLast())
          .toList();
      return o.copyWith(tableRows: nextRows);
    });
  }

  void bringForward(String objectId) {
    final objs = activeSlide.objects;
    final idx = objs.indexWhere((o) => o.id == objectId);
    if (idx < 0 || idx >= objs.length - 1) return;
    _pushUndo();
    final updated = List<SlideObject>.from(objs);
    final item = updated.removeAt(idx);
    updated.insert(idx + 1, item);
    _replaceActiveSlide(activeSlide.copyWith(objects: updated));
    notifyListeners();
  }

  void sendBackward(String objectId) {
    final objs = activeSlide.objects;
    final idx = objs.indexWhere((o) => o.id == objectId);
    if (idx <= 0) return;
    _pushUndo();
    final updated = List<SlideObject>.from(objs);
    final item = updated.removeAt(idx);
    updated.insert(idx - 1, item);
    _replaceActiveSlide(activeSlide.copyWith(objects: updated));
    notifyListeners();
  }

  void duplicateObject(String objectId) {
    final idx = activeSlide.objects.indexWhere((o) => o.id == objectId);
    if (idx < 0) return;
    _pushUndo();
    final source = activeSlide.objects[idx];
    final clone = source.copyWith(
      id: _nextId('obj'),
      x: (source.x + 24).clamp(0, _deck.slideWidth - 40),
      y: (source.y + 24).clamp(0, _deck.slideHeight - 40),
      tableRows: source.tableRows.map((r) => List<String>.from(r)).toList(),
    );
    final updated = List<SlideObject>.from(activeSlide.objects)..add(clone);
    _replaceActiveSlide(activeSlide.copyWith(objects: updated));
    _selectedObjectId = clone.id;
    notifyListeners();
  }

  void deleteObject(String objectId) {
    final idx = activeSlide.objects.indexWhere((o) => o.id == objectId);
    if (idx < 0) return;
    _pushUndo();
    final updated = List<SlideObject>.from(activeSlide.objects)..removeAt(idx);
    _replaceActiveSlide(activeSlide.copyWith(objects: updated));
    if (_selectedObjectId == objectId) {
      _selectedObjectId = null;
    }
    notifyListeners();
  }

  /// Snapshot undo state before a continuous drag/resize gesture starts.
  void beginGestureUndo() {
    _pushUndo();
  }

  /// Searches text boxes and table cells across all slides.
  List<PresentationSearchMatch> search(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final results = <PresentationSearchMatch>[];
    for (var sIdx = 0; sIdx < _deck.slides.length; sIdx++) {
      for (final obj in _deck.slides[sIdx].objects) {
        if (obj.type == SlideObjectType.textBox &&
            obj.text.toLowerCase().contains(q)) {
          results.add(
            PresentationSearchMatch(
              slideIndex: sIdx,
              objectId: obj.id,
              snippet: obj.text.trim(),
            ),
          );
        } else if (obj.type == SlideObjectType.table) {
          final joined = obj.tableRows.expand((r) => r).join(' ');
          if (joined.toLowerCase().contains(q)) {
            results.add(
              PresentationSearchMatch(
                slideIndex: sIdx,
                objectId: obj.id,
                snippet: joined.trim(),
              ),
            );
          }
        }
      }
    }
    return results;
  }
}
