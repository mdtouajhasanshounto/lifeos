/// Taskflow Phase 2 — central activity log for task engine actions.
///
/// Every completion, archive, restore, metadata change, reschedule, focus
/// session and duplication writes one [ActivityHistory] row to the
/// `activity_events` box. The legacy per-task `Task.history` list is kept as
/// well so existing screens and backups continue to work unchanged.
library;

import '../models/taskflow_models.dart';
import '../repositories/taskflow_repositories.dart';

class TaskActivityService {
  TaskActivityService._();

  static const actorUser = 'user';
  static const actorSystem = 'system';

  /// Appends one activity row. The repository assigns a stable UUID when the
  /// id is empty, so a row always has an identity without callers tracking it.
  static Future<String> record(
    String taskId,
    String action, {
    String detail = '',
    String actor = actorUser,
    DateTime? at,
  }) {
    return ActivityHistoryRepository.save(
      ActivityHistory(
        id: '',
        taskId: taskId,
        at: at ?? DateTime.now(),
        action: action,
        detail: detail,
        actor: actor,
      ),
    );
  }

  /// Activity for one task, newest first. Never throws on malformed rows.
  static List<ActivityHistory> forTask(String taskId) {
    final clean = taskId.trim();
    if (clean.isEmpty) return const [];
    final rows = ActivityHistoryRepository.all()
        .where((entry) => entry.taskId == clean)
        .toList();
    rows.sort((a, b) => b.at.compareTo(a.at));
    return rows;
  }

  /// Most recent action, or null when the task has no recorded activity.
  static String? lastAction(String taskId) {
    final rows = forTask(taskId);
    return rows.isEmpty ? null : rows.first.action;
  }
}
