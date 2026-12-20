import 'dart:math' as math;
import 'dart:ui' as ui show PointMode;

import 'package:flutter/material.dart';

/// এক রঙের সব বিন্দু এক drawPoints call-এ — শত শত drawCircle-এর
/// বদলে একটাই GPU call, scroll-এ lag কমে।
void drawDots(Canvas canvas, List<Offset> points, double radius, Color color) {
  if (points.isEmpty) return;
  canvas.drawPoints(
    ui.PointMode.points,
    points,
    Paint()
      ..color = color
      ..strokeWidth = radius * 2
      ..strokeCap = StrokeCap.round,
  );
}

/// কালো বিন্দু pack-এর বিন্দু-আঁকা উপাদান: সংখ্যা/ইংরেজি শিরোনাম,
/// অগ্রগতির বিন্দু-সারি আর icon — সব CustomPainter দিয়ে ছোট ছোট
/// গোল বিন্দু সাজিয়ে। বাংলা মূল লেখা এখানে নয়, সাধারণ font-এই থাকে
/// (পড়ার সুবিধা); বিন্দু শুধু সংখ্যা, শিরোনাম আর icon-এ।

/// ৫×৭ বিন্দু-ছাঁচ (প্রতি সারিতে '#' মানে বিন্দু)।
const _glyphs = <String, List<String>>{
  '0': ['.###.', '#...#', '#..##', '#.#.#', '##..#', '#...#', '.###.'],
  '1': ['..#..', '.##..', '..#..', '..#..', '..#..', '..#..', '.###.'],
  '2': ['.###.', '#...#', '....#', '...#.', '..#..', '.#...', '#####'],
  '3': ['.###.', '#...#', '....#', '..##.', '....#', '#...#', '.###.'],
  '4': ['...#.', '..##.', '.#.#.', '#..#.', '#####', '...#.', '...#.'],
  '5': ['#####', '#....', '####.', '....#', '....#', '#...#', '.###.'],
  '6': ['..##.', '.#...', '#....', '####.', '#...#', '#...#', '.###.'],
  '7': ['#####', '....#', '...#.', '..#..', '..#..', '..#..', '..#..'],
  '8': ['.###.', '#...#', '#...#', '.###.', '#...#', '#...#', '.###.'],
  '9': ['.###.', '#...#', '#...#', '.####', '....#', '...#.', '.##..'],
  'A': ['.###.', '#...#', '#...#', '#####', '#...#', '#...#', '#...#'],
  'B': ['####.', '#...#', '#...#', '####.', '#...#', '#...#', '####.'],
  'C': ['.###.', '#...#', '#....', '#....', '#....', '#...#', '.###.'],
  'D': ['####.', '#...#', '#...#', '#...#', '#...#', '#...#', '####.'],
  'E': ['#####', '#....', '#....', '####.', '#....', '#....', '#####'],
  'F': ['#####', '#....', '#....', '####.', '#....', '#....', '#....'],
  'G': ['.###.', '#...#', '#....', '#.###', '#...#', '#...#', '.###.'],
  'H': ['#...#', '#...#', '#...#', '#####', '#...#', '#...#', '#...#'],
  'I': ['.###.', '..#..', '..#..', '..#..', '..#..', '..#..', '.###.'],
  'J': ['..###', '...#.', '...#.', '...#.', '...#.', '#..#.', '.##..'],
  'K': ['#...#', '#..#.', '#.#..', '##...', '#.#..', '#..#.', '#...#'],
  'L': ['#....', '#....', '#....', '#....', '#....', '#....', '#####'],
  'M': ['#...#', '##.##', '#.#.#', '#.#.#', '#...#', '#...#', '#...#'],
  'N': ['#...#', '##..#', '#.#.#', '#..##', '#...#', '#...#', '#...#'],
  'O': ['.###.', '#...#', '#...#', '#...#', '#...#', '#...#', '.###.'],
  'P': ['####.', '#...#', '#...#', '####.', '#....', '#....', '#....'],
  'Q': ['.###.', '#...#', '#...#', '#...#', '#.#.#', '#..#.', '.##.#'],
  'R': ['####.', '#...#', '#...#', '####.', '#.#..', '#..#.', '#...#'],
  'S': ['.####', '#....', '#....', '.###.', '....#', '....#', '####.'],
  'T': ['#####', '..#..', '..#..', '..#..', '..#..', '..#..', '..#..'],
  'U': ['#...#', '#...#', '#...#', '#...#', '#...#', '#...#', '.###.'],
  'V': ['#...#', '#...#', '#...#', '#...#', '#...#', '.#.#.', '..#..'],
  'W': ['#...#', '#...#', '#...#', '#.#.#', '#.#.#', '##.##', '#...#'],
  'X': ['#...#', '.#.#.', '..#..', '..#..', '..#..', '.#.#.', '#...#'],
  'Y': ['#...#', '#...#', '.#.#.', '..#..', '..#..', '..#..', '..#..'],
  'Z': ['#####', '....#', '...#.', '..#..', '.#...', '#....', '#####'],
  ':': ['.....', '..#..', '..#..', '.....', '..#..', '..#..', '.....'],
  '/': ['....#', '...#.', '...#.', '..#..', '.#...', '.#...', '#....'],
  '.': ['.....', '.....', '.....', '.....', '.....', '..#..', '..#..'],
  ',': ['.....', '.....', '.....', '.....', '..#..', '..#..', '.#...'],
  '%': ['##..#', '##.#.', '....#', '...#.', '..#..', '.#...', '#..##'],
  '+': ['.....', '..#..', '..#..', '#####', '..#..', '..#..', '.....'],
  '-': ['.....', '.....', '.....', '#####', '.....', '.....', '.....'],
  ' ': ['.....', '.....', '.....', '.....', '.....', '.....', '.....'],
};

