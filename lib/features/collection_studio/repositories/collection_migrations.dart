import 'package:hive/hive.dart';

import '../models/collection_category.dart';
import '../models/collection_item.dart';
import 'collection_boxes.dart';

/// Schema versioning for Collection Studio.
///
/// Every stored record also carries its own `schemaVersion`, so a single
/// malformed row can be repaired without touching the rest of the box. This
/// class owns the box-level version and the step-wise upgrade chain.
class CollectionSchema {
  CollectionSchema._();

  /// Current on-disk shape of allCollection Studio boxes.
  static const int currentVersion = 1;

  static const String versionKey = 'schema_version';

  static Box<dynamic> get _meta => Hive.box<dynamic>(CollectionBoxes.meta);

  /// Runs every pending step, then returns the resulting version.
  static Future<int> migrate() async {
    final raw = _meta.get(versionKey);
    var version = raw is int ? raw : 0;

    if (version > currentVersion) {
      // A newer build wrote this box. Never downgrade or rewrite data — just
      // let the current build read what it understands.
      return version;
    }

    while (version < currentVersion) {
      switch (version) {
        case 0:
          // v0 → v1: boxes are Map-based from day one. Nothing to transform;
          // this step exists so future migrations have an anchor.
          version = 1;
        default:
          version = currentVersion;
      }
      await _meta.put(versionKey, version);
    }

    return version;
  }

  static int get storedVersion {
    final raw = _meta.get(versionKey);
    return raw is int ? raw : 0;
  }

  /// Re-writes every record through its model so unknown/legacy keys are
  /// dropped and missing keys are filled with defaults. Used after migrations
  /// and by the "repair library" action.
  static Future<int> repair() async {
    var repaired = 0;

    final categories = Hive.box<dynamic>(CollectionBoxes.categories);
    for (final key in categories.keys.toList(growable: false)) {
      if ('$key'.startsWith('__')) continue;
      final raw = categories.get(key);
      if (raw is! Map) {
        await categories.delete(key);
        repaired++;
        continue;
      }
      final category = CollectionCategory.fromMap(raw);
      if (category.id.isEmpty) {
        await categories.delete(key);
        repaired++;
        continue;
      }
      await categories.put(category.id, category.toMap());
      repaired++;
    }

    final items = Hive.box<dynamic>(CollectionBoxes.items);
    for (final key in items.keys.toList(growable: false)) {
      final raw = items.get(key);
      if (raw is! Map) {
        await items.delete(key);
        repaired++;
        continue;
      }
      final item = CollectionItem.fromMap(raw);
      if (item.id.isEmpty || item.categoryId.isEmpty) {
        await items.delete(key);
        repaired++;
        continue;
      }
      await items.put(item.id, item.toMap());
      repaired++;
    }

    return repaired;
  }

  /// Wipes only Collection Studio boxes. Never touches other LifeOS features.
  static Future<void> reset() async {
    for (final name in CollectionBoxes.all) {
      if (Hive.isBoxOpen(name)) {
        await Hive.box<dynamic>(name).clear();
      }
    }
  }
}
