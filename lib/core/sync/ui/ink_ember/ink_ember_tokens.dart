/// INK & EMBER — scoped design tokens for the Backup & Sync setup screen.
///
/// This file is intentionally independent of NEBULA and the global app theme.
/// It defines only palette, spacing and a tiny event-driven motion budget so
/// the sketch UI stays cheap on low-end Android devices.
library;

import 'package:flutter/material.dart';

@immutable
class InkEmberColors {
  const InkEmberColors._();

  static const Color background = Color(0xFF0B0B0B);
  static const Color surface = Color(0xFF151311);
  static const Color primary = Color(0xFFFF762E);
  static const Color fire = Color(0xFFF04432);
  static const Color yellow = Color(0xFFFFC928);
  static const Color paper = Color(0xFFF4E8D0);
  static const Color muted = Color(0xFFA99F91);

  /// Very dark warm ink line used between sketch sections.
  static const Color hairline = Color(0xFF2A241F);

  static Color alpha(Color color, double opacity) =>
      color.withValues(alpha: opacity.clamp(0.0, 1.0));
}

@immutable
class InkEmberSpacing {
  const InkEmberSpacing._();

  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 28;

  // হালকা radius (ব্যবহারকারীর নিয়ম): 8–12-এর মধ্যে, বড় গোল কোণ নয়।
  static const double fieldRadius = 10;
  static const double cardRadius = 12;
  static const double buttonRadius = 10;
  static const double badgeRadius = 10;
}

/// Motion budget. No idle ticker, no blur, no particles.
@immutable
class InkEmberMotion {
  const InkEmberMotion({this.enableMotion = true, this.enableHaptics = true});

  const InkEmberMotion.lowEnd() : enableMotion = false, enableHaptics = true;

  final bool enableMotion;
  final bool enableHaptics;

  Duration get micro =>
      enableMotion ? const Duration(milliseconds: 110) : Duration.zero;

  Duration get reveal =>
      enableMotion ? const Duration(milliseconds: 170) : Duration.zero;

  InkEmberMotion copyWith({bool? enableMotion, bool? enableHaptics}) =>
      InkEmberMotion(
        enableMotion: enableMotion ?? this.enableMotion,
        enableHaptics: enableHaptics ?? this.enableHaptics,
      );

  /// Accessibility reduced motion always wins over an injected override.
  static InkEmberMotion fromContext(
    BuildContext context, {
    InkEmberMotion? override,
  }) {
    final config = override ?? const InkEmberMotion();
    final media = MediaQuery.maybeOf(context);
    if (media == null || !media.disableAnimations) return config;
    return config.copyWith(enableMotion: false);
  }
}
