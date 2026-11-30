/// Phase 9 — NEBULA design tokens and adaptive performance profile.
///
/// The palette is taken verbatim from `ai_studio_code.txt`. The only adaptation
/// is the use of Flutter's current `Color.withValues(alpha:)` API instead of
/// the older `withAlpha()` helper. Nothing here touches global app theme.
library;

import 'package:flutter/material.dart';

@immutable
class NebulaColors {
  const NebulaColors._();

  static const Color midnight = Color(0xFF050712);
  static const Color deepSpace = Color(0xFF0B1024);
  static const Color glassDark = Color(0xFF10162F);

  static const Color electricBlue = Color(0xFF2F6BFF);
  static const Color violet = Color(0xFF7C3AED);
  static const Color neonMagenta = Color(0xFFEC4899);
  static const Color cyan = Color(0xFF00E5FF);
  static const Color emerald = Color(0xFF10B981);
  static const Color amber = Color(0xFFF59E0B);
  static const Color danger = Color(0xFFFB7185);

  static const Color textPrimary = Color(0xFFF8FAFC);
  static const Color textSecondary = Color(0xFF94A3B8);
  static const Color textMuted = Color(0xFF64748B);

  static Color alpha(Color color, double opacity) =>
      color.withValues(alpha: opacity.clamp(0.0, 1.0));

  static const LinearGradient backgroundGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: <Color>[midnight, deepSpace, glassDark],
  );

  static const LinearGradient primaryGlowGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: <Color>[neonMagenta, violet, electricBlue, cyan],
  );

  static const LinearGradient ctaGradient = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: <Color>[Color(0xFF9333EA), Color(0xFF3B82F6), Color(0xFF00D4FF)],
  );

  static const LinearGradient cardBorderGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: <Color>[
      Color(0x88EC4899),
      Color(0x667C3AED),
      Color(0x552F6BFF),
      Color(0x8800E5FF),
    ],
  );

  static const LinearGradient cardFillGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: <Color>[Color(0xCC10162F), Color(0x800B1024)],
  );

  static const RadialGradient orbCoreGradient = RadialGradient(
    center: Alignment.center,
    radius: 0.72,
    colors: <Color>[
      Color(0xCC00E5FF),
      Color(0xAA2F6BFF),
      Color(0x667C3AED),
      Color(0x0010162F),
    ],
  );
}

@immutable
class NebulaSpacing {
  const NebulaSpacing._();

  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;

  static const double cardRadius = 24;
  static const double pillRadius = 999;
}

/// Runtime effect budget. Low-end and accessibility profiles never enable
/// blur, particles or ambient motion; haptics remain available because they
/// do not affect frame rate.
@immutable
class NebulaPerfConfig {
  const NebulaPerfConfig({
    this.enableBlur = true,
    this.blurSigma = 14.0,
    this.particleCount = 28,
    this.enableAmbientAnimation = true,
    this.enableHaptics = true,
  });

  const NebulaPerfConfig.lowEnd()
    : enableBlur = false,
      blurSigma = 0.0,
      particleCount = 0,
      enableAmbientAnimation = false,
      enableHaptics = true;

  final bool enableBlur;
  final double blurSigma;
  final int particleCount;
  final bool enableAmbientAnimation;
  final bool enableHaptics;

  bool get enableParticles => enableAmbientAnimation && particleCount > 0;

  double get effectiveBlurSigma =>
      enableBlur && blurSigma > 0 ? blurSigma : 0.0;

  NebulaPerfConfig copyWith({
    bool? enableBlur,
    double? blurSigma,
    int? particleCount,
    bool? enableAmbientAnimation,
    bool? enableHaptics,
  }) => NebulaPerfConfig(
    enableBlur: enableBlur ?? this.enableBlur,
    blurSigma: blurSigma ?? this.blurSigma,
    particleCount: particleCount ?? this.particleCount,
    enableAmbientAnimation:
        enableAmbientAnimation ?? this.enableAmbientAnimation,
    enableHaptics: enableHaptics ?? this.enableHaptics,
  );

  /// Accessibility reduced motion always wins over an injected override.
  static NebulaPerfConfig fromContext(
    BuildContext context, {
    NebulaPerfConfig? override,
  }) {
    final config = override ?? const NebulaPerfConfig();
    final media = MediaQuery.maybeOf(context);
    if (media == null || !media.disableAnimations) return config;
    return config.copyWith(
      enableBlur: false,
      blurSigma: 0.0,
      particleCount: 0,
      enableAmbientAnimation: false,
    );
  }
}
