import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Layer kinds supported by the card renderer.
///
/// Everything is plain data; the renderer maps a kind to a Flutter widget.
/// No layer can execute code, load a URL or touch the filesystem by itself.
enum CardLayerType {
  text,
  image,
  shape,
  icon,
  rating,
  badge;

  static CardLayerType? tryParse(String? raw) {
    for (final t in CardLayerType.values) {
      if (t.name == raw) return t;
    }
    return null;
  }
}

/// How an image layer fits its box.
enum CardImageFit {
  cover,
  contain,
  fill;

  static CardImageFit parse(String? raw) {
    for (final f in CardImageFit.values) {
      if (f.name == raw) return f;
    }
    return CardImageFit.cover;
  }
}

/// One layer of a card design.
///
/// A single flat class (instead of a class hierarchy) keeps Hive/JSON round
/// trips trivial, makes undo/redo snapshots cheap and lets the editor edit any
/// layer through one property sheet.
class CardLayer {
  final String id;
  final CardLayerType type;

  /// Shown in the layer list ("টাইটেল", "পোস্টার").
  final String name;

  // Geometry, expressed in canvas units (canvas is e.g. 360 x 540).
  final double x;
  final double y;
  final double width;
  final double height;
  final double rotation;
  final double opacity;
  final bool visible;
  final bool locked;

  // Text / badge
  final String? text;

  /// Data binding, e.g. `title`, `subtitle`, `rating`, `meta.author`.
  /// When set, [text] is only used as a fallback / editor label.
  final String? bind;

  final int? color;
  final double? fontSize;
  final String? fontFamily;
  final int? fontWeight; // 100..900
  final double? letterSpacing;
  final double? lineHeight;
  final String? align; // left | center | right
  final int? maxLines;
  final bool upperCase;

  // Image
  final String? imagePath;
  final String? fit;
  final double radius;
  final String? shape; // rect | rounded | circle | line
  final int? gradientStart;
  final int? gradientEnd;
  final double? gradientAngle;
  final int? borderColor;
  final double borderWidth;
  final int? shadowColor;
  final double shadowBlur;
  final double shadowY;

  // Icon
  final String? iconKey;
  final double? iconSize;

  // Rating
  final double ratingMax;
  final String? ratingStyle; // stars | score | bar
  final int? ratingEmptyColor;

  const CardLayer({
    required this.id,
    required this.type,
    required this.name,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.rotation = 0,
    this.opacity = 1,
    this.visible = true,
    this.locked = false,
    this.text,
    this.bind,
    this.color,
    this.fontSize,
    this.fontFamily,
    this.fontWeight,
    this.letterSpacing,
    this.lineHeight,
    this.align,
    this.maxLines,
    this.upperCase = false,
    this.imagePath,
    this.fit,
    this.radius = 0,
    this.shape,
    this.gradientStart,
    this.gradientEnd,
    this.gradientAngle,
    this.borderColor,
    this.borderWidth = 0,
    this.shadowColor,
    this.shadowBlur = 0,
    this.shadowY = 0,
    this.iconKey,
    this.iconSize,
    this.ratingMax = 5,
    this.ratingStyle,
    this.ratingEmptyColor,
  });

  // ---------------------------------------------------------------------------
  // Convenience constructors used by templates and the editor toolbar.
  // ---------------------------------------------------------------------------

  factory CardLayer.text({
    required String id,
    required String name,
    required String text,
    String? bind,
    double x = 24,
    double y = 24,
    double width = 200,
    double height = 40,
    int color = 0xFFFFFFFF,
    double fontSize = 18,
    int fontWeight = 700,
    String align = 'left',
    int maxLines = 2,
    String? fontFamily,
    double? letterSpacing,
    double? lineHeight,
    double opacity = 1,
  }) =>
      CardLayer(
        id: id,
        type: CardLayerType.text,
        name: name,
        x: x,
        y: y,
        width: width,
        height: height,
        text: text,
        bind: bind,
        color: color,
        fontSize: fontSize,
        fontWeight: fontWeight,
        align: align,
        maxLines: maxLines,
        fontFamily: fontFamily,
        letterSpacing: letterSpacing,
        lineHeight: lineHeight,
        opacity: opacity,
      );