/// বিন্দু দিয়ে লেখা সংখ্যা/শিরোনাম (ইংরেজি বড় হাতের + সংখ্যা)।
/// [accentFrom] থেকে শেষের অক্ষরগুলো [accentColor]-এ (যেমন LIFE**OS**)।
class DotMatrixText extends StatelessWidget {
  final String text;
  final double height;
  final Color color;
  final Color? accentColor;
  final int? accentFrom;

  const DotMatrixText(
    this.text, {
    super.key,
    this.height = 28,
    this.color = Colors.white,
    this.accentColor,
    this.accentFrom,
  });

  /// এই উচ্চতায় লেখাটা কত চওড়া হবে।
  static double widthFor(String text, double height) {
    if (text.isEmpty) return 0;
    final pitch = height / 7;
    return pitch * (text.length * 6 - 1);
  }

  @override
  Widget build(BuildContext context) {
    final upper = text.toUpperCase();
    return Semantics(
      label: text,
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size(widthFor(upper, height), height),
          painter: _DotTextPainter(
            text: upper,
            color: color,
            accentColor: accentColor ?? color,
            accentFrom: accentFrom ?? upper.length,
          ),
        ),
      ),
    );
  }
}

class _DotTextPainter extends CustomPainter {
  final String text;
  final Color color;
  final Color accentColor;
  final int accentFrom;

  const _DotTextPainter({
    required this.text,
    required this.color,
    required this.accentColor,
    required this.accentFrom,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (text.isEmpty) return;
    final pitch = size.height / 7;
    final radius = pitch * 0.38;
    final main = <Offset>[];
    final accent = <Offset>[];
    for (var i = 0; i < text.length; i++) {
      final glyph = _glyphs[text[i]] ?? _glyphs[' '];
      final target = i >= accentFrom ? accent : main;
      for (var row = 0; row < 7; row++) {
        for (var col = 0; col < 5; col++) {
          if (glyph![row][col] != '#') continue;
          target.add(Offset((i * 6 + col + 0.5) * pitch, (row + 0.5) * pitch));
        }
      }
    }
    drawDots(canvas, main, radius, color);
    drawDots(canvas, accent, radius, accentColor);
  }

  @override
  bool shouldRepaint(_DotTextPainter old) =>
      old.text != text ||
      old.color != color ||
      old.accentColor != accentColor ||
      old.accentFrom != accentFrom;
}

/// অগ্রগতির বিন্দু-সারি: ভরা অংশ লাল, বাকিটা ধূসর (preview-র ধাঁচ)।
class DotProgress extends StatelessWidget {
  final double fraction;
  final int dots;
  final Color filledColor;
  final Color emptyColor;

