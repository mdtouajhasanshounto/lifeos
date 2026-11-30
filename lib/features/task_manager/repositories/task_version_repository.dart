import 'dart:convert';

import 'package:hive/hive.dart';

import 'task_manager_boxes.dart';

/// Compact metadata version history per task.
///
/// Stored as JSON strings to keep Hive value types predictable across app
/// upgrades. Capped at [maxEntries] so a low-end device is never bloated.
class TaskVersionRepository {
  TaskVersionRepository._();

  static const maxEntries = 20;

  static Box<dynamic> get _box =>
      TaskManagerBoxes.box(TaskManagerBoxes.versions);

  static List<Map<String, dynamic>> history(String taskId) {
    final raw = _box.get(taskId);
    if (raw is String) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          return decoded
              .whereType<Map>()
              .map((e) => e.map((k, v) => MapEntry(k.toString(), v)))
              .toList();
        }
      } catch (_) {
        // ignore corrupt history; tasks remain intact
      }
    }
    return const [];
  }

  static Future<void> record(
    String taskId,
    Map<String, dynamic> snapshot,
  ) async {
    final list = [...history(taskId)];
    list.insert(0, {'at': DateTime.now().toIso8601String(), 'data': snapshot});
    if (list.length > maxEntries) {
      list.removeRange(maxEntries, list.length);
    }
    await _box.put(taskId, jsonEncode(list));
  }

  static Future<void> delete(String taskId) async {
    await _box.delete(taskId);
  }
}
