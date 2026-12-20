import 'dart:io';

import 'package:flutter/material.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/slim_glass_card.dart' show CardDecor;

import '../models/collection_category.dart';
import '../models/collection_item.dart';
import '../services/collection_quick_add.dart';
import '../utils/collection_icons.dart';
import 'card_renderer.dart';
import 'collection_decor.dart';

/// ছবিসহ চিকন custom কার্ড — grid ও continue সারিতে।
///
/// উপরে cover (সংরক্ষিত card design থাকলে সেটাই, নইলে ছবি, না থাকলে
/// category রঙের পটে icon ও ফুলের নকশা), নিচে নাম, ধরন, অগ্রগতি
/// আর রেটিং। Glass ও খাতা pack দুটোতেই মানায়, হালকা radius,
/// প্রবেশে একটার পর একটা ওঠে।
class CollectionItemCard extends StatelessWidget {
  const CollectionItemCard({
    super.key,
    required this.item,
    this.category,
    this.onTap,
    this.onLongPress,
    this.onFavorite,
    this.showProgress = true,
    this.showStatus = true,
    this.order = 0,
  });

  final CollectionItem item;
  final CollectionCategory? category;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onFavorite;
  final bool showProgress;
  final bool showStatus;

  /// প্রবেশ animation-এর ক্রম।
  final int order;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final accent = category?.color ?? c.primary;
    final percent = CollectionQuickAdd.progressPercentOf(item);
    final decor = CardDecor.values[order % CardDecor.values.length];

    final card = ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: c.notebook
              ? c.cardColor
              : Colors.white.withValues(alpha: c.isLight ? 0.5 : 0.06),
          border: Border.all(
            color: c.notebook
                ? (c.inkColor ?? c.textPrimary).withValues(alpha: 0.35)
                : Colors.white.withValues(alpha: c.isLight ? 0.6 : 0.13),
            width: c.notebook ? 1.2 : 1,
          ),
          borderRadius: BorderRadius.circular(10),
          boxShadow: c.notebook
              ? [
                  BoxShadow(
                    color: (c.inkColor ?? Colors.black).withValues(alpha: 0.12),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: _cover(c, accent, decor)),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      height: 1.25,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Icon(
                        CollectionIcons.of(category?.iconKey ?? 'folder'),
                        size: 12,
                        color: accent,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          [
                            category?.name ?? 'কালেকশন',
                            if (showStatus) CollectionStatus.label(item.status),
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: c.textSecondary,
                          ),
                        ),
                      ),
                      if (item.rating != null) ...[
                        const Icon(
                          Icons.star_rounded,
                          size: 12,
                          color: Color(0xFFFFC400),
                        ),
                        Text(
                          item.rating!.toStringAsFixed(1),
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: c.textPrimary,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (showProgress && percent > 0) ...[
                    const SizedBox(height: 7),
                    Row(
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: percent / 100,
                              minHeight: 5,
                              backgroundColor: c.textSecondary.withValues(
                                alpha: 0.18,
                              ),
                              valueColor: AlwaysStoppedAnimation(
                                percent >= 100
                                    ? const Color(0xFF4CAF50)
                                    : accent,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '$percent%',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );

    final tappable = Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        onLongPress: onLongPress,
        child: card,
      ),
    );

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 380 + (order % 8) * 60),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 12 * (1 - t)),
          child: c.notebook
              ? Transform.rotate(
                  angle: (order.isEven ? -0.005 : 0.005) * t,
                  child: child,
                )
              : child,
        ),
      ),
      child: tappable,
    );
  }

  Widget _cover(AppColors c, Color accent, CardDecor decor) {
    final design = item.cardDesign;
    final path = item.coverImagePath;
    final hasFile = path != null && path.isNotEmpty && File(path).existsSync();
    return Stack(
      fit: StackFit.expand,
      children: [
        if (design != null)
          CardRenderer(design: design, item: item, category: category)
        else if (hasFile)
          Image.file(
            File(path),
            fit: BoxFit.cover,
            cacheWidth: 480,
            errorBuilder: (_, _, _) => _fallback(c, accent),
          )
        else
          _fallback(c, accent),
        // ফুল/প্রজাপতি নকশা — কার্ডের ভেতরে clip, আস্তে দোলে।
        Positioned(
          right: -8,
          top: -10,
          child: CollectionDecor(
            decor: decor,
            color: c.notebook ? (c.inkColor ?? accent) : Colors.white,
          ),
        ),
        if (item.favorite || onFavorite != null)
          Positioned(
            left: 4,
            top: 4,
            child: Material(
              color: Colors.black.withValues(alpha: 0.28),
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: onFavorite,
                child: Padding(
                  padding: const EdgeInsets.all(5),
                  child: Icon(
                    item.favorite
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    size: 15,
                    color: item.favorite
                        ? const Color(0xFFFF5470)
                        : Colors.white,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _fallback(AppColors c, Color accent) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: c.notebook
              ? [accent.withValues(alpha: 0.28), accent.withValues(alpha: 0.12)]
              : [accent.withValues(alpha: 0.5), accent.withValues(alpha: 0.16)],
        ),
      ),
      child: Center(
        child: Icon(
          CollectionIcons.of(category?.iconKey ?? 'folder'),
          size: 38,
          color: c.notebook
              ? (c.inkColor ?? accent).withValues(alpha: 0.75)
              : Colors.white.withValues(alpha: 0.9),
        ),
      ),
    );
  }
}
