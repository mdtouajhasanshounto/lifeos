import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lifeos/widgets/slim_glass_card.dart' show CardDecor;

/// কার্ডের ভেতরে হালকা ফুল/প্রজাপতি/পাখি/পাতা নকশা — আস্তে দোলে,
/// RepaintBoundary-র ভেতরে থাকে বলে খরচ খুব কম। বাইরে বেরোয় না
/// (কার্ডের ClipRRect-ই আটকে রাখে)।
class CollectionDecor extends StatefulWidget {
  const CollectionDecor({
    super.key,
    required this.decor,
    required this.color,
    this.size = 52,
  });

  final CardDecor decor;
  final Color color;
  final double size;

  @override
  State<CollectionDecor> createState() => _CollectionDecorState();
}

class _CollectionDecorState extends State<CollectionDecor>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, child) {
          final t = Curves.easeInOut.transform(_ctrl.value);
          return Transform.translate(
            offset: Offset(-3 * t, 3 * t),
            child: Transform.rotate(angle: (t - 0.5) * 0.22, child: child),
          );
        },
        child: CustomPaint(
          size: Size(widget.size, widget.size),
          painter: _DecorPainter(decor: widget.decor, color: widget.color),
        ),
      ),
    );
  }
}

class _DecorPainter extends CustomPainter {
  _DecorPainter({required this.decor, required this.color});

  final CardDecor decor;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: 0.16)
      ..style = PaintingStyle.fill;
    final center = Offset(size.width / 2, size.height / 2);
    final unit = size.width / 52;
    switch (decor) {
      case CardDecor.flower:
        for (var i = 0; i < 5; i++) {
          final a = i * 2 * math.pi / 5 - math.pi / 2;
          final petal = center + Offset(math.cos(a), math.sin(a)) * 11 * unit;
          canvas.drawOval(
            Rect.fromCenter(center: petal, width: 15 * unit, height: 20 * unit),
            paint,
          );
        }
        canvas.drawCircle(
          center,
          5 * unit,
          Paint()..color = color.withValues(alpha: 0.28),
        );
      case CardDecor.butterfly:
        for (final side in [-1.0, 1.0]) {
          canvas.drawOval(
            Rect.fromCenter(
              center: center + Offset(side * 11 * unit, -7 * unit),
              width: 20 * unit,
              height: 14 * unit,
            ),
            paint,
          );
          canvas.drawOval(
            Rect.fromCenter(
              center: center + Offset(side * 9 * unit, 8 * unit),
              width: 15 * unit,
              height: 11 * unit,
            ),
            paint,
          );
        }
        canvas.drawOval(
          Rect.fromCenter(center: center, width: 5 * unit, height: 24 * unit),
          Paint()..color = color.withValues(alpha: 0.3),
        );
      case CardDecor.bird:
        canvas.drawOval(
          Rect.fromCenter(
            center: center + Offset(-2 * unit, 3 * unit),
            width: 30 * unit,
            height: 17 * unit,
          ),
          paint,
        );
        canvas.drawCircle(
          center + Offset(11 * unit, -5 * unit),
          7 * unit,
          paint,
        );
        final wing = Path()
          ..moveTo(center.dx - 10 * unit, center.dy + 2 * unit)
          ..quadraticBezierTo(
            center.dx + 2 * unit,
            center.dy - 12 * unit,
            center.dx + 8 * unit,
            center.dy + 4 * unit,
          )
          ..quadraticBezierTo(
            center.dx - 2 * unit,
            center.dy + 8 * unit,
            center.dx - 10 * unit,
            center.dy + 2 * unit,
          )
          ..close();
        canvas.drawPath(wing, Paint()..color = color.withValues(alpha: 0.24));
      case CardDecor.leaf:
        for (final angle in [-0.6, 0.5]) {
          canvas.save();
          canvas.translate(center.dx, center.dy);
          canvas.rotate(angle);
          canvas.scale(unit);
          final leaf = Path()
            ..moveTo(0, 14)
            ..quadraticBezierTo(13, 0, 0, -16)
            ..quadraticBezierTo(-13, 0, 0, 14)
            ..close();
          canvas.drawPath(leaf, paint);
          canvas.restore();
        }
    }
  }

  @override
  bool shouldRepaint(_DecorPainter old) =>
      old.decor != decor || old.color != color;
}
