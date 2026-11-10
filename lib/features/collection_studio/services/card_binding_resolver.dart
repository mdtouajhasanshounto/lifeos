import 'package:intl/intl.dart';

import '../models/collection_category.dart';
import '../models/collection_item.dart';
import '../models/metadata_keys.dart';

/// Resolves a card layer's `bind` expression against an item.
///
/// Supported bindings:
/// `title`, `subtitle`, `description`, `review`, `notes`, `status`, `tags`,
/// `category`, `cover`, `rating`, `progress`, `progressPercent`, `season`,
/// `episode`, `playtime`, `quote`, `year`, and `meta.<key>` for any category
/// field (built-in or user-defined).
class CardBindingResolver {
  final CollectionItem item;
  final CollectionCategory? category;

  const CardBindingResolver({required this.item, this.category});

  static const _dateFormat = 'd MMM yyyy';

  double? get rating => item.rating;

  double get progressRatio => item.progressRatio;

  String resolve(String? bind, {String fallback = ''}) {
    if (bind == null || bind.trim().isEmpty) return fallback;
    final key = bind.trim();

    switch (key) {
      case 'title':
        return item.title;
      case 'subtitle':
        return item.subtitle ?? '';
      case 'description':
        return item.description ?? '';
      case 'review':
        return item.review ?? '';
      case 'notes':
        return item.notes ?? '';
      case 'status':
        return CollectionStatus.label(item.status);
      case 'tags':
        return item.tags.take(4).join(' • ');
      case 'category':
        return category?.name ?? '';
      case 'rating':
        return item.rating == null ? '—' : item.rating!.toStringAsFixed(1);
      case 'progress':
      case 'progressPercent':
        final label = item.progressLabel(category?.id ?? '');
        if (label != null) return label;
        return '${(item.progressRatio * 100).round()}%';
      case 'season':
        final season = item.metadataNumber(MetadataKeys.currentSeason) ??
            item.metadataNumber(MetadataKeys.seasons);
        return season == null ? '' : 'সিজন ${season.toInt()}';
      case 'episode':
        final episode = item.metadataNumber(MetadataKeys.currentEpisode);
        return episode == null ? '' : 'পর্ব ${episode.toInt()}';
      case 'playtime':
        final minutes = item.metadataNumber(MetadataKeys.playtimeMinutes) ??
            item.loggedMinutes;
        if (minutes <= 0) return '';
        final hours = minutes / 60;
        return hours >= 1
            ? '${hours.toStringAsFixed(hours >= 10 ? 0 : 1)} ঘণ্টা'
            : '${minutes.toInt()} মিনিট';
      case 'quote':
        return item.quotes.isEmpty ? '' : item.quotes.first.text;
      case 'year':
        return _metaText(MetadataKeys.releaseYear);
      default:
        if (key.startsWith('meta.')) {
          return _metaText(key.substring(5));
        }
        return fallback;
    }
  }

  /// `meta.releaseYear` alone renders just the year; composite values such as
  /// director + year are handled by templates adding two separate layers.
  String _metaText(String metaKey) {
    final raw = item.metadata[metaKey];
    if (raw == null) return '';
    if (raw is bool) return raw ? 'হ্যাঁ' : 'না';
    if (raw is List) return raw.take(3).join(', ');
    if (raw is num) {
      if (metaKey == MetadataKeys.releaseYear) return raw.toInt().toString();
      return raw == raw.roundToDouble()
          ? raw.toInt().toString()
          : raw.toStringAsFixed(1);
    }
    final text = raw.toString().trim();
    if (text.isEmpty) return '';
    final asDate = DateTime.tryParse(text);
    if (asDate != null && text.length >= 10 && text.contains('-')) {
      return DateFormat(_dateFormat).format(asDate);
    }
    return text;
  }
}
