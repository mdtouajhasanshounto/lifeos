import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../models/task_cover_config.dart';
import 'task_manager_boxes.dart';

class TaskCoverRepository {
  TaskCoverRepository._();

  static Box<dynamic> get _box => TaskManagerBoxes.box(TaskManagerBoxes.covers);

  static Listenable get listenable => _box.listenable();

  static TaskCoverConfig get(String taskId) {
    final raw = _box.get(taskId);
    if (raw is Map) {
      final map = raw.map((k, v) => MapEntry(k.toString(), v));
      if ((map['taskId'] as String?)?.isNotEmpty != true) {
        map['taskId'] = taskId;
      }
      try {
        return TaskCoverConfig.fromMap(map);
      } catch (_) {
        // fall through
      }
    }
    return TaskCoverConfig.blank(taskId);
  }

  static Future<void> put(TaskCoverConfig config) async {
    config.updatedAt = DateTime.now();
    await _box.put(config.taskId, config.toMap());
  }

  static Future<void> delete(String taskId) async {
    await _box.delete(taskId);
  }
}