  const DotProgress({
    super.key,
    required this.fraction,
    this.dots = 18,
    this.filledColor = const Color(0xFFFF7A6B),
    this.emptyColor = const Color(0xFF45464E),
  });

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        height: 6,
        child: LayoutBuilder(
          builder: (context, cons) => CustomPaint(
            size: Size(cons.maxWidth, 6),
            painter: _DotProgressPainter(
              fraction: fraction.clamp(0.0, 1.0),
              dots: dots,
              filledColor: filledColor,
              emptyColor: emptyColor,
            ),
          ),
        ),
      ),
    );
  }
}

class _DotProgressPainter extends CustomPainter {
  final double fraction;
  final int dots;
  final Color filledColor;
  final Color emptyColor;

  const _DotProgressPainter({
    required this.fraction,
    required this.dots,
    required this.filledColor,
    required this.emptyColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (dots <= 0 || size.width <= 0) return;
    final pitch = size.width / dots;
    final radius = (pitch * 0.30).clamp(1.2, 3.0);
    final filled = (fraction * dots).round();
    drawDots(
      canvas,
      [
        for (var i = 0; i < filled; i++)
          Offset(pitch * (i + 0.5), size.height / 2),
      ],
      radius,
      filledColor,
    );
    drawDots(
      canvas,
      [
        for (var i = filled; i < dots; i++)
          Offset(pitch * (i + 0.5), size.height / 2),
      ],
      radius,
      emptyColor,
    );
  }

  @override
  bool shouldRepaint(_DotProgressPainter old) =>
      old.fraction != fraction ||
      old.dots != dots ||
      old.filledColor != filledColor ||
      old.emptyColor != emptyColor;
}

/// হালকা বিন্দু-জালি (background/কার্ডের কোণার নকশা)।
class DotGridPainter extends CustomPainter {
  final Color color;
  final double spacing;
  final double radius;

  const DotGridPainter({
    required this.color,
    this.spacing = 26,
    this.radius = 1.2,
  });

  @override
  void paint(Canvas canvas, Size size) {
    drawDots(
      canvas,
      [
        for (var y = spacing / 2; y < size.height; y += spacing)
          for (var x = spacing / 2; x < size.width; x += spacing) Offset(x, y),
      ],
      radius,
      color,
    );
  }

