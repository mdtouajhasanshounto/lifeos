import 'package:hive/hive.dart';

/// Hive boxes owned by the Task Manager.
///
/// All boxes are new and isolated: the existing `tasks`, `notes`, `expenses`,
/// `settings` and Collection Studio boxes are never renamed or migrated.
class TaskManagerBoxes {
  TaskManagerBoxes._();

  static const profiles = 'task_profiles';
  static const covers = 'task_covers';
  static const versions = 'task_versions';
  static const trash = 'task_trash';
  static const templates = 'task_templates';
  static const filters = 'task_filters';
  static const meta = 'task_meta';

  static const lists = 'task_lists';
  static const goals = 'goals';
  static const projects = 'projects';
  static const focusSessions = 'focus_sessions';
  static const activityEvents = 'activity_events';
  static const aiPlanDrafts = 'ai_plan_drafts';
  static const reminderRecords = 'reminder_records';

  static const all = <String>[
    profiles,
    covers,
    versions,
    trash,
    templates,
    filters,
    meta,
    lists,
    goals,
    projects,
    focusSessions,
    activityEvents,
    aiPlanDrafts,
    reminderRecords,
  ];

  static Future<void> openAll() async {
    await Future.wait([
      for (final name in all)
        if (!Hive.isBoxOpen(name)) Hive.openBox<dynamic>(name),
    ]);
  }

  static Box<dynamic> box(String name) => Hive.box<dynamic>(name);
}
