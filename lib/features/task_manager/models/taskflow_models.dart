/// Taskflow Phase 1 map-backed entities.
///
/// These models deliberately avoid Hive type adapters: the existing Task
/// Manager boxes use `Box<dynamic>` maps, and keeping that convention means old
/// app versions can ignore new boxes without touching the `tasks` adapter.
///
/// Unknown map keys are retained in [extra] so a future app version's local
/// fields are not silently destroyed by a read/write cycle. Sync serializers
/// still use closed allowlists, so unknown or sensitive keys never leave the
/// device through backup.
library;

/// Shared, fail-safe map parsing for Taskflow entities.
abstract final class TaskflowMap {
  static const int schemaVersion = 1;

  static Map<String, dynamic> mapOf(dynamic src) {
    if (src is! Map) return const <String, dynamic>{};
    return src.map((key, value) => MapEntry(key.toString(), value));
  }

  static String? stringOf(dynamic value) {
    if (value is String) return value;
    return null;
  }

  static String stringOr(dynamic value, [String fallback = '']) =>
      stringOf(value) ?? fallback;

  static int intOf(dynamic value, [int fallback = 0]) =>
      value is num ? value.toInt() : fallback;

  static double? doubleOf(dynamic value) =>
      value is num ? value.toDouble() : null;

  static bool boolOf(dynamic value, [bool fallback = false]) =>
      value is bool ? value : fallback;

  static DateTime? dateOf(dynamic value) {
    if (value is DateTime) return value;
    if (value is int) {
      return DateTime.fromMillisecondsSinceEpoch(value, isUtc: true);
    }
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  static List<String>? stringsOf(dynamic value) {
    if (value is! List) return null;
    final out = <String>[];
    for (final item in value) {
      if (item is String) out.add(item);
    }
    return out;
  }

  static Map<String, dynamic>? nestedMapOf(dynamic value) {
    if (value is! Map) return null;
    return value.map((key, item) => MapEntry(key.toString(), item));
  }

  static int schemaOf(Map<String, dynamic> raw) =>
      intOf(raw['schema'], schemaVersion);

  static String idOf(Map<String, dynamic> raw, String fallbackId) {
    final value = raw['id'];
    if (value is String) {
      final id = value.trim();
      if (id.isNotEmpty) return id;
    }
    return fallbackId;
  }

  /// Returns keys that are not part of [known] so they can survive a local
  /// round-trip. This intentionally does not filter secrets; sync serializers
  /// are the privacy boundary and use closed allowlists.
  static Map<String, dynamic> extraOf(
    Map<String, dynamic> raw,
    Map<String, dynamic> known,
  ) {
    final out = <String, dynamic>{};
    for (final entry in raw.entries) {
      if (!known.containsKey(entry.key)) out[entry.key] = entry.value;
    }
    return out;
  }
}

class TaskList {
  final String id;
  final String name;
  final String description;
  final String? parentListId;
  final int order;
  final bool archived;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int schema;
  final Map<String, dynamic> extra;

  TaskList({
    required this.id,
    required this.name,
    this.description = '',
    this.parentListId,
    this.order = 0,
    this.archived = false,
    required this.createdAt,
    DateTime? updatedAt,
    this.schema = TaskflowMap.schemaVersion,
    this.extra = const <String, dynamic>{},
  }) : updatedAt = updatedAt ?? createdAt;

  factory TaskList.fromMap(dynamic src, {String fallbackId = ''}) {
    final raw = TaskflowMap.mapOf(src);
    final createdAt = TaskflowMap.dateOf(raw['createdAt']) ?? DateTime.now();
    final known = <String, dynamic>{
      'id': TaskflowMap.idOf(raw, fallbackId),
      'name': TaskflowMap.stringOr(raw['name']),
      'description': TaskflowMap.stringOr(raw['description']),
      'parentListId': TaskflowMap.stringOf(raw['parentListId']),
      'order': TaskflowMap.intOf(raw['order']),
      'archived': TaskflowMap.boolOf(raw['archived']),
      'createdAt': createdAt,
      'updatedAt': TaskflowMap.dateOf(raw['updatedAt']) ?? createdAt,
      'schema': TaskflowMap.schemaOf(raw),
    };
    return TaskList(
      id: known['id'] as String,
      name: known['name'] as String,
      description: known['description'] as String,
      parentListId: known['parentListId'] as String?,
      order: known['order'] as int,
      archived: known['archived'] as bool,
      createdAt: known['createdAt'] as DateTime,
      updatedAt: known['updatedAt'] as DateTime,
      schema: known['schema'] as int,
      extra: TaskflowMap.extraOf(raw, known),
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
    ...extra,
    'id': id,
    'name': name,
    'description': description,
    'parentListId': parentListId,
    'order': order,
    'archived': archived,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'schema': schema,
  };
}

class Goal {
  final String id;
  final String title;
  final String description;
  final String? parentGoalId;
  final String status;
  final DateTime? targetDate;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int schema;
  final Map<String, dynamic> extra;

