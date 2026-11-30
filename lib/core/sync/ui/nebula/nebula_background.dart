/// Phase 9 — lightweight cosmic background for the sync module.
///
/// The gradient is static. Only capable devices with ambient animation enabled
/// get a slow two-orb drift, driven by a single controller inside a
/// [RepaintBoundary]. Low-end and reduced-motion profiles pay no ticker cost.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'nebula_tokens.dart';

class NebulaBackground extends StatelessWidget {
  const NebulaBackground({super.key, required this.child, this.config});

  final Widget child;
  final NebulaPerfConfig? config;

  @override
  Widget build(BuildContext context) {
    final effective = NebulaPerfConfig.fromContext(context, override: config);
    return Stack(
      children: <Widget>[
        Positioned.fill(
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: NebulaColors.backgroundGradient,
            ),
          ),
        ),
        RepaintBoundary(
          child: effective.enableAmbientAnimation
              ? _DriftingGlows(config: effective)
              : const _StaticGlows(),
        ),
        const Positioned.fill(child: _Vignette()),
        Positioned.fill(
          child: Material(type: MaterialType.transparency, child: child),
        ),
      ],
    );
  }
}

class _StaticGlows extends StatelessWidget {
  const _StaticGlows();

  @override
  Widget build(BuildContext context) => const Stack(
    children: <Widget>[
      _Glow(
        alignment: Alignment.topRight,
        color: NebulaColors.violet,
        size: 280,
        opacity: 0.22,
        offset: Offset(0, 0),
      ),
      _Glow(
        alignment: Alignment.bottomLeft,
        color: NebulaColors.cyan,
        size: 240,
        opacity: 0.14,
        offset: Offset(0, 0),
      ),
    ],
  );
}

class _DriftingGlows extends StatefulWidget {
  const _DriftingGlows({required this.config});

  final NebulaPerfConfig config;

  @override
  State<_DriftingGlows> createState() => _DriftingGlowsState();
}

class _DriftingGlowsState extends State<_DriftingGlows>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final phase = _controller.value * math.pi * 2;
        return Stack(
          children: <Widget>[
            _Glow(
              alignment: Alignment.topRight,
              color: NebulaColors.violet,
              size: 280,
              opacity: 0.22,
              offset: Offset(math.sin(phase) * 26, math.cos(phase) * 18),
            ),
            _Glow(
              alignment: Alignment.bottomLeft,
              color: NebulaColors.cyan,
              size: 240,
              opacity: 0.14,
              offset: Offset(math.cos(phase) * 20, math.sin(phase) * 24),
            ),
          ],
        );
      },
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({
    required this.alignment,
    required this.color,
    required this.size,
    required this.opacity,
    required this.offset,
  });

  final AlignmentGeometry alignment;
  final Color color;
  final double size;
  final double opacity;
  final Offset offset;

  @override
  Widget build(BuildContext context) => Align(
    alignment: alignment,
    child: Transform.translate(
      offset: offset,
      child: IgnorePointer(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: <Color>[
                NebulaColors.alpha(color, opacity),
                NebulaColors.alpha(color, 0),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _Vignette extends StatelessWidget {
  const _Vignette();

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          radius: 1.35,
          colors: <Color>[
            Colors.transparent,
            NebulaColors.alpha(NebulaColors.midnight, 0.62),
          ],
        ),
      ),
    ),
  );
}
