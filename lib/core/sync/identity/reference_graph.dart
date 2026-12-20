/// Phase 4 — reference integrity graph (read-only).
///
/// Reconciliation must never break a foreign reference silently. This file
/// declares the parent → child relations that actually exist in the app,
/// scans them without writing anything, and reports:
///
/// * `dangling` — a foreign-key field points at a parent id that is gone;
/// * `ambiguous` — a field/key points at an id owned by more than one parent
///   record, so the author's intent cannot be recovered automatically;
/// * `orphan` — a child entry is keyed by a parent id with no parent record.
///
/// Nothing here mutates a box, and no record content leaves the scan.
library;

import 'dart:async';

import '../sync_models.dart';

/// One parent → child relation.
class ReferenceRelation {
  const ReferenceRelation({
    required this.parentBox,
    required this.childBox,
    required this.label,
    this.childKeyPrefix,
    this.childIdFields = const [],
    this.childIdListFields = const [],
  });

  final String parentBox;
  final String childBox;

  /// Human/telemetry label, e.g. `task_profiles.taskId`.
  final String label;

  /// When set, the child local key is `<prefix><parentId>` (e.g. `n_<noteId>`).
  /// When `null`, the child local key equals the parent id.
  final String? childKeyPrefix;

  /// Scalar fields inside the child value that hold parent ids.
  final List<String> childIdFields;

  /// List fields inside the child value that hold parent ids.
  final List<String> childIdListFields;

  /// The parent id encoded in [childKey], or `null`.
  String? parentIdOfKey(Object childKey) {
    final key = childKey.toString();
    final prefix = childKeyPrefix;
    if (prefix == null) return key;
    if (!key.startsWith(prefix)) return null;
    return key.substring(prefix.length);
  }
}

/// Declared relations (Doc 09 §4.1). Kept explicit instead of inferred so a
/// new box can never be reconciled by accident.
abstract final class ReferenceRelations {
  static const List<ReferenceRelation> all = [
    // Notes children: local key is the note id.
    ReferenceRelation(
      parentBox: 'notes',
      childBox: 'note_meta',
      label: 'note_meta.<noteId>',
      childIdListFields: ['links'],
    ),
    ReferenceRelation(
      parentBox: 'notes',
      childBox: 'notes_media',
      label: 'notes_media.<noteId>',
    ),
    ReferenceRelation(
      parentBox: 'notes',
      childBox: 'notes_versions',
      label: 'notes_versions.<noteId>',
    ),
    // AI trees are keyed `n_<noteId>` / `t_<taskId>`.
    ReferenceRelation(
      parentBox: 'notes',
      childBox: 'ai_trees',
      label: 'ai_trees.n_<noteId>',
      childKeyPrefix: 'n_',
    ),
    ReferenceRelation(
      parentBox: 'tasks',
      childBox: 'ai_trees',
      label: 'ai_trees.t_<taskId>',
      childKeyPrefix: 't_',
    ),
    // Task children: local key is the task id.
    ReferenceRelation(
      parentBox: 'tasks',
      childBox: 'task_profiles',
      label: 'task_profiles.<taskId>',
      childIdFields: ['taskId'],
      childIdListFields: ['relatedTaskIds'],
    ),
    ReferenceRelation(
      parentBox: 'tasks',
      childBox: 'task_covers',
      label: 'task_covers.<taskId>',
      childIdFields: ['taskId'],
    ),
    ReferenceRelation(
      parentBox: 'tasks',
      childBox: 'task_versions',
      label: 'task_versions.<taskId>',
    ),
    // Self-reference inside `tasks`.
    ReferenceRelation(
      parentBox: 'tasks',
      childBox: 'tasks',
      label: 'tasks.parentId / dependencyIds',
      childIdFields: ['parentId'],
      childIdListFields: ['dependencyIds'],
    ),
    ReferenceRelation(
      parentBox: 'task_lists',
      childBox: 'tasks',
      label: 'tasks.listId',
      childIdFields: ['listId'],
    ),
    ReferenceRelation(
      parentBox: 'task_templates',
      childBox: 'tasks',
      label: 'tasks.templateId',
      childIdFields: ['templateId'],
    ),
    ReferenceRelation(
      parentBox: 'task_lists',
      childBox: 'task_lists',
      label: 'task_lists.parentListId',
      childIdFields: ['parentListId'],
    ),
    ReferenceRelation(
      parentBox: 'goals',
      childBox: 'projects',
      label: 'projects.goalId',
      childIdFields: ['goalId'],
    ),
    ReferenceRelation(
      parentBox: 'goals',
      childBox: 'goals',
      label: 'goals.parentGoalId',
      childIdFields: ['parentGoalId'],
    ),
    ReferenceRelation(
      parentBox: 'tasks',
      childBox: 'focus_sessions',
      label: 'focus_sessions.taskId',
      childIdFields: ['taskId'],
    ),
    ReferenceRelation(
      parentBox: 'tasks',
      childBox: 'activity_events',
      label: 'activity_events.taskId',
      childIdFields: ['taskId'],
    ),
    ReferenceRelation(
      parentBox: 'tasks',
      childBox: 'ai_plan_drafts',
      label: 'ai_plan_drafts.taskId',
      childIdFields: ['taskId'],
    ),
    ReferenceRelation(
      parentBox: 'tasks',
      childBox: 'reminder_records',
      label: 'reminder_records.taskId',
      childIdFields: ['taskId'],
    ),
  ];

