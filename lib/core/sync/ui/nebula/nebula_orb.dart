/// Phase 9 — central backup orb with data-flow arcs and optional particles.
///
/// One controller drives the visual. Reduced-motion and low-end profiles render
/// a static orb with no ticker. No blur filter is used anywhere in this file.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'nebula_tokens.dart';

class NebulaOrb extends StatefulWidget {
  const NebulaOrb({
    super.key,
    required this.progress,
    this.active = false,
    this.success = false,
    this.size = 220,
    this.label,
    this.config,
  });

  final double progress;
  final bool active;
  final bool success;
  final double size;
  final String? label;
  final NebulaPerfConfig? config;

  @override
  State<NebulaOrb> createState() => _NebulaOrbState();
}

class _NebulaOrbState extends State<NebulaOrb>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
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
    final shouldAnimate = widget.active && effective.enableAmbientAnimation;
    if (shouldAnimate && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!shouldAnimate && _controller.isAnimating) {
      _controller.stop();
    }

    final clamped = widget.progress.clamp(0.0, 1.0);
    final time = shouldAnimate ? _controller.value : 0.0;
    final shownLabel = widget.label ?? '${(clamped * 100).round()}%';

    return Semantics(
      label: 'Backup progress ${(clamped * 100).round()} percent',
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return CustomPaint(
              painter: NebulaOrbPainter(
                progress: clamped,
                time: time,
                active: widget.active,
                success: widget.success,
                config: effective,
              ),
              child: Center(
                child: Text(
                  shownLabel,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: NebulaColors.textPrimary,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class NebulaOrbPainter extends CustomPainter {
  const NebulaOrbPainter({
    required this.progress,
    required this.time,
    required this.active,
    required this.success,
    required this.config,
  });

  final double progress;
  final double time;
  final bool active;
  final bool success;
  final NebulaPerfConfig config;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2;
    final ringRect = Rect.fromCircle(center: center, radius: radius * 0.80);

    _drawHalo(canvas, center, radius);
    _drawTrack(canvas, ringRect);
    _drawTicks(canvas, center, radius);
    _drawProgress(canvas, ringRect);
    if (config.enableParticles && active) {
      _drawParticles(canvas, center, radius);
    }
    _drawCore(canvas, Rect.fromCircle(center: center, radius: radius * 0.60));
    if (success) _drawCheck(canvas, center, radius * 0.24);
  }

  void _drawHalo(Canvas canvas, Offset center, double radius) {
    for (var index = 3; index > 0; index--) {
      final factor = 0.94 + index * 0.035;
      final paint = Paint()
        ..color = NebulaColors.alpha(
          success ? NebulaColors.emerald : NebulaColors.cyan,
          0.035 / index,
        )
        ..style = PaintingStyle.fill;
      canvas.drawCircle(center, radius * factor, paint);
    }
  }

  void _drawTrack(Canvas canvas, Rect rect) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 9
      ..strokeCap = StrokeCap.round
      ..color = NebulaColors.alpha(NebulaColors.textSecondary, 0.18);
    canvas.drawCircle(rect.center, rect.width / 2, paint);
  }

  void _drawTicks(Canvas canvas, Offset center, double radius) {
    const tickCount = 24;
    final tickRadius = radius * 0.94;
    for (var index = 0; index < tickCount; index++) {
      final angle = (index / tickCount) * math.pi * 2 - math.pi / 2;
      final pulse = active
          ? 0.35 + 0.65 * math.sin(time * math.pi * 2 + index * 0.45).abs()
          : 0.28;
      final inner = Offset(
        center.dx + math.cos(angle) * tickRadius,
        center.dy + math.sin(angle) * tickRadius,
      );
      final outer = Offset(
        center.dx + math.cos(angle) * (tickRadius + 6),
        center.dy + math.sin(angle) * (tickRadius + 6),
      );
      canvas.drawLine(
        inner,
        outer,
        Paint()
          ..color = NebulaColors.alpha(NebulaColors.violet, pulse)
          ..strokeWidth = 1.5
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  void _drawProgress(Canvas canvas, Rect rect) {
    if (progress <= 0) return;
    final shader = SweepGradient(
      startAngle: -math.pi / 2,
      endAngle: -math.pi / 2 + math.pi * 2,
      colors: <Color>[
        NebulaColors.cyan,
        NebulaColors.electricBlue,
        NebulaColors.violet,
        NebulaColors.neonMagenta,
        NebulaColors.cyan,
      ],
    ).createShader(rect);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 9
      ..strokeCap = StrokeCap.round;
    if (success) {
      paint.color = NebulaColors.alpha(NebulaColors.emerald, 0.95);
    } else {
      paint.shader = shader;
    }
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * progress, false, paint);
  }

  void _drawParticles(Canvas canvas, Offset center, double radius) {
    const golden = 2.399963229728653; // golden angle in radians
    final travel = radius * 0.22;
    for (var index = 0; index < config.particleCount; index++) {
      final direction = index.isEven ? 1.0 : -1.0;
      final angle = index * golden + time * math.pi * 2 * direction;
      final phase = ((time * 1.7 + index / config.particleCount) % 1.0);
      final orbit = radius * 0.88 - phase * travel;
      final position = Offset(
        center.dx + math.cos(angle) * orbit,
        center.dy + math.sin(angle) * orbit,
      );
      final opacity = (1 - phase) * 0.55;
      canvas.drawCircle(
        position,
        1.6 + (index % 3) * 0.5,
        Paint()
          ..color = NebulaColors.alpha(
            index.isEven ? NebulaColors.cyan : NebulaColors.neonMagenta,
            opacity,
          )
          ..style = PaintingStyle.fill,
      );
    }
  }

  void _drawCore(Canvas canvas, Rect rect) {
    final shader = NebulaColors.orbCoreGradient.createShader(rect);
    canvas.drawCircle(rect.center, rect.width / 2, Paint()..shader = shader);
    canvas.drawCircle(
      rect.center,
      rect.width / 2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = NebulaColors.alpha(NebulaColors.cyan, 0.28),
    );
  }

  void _drawCheck(Canvas canvas, Offset center, double size) {
    final paint = Paint()
      ..color = NebulaColors.textPrimary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawLine(
      center + Offset(-size * 0.45, 0),
      center + Offset(-size * 0.08, size * 0.38),
      paint,
    );
    canvas.drawLine(
      center + Offset(-size * 0.08, size * 0.38),
      center + Offset(size * 0.52, -size * 0.42),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant NebulaOrbPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.time != time ||
      oldDelegate.active != active ||
      oldDelegate.success != success ||
      oldDelegate.config.enableParticles != config.enableParticles ||
      oldDelegate.config.particleCount != config.particleCount ||
      oldDelegate.config.enableAmbientAnimation !=
          config.enableAmbientAnimation;
}
