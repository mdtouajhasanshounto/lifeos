import 'dart:io';

import 'package:flutter/material.dart';

import '../models/card_design.dart';
import '../models/collection_category.dart';
import '../models/collection_item.dart';
import '../utils/collection_palette.dart';
import 'card_renderer.dart';
import 'status_chip.dart';

/// Poster-style card used by the grid and shelf layouts.
///
/// Items with a saved [CardDesign] render their real card; items without one
/// fall back to a lightweight poster so the grid never shows an empty box.
class CollectionItemCard extends StatelessWidget {
  const CollectionItemCard({
    super.key,
    required this.item,
    this.category,
    this.onTap,
    this.onLongPress,
    this.showProgress = true,
    this.showStatus = true,
  });

  final CollectionItem item;
  final CollectionCategory? category;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool showProgress;
  final bool showStatus;

  @override
  Widget build(BuildContext context) {
    final accent = category?.color ?? CollectionPalette.primary;
    final progress = item.progressRatio;
    final showBar = showProgress && progress > 0 && progress < 1;

    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: accent.withValues(alpha: 0.18)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _poster(accent),
              // Readability gradient under the text overlays.
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Color(0x00000000),
                        Color(0xCC000000),
                      ],
                      stops: [0, 0.45, 1],
                    ),
                  ),
                ),
              ),
              if (showStatus)
                Positioned(
                  top: 8,
                  left: 8,
                  child: CollectionStatusChip(status: item.status, dense: true),
                ),
              Positioned(
                top: 6,
                right: 6,
                child: _FavoriteDot(favorite: item.favorite),
              ),
              Positioned(
                left: 10,
                right: 10,
                bottom: 8,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        height: 1.2,
                      ),
                    ),
                    if (showBar) ...[
                      const SizedBox(height: 6),
                      CollectionProgressBar(
                        ratio: progress,
                        label: item.progressLabel(category?.id ?? '') ?? '',
                        color: accent,
                        showLabel: false,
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

  Widget _poster(Color accent) {
    final design = item.cardDesign;
    if (design != null) {
      return CardRenderer(design: design, item: item, category: category);
    }
    if (item.hasCover) {
      return Image.file(
        File(item.coverImagePath!),
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _fallbackPoster(accent),
      );
    }
    return _fallbackPoster(accent);
  }

  Widget _fallbackPoster(Color accent) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: 0.42),
            CollectionPalette.surface,
            CollectionPalette.background,
          ],
        ),
      ),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            _initials(item.title),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.35),
              fontSize: 28,
              fontWeight: FontWeight.w900,
              letterSpacing: 2,
            ),
          ),
        ),
      ),
    );
  }

  static String _initials(String title) {
    final words =
        title.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return '—';
    if (words.length == 1) {
      final word = words.first;
      return word.length <= 2 ? word : word.substring(0, 2);
    }
    return '${words.first.substring(0, 1)}${words[1].substring(0, 1)}';
  }
}

class _FavoriteDot extends StatelessWidget {
  const _FavoriteDot({required this.favorite});

  final bool favorite;

  @override
  Widget build(BuildContext context) {
    if (!favorite) return const SizedBox.shrink();
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.45),
        shape: BoxShape.circle,
      ),
      child: const Icon(
        Icons.favorite_rounded,
        size: 14,
        color: CollectionPalette.accent,
      ),
    );
  }
}
