import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../../services/ai_enhancer.dart';
import '../models/card_design.dart';
import '../models/collection_category.dart';
import '../models/collection_item.dart';
import '../models/metadata_keys.dart';

/// Result of an AI card-design request.
class CollectionAiCardResult {
  const CollectionAiCardResult({
    this.design,
    this.error,
    this.usedOnline = false,
  });

  final CardDesign? design;
  final String? error;
  final bool usedOnline;

  bool get ok => design != null;
}

/// Turns a free-text idea into a **validated** [CardDesign].
///
/// Safety model:
///  * the model only returns JSON data — nothing is executed;
///  * every layer type, binding, colour and coordinate is validated here;
///  * the result is a *draft*: the caller must show a preview and the user must
///    confirm before it replaces the item's saved design.
class CollectionAiCardDesigner {
  CollectionAiCardDesigner._();

  static const int maxLayers = 18;

  static const _system = '''
You are a senior mobile card designer for a Bengali personal collection app.
You output ONLY one JSON object. No markdown, no comments, no code.

Canvas is 360 x 540 units. Layers are absolute rectangles inside it.

JSON schema:
{
  "name": "short design name",
  "background": {
    "color": "#0A0E14"            // OR use gradientStart/gradientEnd
    "gradientStart": "#D90429",
    "gradientEnd": "#0A0E14",
    "angle": 135
  },
  "layers": [
    {
      "type": "text",             // text | image | shape | icon | rating | badge
      "name": "Bengali layer name",
      "x": 24, "y": 400, "width": 240, "height": 44,
      "bind": "title",            // optional data binding
      "text": "fallback text",    // optional
      "fontSize": 22, "fontWeight": 700, "color": "#FFFFFF",
      "align": "left",            // left | center | right
      "radius": 0, "opacity": 1, "rotation": 0,
      "maxLines": 2, "upperCase": false,
      "fit": "cover",             // image only
      "iconKey": "star",          // icon only
      "ratingStyle": "stars",     // rating only
      "ratingMax": 5
    }
  ]
}

Rules:
- At most 18 layers. Keep text inside the 360x540 canvas.
- Allowed bindings: title, subtitle, description, review, notes, status, rating,
  progress, year, quote, tags, category, playtime, season, episode, cover,
  meta.<fieldKey> (field keys listed by the user).
- image layers must use bind "cover" (the item poster).
- Text colours must be readable on the background; Bengali labels are welcome.
- Layered depth: shapes/image first, text/rating/badge last.
- Never invent new bindings or layer types. No URLs, no HTML, no code.
''';

  /// Requests a design and validates it. Returns an error instead of throwing.
  static Future<CollectionAiCardResult> design({
    required CollectionCategory category,
    required CollectionItem item,
    required CardDesign base,
    String? prompt,
  }) async {
    final bindings = _allowedBindings(category);
    final contextLines = <String>[
      'Category: ${category.name} (${category.id})',
      'Item title: ${item.title}',
      if ((item.subtitle ?? '').isNotEmpty) 'Subtitle: ${item.subtitle}',
      if (item.rating != null) 'Rating: ${item.rating}',
      'Status: ${CollectionStatus.label(item.status)}',
      'Allowed meta keys: ${(category.fields).map((f) => f.key).join(', ')}',
      'Allowed bindings: ${bindings.join(', ')}',
      'Canvas: ${base.width.toInt()} x ${base.height.toInt()}',
      if (prompt != null && prompt.trim().isNotEmpty)
        'User request: ${prompt.trim()}',
    ];

    final raw = await AiEnhancer.completeJson(
      _system,
      contextLines.join('\n'),
      task: 'Collection কার্ড',
    );
    if (raw == null) {
      return const CollectionAiCardResult(
        error: 'AI key বসানো হয়নি। Settings → AI সেটিংস থেকে নিজের '
            'Gemini/ChatGPT key বসান, অথবা নিজে লেয়ার সাজান।',
      );
    }
    return _parse(raw, base, bindings);
  }

  // ---------------------------------------------------------------------------
  // Parsing + validation
  // ---------------------------------------------------------------------------

