import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/dot_matrix.dart';

/// কার্ডের ভেতরের হালকা নকশা — ফুল, প্রজাপতি, পাখি বা পাতা।
/// নকশা সবসময় কার্ডের ভেতরে clip করা থাকে, বাইরে বেরোয় না।
enum CardDecor { flower, butterfly, bird, leaf }

/// চিকন glass কার্ড: icon লেখার পাশে, ভেতরে হালকা নকশা যেটা
/// আস্তে দোলে, আর কার্ড প্রবেশে মসৃণভাবে ওঠে। Animation হালকা —
/// শুধু ছোট নকশাটুকু RepaintBoundary-র ভেতরে নড়ে।
class SlimGlassCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color accent;
  final CardDecor decor;
  final VoidCallback? onTap;

  /// প্রবেশ animation-এর ক্রম (0, 1, 2...) — একটার পর একটা ওঠে।
  final int order;

  /// Scroll list-এ false রাখুন: কার্ড আবার তৈরি হলেই entrance
  /// animation চললে scroll lag হয়।
  final bool animate;

  /// কোণার radius — হালকা (10), বেশি গোল নয়।
  final double radius;

  const SlimGlassCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accent,
    this.decor = CardDecor.flower,
    this.onTap,
    this.order = 0,
    this.animate = true,
    this.radius = 10,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final card = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: DecoratedBox(
        decoration: BoxDecoration(
          // খাতা pack-এ কাগজের টুকরো, কালো বিন্দুতে solid কালো কার্ড।
          color: c.notebook || c.dot ? c.cardColor : null,
          gradient: c.notebook || c.dot
              ? null
              : LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Colors.white.withValues(alpha: c.isLight ? 0.55 : 0.085),
                    Colors.white.withValues(alpha: c.isLight ? 0.35 : 0.03),
                  ],
                ),
          border: Border.all(
            color: c.notebook
                ? (c.inkColor ?? c.textPrimary).withValues(alpha: 0.35)
                : c.dot
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.white.withValues(alpha: c.isLight ? 0.6 : 0.14),
            width: c.notebook ? 1.2 : 1,
          ),
          borderRadius: BorderRadius.circular(radius),
          boxShadow: c.notebook
              ? [
                  BoxShadow(
                    color: (c.inkColor ?? Colors.black).withValues(alpha: 0.12),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Stack(
          children: [
            Positioned(
              right: -6,
              top: -8,
              // নকশা স্থির — আগে প্রতিটা কার্ডে অনন্ত দোলা animation চলত,
              // সেটাই scroll lag-এর বড় কারণ ছিল। RepaintBoundary-তে
              // একবার আঁকা হয়ে cache থাকে।
              child: RepaintBoundary(
                child: CustomPaint(
                  size: const Size(52, 52),
                  painter: c.dot
                      ? const DotGridPainter(
                          color: Color(0x1AFFFFFF),
                          spacing: 9,
                          radius: 1.3,
                        )
                      : _DecorPainter(
                          decor: decor,
                          color: c.notebook ? (c.inkColor ?? accent) : accent,
                        ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.dot
                          ? Colors.transparent
                          : accent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: c.dot
                        ? DotIcon(icon, size: 26, color: c.textPrimary)
                        : Icon(icon, size: 18, color: accent),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: c.textPrimary,
                          ),
                        ),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    final tappable = onTap == null
        ? card
        : Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(radius),
              onTap: onTap,
              child: card,
            ),
          );

    if (!animate) return tappable;
    // প্রবেশে মসৃণ ওঠা — একবারই, তারপর স্থির।
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 420 + order * 90),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 14 * (1 - t)),
          // খাতায় কার্ড কাগজের টুকরোর মতো হালকা বাঁকা।
          child: c.notebook
              ? Transform.rotate(
                  angle: (order.isEven ? -0.006 : 0.006) * t,
                  child: child,
                )
              : child,
        ),
      ),
      child: tappable,
    );
  }
}

class _DecorPainter extends CustomPainter {
  final CardDecor decor;
  final Color color;

  _DecorPainter({required this.decor, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: 0.16)
      ..style = PaintingStyle.fill;
    final center = Offset(size.width / 2, size.height / 2);
    switch (decor) {
      case CardDecor.flower:
        // পাঁচ পাপড়ির ফুল।
        for (var i = 0; i < 5; i++) {
          final a = i * 2 * math.pi / 5 - math.pi / 2;
          final petalCenter = center + Offset(math.cos(a), math.sin(a)) * 11;
          canvas.drawOval(
            Rect.fromCenter(center: petalCenter, width: 15, height: 20),
            paint,
          );
        }
        canvas.drawCircle(
          center,
          5,
          Paint()..color = color.withValues(alpha: 0.28),
        );
      case CardDecor.butterfly:
        // দুই পাশে ডানা, মাঝে শরীর।
        for (final side in [-1.0, 1.0]) {
          canvas.drawOval(
            Rect.fromCenter(
              center: center + Offset(side * 11, -7),
              width: 20,
              height: 14,
            ),
            paint,
          );
          canvas.drawOval(
            Rect.fromCenter(
              center: center + Offset(side * 9, 8),
              width: 15,
              height: 11,
            ),
            paint,
          );
        }
        canvas.drawOval(
          Rect.fromCenter(center: center, width: 5, height: 24),
          Paint()..color = color.withValues(alpha: 0.3),
        );
      case CardDecor.bird:
        // ছোট পাখি: শরীর, মাথা, ডানা, লেজ।
        canvas.drawOval(
          Rect.fromCenter(
            center: center + const Offset(-2, 3),
            width: 30,
            height: 17,
          ),
          paint,
        );
        canvas.drawCircle(center + const Offset(11, -5), 7, paint);
        final wing = Path()
          ..moveTo(center.dx - 10, center.dy + 2)
          ..quadraticBezierTo(
            center.dx + 2,
            center.dy - 12,
            center.dx + 8,
            center.dy + 4,
          )
          ..quadraticBezierTo(
            center.dx - 2,
            center.dy + 8,
            center.dx - 10,
            center.dy + 2,
          )
          ..close();
        canvas.drawPath(wing, Paint()..color = color.withValues(alpha: 0.24));
        final tail = Path()
          ..moveTo(center.dx - 15, center.dy + 4)
          ..lineTo(center.dx - 25, center.dy - 3)
          ..lineTo(center.dx - 23, center.dy + 8)
          ..close();
        canvas.drawPath(tail, paint);
      case CardDecor.leaf:
        // দুটি পাতা।
        for (final angle in [-0.6, 0.5]) {
          canvas.save();
          canvas.translate(center.dx, center.dy);
          canvas.rotate(angle);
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