  static List<ReferenceRelation> incomingFor(String box) => [
    for (final relation in all)
      if (relation.parentBox == box) relation,
  ];

  static bool hasIncoming(String box) => incomingFor(box).isNotEmpty;
}

/// One integrity finding. Contains ids/keys only — never record content.
class ReferenceIssue {
  const ReferenceIssue({
    required this.relation,
    required this.childKey,
    required this.targetId,
    required this.reason,
    this.count = 1,
  });

  final String relation;
  final String childKey;
  final String targetId;

  /// `dangling` | `ambiguous` | `orphan`.
  final String reason;
  final int count;

  Map<String, Object?> toMap() => {
    'relation': relation,
    'childKey': childKey,
    'targetId': targetId,
    'reason': reason,
    'count': count,
  };
}

class ReferenceIntegrityReport {
  const ReferenceIntegrityReport({
    required this.runId,
    required this.startedAt,
    required this.finishedAt,
    required this.boxes,
    this.skippedBoxes = const [],
    this.scannedParents = 0,
    this.scannedChildren = 0,
    this.scannedFields = 0,
    this.issues = const [],
    this.truncated = false,
  });

  final String runId;
  final String startedAt;
  final String finishedAt;
  final List<String> boxes;
  final List<String> skippedBoxes;
  final int scannedParents;
  final int scannedChildren;
  final int scannedFields;
  final List<ReferenceIssue> issues;
  final bool truncated;

  int get dangling =>
      issues.where((issue) => issue.reason == 'dangling').length;
  int get ambiguous =>
      issues.where((issue) => issue.reason == 'ambiguous').length;
  int get orphans => issues.where((issue) => issue.reason == 'orphan').length;

  bool get isClean => issues.isEmpty;

  Map<String, Object?> toMap() => {
    'runId': runId,
    'startedAt': startedAt,
    'finishedAt': finishedAt,
    'boxes': boxes,
    'skippedBoxes': skippedBoxes,
    'scannedParents': scannedParents,
    'scannedChildren': scannedChildren,
    'scannedFields': scannedFields,
    'issues': [for (final issue in issues) issue.toMap()],
    'truncated': truncated,
    'schemaVersion': SyncSchema.version,
  };
}

