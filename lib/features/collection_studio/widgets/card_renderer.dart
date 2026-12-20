import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/card_design.dart';
import '../models/collection_category.dart';
import '../models/collection_item.dart';
import '../services/card_binding_resolver.dart';
import '../utils/collection_icons.dart';

/// Renders a saved [CardDesign] using real item data.
///
/// The design canvas is expressed in abstract units (default 360x540); the
/// whole canvas is drawn at that size and scaled with a [FittedBox], so a
/// preview, a full-screen editor and a 3x PNG export all share the exact same
/// layout maths. That is what keeps exports identical to the on-screen card.
class CardRenderer extends StatelessWidget {
  const CardRenderer({
    super.key,
    required this.design,
    this.item,
    this.category,
    this.selectedLayerId,
    this.showEmptyPlaceholders = false,
    this.skipInvisible = true,
  });

  final CardDesign design;
  final CollectionItem? item;
  final CollectionCategory? category;

  /// Draws a thin selection outline around this layer (editor only).
  final String? selectedLayerId;

  /// Editor only: shows `layer.text` / dashed boxes when data is empty.
  final bool showEmptyPlaceholders;

  final bool skipInvisible;

  /// Renders at a fixed pixel box (used by the exporter and grid previews).
  static Widget sized({
    required CardDesign design,
    double? width,
    double? height,
    CollectionItem? item,
    CollectionCategory? category,
  }) {
    return SizedBox(
      width: width ?? design.width,
      height: height ?? design.height,
      child: CardRenderer(design: design, item: item, category: category),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.contain,
      alignment: Alignment.center,
      child: SizedBox(
        width: design.width,
        height: design.height,
        child: ClipRect(
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned.fill(child: _background()),
              for (final layer in design.layers) ..._layer(layer),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Background
  // ---------------------------------------------------------------------------

  Widget _background() {
    final gradient = design.gradientStart != null && design.gradientEnd != null
        ? _gradient()
        : null;
    final image = design.backgroundImagePath;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: gradient == null ? Color(design.background) : null,
        gradient: gradient,
      ),
      child: image == null || image.isEmpty
          ? null
          : Stack(
              fit: StackFit.expand,
              children: [
                Opacity(
                  opacity: design.backgroundImageOpacity.clamp(0, 1),
                  child: _fileImage(image, fit: BoxFit.cover),
                ),
                if (design.backgroundOverlay > 0)
                  ColoredBox(
                    color: Colors.black.withValues(alpha: design.backgroundOverlay),
                  ),
              ],
            ),
    );
  }

  LinearGradient _gradient() {
    final radians = design.gradientAngle * math.pi / 180;
    final x = math.cos(radians);
    final y = math.sin(radians);
    return LinearGradient(
      begin: Alignment(x, y),
      end: Alignment(-x, -y),
      colors: [Color(design.gradientStart!), Color(design.gradientEnd!)],
    );
  }

  // ---------------------------------------------------------------------------
  // Layers
  // ---------------------------------------------------------------------------

  Iterable<Widget> _layer(CardLayer layer) sync* {
    if (skipInvisible && !layer.visible) return;
    final child = _content(layer);
    final selected = selectedLayerId == layer.id;
    yield Positioned(
      left: layer.x,
      top: layer.y,
      width: math.max(1, layer.width),
      height: math.max(1, layer.height),
      child: Opacity(
        opacity: layer.opacity.clamp(0, 1),
        child: Transform.rotate(
          angle: layer.rotation * math.pi / 180,
          child: selected
              ? DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: const Color(0xFFFF3B5C), width: 2),
                  ),
                  child: child,
                )
              : child,
        ),
      ),
    );
  }

  Widget _content(CardLayer layer) {
    switch (layer.type) {
      case CardLayerType.text:
        return _text(layer);
      case CardLayerType.image:
        return _image(layer);
      case CardLayerType.shape:
        return _shape(layer);
      case CardLayerType.icon:
        return _icon(layer);
      case CardLayerType.rating:
        return _rating(layer);
      case CardLayerType.badge:
        return _badge(layer);
    }
  }

  CardBindingResolver get _resolver =>
      CardBindingResolver(item: item ?? _emptyItem, category: category);

  Widget _text(CardLayer layer) {
    final bound = _resolver.resolve(layer.bind);
    final fallback = layer.text ?? (showEmptyPlaceholders ? layer.name : '');
    var text = bound.trim().isEmpty ? fallback : bound;
    if (layer.upperCase) text = text.toUpperCase();
    final style = TextStyle(
      color: Color(layer.color ?? 0xFFFFFFFF),
      fontSize: layer.fontSize ?? 16,
      fontWeight: _weight(layer.fontWeight ?? 400),
      letterSpacing: layer.letterSpacing,
      height: layer.lineHeight,
      fontFamily: layer.fontFamily,
    );
    return Align(
      alignment: layer.alignment,
      child: Text(
        text,
        textAlign: layer.textAlign,
        maxLines: layer.maxLines,
        overflow: TextOverflow.ellipsis,
        style: style,
      ),
    );
  }

  Widget _image(CardLayer layer) {
    final path = _imagePathFor(layer);
    final radius = BorderRadius.circular(layer.radius);
    final fit = switch (CardImageFit.parse(layer.fit)) {
      CardImageFit.contain => BoxFit.contain,
      CardImageFit.fill => BoxFit.fill,
      CardImageFit.cover => BoxFit.cover,
    };
    return ClipRRect(
      borderRadius: radius,
      child: path == null || path.isEmpty
          ? _imagePlaceholder()
          : _fileImage(path, fit: fit),
    );
  }

  String? _imagePathFor(CardLayer layer) {
    if (layer.bind == 'cover') {
      final cover = item?.coverImagePath;
      if (cover != null && cover.isNotEmpty) return cover;
    }
    if (layer.imagePath != null && layer.imagePath!.isNotEmpty) {
      return layer.imagePath;
    }
    if (layer.bind == null || layer.bind!.isEmpty) {
      final cover = item?.coverImagePath;
      if (cover != null && cover.isNotEmpty) return cover;
    }
    return null;
  }

  Widget _imagePlaceholder() {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1B222C), Color(0xFF0A0E14)],
        ),
      ),
      child: Center(
        child: Icon(
          Icons.image_outlined,
          color: Colors.white.withValues(alpha: 0.25),
          size: 28,
        ),
      ),
    );
  }

  Widget _fileImage(String path, {required BoxFit fit}) {
    // `errorBuilder` keeps a deleted cache file from breaking the card.
    return Image.file(
      File(path),
      fit: fit,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => _imagePlaceholder(),
    );
  }

  Widget _shape(CardLayer layer) {
    final gradient = layer.gradientStart != null && layer.gradientEnd != null
        ? LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(layer.gradientStart!), Color(layer.gradientEnd!)],
          )
        : null;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: gradient == null && layer.color != null
            ? Color(layer.color!)
            : null,
        gradient: gradient,
        shape: layer.shape == 'circle' ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: layer.shape == 'circle'
            ? null
            : BorderRadius.circular(layer.radius),
        border: layer.borderWidth > 0 && layer.borderColor != null
            ? Border.all(
                color: Color(layer.borderColor!),
                width: layer.borderWidth,
              )
            : null,
        boxShadow: layer.shadowColor != null && layer.shadowBlur > 0
            ? [
                BoxShadow(
                  color: Color(layer.shadowColor!),
                  blurRadius: layer.shadowBlur,
                  offset: Offset(0, layer.shadowY),
                ),
              ]
            : null,
      ),
    );
  }

  Widget _icon(CardLayer layer) {
    return FittedBox(
      fit: BoxFit.contain,
      child: Icon(
        CollectionIcons.of(layer.iconKey ?? 'star'),
        color: Color(layer.color ?? 0xFFFFFFFF),
        size: layer.iconSize ?? layer.height,
      ),
    );
  }

  Widget _rating(CardLayer layer) {
    final value = _resolver.rating ?? 0;
    final max = layer.ratingMax <= 0 ? 5.0 : layer.ratingMax;
    final color = Color(layer.color ?? 0xFFFFC400);
    final emptyColor =
        Color(layer.ratingEmptyColor ?? 0x33FFFFFF);
    switch (layer.ratingStyle ?? 'stars') {
      case 'score':
        return Align(
          alignment: layer.alignment,
          child: Text(
            '${value.toStringAsFixed(1)}/$max',
            style: TextStyle(
              color: color,
              fontSize: layer.fontSize ?? 16,
              fontWeight: _weight(layer.fontWeight ?? 700),
            ),
          ),
        );
      case 'bar':
        return Align(
          alignment: Alignment.center,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LinearProgressIndicator(
              value: (value / max).clamp(0, 1),
              minHeight: math.max(2, layer.height),
              color: color,
              backgroundColor: emptyColor,
            ),
          ),
        );
      case 'stars':
      default:
        return FittedBox(
          fit: BoxFit.contain,
          alignment: layer.alignment,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < max; i++)
                Icon(
                  i < value.round()
                      ? Icons.star_rounded
                      : Icons.star_outline_rounded,
                  color: i < value.round() ? color : emptyColor,
                  size: layer.iconSize ?? 18,
                ),
            ],
          ),
        );
    }
  }

  Widget _badge(CardLayer layer) {
    final text = _resolver.resolve(layer.bind, fallback: layer.text ?? '');
    final color = Color(layer.color ?? 0xFFFF3B5C);
    return Align(
      alignment: layer.alignment,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(layer.radius > 0 ? layer.radius : 99),
            border: Border.all(color: color.withValues(alpha: 0.5)),
          ),
          child: Text(
            text,
            maxLines: layer.maxLines ?? 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color,
              fontSize: layer.fontSize ?? 12,
              fontWeight: _weight(layer.fontWeight ?? 800),
              letterSpacing: layer.letterSpacing,
            ),
          ),
        ),
      ),
    );
  }

  static FontWeight _weight(int value) {
    final index = ((value / 100).round() - 1).clamp(0, 8);
    return FontWeight.values[index];
  }
}

CollectionItem get _emptyItem => CollectionItem(
      id: '__preview__',
      categoryId: '',
      title: '',
    );
