/// INK & EMBER — reusable sketch-style form components.
///
/// These widgets are local to the Backup & Sync setup screen. They keep the
/// existing callbacks and controllers intact; only the presentation changes.
/// No blur, particle effect or continuous animation is used.
library;

import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import 'ink_ember_paint.dart';
import 'ink_ember_tokens.dart';

/// Paints a rough outline/fill around any child and animates only the selected
/// border highlight. [seed] keeps each card's imperfections stable.
class InkEmberSketchOutline extends StatelessWidget {
  const InkEmberSketchOutline({
    required this.child,
    super.key,
    this.accent = InkEmberColors.primary,
    this.fillColor,
    this.radius = InkEmberSpacing.cardRadius,
    this.seed = 0,
    this.focused = false,
    this.hasError = false,
    this.showFocus = false,
    this.cornerTicks = true,
    this.doubleStroke = true,
    this.padding = EdgeInsets.zero,
    this.motion = const InkEmberMotion(),
  });

  final Widget child;
  final Color accent;
  final Color? fillColor;
  final double radius;
  final int seed;
  final bool focused;
  final bool hasError;
  final bool showFocus;
  final bool cornerTicks;
  final bool doubleStroke;
  final EdgeInsetsGeometry padding;
  final InkEmberMotion motion;

  @override
  Widget build(BuildContext context) {
    final color = hasError ? InkEmberColors.fire : accent;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: focused && showFocus ? 1 : 0),
      duration: motion.micro,
      builder: (context, progress, _) {
        return CustomPaint(
          painter: InkEmberSketchPainter(
            accent: color,
            fillColor: fillColor,
            radius: radius,
            seed: seed,
            focusProgress: progress,
            cornerTicks: cornerTicks,
            doubleStroke: doubleStroke,
          ),
          child: Padding(padding: padding, child: child),
        );
      },
    );
  }
}

/// Dark matte section card with an ink header and one-shot reveal.
class InkEmberCard extends StatelessWidget {
  const InkEmberCard({
    required this.child,
    super.key,
    this.eyebrow,
    this.title,
    this.accent = InkEmberColors.primary,
    this.seed = 0,
    this.motion = const InkEmberMotion(),
  });

