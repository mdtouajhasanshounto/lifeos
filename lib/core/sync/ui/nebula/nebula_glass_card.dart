/// Phase 9 — translucent card with a gradient hairline border.
///
/// The expensive [BackdropFilter] is skipped unless the effective performance
/// profile enables it. The card never reads global theme or app state.
library;

import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import 'nebula_tokens.dart';

class NebulaGlassCard extends StatelessWidget {
  const NebulaGlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(NebulaSpacing.md),
    this.margin = EdgeInsets.zero,
    this.radius = NebulaSpacing.cardRadius,
    this.accent,
    this.config,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final double radius;
  final Color? accent;
  final NebulaPerfConfig? config;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final effective = NebulaPerfConfig.fromContext(context, override: config);
    final borderRadius = BorderRadius.all(Radius.circular(radius));
    final fill = Container(
      decoration: BoxDecoration(
        gradient: NebulaColors.cardFillGradient,
        borderRadius: borderRadius,
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: NebulaColors.alpha(
              accent ?? NebulaColors.electricBlue,
              0.12,
            ),
            blurRadius: 18,
            spreadRadius: 0,
          ),
        ],
      ),
      padding: padding,
      child: child,
    );

    final surface = ClipRRect(
      borderRadius: borderRadius,
      child: effective.effectiveBlurSigma > 0
          ? BackdropFilter(
              filter: ImageFilter.blur(
                sigmaX: effective.effectiveBlurSigma,
                sigmaY: effective.effectiveBlurSigma,
              ),
              child: fill,
            )
          : fill,
    );

    final borderGradient = accent == null
        ? NebulaColors.cardBorderGradient
        : LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[
              NebulaColors.alpha(accent!, 0.72),
              NebulaColors.alpha(accent!, 0.08),
            ],
          );

    final card = RepaintBoundary(
      child: Container(
        margin: margin,
        padding: const EdgeInsets.all(1),
        decoration: BoxDecoration(
          gradient: borderGradient,
          borderRadius: borderRadius,
        ),
        child: surface,
      ),
    );

    if (onTap == null) return card;
    return Semantics(
      button: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: card,
      ),
    );
  }
}
