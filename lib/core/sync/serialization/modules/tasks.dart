/// Phase 5 — task module serializers (incl. Task Manager sidecar boxes).
library;

import 'dart:convert';

import 'package:lifeos/core/sync/module_registry.dart';
import 'package:lifeos/core/sync/privacy_policy.dart';
import 'package:lifeos/core/sync/sync_models.dart';
import 'package:lifeos/core/sync/sync_status.dart';
import 'package:lifeos/models/task.dart';

const Set<String> taskAllowlist = {
  'id',
  'title',
  'description',
  'priority',
  'createdAt',
  'deadline',
  'isCompleted',
  'estimatedMinutes',
  'actualMinutes',
  'category',
  'parentId',
  'order',
  'items',
  'expectedCost',
  'completedAt',
  'location',
  'archived',
  'recurrence',
  'history',
  'expenseSaved',
  'listId',
  'status',
  'tags',
  'updatedAt',
  'seriesId',
  'dependencyIds',
  'templateId',
};

const Set<String> _profileAllowlist = {
  'taskId',
  'startAt',
  'reminderAt',
  'tags',
  'notes',
  'fields',
  'fieldsCategory',
  'legacyFields',
  'customFields',
  'relatedTaskIds',
  'updatedAt',
  'schema',
};

const Map<String, String> _profileExcluded = {
  'attachments': PrivacyPolicy.reasonAttachment,
};

const Set<String> _coverAllowlist = {'taskId', 'mode', 'styleKey', 'updatedAt'};

const Map<String, String> _coverExcluded = {
  'imagePath': PrivacyPolicy.reasonLocalPath,
};

const Set<String> _taskListAllowlist = {
  'id',
  'name',
  'description',
  'parentListId',
  'order',
  'archived',
  'createdAt',
  'updatedAt',
  'schema',
};

const Set<String> _goalAllowlist = {
  'id',
  'title',
  'description',
  'parentGoalId',
  'status',
  'targetDate',
  'milestones',
  'color',
  'icon',
  'createdAt',
  'updatedAt',
  'schema',
};

const Set<String> _projectAllowlist = {
  'id',
  'name',
  'description',
  'goalId',
  'status',
  'startAt',
  'targetDate',
  'listIds',
  'milestones',
  'color',
  'icon',
  'createdAt',
  'updatedAt',
  'schema',
};

const Set<String> _focusSessionAllowlist = {
  'id',
  'taskId',
  'startedAt',
  'endedAt',
  'minutes',
  'mode',
  'state',
  'phase',
  'cycle',
  'accumulatedSeconds',
  'createdAt',
  'updatedAt',
  'schema',
};

const Set<String> _activityAllowlist = {
  'id',
  'taskId',
  'at',
  'action',
  'detail',
  'actor',
  'schema',
};

const Set<String> _aiPlanDraftAllowlist = {
  'id',
  'taskId',
  'source',
  'status',
  'summary',
  'createdAt',
  'updatedAt',
  'approvedAt',
  'schema',
};

const Map<String, String> _aiPlanDraftExcluded = {
  // Free-form AI output is not synced until its schema is validated and
  // scrubbed for local paths/secrets in a later phase.
  'preview': PrivacyPolicy.reasonAIPreview,
};

const Set<String> _reminderAllowlist = {
  'id',
  'taskId',
  'scheduledAt',
  'status',
  // Phase 5 reminder metadata. The OS notification id is derived locally
  // from the record id and is deliberately never synced.
  'title',
  'description',
  'enabled',
  'kind',
  'offsetMinutes',
  'createdAt',
  'updatedAt',
  'schema',
};

/// Task map used by `tasks`, `task_trash.tasks` and version history.
Map<String, Object?>? taskDataFrom(Object raw) {
  final task = asModel<Task>(raw);
  if (task == null) {
    if (raw is! Map) return null;
    return projectMap(raw, allowlist: taskAllowlist).data;
  }
  final updatedAt = task.updatedAt ?? task.createdAt;
  return <String, Object?>{
    'id': task.id,
    'title': task.title,
    if (task.description != null) 'description': task.description,
    'priority': task.priority,
    'createdAt': task.createdAt,
    if (task.deadline != null) 'deadline': task.deadline,
    'isCompleted': task.isCompleted,
    'estimatedMinutes': task.estimatedMinutes,
    'actualMinutes': task.actualMinutes,
    if (task.category != null) 'category': task.category,
    if (task.parentId != null) 'parentId': task.parentId,
    'order': task.order,
    if (task.items != null) 'items': pruneNested(task.items),
    if (task.expectedCost != null) 'expectedCost': task.expectedCost,
    if (task.completedAt != null) 'completedAt': task.completedAt,
    if (task.location != null) 'location': task.location,
    'archived': task.archived,
    if (task.recurrence != null) 'recurrence': pruneNested(task.recurrence),
    if (task.history != null) 'history': pruneNested(task.history),
    'expenseSaved': task.expenseSaved,
    if (task.listId != null) 'listId': task.listId,
    if (task.status != null) 'status': task.status,
    if (task.tags != null) 'tags': pruneNested(task.tags),
    'updatedAt': updatedAt,
    if (task.seriesId != null) 'seriesId': task.seriesId,
    if (task.dependencyIds != null)
      'dependencyIds': pruneNested(task.dependencyIds),
    if (task.templateId != null) 'templateId': task.templateId,
  };
}

