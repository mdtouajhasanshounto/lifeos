import 'package:hive/hive.dart';

import '../../../../models/task.dart';
import '../models/task_cover_config.dart';
import '../models/task_profile.dart';
import '../models/taskflow_models.dart';
import '../repositories/task_cover_repository.dart';
import '../repositories/task_profile_repository.dart';
import '../repositories/task_trash_repository.dart';
import '../repositories/taskflow_repositories.dart';
import '../services/task_snapshot.dart';
import 'task_activity_service.dart';
import 'task_dependency_service.dart';
import 'task_reminder_service.dart';
import 'taskflow_link_service.dart';

/// Operational task engine shared by the read-only details screen, the Edit
/// Center and the existing task list. Metadata editing still goes through the
/// centralized edit flow; this class owns completion, progress, archive,
/// restore, reschedule and the Taskflow metadata fields.
///
/// Phase 2 keeps every mutation additive: existing values are never deleted,
/// ids stay stable, and the legacy `Task.history` list keeps working alongside
/// the new `activity_events` log.
class TaskOperations {
  TaskOperations._();

  static const statusTodo = 'todo';
  static const statusInProgress = 'in_progress';
  static const statusBlocked = 'blocked';
  static const statusDone = 'done';

  /// Metadata keys that [updateMetadata] understands.
  static const metadataKeys = <String>{
    'title',
    'description',
    'category',
    'deadline',
    'estimatedMinutes',
    'listId',
    'status',
    'tags',
    'seriesId',
    'dependencyIds',
    'templateId',
    'priority',
    'recurrence',
  };

  static Box<Task> get _box => Hive.box<Task>('tasks');

  static Task? findById(String id) {
    for (final task in _box.values) {
      if (task.id == id) return task;
    }
    return null;
  }

  static List<Task> childrenOf(String parentId) {
    final list = _box.values.where((t) => t.parentId == parentId).toList();
    list.sort((a, b) => a.order.compareTo(b.order));
    return list;
  }

  /// The Taskflow list referenced by [task], or null.
  static TaskList? listOf(Task task) => TaskflowLinkService.listOf(task);

  /// Non-destructive reference problems for [task] (missing list/template/dep).
  static List<String> linkProblems(Task task) =>
      TaskflowLinkService.problemsFor(task);

  /// Toggles completion and mirrors the existing list behaviour: timestamp,
  /// history entry and (for recurring tasks) one next occurrence.
  ///
  /// A repeated call with the same state is a no-op so a double tap or a bulk
  /// action can never spawn a second recurrence or duplicate history.
  ///
  /// Returns the spawned next occurrence, if any.
  static Future<Task?> setCompleted(Task task, bool completed) async {
    if (task.isCompleted == completed) return null;

    final now = DateTime.now();
    final recurrence = completed ? task.recurrenceObj : null;
    task.isCompleted = completed;
    task.completedAt = completed ? now : null;
    task.updatedAt = now;
    if (completed) {
      task.status = statusDone;
      // The first completed occurrence becomes the series root so later
      // occurrences share one identity instead of inventing a new series.
      if (recurrence != null) {
        task.seriesId ??= task.id;
      }
    } else if (task.status == statusDone) {
      task.status = statusTodo;
    }
    task.addHistory(
      completed ? 'শেষ' : 'ফেরানো',
      completed ? 'কাজটি শেষ হলো ✓' : 'আবার খোলা হলো',
    );
    await task.save();
    await TaskActivityService.record(
      task.id,
      completed ? 'completed' : 'reopened',
      detail: completed ? 'Task completed' : 'Task reopened',
    );

    // Reminder lifecycle: completing cancels active notifications (records
    // are kept); reopening reschedules future reminders only.
    await _reminderHook(
      () => completed
          ? TaskReminderService.onTaskInactive(task)
          : TaskReminderService.onTaskActive(task),
    );

    if (!completed || recurrence == null) return null;
    final occurrence = await spawnNextOccurrence(task, recurrence);
    await _reminderHook(
      () => TaskReminderService.inheritForOccurrence(task, occurrence),
    );
    return occurrence;
  }

