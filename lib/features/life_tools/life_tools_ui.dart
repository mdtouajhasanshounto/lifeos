import 'package:flutter/material.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/slim_glass_card.dart';

/// Life Tools পর্দাগুলোর সাধারণ কাঠামো — glass ও খাতা pack দুটোতেই
/// AppBackground নিজে সামলায়, কার্ড SlimGlassCard।
class LifeToolScaffold extends StatelessWidget {
  final String title;
  final String subtitle;
  final List<Widget> children;
  final Widget? floatingActionButton;

  const LifeToolScaffold({
    super.key,
    required this.title,
    required this.subtitle,
    required this.children,
    this.floatingActionButton,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: floatingActionButton,
      body: AppBackground(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 16, 4),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: Icon(
                        Icons.arrow_back_rounded,
                        color: c.textSecondary,
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              color: c.textPrimary,
                            ),
                          ),
                          Text(
                            subtitle,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                  children: children,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// ভেতরে যেকোনো content রাখা যায় এমন চিকন কার্ড — ফুল/প্রজাপতি
/// নকশা ভেতরে clip করা, হালকা radius, প্রবেশ animation।
class ToolCard extends StatelessWidget {
  final Widget child;
  final Color accent;
  final CardDecor decor;
  final int order;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const ToolCard({
    super.key,
    required this.child,
    required this.accent,
    this.decor = CardDecor.flower,
    this.order = 0,
    this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final card = ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: c.notebook ? c.cardColor : null,
          gradient: c.notebook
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
                : Colors.white.withValues(alpha: c.isLight ? 0.6 : 0.14),
            width: c.notebook ? 1.2 : 1,
          ),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Stack(
          children: [
            Positioned(
              right: -8,
              top: -10,
              child: IgnorePointer(
                child: Icon(
                  switch (decor) {
                    CardDecor.flower => Icons.local_florist_rounded,
                    CardDecor.butterfly => Icons.flutter_dash_rounded,
                    CardDecor.bird => Icons.eco_rounded,
                    CardDecor.leaf => Icons.eco_outlined,
                  },
                  size: 54,
                  color: (c.notebook ? (c.inkColor ?? accent) : accent)
                      .withValues(alpha: 0.10),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              child: child,
            ),
          ],
        ),
      ),
    );
    final wrapped = TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 380 + (order % 8) * 55),
      curve: Curves.easeOutCubic,
      child: card,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 12 * (1 - t)),
          child: child,
        ),
      ),
    );
    if (onTap == null && onLongPress == null) return wrapped;
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: wrapped,
    );
  }
}

class ToolEmpty extends StatelessWidget {
  final String text;
  const ToolEmpty(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28),
      child: Center(
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12.5, color: c.textSecondary),
        ),
      ),
    );
  }
}

/// ছোট form sheet — field গুলো caller বানায়, এটা শুধু কাঠামো।
Future<bool> showToolSheet(
  BuildContext context, {
  required String title,
  required List<Widget> fields,
  String saveLabel = 'সংরক্ষণ করো',
}) async {
  final c = AppTheme.of(context);
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        20 + MediaQuery.of(ctx).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 14),
            ...fields,
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(saveLabel),
            ),
          ],
        ),
      ),
    ),
  );
  return ok == true;
}

InputDecoration toolField(String label, {String? hint}) => InputDecoration(
  labelText: label,
  hintText: hint,
  border: const OutlineInputBorder(
    borderRadius: BorderRadius.all(Radius.circular(10)),
  ),
);

Future<bool> confirmDelete(BuildContext context, String what) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('মুছে ফেলবে?'),
      content: Text('$what মুছে যাবে।'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('না'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('মুছো'),
        ),
      ],
    ),
  );
  return ok == true;
}
