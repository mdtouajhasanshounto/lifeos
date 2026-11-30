import '../../../../models/task.dart';

/// Deterministic rescheduling proposal. No network, no silent mutation.
class RescheduleSuggestion {
  final DateTime date;
  final String reason;

  const RescheduleSuggestion({required this.date, required this.reason});
}

class RescheduleService {
  RescheduleService._();

  static RescheduleSuggestion suggest(Task task, {DateTime? now}) {
    final current = now ?? DateTime.now();
    final priorityDays = task.priority >= 2 ? 1 : (task.priority == 1 ? 2 : 3);
    final deadline = task.deadline;

    DateTime atEvening(DateTime day) =>
        DateTime(day.year, day.month, day.day, 18, 0);

    final suggested = atEvening(current.add(Duration(days: priorityDays)));
    if (deadline == null) {
      return RescheduleSuggestion(
        date: suggested,
        reason:
            'ডেডলাইন নেই — অগ্রাধিকার অনুযায়ী $priorityDays দিন পরে সাজানো হলো',
      );
    }
    if (deadline.isAfter(current)) {
      return RescheduleSuggestion(
        date: deadline,
        reason: 'ডেডলাইন এখনো আছে — প্রয়োজন হলে সামান্য এগিয়ে নাও',
      );
    }
    final overdueDays = current.difference(deadline).inDays.clamp(0, 365);
    return RescheduleSuggestion(
      date: suggested,
      reason: overdueDays > 0
          ? '$overdueDays দিন ওভারডিউ — আজ থেকে নতুন করে সাজানো হলো'
          : 'ডেডলাইন পার হয়ে গেছে — নতুন তারিখ প্রস্তাব করা হলো',
    );
  }
}
