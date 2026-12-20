import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/theme/background_presets.dart';
import 'package:lifeos/theme/theme_pack.dart';

/// Animated gradient background behind every screen.
///
/// রং/design Theme Engine থেকে control হয়: settings-এর `bg_preset`,
/// `bg_custom`, `bg_pattern` বদলালেই সঙ্গে সঙ্গে background বদলায়।
class AppBackground extends StatelessWidget {
  final Widget child;

  const AppBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return ValueListenableBuilder(
      valueListenable: Hive.box('settings').listenable(
        keys: const [
          'bg_preset',
          'bg_custom',
          'bg_pattern',
          'show_fish',
          ...DesignSettings.keys,
        ],
      ),
      builder: (context, Box settings, _) {
        final preset = (settings.get('bg_preset', defaultValue: 0) as num)
            .toInt();
        final custom = (settings.get('bg_custom') as num?)?.toInt();
        final pattern = (settings.get('bg_pattern', defaultValue: 1) as num)
            .toInt();
        final bg = BackgroundPresets.resolve(
          c,
          preset: preset,
          customColor: custom,
        );
        // ফিশ অ্যানিমেশন ব্যয়বহুল (পুরো screen প্রতি ফ্রেম repaint) — smoothness-এর
        // জন্য default বন্ধ; Settings-এ 'show_fish' true করলে ফের চালু হয়।
        final showFish = settings.get('show_fish', defaultValue: false) as bool;
        final design = DesignSettings.read(settings);
        if (c.ramadan) {
          // রমজানের unique theme: গভীর নীল + চাঁদ-তারা pattern।
          return Stack(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 700),
                curve: Curves.easeInOut,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [c.gradientTop, c.gradientBottom],
                  ),
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: CrescentPainter(color: c.secondary),
                  ),
                ),
              ),
              Material(type: MaterialType.transparency, child: child),
            ],
          );
        }
        if (c.friday) {
          // জুমুআর unique theme: গভীর রং + girih আট-কোণা তারা pattern।
          return Stack(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 700),
                curve: Curves.easeInOut,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [c.gradientTop, c.gradientBottom],
                  ),
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(painter: GirihPainter(color: c.secondary)),
                ),
              ),
              Material(type: MaterialType.transparency, child: child),
            ],
          );
        }
        if (c.dot) {
          // কালো বিন্দু pack: কালো background, ওপরে হালকা উষ্ণ আভা,
          // বিন্দু শুধু আংটি/সংখ্যায়, পটভূমিতে জালি নেই। Friday/Ramadan overlay ওপরে এলে
          // c.dot false থাকে, তাই ওই theme-ই জেতে।
          return Stack(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 700),
                curve: Curves.easeInOut,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [c.gradientTop, c.gradientBottom],
                  ),
                ),
              ),
              Positioned(
                top: -140,
                left: -90,
                child: _orb(const Color(0xFFFF7A6B), 300, 0.06),
              ),
              Material(type: MaterialType.transparency, child: child),
            ],
          );
        }
        if (design.pack == DesignPack.notebook) {
          return Stack(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 700),
                curve: Curves.easeInOut,
                color: design.paper,
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _NotebookPainter(
                      line: const Color(0xFF7896C8).withValues(alpha: 0.28),
                      margin: design.margin.withValues(alpha: 0.55),
                    ),
                  ),
                ),
              ),
              Material(type: MaterialType.transparency, child: child),
            ],
          );
        }
        return Stack(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 700),
              curve: Curves.easeInOut,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [bg.top, bg.bottom],
                ),
              ),
            ),
            if (pattern == 1) ...[
              // Soft glow orbs, adds depth without heavy perf cost.
              Positioned(
                top: -120,
                right: -80,
                child: _orb(bg.glow, 260, 0.18),
              ),
              Positioned(
                bottom: -140,
                left: -90,
                child: _orb(bg.glow, 280, 0.12),
              ),
            ] else if (pattern == 2)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(painter: _FloralPainter(color: bg.glow)),
                ),
              )
            else if (pattern == 3)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(painter: _WavePainter(color: bg.glow)),
                ),
              ),
            // Swimming fish layer — off by default; every page-এর পেছনে constant
            // repaint এড়াতে বন্ধ রাখা হয়।
            if (showFish)
              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(child: FishLayer(color: c.glow)),
                ),
              ),
            // Soft vignette so edges feel deep like under-water.
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      radius: 1.4,
                      colors: [
                        Colors.transparent,
                        Colors.black.withValues(alpha: c.isLight ? 0.04 : 0.10),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // Material ancestor so pushed screens (which build only on
            // AppBackground) work with InkWell/buttons (no Scaffold of their own).
            Material(type: MaterialType.transparency, child: child),
          ],
        );
      },
    );
  }

  Widget _orb(Color glow, double size, double alpha) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [
            glow.withValues(alpha: alpha),
            glow.withValues(alpha: 0.0),
          ],
        ),
      ),
    );
  }
}