  factory CardLayer.image({
    required String id,
    required String name,
    String? imagePath,
    String? bind,
    double x = 0,
    double y = 0,
    double width = 360,
    double height = 540,
    double radius = 0,
    String fit = 'cover',
    double opacity = 1,
  }) =>
      CardLayer(
        id: id,
        type: CardLayerType.image,
        name: name,
        x: x,
        y: y,
        width: width,
        height: height,
        imagePath: imagePath,
        bind: bind,
        radius: radius,
        fit: fit,
        opacity: opacity,
      );

  factory CardLayer.shape({
    required String id,
    required String name,
    double x = 0,
    double y = 0,
    double width = 360,
    double height = 540,
    String shape = 'rect',
    int? color,
    double radius = 0,
    double opacity = 1,
  }) =>
      CardLayer(
        id: id,
        type: CardLayerType.shape,
        name: name,
        x: x,
        y: y,
        width: width,
        height: height,
        shape: shape,
        color: color,
        radius: radius,
        opacity: opacity,
      );

  // ---------------------------------------------------------------------------
  // Serialisation
  // ---------------------------------------------------------------------------

  factory CardLayer.fromMap(Map<dynamic, dynamic> map) => CardLayer(
        id: (map['id'] as String?) ?? 'layer',
        type: CardLayerType.tryParse(map['type'] as String?) ??
            CardLayerType.text,
        name: (map['name'] as String?) ?? 'লেয়ার',
        x: _d(map['x'], 0),
        y: _d(map['y'], 0),
        width: _d(map['width'], 100),
        height: _d(map['height'], 40),
        rotation: _d(map['rotation'], 0),
        opacity: _d(map['opacity'], 1).clamp(0, 1).toDouble(),
        visible: (map['visible'] as bool?) ?? true,
        locked: (map['locked'] as bool?) ?? false,
        text: map['text'] as String?,
        bind: map['bind'] as String?,
        color: (map['color'] as num?)?.toInt(),
        fontSize: (map['fontSize'] as num?)?.toDouble(),
        fontFamily: map['fontFamily'] as String?,
        fontWeight: (map['fontWeight'] as num?)?.toInt(),
        letterSpacing: (map['letterSpacing'] as num?)?.toDouble(),
        lineHeight: (map['lineHeight'] as num?)?.toDouble(),
        align: map['align'] as String?,
        maxLines: (map['maxLines'] as num?)?.toInt(),
        upperCase: (map['upperCase'] as bool?) ?? false,
        imagePath: map['imagePath'] as String?,
        fit: map['fit'] as String?,
        radius: _d(map['radius'], 0),
        shape: map['shape'] as String?,
        gradientStart: (map['gradientStart'] as num?)?.toInt(),
        gradientEnd: (map['gradientEnd'] as num?)?.toInt(),
        gradientAngle: (map['gradientAngle'] as num?)?.toDouble(),
        borderColor: (map['borderColor'] as num?)?.toInt(),
        borderWidth: _d(map['borderWidth'], 0),
        shadowColor: (map['shadowColor'] as num?)?.toInt(),
        shadowBlur: _d(map['shadowBlur'], 0),
        shadowY: _d(map['shadowY'], 0),
        iconKey: map['iconKey'] as String?,
        iconSize: (map['iconSize'] as num?)?.toDouble(),
        ratingMax: _d(map['ratingMax'], 5),
        ratingStyle: map['ratingStyle'] as String?,
        ratingEmptyColor: (map['ratingEmptyColor'] as num?)?.toInt(),
      );

  Map<String, dynamic> toMap() => <String, dynamic>{
        'id': id,
        'type': type.name,
        'name': name,
        'x': x,
        'y': y,
        'width': width,
        'height': height,
        'rotation': rotation,
        'opacity': opacity,
        'visible': visible,
        'locked': locked,
        'text': text,
        'bind': bind,
        'color': color,
        'fontSize': fontSize,
        'fontFamily': fontFamily,
        'fontWeight': fontWeight,
        'letterSpacing': letterSpacing,
        'lineHeight': lineHeight,
        'align': align,
        'maxLines': maxLines,
        'upperCase': upperCase,
        'imagePath': imagePath,
        'fit': fit,
        'radius': radius,
        'shape': shape,
        'gradientStart': gradientStart,
        'gradientEnd': gradientEnd,
        'gradientAngle': gradientAngle,
        'borderColor': borderColor,
        'borderWidth': borderWidth,
        'shadowColor': shadowColor,
        'shadowBlur': shadowBlur,
        'shadowY': shadowY,
        'iconKey': iconKey,
        'iconSize': iconSize,
        'ratingMax': ratingMax,
        'ratingStyle': ratingStyle,
        'ratingEmptyColor': ratingEmptyColor,
      };

