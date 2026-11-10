import 'package:flutter/material.dart';

/// String-key → [IconData] registry.
///
/// Categories and card layers store an icon **key**, never a raw codepoint, so
/// Flutter's tree-shaking stays intact and a saved design keeps working after
/// an icon set change.
class CollectionIcons {
  CollectionIcons._();

  static const Map<String, IconData> _icons = <String, IconData>{
    'movie': Icons.movie_rounded,
    'series': Icons.tv_rounded,
    'book': Icons.menu_book_rounded,
    'game': Icons.sports_esports_rounded,
    'anime': Icons.animation_rounded,
    'music': Icons.album_rounded,
    'course': Icons.school_rounded,
    'document': Icons.description_rounded,
    'gadget': Icons.devices_rounded,
    'place': Icons.place_rounded,
    'memory': Icons.auto_awesome_rounded,
    'folder': Icons.folder_special_rounded,
    'star': Icons.star_rounded,
    'favorite': Icons.favorite_rounded,
    'camera': Icons.photo_camera_rounded,
    'art': Icons.palette_rounded,
    'food': Icons.restaurant_rounded,
    'travel': Icons.flight_takeoff_rounded,
    'sport': Icons.sports_basketball_rounded,
    'science': Icons.science_rounded,
    'work': Icons.work_rounded,
    'plant': Icons.local_florist_rounded,
    'pet': Icons.pets_rounded,
    'cars': Icons.directions_car_rounded,
    'comic': Icons.auto_stories_rounded,
    'podcast': Icons.podcasts_rounded,
  };

  static const Map<String, String> _labels = <String, String>{
    'movie': 'সিনেমা',
    'series': 'সিরিজ',
    'book': 'বই',
    'game': 'গেম',
    'anime': 'অ্যানিমে',
    'music': 'সংগীত',
    'course': 'কোর্স',
    'document': 'ডকুমেন্ট',
    'gadget': 'গ্যাজেট',
    'place': 'জায়গা',
    'memory': 'স্মৃতি',
    'folder': 'ফোল্ডার',
    'star': 'স্টার',
    'favorite': 'প্রিয়',
    'camera': 'ক্যামেরা',
    'art': 'শিল্প',
    'food': 'খাবার',
    'travel': 'ভ্রমণ',
    'sport': 'খেলাধুলা',
    'science': 'বিজ্ঞান',
    'work': 'কাজ',
    'plant': 'গাছ',
    'pet': 'পোষা প্রাণী',
    'cars': 'গাড়ি',
    'comic': 'কমিক',
    'podcast': 'পডকাস্ট',
  };

  /// Stable, ordered list for the icon picker.
  static List<String> get keys => _icons.keys.toList(growable: false);

  static IconData of(String? key) =>
      _icons[key] ?? Icons.collections_bookmark_rounded;

  static String label(String key) => _labels[key] ?? 'আইকন';
}