  /// Reminder hooks must never break a task mutation.
  static Future<void> _reminderHook(Future<void> Function() run) async {
    try {
      await run();
    } catch (_) {
      // Records stay authoritative; startup reconciliation retries.
    }
  }

  /// Tokens (instead of deleting) a checklist child from the details screen.
  static Future<void> toggleSubtask(Task child) async {
    await setCompleted(child, !child.isCompleted);
  }

  /// Creates a top-level task through the central engine so quick capture
  /// and other creation paths record history/activity the same way.
  static Future<Task> createTask({
    required String title,
    String? description,
    int priority = 1,
    DateTime? deadline,
    String? category,
    String? listId,
    List<String>? tags,
    Map<String, dynamic>? recurrence,
    double? expectedCost,
    List<TaskItem> items = const [],
    String historyDetail = 'দ্রুত ক্যাপচার',
  }) async {
    final now = DateTime.now();
    final task = Task(
      id: _newTaskId(),
      title: title.trim(),
      description: description,
      priority: priority.clamp(0, 2),
      createdAt: now,
      deadline: deadline,
      category: category,
      expectedCost: expectedCost,
      recurrence: recurrence,
      listId: listId,
      status: statusTodo,
      tags: _copyStrings(tags),
      updatedAt: now,
    )..addHistory('তৈরি', historyDetail);
    if (items.isNotEmpty) {
      task.setItemList(items);
    }
    await _box.add(task);
    await TaskActivityService.record(task.id, 'created', detail: historyDetail);
    return task;
  }

  /// Creates a subtask under [parent], mirroring the legacy task list:
  /// priority 1, the parent's category, appended after existing children.
  static Future<Task> addSubtask(
    Task parent,
    String title, {
    String historyDetail = 'সাব-কাজ হিসেবে যোগ হলো',
  }) async {
    final now = DateTime.now();
    final child = Task(
      id: _newTaskId(),
      title: title.trim(),
      priority: 1,
      createdAt: now,
      parentId: parent.id,
      order: childrenOf(parent.id).length,
      category: parent.category,
      updatedAt: now,
    )..addHistory('তৈরি', historyDetail);
    await _box.add(child);
    await TaskActivityService.record(
      child.id,
      'created',
      detail: 'Subtask of ${parent.id}',
    );
    return child;
  }

  /// Permanently deletes [task] and every descendant, children first.
  ///
  /// This keeps the legacy task list's delete behaviour exactly; the
  /// recycle-bin (soft delete) path stays in the Edit Center.
  static Future<int> deleteSubtree(Task task) async {
    final subtree = <Task>[];
    void collect(Task current) {
      for (final child in childrenOf(current.id)) {
        collect(child);
      }
      subtree.add(current);
    }

    collect(task);
    await TaskActivityService.record(
      task.id,
      'deleted',
      detail: 'Deleted with ${subtree.length - 1} subtask(s)',
    );
    for (final entry in subtree) {
      await _reminderHook(() => TaskReminderService.onTaskDeleted(entry.id));
      if (entry.isInBox) {
        await entry.delete();
      }
    }
    return subtree.length;
  }

  /// Appends a legacy history entry and persists the task, so screens that
  /// only log an event (for example linking an expense in Money) still go
  /// through the central engine instead of saving directly.
  static Future<void> addHistory(
    Task task,
    String type,
    String detail, {
    String action = 'history',
  }) async {
    task.addHistory(type, detail);
    task.updatedAt = DateTime.now();
    await task.save();
    await TaskActivityService.record(task.id, action, detail: detail);
  }