RecordOutcome _encodeTask(Object key, Object raw) {
  final data = taskDataFrom(raw);
  if (data == null) {
    return const RecordBlocked(
      SyncErrorCodes.unsupportedValue,
      'Task value is neither a Task nor a map.',
    );
  }
  final parentId = data['parentId'];
  final listId = data['listId'];
  final templateId = data['templateId'];
  final seriesId = data['seriesId'];
  final dependencyIds = data['dependencyIds'];
  return RecordDraft(
    data: data,
    updatedAt: updatedAtOf(raw) ?? _fallbackUpdatedAt(data),
    links: <String, Object?>{
      if (parentId is String) 'parentId': parentId,
      if (listId is String) 'listId': listId,
      if (templateId is String) 'templateId': templateId,
      if (seriesId is String) 'seriesId': seriesId,
      if (dependencyIds is List) 'dependencyIds': dependencyIds,
    },
  );
}

/// Last-resort deterministic timestamp for models that carry only `createdAt`.
String? _fallbackUpdatedAt(Map<String, Object?> data) {
  final created = data['createdAt'];
  if (created is DateTime) return SyncTime.iso(created);
  if (created is String) {
    final parsed = DateTime.tryParse(created);
    if (parsed != null) return SyncTime.iso(parsed);
  }
  return null;
}

Projection? _profileProjection(Object raw) {
  if (raw is! Map) return null;
  return projectMap(
    raw,
    allowlist: _profileAllowlist,
    excludedReasons: _profileExcluded,
  );
}

Projection? _coverProjection(Object raw) {
  if (raw is! Map) return null;
  return projectMap(
    raw,
    allowlist: _coverAllowlist,
    excludedReasons: _coverExcluded,
  );
}

RecordOutcome _encodeProfile(Object key, Object raw) {
  final projection = _profileProjection(raw);
  if (projection == null) {
    return const RecordBlocked(
      SyncErrorCodes.unsupportedValue,
      'Task profile value is not a map.',
    );
  }
  return RecordDraft(
    data: projection.data,
    updatedAt: updatedAtOf(raw),
    links: <String, Object?>{'parentId': key.toString()},
    excluded: projection.excluded,
  );
}

RecordOutcome _encodeCover(Object key, Object raw) {
  final projection = _coverProjection(raw);
  if (projection == null) {
    return const RecordBlocked(
      SyncErrorCodes.unsupportedValue,
      'Task cover value is not a map.',
    );
  }
  return RecordDraft(
    data: projection.data,
    updatedAt: updatedAtOf(raw),
    links: <String, Object?>{'parentId': key.toString()},
    excluded: projection.excluded,
  );
}

RecordOutcome _encodeTaskflowEntity(
  Object key,
  Object raw, {
  required Set<String> allowlist,
  required List<String> linkFields,
  Map<String, String> excludedReasons = const <String, String>{},
}) {
  if (raw is! Map) {
    return const RecordBlocked(
      SyncErrorCodes.unsupportedValue,
      'Expected a map-shaped Taskflow value.',
    );
  }
  final projection = projectMap(
    raw,
    allowlist: allowlist,
    excludedReasons: excludedReasons,
  );
  final links = <String, Object?>{};
  for (final field in linkFields) {
    final value = projection.data[field];
    if (value is String && value.isNotEmpty) {
      links[field] = value;
    } else if (value is List && value.isNotEmpty) {
      links[field] = List<Object?>.from(value);
    }
  }
  return RecordDraft(
    data: projection.data,
    updatedAt: updatedAtOf(raw),
    links: links,
    excluded: projection.excluded,
  );
}