  Goal({
    required this.id,
    required this.title,
    this.description = '',
    this.parentGoalId,
    this.status = 'active',
    this.targetDate,
    required this.createdAt,
    DateTime? updatedAt,
    this.schema = TaskflowMap.schemaVersion,
    this.extra = const <String, dynamic>{},
  }) : updatedAt = updatedAt ?? createdAt;

  factory Goal.fromMap(dynamic src, {String fallbackId = ''}) {
    final raw = TaskflowMap.mapOf(src);
    final createdAt = TaskflowMap.dateOf(raw['createdAt']) ?? DateTime.now();
    final known = <String, dynamic>{
      'id': TaskflowMap.idOf(raw, fallbackId),
      'title': TaskflowMap.stringOr(raw['title']),
      'description': TaskflowMap.stringOr(raw['description']),
      'parentGoalId': TaskflowMap.stringOf(raw['parentGoalId']),
      'status': TaskflowMap.stringOr(raw['status'], 'active'),
      'targetDate': TaskflowMap.dateOf(raw['targetDate']),
      'createdAt': createdAt,
      'updatedAt': TaskflowMap.dateOf(raw['updatedAt']) ?? createdAt,
      'schema': TaskflowMap.schemaOf(raw),
    };
    return Goal(
      id: known['id'] as String,
      title: known['title'] as String,
      description: known['description'] as String,
      parentGoalId: known['parentGoalId'] as String?,
      status: known['status'] as String,
      targetDate: known['targetDate'] as DateTime?,
      createdAt: known['createdAt'] as DateTime,
      updatedAt: known['updatedAt'] as DateTime,
      schema: known['schema'] as int,
      extra: TaskflowMap.extraOf(raw, known),
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
    ...extra,
    'id': id,
    'title': title,
    'description': description,
    'parentGoalId': parentGoalId,
    'status': status,
    'targetDate': targetDate?.toIso8601String(),
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'schema': schema,
  };
}

class Project {
  final String id;
  final String name;
  final String description;
  final String? goalId;
  final String status;
  final DateTime? startAt;
  final DateTime? targetDate;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int schema;
  final Map<String, dynamic> extra;

  Project({
    required this.id,
    required this.name,
    this.description = '',
    this.goalId,
    this.status = 'active',
    this.startAt,
    this.targetDate,
    required this.createdAt,
    DateTime? updatedAt,
    this.schema = TaskflowMap.schemaVersion,
    this.extra = const <String, dynamic>{},
  }) : updatedAt = updatedAt ?? createdAt;

  factory Project.fromMap(dynamic src, {String fallbackId = ''}) {
    final raw = TaskflowMap.mapOf(src);
    final createdAt = TaskflowMap.dateOf(raw['createdAt']) ?? DateTime.now();
    final known = <String, dynamic>{
      'id': TaskflowMap.idOf(raw, fallbackId),
      'name': TaskflowMap.stringOr(raw['name']),
      'description': TaskflowMap.stringOr(raw['description']),
      'goalId': TaskflowMap.stringOf(raw['goalId']),
      'status': TaskflowMap.stringOr(raw['status'], 'active'),
      'startAt': TaskflowMap.dateOf(raw['startAt']),
      'targetDate': TaskflowMap.dateOf(raw['targetDate']),
      'createdAt': createdAt,
      'updatedAt': TaskflowMap.dateOf(raw['updatedAt']) ?? createdAt,
      'schema': TaskflowMap.schemaOf(raw),
    };
    return Project(
      id: known['id'] as String,
      name: known['name'] as String,
      description: known['description'] as String,
      goalId: known['goalId'] as String?,
      status: known['status'] as String,
      startAt: known['startAt'] as DateTime?,
      targetDate: known['targetDate'] as DateTime?,
      createdAt: known['createdAt'] as DateTime,
      updatedAt: known['updatedAt'] as DateTime,
      schema: known['schema'] as int,
      extra: TaskflowMap.extraOf(raw, known),
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
    ...extra,
    'id': id,
    'name': name,
    'description': description,
    'goalId': goalId,
    'status': status,
    'startAt': startAt?.toIso8601String(),
    'targetDate': targetDate?.toIso8601String(),
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'schema': schema,
  };
}

class FocusSession {
  final String id;
  final String taskId;
  final DateTime startedAt;
  final DateTime? endedAt;
  final int minutes;
  final String mode;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int schema;
  final Map<String, dynamic> extra;

