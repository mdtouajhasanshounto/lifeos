/// Phase 9 — liquid-light progress indicator.
///
/// The wave is a clipped [CustomPaint] path, not a stack of blurred layers.
/// Reduced-motion and low-end profiles keep a static wave with no ticker.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'nebula_tokens.dart';

class NebulaLiquidProgress extends StatefulWidget {
  const NebulaLiquidProgress({
    super.key,
    required this.progress,
    this.height = 18,
    this.config,
  });

  final double progress;
  final double height;
  final NebulaPerfConfig? config;

  @override
  State<NebulaLiquidProgress> createState() => _NebulaLiquidProgressState();
}

class _NebulaLiquidProgressState extends State<NebulaLiquidProgress>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final effective = NebulaPerfConfig.fromContext(
      context,
      override: widget.config,
    );
    if (effective.enableAmbientAnimation && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!effective.enableAmbientAnimation && _controller.isAnimating) {
      _controller.stop();
    }

    final clamped = widget.progress.clamp(0.0, 1.0);
    final time = effective.enableAmbientAnimation ? _controller.value : 0.0;

    return Semantics(
      label: 'Backup ${(clamped * 100).round()} percent complete',
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return SizedBox(
            height: widget.height,
            child: RepaintBoundary(
              child: CustomPaint(
                painter: NebulaLiquidProgressPainter(
                  progress: clamped,
                  height: widget.height,
                  time: time,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class NebulaLiquidProgressPainter extends CustomPainter {
  const NebulaLiquidProgressPainter({
    required this.progress,
    required this.height,
    required this.time,
  });

  final double progress;
  final double height;
  final double time;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final radius = Radius.circular(height / 2);
    final track = RRect.fromRectAndRadius(rect, radius);

    canvas.drawRRect(
      track,
      Paint()
        ..color = NebulaColors.alpha(NebulaColors.textSecondary, 0.16)
        ..style = PaintingStyle.fill,
    );

    if (progress <= 0) return;

    final fillWidth = size.width * progress;
    final wave = _wavePath(fillWidth, height, time);
    canvas.save();
    canvas.clipRRect(track);
    canvas.drawPath(
      wave,
      Paint()
        ..shader = NebulaColors.ctaGradient.createShader(
          Rect.fromLTWH(0, 0, fillWidth, height),
        )
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      wave,
      Paint()
        ..color = NebulaColors.alpha(Colors.white, 0.22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    canvas.restore();
  }

  static Path _wavePath(double width, double height, double time) {
    final path = Path();
    path.moveTo(0, height);
    final step = math.max(2.0, width / 48);
    for (var x = 0.0; x <= width; x += step) {
      final normalized = width == 0 ? 0.0 : x / width;
      final y =
          height * 0.5 +
          math.sin(normalized * math.pi * 4 + time * math.pi * 2) *
              height *
              0.16 +
          math.sin(normalized * math.pi * 7 - time * math.pi * 2) *
              height *
              0.07;
      path.lineTo(x, y);
    }
    path.lineTo(width, height);
    path.close();
    return path;
  }

  @override
  bool shouldRepaint(covariant NebulaLiquidProgressPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.height != height ||
      oldDelegate.time != time;
}
