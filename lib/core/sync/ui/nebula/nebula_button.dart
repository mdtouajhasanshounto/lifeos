/// Phase 9 — magnetic gradient CTA with optional light haptic feedback.
///
/// The press animation is short and event-driven: there is no idle ticker.
/// Haptics fire only on an explicit enabled press.
library;

import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import 'nebula_tokens.dart';

class NebulaMagneticButton extends StatefulWidget {
  const NebulaMagneticButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.loading = false,
    this.config,
    this.gradient,
    this.minimumWidth = 180,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool loading;
  final NebulaPerfConfig? config;
  final Gradient? gradient;
  final double minimumWidth;

  @override
  State<NebulaMagneticButton> createState() => _NebulaMagneticButtonState();
}

class _NebulaMagneticButtonState extends State<NebulaMagneticButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );
  late final Animation<double> _glow = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOut,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _press() {
    final config = NebulaPerfConfig.fromContext(
      context,
      override: widget.config,
    );
    if (config.enableHaptics) unawaited(HapticFeedback.lightImpact());
    if (config.enableAmbientAnimation) {
      _controller.forward();
    }
  }

  void _release() {
    if (_controller.isAnimating || _controller.value > 0) {
      _controller.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final effective = NebulaPerfConfig.fromContext(
      context,
      override: widget.config,
    );
    final enabled = widget.onPressed != null && !widget.loading;

    final content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        if (widget.loading)
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(
                NebulaColors.textPrimary,
              ),
            ),
          )
        else if (widget.icon != null)
          Icon(widget.icon, size: 18, color: NebulaColors.textPrimary),
        if (!widget.loading && widget.icon != null) const SizedBox(width: 8),
        Text(
          widget.label,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
            color: NebulaColors.textPrimary,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
          ),
        ),
      ],
    );

    return Semantics(
      button: true,
      enabled: enabled,
      child: GestureDetector(
        onTapDown: enabled ? (_) => _press() : null,
        onTapUp: enabled ? (_) => _release() : null,
        onTapCancel: enabled ? _release : null,
        onTap: enabled ? widget.onPressed : null,
        child: AnimatedBuilder(
          animation: _glow,
          builder: (context, _) {
            final glow = effective.enableAmbientAnimation ? _glow.value : 0.0;
            final enabledGradient = widget.gradient ?? NebulaColors.ctaGradient;
            final decoration = BoxDecoration(
              gradient: enabled
                  ? enabledGradient
                  : const LinearGradient(
                      colors: <Color>[Color(0x33475670), Color(0x332F6BFF)],
                    ),
              borderRadius: BorderRadius.circular(NebulaSpacing.pillRadius),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: NebulaColors.alpha(
                    NebulaColors.cyan,
                    0.12 + 0.34 * glow,
                  ),
                  blurRadius: 12 + 22 * glow,
                  spreadRadius: glow * 2,
                ),
              ],
            );
            return Container(
              constraints: BoxConstraints(minWidth: widget.minimumWidth),
              padding: const EdgeInsets.symmetric(
                horizontal: NebulaSpacing.lg,
                vertical: NebulaSpacing.sm + 2,
              ),
              decoration: decoration,
              child: Transform.scale(scale: 1 - 0.02 * glow, child: content),
            );
          },
        ),
      ),
    );
  }
}