  /// Spawns the next recurring occurrence without touching the source.
  ///
  /// The spawn is idempotent per (series, deadline): if an occurrence already
  /// exists for the same series and deadline it is returned instead of
  /// creating a duplicate.
  static Future<Task> spawnNextOccurrence(Task source, Recurrence rec) async {
    final now = DateTime.now();
    final seriesId = _seriesIdFor(source);
    final nextDeadline = rec.nextOccurrence(from: now, time: source.deadline);

    for (final existing in _box.values) {
      if (existing.id == source.id) continue;
      if ((existing.seriesId?.trim() ?? '') != seriesId) continue;
      final existingDeadline = existing.deadline;
      if (existingDeadline != null &&
          existingDeadline.isAtSameMomentAs(nextDeadline)) {
        return existing;
      }
    }

    final next = Task(
      id: _newTaskId(),
      title: source.title,
      description: source.description,
      priority: source.priority,
      createdAt: now,
      deadline: nextDeadline,
      category: source.category,
      parentId: source.parentId,
      order: source.order,
      items: _copyItems(source.items),
      expectedCost: source.expectedCost,
      location: source.location,
      recurrence: rec.toMap(),
      listId: source.listId,
      status: statusTodo,
      tags: _copyStrings(source.tags),
      updatedAt: now,
      seriesId: seriesId,
      dependencyIds: _copyStrings(source.dependencyIds),
      templateId: source.templateId,
    )..addHistory('তৈরি', '🔁 পুনরাবৃত্তি থেকে নতুন সংঘটন');
    await _box.add(next);
    await TaskActivityService.record(
      next.id,
      'recurrence_spawned',
      detail: 'Created from series $seriesId',
      actor: TaskActivityService.actorSystem,
    );

    // Carry the extension profile (tags/notes/fields) and cover to the next
    // occurrence so recurring tasks stay consistent. Completion state is not
    // copied (the new occurrence starts open).
    final profile = TaskProfileRepository.get(source.id);
    if (!profile.isEmpty) {
      final copy = TaskProfile.fromMap({
        ...profile.toMap(),
        'taskId': next.id,
        'updatedAt': now.toIso8601String(),
      });
      await TaskProfileRepository.put(copy);
    }
    final cover = TaskCoverRepository.get(source.id);
    if (cover.mode != TaskCoverConfig.modeAuto) {
      await TaskCoverRepository.put(
        TaskCoverConfig(
          taskId: next.id,
          mode: cover.mode,
          imagePath: cover.imagePath,
          styleKey: cover.styleKey,
        ),
      );
    }
    return next;
  }

  /// Adds focused minutes to the actual duration, records a focus session and
  /// logs an activity entry.
  static Future<void> addFocusMinutes(Task task, int minutes) async {
    if (minutes <= 0) return;
    final now = DateTime.now();
    task.actualMinutes += minutes;
    task.updatedAt = now;
    task.addHistory('ফোকাস', '$minutes মিনিট ফোকাস সেশন');
    await task.save();

    await FocusSessionRepository.save(
      FocusSession(
        id: '',
        taskId: task.id,
        startedAt: now.subtract(Duration(minutes: minutes)),
        endedAt: now,
        minutes: minutes,
        createdAt: now,
      ),
    );
    await TaskActivityService.record(
      task.id,
      'focus',
      detail: '$minutes focus minutes',
    );
  }

  static Future<void> archive(Task task, bool archived) async {
    task.archived = archived;
    task.updatedAt = DateTime.now();
    task.addHistory(
      archived ? 'আর্কাইভ' : 'আর্কাইভ থেকে ফেরানো',
      archived ? 'তালিকা থেকে আড়াল করা হলো' : 'আবার তালিকায় ফেরানো হলো',
    );
    await task.save();
    await TaskActivityService.record(
      task.id,
      archived ? 'archived' : 'unarchived',
      detail: archived ? 'Task archived' : 'Task restored from archive',
    );
    await _reminderHook(
      () => archived
          ? TaskReminderService.onTaskInactive(task)
          : TaskReminderService.onTaskActive(task),
    );
  }

