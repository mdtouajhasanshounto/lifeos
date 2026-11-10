import 'card_design.dart';

/// A reusable card design (built-in family or user-saved template).
///
/// Templates are stored separately from items so that "apply this template to
/// 12 books" only stores a reference plus a copy of the design at apply time —
/// later edits to the template do not silently rewrite user cards.
class CardTemplate {
  static const int schemaVersion = 1;

  final String id;
  String name;

  /// `movie | book | game | series | anime | music | custom | ...`
  /// `null` means "fits any category".
  final String? categoryKey;

  /// Stable key for shipped templates (`cinematic_movie`, `editorial_book`...).
  final String? builtinKey;

  final bool isBuiltin;

  /// Short Bengali description shown in the template picker.
  final String description;

  CardDesign design;

  DateTime updatedAt;

  CardTemplate({
    required this.id,
    required this.name,
    this.categoryKey,
    this.builtinKey,
    this.isBuiltin = false,
    this.description = '',
    required this.design,
    DateTime? updatedAt,
  }) : updatedAt = updatedAt ?? DateTime.now();

  factory CardTemplate.fromMap(Map<dynamic, dynamic> map) {
    final rawDesign = map['design'];
    return CardTemplate(
      id: (map['id'] as String?) ?? 'template',
      name: (map['name'] as String?) ?? 'টেমপ্লেট',
      categoryKey: map['categoryKey'] as String?,
      builtinKey: map['builtinKey'] as String?,
      isBuiltin: (map['isBuiltin'] as bool?) ?? false,
      description: (map['description'] as String?) ?? '',
      design: rawDesign is Map
          ? CardDesign.fromMap(rawDesign)
          : CardDesign(id: 'design', name: 'কার্ড'),
      updatedAt: _date(map['updatedAt']),
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
        'schemaVersion': schemaVersion,
        'id': id,
        'name': name,
        'categoryKey': categoryKey,
        'builtinKey': builtinKey,
        'isBuiltin': isBuiltin,
        'description': description,
        'design': design.toMap(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  CardTemplate copyWith({
    String? name,
    String? categoryKey,
    bool clearCategory = false,
    String? description,
    CardDesign? design,
    DateTime? updatedAt,
  }) =>
      CardTemplate(
        id: id,
        name: name ?? this.name,
        categoryKey: clearCategory ? null : (categoryKey ?? this.categoryKey),
        builtinKey: builtinKey,
        isBuiltin: isBuiltin,
        description: description ?? this.description,
        design: design ?? this.design,
        updatedAt: updatedAt ?? DateTime.now(),
      );

  /// A detached design instance (fresh id) for applying to an item.
  CardDesign instantiateDesign() => design.detached();

  static DateTime _date(dynamic raw) {
    if (raw is DateTime) return raw;
    if (raw is String) return DateTime.tryParse(raw) ?? DateTime.now();
    if (raw is num) return DateTime.fromMillisecondsSinceEpoch(raw.toInt());
    return DateTime.now();
  }
}
