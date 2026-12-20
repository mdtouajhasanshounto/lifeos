import 'package:flutter/material.dart';

import '../models/collection_item.dart';
import '../utils/collection_palette.dart';

/// Colour + label for a [CollectionStatus] key.
class CollectionStatusChip extends StatelessWidget {
  const CollectionStatusChip({
    super.key,
    required this.status,
    this.dense = false,
  });

  final String status;
  final bool dense;

  static Color colorFor(String status) {
    switch (status) {
      case CollectionStatus.completed:
        return const Color(0xFF4CAF50);
      case CollectionStatus.inProgress:
        return CollectionPalette.gold;
      case CollectionStatus.paused:
        return CollectionPalette.purple;
      case CollectionStatus.dropped:
        return CollectionPalette.deepRed;
      case CollectionStatus.planned:
      default:
        return Colors.white60;
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = colorFor(status);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 6 : 8,
        vertical: dense ? 2 : 3,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        CollectionStatus.label(status),
        style: TextStyle(
          color: color,
          fontSize: dense ? 9 : 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Thin progress bar with a Bengali label above it.
class CollectionProgressBar extends StatelessWidget {
  const CollectionProgressBar({
    super.key,
    required this.ratio,
    required this.label,
    this.color = CollectionPalette.primary,
    this.showLabel = true,
  });

  final double ratio;
  final String label;
  final Color color;
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final value = ratio.clamp(0, 1).toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showLabel)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.6),
                      fontSize: 10,
                    ),
                  ),
                ),
                Text(
                  '${(value * 100).round()}%',
                  style: TextStyle(
                    color: color,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: LinearProgressIndicator(
            value: value,
            minHeight: 4,
            backgroundColor: Colors.white.withValues(alpha: 0.08),
            color: color,
          ),
        ),
      ],
    );
  }
}
