import 'dart:io';

import 'package:flutter/material.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/slim_glass_card.dart' show CardDecor;

import '../models/collection_category.dart';
import '../models/collection_item.dart';
import '../services/collection_quick_add.dart';
import '../utils/collection_icons.dart';
import 'collection_decor.dart';

/// List view-র চিকন সারি: বাঁয়ে ছোট cover, পাশে নাম/ধরন/অগ্রগতি/রেটিং।
/// Glass ও খাতা pack দুটোতেই, হালকা radius, নকশা ভেতরে clip।
class CollectionItemTile extends StatelessWidget {
  const CollectionItemTile({
    super.key,
    required this.item,
    this.category,
    this.onTap,
    this.onLongPress,
    this.onFavorite,
    this.accent,
    this.order = 0,
  });

  final CollectionItem item;
  final CollectionCategory? category;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onFavorite;
  final Color? accent;
  final int order;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final color = accent ?? category?.color ?? c.primary;
    final percent = CollectionQuickAdd.progressPercentOf(item);
    final path = item.coverImagePath;
    final hasFile = path != null && path.isNotEmpty && File(path).existsSync();

    final tile = ClipRRect(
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
        ),
        child: Stack(
          children: [
            Positioned(
              right: -8,
              top: -12,
              child: CollectionDecor(
                decor: CardDecor.values[order % CardDecor.values.length],
                color: c.notebook ? (c.inkColor ?? color) : color,
                size: 46,
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(9),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 52,
                      height: 62,
                      child: hasFile
                          ? Image.file(
                              File(path),
                              fit: BoxFit.cover,
                              cacheWidth: 240,
                              errorBuilder: (_, _, _) =>
                                  _thumbFallback(c, color),
                            )
                          : _thumbFallback(c, color),
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: c.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            category?.name ?? 'কালেকশন',
                            CollectionStatus.label(item.status),
                            if ((item.subtitle ?? '').isNotEmpty)
                              item.subtitle!,
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: c.textSecondary,
                          ),
                        ),
                        if (percent > 0) ...[
                          const SizedBox(height: 6),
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
                                          : color,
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
                  const SizedBox(width: 6),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (item.rating != null)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.star_rounded,
                              size: 13,
                              color: Color(0xFFFFC400),
                            ),
                            Text(
                              item.rating!.toStringAsFixed(1),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: c.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: onFavorite,
                        icon: Icon(
                          item.favorite
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          size: 18,
                          color: item.favorite
                              ? const Color(0xFFFF5470)
                              : c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: 360 + (order % 8) * 55),
        curve: Curves.easeOutCubic,
        builder: (context, t, child) => Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, 10 * (1 - t)),
            child: child,
          ),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onTap,
            onLongPress: onLongPress,
            child: tile,
          ),
        ),
      ),
    );
  }

  Widget _thumbFallback(AppColors c, Color color) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color.withValues(alpha: 0.5), color.withValues(alpha: 0.16)],
        ),
      ),
      child: Center(
        child: Icon(
          CollectionIcons.of(category?.iconKey ?? 'folder'),
          size: 24,
          color: c.notebook
              ? (c.inkColor ?? color).withValues(alpha: 0.8)
              : Colors.white.withValues(alpha: 0.92),
        ),
      ),
    );
  }
}
