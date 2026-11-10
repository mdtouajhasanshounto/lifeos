import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models/card_template.dart';
import '../models/collection_category.dart';
import '../models/collection_item.dart';
import '../providers/collection_store.dart';
import 'collection_image_store.dart';

/// Result of a merge-style import.
class CollectionImportResult {
  const CollectionImportResult({
    this.categories = 0,
    this.items = 0,
    this.templates = 0,
    this.skipped = 0,
    this.error,
  });

  final int categories;
  final int items;
  final int templates;
  final int skipped;
  final String? error;

  bool get ok => error == null;
  int get total => categories + items + templates;
}

/// Portable JSON backup for Collection Studio.
///
/// Scope is intentionally the feature's own data (categories, items, templates,
/// designs). Cloud sync / encrypted archives belong to the app-wide systems
/// that this feature reuses rather than reimplements.
///
/// Image **paths** are exported, not bytes: covers stay in app storage, so a
/// restore on the same install keeps images and a restore elsewhere simply
/// shows the graceful "missing image" placeholder.
class CollectionBackupService {
  CollectionBackupService._();

  static const int formatVersion = 1;
  static const String formatTag = 'lifeos_collection_backup';

  static Map<String, dynamic> buildPayload(CollectionStore store) {
    return <String, dynamic>{
      'format': formatTag,
      'formatVersion': formatVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'categories': store.allCategories.map((c) => c.toMap()).toList(),
      'items': store.allItems.map((i) => i.toMap()).toList(),
      'templates': store.allTemplates
          .where((t) => !t.isBuiltin)
          .map((t) => t.toMap())
          .toList(),
    };
  }

  static String exportAsJson(CollectionStore store) =>
      const JsonEncoder.withIndent('  ').convert(buildPayload(store));

  /// Writes a timestamped `.json` backup under `collection_studio/exports/`.
  static Future<File?> exportToFile(CollectionStore store) async {
    try {
      final dir = await CollectionImageStore.exportsDirectory();
      final stamp = DateTime.now()
          .toIso8601String()
          .replaceAll(RegExp(r'[:.]'), '-')
          .substring(0, 19);
      final file = File(
        '${dir.path}${Platform.pathSeparator}collection_backup_$stamp.json',
      );
      await file.writeAsString(exportAsJson(store), flush: true);
      return file;
    } catch (_) {
      return null;
    }
  }

  /// Restores a JSON payload built by [buildPayload].
  ///
  /// Existing records are never deleted. With `overwrite == false` (default)
  /// an id that already exists is skipped; with `overwrite == true` the incoming
  /// record wins. Invalid rows are counted as skipped instead of aborting the
  /// whole import.
  static Future<CollectionImportResult> importJson(
    String raw,
    CollectionStore store, {
    bool overwrite = false,
  }) async {
    Map<String, dynamic>? root;
    try {
      final decoded = jsonDecode(raw);
      root = decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return const CollectionImportResult(error: 'ফাইলটি বৈধ JSON নয়');
    }
    if (root == null || root['format'] != formatTag) {
      return const CollectionImportResult(
        error: 'এটি Collection Studio ব্যাকআপ ফাইল নয়',
      );
    }

    var categories = 0;
    var items = 0;
    var templates = 0;
    var skipped = 0;

    final existingCategories = store.allCategories.map((c) => c.id).toSet();
    final existingItems = store.allItems.map((i) => i.id).toSet();
    final existingTemplates = store.allTemplates.map((t) => t.id).toSet();

    for (final entry in _list(root['categories'])) {
      final category = CollectionCategory.fromMap(entry);
      if (category.id.isEmpty) {
        skipped++;
        continue;
      }
      if (existingCategories.contains(category.id) && !overwrite) {
        skipped++;
        continue;
      }
      await store.categories.save(category);
      categories++;
    }

    for (final entry in _list(root['items'])) {
      final item = CollectionItem.fromMap(entry);
      if (item.id.isEmpty || item.categoryId.isEmpty) {
        skipped++;
        continue;
      }
      if (existingItems.contains(item.id) && !overwrite) {
        skipped++;
        continue;
      }
      await store.items.save(item);
      items++;
    }

    for (final entry in _list(root['templates'])) {
      final template = CardTemplate.fromMap(entry);
      if (template.id.isEmpty || template.isBuiltin) {
        skipped++;
        continue;
      }
      if (existingTemplates.contains(template.id) && !overwrite) {
        skipped++;
        continue;
      }
      await store.templates.save(template);
      templates++;
    }

    await store.refresh();
    return CollectionImportResult(
      categories: categories,
      items: items,
      templates: templates,
      skipped: skipped,
    );
  }

  static Iterable<Map> _list(dynamic raw) =>
      raw is List ? raw.whereType<Map>() : const <Map>[];

  /// Convenience for the app's documents folder (used by tests/tools).
  static Future<String> exportDirectoryPath() async {
    final dir = await getApplicationDocumentsDirectory();
    return '${dir.path}${Platform.pathSeparator}collection_studio'
        '${Platform.pathSeparator}exports';
  }
}