  @override
  bool shouldRepaint(DotGridPainter old) =>
      old.color != color || old.spacing != spacing || old.radius != radius;
}

/// ৭×৭ বিন্দু-icon ছাঁচ ('#' মূল রং, 'o' accent রং)।
const _iconGlyphs = <String, List<String>>{
  'home': [
    '...o...',
    '..###..',
    '.#####.',
    '#######',
    '.#...#.',
    '.#...#.',
    '.#####.',
  ],
  'check': [
    '#######',
    '#.....#',
    '#....##',
    '#...##.',
    '#.##...',
    '#......',
    '#######',
  ],
  'note': [
    '.#####.',
    '.#...#.',
    '.#####.',
    '.#.....',
    '.#####.',
    '.#.....',
    '.#####.',
  ],
  'wallet': [
    '#######',
    '#.....#',
    '#...###',
    '#...#o#',
    '#...###',
    '#.....#',
    '#######',
  ],
  'moon': [
    '....##.',
    '..###..',
    '.##....',
    '##...o.',
    '.##....',
    '..###..',
    '....##.',
  ],
  'grid': [
    '##...##',
    '##...##',
    '.......',
    '...o...',
    '.......',
    '##...##',
    '##...##',
  ],
  'star': [
    '...o...',
    '..###..',
    '#######',
    '.#####.',
    '..###..',
    '.##.##.',
    '#.....#',
  ],
  'book': [
    '.##.##.',
    '#..#..#',
    '#..#..#',
    '#..#..#',
    '#..#..#',
    '#..#..#',
    '.##.##.',
  ],
  'dome': [
    '...o...',
    '..###..',
    '.#####.',
    '#######',
    '#######',
    '#.#.#.#',
    '#######',
  ],
  'compass': [
    '..###..',
    '.#...#.',
    '#..o..#',
    '#.ooo.#',
    '#..o..#',
    '.#...#.',
    '..###..',
  ],
  'calendar': [
    '#.....#',
    '#######',
    '#.....#',
    '#.o.o.#',
    '#.....#',
    '#.o.o.#',
    '#######',
  ],
  'bell': [
    '...o...',
    '..###..',
    '.#####.',
    '.#####.',
    '#######',
    '...#...',
    '.......',
  ],
  'gear': [
    '#..#..#',
    '.#####.',
    '#.###.#',
    '.##o##.',
    '#.###.#',
    '.#####.',
    '#..#..#',
  ],
  'search': [
    '.####..',
    '#....#.',
    '#....#.',
    '#....#.',
    '.####..',
    '....##.',
    '.....##',
  ],
  'qr': [
    '###.###',
    '#.#.#.#',
    '###....',
    '...#.#.',
    '##..#..',
    '#.#.###',
    '##..#.#',
  ],
  'image': [
    '#######',
    '#.....#',
    '#.o...#',
    '#...#.#',
    '#..###.',
    '#.#####',
    '#######',
  ],
  'paste': [
    '..###..',
    '.#...#.',
    '.#####.',
    '.#...#.',
    '.#.##..',
    '.#.....',
    '.#####.',
  ],
  'cart': [
    '#......',
    '#######',
    '.#...#.',
    '.#...#.',
    '..###..',
    '.......',
    '.#...#.',
  ],
  'heart': [
    '.##.##.',
    '#######',
    '#######',
    '.#####.',
    '..###..',
    '...#...',
    '.......',
  ],
  'shield': [
    '#######',
    '#.....#',
    '#..o..#',
    '.#...#.',
    '.#...#.',
    '..#.#..',
    '...#...',
  ],
  'bolt': [
    '....##.',
    '...##..',
    '..##...',
    '.#####.',
    '...##..',
    '..##...',
    '.##....',
  ],
  'sun': [
    '#..#..#',
    '.#####.',
    '#.###.#',
    '.##o##.',
    '#.###.#',
    '.#####.',
    '#..#..#',
  ],
  'clock': [
    '..###..',
    '.#...#.',
    '#..#..#',
    '#..##.#',
    '#.....#',
    '.#...#.',
    '..###..',
  ],
  'school': [
    '...#...',
    '.#####.',
    '#######',
    '..#.#..',
    '..#.#..',
    '...#...',
    '.#####.',
  ],
  'circle': [
    '..###..',
    '.#...#.',
    '#.....#',
    '#..o..#',
    '#.....#',
    '.#...#.',
    '..###..',
  ],
  'scale': [
    '...#...',
    '#######',
    '#..#..#',
    '##.#.##',
    '#..#..#',
    '...#...',
    '..###..',
  ],
  'timeline': [
    '#......',
    '.#.....',
    '..#....',
    '...o...',
    '....#..',
    '.....#.',
    '......#',
  ],
};

/// IconData → বিন্দু ছাঁচের নাম। চেনা icon-এর নিজস্ব ছাঁচ, বাকিগুলোর
/// জন্য codePoint থেকে স্থির (প্রতিবার একই) বিন্দু-নকশা।
String _shapeFor(IconData icon) {
  if (icon == Icons.home_rounded) return 'home';
  if (icon == Icons.fact_check_rounded ||
      icon == Icons.check_circle_rounded ||
      icon == Icons.task_alt_rounded) {
    return 'check';
  }
  if (icon == Icons.sticky_note_2_rounded ||
      icon == Icons.note_alt_rounded ||
      icon == Icons.description_rounded) {
    return 'note';
  }
  if (icon == Icons.account_balance_wallet_rounded ||
      icon == Icons.wallet_rounded ||
      icon == Icons.payments_rounded) {
    return 'wallet';
  }
  if (icon == Icons.nightlight_round ||
      icon == Icons.dark_mode_rounded ||
      icon == Icons.bedtime_rounded) {
    return 'moon';
  }
  if (icon == Icons.widgets_rounded || icon == Icons.grid_view_rounded) {
    return 'grid';
  }
  if (icon == Icons.mosque_rounded) return 'dome';
  if (icon == Icons.menu_book_rounded ||
      icon == Icons.auto_stories_rounded ||
      icon == Icons.book_rounded) {
    return 'book';
  }
  if (icon == Icons.explore_rounded ||
      icon == Icons.compass_calibration_rounded) {
    return 'compass';
  }
  if (icon == Icons.calendar_month_rounded ||
      icon == Icons.calendar_today_rounded ||
      icon == Icons.event_rounded) {
    return 'calendar';
  }
  if (icon == Icons.notifications_rounded ||
      icon == Icons.notifications_active_rounded) {
    return 'bell';
  }
  if (icon == Icons.settings_rounded || icon == Icons.palette_outlined) {
    return 'gear';
  }
  if (icon == Icons.search_rounded) return 'search';
  if (icon == Icons.qr_code_2_rounded ||
      icon == Icons.qr_code_scanner_rounded) {
    return 'qr';
  }
  if (icon == Icons.image_search_rounded || icon == Icons.image_rounded) {
    return 'image';
  }
  if (icon == Icons.content_paste_rounded) return 'paste';
  if (icon == Icons.shopping_cart_rounded) return 'cart';
  if (icon == Icons.monitor_heart_rounded || icon == Icons.favorite_rounded) {
    return 'heart';
  }
  if (icon == Icons.security_rounded || icon == Icons.lock_rounded) {
    return 'shield';
  }
  if (icon == Icons.bolt_rounded) return 'bolt';
  if (icon == Icons.wb_sunny_rounded ||
      icon == Icons.light_mode_rounded ||
      icon == Icons.wb_twilight_rounded ||
      icon == Icons.wb_twilight_outlined) {
    return 'sun';
  }
  if (icon == Icons.school_rounded) return 'school';
  if (icon == Icons.circle_outlined || icon == Icons.blur_on_rounded) {
    return 'circle';
  }
  if (icon == Icons.balance_rounded) return 'scale';
  if (icon == Icons.timeline_rounded) return 'timeline';
  if (icon == Icons.star_rounded || icon == Icons.auto_awesome_rounded) {
    return 'star';
  }
  if (icon == Icons.collections_bookmark_rounded) return 'book';
  if (icon == Icons.backup_rounded) return 'clock';
  if (icon == Icons.volunteer_activism_rounded) return 'heart';
  return '';
}

/// বিন্দু দিয়ে আঁকা icon — কালো বিন্দু pack-এ সাধারণ icon-এর বদলে।
class DotIcon extends StatelessWidget {
  final IconData icon;
  final double size;
  final Color color;
  final Color accentColor;