  FocusSession({
    required this.id,
    required this.taskId,
    required this.startedAt,
    this.endedAt,
    this.minutes = 0,
    this.mode = 'focus',
    required this.createdAt,
    DateTime? updatedAt,
    this.schema = TaskflowMap.schemaVersion,
    this.extra = const <String, dynamic>{},
  }) : updatedAt = updatedAt ?? createdAt;

  factory FocusSession.fromMap(dynamic src, {String fallbackId = ''}) {
    final raw = TaskflowMap.mapOf(src);
    final createdAt =
        TaskflowMap.dateOf(raw['createdAt']) ??
        TaskflowMap.dateOf(raw['startedAt']) ??
        DateTime.now();
    final known = <String, dynamic>{
      'id': TaskflowMap.idOf(raw, fallbackId),
      'taskId': TaskflowMap.stringOr(raw['taskId']),
      'startedAt': TaskflowMap.dateOf(raw['startedAt']) ?? createdAt,
      'endedAt': TaskflowMap.dateOf(raw['endedAt']),
      'minutes': TaskflowMap.intOf(raw['minutes']),
      'mode': TaskflowMap.stringOr(raw['mode'], 'focus'),
      'createdAt': createdAt,
      'updatedAt': TaskflowMap.dateOf(raw['updatedAt']) ?? createdAt,
      'schema': TaskflowMap.schemaOf(raw),
    };
    return FocusSession(
      id: known['id'] as String,
      taskId: known['taskId'] as String,
      startedAt: known['startedAt'] as DateTime,
      endedAt: known['endedAt'] as DateTime?,
      minutes: known['minutes'] as int,
      mode: known['mode'] as String,
      createdAt: known['createdAt'] as DateTime,
      updatedAt: known['updatedAt'] as DateTime,
      schema: known['schema'] as int,
      extra: TaskflowMap.extraOf(raw, known),
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
    ...extra,
    'id': id,
    'taskId': taskId,
    'startedAt': startedAt.toIso8601String(),
    'endedAt': endedAt?.toIso8601String(),
    'minutes': minutes,
    'mode': mode,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'schema': schema,
  };
}

class ActivityHistory {
  final String id;
  final String taskId;
  final DateTime at;
  final String action;
  final String detail;
  final String actor;
  final int schema;
  final Map<String, dynamic> extra;

  ActivityHistory({
    required this.id,
    required this.taskId,
    required this.at,
    required this.action,
    this.detail = '',
    this.actor = '',
    this.schema = TaskflowMap.schemaVersion,
    this.extra = const <String, dynamic>{},
  });

  factory ActivityHistory.fromMap(dynamic src, {String fallbackId = ''}) {
    final raw = TaskflowMap.mapOf(src);
    final at = TaskflowMap.dateOf(raw['at']) ?? DateTime.now();
    final known = <String, dynamic>{
      'id': TaskflowMap.idOf(raw, fallbackId),
      'taskId': TaskflowMap.stringOr(raw['taskId']),
      'at': at,
      'action': TaskflowMap.stringOr(raw['action']),
      'detail': TaskflowMap.stringOr(raw['detail']),
      'actor': TaskflowMap.stringOr(raw['actor']),
      'schema': TaskflowMap.schemaOf(raw),
    };
    return ActivityHistory(
      id: known['id'] as String,
      taskId: known['taskId'] as String,
      at: known['at'] as DateTime,
      action: known['action'] as String,
      detail: known['detail'] as String,
      actor: known['actor'] as String,
      schema: known['schema'] as int,
      extra: TaskflowMap.extraOf(raw, known),
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
    ...extra,
    'id': id,
    'taskId': taskId,
    'at': at.toIso8601String(),
    'action': action,
    'detail': detail,
    'actor': actor,
    'schema': schema,
  };
}

class AIPlanDraft {
  final String id;
  final String taskId;
  final String source;
  final String status;
  final String summary;
  final Map<String, dynamic> preview;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? approvedAt;
  final int schema;
  final Map<String, dynamic> extra;

