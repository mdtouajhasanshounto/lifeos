import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:uuid/uuid.dart';

import '../models/collection_item.dart';
import 'collection_boxes.dart';

/// Sort orders offered by the dashboard.
enum ItemSort {
  updatedDesc,
  createdDesc,
  titleAsc,
  ratingDesc,
  progressDesc;

  static String label(ItemSort sort) {
    switch (sort) {
      case ItemSort.updatedDesc:
        return 'সাম্প্রতিক পরিবর্তন';
      case ItemSort.createdDesc:
        return 'সর্বশেষ যোগ করা';
      case ItemSort.titleAsc:
        return 'নাম (ক→হ)';
      case ItemSort.ratingDesc:
        return 'রেটিং';
      case ItemSort.progressDesc:
        return 'অগ্রগতি';
    }
  }
}

/// Filter + sort description used by the dashboard and search sheet.
class CollectionQuery {
  final String? categoryId;
  final String search;
  final Set<String> statuses;
  final bool favoritesOnly;
  final String? tag;
  final ItemSort sort;

  const CollectionQuery({
    this.categoryId,
    this.search = '',
    this.statuses = const <String>{},
    this.favoritesOnly = false,
    this.tag,
    this.sort = ItemSort.updatedDesc,
  });

  CollectionQuery copyWith({
    String? categoryId,
    bool clearCategory = false,
    String? search,
    Set<String>? statuses,
    bool? favoritesOnly,
    String? tag,
    bool clearTag = false,
    ItemSort? sort,
  }) =>
      CollectionQuery(
        categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
        search: search ?? this.search,
        statuses: statuses ?? this.statuses,
        favoritesOnly: favoritesOnly ?? this.favoritesOnly,
        tag: clearTag ? null : (tag ?? this.tag),
        sort: sort ?? this.sort,
      );

  bool get isActive =>
      (categoryId != null && categoryId!.isNotEmpty) ||
      search.trim().isNotEmpty ||
      statuses.isNotEmpty ||
      favoritesOnly ||
      (tag != null && tag!.isNotEmpty);
}

/// Persistence and querying for [CollectionItem] records.
class ItemRepository {
  static const boxName = CollectionBoxes.items;

  final Box<dynamic> _box;

  ItemRepository._(this._box);

  static Future<ItemRepository> open({Box<dynamic>? box}) async {
    final resolved = box ??
        (Hive.isBoxOpen(boxName)
            ? Hive.box<dynamic>(boxName)
            : await Hive.openBox<dynamic>(boxName));
    return ItemRepository._(resolved);
  }

  ValueListenable<Box<dynamic>> get changes => _box.listenable();

  int get length => _box.length;

  // ---------------------------------------------------------------------------
  // Reads
  // ---------------------------------------------------------------------------

  List<CollectionItem> all() {
    final out = <CollectionItem>[];
    for (final raw in _box.values) {
      if (raw is! Map) continue;
      final item = CollectionItem.fromMap(raw);
      if (item.id.isEmpty) continue;
      out.add(item);
    }
    return out;
  }

  CollectionItem? byId(String id) {
    final raw = _box.get(id);
    if (raw is! Map) return null;
    final item = CollectionItem.fromMap(raw);
    return item.id.isEmpty ? null : item;
  }

  List<CollectionItem> byCategory(String categoryId) =>
      all().where((i) => i.categoryId == categoryId).toList(growable: false);

  List<CollectionItem> favorites() =>
      all().where((i) => i.favorite).toList(growable: false);

  List<CollectionItem> recentlyAdded({int limit = 8}) {
    final items = all()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return items.take(limit).toList(growable: false);
  }

