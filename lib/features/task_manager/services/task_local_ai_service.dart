/// Phase 7 local intelligence: offline parsing and planning suggestions
/// built on the existing TaskBrain/Bengali-Banglish parser. Suggestions
/// never mutate records; the user accepts changes explicitly through
/// TaskOperations.
library;

import '../../../../models/task.dart';
import '../../../../services/task_brain.dart';
import 'task_dependency_service.dart';

enum ParseConfidence { confident, uncertain, unknown }

class SmartParse {
  final String title;
  final DateTime? deadline;
  final int priority;
  final int? estimatedMinutes;
  final String? category;
  final List<String> tags;
  final ParseConfidence deadlineConfidence;
  final ParseConfidence priorityConfidence;

  const SmartParse({
    required this.title,
    required this.deadline,
    required this.priority,
    required this.estimatedMinutes,
    required this.category,
    required this.tags,
    required this.deadlineConfidence,
    required this.priorityConfidence,
  });
}

class PlannedTask {
  final Task task;
  final String reason;
  final bool blocked;

  const PlannedTask({
    required this.task,
    required this.reason,
    required this.blocked,
  });
}

abstract final class TaskLocalAiService {
  static const _bnDigits = {
    '০': '0',
    '১': '1',
    '২': '2',
    '৩': '3',
    '৪': '4',
    '৫': '5',
    '৬': '6',
    '৭': '7',
    '৮': '8',
    '৯': '9',
  };

  static String _ascii(String text) =>
      text.split('').map((ch) => _bnDigits[ch] ?? ch).join();

  /// Bengali/Banglish/English/mixed parsing with explicit confidence.
  /// Ambiguous input stays uncertain instead of being silently guessed.
  static SmartParse parse(String raw) {
    final text = raw.trim();
    final brain = TaskBrain.analyze(text);
    final ascii = _ascii(text.toLowerCase());

    int? estimated;
    final hours = RegExp(r'(\d+(?:\.\d+)?)\s*(ঘণ্টা|hour|hr)')
        .firstMatch(ascii);
    final minutes = RegExp(r'(\d+)\s*(মিনিট|minute|min)').firstMatch(ascii);
    if (hours != null) {
      estimated = ((double.tryParse(hours.group(1)!) ?? 0) * 60).round();
    } else if (minutes != null) {
      estimated = int.tryParse(minutes.group(1)!);
    }

    final tags = <String>[
      for (final match in RegExp(r'#([\w\u0980-\u09FF]+)').allMatches(text))
        match.group(1)!,
    ];

    var priority = brain?.priority ?? 1;
    var priorityConfidence = ParseConfidence.unknown;
    if (RegExp(r'জরুরি|urgent|high priority|গুরুত্বপূর্ণ').hasMatch(ascii)) {
      priority = 2;
      priorityConfidence = ParseConfidence.confident;
    } else if (RegExp(r'low priority|পরে হলেও|তাড়া নেই').hasMatch(ascii)) {
      priority = 0;
      priorityConfidence = ParseConfidence.confident;
    } else if (priority >= 2) {
      priorityConfidence = ParseConfidence.uncertain;
    }

    final deadline = brain?.deadline;
    final deadlineConfidence = deadline == null
        ? ParseConfidence.unknown
        : RegExp(
            r'কাল|আজ|tomorrow|today|শুক্রবার|সোমবার|মঙ্গলবার|বুধবার|বৃহস্পতিবার|শনিবার|রবিবার|next week|আগামী',
          ).hasMatch(ascii)
        ? ParseConfidence.confident
        : ParseConfidence.uncertain;

    return SmartParse(
      title: brain?.title ?? text,
      deadline: deadline,
      priority: priority.clamp(0, 2),
      estimatedMinutes: estimated,
      category: brain?.category,
      tags: tags,
      deadlineConfidence: deadlineConfidence,
      priorityConfidence: priorityConfidence,
    );
  }

  /// Suggested order for today with a human-readable reason per task.
  /// Blocked tasks are listed last and flagged, never scheduled first.
  static List<PlannedTask> dailyPlan(
    Iterable<Task> tasks, {
    DateTime? now,
    int availableMinutes = 480,
  }) {
    final at = now ?? DateTime.now();
    final open = tasks
        .where((t) => !t.isCompleted && !t.archived && t.parentId == null)
        .toList();
    final ordered = TaskDependencyService.topologicalOrder(open);

    int score(Task task) {
      var value = task.priority * 100;
      final deadline = task.deadline;
      if (deadline != null) {
        if (deadline.isBefore(at)) {
          value += 1000;
        } else if (deadline.difference(at).inHours <= 24) {
          value += 500;
        } else if (deadline.difference(at).inDays <= 7) {
          value += 200;
        }
      }
      if (TaskDependencyService.isBlocked(task, open)) value -= 5000;
      return value;
    }

    ordered.sort((a, b) => score(b).compareTo(score(a)));

    final plan = <PlannedTask>[];
    var used = 0;
    for (final task in ordered) {
      final blocked = TaskDependencyService.isBlocked(task, open);
      final estimate = task.estimatedMinutes > 0 ? task.estimatedMinutes : 30;
      final fits = used + estimate <= availableMinutes;
      if (!blocked && fits) used += estimate;
      plan.add(
        PlannedTask(
          task: task,
          blocked: blocked,
          reason: blocked
              ? 'আগের কাজ শেষ না হলে শুরু করা যাবে না'
              : task.deadline != null && task.deadline!.isBefore(at)
              ? 'ওভারডিউ — সবার আগে'
              : task.priority >= 2
              ? 'জরুরি অগ্রাধিকার'
              : fits
              ? 'আজকের সময়ের মধ্যে ধরে'
              : 'আজকের সময়ের বাইরে যেতে পারে',
        ),
      );
    }
    return plan;
  }

  static int workloadMinutes(Iterable<Task> tasks) => tasks
      .where((t) => !t.isCompleted && !t.archived)
      .fold(
        0,
        (sum, t) => sum + (t.estimatedMinutes > 0 ? t.estimatedMinutes : 30),
      );

  /// Possible duplicates by normalized title similarity.
  static List<(Task, Task)> possibleDuplicates(Iterable<Task> tasks) {
    String normalize(String title) => title
        .toLowerCase()
        .replaceAll(RegExp(r'[^\w\u0980-\u09FF ]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final open = tasks.where((t) => !t.isCompleted && !t.archived).toList();
    final out = <(Task, Task)>[];
    for (var i = 0; i < open.length; i++) {
      for (var j = i + 1; j < open.length; j++) {
        final a = normalize(open[i].title);
        final b = normalize(open[j].title);
        if (a.isEmpty || b.isEmpty) continue;
        if (a == b || a.contains(b) || b.contains(a)) {
          out.add((open[i], open[j]));
        }
      }
    }
    return out;
  }

  /// Tag suggestions from title keywords (suggestion only).
  static List<String> suggestTags(String title) {
    final text = title.toLowerCase();
    final out = <String>[];
    if (RegExp(r'video|ভিডিও|youtube|thumbnail|script').hasMatch(text)) {
      out.add('youtube');
    }
    if (RegExp(r'english|grammar|পড়া|study|exam|পরীক্ষা').hasMatch(text)) {
      out.add('study');
    }
    if (RegExp(r'বাজার|কেনা|shopping|market').hasMatch(text)) {
      out.add('shopping');
    }
    if (RegExp(r'নামাজ|কুরআন|দুআ|deen').hasMatch(text)) out.add('deen');
    return out;
  }
}
