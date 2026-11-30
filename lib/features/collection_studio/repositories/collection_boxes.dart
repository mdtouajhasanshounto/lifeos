import 'package:hive/hive.dart';

/// Hive box names owned by Collection Studio.
///
/// These are **new** boxes — no existing LifeOS box is opened, renamed or
/// migrated here, so user data in other features is untouched.
class CollectionBoxes {
  CollectionBoxes._();

  static const categories = 'collection_categories';
  static const items = 'collection_items';
  static const templates = 'collection_templates';
  static const meta = 'collection_meta';

  static const all = <String>[categories, items, templates, meta];

  /// Opens every box. Safe to call multiple times (Hive returns the open box).
  static Future<void> openAll() async {
    await Future.wait([
      for (final name in all)
        if (!Hive.isBoxOpen(name)) Hive.openBox<dynamic>(name),
    ]);
  }
}