  /// Filtered + sorted result used by the dashboard.
  List<CollectionItem> query(CollectionQuery query) {
    final needle = query.search.trim().toLowerCase();
    var items = all();

    if (query.categoryId != null && query.categoryId!.isNotEmpty) {
      items = items.where((i) => i.categoryId == query.categoryId).toList();
    }
    if (query.favoritesOnly) {
      items = items.where((i) => i.favorite).toList();
    }
    if (query.statuses.isNotEmpty) {
      items = items.where((i) => query.statuses.contains(i.status)).toList();
    }
    if (query.tag != null && query.tag!.isNotEmpty) {
      items = items.where((i) => i.tags.contains(query.tag)).toList();
    }
    if (needle.isNotEmpty) {
      items = items.where((i) => _matches(i, needle)).toList();
    }

    switch (query.sort) {
      case ItemSort.updatedDesc:
        items.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      case ItemSort.createdDesc:
        items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      case ItemSort.titleAsc:
        items.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      case ItemSort.ratingDesc:
        items.sort((a, b) => (b.rating ?? -1).compareTo(a.rating ?? -1));
      case ItemSort.progressDesc:
        items.sort((a, b) => b.progressRatio.compareTo(a.progressRatio));
    }
    return items;
  }

  bool _matches(CollectionItem item, String needle) {
    if (item.title.toLowerCase().contains(needle)) return true;
    if ((item.subtitle ?? '').toLowerCase().contains(needle)) return true;
    if ((item.description ?? '').toLowerCase().contains(needle)) return true;
    if ((item.review ?? '').toLowerCase().contains(needle)) return true;
    for (final tag in item.tags) {
      if (tag.toLowerCase().contains(needle)) return true;
    }
    for (final value in item.metadata.values) {
      if (value is List) {
        for (final entry in value) {
          if ('$entry'.toLowerCase().contains(needle)) return true;
        }
      } else if ('$value'.toLowerCase().contains(needle)) {
        return true;
      }
    }
    return false;
  }

  /// Every tag currently in use, newest categories first.
  List<String> allTags() {
    final counts = <String, int>{};
    for (final item in all()) {
      for (final tag in item.tags) {
        counts[tag] = (counts[tag] ?? 0) + 1;
      }
    }
    final tags = counts.keys.toList()
      ..sort((a, b) {
        final byCount = (counts[b] ?? 0).compareTo(counts[a] ?? 0);
        return byCount != 0 ? byCount : a.compareTo(b);
      });
    return tags;
  }

  // ---------------------------------------------------------------------------
  // Writes
  // ---------------------------------------------------------------------------

  Future<void> save(CollectionItem item) async {
    item.touch();
    await _box.put(item.id, item.toMap());
  }

  Future<void> putMap(String id, Map<String, dynamic> map) async {
    await _box.put(id, map);
  }

  Future<void> delete(String id) async {
    await _box.delete(id);
  }

  /// Removes every item of a deleted custom category.
  Future<void> deleteByCategory(String categoryId) async {
    final ids = byCategory(categoryId).map((i) => i.id).toList(growable: false);
    for (final id in ids) {
      await _box.delete(id);
    }
  }

  Future<CollectionItem> create({
    required String categoryId,
    required String title,
    String? subtitle,
    String? description,
    String? coverImagePath,
    String status = CollectionStatus.planned,
    List<String> tags = const <String>[],
    Map<String, dynamic> metadata = const <String, dynamic>{},
    String? cardTemplateId,
  }) async {
    final now = DateTime.now();
    final item = CollectionItem(
      id: const Uuid().v4(),
      categoryId: categoryId,
      title: title,
      subtitle: subtitle,
      description: description,
      coverImagePath: coverImagePath,
      status: status,
      tags: List<String>.from(tags),
      metadata: Map<String, dynamic>.from(metadata),
      cardTemplateId: cardTemplateId,
      startDate: status == CollectionStatus.inProgress ? now : null,
    );
    await save(item);
    return item;
  }

  Future<CollectionItem?> duplicate(String id) async {
    final source = byId(id);
    if (source == null) return null;
    final clone = source.duplicate(newId: const Uuid().v4());
    await save(clone);
    return clone;
  }

  Future<void> setFavorite(String id, bool favorite) async {
    final item = byId(id);
    if (item == null) return;
    item.favorite = favorite;
    await save(item);
  }

  Future<void> clearAll() async {
    await _box.clear();
  }
}
