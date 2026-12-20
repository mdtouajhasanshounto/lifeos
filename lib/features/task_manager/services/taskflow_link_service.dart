/// Taskflow Phase 2 — read-only link resolution for the Phase 1 entities.
///
/// The task engine uses this to resolve `Task.listId` to a [TaskList], to
/// walk Goal → Project relations, and to report broken references without
/// ever dropping a user value. Validation is advisory: a missing list or
/// template id is reported, never silently rewritten.
library;

import 'package:hive/hive.dart';

import '../../../../models/task.dart';
import '../models/taskflow_models.dart';
import '../repositories/task_template_repository.dart';
import '../repositories/taskflow_repositories.dart';

abstract final class TaskflowLinkService {
  /// The list referenced by [task], or null when unset/missing.
  static TaskList? listOf(Task task) => listById(task.listId);

  static TaskList? listById(String? id) {
    final clean = id?.trim() ?? '';
    if (clean.isEmpty) return null;
    return TaskListRepository.get(clean);
  }

  static TaskList? parentOfList(TaskList list) => listById(list.parentListId);

  static Goal? goalById(String? id) {
    final clean = id?.trim() ?? '';
    if (clean.isEmpty) return null;
    return GoalRepository.get(clean);
  }

  static Project? projectById(String? id) {
    final clean = id?.trim() ?? '';
    if (clean.isEmpty) return null;
    return ProjectRepository.get(clean);
  }

  /// The goal a project belongs to, or null when unset/missing.
  static Goal? goalOfProject(Project project) => goalById(project.goalId);

  /// Projects that reference [goalId], newest first.
  static List<Project> projectsOfGoal(String goalId) {
    final clean = goalId.trim();
    if (clean.isEmpty) return const [];
    return ProjectRepository.all()
        .where((project) => project.goalId?.trim() == clean)
        .toList();
  }

  /// The parent goal of a goal, or null when unset/missing.
  static Goal? parentOfGoal(Goal goal) => goalById(goal.parentGoalId);

  /// Non-destructive reference problems for [task]. An empty list means every
  /// set reference resolves. Values are never removed by this check.
  static List<String> problemsFor(Task task) {
    final problems = <String>[];

    final listId = task.listId?.trim() ?? '';
    if (listId.isNotEmpty && listById(listId) == null) {
      problems.add('listId "$listId" refers to a missing list');
    }

    final templateId = task.templateId?.trim() ?? '';
    if (templateId.isNotEmpty &&
        !TaskTemplateRepository.all().any((t) => t.id == templateId)) {
      problems.add('templateId "$templateId" refers to a missing template');
    }

    final liveTasks = _liveTasks();
    final deps = task.dependencyIds;
    if (deps != null && liveTasks != null) {
      final ids = liveTasks.map((t) => t.id).toSet();
      for (final raw in deps) {
        final id = raw.trim();
        if (id.isEmpty) continue;
        if (id == task.id) {
          problems.add('dependencyIds points at the task itself');
        } else if (!ids.contains(id)) {
          problems.add('dependencyIds references a missing task "$id"');
        }
      }
    }

    return problems;
  }

  static Iterable<Task>? _liveTasks() {
    if (!Hive.isBoxOpen('tasks')) return null;
    return Hive.box<Task>('tasks').values;
  }
}

/// Progress rollups that reuse the existing task records.
abstract final class TaskflowProgress {
  /// Progress across every task assigned to [listId].
  static ({int done, int total}) forList(
    String listId, [
    Iterable<Task>? tasks,
  ]) {
    final clean = listId.trim();
    if (clean.isEmpty) return (done: 0, total: 0);
    final scoped = (tasks ?? _productionTasks()).where(
      (task) => (task.listId?.trim() ?? '') == clean,
    );
    final total = scoped.length;
    final done = scoped.where((task) => task.isCompleted).length;
    return (done: done, total: total);
  }

  /// Progress across direct subtasks of [parentId].
  static ({int done, int total}) forSubtasks(
    String parentId, [
    Iterable<Task>? tasks,
  ]) {
    final clean = parentId.trim();
    if (clean.isEmpty) return (done: 0, total: 0);
    final scoped = (tasks ?? _productionTasks()).where(
      (task) => (task.parentId?.trim() ?? '') == clean,
    );
    final total = scoped.length;
    final done = scoped.where((task) => task.isCompleted).length;
    return (done: done, total: total);
  }

  static Iterable<Task> _productionTasks() {
    if (!Hive.isBoxOpen('tasks')) return const <Task>[];
    return Hive.box<Task>('tasks').values;
  }
}