/// হালকা ফুলের ছাপ — স্থির, একবার আঁকা হয়।
class _FloralPainter extends CustomPainter {
  final Color color;
  _FloralPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: 0.07)
      ..style = PaintingStyle.fill;
    const spots = [
      (0.12, 0.10, 26.0),
      (0.86, 0.16, 34.0),
      (0.70, 0.42, 20.0),
      (0.18, 0.55, 30.0),
      (0.90, 0.72, 24.0),
      (0.35, 0.86, 28.0),
      (0.08, 0.92, 18.0),
    ];
    for (final (fx, fy, r) in spots) {
      final center = Offset(size.width * fx, size.height * fy);
      for (var i = 0; i < 5; i++) {
        final a = i * 2 * math.pi / 5;
        canvas.drawOval(
          Rect.fromCenter(
            center: center + Offset(math.cos(a), math.sin(a)) * r * 0.55,
            width: r * 0.75,
            height: r,
          ),
          paint,
        );
      }
      canvas.drawCircle(center, r * 0.22, paint);
    }
  }

  @override
  bool shouldRepaint(_FloralPainter old) => old.color != color;
}

/// হালকা ঢেউয়ের রেখা — স্থির।
class _WavePainter extends CustomPainter {
  final Color color;
  _WavePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    for (var row = 0; row < 5; row++) {
      final y = size.height * (0.14 + row * 0.19);
      final path = Path()..moveTo(-20, y);
      for (var x = -20.0; x <= size.width + 40; x += 40) {
        path.quadraticBezierTo(x + 20, y - 16, x + 40, y);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color.withValues(alpha: 0.06 + row * 0.012)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) => old.color != color;
}

/// Lightweight animated swarm of fish swimming slowly across the background.
class FishLayer extends StatefulWidget {
  final Color color;
  const FishLayer({super.key, required this.color});

  @override
  State<FishLayer> createState() => _FishLayerState();
}

class _FishLayerState extends State<FishLayer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 70),
  )..repeat();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) => CustomPaint(
        size: Size.infinite,
        painter: _FishPainter(progress: _ctrl.value, color: widget.color),
      ),
    );
  }
}

class _FishPainter extends CustomPainter {
  final double progress;
  final Color color;

  _FishPainter({required this.progress, required this.color});

  static const _fishDefs = <List<double>>[
    // [speed, laneY(0..1), sizeFactor(0..1), bobAmp, wrapOffset(0..1), right]
    [0.35, 0.16, 0.70, 18, 0.10, 1],
    [0.55, 0.24, 0.50, 12, 0.55, 0],
    [0.28, 0.42, 0.95, 22, 0.30, 1],
    [0.70, 0.55, 0.55, 14, 0.80, 0],
    [0.42, 0.68, 0.80, 20, 0.20, 1],
    [0.24, 0.82, 0.45, 10, 0.65, 0],
    [0.60, 0.90, 0.62, 16, 0.40, 1],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 20 || size.height <= 20) return;
    final base = size.width * 0.028;
    for (final d in _fishDefs) {
      final speed = d[0];
      final sf = d[2];
      final bob = d[3];
      final offset = d[4];
      final right = d[5] == 1;
      final len = base * (1.6 + sf * 1.6);
      final tPix = size.width + len * 2;
      final x = -len + tPix * _wrap(progress * speed + offset);
      final y =
          size.height * d[1] +
          math.sin((progress * speed + offset) * math.pi * 2 * 6) * bob;
      final alpha =
          0.05 + 0.05 * math.sin((progress * 2 + offset * 9) * math.pi);
      _drawFish(canvas, x, y, base * (0.6 + sf * 0.9), right, alpha);
    }
  }

  double _wrap(double v) => v - v.floorToDouble();

  void _drawFish(
    Canvas canvas,
    double x,
    double y,
    double s,
    bool right,
    double alpha,
  ) {
    if (s <= 0) return;
    final paint = Paint()
      ..color = color.withValues(alpha: alpha.clamp(0.02, 0.14))
      ..style = PaintingStyle.fill;
    canvas.save();
    canvas.translate(x, y);
    canvas.scale(right ? 1 : -1, 1);
    // tail
    final tail = Path()
      ..moveTo(-s * 0.9, 0)
      ..lineTo(-s * 1.7, -s * 0.55)
      ..lineTo(-s * 1.7, s * 0.55)
      ..close();
    canvas.drawPath(tail, paint);
    // body
    canvas.drawOval(
      Rect.fromCenter(center: Offset(0, 0), width: s * 2.1, height: s * 1.05),
      paint,
    );
    // eye
    canvas.drawCircle(
      Offset(s * 0.62, -s * 0.14),
      math.max(0.6, s * 0.10),
      Paint()..color = Colors.white.withValues(alpha: 0.6),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FishPainter old) =>
      old.progress != progress || old.color != color;
}