  const DotIcon(
    this.icon, {
    super.key,
    this.size = 22,
    this.color = Colors.white,
    this.accentColor = const Color(0xFFFF7A6B),
  });

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.square(size),
        painter: _DotIconPainter(
          shape: _shapeFor(icon),
          seed: icon.codePoint,
          color: color,
          accentColor: accentColor,
        ),
      ),
    );
  }
}

class _DotIconPainter extends CustomPainter {
  final String shape;
  final int seed;
  final Color color;
  final Color accentColor;

  const _DotIconPainter({
    required this.shape,
    required this.seed,
    required this.color,
    required this.accentColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final pitch = size.width / 7;
    final radius = pitch * 0.38;
    final glyph = _iconGlyphs[shape];
    final main = <Offset>[];
    final accentPts = <Offset>[];
    for (var row = 0; row < 7; row++) {
      for (var col = 0; col < 7; col++) {
        final bool on;
        final bool accent;
        if (glyph != null) {
          final ch = glyph[row][col];
          on = ch != '.';
          accent = ch == 'o';
        } else {
          final mirrorCol = col < 3 ? col : 6 - col;
          final bit = (seed >> ((row * 4 + mirrorCol) % 24)) & 1;
          on = bit == 1 && row > 0 && row < 6;
          accent = row == 3 && col == 3;
        }
        if (!on) continue;
        (accent ? accentPts : main).add(
          Offset((col + 0.5) * pitch, (row + 0.5) * pitch),
        );
      }
    }
    drawDots(canvas, main, radius, color);
    drawDots(canvas, accentPts, radius, accentColor);
  }

  @override
  bool shouldRepaint(_DotIconPainter old) =>
      old.shape != shape ||
      old.seed != seed ||
      old.color != color ||
      old.accentColor != accentColor;
}

/// লম্বা বিন্দু-রেখা বিভাজক: শুরুতে কয়েকটা লাল বিন্দু, বাকিটা ধূসর।
/// খোলা (কার্ড-ঘেরা নয়) layout-এ অংশ ভাগ করতে।
class DotDivider extends StatelessWidget {
  final Color color;
  final Color accentColor;
  final int accentDots;

