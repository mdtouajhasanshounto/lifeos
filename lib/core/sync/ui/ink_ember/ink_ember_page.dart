/// INK & EMBER — scoped page shell for the setup screen only.
///
/// The global LifeOS theme is untouched. This shell renders a dark notebook
/// surface with a static hatch and a compact editorial header.
library;

import 'package:flutter/material.dart';

import 'ink_ember_components.dart';
import 'ink_ember_paint.dart';
import 'ink_ember_tokens.dart';

class InkEmberPage extends StatelessWidget {
  const InkEmberPage({
    required this.title,
    required this.body,
    super.key,
    this.subtitle,
    this.onBack,
    this.motion = const InkEmberMotion(),
  });

  final String title;
  final String? subtitle;
  final Widget body;
  final VoidCallback? onBack;
  final InkEmberMotion motion;

  @override
  Widget build(BuildContext context) {
    final effective = InkEmberMotion.fromContext(context, override: motion);

    return Scaffold(
      backgroundColor: InkEmberColors.background,
      body: Stack(
        children: <Widget>[
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(painter: const InkEmberHatchPainter()),
            ),
          ),
          SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    InkEmberSpacing.lg,
                    InkEmberSpacing.sm,
                    InkEmberSpacing.lg,
                    InkEmberSpacing.xs,
                  ),
                  child: Row(
                    children: <Widget>[
                      if (onBack != null)
                        Tooltip(
                          message: 'Back',
                          child: InkWell(
                            onTap: onBack,
                            borderRadius: BorderRadius.circular(10),
                            child: const Padding(
                              padding: EdgeInsets.all(InkEmberSpacing.xs),
                              child: InkEmberIcon(
                                icon: InkEmberIconData.chevronBack,
                                color: InkEmberColors.paper,
                                size: 20,
                              ),
                            ),
                          ),
                        ),
                      const SizedBox(width: InkEmberSpacing.xs),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              title,
                              style: const TextStyle(
                                color: InkEmberColors.paper,
                                fontSize: 21,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.2,
                              ),
                            ),
                            if (subtitle != null)
                              Padding(
                                padding: const EdgeInsets.only(
                                  top: InkEmberSpacing.xxs,
                                ),
                                child: Text(
                                  subtitle!,
                                  style: const TextStyle(
                                    color: InkEmberColors.muted,
                                    fontSize: 11,
                                    letterSpacing: 0.3,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      InkEmberSketchOutline(
                        accent: InkEmberColors.yellow,
                        radius: InkEmberSpacing.badgeRadius,
                        seed: 5,
                        cornerTicks: false,
                        doubleStroke: false,
                        motion: effective,
                        padding: const EdgeInsets.symmetric(
                          horizontal: InkEmberSpacing.sm,
                          vertical: InkEmberSpacing.xxs + 1,
                        ),
                        child: const Text(
                          'SETUP',
                          style: TextStyle(
                            color: InkEmberColors.yellow,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: InkEmberSpacing.lg),
                  child: Divider(height: 1, color: InkEmberColors.hairline),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(
                      InkEmberSpacing.lg,
                      InkEmberSpacing.sm,
                      InkEmberSpacing.lg,
                      InkEmberSpacing.xl,
                    ),
                    child: body,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Fade + slight lift only. Reduced-motion callers get a plain fade.
  static PageRoute<T> route<T>(Widget child, {InkEmberMotion? motion}) {
    return PageRouteBuilder<T>(
      pageBuilder: (context, animation, secondaryAnimation) => child,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        // Explicit low-end callers and the platform accessibility setting both
        // win over the default lift transition.
        final reduced =
            motion?.enableMotion == false ||
            MediaQuery.maybeOf(context)?.disableAnimations == true;
        final fade = FadeTransition(opacity: animation, child: child);
        if (reduced) return fade;
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.025),
            end: Offset.zero,
          ).animate(curved),
          child: fade,
        );
      },
    );
  }
}
