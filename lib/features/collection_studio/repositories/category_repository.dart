import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../models/collection_category.dart';
import '../utils/builtin_categories.dart';
import 'collection_boxes.dart';

/// Persistence for [CollectionCategory] records.
///
/// Storage shape: `box[id] = category.toMap()`. The box is Map-based (no Hive
/// TypeAdapter) so adding a field never needs a `build_runner` run and a
/// half-written record can always be read back.
class CategoryRepository {
  static const boxName = CollectionBoxes.categories;

  final Box<dynamic> _box;

  CategoryRepository._(this._box);

  static Future<CategoryRepository> open({Box<dynamic>? box}) async {
    final resolved = box ??
        (Hive.isBoxOpen(boxName)
            ? Hive.box<dynamic>(boxName)
            : await Hive.openBox<dynamic>(boxName));
    final repo = CategoryRepository._(resolved);
    await repo.ensureSeeded();
    return repo;
  }

  ValueListenable<Box<dynamic>> get changes => _box.listenable();

  int get length => _box.length;

  List<CollectionCategory> all({
    bool includeArchived = true,
    bool sorted = true,
  }) {
    final out = <CollectionCategory>[];
    for (final raw in _box.values) {
      if (raw is! Map) continue;
      final category = CollectionCategory.fromMap(raw);
      if (category.id.isEmpty) continue;
      if (!includeArchived && category.archived) continue;
      out.add(category);
    }
    if (sorted) {
      out.sort((a, b) {
        final byOrder = a.sortOrder.compareTo(b.sortOrder);
        if (byOrder != 0) return byOrder;
        return a.name.compareTo(b.name);
      });
    }
    return out;
  }

  CollectionCategory? byId(String id) {
    final raw = _box.get(id);
    if (raw is! Map) return null;
    final category = CollectionCategory.fromMap(raw);
    return category.id.isEmpty ? null : category;
  }

  CollectionCategory? byName(String name) {
    for (final c in all()) {
      if (c.name == name) return c;
    }
    return null;
  }

  Future<void> save(CollectionCategory category) async {
    category.updatedAt = DateTime.now();
    await _box.put(category.id, category.toMap());
  }

  /// Built-in categories are archived instead of deleted so existing items
  /// never become orphaned. Truly empty custom categories are removed.
  Future<void> deleteOrArchive(CollectionCategory category) async {
    if (category.isBuiltin) {
      await archive(category.id, true);
    } else {
      await _box.delete(category.id);
    }
  }

  Future<void> archive(String id, bool archived) async {
    final category = byId(id);
    if (category == null) return;
    category.archived = archived;
    await save(category);
  }

  /// Persists a new order from a drag-reorder UI.
  Future<void> reorder(List<String> orderedIds) async {
    for (var i = 0; i < orderedIds.length; i++) {
      final raw = _box.get(orderedIds[i]);
      if (raw is! Map) continue;
      final category = CollectionCategory.fromMap(raw);
      category.sortOrder = i;
      await _box.put(category.id, category.toMap());
    }
  }

  /// Seeds the eleven built-in categories exactly once.
  ///
  /// Uses an explicit flag instead of "box is empty" so a user who archives
  /// everything does not get duplicates on the next launch.
  Future<void> ensureSeeded() async {
    if (_box.get('__seeded__') == true) return;

    final existingIds = <String>{};
    for (final raw in _box.values) {
      if (raw is Map && raw['id'] is String) {
        existingIds.add(raw['id'] as String);
      }
    }

    for (final category in BuiltinCategories.build()) {
      if (existingIds.contains(category.id)) continue;
      await _box.put(category.id, category.toMap());
    }
    await _box.put('__seeded__', true);
  }

  Future<void> clearAll() async {
    await _box.clear();
  }

  /// Creates and stores a custom category with an empty field list.
  Future<CollectionCategory> createCustom({
    required String id,
    required String name,
    String iconKey = 'folder',
    int colorValue = 0xFFFF3B5C,
  }) async {
    final category = CollectionCategory(
      id: id,
      name: name,
      iconKey: iconKey,
      colorValue: colorValue,
      sortOrder: CollectionCategory.nextSortOrder(all()),
    );
    await save(category);
    return category;
  }
}
