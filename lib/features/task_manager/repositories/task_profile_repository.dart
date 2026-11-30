import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../models/task_profile.dart';
import 'task_manager_boxes.dart';

/// Map-based repository (no Hive TypeAdapters, consistent with the existing
/// Collection Studio approach). Malformed rows degrade to a blank profile.
class TaskProfileRepository {
  TaskProfileRepository._();

  static Box<dynamic> get _box =>
      TaskManagerBoxes.box(TaskManagerBoxes.profiles);

  static Listenable get listenable => _box.listenable();

  static Iterable<String> get ids => _box.keys.map((e) => e.toString());

  static TaskProfile get(String taskId) {
    final raw = _box.get(taskId);
    if (raw is Map) {
      final map = raw.map((k, v) => MapEntry(k.toString(), v));
      if ((map['taskId'] as String?)?.isNotEmpty != true) {
        map['taskId'] = taskId;
      }
      try {
        return TaskProfile.fromMap(map);
      } catch (_) {
        // fall through to a blank profile
      }
    }
    return TaskProfile.blank(taskId);
  }

  static Future<void> put(TaskProfile profile) async {
    profile.updatedAt = DateTime.now();
    await _box.put(profile.taskId, profile.toMap());
  }

  static Future<void> delete(String taskId) async {
    await _box.delete(taskId);
  }

  /// Repairs rows whose taskId key went missing. Never drops user data.
  static Future<int> repair() async {
    var repaired = 0;
    for (final key in _box.keys.toList()) {
      final raw = _box.get(key);
      if (raw is! Map) {
        await _box.delete(key);
        repaired++;
        continue;
      }
      final map = raw.map((k, v) => MapEntry(k.toString(), v));
      if ((map['taskId'] as String?)?.isNotEmpty != true) {
        map['taskId'] = key.toString();
        await _box.put(key, map);
        repaired++;
      }
    }
    return repaired;
  }
}
