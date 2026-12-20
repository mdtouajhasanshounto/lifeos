import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import 'package:lifeos/theme/app_theme.dart';

/// Design pack — পুরো অ্যাপের চেহারার ধরন।
/// - [glass]: এখনকার glass ধাঁচ (background preset theme engine থেকে)
/// - [notebook]: হাতে লেখা খাতা (কাগজ, টানা লাইন, লাল মার্জিন, কালি)
/// - [dot]: কালো বিন্দু (কালো background/কার্ড, লাল accent, বিন্দু
///   সংখ্যা/শিরোনাম/icon; বাংলা মূল লেখা সাধারণ font-এ)
enum DesignPack { glass, notebook, dot }

/// অ্যাপ খুললে লোগো/splash পর্দার ধরন — Settings থেকে বদলানো যায়।
/// - [dark]: গাঢ় নীল, icon-এর সঙ্গে মিলিয়ে
/// - [glass]: হালকা gradient-এ glass কার্ড
/// - [notebook]: হাতে লেখা খাতা (কাগজ, টানা লাইন, লাল মার্জিন)
/// - [dot]: কালো বিন্দু (কালো পর্দায় বিন্দু দিয়ে LIFEOS)
/// - [theme]: design pack অনুযায়ী (Glass → glass, খাতা → notebook,
///   কালো বিন্দু → dot)
enum SplashStyle { dark, glass, notebook, dot, theme }

/// Splash পছন্দ — Hive `settings` box-এ `splash_style` key-তে থাকে,
/// sync allowlist-এ আছে, বদলালেই সঙ্গে সঙ্গে save।
class SplashSettings {
  static const key = 'splash_style';

  /// Default: Theme অনুযায়ী — pack বদলালে splash-ও নিজে বদলায়।
  static const defaultStyle = SplashStyle.theme;

  static const labels = <SplashStyle, String>{
    SplashStyle.dark: 'গাঢ়',
    SplashStyle.glass: 'Glass হালকা',
    SplashStyle.notebook: 'হাতে লেখা খাতা',
    SplashStyle.dot: 'কালো বিন্দু',
    SplashStyle.theme: 'Theme অনুযায়ী',
  };

  static SplashStyle read(Box<dynamic> box) {
    final v = box.get(key);
    for (final s in SplashStyle.values) {
      if (s.name == v) return s;
    }
    return defaultStyle;
  }

  static Future<void> save(Box<dynamic> box, SplashStyle style) =>
      box.put(key, style.name);

  /// আসলে কোন style দেখাবে — [SplashStyle.theme] হলে pack অনুযায়ী।
  static SplashStyle resolve(SplashStyle style, DesignPack pack) {
    if (style != SplashStyle.theme) return style;
    return switch (pack) {
      DesignPack.notebook => SplashStyle.notebook,
      DesignPack.dot => SplashStyle.dot,
      DesignPack.glass => SplashStyle.glass,
    };
  }
}

/// রঙের পছন্দ (নাম + রং)।
class ColorChoice {
  final String name;
  final Color color;
  const ColorChoice(this.name, this.color);
}

/// Font পছন্দ। [family] null মানে ফোনের সাধারণ font।
class FontChoice {
  final String id;
  final String? family;
  final String label;
  final String sample;
  const FontChoice(this.id, this.family, this.label, this.sample);
}

/// Design pack, রং ও font-এর পছন্দ — Hive `settings` box-এ থাকে,
/// sync allowlist-এ আছে, বদলালেই সঙ্গে সঙ্গে পুরো অ্যাপে ছড়ায়।
class DesignSettings {
  final DesignPack pack;
  final Color paper;
  final Color ink;
  final Color margin;
  final String titleFontId;
  final String bodyFontId;

  const DesignSettings({
    this.pack = DesignPack.glass,
    this.paper = const Color(0xFFFDF6E3),
    this.ink = const Color(0xFF3D2C1E),
    this.margin = const Color(0xFFDC7878),
    this.titleFontId = 'default',
    this.bodyFontId = 'default',
  });

  static const keys = <String>[
    'design_pack',
    'paper_color',
    'ink_color',
    'margin_color',
    'title_font',
    'body_font',
    SplashSettings.key,
  ];

  static const paperColors = <ColorChoice>[
    ColorChoice('ক্রিম', Color(0xFFFDF6E3)),
    ColorChoice('সাদা', Color(0xFFFFFFFF)),
    ColorChoice('হালকা সবুজ', Color(0xFFEEF7EE)),
    ColorChoice('গোলাপি', Color(0xFFFDF0F3)),
    ColorChoice('হালকা নীল', Color(0xFFEEF2FB)),
  ];

  static const inkColors = <ColorChoice>[
    ColorChoice('বাদামি কালি', Color(0xFF3D2C1E)),
    ColorChoice('কালো কালি', Color(0xFF1A1A1A)),
    ColorChoice('নীল কালি', Color(0xFF1E3A8A)),
    ColorChoice('সবুজ কালি', Color(0xFF14532D)),
    ColorChoice('বেগুনি কালি', Color(0xFF4C1D95)),
  ];

  static const marginColors = <ColorChoice>[
    ColorChoice('লাল', Color(0xFFDC7878)),
    ColorChoice('গোলাপি', Color(0xFFF472B6)),
    ColorChoice('নীল', Color(0xFF60A5FA)),
    ColorChoice('সবুজ', Color(0xFF34D399)),
    ColorChoice('ধূসর', Color(0xFF9CA3AF)),
  ];

