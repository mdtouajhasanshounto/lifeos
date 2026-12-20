/// INK & EMBER — lightweight custom painters.
///
/// Every stroke is deterministic (seeded), so repaints never shimmer. The
/// painters use only solid colors and simple paths: no blur, shader, image
/// filter or idle ticker.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'ink_ember_tokens.dart';

/// Small hand-inked glyphs used as field/button leading icons.
enum InkEmberIconData {
  person,
  folder,
  branch,
  key,
  lock,
  shield,
  eye,
  check,
  chevronBack,
  chevronDown,
}

class InkEmberIcon extends StatelessWidget {
  const InkEmberIcon({
    required this.icon,
    super.key,
    this.color = InkEmberColors.muted,
    this.size = 18,
  });

  final InkEmberIconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _InkEmberIconPainter(icon, color)),
    ),
  );
}

/// Irregular, double-stroked outline with optional corner ticks and fill.
class InkEmberSketchPainter extends CustomPainter {
  const InkEmberSketchPainter({
    required this.accent,
    this.fillColor,
    this.radius = InkEmberSpacing.cardRadius,
    this.seed = 0,
    this.strokeWidth = 1.7,
    this.doubleStroke = true,
    this.cornerTicks = true,
    this.focusProgress = 0,
  });

  final Color accent;
  final Color? fillColor;
  final double radius;
  final int seed;
  final double strokeWidth;
  final double focusProgress;
  final bool doubleStroke;
  final bool cornerTicks;