RecordOutcome _encodeTaskVersions(Object key, Object raw) {
  Object? decoded = raw;
  if (raw is String) {
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return const RecordBlocked(
        SyncErrorCodes.unsupportedValue,
        'task_versions value is not valid JSON.',
      );
    }
  }
  if (decoded is! List) {
    return const RecordBlocked(
      SyncErrorCodes.unsupportedValue,
      'task_versions value is not a list.',
    );
  }
  String? updatedAt;
  if (decoded.isNotEmpty && decoded.first is Map) {
    updatedAt = updatedAtOf(decoded.first);
  }
  return RecordDraft(
    data: <String, Object?>{
      'taskId': key.toString(),
      'versions': pruneNested(decoded),
    },
    updatedAt: updatedAt,
    links: <String, Object?>{'parentId': key.toString()},
  );
}

RecordOutcome _encodeTrash(Object key, Object raw) {
  if (raw is! Map) {
    return const RecordBlocked(
      SyncErrorCodes.unsupportedValue,
      'task_trash value is not a map.',
    );
  }
  final exclusions = <FieldExclusion>[];
  final tasks = <Object?>[];
  final profiles = <Object?>[];
  final covers = <Object?>[];
  final rawTasks = raw['tasks'];
  if (rawTasks is List) {
    for (var i = 0; i < rawTasks.length; i++) {
      final item = rawTasks[i];
      if (item is! Map) continue;
      final projection = projectMap(item, allowlist: taskAllowlist);
      _appendWithPrefix(exclusions, projection.excluded, 'tasks[$i]');
      tasks.add(projection.data);
    }
  }
  final rawProfiles = raw['profiles'];
  if (rawProfiles is List) {
    for (var i = 0; i < rawProfiles.length; i++) {
      final projection = _profileProjection(rawProfiles[i]);
      if (projection == null) continue;
      _appendWithPrefix(exclusions, projection.excluded, 'profiles[$i]');
      profiles.add(projection.data);
    }
  }
  final rawCovers = raw['covers'];
  if (rawCovers is List) {
    for (var i = 0; i < rawCovers.length; i++) {
      final projection = _coverProjection(rawCovers[i]);
      if (projection == null) continue;
      _appendWithPrefix(exclusions, projection.excluded, 'covers[$i]');
      covers.add(projection.data);
    }
  }
  return RecordDraft(
    data: <String, Object?>{
      'id': raw['id'] ?? key.toString(),
      if (raw['deletedAt'] != null) 'deletedAt': raw['deletedAt'],
      if (raw['schema'] != null) 'schema': raw['schema'],
      'tasks': tasks,
      'profiles': profiles,
      'covers': covers,
    },
    updatedAt: updatedAtOf(raw),
    excluded: exclusions,
  );
}

void _appendWithPrefix(
  List<FieldExclusion> target,
  List<FieldExclusion> source,
  String prefix,
) {
  for (final item in source) {
    target.add(FieldExclusion('$prefix.${item.path}', item.reason));
  }
}