  const DotDivider({
    super.key,
    this.color = const Color(0xFF45464E),
    this.accentColor = const Color(0xFFFF7A6B),
    this.accentDots = 3,
  });

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        height: 6,
        child: LayoutBuilder(
          builder: (context, cons) => CustomPaint(
            size: Size(cons.maxWidth, 6),
            painter: _DotDividerPainter(
              color: color,
              accentColor: accentColor,
              accentDots: accentDots,
            ),
          ),
        ),
      ),
    );
  }
}

class _DotDividerPainter extends CustomPainter {
  final Color color;
  final Color accentColor;
  final int accentDots;

  const _DotDividerPainter({
    required this.color,
    required this.accentColor,
    required this.accentDots,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0) return;
    const pitch = 11.0;
    final accentPts = <Offset>[];
    final rest = <Offset>[];
    var i = 0;
    for (var x = 2.0; x <= size.width - 1; x += pitch, i++) {
      (i < accentDots ? accentPts : rest).add(Offset(x, size.height / 2));
    }
    drawDots(canvas, rest, 1.7, color);
    drawDots(canvas, accentPts, 1.7, accentColor);
  }

  @override
  bool shouldRepaint(_DotDividerPainter old) =>
      old.color != color ||
      old.accentColor != accentColor ||
      old.accentDots != accentDots;
}

/// বিন্দু-স্তম্ভ graph: প্রতি স্তম্ভে [maxDots]টা বিন্দুর জালি, মানের
/// অনুপাতে নিচ থেকে জ্বলে; [highlightIndex] স্তম্ভ লাল (যেমন আজ)।
/// স্তম্ভ বেশি হলে (মাস/বছর) বিন্দু নিজে ছোট হয়ে ঘন হয়, overflow নয়।
class DotColumnChart extends StatelessWidget {
  final List<int> values;
  final int? highlightIndex;
  final int maxDots;
  final Color color;
  final Color accentColor;
  final Color emptyColor;
  final String? semanticsLabel;

  const DotColumnChart({
    super.key,
    required this.values,
    this.highlightIndex,
    this.maxDots = 10,
    this.color = Colors.white,
    this.accentColor = const Color(0xFFFF7A6B),
    this.emptyColor = const Color(0xFF34353D),
    this.semanticsLabel,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticsLabel,
      child: RepaintBoundary(
        child: LayoutBuilder(
          builder: (context, cons) => CustomPaint(
            size: Size(cons.maxWidth, cons.maxHeight),
            painter: _DotColumnChartPainter(
              values: values,
              highlightIndex: highlightIndex,
              maxDots: maxDots,
              color: color,
              accentColor: accentColor,
              emptyColor: emptyColor,
            ),
          ),
        ),
      ),
    );
  }
}