  /// Restores an archived task without deleting anything. Completion state is
  /// preserved; only a stale `done` status on an open task is reset.
  static Future<Task> restore(Task task) async {
    task.archived = false;
    if (!task.isCompleted && task.status == statusDone) {
      task.status = statusTodo;
    }
    task.updatedAt = DateTime.now();
    task.addHistory('ফেরানো', 'আর্কাইভ থেকে ফিরিয়ে আনা হলো');
    await task.save();
    await TaskActivityService.record(
      task.id,
      'restored',
      detail: 'Task restored',
    );
    await _reminderHook(() => TaskReminderService.onTaskActive(task));
    return task;
  }

  /// Restores a recycle-bin entry. Delegates to the existing repository so ids,
  /// history, profiles and covers return exactly as they were saved.
  static Future<int> restoreFromTrash(String trashId) =>
      TaskTrashRepository.restore(trashId);

  /// Applies a validated metadata patch for the Taskflow fields.
  ///
  /// Values are trimmed and normalized (tags/dependency ids are de-duplicated,
  /// the task can never depend on itself). Unknown list/template ids are kept
  /// as-is — reference problems are reported by [linkProblems], never silently
  /// removed. Keys outside [metadataKeys] are ignored.
  static Future<Task> updateMetadata(
    Task task,
    Map<String, Object?> changes,
  ) async {
    final applied = <String>[];

    if (changes.containsKey('title')) {
      final value = changes['title'];
      if (value is String && value.trim().isNotEmpty) {
        task.title = value.trim();
      }
      applied.add('title');
    }
    if (changes.containsKey('description')) {
      final value = changes['description'];
      task.description = value is String && value.trim().isNotEmpty
          ? value.trim()
          : null;
      applied.add('description');
    }
    if (changes.containsKey('category')) {
      task.category = _cleanId(changes['category']);
      applied.add('category');
    }
    if (changes.containsKey('deadline')) {
      final value = changes['deadline'];
      task.deadline = value is DateTime ? value : null;
      applied.add('deadline');
    }
    if (changes.containsKey('estimatedMinutes')) {
      final raw = changes['estimatedMinutes'];
      final value = raw is int ? raw : int.tryParse('${raw ?? ''}');
      if (value != null) task.estimatedMinutes = value.clamp(0, 24 * 60);
      applied.add('estimatedMinutes');
    }
    if (changes.containsKey('listId')) {
      task.listId = _cleanId(changes['listId']);
      applied.add('listId');
    }
    if (changes.containsKey('status')) {
      task.status = _cleanId(changes['status']);
      applied.add('status');
    }
    if (changes.containsKey('tags')) {
      task.tags = _cleanStrings(changes['tags']);
      applied.add('tags');
    }
    if (changes.containsKey('seriesId')) {
      task.seriesId = _cleanId(changes['seriesId']);
      applied.add('seriesId');
    }
    if (changes.containsKey('dependencyIds')) {
      final deps = _cleanStrings(changes['dependencyIds'])
          ?.where((id) => id != task.id)
          .toList();
      // Phase 6: never create a circular dependency; keep the old value
      // instead of silently storing an invalid graph.
      if (deps == null ||
          !TaskDependencyService.wouldCreateCycle(task.id, deps, _box.values)) {
        task.dependencyIds = (deps == null || deps.isEmpty) ? null : deps;
      }
      applied.add('dependencyIds');
    }
    if (changes.containsKey('templateId')) {
      task.templateId = _cleanId(changes['templateId']);
      applied.add('templateId');
    }
    if (changes.containsKey('priority')) {
      final raw = changes['priority'];
      final value = raw is int ? raw : int.tryParse('${raw ?? ''}');
      if (value != null) task.priority = value.clamp(0, 2);
      applied.add('priority');
    }
    if (changes.containsKey('recurrence')) {
      final raw = changes['recurrence'];
      task.recurrence = raw is Map
          ? raw.map((key, value) => MapEntry(key.toString(), value))
          : null;
      applied.add('recurrence');
    }

    if (applied.isEmpty) return task;

    task.updatedAt = DateTime.now();
    task.addHistory('সম্পাদনা', 'মেটাডেটা আপডেট: ${applied.join(', ')}');
    await task.save();
    await TaskActivityService.record(
      task.id,
      'metadata',
      detail: applied.join(', '),
    );
    if (applied.contains('deadline')) {
      await _reminderHook(() => TaskReminderService.onDeadlineChanged(task));
    }
    return task;
  }