final List<BoxSpec> taskSpecs = <BoxSpec>[
  BoxSpec(
    box: 'tasks',
    module: 'tasks',
    schemaVersion: 1,
    privacyPolicyId: 'tasks.v1',
    idStrategy: IdStrategy.embedded,
    allowlist: taskAllowlist,
    encoder: _encodeTask,
  ),
  BoxSpec(
    box: 'task_profiles',
    module: 'tasks',
    schemaVersion: 1,
    privacyPolicyId: 'tasks.v1',
    idStrategy: IdStrategy.keyInherited,
    allowlist: _profileAllowlist,
    excludedFields: _profileExcluded,
    encoder: _encodeProfile,
  ),
  BoxSpec(
    box: 'task_covers',
    module: 'tasks',
    schemaVersion: 1,
    privacyPolicyId: 'tasks.v1',
    idStrategy: IdStrategy.keyInherited,
    allowlist: _coverAllowlist,
    excludedFields: _coverExcluded,
    encoder: _encodeCover,
  ),
  BoxSpec(
    box: 'task_templates',
    module: 'tasks',
    schemaVersion: 1,
    privacyPolicyId: 'tasks.v1',
    idStrategy: IdStrategy.embedded,
    allowlist: const {
      'id',
      'name',
      'title',
      'description',
      'category',
      'priority',
      'estimatedMinutes',
      'tags',
      'fields',
      'customFields',
      'createdAt',
    },
    encoder: (key, raw) => encodeMapRecord(
      key,
      raw,
      allowlist: const {
        'id',
        'name',
        'title',
        'description',
        'category',
        'priority',
        'estimatedMinutes',
        'tags',
        'fields',
        'customFields',
        'createdAt',
      },
    ),
  ),
  BoxSpec(
    box: 'task_filters',
    module: 'tasks',
    schemaVersion: 1,
    privacyPolicyId: 'tasks.v1',
    idStrategy: IdStrategy.embedded,
    allowlist: const {
      'id',
      'name',
      'query',
      'category',
      'status',
      'priority',
      'sort',
      'archivedOnly',
    },
    encoder: (key, raw) => encodeMapRecord(
      key,
      raw,
      allowlist: const {
        'id',
        'name',
        'query',
        'category',
        'status',
        'priority',
        'sort',
        'archivedOnly',
      },
    ),
  ),
  BoxSpec(
    box: 'task_versions',
    module: 'tasks',
    schemaVersion: 1,
    privacyPolicyId: 'tasks.v1',
    idStrategy: IdStrategy.keyInherited,
    allowlist: const {'taskId', 'versions'},
    encoder: _encodeTaskVersions,
  ),
  BoxSpec(
    box: 'task_trash',
    module: 'tasks',
    schemaVersion: 1,
    privacyPolicyId: 'tasks.v1',
    idStrategy: IdStrategy.embedded,
    allowlist: const {
      'id',
      'deletedAt',
      'schema',
      'tasks',
      'profiles',
      'covers',
    },
    encoder: _encodeTrash,
  ),
  BoxSpec(
    box: 'task_lists',
    module: 'tasks',
    schemaVersion: 1,
    privacyPolicyId: 'tasks.v1',
    idStrategy: IdStrategy.embedded,
    allowlist: _taskListAllowlist,
    encoder: (key, raw) => _encodeTaskflowEntity(
      key,
      raw,
      allowlist: _taskListAllowlist,
      linkFields: const ['parentListId'],
    ),
  ),
  BoxSpec(
    box: 'goals',
    module: 'tasks',
    schemaVersion: 1,
    privacyPolicyId: 'tasks.v1',
    idStrategy: IdStrategy.embedded,
    allowlist: _goalAllowlist,
    encoder: (key, raw) => _encodeTaskflowEntity(
      key,
      raw,
      allowlist: _goalAllowlist,
      linkFields: const ['parentGoalId'],
    ),
  ),
  BoxSpec(
    box: 'projects',
    module: 'tasks',
    schemaVersion: 1,
    privacyPolicyId: 'tasks.v1',
    idStrategy: IdStrategy.embedded,
    allowlist: _projectAllowlist,
    encoder: (key, raw) => _encodeTaskflowEntity(
      key,
      raw,
      allowlist: _projectAllowlist,
      linkFields: const ['goalId'],
    ),
  ),
  BoxSpec(
    box: 'focus_sessions',
    module: 'tasks',
    schemaVersion: 1,
    privacyPolicyId: 'tasks.v1',
    idStrategy: IdStrategy.embedded,
    allowlist: _focusSessionAllowlist,
    encoder: (key, raw) => _encodeTaskflowEntity(
      key,
      raw,
      allowlist: _focusSessionAllowlist,
      linkFields: const ['taskId'],
    ),
  ),
  BoxSpec(
    box: 'activity_events',
    module: 'tasks',
    schemaVersion: 1,
    privacyPolicyId: 'tasks.v1',
    idStrategy: IdStrategy.embedded,
    allowlist: _activityAllowlist,
    encoder: (key, raw) => _encodeTaskflowEntity(
      key,
      raw,
      allowlist: _activityAllowlist,
      linkFields: const ['taskId'],
    ),
  ),
  BoxSpec(
    box: 'ai_plan_drafts',
    module: 'tasks',
    schemaVersion: 1,
    privacyPolicyId: 'tasks.v1',
    idStrategy: IdStrategy.embedded,
    allowlist: _aiPlanDraftAllowlist,
    excludedFields: _aiPlanDraftExcluded,
    encoder: (key, raw) => _encodeTaskflowEntity(
      key,
      raw,
      allowlist: _aiPlanDraftAllowlist,
      linkFields: const ['taskId'],
      excludedReasons: _aiPlanDraftExcluded,
    ),
  ),
  BoxSpec(
    box: 'reminder_records',
    module: 'tasks',
    schemaVersion: 1,
    privacyPolicyId: 'tasks.v1',
    idStrategy: IdStrategy.embedded,
    allowlist: _reminderAllowlist,
    encoder: (key, raw) => _encodeTaskflowEntity(
      key,
      raw,
      allowlist: _reminderAllowlist,
      linkFields: const ['taskId'],
    ),
  ),
];
