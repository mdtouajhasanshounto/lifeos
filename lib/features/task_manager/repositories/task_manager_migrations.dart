import 'task_manager_boxes.dart';
import 'task_profile_repository.dart';

/// Versioned, non-destructive migration for the Task Manager extension boxes.
///
/// Nothing in the existing `tasks` box is rewritten. Repairs only fill missing
/// keys or remove unreadable extension rows; a task record itself is never
/// deleted here.
class TaskManagerSchema {
  TaskManagerSchema._();

  static const currentVersion = 2;
  static const _versionKey = 'schema_version';

  static int get version {
    final raw = TaskManagerBoxes.box(TaskManagerBoxes.meta).get(_versionKey);
    return raw is num ? raw.toInt() : 0;
  }

  static Future<void> migrate() async {
    final meta = TaskManagerBoxes.box(TaskManagerBoxes.meta);
    final from = version;

    // A record written by a newer app must not be downgraded or rewritten.
    if (from > currentVersion) return;

    if (from < 1) {
      await _migrateToV1(meta);
    }
    if (from < 2) {
      await _migrateToV2(meta);
    }

    // Preserve the existing repair behavior for current and old data. This
    // never deletes a task; it only repairs malformed profile rows.
    if (from == currentVersion) {
      await TaskProfileRepository.repair();
    }
  }

  static Future<void> _migrateToV1(dynamic meta) async {
    // v1: initial extension schema.
    await TaskProfileRepository.repair();
    await meta.put(_versionKey, 1);
    await meta.put('migrated_at', DateTime.now().toIso8601String());
  }

  static Future<void> _migrateToV2(dynamic meta) async {
    // v2: Taskflow boxes are additive and opened by TaskManagerBoxes.openAll.
    // Existing task/profile/cover/trash/version rows are intentionally left
    // untouched; there is no category or parent-child conversion.
    await meta.put(_versionKey, 2);
    await meta.put('migrated_at', DateTime.now().toIso8601String());
  }

  static Future<void> resetForTests() async {
    for (final name in TaskManagerBoxes.all) {
      final box = TaskManagerBoxes.box(name);
      await box.clear();
    }
  }
}
