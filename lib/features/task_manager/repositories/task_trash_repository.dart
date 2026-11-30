import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../../models/task.dart';
import '../models/task_cover_config.dart';
import '../models/task_profile.dart';
import '../services/task_snapshot.dart';
import 'task_manager_boxes.dart';

/// Soft-delete / restore support. The original delete flow in
/// `tasks_screen.dart` is untouched; this repository is only used by the
/// centralized Edit Center's recycle bin.
class TaskTrashRepository {
  TaskTrashRepository._();

  static Box<dynamic> get _box => TaskManagerBoxes.box(TaskManagerBoxes.trash);

  static Listenable get listenable => _box.listenable();

  static List<TaskTrashEntry> entries() {
    final out = <TaskTrashEntry>[];
    for (final key in _box.keys) {
      final raw = _box.get(key);
      if (raw is Map) {
        out.add(TaskTrashEntry.fromMap(key.toString(), raw));
      }
    }
    out.sort((a, b) => b.deletedAt.compareTo(a.deletedAt));
    return out;
  }

  /// Stores [tasks] (the task plus any descendants) and removes them from the
  /// live `tasks` box. Profiles, covers and versions are kept for restore.
  static Future<String> softDelete(List<Task> tasks) async {
    if (tasks.isEmpty) return '';
    final trashId = DateTime.now().microsecondsSinceEpoch.toString();
    final profiles = <Map<String, dynamic>>[];
    final covers = <Map<String, dynamic>>[];
    for (final t in tasks) {
      profiles.add(TaskProfileRepositoryAdapter.get(t.id).toMap());
      covers.add(TaskCoverRepositoryAdapter.get(t.id).toMap());
    }
    await _box.put(trashId, {
      'id': trashId,
      'deletedAt': DateTime.now().toIso8601String(),
      'tasks': tasks.map(TaskSnapshot.toMap).toList(),
      'profiles': profiles,
      'covers': covers,
      'schema': 1,
    });
    final live = Hive.box<Task>('tasks');
    for (final t in tasks) {
      if (t.isInBox) {
        await t.delete();
      } else {
        final match = live.values.where((e) => e.id == t.id).toList();
        for (final e in match) {
          await e.delete();
        }
      }
    }
    return trashId;
  }

  /// Restores all tasks in [trashId]. Original ids and histories return;
  /// Hive storage keys are freshly allocated so there is no key collision.
  static Future<int> restore(String trashId) async {
    final raw = _box.get(trashId);
    if (raw is! Map) return 0;
    final entry = TaskTrashEntry.fromMap(trashId, raw);
    final live = Hive.box<Task>('tasks');
    var restored = 0;
    for (final map in entry.tasks) {
      final task = TaskSnapshot.fromMap(map);
      final alreadyLive = live.values.any((e) => e.id == task.id);
      if (!alreadyLive) {
        await live.add(task);
        restored++;
      }
    }
    for (final profile in entry.profiles) {
      final id = profile['taskId']?.toString() ?? '';
      if (id.isNotEmpty) {
        await TaskProfileRepositoryAdapter.putRaw(profile);
      }
    }
    for (final cover in entry.covers) {
      final id = cover['taskId']?.toString() ?? '';
      if (id.isNotEmpty) {
        await TaskCoverRepositoryAdapter.putRaw(cover);
      }
    }
    await _box.delete(trashId);
    return restored;
  }

  static Future<void> purge(String trashId) async {
    await _box.delete(trashId);
  }

  static Future<void> clear() async {
    await _box.clear();
  }
}

/// Thin adapters keep this file independent from repository internals while
/// still reusing the exact same boxes.
class TaskProfileRepositoryAdapter {
  static TaskProfile get(String taskId) => TaskProfile.fromMap(
    TaskManagerBoxes.box(TaskManagerBoxes.profiles).get(taskId),
  );

  static Future<void> putRaw(Map<dynamic, dynamic> map) async {
    final id = map['taskId']?.toString() ?? '';
    if (id.isEmpty) return;
    await TaskManagerBoxes.box(TaskManagerBoxes.profiles).put(id, map);
  }
}

class TaskCoverRepositoryAdapter {
  static TaskCoverConfig get(String taskId) => TaskCoverConfig.fromMap(
    TaskManagerBoxes.box(TaskManagerBoxes.covers).get(taskId),
  );

  static Future<void> putRaw(Map<dynamic, dynamic> map) async {
    final id = map['taskId']?.toString() ?? '';
    if (id.isEmpty) return;
    await TaskManagerBoxes.box(TaskManagerBoxes.covers).put(id, map);
  }
}

class TaskTrashEntry {
  final String id;
  final DateTime deletedAt;
  final List<Map<String, dynamic>> tasks;
  final List<Map<String, dynamic>> profiles;
  final List<Map<String, dynamic>> covers;

  const TaskTrashEntry({
    required this.id,
    required this.deletedAt,
    required this.tasks,
    required this.profiles,
    required this.covers,
  });

  String get title =>
      tasks.isEmpty ? 'মুছে ফেলা কাজ' : (tasks.first['title'] as String? ?? '');

  int get count => tasks.length;

  factory TaskTrashEntry.fromMap(String id, Map raw) {
    List<Map<String, dynamic>> maps(dynamic value) {
      if (value is! List) return const [];
      return value
          .whereType<Map>()
          .map((e) => e.map((k, v) => MapEntry(k.toString(), v)))
          .toList();
    }

    return TaskTrashEntry(
      id: id,
      deletedAt:
          DateTime.tryParse((raw['deletedAt'] as String?) ?? '') ??
          DateTime.now(),
      tasks: maps(raw['tasks']),
      profiles: maps(raw['profiles']),
      covers: maps(raw['covers']),
    );
  }
}
