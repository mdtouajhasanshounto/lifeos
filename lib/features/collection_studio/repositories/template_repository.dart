import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../models/card_template.dart';
import '../templates/builtin_templates.dart';
import 'collection_boxes.dart';

/// Persistence for reusable [CardTemplate] designs.
class TemplateRepository {
  static const boxName = CollectionBoxes.templates;

  final Box<dynamic> _box;

  TemplateRepository._(this._box);

  static Future<TemplateRepository> open({Box<dynamic>? box}) async {
    final resolved = box ??
        (Hive.isBoxOpen(boxName)
            ? Hive.box<dynamic>(boxName)
            : await Hive.openBox<dynamic>(boxName));
    final repo = TemplateRepository._(resolved);
    await repo.ensureSeeded();
    return repo;
  }

  ValueListenable<Box<dynamic>> get changes => _box.listenable();

  List<CardTemplate> all() {
    final out = <CardTemplate>[];
    for (final raw in _box.values) {
      if (raw is! Map) continue;
      final template = CardTemplate.fromMap(raw);
      if (template.id.isEmpty) continue;
      out.add(template);
    }
    out.sort((a, b) {
      if (a.isBuiltin != b.isBuiltin) return a.isBuiltin ? -1 : 1;
      return a.name.compareTo(b.name);
    });
    return out;
  }

  CardTemplate? byId(String? id) {
    if (id == null || id.isEmpty) return null;
    final raw = _box.get(id);
    if (raw is! Map) return null;
    final template = CardTemplate.fromMap(raw);
    return template.id.isEmpty ? null : template;
  }

  List<CardTemplate> forCategory(String categoryId) => all()
      .where((t) => t.categoryKey == null || t.categoryKey == categoryId)
      .toList(growable: false);

  Future<void> save(CardTemplate template) async {
    template.updatedAt = DateTime.now();
    await _box.put(template.id, template.toMap());
  }

  Future<void> delete(CardTemplate template) async {
    if (template.isBuiltin) return; // built-ins are restorable, not deletable
    await _box.delete(template.id);
  }

  /// Built-in template definitions live in `templates/builtin_templates.dart`.
  /// Seeding is idempotent: an existing record (possibly user-edited) is kept.
  Future<void> ensureSeeded() async {
    final definitions = builtinTemplateDefinitions();
    for (final template in definitions) {
      if (_box.get(template.id) != null) continue;
      await _box.put(template.id, template.toMap());
    }
  }

  /// Restores a built-in template to its shipped design.
  Future<void> resetBuiltin(String id) async {
    for (final template in builtinTemplateDefinitions()) {
      if (template.id == id) {
        await _box.put(template.id, template.toMap());
        return;
      }
    }
  }

  Future<void> clearAll() async {
    await _box.clear();
  }
}