  static CollectionAiCardResult _parse(
    String raw,
    CardDesign base,
    Set<String> bindings,
  ) {
    final map = _extract(raw);
    if (map == null) {
      return const CollectionAiCardResult(
        error: 'AI-এর উত্তর বৈধ JSON ছিল না। আবার চেষ্টা করুন।',
      );
    }
    final rawLayers = map['layers'];
    if (rawLayers is! List || rawLayers.isEmpty) {
      return const CollectionAiCardResult(
        error: 'AI কোনো লেয়ার দেয়নি। আরেকটু নির্দিষ্ট নির্দেশনা দিন।',
      );
    }

    final design = CardDesign(
      id: 'ai_${DateTime.now().microsecondsSinceEpoch}',
      name: _text(map['name'], fallback: '${base.name} (AI)', max: 40),
      width: base.width,
      height: base.height,
    );

    final background = map['background'];
    if (background is Map) {
      final start = _color(background['gradientStart']);
      final end = _color(background['gradientEnd']);
      if (start != null && end != null) {
        design.gradientStart = start;
        design.gradientEnd = end;
        design.gradientAngle =
            _number(background['angle'], 135).clamp(0, 360).toDouble();
      } else {
        final color = _color(background['color']);
        if (color != null) design.background = color;
      }
    }

    final layers = <CardLayer>[];
    for (var i = 0; i < rawLayers.length && layers.length < maxLayers; i++) {
      final rawLayer = rawLayers[i];
      if (rawLayer is! Map) continue;
      final layer = _layer(rawLayer, design, bindings, i);
      if (layer != null) layers.add(layer);
    }
    if (layers.isEmpty) {
      return const CollectionAiCardResult(
        error: 'AI-এর লেয়ারগুলো বৈধ ছিল না। আবার চেষ্টা করুন।',
      );
    }
    design.layers = layers;
    return CollectionAiCardResult(design: design, usedOnline: true);
  }

  static CardLayer? _layer(
    Map raw,
    CardDesign design,
    Set<String> bindings,
    int index,
  ) {
    final type = CardLayerType.tryParse(raw['type'] as String?);
    if (type == null) return null;

    final width =
        _number(raw['width'], 120).clamp(8, design.width * 1.5).toDouble();
    final height =
        _number(raw['height'], 40).clamp(8, design.height * 1.5).toDouble();
    final x = _number(raw['x'], 0)
        .clamp(-design.width * 0.2, design.width)
        .toDouble();
    final y = _number(raw['y'], 0)
        .clamp(-design.height * 0.2, design.height)
        .toDouble();

    var bind = (raw['bind'] as String?)?.trim();
    if (bind != null && bind.isEmpty) bind = null;
    if (bind != null && !bindings.contains(bind)) bind = null;

    if (type == CardLayerType.image) {
      bind = 'cover';
    }

    final align = switch (raw['align']) {
      'center' => 'center',
      'right' => 'right',
      _ => 'left',
    };

    return CardLayer(
      id: 'ai_${index}_${DateTime.now().microsecondsSinceEpoch}',
      type: type,
      name: _text(
        raw['name'],
        fallback: _defaultName(type),
        max: 40,
      ),
      x: x,
      y: y,
      width: width,
      height: height,
      rotation: _number(raw['rotation'], 0).clamp(-45, 45).toDouble(),
      opacity: _number(raw['opacity'], 1).clamp(0.1, 1).toDouble(),
      text: _textOrNull(raw['text'], 200),
      bind: bind,
      color: _color(raw['color']),
      fontSize: type == CardLayerType.text || type == CardLayerType.badge
          ? _number(raw['fontSize'], 18).clamp(8, 72).toDouble()
          : null,
      fontWeight: _number(raw['fontWeight'], 700).clamp(300, 900).round(),
      align: align,
      maxLines: _number(raw['maxLines'], 2).clamp(1, 6).round(),
      upperCase: raw['upperCase'] == true,
      fit: type == CardLayerType.image
          ? (raw['fit'] == 'contain'
              ? 'contain'
              : raw['fit'] == 'fill'
                  ? 'fill'
                  : 'cover')
          : null,
      radius: _number(raw['radius'], 0).clamp(0, 60).toDouble(),
      shape: type == CardLayerType.shape
          ? switch (raw['shape']) {
              'circle' => 'circle',
              'rounded' => 'rounded',
              _ => 'rect',
            }
          : null,
      iconKey: type == CardLayerType.icon ? _iconKey(raw['iconKey']) : null,
      iconSize: type == CardLayerType.icon
          ? _number(raw['iconSize'], math.min(width, height))
              .clamp(8, 160)
              .toDouble()
          : null,
      ratingMax: _number(raw['ratingMax'], 5).clamp(1, 10).toDouble(),
      ratingStyle: type == CardLayerType.rating
          ? switch (raw['ratingStyle']) {
              'score' => 'score',
              'bar' => 'bar',
              _ => 'stars',
            }
          : null,
    );
  }

