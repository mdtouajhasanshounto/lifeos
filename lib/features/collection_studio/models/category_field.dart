/// Collection Studio — category-specific field definitions.
///
/// A [CollectionCategory] owns an ordered list of [CategoryField]s. Built-in
/// categories ship a curated set (director, runtime, seasons...); custom
/// categories let the user define their own fields without touching code.
///
/// Values live inside `CollectionItem.metadata` keyed by [CategoryField.key],
/// so the universal item model never needs a table per category.
library;

/// Supported value shapes for a user-defined category field.
enum CategoryFieldType {
  text,
  longText,
  number,
  integer,
  date,
  boolean,
  rating,
  choice,
  tags;

  static CategoryFieldType parse(String? raw) {
    for (final t in CategoryFieldType.values) {
      if (t.name == raw) return t;
    }
    return CategoryFieldType.text;
  }

  /// True when the value is edited with a text field.
  bool get isTextual => this == text || this == longText;
}

/// A single editable field inside a category.
class CategoryField {
  /// Stable machine key (snake_case). Never shown to the user.
  final String key;

  /// Bengali-first display label.
  final String label;

  final CategoryFieldType type;

  /// Allowed values for [CategoryFieldType.choice].
  final List<String> options;

  final double? min;
  final double? max;

  final bool required;

  /// Optional helper text under the field.
  final String? hint;

  /// Whether this field is offered as a card text binding.
  final bool showOnCard;

  const CategoryField({
    required this.key,
    required this.label,
    this.type = CategoryFieldType.text,
    this.options = const [],
    this.min,
    this.max,
    this.required = false,
    this.hint,
    this.showOnCard = true,
  });

  factory CategoryField.number({
    required String key,
    required String label,
    double? min,
    double? max,
    String? hint,
  }) =>
      CategoryField(
        key: key,
        label: label,
        type: CategoryFieldType.number,
        min: min,
        max: max,
        hint: hint,
      );

  factory CategoryField.integer({
    required String key,
    required String label,
    double? min,
    double? max,
    String? hint,
  }) =>
      CategoryField(
        key: key,
        label: label,
        type: CategoryFieldType.integer,
        min: min,
        max: max,
        hint: hint,
      );

  factory CategoryField.choice({
    required String key,
    required String label,
    List<String> options = const <String>[],
  }) =>
      CategoryField(
        key: key,
        label: label,
        type: CategoryFieldType.choice,
        options: List.unmodifiable(options),
      );

  factory CategoryField.date({required String key, required String label}) =>
      CategoryField(key: key, label: label, type: CategoryFieldType.date);

  factory CategoryField.fromMap(Map<dynamic, dynamic> map) {
    final rawOptions = map['options'];
    return CategoryField(
      key: (map['key'] as String?) ?? '',
      label: (map['label'] as String?) ?? '',
      type: CategoryFieldType.parse(map['type'] as String?),
      options: rawOptions is List
          ? rawOptions.whereType<String>().toList(growable: false)
          : const [],
      min: (map['min'] as num?)?.toDouble(),
      max: (map['max'] as num?)?.toDouble(),
      required: (map['required'] as bool?) ?? false,
      hint: map['hint'] as String?,
      showOnCard: (map['showOnCard'] as bool?) ?? true,
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
        'key': key,
        'label': label,
        'type': type.name,
        'options': options,
        'min': min,
        'max': max,
        'required': required,
        'hint': hint,
        'showOnCard': showOnCard,
      };

  CategoryField copyWith({
    String? key,
    String? label,
    CategoryFieldType? type,
    List<String>? options,
    double? min,
    double? max,
    bool? required,
    String? hint,
    bool? showOnCard,
  }) =>
      CategoryField(
        key: key ?? this.key,
        label: label ?? this.label,
        type: type ?? this.type,
        options: options ?? this.options,
        min: min ?? this.min,
        max: max ?? this.max,
        required: required ?? this.required,
        hint: hint ?? this.hint,
        showOnCard: showOnCard ?? this.showOnCard,
      );

  /// Normalises an arbitrary stored/AI value into something this field can
  /// safely hold. Returns `null` when the value cannot be represented.
  ///
  /// Never throws — user data and AI output both flow through here.
  dynamic coerce(dynamic value) {
    if (value == null) return null;
    switch (type) {
      case CategoryFieldType.text:
      case CategoryFieldType.longText:
      case CategoryFieldType.choice:
        final s = value.toString().trim();
        if (s.isEmpty) return null;
        if (type == CategoryFieldType.choice &&
            options.isNotEmpty &&
            !options.contains(s)) {
          return options.first;
        }
        return s;
      case CategoryFieldType.number:
        final n = value is num ? value.toDouble() : double.tryParse('$value');
        if (n == null) return null;
        return _clamp(n);
      case CategoryFieldType.integer:
        final n = value is num ? value.toInt() : int.tryParse('$value');
        if (n == null) return null;
        return _clamp(n.toDouble()).toInt();
      case CategoryFieldType.date:
        if (value is DateTime) return value.toIso8601String();
        if (value is num) {
          return DateTime.fromMillisecondsSinceEpoch(value.toInt())
              .toIso8601String();
        }
        final parsed = DateTime.tryParse(value.toString());
        return parsed?.toIso8601String();
      case CategoryFieldType.boolean:
        if (value is bool) return value;
        if (value is num) return value != 0;
        final s = value.toString().toLowerCase();
        if (s == 'true' || s == 'yes' || s == '1') return true;
        if (s == 'false' || s == 'no' || s == '0') return false;
        return null;
      case CategoryFieldType.rating:
        final n = value is num ? value.toDouble() : double.tryParse('$value');
        if (n == null) return null;
        return n.clamp(0, 5).toDouble();
      case CategoryFieldType.tags:
        if (value is List) {
          final out = value
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toSet()
              .toList(growable: false);
          return out.isEmpty ? null : out;
        }
        final s = value.toString().trim();
        return s.isEmpty ? null : <String>[s];
    }
  }

  double _clamp(double n) {
    var out = n;
    if (min != null && out < min!) out = min!;
    if (max != null && out > max!) out = max!;
    return out;
  }
}