  final Widget child;
  final String? eyebrow;
  final String? title;
  final Color accent;
  final int seed;
  final InkEmberMotion motion;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: 1),
      duration: motion.reveal,
      builder: (context, value, _) {
        final revealed = motion.enableMotion ? value : 1.0;
        return Opacity(
          opacity: revealed,
          child: Transform.translate(
            offset: Offset(0, 6 * (1 - revealed)),
            child: InkEmberSketchOutline(
              accent: accent,
              fillColor: InkEmberColors.surface,
              radius: InkEmberSpacing.cardRadius,
              seed: seed,
              motion: motion,
              padding: const EdgeInsets.fromLTRB(
                InkEmberSpacing.md,
                InkEmberSpacing.sm + 2,
                InkEmberSpacing.md,
                InkEmberSpacing.md,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (eyebrow != null)
                    Text(
                      eyebrow!.toUpperCase(),
                      style: TextStyle(
                        color: accent,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.1,
                      ),
                    ),
                  if (title != null) ...<Widget>[
                    SizedBox(height: eyebrow == null ? 0 : InkEmberSpacing.xxs),
                    Text(
                      title!,
                      style: const TextStyle(
                        color: InkEmberColors.paper,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  if (eyebrow != null || title != null)
                    const SizedBox(height: InkEmberSpacing.sm),
                  child,
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Sketch text field. Keeps [TextEditingController] and [labelText] unchanged.
class InkEmberField extends StatefulWidget {
  const InkEmberField({
    required this.label,
    required this.controller,
    required this.icon,
    super.key,
    this.obscure = false,
    this.hasError = false,
    this.enabled = true,
    this.seed = 0,
    this.motion = const InkEmberMotion(),
  });

  final String label;
  final TextEditingController controller;
  final InkEmberIconData icon;
  final bool obscure;
  final bool hasError;
  final bool enabled;
  final int seed;
  final InkEmberMotion motion;

  @override
  State<InkEmberField> createState() => _InkEmberFieldState();
}

class _InkEmberFieldState extends State<InkEmberField> {
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    // TextField updates itself on focus, but the sketch outline needs its own
    // rebuild to reveal the selected border.
    _focus.addListener(_onFocusChanged);
  }

  void _onFocusChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChanged);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final focused = _focus.hasFocus;
    return Opacity(
      opacity: widget.enabled ? 1 : 0.6,
      child: InkEmberSketchOutline(
        radius: InkEmberSpacing.fieldRadius,
        seed: widget.seed,
        focused: focused,
        hasError: widget.hasError,
        showFocus: true,
        cornerTicks: false,
        padding: const EdgeInsets.symmetric(horizontal: InkEmberSpacing.sm),
        motion: widget.motion,
        child: TextField(
          focusNode: _focus,
          controller: widget.controller,
          obscureText: widget.obscure,
          enabled: widget.enabled,
          autocorrect: false,
          enableSuggestions: false,
          cursorColor: InkEmberColors.primary,
          style: const TextStyle(color: InkEmberColors.paper, fontSize: 14),
          decoration: InputDecoration(
            labelText: widget.label,
            labelStyle: const TextStyle(
              color: InkEmberColors.muted,
              fontSize: 13,
            ),
            floatingLabelStyle: TextStyle(
              color: widget.hasError
                  ? InkEmberColors.fire
                  : InkEmberColors.primary,
              fontSize: 12,
            ),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            errorBorder: InputBorder.none,
            focusedErrorBorder: InputBorder.none,
            filled: false,
            prefixIcon: Padding(
              padding: const EdgeInsets.only(right: InkEmberSpacing.xs),
              child: InkEmberIcon(
                icon: widget.icon,
                color: widget.hasError
                    ? InkEmberColors.fire
                    : focused
                    ? InkEmberColors.primary
                    : InkEmberColors.muted,
                size: 17,
              ),
            ),
            prefixIconConstraints: const BoxConstraints(
              minWidth: 28,
              maxHeight: 40,
            ),
            contentPadding: const EdgeInsets.symmetric(
              vertical: InkEmberSpacing.xs,
            ),
          ),
        ),
      ),
    );
  }
}

/// Sketch KDF selector. The generic parameter keeps KdfProfile typed.
class InkEmberDropdown<T> extends StatelessWidget {
  const InkEmberDropdown({
    required this.value,
    required this.items,
    required this.onChanged,
    required this.label,
    super.key,
    this.hasError = false,
    this.seed = 0,
    this.motion = const InkEmberMotion(),
  });

  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final String label;
  final bool hasError;
  final int seed;
  final InkEmberMotion motion;

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    return Opacity(
      opacity: enabled ? 1 : 0.6,
      child: InkEmberSketchOutline(
        radius: InkEmberSpacing.fieldRadius,
        seed: seed,
        hasError: hasError,
        cornerTicks: false,
        padding: const EdgeInsets.symmetric(horizontal: InkEmberSpacing.sm),
        motion: motion,
        child: DropdownButtonFormField<T>(
          initialValue: value,
          isExpanded: true,
          icon: const InkEmberIcon(
            icon: InkEmberIconData.chevronDown,
            color: InkEmberColors.yellow,
            size: 16,
          ),
          dropdownColor: InkEmberColors.surface,
          borderRadius: BorderRadius.circular(InkEmberSpacing.fieldRadius),
          style: const TextStyle(color: InkEmberColors.paper, fontSize: 14),
          decoration: InputDecoration(
            labelText: label,
            labelStyle: const TextStyle(
              color: InkEmberColors.muted,
              fontSize: 13,
            ),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(
              vertical: InkEmberSpacing.xs,
            ),
          ),
          items: items,
          onChanged: onChanged,
        ),
      ),
    );
  }
}

/// Hand-inked private/public switch.
class InkEmberSwitchRow extends StatelessWidget {
  const InkEmberSwitchRow({
    required this.value,
    required this.onChanged,
    required this.title,
    required this.subtitle,
    super.key,
    this.motion = const InkEmberMotion(),
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String title;
  final String subtitle;
  final InkEmberMotion motion;

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: Semantics(
        checked: value,
        enabled: enabled,
        label: title,
        child: InkWell(
          onTap: enabled ? () => onChanged!(!value) : null,
          borderRadius: BorderRadius.circular(InkEmberSpacing.fieldRadius),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: InkEmberSpacing.xs),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: const TextStyle(
                          color: InkEmberColors.paper,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: InkEmberSpacing.xxs),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          color: InkEmberColors.muted,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: InkEmberSpacing.sm),
                SizedBox(
                  width: 44,
                  height: 24,
                  child: InkEmberSketchOutline(
                    accent: enabled && value
                        ? InkEmberColors.primary
                        : InkEmberColors.muted,
                    radius: 11,
                    seed: 77,
                    cornerTicks: false,
                    doubleStroke: false,
                    motion: motion,
                    padding: const EdgeInsets.all(3),
                    child: AnimatedAlign(
                      duration: motion.micro,
                      alignment: value
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Container(
                        width: 15,
                        height: 15,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: InkEmberColors.paper,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Hand-inked consent checkbox.
class InkEmberCheckRow extends StatelessWidget {
  const InkEmberCheckRow({
    required this.value,
    required this.onChanged,
    required this.label,
    super.key,
    this.motion = const InkEmberMotion(),
  });

  final bool value;
  final ValueChanged<bool?>? onChanged;
  final String label;
  final InkEmberMotion motion;

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: Semantics(
        checked: value,
        enabled: enabled,
        label: label,
        child: InkWell(
          onTap: enabled ? () => onChanged!(!value) : null,
          borderRadius: BorderRadius.circular(InkEmberSpacing.fieldRadius),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: InkEmberSpacing.xs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                InkEmberSketchOutline(
                  accent: enabled && value
                      ? InkEmberColors.primary
                      : InkEmberColors.muted,
                  radius: 5,
                  seed: 91,
                  cornerTicks: false,
                  doubleStroke: false,
                  motion: motion,
                  padding: const EdgeInsets.all(2),
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: enabled && value
                        ? const InkEmberIcon(
                            icon: InkEmberIconData.check,
                            color: InkEmberColors.yellow,
                            size: 16,
                          )
                        : null,
                  ),
                ),
                const SizedBox(width: InkEmberSpacing.sm),
                Expanded(
                  child: Text(
                    label,
                    style: const TextStyle(
                      color: InkEmberColors.paper,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Bold ink CTA or secondary action with event-driven press feedback.
class InkEmberButton extends StatefulWidget {
  const InkEmberButton({
    required this.label,
    super.key,
    this.icon,
    this.onPressed,
    this.loading = false,
    this.primary = true,
    this.motion = const InkEmberMotion(),
  });

  final String label;
  final InkEmberIconData? icon;
  final VoidCallback? onPressed;
  final bool loading;
  final bool primary;
  final InkEmberMotion motion;

  @override
  State<InkEmberButton> createState() => _InkEmberButtonState();
}

class _InkEmberButtonState extends State<InkEmberButton> {
  bool _pressed = false;

  void _onDown(_) {
    if (!_enabled) return;
    if (widget.motion.enableHaptics) {
      unawaited(HapticFeedback.lightImpact());
    }
    if (widget.motion.enableMotion) setState(() => _pressed = true);
  }

  void _onUp() {
    if (_pressed && mounted) setState(() => _pressed = false);
  }

  bool get _enabled => widget.onPressed != null && !widget.loading;

  @override
  Widget build(BuildContext context) {
    final disabled = widget.onPressed == null && !widget.loading;
    final fill = disabled
        ? InkEmberColors.surface
        : widget.primary
        ? InkEmberColors.primary
        : InkEmberColors.surface;
    final border = disabled
        ? InkEmberColors.muted
        : widget.primary
        ? InkEmberColors.yellow
        : InkEmberColors.primary;
    final foreground = disabled
        ? InkEmberColors.muted
        : widget.primary
        ? InkEmberColors.background
        : InkEmberColors.paper;

    return Semantics(
      button: true,
      enabled: _enabled,
      child: GestureDetector(
        onTapDown: _enabled ? _onDown : null,
        onTapUp: _enabled ? (_) => _onUp() : null,
        onTapCancel: _enabled ? _onUp : null,
        onTap: _enabled ? widget.onPressed : null,
        child: AnimatedScale(
          scale: _pressed ? 0.98 : 1,
          duration: widget.motion.micro,
          child: InkEmberSketchOutline(
            accent: border,
            fillColor: fill,
            radius: InkEmberSpacing.buttonRadius,
            seed: widget.primary ? 13 : 29,
            cornerTicks: false,
            padding: const EdgeInsets.symmetric(
              horizontal: InkEmberSpacing.md,
              vertical: InkEmberSpacing.sm,
            ),
            motion: widget.motion,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                if (widget.loading)
                  SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(foreground),
                    ),
                  )
                else if (widget.icon != null)
                  InkEmberIcon(icon: widget.icon!, color: foreground, size: 16),
                if (!widget.loading && widget.icon != null)
                  const SizedBox(width: InkEmberSpacing.xs),
                Text(
                  widget.label,
                  style: TextStyle(
                    color: _enabled
                        ? foreground
                        : InkEmberColors.alpha(foreground, 0.45),
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
