/// Field types supported by the universal, category-aware task form.
enum TaskFieldType { text, multiline, number, duration, choice }

TaskFieldType taskFieldTypeFromName(String? name) {
  return switch (name) {
    'multiline' => TaskFieldType.multiline,
    'number' => TaskFieldType.number,
    'duration' => TaskFieldType.duration,
    'choice' => TaskFieldType.choice,
    _ => TaskFieldType.text,
  };
}

/// A single category-specific field.
///
/// Values live in [TaskProfile.fields] keyed by [key], never inside the Hive
/// `Task` record. This keeps the universal task model untouched while still
/// allowing rich, per-category metadata.
class TaskFieldSpec {
  final String key;
  final String label;
  final TaskFieldType type;
  final bool required;
  final String? hint;
  final List<String> choices;

  const TaskFieldSpec({
    required this.key,
    required this.label,
    this.type = TaskFieldType.text,
    this.required = false,
    this.hint,
    this.choices = const [],
  });

  Map<String, dynamic> toMap() => {
    'key': key,
    'label': label,
    'type': type.name,
    'required': required,
    'hint': hint,
    'choices': choices,
  };

  factory TaskFieldSpec.fromMap(dynamic src) {
    final m = src is Map ? src : const <String, dynamic>{};
    return TaskFieldSpec(
      key: (m['key'] as String?) ?? '',
      label: (m['label'] as String?) ?? '',
      type: taskFieldTypeFromName(m['type'] as String?),
      required: m['required'] == true,
      hint: m['hint'] as String?,
      choices: ((m['choices'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
    );
  }
}

/// One task category: stable key, Bengali label, icon and its own fields.
class TaskCategorySpec {
  final String key;
  final String label;
  final String emoji;
  final String iconKey;
  final List<TaskFieldSpec> fields;
  final bool builtIn;

  const TaskCategorySpec({
    required this.key,
    required this.label,
    required this.emoji,
    required this.iconKey,
    this.fields = const [],
    this.builtIn = true,
  });

  Map<String, dynamic> toMap() => {
    'key': key,
    'label': label,
    'emoji': emoji,
    'iconKey': iconKey,
    'fields': fields.map((f) => f.toMap()).toList(),
    'builtIn': builtIn,
  };

  factory TaskCategorySpec.fromMap(dynamic src) {
    final m = src is Map ? src : const <String, dynamic>{};
    return TaskCategorySpec(
      key: (m['key'] as String?) ?? '',
      label: (m['label'] as String?) ?? '',
      emoji: (m['emoji'] as String?) ?? '📌',
      iconKey: (m['iconKey'] as String?) ?? 'task',
      fields: ((m['fields'] as List?) ?? const [])
          .map(TaskFieldSpec.fromMap)
          .toList(),
      builtIn: m['builtIn'] != false,
    );
  }
}
