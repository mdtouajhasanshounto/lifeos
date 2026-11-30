import 'task_manager_boxes.dart';
import 'task_profile_repository.dart';

/// Versioned, non-destructive migration for the Task Manager extension boxes.
///
/// Nothing in the existing `tasks` box is rewritten. Repairs only fill missing
/// keys or remove unreadable extension rows; a task record itself is never
/// deleted here.
class TaskManagerSchema {
  TaskManagerSchema._();

  static const currentVersion = 1;
  static const _versionKey = 'schema_version';

  static int get version {
    final raw = TaskManagerBoxes.box(TaskManagerBoxes.meta).get(_versionKey);
    return raw is num ? raw.toInt() : 0;
  }

  static Future<void> migrate() async {
    final meta = TaskManagerBoxes.box(TaskManagerBoxes.meta);
    final from = version;
    if (from >= currentVersion) {
      await TaskProfileRepository.repair();
      return;
    }
    // v1: initial extension schema.
    await TaskProfileRepository.repair();
    await meta.put(_versionKey, currentVersion);
    await meta.put('migrated_at', DateTime.now().toIso8601String());
  }

  static Future<void> resetForTests() async {
    for (final name in TaskManagerBoxes.all) {
      final box = TaskManagerBoxes.box(name);
      await box.clear();
    }
  }
}