class _DotColumnChartPainter extends CustomPainter {
  final List<int> values;
  final int? highlightIndex;
  final int maxDots;
  final Color color;
  final Color accentColor;
  final Color emptyColor;

  const _DotColumnChartPainter({
    required this.values,
    required this.highlightIndex,
    required this.maxDots,
    required this.color,
    required this.accentColor,
    required this.emptyColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty || size.width <= 0 || size.height <= 0) return;
    final peak = values.reduce((a, b) => a > b ? a : b);
    final pitchX = size.width / values.length;
    final pitchY = size.height / maxDots;
    final radius = (pitchX < pitchY ? pitchX : pitchY) * 0.32;
    final r = radius.clamp(0.6, 3.2);
    final litPts = <Offset>[];
    final accentPts = <Offset>[];
    final emptyPts = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      final lit = v <= 0 || peak <= 0
          ? 0
          : (v / peak * maxDots).round().clamp(1, maxDots);
      final x = pitchX * (i + 0.5);
      for (var row = 0; row < maxDots; row++) {
        final pt = Offset(x, size.height - pitchY * (row + 0.5));
        if (row >= lit) {
          emptyPts.add(pt);
        } else if (i == highlightIndex) {
          accentPts.add(pt);
        } else {
          litPts.add(pt);
        }
      }
    }
    drawDots(canvas, emptyPts, r, emptyColor);
    drawDots(canvas, litPts, r, color);
    drawDots(canvas, accentPts, r, accentColor);
  }

  @override
  bool shouldRepaint(_DotColumnChartPainter old) =>
      old.values != values ||
      old.highlightIndex != highlightIndex ||
      old.maxDots != maxDots ||
      old.color != color ||
      old.accentColor != accentColor ||
      old.emptyColor != emptyColor;
}

/// বিন্দু আংটি: ওপর থেকে ঘড়ির কাঁটার দিকে [fraction] অংশ লাল জ্বলে,
/// মাঝখানে [child] (সাধারণত DotMatrixText সংখ্যা)।
class DotRing extends StatelessWidget {
  final double fraction;
  final double size;
  final int dots;
  final Color color;
  final Color emptyColor;
  final Widget? child;

  const DotRing({
    super.key,
    required this.fraction,
    this.size = 104,
    this.dots = 36,
    this.color = const Color(0xFFFF7A6B),
    this.emptyColor = const Color(0xFF45464E),
    this.child,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          RepaintBoundary(
            child: CustomPaint(
              size: Size.square(size),
              painter: _DotRingPainter(
                fraction: fraction.clamp(0.0, 1.0),
                dots: dots,
                color: color,
                emptyColor: emptyColor,
              ),
            ),
          ),
          if (child != null) child!,
        ],
      ),
    );
  }
}

class _DotRingPainter extends CustomPainter {
  final double fraction;
  final int dots;
  final Color color;
  final Color emptyColor;

  const _DotRingPainter({
    required this.fraction,
    required this.dots,
    required this.color,
    required this.emptyColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (dots <= 0 || size.isEmpty) return;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 5;
    final lit = (fraction * dots).round();
    Offset at(int i) {
      final angle = -math.pi / 2 + i / dots * 2 * math.pi;
      return center +
          Offset(radius * math.cos(angle), radius * math.sin(angle));
    }

    drawDots(canvas, [for (var i = lit; i < dots; i++) at(i)], 2.0, emptyColor);
    drawDots(canvas, [for (var i = 0; i < lit; i++) at(i)], 2.6, color);
  }

  @override
  bool shouldRepaint(_DotRingPainter old) =>
      old.fraction != fraction ||
      old.dots != dots ||
      old.color != color ||
      old.emptyColor != emptyColor;
}