  /// সব font মুক্ত লাইসেন্সের (OFL), assets/fonts-এ bundle করা।
  static const fonts = <FontChoice>[
    FontChoice('default', null, 'সাধারণ', 'আসসালামু আলাইকুম 123'),
    FontChoice('baloo', 'BalooDa2', 'Baloo Da 2', 'আসসালামু আলাইকুম ১২৩'),
    FontChoice('hind', 'HindSiliguri', 'Hind Siliguri', 'আসসালামু আলাইকুম ১২৩'),
    FontChoice(
      'noto-serif',
      'NotoSerifBengali',
      'Noto Serif Bengali',
      'আসসালামু আলাইকুম ১২৩',
    ),
    FontChoice(
      'caveat',
      'Caveat',
      'Caveat (ইংরেজি হাতে লেখা)',
      'Assalamu Alaikum 123',
    ),
    FontChoice(
      'kalam',
      'Kalam',
      'Kalam (ইংরেজি হাতে লেখা)',
      'Assalamu Alaikum 123',
    ),
  ];

  static FontChoice fontById(String id) =>
      fonts.firstWhere((f) => f.id == id, orElse: () => fonts.first);

  String? get titleFamily => fontById(titleFontId).family;
  String? get bodyFamily => fontById(bodyFontId).family;

  static DesignSettings read(Box<dynamic> box) {
    Color colorOf(String key, Color fallback) {
      final v = box.get(key);
      return v is num ? Color(v.toInt()) : fallback;
    }

    const d = DesignSettings();
    return DesignSettings(
      pack: DesignPack.values.firstWhere(
        (p) => p.name == box.get('design_pack'),
        orElse: () => DesignPack.glass,
      ),
      paper: colorOf('paper_color', d.paper),
      ink: colorOf('ink_color', d.ink),
      margin: colorOf('margin_color', d.margin),
      titleFontId: box.get('title_font') as String? ?? 'default',
      bodyFontId: box.get('body_font') as String? ?? 'default',
    );
  }

  /// Pack বদলানো। খাতায় প্রথমবার গেলে font সাধারণ থাকলে
  /// হাতে লেখা ধাঁচের font বসে (পরে বদলানো যাবে)।
  static Future<void> savePack(Box<dynamic> box, DesignPack pack) async {
    await box.put('design_pack', pack.name);
    if (pack == DesignPack.notebook) {
      if ((box.get('title_font') as String? ?? 'default') == 'default') {
        await box.put('title_font', 'baloo');
      }
      if ((box.get('body_font') as String? ?? 'default') == 'default') {
        await box.put('body_font', 'hind');
      }
    }
    if (pack == DesignPack.dot) {
      // কালো বিন্দুতে বাংলা মূল লেখা সাধারণ font-এ পড়া যাবে —
      // হাতে লেখা ধাঁচের font থাকলে Hind Siliguri বসে (পরে বদলানো যাবে)।
      const handwriting = {'baloo', 'caveat', 'kalam'};
      if (handwriting.contains(box.get('title_font'))) {
        await box.put('title_font', 'hind');
      }
      if (handwriting.contains(box.get('body_font'))) {
        await box.put('body_font', 'hind');
      }
    }
  }

  /// বেছে নেওয়া pack অনুযায়ী কার্যকর রং। Glass-এ আগের theme-ই,
  /// খাতায় কাগজ/কালি থেকে পুরো palette।
  AppColors effectiveColors(AppColors base) {
    if (pack == DesignPack.glass) return base.copyWith(dot: false);
    if (pack == DesignPack.dot) {
      // কালো বিন্দু (হালকা রূপ): নরম গাঢ় ধূসর background, নরম
      // ধূসর কার্ড, হালকা মূল লেখা, ধূসর সহায়ক লেখা, coral-নরম
      // লাল accent — preview অনুযায়ী চোখে আরাম। থিমের রং যাই হোক, এই pack-এর চেহারা একই থাকে।
      return base.copyWith(
        primary: DotPalette.accent,
        secondary: DotPalette.accent,
        background: DotPalette.background,
        cardColor: DotPalette.card,
        surfaceColor: DotPalette.surface,
        textPrimary: DotPalette.textPrimary,
        textSecondary: DotPalette.textSecondary,
        income: DotPalette.income,
        expense: DotPalette.accent,
        gradientTop: DotPalette.gradientTop,
        gradientBottom: DotPalette.background,
        glow: DotPalette.accent,
        notebook: false,
        dot: true,
      );
    }
    final paperShade = Color.lerp(paper, ink, 0.06)!;
    final card = Color.lerp(paper, Colors.white, 0.55)!;
    // Accent (glow/secondary) মার্জিন রঙের গাঢ় রূপ — হালকা গোলাপি
    // সরাসরি কাগজে লেখা/icon হিসেবে প্রায় মিলিয়ে যেত।
    final accent = Color.lerp(margin, ink, 0.38)!;
    return base.copyWith(
      primary: ink,
      secondary: accent,
      background: paper,
      cardColor: card,
      surfaceColor: paperShade,
      textPrimary: ink,
      textSecondary: ink.withValues(alpha: 0.62),
      gradientTop: paper,
      gradientBottom: paperShade,
      glow: accent,
      notebook: true,
      dot: false,
      paperColor: paper,
      inkColor: ink,
      marginColor: margin,
    );
  }
}
