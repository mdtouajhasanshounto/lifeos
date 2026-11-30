import 'package:hive/hive.dart';

import '../../../../models/task.dart';
import '../models/task_cover_config.dart';
import '../models/task_profile.dart';
import '../repositories/task_cover_repository.dart';
import '../repositories/task_profile_repository.dart';
import '../services/task_snapshot.dart';

/// Operational task actions shared by the read-only details screen, the Edit
/// Center and the existing task list. Metadata editing always goes through the
/// centralized edit flow instead.
class TaskOperations {
  TaskOperations._();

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

  /// Toggles completion and mirrors the existing list behaviour: timestamp,
  /// history entry and (for recurring tasks) one next occurrence.
  ///
  /// Returns the spawned next occurrence, if any.
  static Future<Task?> setCompleted(Task task, bool completed) async {
    task.isCompleted = completed;
    task.completedAt = completed ? DateTime.now() : null;
    task.addHistory(
      completed ? 'শেষ' : 'ফেরানো',
      completed ? 'কাজটি শেষ হলো ✓' : 'আবার খোলা হলো',
    );
    await task.save();
    if (!completed) return null;
    final rec = task.recurrenceObj;
    if (rec == null) return null;
    return spawnNextOccurrence(task, rec);
  }

  /// Tokens (instead of deleting) a checklist child from the details screen.
  static Future<void> toggleSubtask(Task child) async {
    await setCompleted(child, !child.isCompleted);
  }

  static Future<Task> spawnNextOccurrence(Task source, Recurrence rec) async {
    final now = DateTime.now();
    final next = Task(
      id: now.microsecondsSinceEpoch.toString(),
      title: source.title,
      description: source.description,
      priority: source.priority,
      createdAt: now,
      deadline: rec.nextOccurrence(from: now, time: source.deadline),
      category: source.category,
      parentId: source.parentId,
      order: source.order,
      items: source.items?.map((e) => Map<String, dynamic>.from(e)).toList(),
      expectedCost: source.expectedCost,
      location: source.location,
      recurrence: rec.toMap(),
    )..addHistory('তৈরি', '🔁 পুনরাবৃত্তি থেকে নতুন সংঘটন');
    await _box.add(next);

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

  /// Adds focused minutes to the actual duration and logs an activity entry.
  static Future<void> addFocusMinutes(Task task, int minutes) async {
    if (minutes <= 0) return;
    task.actualMinutes += minutes;
    task.addHistory('ফোকাস', '$minutes মিনিট ফোকাস সেশন');
    await task.save();
  }

  static Future<void> archive(Task task, bool archived) async {
    task.archived = archived;
    task.addHistory(
      archived ? 'আর্কাইভ' : 'আর্কাইভ থেকে ফেরানো',
      archived ? 'তালিকা থেকে আড়াল করা হলো' : 'আবার তালিকায় ফেরানো হলো',
    );
    await task.save();
  }

  /// Recomputes a parent's progress text from its direct children.
  static ({int done, int total}) progressOf(String parentId) {
    final children = childrenOf(parentId);
    return (
      done: children.where((c) => c.isCompleted).length,
      total: children.length,
    );
  }

  static Map<String, dynamic> metadataSnapshot(
    Task task,
    TaskProfile profile,
  ) => {
    'task': TaskSnapshot.toMap(task),
    'profile': profile.toMap(),
    'at': DateTime.now().toIso8601String(),
  };
}
