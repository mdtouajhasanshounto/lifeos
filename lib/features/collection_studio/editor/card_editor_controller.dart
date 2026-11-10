import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../models/card_design.dart';

/// Editing session for one [CardDesign].
///
/// Every mutation stores a JSON snapshot, so undo/redo works for drags,
/// inspector edits and AI-applied designs alike. Snapshot history is capped so
/// memory stays flat on low-end devices.
class CardEditorController extends ChangeNotifier {
  CardEditorController(CardDesign design) : _design = design;

  static const int _historyLimit = 40;

  CardDesign _design;
  String? _selectedLayerId;
  bool _dirty = false;
  bool _continuous = false;

  final List<Map<String, dynamic>> _undo = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> _redo = <Map<String, dynamic>>[];

  CardDesign get design => _design;
  String? get selectedLayerId => _selectedLayerId;
  CardLayer? get selectedLayer =>
      _selectedLayerId == null ? null : _design.layerById(_selectedLayerId!);
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  bool get dirty => _dirty;

  // ---------------------------------------------------------------------------
  // Selection
  // ---------------------------------------------------------------------------

  void select(String? id) {
    if (_selectedLayerId == id) return;
    _selectedLayerId = id;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // History
  // ---------------------------------------------------------------------------

  void _snapshot() {
    _undo.add(_design.toMap());
    if (_undo.length > _historyLimit) _undo.removeAt(0);
    _redo.clear();
    _dirty = true;
  }

  /// Call once before a drag/resize so the whole gesture is one undo step.
  void beginContinuous() {
    if (_continuous) return;
    _snapshot();
    _continuous = true;
  }

  void endContinuous() {
    _continuous = false;
  }

  /// Applies a change without recording an extra snapshot during a gesture.
  void mutate(void Function(CardDesign design) change, {bool record = true}) {
    if (record && !_continuous) _snapshot();
    change(_design);
    _design.updatedAt = DateTime.now();
    _dirty = true;
    notifyListeners();
  }

  void undo() {
    if (_undo.isEmpty) return;
    _redo.add(_design.toMap());
    _design = CardDesign.fromMap(_undo.removeLast());
    _selectedLayerId = null;
    _dirty = true;
    notifyListeners();
  }

  void redo() {
    if (_redo.isEmpty) return;
    _undo.add(_design.toMap());
    _design = CardDesign.fromMap(_redo.removeLast());
    _selectedLayerId = null;
    _dirty = true;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Layer operations
  // ---------------------------------------------------------------------------

  void addLayer(CardLayer layer) {
    mutate((design) => design.addLayer(layer));
    _selectedLayerId = layer.id;
    notifyListeners();
  }

  void updateLayer(CardLayer layer) {
    mutate((design) => design.replaceLayer(layer));
  }

  void applyDuringGesture(CardLayer layer) {
    mutate((design) => design.replaceLayer(layer), record: false);
  }

  void removeLayer(String id) {
    mutate((design) => design.removeLayer(id));
    if (_selectedLayerId == id) _selectedLayerId = null;
    notifyListeners();
  }

  void duplicateLayer(String id) {
    final index = _design.indexOf(id);
    if (index < 0) return;
    final source = _design.layers[index];
    final copy = source.copyWith(
      name: '${source.name} কপি',
      x: source.x + 12,
      y: source.y + 12,
      locked: false,
    );
    final newId = 'layer_${const Uuid().v4()}';
    final cloned = _cloneWithId(copy, newId);
    mutate((design) {
      design.layers = List<CardLayer>.from(design.layers)
        ..insert(index + 1, cloned);
    });
    _selectedLayerId = newId;
    notifyListeners();
  }

  void moveLayer(int from, int to) {
    mutate((design) => design.moveLayer(from, to));
  }

  void bringToFront(String id) {
    final from = _design.indexOf(id);
    if (from < 0) return;
    moveLayer(from, _design.layers.length - 1);
  }

  void sendToBack(String id) {
    final from = _design.indexOf(id);
    if (from < 0) return;
    moveLayer(from, 0);
  }

  // ---------------------------------------------------------------------------
  // Design-level operations
  // ---------------------------------------------------------------------------

  void setBackgroundColor(int color) {
    mutate((design) {
      design.background = color;
      design.gradientStart = null;
      design.gradientEnd = null;
    });
  }

  void setGradient(int start, int end, {double? angle}) {
    mutate((design) {
      design.gradientStart = start;
      design.gradientEnd = end;
      if (angle != null) design.gradientAngle = angle;
    });
  }

  void setGradientAngle(double angle) {
    mutate((design) => design.gradientAngle = angle);
  }

  void setBackgroundImage(String? path) {
    mutate((design) => design.backgroundImagePath = path);
  }

  void setBackgroundImageOpacity(double value) {
    mutate((design) => design.backgroundImageOpacity = value.clamp(0, 1));
  }

  void setBackgroundOverlay(double value) {
    mutate((design) => design.backgroundOverlay = value.clamp(0, 1));
  }

  /// Applies an AI-validated design in a single undo step.
  void replaceDesign(CardDesign design) {
    _snapshot();
    _design = design;
    _selectedLayerId = null;
    notifyListeners();
  }

  /// Factory helpers used by the add-layer toolbar.
  CardLayer newTextLayer() => CardLayer.text(
        id: _newId(),
        name: 'নতুন লেখা',
        text: 'লেখা',
        bind: 'title',
        x: 24,
        y: 24,
        width: 240,
        height: 44,
        fontSize: 20,
      );

  CardLayer newSubtitleLayer() => CardLayer.text(
        id: _newId(),
        name: 'সাবটাইটেল',
        text: 'সাবটাইটেল',
        bind: 'subtitle',
        x: 24,
        y: 74,
        width: 240,
        height: 34,
        fontSize: 13,
        fontWeight: 500,
        color: 0xCCFFFFFF,
      );

  CardLayer newImageLayer() => CardLayer.image(
        id: _newId(),
        name: 'ছবি',
        bind: 'cover',
        x: 24,
        y: 120,
        width: 140,
        height: 200,
        radius: 14,
      );

  CardLayer newShapeLayer() => CardLayer.shape(
        id: _newId(),
        name: 'আকৃতি',
        x: 20,
        y: 100,
        width: 320,
        height: 2,
        color: 0x44FFFFFF,
      );

  CardLayer newIconLayer() => CardLayer(
        id: _newId(),
        type: CardLayerType.icon,
        name: 'আইকন',
        x: 300,
        y: 20,
        width: 36,
        height: 36,
        iconKey: 'star',
        iconSize: 30,
        color: 0xFFFFC400,
      );

  CardLayer newRatingLayer() => CardLayer(
        id: _newId(),
        type: CardLayerType.rating,
        name: 'রেটিং',
        x: 24,
        y: 220,
        width: 140,
        height: 24,
        color: 0xFFFFC400,
        ratingStyle: 'stars',
        ratingMax: 5,
      );

  CardLayer newBadgeLayer() => CardLayer(
        id: _newId(),
        type: CardLayerType.badge,
        name: 'ব্যাজ',
        x: 24,
        y: 500,
        width: 140,
        height: 32,
        bind: 'status',
        color: 0xFFFF3B5C,
        fontSize: 12,
        fontWeight: 800,
        align: 'left',
      );

  static String _newId() => 'layer_${const Uuid().v4()}';

  static CardLayer _cloneWithId(CardLayer source, String id) => CardLayer(
        id: id,
        type: source.type,
        name: source.name,
        x: source.x,
        y: source.y,
        width: source.width,
        height: source.height,
        rotation: source.rotation,
        opacity: source.opacity,
        visible: source.visible,
        locked: source.locked,
        text: source.text,
        bind: source.bind,
        color: source.color,
        fontSize: source.fontSize,
        fontFamily: source.fontFamily,
        fontWeight: source.fontWeight,
        letterSpacing: source.letterSpacing,
        lineHeight: source.lineHeight,
        align: source.align,
        maxLines: source.maxLines,
        upperCase: source.upperCase,
        imagePath: source.imagePath,
        fit: source.fit,
        radius: source.radius,
        shape: source.shape,
        gradientStart: source.gradientStart,
        gradientEnd: source.gradientEnd,
        gradientAngle: source.gradientAngle,
        borderColor: source.borderColor,
        borderWidth: source.borderWidth,
        shadowColor: source.shadowColor,
        shadowBlur: source.shadowBlur,
        shadowY: source.shadowY,
        iconKey: source.iconKey,
        iconSize: source.iconSize,
        ratingMax: source.ratingMax,
        ratingStyle: source.ratingStyle,
        ratingEmptyColor: source.ratingEmptyColor,
      );
}