  AIPlanDraft({
    required this.id,
    this.taskId = '',
    this.source = 'local',
    this.status = 'draft',
    this.summary = '',
    this.preview = const <String, dynamic>{},
    required this.createdAt,
    DateTime? updatedAt,
    this.approvedAt,
    this.schema = TaskflowMap.schemaVersion,
    this.extra = const <String, dynamic>{},
  }) : updatedAt = updatedAt ?? createdAt;

  factory AIPlanDraft.fromMap(dynamic src, {String fallbackId = ''}) {
    final raw = TaskflowMap.mapOf(src);
    final createdAt = TaskflowMap.dateOf(raw['createdAt']) ?? DateTime.now();
    final known = <String, dynamic>{
      'id': TaskflowMap.idOf(raw, fallbackId),
      'taskId': TaskflowMap.stringOr(raw['taskId']),
      'source': TaskflowMap.stringOr(raw['source'], 'local'),
      'status': TaskflowMap.stringOr(raw['status'], 'draft'),
      'summary': TaskflowMap.stringOr(raw['summary']),
      'preview':
          TaskflowMap.nestedMapOf(raw['preview']) ?? const <String, dynamic>{},
      'createdAt': createdAt,
      'updatedAt': TaskflowMap.dateOf(raw['updatedAt']) ?? createdAt,
      'approvedAt': TaskflowMap.dateOf(raw['approvedAt']),
      'schema': TaskflowMap.schemaOf(raw),
    };
    return AIPlanDraft(
      id: known['id'] as String,
      taskId: known['taskId'] as String,
      source: known['source'] as String,
      status: known['status'] as String,
      summary: known['summary'] as String,
      preview: known['preview'] as Map<String, dynamic>,
      createdAt: known['createdAt'] as DateTime,
      updatedAt: known['updatedAt'] as DateTime,
      approvedAt: known['approvedAt'] as DateTime?,
      schema: known['schema'] as int,
      extra: TaskflowMap.extraOf(raw, known),
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
    ...extra,
    'id': id,
    'taskId': taskId,
    'source': source,
    'status': status,
    'summary': summary,
    'preview': preview,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'approvedAt': approvedAt?.toIso8601String(),
    'schema': schema,
  };
}

class ReminderRecord {
  final String id;
  final String taskId;
  final DateTime scheduledAt;
  final String status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int schema;
  final Map<String, dynamic> extra;

  ReminderRecord({
    required this.id,
    required this.taskId,
    required this.scheduledAt,
    this.status = 'pending',
    required this.createdAt,
    DateTime? updatedAt,
    this.schema = TaskflowMap.schemaVersion,
    this.extra = const <String, dynamic>{},
  }) : updatedAt = updatedAt ?? createdAt;

  factory ReminderRecord.fromMap(dynamic src, {String fallbackId = ''}) {
    final raw = TaskflowMap.mapOf(src);
    final createdAt = TaskflowMap.dateOf(raw['createdAt']) ?? DateTime.now();
    final known = <String, dynamic>{
      'id': TaskflowMap.idOf(raw, fallbackId),
      'taskId': TaskflowMap.stringOr(raw['taskId']),
      'scheduledAt': TaskflowMap.dateOf(raw['scheduledAt']) ?? createdAt,
      'status': TaskflowMap.stringOr(raw['status'], 'pending'),
      'createdAt': createdAt,
      'updatedAt': TaskflowMap.dateOf(raw['updatedAt']) ?? createdAt,
      'schema': TaskflowMap.schemaOf(raw),
    };
    return ReminderRecord(
      id: known['id'] as String,
      taskId: known['taskId'] as String,
      scheduledAt: known['scheduledAt'] as DateTime,
      status: known['status'] as String,
      createdAt: known['createdAt'] as DateTime,
      updatedAt: known['updatedAt'] as DateTime,
      schema: known['schema'] as int,
      extra: TaskflowMap.extraOf(raw, known),
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
    ...extra,
    'id': id,
    'taskId': taskId,
    'scheduledAt': scheduledAt.toIso8601String(),
    'status': status,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'schema': schema,
  };
}