  /// Copy with explicit `clear*` flags for the nullable text/image props.
  CardLayer copyWith({
    String? name,
    double? x,
    double? y,
    double? width,
    double? height,
    double? rotation,
    double? opacity,
    bool? visible,
    bool? locked,
    String? text,
    String? bind,
    bool clearBind = false,
    int? color,
    double? fontSize,
    String? fontFamily,
    int? fontWeight,
    double? letterSpacing,
    double? lineHeight,
    String? align,
    int? maxLines,
    bool? upperCase,
    String? imagePath,
    bool clearImage = false,
    String? fit,
    double? radius,
    String? shape,
    int? gradientStart,
    int? gradientEnd,
    bool clearGradient = false,
    double? gradientAngle,
    int? borderColor,
    double? borderWidth,
    int? shadowColor,
    double? shadowBlur,
    double? shadowY,
    String? iconKey,
    double? iconSize,
    double? ratingMax,
    String? ratingStyle,
    int? ratingEmptyColor,
  }) =>
      CardLayer(
        id: id,
        type: type,
        name: name ?? this.name,
        x: x ?? this.x,
        y: y ?? this.y,
        width: width ?? this.width,
        height: height ?? this.height,
        rotation: rotation ?? this.rotation,
        opacity: (opacity ?? this.opacity).clamp(0, 1).toDouble(),
        visible: visible ?? this.visible,
        locked: locked ?? this.locked,
        text: text ?? this.text,
        bind: clearBind ? null : (bind ?? this.bind),
        color: color ?? this.color,
        fontSize: fontSize ?? this.fontSize,
        fontFamily: fontFamily ?? this.fontFamily,
        fontWeight: fontWeight ?? this.fontWeight,
        letterSpacing: letterSpacing ?? this.letterSpacing,
        lineHeight: lineHeight ?? this.lineHeight,
        align: align ?? this.align,
        maxLines: maxLines ?? this.maxLines,
        upperCase: upperCase ?? this.upperCase,
        imagePath: clearImage ? null : (imagePath ?? this.imagePath),
        fit: fit ?? this.fit,
        radius: radius ?? this.radius,
        shape: shape ?? this.shape,
        gradientStart: clearGradient ? null : (gradientStart ?? this.gradientStart),
        gradientEnd: clearGradient ? null : (gradientEnd ?? this.gradientEnd),
        gradientAngle: gradientAngle ?? this.gradientAngle,
        borderColor: borderColor ?? this.borderColor,
        borderWidth: borderWidth ?? this.borderWidth,
        shadowColor: shadowColor ?? this.shadowColor,
        shadowBlur: shadowBlur ?? this.shadowBlur,
        shadowY: shadowY ?? this.shadowY,
        iconKey: iconKey ?? this.iconKey,
        iconSize: iconSize ?? this.iconSize,
        ratingMax: ratingMax ?? this.ratingMax,
        ratingStyle: ratingStyle ?? this.ratingStyle,
        ratingEmptyColor: ratingEmptyColor ?? this.ratingEmptyColor,
      );

  Alignment get alignment {
    switch (align) {
      case 'center':
        return Alignment.center;
      case 'right':
        return Alignment.centerRight;
      default:
        return Alignment.centerLeft;
    }
  }

  TextAlign get textAlign {
    switch (align) {
      case 'center':
        return TextAlign.center;
      case 'right':
        return TextAlign.right;
      default:
        return TextAlign.left;
    }
  }

  static double _d(dynamic raw, double fallback) {
    if (raw is num) return raw.toDouble();
    if (raw is String) return double.tryParse(raw) ?? fallback;
    return fallback;
  }
}

/// Editable, versioned card configuration.
///
/// The canvas uses abstract units so the same design renders at preview size,
/// full-screen size and exported PNG size without coordinate drift.
class CardDesign {
  static const int schemaVersion = 1;

  static const double defaultWidth = 360;
  static const double defaultHeight = 540;

  final String id;
  String name;
  final double width;
  final double height;

  int background;
  int? gradientStart;
  int? gradientEnd;
  double gradientAngle;

  String? backgroundImagePath;
  double backgroundImageOpacity;
  double backgroundOverlay;

