/// Phase 4 presentation logic for Calendar and Kanban.
///
/// Both views are read/interaction layers over the existing [Task] records:
/// no new database, repository or persistent field is introduced. Grouping,
/// column mapping and filtering live here as pure functions so they can be
/// tested without a widget tree, and every mutation still goes through
/// `TaskOperations`.
library;

import '../../../../models/task.dart';
import '../models/taskflow_models.dart';
import 'task_operations.dart';
import 'taskflow_workspace_service.dart';

/// Filter state shared by the Calendar and Kanban views.
class TaskflowFilter {
  final String query;
  final String? listId;
  final String? projectId;
  final int? priority;
  final String? status;
  final String? tag;
  final bool overdueOnly;
  final bool completedOnly;
  final DateTime? from;
  final DateTime? to;

  const TaskflowFilter({
    this.query = '',
    this.listId,
    this.projectId,
    this.priority,
    this.status,
    this.tag,
    this.overdueOnly = false,
    this.completedOnly = false,
    this.from,
    this.to,
  });

  bool get isActive =>
      query.trim().isNotEmpty ||
      listId != null ||
      projectId != null ||
      priority != null ||
      status != null ||
      tag != null ||
      overdueOnly ||
      completedOnly ||
      from != null ||
      to != null;

  TaskflowFilter copyWith({
    String? query,
    String? listId,
    bool clearList = false,
    String? projectId,
    bool clearProject = false,
    int? priority,
    bool clearPriority = false,
    String? status,
    bool clearStatus = false,
    String? tag,
    bool clearTag = false,
    bool? overdueOnly,
    bool? completedOnly,
    DateTime? from,
    DateTime? to,
    bool clearRange = false,
  }) {
    return TaskflowFilter(
      query: query ?? this.query,
      listId: clearList ? null : (listId ?? this.listId),
      projectId: clearProject ? null : (projectId ?? this.projectId),
      priority: clearPriority ? null : (priority ?? this.priority),
      status: clearStatus ? null : (status ?? this.status),
      tag: clearTag ? null : (tag ?? this.tag),
      overdueOnly: overdueOnly ?? this.overdueOnly,
      completedOnly: completedOnly ?? this.completedOnly,
      from: clearRange ? null : (from ?? this.from),
      to: clearRange ? null : (to ?? this.to),
    );
  }
}

/// ক্যালেন্ডারের দিনের নিচের রঙিন বিন্দুর অর্থ।
enum TaskDayDot { overdue, urgentOrToday, done, upcoming }

abstract final class TaskflowBoard {
  /// Kanban columns in display order. `blocked` is an existing Taskflow
  /// status, so it gets its own column instead of being folded into
  /// In Progress and losing information.
  static const columns = <String>[
    TaskOperations.statusTodo,
    TaskOperations.statusInProgress,
    TaskOperations.statusBlocked,
    TaskOperations.statusDone,
  ];

  static String columnLabel(String status) => switch (status) {
    TaskOperations.statusInProgress => 'চলছে',
    TaskOperations.statusBlocked => 'আটকে',
    TaskOperations.statusDone => 'শেষ',
    _ => 'বাকি',
  };

  /// The column a task belongs to. Completion wins over a stale status so a
  /// finished task always lands in Done.
  static String columnOf(Task task) {
    if (task.isCompleted) return TaskOperations.statusDone;
    return switch (task.status?.trim()) {
      TaskOperations.statusInProgress => TaskOperations.statusInProgress,
      TaskOperations.statusBlocked => TaskOperations.statusBlocked,
      _ => TaskOperations.statusTodo,
    };
  }

  static Map<String, List<Task>> kanban(Iterable<Task> tasks) {
    final out = <String, List<Task>>{
      for (final column in columns) column: <Task>[],
    };
    for (final task in tasks) {
      if (task.archived) continue;
      out[columnOf(task)]!.add(task);
    }
    for (final list in out.values) {
      list.sort(_byDeadlineThenPriority);
    }
    return out;
  }

