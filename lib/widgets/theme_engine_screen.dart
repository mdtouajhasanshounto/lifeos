import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/theme/background_presets.dart';
import 'package:lifeos/theme/theme_pack.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/dot_matrix.dart';

class ThemeEngineScreen extends StatelessWidget {
  final ValueNotifier<int> themeIndex;

  const ThemeEngineScreen({super.key, required this.themeIndex});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return AppBackground(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 4),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.arrow_back_rounded, color: c.textPrimary),
                  ),
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [c.primary, c.secondary],
                      ),
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: [
                        BoxShadow(
                          color: c.glow.withValues(alpha: 0.35),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Icon(
                      Icons.palette_outlined,
                      color: Colors.white,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'THEME ENGINE',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.5,
                            color: c.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'আগের সব কিছু ঠিক থাকবে, শুধু রঙ বদলাবে',
                          style: TextStyle(
                            fontSize: 12,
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
                padding: const EdgeInsets.all(16),
                physics: const BouncingScrollPhysics(),
                children: [
                  const _DesignPackSection(),
                  const SizedBox(height: 26),
                  Text(
                    'থিম বেছে নিন',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.4,
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  ValueListenableBuilder<int>(
                    valueListenable: themeIndex,
                    builder: (context, current, _) => Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: List.generate(AppColors.themes.length, (i) {
                        final t = AppColors.themes[i];
                        final selected = i == current;
                        return GestureDetector(
                          onTap: () {
                            themeIndex.value = i;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Theme → ${AppColors.themeNames[i]}',
                                  textAlign: TextAlign.center,
                                ),
                                behavior: SnackBarBehavior.floating,
                                backgroundColor: AppTheme.of(context)
                                    .surfaceColor,
                                duration: const Duration(milliseconds: 800),
                              ),
                            );
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 300),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: t.cardColor,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: selected
                                    ? t.glow
                                    : c.textSecondary.withValues(alpha: 0.15),
                                width: selected ? 2 : 1,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 24,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [t.primary, t.secondary],
                                    ),
                                    boxShadow: [
                                      if (selected)
                                        BoxShadow(
                                          color: t.glow.withValues(alpha: 0.6),
                                          blurRadius: 8,
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  AppColors.themeNames[i],
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: selected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: t.textPrimary,
                                  ),
                                ),
                                if (selected) ...[
                                  const SizedBox(width: 6),
                                  Icon(
                                    Icons.check_rounded,
                                    size: 14,
                                    color: t.glow,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      }),
                    ),
                  ),
                  const SizedBox(height: 26),
                  const _BackgroundSection(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Background রং/design — preset, নিজের রং, pattern।
/// বেছে নিলেই সঙ্গে সঙ্গে পুরো অ্যাপের background বদলে যায়।
class _BackgroundSection extends StatelessWidget {
  const _BackgroundSection();

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return ValueListenableBuilder(
      valueListenable: Hive.box('settings')
          .listenable(keys: const ['bg_preset', 'bg_custom', 'bg_pattern']),
      builder: (context, Box settings, _) {
        final preset = (settings.get('bg_preset', defaultValue: 0) as num)
            .toInt();
        final custom = (settings.get('bg_custom') as num?)?.toInt();
        final pattern = (settings.get('bg_pattern', defaultValue: 1) as num)
            .toInt();

        Widget heading(String text) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.4,
              color: c.textSecondary,
            ),
          ),
        );

        Widget swatch({
          required List<Color> colors,
          required String label,
          required bool selected,
          required VoidCallback onTap,
        }) {
          return GestureDetector(
            onTap: onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              width: 76,
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: selected
                      ? c.glow
                      : c.textSecondary.withValues(alpha: 0.18),
                  width: selected ? 2 : 1,
                ),
              ),
              child: Column(
                children: [
                  Container(
                    height: 40,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: colors,
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: selected
                        ? const Icon(
                            Icons.check_rounded,
                            color: Colors.white,
                            size: 18,
                          )
                        : null,
                  ),
                  const SizedBox(height: 5),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                      color: c.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            heading('BACKGROUND রং'),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                swatch(
                  colors: [c.gradientTop, c.gradientBottom],
                  label: 'থিম অনুযায়ী',
                  selected: preset == BackgroundPresets.themeIndex,
                  onTap: () => settings.put('bg_preset', 0),
                ),
                for (var i = 0; i < BackgroundPresets.presets.length; i++)
                  swatch(
                    colors: [
                      BackgroundPresets.presets[i].top,
                      BackgroundPresets.presets[i].bottom,
                    ],
                    label: BackgroundPresets.presets[i].name,
                    selected: preset == i + 1,
                    onTap: () => settings.put('bg_preset', i + 1),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            heading('নিজের রং'),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final color in BackgroundPresets.customColors)
                  GestureDetector(
                    onTap: () {
                      settings.put('bg_custom', color.toARGB32());
                      settings.put('bg_preset', BackgroundPresets.customIndex);
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color:
                              preset == BackgroundPresets.customIndex &&
                                  custom == color.toARGB32()
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.2),
                          width:
                              preset == BackgroundPresets.customIndex &&
                                  custom == color.toARGB32()
                              ? 3
                              : 1,
                        ),
                      ),
                      child:
                          preset == BackgroundPresets.customIndex &&
                              custom == color.toARGB32()
                          ? const Icon(
                              Icons.check_rounded,
                              color: Colors.white,
                              size: 18,
                            )
                          : null,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            heading('BACKGROUND DESIGN'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < BackgroundPresets.patternNames.length; i++)
                  GestureDetector(
                    onTap: () => settings.put('bg_pattern', i),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: pattern == i
                            ? c.glow.withValues(alpha: 0.22)
                            : Colors.white.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: pattern == i
                              ? c.glow
                              : c.textSecondary.withValues(alpha: 0.2),
                        ),
                      ),
                      child: Text(
                        BackgroundPresets.patternNames[i],
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: pattern == i
                              ? FontWeight.w800
                              : FontWeight.w500,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// Design Pack — Glass / হাতে লেখা খাতা / কালো বিন্দু। Settings-এর
/// একই পছন্দ (একই `DesignSettings.savePack`), যেকোনো জায়গা থেকে
/// বদলালে দুই জায়গাতেই মিলে যায়।
class _DesignPackSection extends StatelessWidget {
  const _DesignPackSection();

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return ValueListenableBuilder(
      valueListenable: Hive.box('settings')
          .listenable(keys: DesignSettings.keys),
      builder: (context, Box<dynamic> box, _) {
        final d = DesignSettings.read(box);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'DESIGN PACK',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.4,
                color: c.textSecondary,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _PackCard(
                    key: const Key('pack-glass'),
                    title: 'Glass',
                    subtitle: 'স্বচ্ছ কার্ড, আলোর ভাব',
                    selected: d.pack == DesignPack.glass,
                    pack: DesignPack.glass,
                    onTap: () => DesignSettings.savePack(box, DesignPack.glass),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _PackCard(
                    key: const Key('pack-notebook'),
                    title: 'হাতে লেখা খাতা',
                    subtitle: 'কাগজ, টানা লাইন, কালি',
                    selected: d.pack == DesignPack.notebook,
                    pack: DesignPack.notebook,
                    paper: d.paper,
                    ink: d.ink,
                    margin: d.margin,
                    onTap: () =>
                        DesignSettings.savePack(box, DesignPack.notebook),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _PackCard(
                    key: const Key('pack-dot'),
                    title: 'কালো বিন্দু',
                    subtitle: 'কালো কার্ড, লাল বিন্দু',
                    selected: d.pack == DesignPack.dot,
                    pack: DesignPack.dot,
                    onTap: () => DesignSettings.savePack(box, DesignPack.dot),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _PackCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool selected;
  final DesignPack pack;
  final Color? paper;
  final Color? ink;
  final Color? margin;
  final VoidCallback onTap;

  const _PackCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.pack,
    required this.onTap,
    this.paper,
    this.ink,
    this.margin,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final notebook = pack == DesignPack.notebook;
    final dot = pack == DesignPack.dot;
    final paperColor = paper ?? const Color(0xFFFDF6E3);
    final inkColor = ink ?? const Color(0xFF3D2C1E);
    final fg = notebook
        ? inkColor
        : dot
        ? const Color(0xFFF2F2F5)
        : c.textPrimary;
    final fgSoft = notebook
        ? inkColor.withValues(alpha: 0.65)
        : dot
        ? const Color(0xFFA9ABB5)
        : c.textSecondary;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        height: 118,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: notebook
              ? paperColor
              : dot
              ? const Color(0xFF202127)
              : c.surfaceColor.withValues(alpha: 0.75),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected
                ? (dot ? const Color(0xFFFF7A6B) : c.glow)
                : c.textSecondary.withValues(alpha: 0.3),
            width: selected ? 2 : 1,
          ),
        ),
        child: Stack(
          children: [
            if (dot)
              const Positioned.fill(
                child: CustomPaint(
                  painter: DotGridPainter(
                    color: Color(0x1AFFFFFF),
                    spacing: 12,
                    radius: 1.2,
                  ),
                ),
              ),
            if (notebook) ...[
              Positioned(
                left: 14,
                top: 0,
                bottom: 0,
                child: Container(
                  width: 1,
                  color: (margin ?? const Color(0xFFDC7878)).withValues(
                    alpha: 0.6,
                  ),
                ),
              ),
              for (var i = 1; i < 4; i++)
                Positioned(
                  left: 0,
                  right: 0,
                  top: i * 26.0,
                  child: Container(
                    height: 1,
                    color: const Color(0xFF7896C8).withValues(alpha: 0.3),
                  ),
                ),
            ],
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (dot)
                      const DotMatrixText(
                        '01',
                        height: 15,
                        accentColor: Color(0xFFFF7A6B),
                        accentFrom: 1,
                      )
                    else
                      Icon(
                        notebook
                            ? Icons.edit_note_rounded
                            : Icons.blur_on_rounded,
                        size: 20,
                        color: notebook ? inkColor : c.glow,
                      ),
                    const Spacer(),
                    if (selected)
                      Icon(
                        Icons.check_circle_rounded,
                        size: 18,
                        color: dot ? const Color(0xFFFF7A6B) : c.glow,
                      ),
                  ],
                ),
                const Spacer(),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: fg,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: fgSoft),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