/// Bounded, read-only reference scanner.
class ReferenceGraph {
  ReferenceGraph({
    required this.isBoxOpen,
    required this.keysOf,
    required this.valueOf,
    this.maxIssues = 2000,
    this.maxScan = 200000,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final bool Function(String box) isBoxOpen;
  final List<dynamic> Function(String box) keysOf;
  final Object? Function(String box, dynamic key) valueOf;
  final int maxIssues;
  final int maxScan;
  final DateTime Function() _clock;

  static bool hasIncoming(String box) => ReferenceRelations.hasIncoming(box);

  static List<ReferenceRelation> incomingFor(String box) =>
      ReferenceRelations.incomingFor(box);

  Future<ReferenceIntegrityReport> scan({
    List<String>? boxes,
    Duration slice = const Duration(milliseconds: 20),
  }) async {
    final started = _clock().toUtc();
    final targets = boxes ?? SyncModules.syncableBoxes;
    final relations = [
      for (final relation in ReferenceRelations.all)
        if (targets.contains(relation.parentBox)) relation,
    ];
    final skipped = <String>[];
    final issues = <ReferenceIssue>[];
    var scannedParents = 0;
    var scannedChildren = 0;
    var scannedFields = 0;
    var truncated = false;
    final stopwatch = Stopwatch()..start();

    // Parent id -> record count, built once per scanned parent box.
    final parentCounts = <String, Map<String, int>>{};
    for (final relation in relations) {
      if (parentCounts.containsKey(relation.parentBox)) continue;
      final box = relation.parentBox;
      if (!isBoxOpen(box)) {
        if (!skipped.contains(box)) skipped.add(box);
        continue;
      }
      final counts = <String, int>{};
      for (final key in keysOf(box)) {
        if (scannedParents >= maxScan) {
          truncated = true;
          break;
        }
        scannedParents++;
        final id = SyncRecordIdentity.idOf(valueOf(box, key));
        if (id != null) counts[id] = (counts[id] ?? 0) + 1;
        if (scannedParents % 500 == 0 || stopwatch.elapsed >= slice) {
          stopwatch.reset();
          await Future<void>.delayed(Duration.zero);
        }
      }
      parentCounts[box] = counts;
      if (truncated) break;
    }

    outer:
    for (final relation in relations) {
      final parents = parentCounts[relation.parentBox];
      if (parents == null) continue;
      if (!isBoxOpen(relation.childBox)) {
        if (!skipped.contains(relation.childBox)) {
          skipped.add(relation.childBox);
        }
        continue;
      }
      for (final childKey in keysOf(relation.childBox)) {
        if (issues.length >= maxIssues || scannedChildren >= maxScan) {
          truncated = true;
          break outer;
        }
        scannedChildren++;
        final value = valueOf(relation.childBox, childKey);

        if (relation.childKeyPrefix != null) {
          final encoded = relation.parentIdOfKey(childKey);
          if (encoded != null && encoded.isNotEmpty) {
            scannedFields++;
            final count = parents[encoded];
            if (count == null) {
              issues.add(
                ReferenceIssue(
                  relation: '${relation.label} (key)',
                  childKey: childKey.toString(),
                  targetId: encoded,
                  reason: 'orphan',
                ),
              );
            } else if (count > 1) {
              issues.add(
                ReferenceIssue(
                  relation: '${relation.label} (key)',
                  childKey: childKey.toString(),
                  targetId: encoded,
                  reason: 'ambiguous',
                  count: count,
                ),
              );
            }
          }
        } else {
          final encoded = relation.parentIdOfKey(childKey);
          if (encoded != null &&
              encoded.isNotEmpty &&
              !parents.containsKey(encoded)) {
            scannedFields++;
            issues.add(
              ReferenceIssue(
                relation: '${relation.label} (key)',
                childKey: childKey.toString(),
                targetId: encoded,
                reason: 'orphan',
              ),
            );
          }
        }

        if (value is! Map) continue;
        for (final field in relation.childIdFields) {
          final target = value[field];
          if (target is! String || target.isEmpty) continue;
          scannedFields++;
          _checkField(issues, relation, childKey, target, parents, field);
        }
        for (final field in relation.childIdListFields) {
          final rawList = value[field];
          if (rawList is! List) continue;
          for (final item in rawList) {
            if (item is! String || item.isEmpty) continue;
            scannedFields++;
            _checkField(issues, relation, childKey, item, parents, field);
          }
        }
        if (scannedChildren % 500 == 0 || stopwatch.elapsed >= slice) {
          stopwatch.reset();
          await Future<void>.delayed(Duration.zero);
        }
      }
    }

    final finished = _clock().toUtc();
    return ReferenceIntegrityReport(
      runId:
          '${started.millisecondsSinceEpoch.toString().padLeft(16, '0')}_refs',
      startedAt: started.toIso8601String(),
      finishedAt: finished.toIso8601String(),
      boxes: [
        for (final box in targets)
          if (!skipped.contains(box)) box,
      ],
      skippedBoxes: skipped,
      scannedParents: scannedParents,
      scannedChildren: scannedChildren,
      scannedFields: scannedFields,
      issues: List.unmodifiable(issues),
      truncated: truncated,
    );
  }

  void _checkField(
    List<ReferenceIssue> issues,
    ReferenceRelation relation,
    dynamic childKey,
    String targetId,
    Map<String, int> parents,
    String field,
  ) {
    final count = parents[targetId];
    if (count == null) {
      issues.add(
        ReferenceIssue(
          relation: '${relation.label}#$field',
          childKey: childKey.toString(),
          targetId: targetId,
          reason: 'dangling',
        ),
      );
      return;
    }
    if (count > 1) {
      issues.add(
        ReferenceIssue(
          relation: '${relation.label}#$field',
          childKey: childKey.toString(),
          targetId: targetId,
          reason: 'ambiguous',
          count: count,
        ),
      );
    }
  }
}