  static Map<String, dynamic>? _extract(String raw) {
    final text = raw.trim();
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    try {
      final decoded = jsonDecode(text.substring(start, end + 1));
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  static Set<String> _allowedBindings(CollectionCategory category) {
    final binds = <String>{
      'title',
      'subtitle',
      'description',
      'review',
      'notes',
      'status',
      'rating',
      'progress',
      'year',
      'quote',
      'tags',
      'category',
      'playtime',
      'season',
      'episode',
      'cover',
    };
    for (final field in category.fields) {
      binds.add('meta.${field.key}');
    }
    binds.add('meta.${MetadataKeys.releaseYear}');
    return binds;
  }

  static double _number(dynamic raw, double fallback) {
    if (raw is num) return raw.toDouble();
    if (raw is String) return double.tryParse(raw) ?? fallback;
    return fallback;
  }

  static int? _color(dynamic raw) {
    if (raw is num) {
      final value = raw.toInt();
      if (value <= 0xFFFFFF) return 0xFF000000 | value;
      return value;
    }
    if (raw is String) {
      var hex = raw.trim().replaceFirst('#', '');
      if (hex.length == 6) hex = 'FF$hex';
      if (hex.length == 8) {
        return int.tryParse(hex, radix: 16);
      }
    }
    return null;
  }

  static String _text(dynamic raw, {required String fallback, int max = 40}) {
    final text = _textOrNull(raw, max);
    return text ?? fallback;
  }

  static String? _textOrNull(dynamic raw, int max) {
    if (raw is! String) return null;
    final clean = raw
        .replaceAll(RegExp(r'[\u0000-\u001F]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (clean.isEmpty) return null;
    return clean.length <= max ? clean : clean.substring(0, max);
  }

  static String _iconKey(dynamic raw) {
    const allowed = <String>{
      'movie',
      'series',
      'book',
      'game',
      'anime',
      'music',
      'course',
      'document',
      'gadget',
      'place',
      'memory',
      'star',
      'favorite',
      'camera',
      'art',
      'food',
      'travel',
      'sport',
      'science',
      'work',
      'plant',
      'pet',
      'cars',
      'comic',
      'podcast',
    };
    final key = raw is String ? raw.trim() : '';
    return allowed.contains(key) ? key : 'star';
  }

  static String _defaultName(CardLayerType type) {
    switch (type) {
      case CardLayerType.text:
        return 'লেখা';
      case CardLayerType.image:
        return 'পোস্টার';
      case CardLayerType.shape:
        return 'আকৃতি';
      case CardLayerType.icon:
        return 'আইকন';
      case CardLayerType.rating:
        return 'রেটিং';
      case CardLayerType.badge:
        return 'ব্যাজ';
    }
  }

  /// Small helper for tests: validates a raw AI payload without network access.
  @visibleForTesting
  static CollectionAiCardResult validateForTest(
    String raw, {
    required CardDesign base,
    CollectionCategory? category,
  }) {
    return _parse(raw, base, _allowedBindings(category ?? _testCategory));
  }

  static final CollectionCategory _testCategory = CollectionCategory(
    id: 'test',
    name: 'টেস্ট',
    iconKey: 'folder',
    colorValue: 0xFFFF3B5C,
  );
}
