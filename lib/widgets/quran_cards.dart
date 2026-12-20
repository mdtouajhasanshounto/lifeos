import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/quran_studio_service.dart';
import 'package:lifeos/theme/app_theme.dart';

/// হীরার আকৃতির ঘরে নম্বর (সূরা/আয়াত)।
class DiamondNumber extends StatelessWidget {
  final int number;
  final Color color;
  final double size;
  const DiamondNumber({
    super.key,
    required this.number,
    required this.color,
    this.size = 36,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Transform.rotate(
            angle: math.pi / 4,
            child: Container(
              width: size * 0.72,
              height: size * 0.72,
              decoration: BoxDecoration(
                border: Border.all(color: color.withValues(alpha: 0.65), width: 1.4),
                borderRadius: BorderRadius.circular(7),
                color: color.withValues(alpha: 0.08),
              ),
            ),
          ),
          Text(
            QuranStudio.bnNum(number),
            style: TextStyle(
              fontSize: size * 0.34,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// কার্ডের ভেতরে হালকা ফুল/প্রজাপতি নকশা — clip করা, বাইরে বেরোয় না।
class CardDecorLayer extends StatelessWidget {
  final String glyph;
  final Color color;
  const CardDecorLayer({super.key, this.glyph = '🌸', required this.color});

  @override
  Widget build(BuildContext context) {
    return Positioned(
      right: 2,
      top: -8,
      child: IgnorePointer(
        child: Opacity(
          opacity: 0.10,
          child: Text(glyph, style: const TextStyle(fontSize: 34)),
        ),
      ),
    );
  }
}

/// চিকন custom কার্ড — glass ও খাতা pack দুটোতেই মানায়, হালকা radius।
class QuranCard extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final String decor;
  final Color? borderColor;
  final EdgeInsets padding;
  const QuranCard({
    super.key,
    required this.child,
    this.onTap,
    this.decor = '🌸',
    this.borderColor,
    this.padding = const EdgeInsets.all(12),
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final card = ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: c.notebook ? c.cardColor : c.cardColor.withValues(alpha: 0.55),
          border: Border.all(
            color: borderColor ??
                (c.notebook
                    ? (c.inkColor ?? c.textSecondary).withValues(alpha: 0.35)
                    : c.textSecondary.withValues(alpha: 0.18)),
          ),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Stack(
          children: [
            CardDecorLayer(glyph: decor, color: c.glow),
            Padding(padding: padding, child: child),
          ],
        ),
      ),
    );
    if (onTap == null) return card;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: card,
      ),
    );
  }
}

/// আয়াতের ছবি কার্ড (share/save-এর জন্য render হয়)।
/// [ratio] 1 = বর্গ, 9/16 = Shorts, 16/9 = thumbnail।
class AyahImageCard extends StatelessWidget {
  final String arabic;
  final String meaning;
  final String reference;
  final String channel;
  final Color bgA;
  final Color bgB;
  final double ratio;
  final String? bigTitle;
  const AyahImageCard({
    super.key,
    required this.arabic,
    required this.meaning,
    required this.reference,
    this.channel = '',
    required this.bgA,
    required this.bgB,
    this.ratio = 1,
    this.bigTitle,
  });

  @override
  Widget build(BuildContext context) {
    final font = DeenStore.arabicFont;
    return AspectRatio(
      aspectRatio: ratio,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [bgA, bgB],
            ),
          ),
          child: Stack(
            children: [
              const Positioned(
                right: -14,
                top: -18,
                child: Opacity(
                  opacity: 0.13,
                  child: Text('🌸', style: TextStyle(fontSize: 110)),
                ),
              ),
              const Positioned(
                left: -10,
                bottom: -14,
                child: Opacity(
                  opacity: 0.10,
                  child: Text('🦋', style: TextStyle(fontSize: 84)),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text(
                      '❀ ✿ ❀',
                      style: TextStyle(
                        color: Color(0xFFFFD782),
                        fontSize: 15,
                        letterSpacing: 5,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (bigTitle != null && bigTitle!.isNotEmpty) ...[
                      Text(
                        bigTitle!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 30,
                          fontWeight: FontWeight.w900,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    Text(
                      arabic,
                      textDirection: TextDirection.rtl,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: font,
                        color: Colors.white,
                        fontSize: ratio < 1 ? 27 : 24,
                        height: 1.9,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      meaning,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Color(0xE6FFFFFF),
                        fontSize: 15,
                        height: 1.65,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFD782),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        reference,
                        style: const TextStyle(
                          color: Color(0xFF223311),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (channel.trim().isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        channel.trim(),
                        style: const TextStyle(
                          color: Color(0xCCFFFFFF),
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// RepaintBoundary থেকে PNG bytes বের করা (ছবি save/share)।
Future<List<int>?> capturePng(GlobalKey boundaryKey, {double pixelRatio = 3}) async {
  final ctx = boundaryKey.currentContext;
  if (ctx == null) return null;
  final boundary = ctx.findRenderObject() as RenderRepaintBoundary?;
  if (boundary == null) return null;
  final image = await boundary.toImage(pixelRatio: pixelRatio);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data?.buffer.asUint8List();
}
