/// Backup & Sync-এর theme-অনুযায়ী UI — Glass/খাতা pack-এ slim glass কার্ড,
/// Friday/রমজান theme-এ খিলান কার্ড। সব রং AppTheme থেকে, হালকা radius,
/// icon লেখার পাশে, overflow নয়।
library;

import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/friday_arch_card.dart';
import 'package:lifeos/widgets/glass_card.dart';

class SyncPage extends StatelessWidget {
  const SyncPage({
    super.key,
    required this.title,
    required this.subtitle,
    required this.body,
    this.onBack,
    this.actions = const <Widget>[],
  });

  final String title;
  final String subtitle;
  final Widget body;
  final VoidCallback? onBack;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final content = SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 16, 4),
            child: Row(
              children: <Widget>[
                if (onBack != null)
                  IconButton(
                    onPressed: onBack,
                    icon: Icon(Icons.arrow_back_rounded, color: c.textPrimary),
                    tooltip: 'পেছনে',
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: c.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: c.textSecondary),
                      ),
                    ],
                  ),
                ),
                ...actions,
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              child: body,
            ),
          ),
        ],
      ),
    );
    // AppBackground settings box চায়; test/preview-তে box খোলা না থাকলে
    // theme gradient-ই যথেষ্ট।
    if (Hive.isBoxOpen('settings')) {
      return AppBackground(child: content);
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [c.gradientTop, c.gradientBottom],
        ),
      ),
      child: Material(type: MaterialType.transparency, child: content),
    );
  }
}

/// Slim কার্ড — Friday/রমজানে খিলান, বাকি pack-এ glass।
class SyncCard extends StatelessWidget {
  const SyncCard({
    super.key,
    required this.child,
    this.title,
    this.eyebrow,
    this.icon,
    this.accent,
  });

  final Widget child;
  final String? title;
  final String? eyebrow;
  final IconData? icon;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final accentColor = accent ?? c.primary;
    final inner = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (eyebrow != null)
          Text(
            eyebrow!,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: accentColor,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
        if (title != null) ...<Widget>[
          if (eyebrow != null) const SizedBox(height: 2),
          Row(
            children: <Widget>[
              if (icon != null) ...<Widget>[
                Icon(icon, size: 19, color: accentColor),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  title!,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: c.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        child,
      ],
    );
    if (c.friday || c.ramadan) {
      return FridayArchCard(
        padding: const EdgeInsets.fromLTRB(14, 20, 14, 12),
        child: inner,
      );
    }
    return GlassCard(
      padding: const EdgeInsets.all(14),
      borderRadius: const BorderRadius.all(Radius.circular(10)),
      accent: accent,
      child: inner,
    );
  }
}

class SyncField extends StatelessWidget {
  const SyncField({
    super.key,
    required this.label,
    required this.controller,
    required this.icon,
    this.hint,
    this.obscure = false,
    this.enabled = true,
  });

  final String label;
  final String? hint;
  final TextEditingController controller;
  final IconData icon;
  final bool obscure;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: c.textSecondary.withValues(alpha: 0.35)),
    );
    return TextField(
      controller: controller,
      obscureText: obscure,
      enabled: enabled,
      autocorrect: false,
      enableSuggestions: false,
      style: TextStyle(color: c.textPrimary, fontSize: 14),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        labelStyle: TextStyle(color: c.textSecondary, fontSize: 13),
        hintStyle: TextStyle(
          color: c.textSecondary.withValues(alpha: 0.65),
          fontSize: 13,
        ),
        prefixIcon: Icon(icon, size: 19, color: c.primary),
        filled: true,
        fillColor: c.surfaceColor.withValues(alpha: c.notebook ? 0.55 : 0.45),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
        border: border,
        enabledBorder: border,
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: c.primary, width: 1.4),
        ),
      ),
    );
  }
}

class SyncButton extends StatelessWidget {
  const SyncButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.primary = true,
    this.loading = false,
    this.color,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool primary;
  final bool loading;

  /// Primary বোতামের বিশেষ রং (যেমন বিপজ্জনক কাজে লাল); না দিলে theme primary।
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
    );
    final child = Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (loading)
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        else
          Icon(icon, size: 18),
        const SizedBox(width: 7),
        Flexible(
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ],
    );
    if (primary) {
      return FilledButton(
        onPressed: loading ? null : onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: color ?? c.primary,
          foregroundColor: Colors.white,
          shape: shape,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
        child: child,
      );
    }
    return OutlinedButton(
      onPressed: loading ? null : onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: c.textPrimary,
        side: BorderSide(color: c.primary.withValues(alpha: 0.55)),
        shape: shape,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      ),
      child: child,
    );
  }
}

class SyncSwitchRow extends StatelessWidget {
  const SyncSwitchRow({
    super.key,
    required this.value,
    required this.onChanged,
    required this.title,
    this.subtitle,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Material(
      type: MaterialType.transparency,
      child: SwitchListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        value: value,
        onChanged: onChanged,
        activeThumbColor: c.primary,
        title: Text(
          title,
          style: TextStyle(
            color: c.textPrimary,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: subtitle == null
            ? null
            : Text(
                subtitle!,
                style: TextStyle(color: c.textSecondary, fontSize: 12),
              ),
      ),
    );
  }
}

class SyncCheckRow extends StatelessWidget {
  const SyncCheckRow({
    super.key,
    required this.value,
    required this.onChanged,
    required this.label,
  });

  final bool value;
  final ValueChanged<bool?>? onChanged;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Material(
      type: MaterialType.transparency,
      child: CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        controlAffinity: ListTileControlAffinity.leading,
        value: value,
        onChanged: onChanged,
        activeColor: c.primary,
        title: Text(
          label,
          style: TextStyle(color: c.textPrimary, fontSize: 13),
        ),
      ),
    );
  }
}

/// Overflow-নিরাপদ progress bar, theme রঙে।
class SyncProgressBar extends StatelessWidget {
  const SyncProgressBar({super.key, required this.fraction});

  final double fraction;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return FridayProgressBar(
      fraction: fraction,
      color: c.primary,
      track: c.textSecondary.withValues(alpha: 0.22),
    );
  }
}

TextStyle syncBodyStyle(BuildContext context) => TextStyle(
  color: AppTheme.of(context).textSecondary,
  fontSize: 12.5,
  height: 1.45,
);
