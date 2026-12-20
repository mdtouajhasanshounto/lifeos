/// Phase 6 dependency graph helpers: blocking/blocked-by views, cycle
/// detection and dependency-aware ordering over existing Task records.
library;

import '../../../../models/task.dart';

abstract final class TaskDependencyService {
  static Map<String, Task> _byId(Iterable<Task> tasks) => {
    for (final task in tasks) task.id: task,
  };

  /// Tasks [task] waits for (its dependencyIds that still exist).
  static List<Task> blockedBy(Task task, Iterable<Task> tasks) {
    final byId = _byId(tasks);
    return [
      for (final id in task.dependencyIds ?? const <String>[])
        if (byId[id] != null) byId[id]!,
    ];
  }

  /// Tasks waiting for [task].
  static List<Task> blocking(Task task, Iterable<Task> tasks) => tasks
      .where((t) => (t.dependencyIds ?? const []).contains(task.id))
      .toList();

  /// True when [task] has an unfinished dependency.
  static bool isBlocked(Task task, Iterable<Task> tasks) =>
      blockedBy(task, tasks).any((dep) => !dep.isCompleted);

  /// Would making [taskId] depend on [dependencyIds] create a cycle?
  static bool wouldCreateCycle(
    String taskId,
    Iterable<String> dependencyIds,
    Iterable<Task> tasks,
  ) {
    final byId = _byId(tasks);
    final visited = <String>{};
    bool reaches(String current) {
      if (current == taskId) return true;
      if (!visited.add(current)) return false;
      final task = byId[current];
      if (task == null) return false;
      for (final dep in task.dependencyIds ?? const <String>[]) {
        if (reaches(dep)) return true;
      }
      return false;
    }

    for (final dep in dependencyIds) {
      visited.clear();
      if (dep == taskId || reaches(dep)) return true;
    }
    return false;
  }

  /// Dependency-safe order: dependencies before dependents where possible.
  /// Tasks in a pre-existing cycle keep their relative order at the end.
  static List<Task> topologicalOrder(Iterable<Task> tasks) {
    final list = tasks.toList();
    final byId = _byId(list);
    final out = <Task>[];
    final state = <String, int>{}; // 1 = visiting, 2 = done

    void visit(Task task) {
      if (state[task.id] != null) return;
      state[task.id] = 1;
      for (final depId in task.dependencyIds ?? const <String>[]) {
        final dep = byId[depId];
        if (dep != null && state[dep.id] != 1) visit(dep);
      }
      state[task.id] = 2;
      out.add(task);
    }

    for (final task in list) {
      visit(task);
    }
    return out;
  }
}
