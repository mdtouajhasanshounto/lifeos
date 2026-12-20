/// Phase 3 workspace helpers.
///
/// The Phase 1 schema links a [Task] to a [TaskList] through `listId`, and a
/// [Project] to a [Goal] through `goalId`. There is deliberately no direct
/// task→project column, so a project opts into lists through the map-backed
/// `extra` field (`listIds`). That keeps the Phase 1 models, Hive adapters and
/// sync allowlists untouched: the association is local-only, exactly like the
/// rest of the task_meta boxes.
library;

import '../../../../models/task.dart';
import '../models/taskflow_models.dart';
import '../repositories/taskflow_repositories.dart';

abstract final class TaskflowWorkspace {
  static const projectListsKey = 'listIds';

  /// List ids explicitly attached to [project], newest values first.
  static List<String> projectListIds(Project project) {
    final raw = project.extra[projectListsKey];
    return TaskflowMap.stringsOf(raw) ?? const <String>[];
  }

  /// Replaces the project's list links without recreating the project.
  static Future<Project> setProjectListIds(
    Project project,
    Iterable<String> ids,
  ) {
    final out = <String>[];
    final seen = <String>{};
    for (final raw in ids) {
      final id = raw.trim();
      if (id.isEmpty) continue;
      if (seen.add(id)) out.add(id);
    }
    final updated = Project(
      id: project.id,
      name: project.name,
      description: project.description,
      goalId: project.goalId,
      status: project.status,
      startAt: project.startAt,
      targetDate: project.targetDate,
      createdAt: project.createdAt,
      updatedAt: DateTime.now(),
      schema: project.schema,
      extra: {...project.extra, projectListsKey: out},
    );
    return ProjectRepository.save(updated).then((_) => updated);
  }

  static List<Task> tasksForList(String listId, Iterable<Task> tasks) {
    final clean = listId.trim();
    if (clean.isEmpty) return const <Task>[];
    return tasks.where((task) => (task.listId?.trim() ?? '') == clean).toList();
  }

  /// Tasks that belong to any list attached to [project].
  static List<Task> tasksForProject(Project project, Iterable<Task> tasks) {
    final ids = projectListIds(project).toSet();
    if (ids.isEmpty) return const <Task>[];
    return tasks
        .where((task) => ids.contains(task.listId?.trim() ?? ''))
        .toList();
  }

  /// Tasks reachable from a goal: its projects' linked lists.
  static List<Task> tasksForGoal(Goal goal, Iterable<Task> tasks) {
    final projects = projectsForGoal(goal.id);
    if (projects.isEmpty) return const <Task>[];
    final ids = <String>{};
    for (final project in projects) {
      ids.addAll(projectListIds(project));
    }
    if (ids.isEmpty) return const <Task>[];
    return tasks
        .where((task) => ids.contains(task.listId?.trim() ?? ''))
        .toList();
  }

  static List<Project> projectsForGoal(String goalId) {
    final clean = goalId.trim();
    if (clean.isEmpty) return const <Project>[];
    return ProjectRepository.all()
        .where((project) => (project.goalId?.trim() ?? '') == clean)
        .toList();
  }

  static List<TaskList> childListsOf(String parentListId) {
    final clean = parentListId.trim();
    if (clean.isEmpty) return const <TaskList>[];
    return TaskListRepository.all()
        .where((list) => (list.parentListId?.trim() ?? '') == clean)
        .toList();
  }

  static ({int done, int total}) progress(Iterable<Task> tasks) {
    var done = 0;
    var total = 0;
    for (final task in tasks) {
      total++;
      if (task.isCompleted) done++;
    }
    return (done: done, total: total);
  }

  static ({int done, int total}) todayProgress(Iterable<Task> tasks) {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day);
    final end = start.add(const Duration(days: 1));
    final scoped = tasks.where((task) {
      final deadline = task.deadline;
      if (deadline == null) return false;
      return !deadline.isBefore(start) && deadline.isBefore(end);
    });
    return progress(scoped);
  }

  static List<Task> overdue(Iterable<Task> tasks) {
    final now = DateTime.now();
    return tasks
        .where(
          (task) =>
              !task.isCompleted &&
              !task.archived &&
              task.deadline != null &&
              task.deadline!.isBefore(now),
        )
        .toList()
      ..sort((a, b) => a.deadline!.compareTo(b.deadline!));
  }

  static List<Task> dueToday(Iterable<Task> tasks) {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day);
    final end = start.add(const Duration(days: 1));
    return tasks.where((task) {
      if (task.isCompleted || task.archived) return false;
      final deadline = task.deadline;
      if (deadline == null) return false;
      return !deadline.isBefore(start) && deadline.isBefore(end);
    }).toList()..sort((a, b) => a.deadline!.compareTo(b.deadline!));
  }

  static List<Task> upcoming(Iterable<Task> tasks) {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day + 1);
    final horizon = start.add(const Duration(days: 7));
    return tasks.where((task) {
      if (task.isCompleted || task.archived) return false;
      final deadline = task.deadline;
      if (deadline == null) return false;
      return !deadline.isBefore(start) && deadline.isBefore(horizon);
    }).toList()..sort((a, b) => a.deadline!.compareTo(b.deadline!));
  }
}
