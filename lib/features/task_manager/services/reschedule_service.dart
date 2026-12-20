import '../../../../models/task.dart';

/// Deterministic rescheduling proposal. No network, no silent mutation.
class RescheduleSuggestion {
  final DateTime date;
  final String reason;

  const RescheduleSuggestion({required this.date, required this.reason});
}

class RescheduleService {
  RescheduleService._();

  /// Suggests a new date for [task].
  ///
  /// When [dependencies] is supplied, an unfinished dependency with a deadline
  /// pushes the suggestion past that deadline so a task is not scheduled before
  /// the work it waits on. With no dependencies the legacy behaviour is kept
  /// exactly.
  static RescheduleSuggestion suggest(
    Task task, {
    DateTime? now,
    Iterable<Task> dependencies = const <Task>[],
  }) {
    final current = now ?? DateTime.now();
    final priorityDays = task.priority >= 2 ? 1 : (task.priority == 1 ? 2 : 3);

    DateTime atEvening(DateTime day) =>
        DateTime(day.year, day.month, day.day, 18, 0);

    var suggested = atEvening(current.add(Duration(days: priorityDays)));

    final pending = _unfinishedDependencies(task, dependencies);
    DateTime? blockingDeadline;
    for (final dependency in pending) {
      final deadline = dependency.deadline;
      if (deadline == null) continue;
      if (blockingDeadline == null || deadline.isAfter(blockingDeadline)) {
        blockingDeadline = deadline;
      }
    }
    if (blockingDeadline != null && !blockingDeadline.isBefore(suggested)) {
      suggested = atEvening(blockingDeadline.add(const Duration(days: 1)));
    }

    final deadline = task.deadline;
    if (deadline == null) {
      return RescheduleSuggestion(
        date: suggested,
        reason: pending.isEmpty
            ? 'ডেডলাইন নেই — অগ্রাধিকার অনুযায়ী $priorityDays দিন পরে সাজানো হলো'
            : 'ডেডলাইন নেই — ${pending.length}টি নির্ভরশীল কাজের পরে সাজানো হলো',
      );
    }
    if (deadline.isAfter(current)) {
      return RescheduleSuggestion(
        date: blockingDeadline != null && suggested.isAfter(deadline)
            ? suggested
            : deadline,
        reason: pending.isEmpty
            ? 'ডেডলাইন এখনো আছে — প্রয়োজন হলে সামান্য এগিয়ে নাও'
            : 'ডেডলাইন আছে — নির্ভরশীল কাজ শেষ হওয়ার পরেই সাজানো হলো',
      );
    }
    final overdueDays = current.difference(deadline).inDays.clamp(0, 365);
    return RescheduleSuggestion(
      date: suggested,
      reason: pending.isNotEmpty
          ? '$overdueDays দিন ওভারডিউ — নির্ভরশীল কাজের পরে নতুন করে সাজানো হলো'
          : overdueDays > 0
          ? '$overdueDays দিন ওভারডিউ — আজ থেকে নতুন করে সাজানো হলো'
          : 'ডেডলাইন পার হয়ে গেছে — নতুন তারিখ প্রস্তাব করা হলো',
    );
  }

  static List<Task> _unfinishedDependencies(
    Task task,
    Iterable<Task> dependencies,
  ) {
    final ids = (task.dependencyIds ?? const <String>[])
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty && id != task.id)
        .toSet();
    if (ids.isEmpty) return const [];
    return dependencies
        .where(
          (candidate) => ids.contains(candidate.id) && !candidate.isCompleted,
        )
        .toList();
  }
}
