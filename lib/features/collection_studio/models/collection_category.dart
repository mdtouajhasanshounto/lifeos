import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'category_field.dart';

/// A collection category ("সিনেমা", "বই", "গেমস"... or a user-made one).
///
/// Categories are fully data-driven: the item screen, the card editor and the
/// filters all read [fields] instead of hardcoding per-category screens.
class CollectionCategory {
  /// Bumped when the stored shape changes in a way that needs migration.
  static const int schemaVersion = 1;

  final String id;
  String name;

  /// Key into `CollectionIcons` — never a raw codepoint (tree-shaking safe).
  String iconKey;

  /// ARGB value; rendered as the category accent.
  int colorValue;

  /// `true` for the eleven shipped categories (cannot be deleted, only hidden).
  final bool isBuiltin;

  /// Ascending order in the category rail.
  int sortOrder;

  /// Archived categories keep their items but disappear from pickers.
  bool archived;

  List<CategoryField> fields;

  /// Template applied to new items; `null` → registry default for the category.
  String? defaultTemplateId;

  DateTime createdAt;
  DateTime updatedAt;

  CollectionCategory({
    required this.id,
    required this.name,
    required this.iconKey,
    required this.colorValue,
    this.isBuiltin = false,
    this.sortOrder = 0,
    this.archived = false,
    List<CategoryField>? fields,
    this.defaultTemplateId,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : fields = fields ?? <CategoryField>[],
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  Color get color => Color(colorValue);

  /// Fields that can be bound to a card text layer.
  List<CategoryField> get cardFields =>
      fields.where((f) => f.showOnCard).toList(growable: false);

  factory CollectionCategory.fromMap(Map<dynamic, dynamic> map) {
    final rawFields = map['fields'];
    return CollectionCategory(
      id: (map['id'] as String?) ?? '',
      name: (map['name'] as String?) ?? 'শিরোনামহীন',
      iconKey: (map['iconKey'] as String?) ?? 'folder',
      colorValue: (map['colorValue'] as num?)?.toInt() ?? 0xFFFF3B5C,
      isBuiltin: (map['isBuiltin'] as bool?) ?? false,
      sortOrder: (map['sortOrder'] as num?)?.toInt() ?? 0,
      archived: (map['archived'] as bool?) ?? false,
      fields: rawFields is List
          ? rawFields
              .whereType<Map>()
              .map(CategoryField.fromMap)
              .where((f) => f.key.isNotEmpty)
              .toList()
          : <CategoryField>[],
      defaultTemplateId: map['defaultTemplateId'] as String?,
      createdAt: _parseDate(map['createdAt']),
      updatedAt: _parseDate(map['updatedAt']),
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
        'schemaVersion': schemaVersion,
        'id': id,
        'name': name,
        'iconKey': iconKey,
        'colorValue': colorValue,
        'isBuiltin': isBuiltin,
        'sortOrder': sortOrder,
        'archived': archived,
        'fields': fields.map((f) => f.toMap()).toList(growable: false),
        'defaultTemplateId': defaultTemplateId,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  CollectionCategory copyWith({
    String? name,
    String? iconKey,
    int? colorValue,
    int? sortOrder,
    bool? archived,
    List<CategoryField>? fields,
    String? defaultTemplateId,
    DateTime? updatedAt,
  }) =>
      CollectionCategory(
        id: id,
        name: name ?? this.name,
        iconKey: iconKey ?? this.iconKey,
        colorValue: colorValue ?? this.colorValue,
        isBuiltin: isBuiltin,
        sortOrder: sortOrder ?? this.sortOrder,
        archived: archived ?? this.archived,
        fields: fields ?? List<CategoryField>.from(this.fields),
        defaultTemplateId: defaultTemplateId ?? this.defaultTemplateId,
        createdAt: createdAt,
        updatedAt: updatedAt ?? DateTime.now(),
      );

  /// Field lookup by machine key.
  CategoryField? field(String key) {
    for (final f in fields) {
      if (f.key == key) return f;
    }
    return null;
  }

  /// Adds a field, replacing any existing field with the same key so that
  /// re-ordering / renaming never produces duplicates.
  void upsertField(CategoryField field) {
    final index = fields.indexWhere((f) => f.key == field.key);
    if (index >= 0) {
      fields[index] = field;
    } else {
      fields.add(field);
    }
    updatedAt = DateTime.now();
  }

  void removeField(String key) {
    fields.removeWhere((f) => f.key == key);
    updatedAt = DateTime.now();
  }

  /// Next free sort order for a new category.
  static int nextSortOrder(Iterable<CollectionCategory> existing) {
    var maxOrder = -1;
    for (final c in existing) {
      maxOrder = math.max(maxOrder, c.sortOrder);
    }
    return maxOrder + 1;
  }

  static DateTime _parseDate(dynamic raw) {
    if (raw is DateTime) return raw;
    if (raw is String) return DateTime.tryParse(raw) ?? DateTime.now();
    if (raw is num) return DateTime.fromMillisecondsSinceEpoch(raw.toInt());
    return DateTime.now();
  }
}