  @override
  void paint(Canvas canvas, Size size) {
    final path = _roughRect(size, radius, seed);

    if (fillColor != null) {
      canvas.drawPath(
        path,
        Paint()
          ..color = fillColor!
          ..style = PaintingStyle.fill,
      );
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    if (doubleStroke) {
      canvas.save();
      canvas.translate(1.1, 0.8);
      canvas.drawPath(
        path,
        Paint()
          ..color = InkEmberColors.alpha(accent, 0.28)
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth * 0.75
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      canvas.restore();
    }

    if (focusProgress > 0) {
      canvas.drawPath(
        path,
        Paint()
          ..color = InkEmberColors.alpha(
            InkEmberColors.primary,
            0.55 * focusProgress.clamp(0.0, 1.0),
          )
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth + 0.9 * focusProgress
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    if (cornerTicks) {
      final tick = Paint()
        ..color = InkEmberColors.alpha(InkEmberColors.paper, 0.46)
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round;
      const d = 6.0;
      canvas.drawLine(const Offset(2, 10), const Offset(2 + d, 2), tick);
      canvas.drawLine(
        Offset(size.width - 2 - d, 2),
        Offset(size.width - 2, 10),
        tick,
      );
      canvas.drawLine(
        Offset(2, size.height - 10),
        Offset(2 + d, size.height - 2),
        tick,
      );
      canvas.drawLine(
        Offset(size.width - 2 - d, size.height - 2),
        Offset(size.width - 2, size.height - 10),
        tick,
      );
    }
  }

  @override
  bool shouldRepaint(covariant InkEmberSketchPainter oldDelegate) =>
      oldDelegate.accent != accent ||
      oldDelegate.fillColor != fillColor ||
      oldDelegate.radius != radius ||
      oldDelegate.seed != seed ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.doubleStroke != doubleStroke ||
      oldDelegate.cornerTicks != cornerTicks ||
      oldDelegate.focusProgress != focusProgress;

  static Path _roughRect(Size size, double radius, int seed) {
    final w = size.width;
    final h = size.height;
    final rr = radius.clamp(4.0, (w < h ? w : h) / 2);
    double j(int index) {
      final raw = math.sin((seed * 19 + index * 47) * 12.9898) * 43758.5453;
      return (raw - raw.floor()) - 0.5;
    }

    return Path()
      ..moveTo(rr + j(0) * 1.3, j(1) * 1.3)
      ..lineTo(w - rr + j(2) * 1.3, j(3) * 1.3)
      ..quadraticBezierTo(
        w + j(4) * 1.6,
        j(5) * 1.6,
        w + j(6) * 1.2,
        rr + j(7) * 1.3,
      )
      ..lineTo(w + j(8) * 1.2, h - rr + j(9) * 1.3)
      ..quadraticBezierTo(
        w + j(10) * 1.6,
        h + j(11) * 1.6,
        w - rr + j(12) * 1.2,
        h + j(13) * 1.3,
      )
      ..lineTo(rr + j(14) * 1.3, h + j(15) * 1.3)
      ..quadraticBezierTo(
        j(16) * 1.6,
        h + j(17) * 1.6,
        j(18) * 1.2,
        h - rr + j(19) * 1.3,
      )
      ..lineTo(j(20) * 1.2, rr + j(21) * 1.3)
      ..quadraticBezierTo(
        j(22) * 1.6,
        j(23) * 1.6,
        rr + j(24) * 1.3,
        j(25) * 1.3,
      )
      ..close();
  }
}

/// Static notebook hatch. One paint pass, no animation and no blur.
class InkEmberHatchPainter extends CustomPainter {
  const InkEmberHatchPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = InkEmberColors.alpha(InkEmberColors.paper, 0.035)
      ..strokeWidth = 1;
    for (double x = -size.height; x < size.width; x += 36) {
      canvas.drawLine(Offset(x, 0), Offset(x + size.height, size.height), line);
    }

    final ink = Paint()
      ..color = InkEmberColors.alpha(InkEmberColors.primary, 0.16)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(size.width - 34, 24),
      Offset(size.width - 18, 18),
      ink,
    );
    canvas.drawLine(
      Offset(size.width - 30, 30),
      Offset(size.width - 14, 24),
      ink,
    );
    canvas.drawLine(
      Offset(18, size.height - 26),
      Offset(34, size.height - 32),
      ink,
    );
  }

  @override
  bool shouldRepaint(covariant InkEmberHatchPainter oldDelegate) => false;
}

class _InkEmberIconPainter extends CustomPainter {
  const _InkEmberIconPainter(this.icon, this.color);

  final InkEmberIconData icon;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final w = size.width;
    final h = size.height;

    switch (icon) {
      case InkEmberIconData.person:
        canvas.drawCircle(Offset(w * 0.5, h * 0.3), h * 0.13, p);
        canvas.drawArc(
          Rect.fromLTWH(w * 0.16, h * 0.48, w * 0.68, h * 0.46),
          0,
          math.pi,
          false,
          p,
        );
        break;

      case InkEmberIconData.folder:
        final path = Path()
          ..moveTo(w * 0.08, h * 0.26)
          ..lineTo(w * 0.42, h * 0.26)
          ..lineTo(w * 0.52, h * 0.38)
          ..lineTo(w * 0.92, h * 0.38)
          ..lineTo(w * 0.94, h * 0.84)
          ..lineTo(w * 0.08, h * 0.84)
          ..close();
        canvas.drawPath(path, p);
        break;

      case InkEmberIconData.branch:
        canvas.drawLine(
          Offset(w * 0.28, h * 0.12),
          Offset(w * 0.28, h * 0.88),
          p,
        );
        canvas.drawLine(
          Offset(w * 0.28, h * 0.36),
          Offset(w * 0.78, h * 0.2),
          p,
        );
        canvas.drawLine(
          Offset(w * 0.28, h * 0.68),
          Offset(w * 0.72, h * 0.82),
          p,
        );
        canvas.drawCircle(Offset(w * 0.28, h * 0.14), h * 0.055, p);
        canvas.drawCircle(Offset(w * 0.78, h * 0.2), h * 0.05, p);
        canvas.drawCircle(Offset(w * 0.72, h * 0.82), h * 0.05, p);
        break;

      case InkEmberIconData.key:
        canvas.drawCircle(Offset(w * 0.32, h * 0.34), h * 0.14, p);
        canvas.drawLine(
          Offset(w * 0.42, h * 0.45),
          Offset(w * 0.86, h * 0.8),
          p,
        );
        canvas.drawLine(
          Offset(w * 0.66, h * 0.66),
          Offset(w * 0.58, h * 0.78),
          p,
        );
        canvas.drawLine(
          Offset(w * 0.78, h * 0.73),
          Offset(w * 0.7, h * 0.85),
          p,
        );
        break;

      case InkEmberIconData.lock:
        canvas.drawArc(
          Rect.fromLTWH(w * 0.28, h * 0.08, w * 0.44, h * 0.46),
          math.pi,
          math.pi,
          false,
          p,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * 0.14, h * 0.44, w * 0.72, h * 0.46),
            const Radius.circular(3),
          ),
          p,
        );
        canvas.drawCircle(Offset(w * 0.5, h * 0.66), h * 0.045, p);
        break;

      case InkEmberIconData.shield:
        final path = Path()
          ..moveTo(w * 0.5, h * 0.08)
          ..lineTo(w * 0.86, h * 0.24)
          ..lineTo(w * 0.78, h * 0.68)
          ..lineTo(w * 0.5, h * 0.92)
          ..lineTo(w * 0.22, h * 0.68)
          ..lineTo(w * 0.14, h * 0.24)
          ..close();
        canvas.drawPath(path, p);
        canvas.drawLine(
          Offset(w * 0.36, h * 0.48),
          Offset(w * 0.46, h * 0.6),
          p,
        );
        canvas.drawLine(
          Offset(w * 0.46, h * 0.6),
          Offset(w * 0.66, h * 0.34),
          p,
        );
        break;

      case InkEmberIconData.eye:
        final path = Path()
          ..moveTo(w * 0.08, h * 0.5)
          ..quadraticBezierTo(w * 0.5, h * 0.1, w * 0.92, h * 0.5)
          ..quadraticBezierTo(w * 0.5, h * 0.9, w * 0.08, h * 0.5);
        canvas.drawPath(path, p);
        canvas.drawCircle(Offset(w * 0.5, h * 0.5), h * 0.12, p);
        break;

      case InkEmberIconData.check:
        canvas.drawLine(
          Offset(w * 0.16, h * 0.54),
          Offset(w * 0.42, h * 0.78),
          p,
        );
        canvas.drawLine(
          Offset(w * 0.42, h * 0.78),
          Offset(w * 0.86, h * 0.2),
          p,
        );
        break;

      case InkEmberIconData.chevronBack:
        canvas.drawLine(
          Offset(w * 0.62, h * 0.18),
          Offset(w * 0.3, h * 0.5),
          p,
        );
        canvas.drawLine(
          Offset(w * 0.3, h * 0.5),
          Offset(w * 0.62, h * 0.82),
          p,
        );
        break;

      case InkEmberIconData.chevronDown:
        canvas.drawLine(
          Offset(w * 0.22, h * 0.38),
          Offset(w * 0.5, h * 0.66),
          p,
        );
        canvas.drawLine(
          Offset(w * 0.5, h * 0.66),
          Offset(w * 0.78, h * 0.38),
          p,
        );
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _InkEmberIconPainter oldDelegate) =>
      oldDelegate.icon != icon || oldDelegate.color != color;
}