  /// Local calendar day key (year-month-day) for grouping by deadline.
  static DateTime dayKey(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  static bool isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// Tasks grouped by their deadline's local day. Tasks without a deadline
  /// are returned separately and never given an invented date.
  static ({Map<DateTime, List<Task>> byDay, List<Task> noDeadline}) calendar(
    Iterable<Task> tasks,
  ) {
    final byDay = <DateTime, List<Task>>{};
    final noDeadline = <Task>[];
    for (final task in tasks) {
      if (task.archived) continue;
      final deadline = task.deadline;
      if (deadline == null) {
        noDeadline.add(task);
      } else {
        byDay.putIfAbsent(dayKey(deadline), () => <Task>[]).add(task);
      }
    }
    for (final list in byDay.values) {
      list.sort(_byDeadlineThenPriority);
    }
    noDeadline.sort(_byDeadlineThenPriority);
    return (byDay: byDay, noDeadline: noDeadline);
  }

  static List<Task> tasksOnDay(Iterable<Task> tasks, DateTime day) {
    final key = dayKey(day);
    return tasks
        .where(
          (task) =>
              !task.archived &&
              task.deadline != null &&
              dayKey(task.deadline!) == key,
        )
        .toList()
      ..sort(_byDeadlineThenPriority);
  }

  /// Monday-first week containing [day] (local time).
  static List<DateTime> weekOf(DateTime day) {
    final key = dayKey(day);
    final monday = key.subtract(Duration(days: key.weekday - 1));
    return [for (var i = 0; i < 7; i++) monday.add(Duration(days: i))];
  }

  /// Six Monday-first weeks covering [month], including spill-over days.
  static List<DateTime> monthGrid(DateTime month) {
    final first = DateTime(month.year, month.month, 1);
    final start = first.subtract(Duration(days: first.weekday - 1));
    return [for (var i = 0; i < 42; i++) start.add(Duration(days: i))];
  }

  static bool isOverdue(Task task, {DateTime? now}) {
    final deadline = task.deadline;
    if (deadline == null || task.isCompleted || task.archived) return false;
    return deadline.isBefore(now ?? DateTime.now());
  }

  /// Applies [filter] without modifying any record. [projects] is only used
  /// to resolve a project filter to its linked lists.
  static List<Task> applyFilter(
    Iterable<Task> tasks,
    TaskflowFilter filter, {
    List<Project> projects = const [],
    DateTime? now,
  }) {
    Set<String>? projectListIds;
    if (filter.projectId != null) {
      for (final project in projects) {
        if (project.id == filter.projectId) {
          projectListIds = TaskflowWorkspace.projectListIds(project).toSet();
          break;
        }
      }
      projectListIds ??= const <String>{};
    }
    final query = filter.query.trim().toLowerCase();
    return tasks.where((task) {
      if (task.archived) return false;
      if (query.isNotEmpty &&
          !task.title.toLowerCase().contains(query) &&
          !(task.description ?? '').toLowerCase().contains(query)) {
        return false;
      }
      if (filter.listId != null && task.listId?.trim() != filter.listId) {
        return false;
      }
      if (projectListIds != null &&
          !projectListIds.contains(task.listId?.trim() ?? '')) {
        return false;
      }
      if (filter.priority != null && task.priority != filter.priority) {
        return false;
      }
      if (filter.status != null && columnOf(task) != filter.status) {
        return false;
      }
      if (filter.tag != null &&
          !(task.tags ?? const <String>[]).any(
            (tag) => tag.toLowerCase() == filter.tag!.toLowerCase(),
          )) {
        return false;
      }
      if (filter.overdueOnly && !isOverdue(task, now: now)) return false;
      if (filter.completedOnly && !task.isCompleted) return false;
      if (filter.from != null || filter.to != null) {
        final deadline = task.deadline;
        if (deadline == null) return false;
        if (filter.from != null &&
            dayKey(deadline).isBefore(dayKey(filter.from!))) {
          return false;
        }
        if (filter.to != null && dayKey(deadline).isAfter(dayKey(filter.to!))) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  /// আজ view-র তিন ভাগ: মেয়াদ পেরিয়েছে / আজ / শেষ হয়েছে।
  ///
  /// - মেয়াদ পেরিয়েছে: আজকের আগের deadline, এখনো বাকি।
  /// - আজ: আজকের deadline অথবা deadline-ই নেই (ঝটপট যোগ করা কাজ যেন
  ///   হারিয়ে না যায়), এখনো বাকি।
  /// - শেষ হয়েছে: আজ শেষ করা কাজ (completedAt আজ; পুরোনো রেকর্ডে
  ///   completedAt না থাকলে আজকের deadline-ওয়ালা শেষ কাজ)।
  /// আর্কাইভ করা কাজ কোনো ভাগেই আসে না। ভবিষ্যতের কাজ আজ view-তে নয় —
  /// সেগুলো ক্যালেন্ডার/সব কাজে থাকে।
  static ({List<Task> overdue, List<Task> today, List<Task> doneToday})
  todayGroups(Iterable<Task> tasks, {DateTime? now}) {
    final at = now ?? DateTime.now();
    final start = dayKey(at);
    final end = start.add(const Duration(days: 1));
    final overdue = <Task>[];
    final today = <Task>[];
    final done = <Task>[];
    for (final task in tasks) {
      if (task.archived) continue;
      final deadline = task.deadline;
      if (task.isCompleted) {
        final completedAt = task.completedAt;
        final doneToday = completedAt != null
            ? !completedAt.isBefore(start) && completedAt.isBefore(end)
            : deadline != null &&
                  !deadline.isBefore(start) &&
                  deadline.isBefore(end);
        if (doneToday) done.add(task);
        continue;
      }
      if (deadline == null) {
        today.add(task);
      } else if (deadline.isBefore(start)) {
        overdue.add(task);
      } else if (deadline.isBefore(end)) {
        today.add(task);
      }
    }
    int byPriorityThenDeadline(Task a, Task b) {
      final byPriority = b.priority.compareTo(a.priority);
      if (byPriority != 0) return byPriority;
      return _byDeadlineThenPriority(a, b);
    }

    overdue.sort(byPriorityThenDeadline);
    today.sort(byPriorityThenDeadline);
    done.sort((a, b) {
      final ac = a.completedAt ?? a.deadline ?? a.createdAt;
      final bc = b.completedAt ?? b.deadline ?? b.createdAt;
      return bc.compareTo(ac);
    });
    return (overdue: overdue, today: today, doneToday: done);
  }

  /// ক্যালেন্ডারের এক দিনের রঙিন বিন্দুগুলো (ক্রম: লাল, সোনালি, সবুজ, নীল)।
  ///
  /// - লাল ([TaskDayDot.overdue]): আগের দিনের বাকি কাজ।
  /// - সোনালি ([TaskDayDot.urgentOrToday]): আজকের বাকি কাজ, অথবা
  ///   আজ/সামনের জরুরি (priority ≥ 2) বাকি কাজ।
  /// - সবুজ ([TaskDayDot.done]): শেষ করা কাজ আছে।
  /// - নীল ([TaskDayDot.upcoming]): সামনের দিনের বাকি কাজ।
  static List<TaskDayDot> dayDots(
    Iterable<Task> tasksOnDay,
    DateTime day, {
    DateTime? now,
  }) {
    final today = dayKey(now ?? DateTime.now());
    final key = dayKey(day);
    var overdue = false;
    var urgentOrToday = false;
    var done = false;
    var upcoming = false;
    for (final task in tasksOnDay) {
      if (task.archived) continue;
      if (task.isCompleted) {
        done = true;
        continue;
      }
      if (key.isBefore(today)) {
        overdue = true;
      } else if (key == today) {
        urgentOrToday = true;
      } else {
        upcoming = true;
        if (task.priority >= 2) urgentOrToday = true;
      }
    }
    return [
      if (overdue) TaskDayDot.overdue,
      if (urgentOrToday) TaskDayDot.urgentOrToday,
      if (done) TaskDayDot.done,
      if (upcoming) TaskDayDot.upcoming,
    ];
  }

  static int _byDeadlineThenPriority(Task a, Task b) {
    final ad = a.deadline;
    final bd = b.deadline;
    if (ad != null && bd != null) {
      final byDeadline = ad.compareTo(bd);
      if (byDeadline != 0) return byDeadline;
    } else if (ad != null) {
      return -1;
    } else if (bd != null) {
      return 1;
    }
    final byPriority = b.priority.compareTo(a.priority);
    if (byPriority != 0) return byPriority;
    return a.title.toLowerCase().compareTo(b.title.toLowerCase());
  }
}
