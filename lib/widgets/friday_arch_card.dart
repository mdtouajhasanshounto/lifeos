import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lifeos/theme/app_theme.dart';

/// খিলান (arch) আকারের পথ — ওপরে অর্ধবৃত্তাকার খিলান, নিচে হালকা radius।
Path archPath(Size size, {double archHeight = 26, double radius = 10}) {
  final w = size.width;
  final h = size.height;
  final a = math.min(archHeight, h * 0.45);
  final path = Path()
    ..moveTo(0, h - radius)
    ..lineTo(0, a)
    ..quadraticBezierTo(0, 0, w / 2, 0)
    ..quadraticBezierTo(w, 0, w, a)
    ..lineTo(w, h - radius)
    ..quadraticBezierTo(w, h, w - radius, h)
    ..lineTo(radius, h)
    ..quadraticBezierTo(0, h, 0, h - radius)
    ..close();
  return path;
}

class _ArchClipper extends CustomClipper<Path> {
  final double archHeight;
  const _ArchClipper(this.archHeight);
  @override
  Path getClip(Size size) => archPath(size, archHeight: archHeight);
  @override
  bool shouldReclip(_ArchClipper old) => old.archHeight != archHeight;
}

class _ArchBorderPainter extends CustomPainter {
  final Color frame;
  final double archHeight;
  const _ArchBorderPainter(this.frame, this.archHeight);
  @override
  void paint(Canvas canvas, Size size) {
    // দ্বৈত সোনালি ফ্রেম।
    canvas.drawPath(
      archPath(size, archHeight: archHeight),
      Paint()
        ..color = frame.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    final inner = Rect.fromLTWH(5, 5, size.width - 10, size.height - 10);
    canvas.save();
    canvas.translate(inner.left, inner.top);
    canvas.drawPath(
      archPath(inner.size, archHeight: archHeight - 4),
      Paint()
        ..color = frame.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ArchBorderPainter old) =>
      old.frame != frame || old.archHeight != archHeight;
}

/// জুমুআ theme-এর খিলান কার্ড — সোনালি দ্বৈত ফ্রেম, ভেতরে girih ছোঁয়া।
/// Friday theme না থাকলেও জুমুআ পেজে একই চেহারা থাকে।
class FridayArchCard extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double archHeight;
  final EdgeInsets padding;

  const FridayArchCard({
    super.key,
    required this.child,
    this.onTap,
    this.archHeight = 26,
    this.padding = const EdgeInsets.fromLTRB(16, 22, 16, 14),
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final themed = c.friday || c.ramadan;
    final frame = themed ? c.secondary : const Color(0xFFD4AF37);
    final fill = themed
        ? c.cardColor.withValues(alpha: 0.92)
        : Color.lerp(c.cardColor, const Color(0xFF0B3D2C), 0.35)!;
    final content = CustomPaint(
      foregroundPainter: _ArchBorderPainter(frame, archHeight),
      child: ClipPath(
        clipper: _ArchClipper(archHeight),
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color.lerp(fill, frame, 0.10)!, fill],
            ),
          ),
          padding: padding,
          child: child,
        ),
      ),
    );
    if (onTap == null) return content;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: content,
    );
  }
}

/// Overflow-নিরাপদ progress bar — ভরা অংশ LayoutBuilder-এর প্রস্থের
/// ভগ্নাংশ, লেখা বাইরে আলাদা; ছোট পর্দায়ও বেরিয়ে যায় না।
class FridayProgressBar extends StatelessWidget {
  final double fraction; // 0..1
  final Color color;
  final Color track;
  const FridayProgressBar({
    super.key,
    required this.fraction,
    required this.color,
    required this.track,
  });

  @override
  Widget build(BuildContext context) {
    final f = fraction.clamp(0.0, 1.0);
    return LayoutBuilder(
      builder: (context, cons) {
        final w = cons.maxWidth.isFinite ? cons.maxWidth : 0.0;
        return ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Container(
            height: 9,
            width: w,
            color: track,
            alignment: Alignment.centerLeft,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 450),
              curve: Curves.easeOutCubic,
              height: 9,
              width: w * f,
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [color, color]),
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ),
        );
      },
    );
  }
}
