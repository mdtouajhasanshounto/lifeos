import 'package:flutter/material.dart';
import 'package:lifeos/theme/app_theme.dart';

/// Theme Engine থেকে background রং/design control।
///
/// Settings box-এ থাকে:
/// - `bg_preset` (int): 0 = থিম অনুযায়ী, 1.. = preset, -1 = নিজের রং
/// - `bg_custom` (int): নিজের বেছে নেওয়া রং (ARGB)
/// - `bg_pattern` (int): 0 সাধারণ, 1 আলোর গোলক, 2 ফুলের ছাপ, 3 ঢেউ
class BackgroundPreset {
  final String name;
  final Color top;
  final Color bottom;
  final Color glow;

  const BackgroundPreset(this.name, this.top, this.bottom, this.glow);
}

abstract final class BackgroundPresets {
  static const customIndex = -1;
  static const themeIndex = 0;

  static const presets = <BackgroundPreset>[
    BackgroundPreset(
      'গভীর রাত',
      Color(0xFF14213D),
      Color(0xFF0B1026),
      Color(0xFF6B7BFF),
    ),
    BackgroundPreset(
      'সবুজ বাগান',
      Color(0xFF0D3B2E),
      Color(0xFF06150F),
      Color(0xFF2DD4A7),
    ),
    BackgroundPreset(
      'বেগুনি সন্ধ্যা',
      Color(0xFF352264),
      Color(0xFF12091F),
      Color(0xFFB388FF),
    ),
    BackgroundPreset(
      'সমুদ্র',
      Color(0xFF0C3A58),
      Color(0xFF061018),
      Color(0xFF00B0FF),
    ),
    BackgroundPreset(
      'গোলাপি ভোর',
      Color(0xFF4A1440),
      Color(0xFF190811),
      Color(0xFFFF5FA2),
    ),
    BackgroundPreset(
      'সোনালি',
      Color(0xFF4A3010),
      Color(0xFF180E05),
      Color(0xFFFFB020),
    ),
    BackgroundPreset(
      'হালকা সকাল',
      Color(0xFFDEE4FF),
      Color(0xFFF4F6FB),
      Color(0xFF5B5BD6),
    ),
    BackgroundPreset(
      'পুদিনা',
      Color(0xFFD1F2E6),
      Color(0xFFF2FBF7),
      Color(0xFF00897B),
    ),
  ];

  /// নিজের রং বেছে নেওয়ার swatch।
  static const customColors = <Color>[
    Color(0xFF14532D),
    Color(0xFF1E3A8A),
    Color(0xFF5B21B6),
    Color(0xFF9D174D),
    Color(0xFF92400E),
    Color(0xFF0F766E),
    Color(0xFF334155),
    Color(0xFF7C2D12),
    Color(0xFF365314),
    Color(0xFF831843),
  ];

  static const patternNames = ['সাধারণ', 'আলোর গোলক', 'ফুলের ছাপ', 'ঢেউ'];

  /// বর্তমান settings অনুযায়ী background gradient-এর রং।
  static ({Color top, Color bottom, Color glow}) resolve(
    AppColors c, {
    required int preset,
    required int? customColor,
  }) {
    if (preset == customIndex && customColor != null) {
      final base = Color(customColor);
      return (
        top: Color.lerp(base, Colors.black, 0.25)!,
        bottom: Color.lerp(base, Colors.black, 0.72)!,
        glow: Color.lerp(base, Colors.white, 0.25)!,
      );
    }
    if (preset >= 1 && preset <= presets.length) {
      final p = presets[preset - 1];
      return (top: p.top, bottom: p.bottom, glow: p.glow);
    }
    return (top: c.gradientTop, bottom: c.gradientBottom, glow: c.glow);
  }
}
