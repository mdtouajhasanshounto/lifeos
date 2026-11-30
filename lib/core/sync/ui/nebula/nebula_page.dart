/// Phase 9 — scoped dark page shell and fluid route for the sync module.
///
/// This does not alter the global app theme. Screens opt in by using this
/// shell inside `lib/core/sync/ui/`.
library;

import 'package:flutter/material.dart';

import 'nebula_background.dart';
import 'nebula_tokens.dart';

class NebulaPage extends StatelessWidget {
  const NebulaPage({
    super.key,
    required this.title,
    required this.body,
    this.subtitle,
    this.actions = const <Widget>[],
    this.onBack,
    this.config,
  });

  final String title;
  final String? subtitle;
  final Widget body;
  final List<Widget> actions;
  final VoidCallback? onBack;
  final NebulaPerfConfig? config;

  @override
  Widget build(BuildContext context) {
    final effective = NebulaPerfConfig.fromContext(context, override: config);
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: NebulaColors.midnight,
      body: NebulaBackground(
        config: effective,
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  NebulaSpacing.lg,
                  NebulaSpacing.md,
                  NebulaSpacing.lg,
                  NebulaSpacing.sm,
                ),
                child: Row(
                  children: <Widget>[
                    if (onBack != null)
                      IconButton(
                        onPressed: onBack,
                        icon: const Icon(Icons.arrow_back_ios_new_rounded),
                        color: NebulaColors.textSecondary,
                        tooltip: 'Back',
                      ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            title,
                            style: textTheme.headlineSmall?.copyWith(
                              color: NebulaColors.textPrimary,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.4,
                            ),
                          ),
                          if (subtitle != null)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: NebulaSpacing.xxs,
                              ),
                              child: Text(
                                subtitle!,
                                style: textTheme.bodySmall?.copyWith(
                                  color: NebulaColors.textSecondary,
                                ),
                              ),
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
                  padding: const EdgeInsets.fromLTRB(
                    NebulaSpacing.lg,
                    NebulaSpacing.sm,
                    NebulaSpacing.lg,
                    NebulaSpacing.xl,
                  ),
                  child: body,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Fluid fade + slight lift + scale. Reduced-motion callers get fade only.
  static PageRoute<T> route<T>(Widget child, {NebulaPerfConfig? config}) {
    final reduced = config?.enableAmbientAnimation == false;
    return PageRouteBuilder<T>(
      pageBuilder: (context, animation, secondaryAnimation) => child,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final fade = FadeTransition(opacity: animation, child: child);
        if (reduced) return fade;
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.035),
            end: Offset.zero,
          ).animate(curved),
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.985, end: 1).animate(curved),
            child: fade,
          ),
        );
      },
    );
  }
}
