import 'package:hive/hive.dart';
import 'package:uuid/uuid.dart';

import '../../../../models/task.dart';
import '../models/task_cover_config.dart';
import '../models/task_profile.dart';
import '../repositories/task_cover_repository.dart';
import '../repositories/task_profile_repository.dart';
import 'task_activity_service.dart';

const Uuid _uuid = Uuid();

/// Lightweight, deterministic duplicate detection and duplication (no AI).
class TaskDuplicateService {
  TaskDuplicateService._();

  /// Creates a standalone copy of [source] with a fresh stable id.
  ///
  /// The copy starts open (`isCompleted`/`archived` false, `actualMinutes` 0,
  /// expense flag reset) and keeps the Taskflow metadata: `listId`, `tags`,
  /// `dependencyIds` and `templateId`. It does not join a recurrence series,
  /// so `seriesId` is cleared. The original task and its history are untouched.
  static Future<Task> duplicate(Task source, {String? title}) async {
    final now = DateTime.now();
    final copy = Task(
      id: _uuid.v4(),
      title: title ?? source.title,
      description: source.description,
      priority: source.priority,
      createdAt: now,
      deadline: source.deadline,
      isCompleted: false,
      estimatedMinutes: source.estimatedMinutes,
      actualMinutes: 0,
      category: source.category,
      parentId: source.parentId,
      order: source.order,
      items: _copyItems(source.items),
      expectedCost: source.expectedCost,
      location: source.location,
      archived: false,
      recurrence: _copyMap(source.recurrence),
      history: [
        TaskHistoryEntry(now, 'নকল', '${source.title} থেকে নকল').toMap(),
      ],
      expenseSaved: false,
      listId: source.listId,
      status: 'todo',
      tags: _copyStrings(source.tags),
      updatedAt: now,
      seriesId: null,
      dependencyIds: _copyStrings(source.dependencyIds),
      templateId: source.templateId,
    );
    await Hive.box<Task>('tasks').add(copy);

    final profile = TaskProfileRepository.get(source.id);
    if (!profile.isEmpty) {
      final profileCopy = TaskProfile.fromMap({
        ...profile.toMap(),
        'taskId': copy.id,
        'updatedAt': now.toIso8601String(),
      });
      await TaskProfileRepository.put(profileCopy);
    }

    final cover = TaskCoverRepository.get(source.id);
    if (cover.mode != TaskCoverConfig.modeAuto) {
      await TaskCoverRepository.put(
        TaskCoverConfig(
          taskId: copy.id,
          mode: cover.mode,
          imagePath: cover.imagePath,
          styleKey: cover.styleKey,
        ),
      );
    }

    await TaskActivityService.record(
      copy.id,
      'duplicated',
      detail: 'Copied from ${source.id}',
    );
    return copy;
  }

  /// Returns existing tasks that look like [title], excluding [ignoreId].
  /// Comparison is normalized (case/space/punctuation-insensitive) and uses a
  /// token-overlap heuristic so "Buy milk" and "buy  milk!" match.
  static List<Task> findSimilar(
    String title,
    Iterable<Task> candidates, {
    String? ignoreId,
    double threshold = 0.8,
  }) {
    final needle = _normalize(title);
    if (needle.isEmpty) return const [];
    final out = <Task>[];
    for (final task in candidates) {
      if (task.id == ignoreId) continue;
      final other = _normalize(task.title);
      if (other.isEmpty) continue;
      final score = _similarity(needle, other);
      if (score >= threshold) out.add(task);
    }
    return out;
  }

  static String _normalize(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static double _similarity(String a, String b) {
    if (a == b) return 1;
    if (a.contains(b) || b.contains(a)) return 0.92;
    final at = a.split(' ').toSet();
    final bt = b.split(' ').toSet();
    if (at.isEmpty || bt.isEmpty) return 0;
    final common = at.intersection(bt).length;
    return common / at.union(bt).length;
  }

  /// Profile tags help catch duplicates with different titles.
  static List<Task> findByTag(String tag, Iterable<Task> tasks) {
    final clean = tag.trim().toLowerCase();
    if (clean.isEmpty) return const [];
    return tasks.where((t) {
      final profile = TaskProfileRepository.get(t.id);
      return profile.tags.any((e) => e.toLowerCase() == clean);
    }).toList();
  }

  static List<String>? _copyStrings(List<String>? value) =>
      value == null ? null : List<String>.from(value);

  static List<Map<String, dynamic>>? _copyItems(
    List<Map<String, dynamic>>? value,
  ) => value
      ?.map((entry) => Map<String, dynamic>.from(entry))
      .toList(growable: false);

  static Map<String, dynamic>? _copyMap(Map<String, dynamic>? value) =>
      value == null ? null : Map<String, dynamic>.from(value);
}