  /// Bottom → top.
  List<CardLayer> layers;

  String? templateId;
  DateTime createdAt;
  DateTime updatedAt;

  CardDesign({
    required this.id,
    required this.name,
    this.width = defaultWidth,
    this.height = defaultHeight,
    this.background = 0xFF0A0E14,
    this.gradientStart,
    this.gradientEnd,
    this.gradientAngle = 135,
    this.backgroundImagePath,
    this.backgroundImageOpacity = 1,
    this.backgroundOverlay = 0.45,
    List<CardLayer>? layers,
    this.templateId,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : layers = layers ?? <CardLayer>[],
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  double get aspectRatio => width / height;

  factory CardDesign.fromMap(Map<dynamic, dynamic> map) {
    final rawLayers = map['layers'];
    return CardDesign(
      id: (map['id'] as String?) ?? 'design',
      name: (map['name'] as String?) ?? 'কার্ড',
      width: _d(map['width'], defaultWidth).clamp(1, 4000).toDouble(),
      height: _d(map['height'], defaultHeight).clamp(1, 4000).toDouble(),
      background: (map['background'] as num?)?.toInt() ?? 0xFF0A0E14,
      gradientStart: (map['gradientStart'] as num?)?.toInt(),
      gradientEnd: (map['gradientEnd'] as num?)?.toInt(),
      gradientAngle: _d(map['gradientAngle'], 135),
      backgroundImagePath: map['backgroundImagePath'] as String?,
      backgroundImageOpacity: _d(map['backgroundImageOpacity'], 1)
          .clamp(0, 1)
          .toDouble(),
      backgroundOverlay:
          _d(map['backgroundOverlay'], 0.45).clamp(0, 1).toDouble(),
      layers: rawLayers is List
          ? rawLayers
              .whereType<Map>()
              .where((m) => CardLayerType.tryParse(m['type'] as String?) != null)
              .map(CardLayer.fromMap)
              .toList(growable: true)
          : <CardLayer>[],
      templateId: map['templateId'] as String?,
      createdAt: _date(map['createdAt']),
      updatedAt: _date(map['updatedAt']),
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
        'schemaVersion': schemaVersion,
        'id': id,
        'name': name,
        'width': width,
        'height': height,
        'background': background,
        'gradientStart': gradientStart,
        'gradientEnd': gradientEnd,
        'gradientAngle': gradientAngle,
        'backgroundImagePath': backgroundImagePath,
        'backgroundImageOpacity': backgroundImageOpacity,
        'backgroundOverlay': backgroundOverlay,
        'layers': layers.map((l) => l.toMap()).toList(growable: false),
        'templateId': templateId,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  CardDesign copyWith({
    String? name,
    double? width,
    double? height,
    int? background,
    int? gradientStart,
    int? gradientEnd,
    bool clearGradient = false,
    double? gradientAngle,
    String? backgroundImagePath,
    bool clearBackgroundImage = false,
    double? backgroundImageOpacity,
    double? backgroundOverlay,
    List<CardLayer>? layers,
    String? templateId,
    DateTime? updatedAt,
  }) =>
      CardDesign(
        id: id,
        name: name ?? this.name,
        width: width ?? this.width,
        height: height ?? this.height,
        background: background ?? this.background,
        gradientStart:
            clearGradient ? null : (gradientStart ?? this.gradientStart),
        gradientEnd: clearGradient ? null : (gradientEnd ?? this.gradientEnd),
        gradientAngle: gradientAngle ?? this.gradientAngle,
        backgroundImagePath: clearBackgroundImage
            ? null
            : (backgroundImagePath ?? this.backgroundImagePath),
        backgroundImageOpacity:
            backgroundImageOpacity ?? this.backgroundImageOpacity,
        backgroundOverlay: backgroundOverlay ?? this.backgroundOverlay,
        layers: layers ?? List<CardLayer>.from(this.layers),
        templateId: templateId ?? this.templateId,
        createdAt: createdAt,
        updatedAt: updatedAt ?? DateTime.now(),
      );

  /// A copy with a fresh identity — used when applying a template or cloning.
  CardDesign detached({
    String? id,
    String? name,
    String? templateId,
  }) =>
      CardDesign(
        id: id ?? 'design_${DateTime.now().microsecondsSinceEpoch}',
        name: name ?? this.name,
        width: width,
        height: height,
        background: background,
        gradientStart: gradientStart,
        gradientEnd: gradientEnd,
        gradientAngle: gradientAngle,
        backgroundImagePath: backgroundImagePath,
        backgroundImageOpacity: backgroundImageOpacity,
        backgroundOverlay: backgroundOverlay,
        layers: List<CardLayer>.from(layers),
        templateId: templateId,
      );

  CardLayer? layerById(String id) {
    for (final l in layers) {
      if (l.id == id) return l;
    }
    return null;
  }

  int indexOf(String id) => layers.indexWhere((l) => l.id == id);

  CardDesign addLayer(CardLayer layer) {
    layers = <CardLayer>[...layers, layer];
    updatedAt = DateTime.now();
    return this;
  }

  CardDesign replaceLayer(CardLayer layer) {
    final index = layers.indexWhere((l) => l.id == layer.id);
    if (index < 0) return this;
    final next = List<CardLayer>.from(layers)..[index] = layer;
    layers = next;
    updatedAt = DateTime.now();
    return this;
  }

  CardDesign removeLayer(String id) {
    layers = layers.where((l) => l.id != id).toList(growable: true);
    updatedAt = DateTime.now();
    return this;
  }

  CardDesign duplicateLayer(String id) {
    final index = layers.indexWhere((l) => l.id == id);
    if (index < 0) return this;
    final source = layers[index];
    final copy = _cloneLayer(
      source,
      id: '${source.id}_copy_${DateTime.now().microsecondsSinceEpoch}',
      name: '${source.name} কপি',
      x: source.x + 12,
      y: source.y + 12,
    );
    layers = List<CardLayer>.from(layers)..insert(index + 1, copy);
    updatedAt = DateTime.now();
    return this;
  }

  /// Moves a layer between render positions (clamped, never throws).
  CardDesign moveLayer(int from, int to) {
    if (from < 0 || from >= layers.length) return this;
    final list = List<CardLayer>.from(layers);
    final clampedTo = math.max(0, math.min(to, list.length - 1));
    final layer = list.removeAt(from);
    list.insert(clampedTo, layer);
    layers = list;
    updatedAt = DateTime.now();
    return this;
  }

  /// Maps the layer box onto the canvas rect, scaled to the canvas size.
  Rect rectFor(CardLayer layer) => Rect.fromLTWH(
        layer.x,
        layer.y,
        math.max(1, layer.width),
        math.max(1, layer.height),
      );

  static CardLayer _cloneLayer(
    CardLayer l, {
    required String id,
    required String name,
    double? x,
    double? y,
  }) =>
      CardLayer(
        id: id,
        type: l.type,
        name: name,
        x: x ?? l.x,
        y: y ?? l.y,
        width: l.width,
        height: l.height,
        rotation: l.rotation,
        opacity: l.opacity,
        visible: l.visible,
        locked: false,
        text: l.text,
        bind: l.bind,
        color: l.color,
        fontSize: l.fontSize,
        fontFamily: l.fontFamily,
        fontWeight: l.fontWeight,
        letterSpacing: l.letterSpacing,
        lineHeight: l.lineHeight,
        align: l.align,
        maxLines: l.maxLines,
        upperCase: l.upperCase,
        imagePath: l.imagePath,
        fit: l.fit,
        radius: l.radius,
        shape: l.shape,
        gradientStart: l.gradientStart,
        gradientEnd: l.gradientEnd,
        gradientAngle: l.gradientAngle,
        borderColor: l.borderColor,
        borderWidth: l.borderWidth,
        shadowColor: l.shadowColor,
        shadowBlur: l.shadowBlur,
        shadowY: l.shadowY,
        iconKey: l.iconKey,
        iconSize: l.iconSize,
        ratingMax: l.ratingMax,
        ratingStyle: l.ratingStyle,
        ratingEmptyColor: l.ratingEmptyColor,
      );

  static double _d(dynamic raw, double fallback) {
    if (raw is num) return raw.toDouble();
    if (raw is String) return double.tryParse(raw) ?? fallback;
    return fallback;
  }

  static DateTime _date(dynamic raw) {
    if (raw is DateTime) return raw;
    if (raw is String) return DateTime.tryParse(raw) ?? DateTime.now();
    if (raw is num) return DateTime.fromMillisecondsSinceEpoch(raw.toInt());
    return DateTime.now();
  }
}