  /// Moves a task to a Kanban/status column through the engine.
  ///
  /// `done` completes the task (status, completedAt, history, recurrence);
  /// any other status reopens a completed task first, then records the new
  /// status. The task is never recreated, so id, profile, cover, history and
  /// metadata survive the move.
  static Future<Task> moveToStatus(Task task, String status) async {
    final target = status.trim();
    if (target == statusDone) {
      if (!task.isCompleted) {
        await setCompleted(task, true);
      }
      return task;
    }
    if (task.isCompleted) {
      await setCompleted(task, false);
    }
    final normalized = switch (target) {
      statusInProgress => statusInProgress,
      statusBlocked => statusBlocked,
      _ => statusTodo,
    };
    if (task.status != normalized) {
      await updateMetadata(task, {'status': normalized});
    }
    return task;
  }

  /// Persists a new deadline. The id, history and every other field survive.
  static Future<Task> reschedule(
    Task task,
    DateTime date, {
    String? reason,
  }) async {
    task.deadline = date;
    task.updatedAt = DateTime.now();
    task.addHistory('ডেডলাইন', reason ?? 'নতুন ডেডলাইন নির্ধারণ');
    await task.save();
    await TaskActivityService.record(
      task.id,
      'rescheduled',
      detail: reason ?? 'Deadline updated',
    );
    await _reminderHook(() => TaskReminderService.onDeadlineChanged(task));
    return task;
  }

  /// Recomputes a parent's progress text from its direct children.
  static ({int done, int total}) progressOf(String parentId) {
    final children = childrenOf(parentId);
    return (
      done: children.where((c) => c.isCompleted).length,
      total: children.length,
    );
  }

  /// Progress across tasks assigned to a Taskflow list.
  static ({int done, int total}) listProgress(String listId) =>
      TaskflowProgress.forList(listId, _box.values);

  static Map<String, dynamic> metadataSnapshot(
    Task task,
    TaskProfile profile,
  ) => {
    'task': TaskSnapshot.toMap(task),
    'profile': profile.toMap(),
    'at': DateTime.now().toIso8601String(),
  };

  static String _seriesIdFor(Task source) {
    final current = source.seriesId?.trim() ?? '';
    return current.isEmpty ? source.id : current;
  }

  static String _newTaskId() {
    var candidate = DateTime.now().microsecondsSinceEpoch.toString();
    var suffix = 0;
    while (_box.values.any((task) => task.id == candidate)) {
      suffix++;
      candidate = '${DateTime.now().microsecondsSinceEpoch.toString()}-$suffix';
    }
    return candidate;
  }

  static String? _cleanId(Object? value) {
    if (value is! String) return null;
    final text = value.trim();
    return text.isEmpty ? null : text;
  }

  static List<String>? _cleanStrings(Object? value) {
    if (value is! Iterable) return null;
    final out = <String>[];
    final seen = <String>{};
    for (final item in value) {
      if (item is! String) continue;
      final text = item.trim();
      if (text.isEmpty) continue;
      if (seen.add(text.toLowerCase())) out.add(text);
    }
    return out.isEmpty ? null : out;
  }

  static List<String>? _copyStrings(List<String>? value) =>
      value == null ? null : List<String>.from(value);

  static List<Map<String, dynamic>>? _copyItems(
    List<Map<String, dynamic>>? value,
  ) => value
      ?.map((entry) => Map<String, dynamic>.from(entry))
      .toList(growable: false);
}
