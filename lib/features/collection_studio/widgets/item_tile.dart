import 'dart:io';

import 'package:flutter/material.dart';

import '../models/collection_category.dart';
import '../models/collection_item.dart';
import '../utils/collection_palette.dart';
import 'card_renderer.dart';
import 'status_chip.dart';

/// Compact list row alternative to [CollectionItemCard].
class CollectionItemTile extends StatelessWidget {
  const CollectionItemTile({
    super.key,
    required this.item,
    this.category,
    this.onTap,
    this.onLongPress,
    this.accent,
  });

  final CollectionItem item;
  final CollectionCategory? category;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final color = accent ?? category?.color ?? CollectionPalette.primary;
    final design = item.cardDesign;
    final progress = item.progressRatio;
    final progressLabel = item.progressLabel(category?.id ?? '') ?? '';

    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: CollectionPalette.surface.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: CollectionPalette.border),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 52,
                height: 68,
                child: design != null
                    ? CardRenderer(
                        design: design,
                        item: item,
                        category: category,
                      )
                    : _thumb(color),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (item.favorite)
                        const Icon(
                          Icons.favorite_rounded,
                          size: 13,
                          color: CollectionPalette.accent,
                        ),
                    ],
                  ),
                  if ((item.subtitle ?? '').isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      item.subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.5),
                        fontSize: 11,
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      CollectionStatusChip(status: item.status, dense: true),
                      const SizedBox(width: 6),
                      if (item.rating != null) ...[
                        const Icon(
                          Icons.star_rounded,
                          size: 12,
                          color: CollectionPalette.gold,
                        ),
                        Text(
                          item.rating!.toStringAsFixed(1),
                          style: const TextStyle(
                            color: CollectionPalette.gold,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                      const Spacer(),
                      if (progress > 0)
                        SizedBox(
                          width: 70,
                          child: CollectionProgressBar(
                            ratio: progress,
                            label: progressLabel,
                            color: color,
                            showLabel: false,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: Colors.white.withValues(alpha: 0.25),
            ),
          ],
        ),
      ),
    );
  }

  Widget _thumb(Color color) {
    if (item.hasCover) {
      return Image.file(
        File(item.coverImagePath!),
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _placeholder(color),
      );
    }
    return _placeholder(color);
  }

  Widget _placeholder(Color color) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            color.withValues(alpha: 0.35),
            CollectionPalette.background,
          ],
        ),
      ),
      child: Icon(
        Icons.auto_awesome_rounded,
        color: Colors.white.withValues(alpha: 0.3),
        size: 20,
      ),
    );
  }
}