/// খাতার টানা লাইন + লাল মার্জিন — স্থির, একবার আঁকা হয়।
class _NotebookPainter extends CustomPainter {
  final Color line;
  final Color margin;
  _NotebookPainter({required this.line, required this.margin});

  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = line
      ..strokeWidth = 1;
    for (var y = 32.0; y < size.height; y += 32) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), linePaint);
    }
    canvas.drawLine(
      const Offset(34, 0),
      Offset(34, size.height),
      Paint()
        ..color = margin
        ..strokeWidth = 1.2,
    );
  }

  @override
  bool shouldRepaint(_NotebookPainter old) =>
      old.line != line || old.margin != margin;
}

/// Girih আট-কোণা তারা pattern — স্থির, একবার আঁকা হয়।
class GirihPainter extends CustomPainter {
  final Color color;
  const GirihPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color.withValues(alpha: 0.10)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final fill = Paint()..color = color.withValues(alpha: 0.045);
    const step = 72.0;
    for (var y = step / 2; y < size.height + step; y += step) {
      for (var x = step / 2; x < size.width + step; x += step) {
        final center = Offset(x, y);
        canvas.drawPath(_star(center, 26), fill);
        canvas.drawPath(_star(center, 26), stroke);
        canvas.drawCircle(center, 5, stroke);
        // তারাগুলোর মাঝে ছোট হীরা।
        final d = Offset(x + step / 2, y + step / 2);
        canvas.drawPath(
          Path()
            ..moveTo(d.dx, d.dy - 9)
            ..lineTo(d.dx + 9, d.dy)
            ..lineTo(d.dx, d.dy + 9)
            ..lineTo(d.dx - 9, d.dy)
            ..close(),
          stroke,
        );
      }
    }
  }

  Path _star(Offset center, double r) {
    final path = Path();
    for (var i = 0; i < 16; i++) {
      final rad = i.isEven ? r : r * 0.62;
      final a = i * math.pi / 8 - math.pi / 2;
      final p = center + Offset(math.cos(a) * rad, math.sin(a) * rad);
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    return path..close();
  }

  @override
  bool shouldRepaint(GirihPainter old) => old.color != color;
}

/// চাঁদ-তারা pattern — রমজান theme-এর background, স্থির একবার আঁকা হয়।
class CrescentPainter extends CustomPainter {
  final Color color;
  const CrescentPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color.withValues(alpha: 0.12)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    final fill = Paint()..color = color.withValues(alpha: 0.05);
    const step = 84.0;
    var row = 0;
    for (var y = step / 2; y < size.height + step; y += step, row++) {
      for (var x = step / 2; x < size.width + step; x += step) {
        final center = Offset(x + (row.isOdd ? step / 2 : 0), y);
        // অর্ধচাঁদ: বড় বৃত্ত থেকে সরে থাকা বৃত্ত বাদ।
        final crescent = Path.combine(
          PathOperation.difference,
          Path()..addOval(Rect.fromCircle(center: center, radius: 15)),
          Path()..addOval(
            Rect.fromCircle(center: center + const Offset(6, -4), radius: 12.5),
          ),
        );
        canvas.drawPath(crescent, fill);
        canvas.drawPath(crescent, stroke);
        // পাশে ছোট তারা।
        final s = center + const Offset(20, -12);
        canvas.drawPath(_star(s, 5), fill);
        canvas.drawPath(_star(s, 5), stroke);
        // মাঝখানে ছোট বিন্দু।
        canvas.drawCircle(center + const Offset(step / 2, step / 2), 1.6, fill);
      }
    }
  }

  Path _star(Offset center, double r) {
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final rad = i.isEven ? r : r * 0.45;
      final a = i * math.pi / 5 - math.pi / 2;
      final p = center + Offset(math.cos(a) * rad, math.sin(a) * rad);
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    return path..close();
  }

  @override
  bool shouldRepaint(CrescentPainter old) => old.color != color;
}
