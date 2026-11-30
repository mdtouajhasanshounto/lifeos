import 'task_category.dart';

/// One attachment stored as a local file path (never raw bytes in Hive).
class TaskAttachment {
  final String name;
  final String path;
  final String kind; // image | file

  const TaskAttachment({
    required this.name,
    required this.path,
    this.kind = 'image',
  });

  Map<String, dynamic> toMap() => {'name': name, 'path': path, 'kind': kind};

  factory TaskAttachment.fromMap(dynamic src) {
    final m = src is Map ? src : const <String, dynamic>{};
    return TaskAttachment(
      name: (m['name'] as String?) ?? '',
      path: (m['path'] as String?) ?? '',
      kind: (m['kind'] as String?) ?? 'image',
    );
  }
}

/// Extra, non-destructive task metadata stored in its own Hive box.
///
/// The existing `Task` Hive record is never rebuilt or migrated; everything
/// new (tags, notes, attachments, category fields, relations) lives here,
/// keyed by the stable `Task.id`. Losing this box degrades gracefully: the app
/// still shows the original task.
class TaskProfile {
  final String taskId;
  DateTime? startAt;
  DateTime? reminderAt;
  List<String> tags;
  String? notes;
  List<TaskAttachment> attachments;

  /// Values for [TaskCategoryCatalog] fields of [fieldsCategory].
  Map<String, dynamic> fields;

  /// Category the [fields] belong to.
  String? fieldsCategory;

  /// Fields from previous categories, preserved instead of discarded.
  Map<String, dynamic> legacyFields;

  /// Fully custom key/value fields for any category.
  Map<String, String> customFields;
  List<String> relatedTaskIds;
  DateTime updatedAt;

  TaskProfile({
    required this.taskId,
    this.startAt,
    this.reminderAt,
    List<String>? tags,
    this.notes,
    List<TaskAttachment>? attachments,
    Map<String, dynamic>? fields,
    this.fieldsCategory,
    Map<String, dynamic>? legacyFields,
    Map<String, String>? customFields,
    List<String>? relatedTaskIds,
    DateTime? updatedAt,
  }) : tags = tags ?? <String>[],
       attachments = attachments ?? <TaskAttachment>[],
       fields = fields ?? <String, dynamic>{},
       legacyFields = legacyFields ?? <String, dynamic>{},
       customFields = customFields ?? <String, String>{},
       relatedTaskIds = relatedTaskIds ?? <String>[],
       updatedAt = updatedAt ?? DateTime.now();

  bool get isEmpty =>
      startAt == null &&
      reminderAt == null &&
      tags.isEmpty &&
      (notes == null || notes!.trim().isEmpty) &&
      attachments.isEmpty &&
      fields.isEmpty &&
      legacyFields.isEmpty &&
      customFields.isEmpty &&
      relatedTaskIds.isEmpty;

  Map<String, dynamic> toMap() => {
    'taskId': taskId,
    'startAt': startAt?.toIso8601String(),
    'reminderAt': reminderAt?.toIso8601String(),
    'tags': tags,
    'notes': notes,
    'attachments': attachments.map((a) => a.toMap()).toList(),
    'fields': fields,
    'fieldsCategory': fieldsCategory,
    'legacyFields': legacyFields,
    'customFields': customFields,
    'relatedTaskIds': relatedTaskIds,
    'updatedAt': updatedAt.toIso8601String(),
    'schema': 1,
  };

  factory TaskProfile.fromMap(dynamic src) {
    final m = src is Map ? src : const <String, dynamic>{};
    return TaskProfile(
      taskId: (m['taskId'] as String?) ?? '',
      startAt: _date(m['startAt']),
      reminderAt: _date(m['reminderAt']),
      tags: ((m['tags'] as List?) ?? const [])
          .map((e) => e.toString())
          .where((e) => e.isNotEmpty)
          .toList(),
      notes: m['notes'] as String?,
      attachments: ((m['attachments'] as List?) ?? const [])
          .map(TaskAttachment.fromMap)
          .where((a) => a.path.isNotEmpty)
          .toList(),
      fields: _mapOf(m['fields']),
      fieldsCategory: m['fieldsCategory'] as String?,
      legacyFields: _mapOf(m['legacyFields']),
      customFields: _stringMapOf(m['customFields']),
      relatedTaskIds: ((m['relatedTaskIds'] as List?) ?? const [])
          .map((e) => e.toString())
          .where((e) => e.isNotEmpty)
          .toList(),
      updatedAt: _date(m['updatedAt']) ?? DateTime.now(),
    );
  }

  /// Creates a blank profile for a task that predates this feature.
  factory TaskProfile.blank(String taskId) => TaskProfile(taskId: taskId);

  static DateTime? _date(dynamic value) {
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  static Map<String, dynamic> _mapOf(dynamic src) {
    if (src is! Map) return <String, dynamic>{};
    return src.map((k, v) => MapEntry(k.toString(), v));
  }

  static Map<String, String> _stringMapOf(dynamic src) {
    if (src is! Map) return <String, String>{};
    return src.map((k, v) => MapEntry(k.toString(), v?.toString() ?? ''));
  }
}
