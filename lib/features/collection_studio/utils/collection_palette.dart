import 'package:flutter/material.dart';

/// Collection Studio visual identity.
///
/// The feature keeps its own accent palette so the premium red/black look is
/// stable across LifeOS themes, while surfaces/text still come from the active
/// [AppColors] where readability matters.
class CollectionPalette {
  CollectionPalette._();

  static const background = Color(0xFF0A0E14);
  static const surface = Color(0xFF141A22);
  static const surfaceHigh = Color(0xFF1B222C);
  static const primary = Color(0xFFFF3B5C);
  static const deepRed = Color(0xFFD90429);
  static const accent = Color(0xFFFF5470);
  static const gold = Color(0xFFFFC400);
  static const purple = Color(0xFFB388FF);

  static const border = Color(0x22FFFFFF);
  static const borderStrong = Color(0x33FF3B5C);

  /// Per-category accents used when a category has no custom colour.
  static const categoryColors = <String, Color>{
    'movie': Color(0xFFFF3B5C),
    'series': Color(0xFFB388FF),
    'book': Color(0xFFFFC400),
    'game': Color(0xFF4FC3F7),
    'anime': Color(0xFFFF8A65),
    'music': Color(0xFF81C784),
    'course': Color(0xFF64B5F6),
    'document': Color(0xFF9E9E9E),
    'gadget': Color(0xFF4DB6AC),
    'place': Color(0xFFA1887F),
    'memory': Color(0xFFFF80AB),
  };

  static Color forCategory(String id) =>
      categoryColors[id] ?? primary;

  /// Soft fill for chips/badges derived from an accent colour.
  static Color soft(Color color, [double alpha = 0.14]) =>
      color.withValues(alpha: alpha);

  static LinearGradient surfaceGradient({Color? tint}) => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          (tint ?? surface).withValues(alpha: 0.55),
          surface.withValues(alpha: 0.85),
          background.withValues(alpha: 0.95),
        ],
        stops: const [0, 0.55, 1],
      );

  /// Matches the gold → red used for premium badges.
  static const premiumGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [gold, accent, deepRed],
  );
}
