/// ঝটপট লেখা থেকে কাজ বানানোর একটাই পথ — আজ view-র উপরের field আর
/// দ্রুত ক্যাপচার sheet দুটোই এটা ব্যবহার করে, যাতে বাংলা parser-এর
/// আচরণ দুই জায়গায় আলাদা না হয়।
library;

import '../../../../models/task.dart';
import '../../../../services/command_parser.dart';
import '../../../../services/task_brain.dart';
import '../repositories/task_cover_repository.dart';
import '../repositories/task_profile_repository.dart';
import 'task_operations.dart';

/// Parser যা বুঝল — UI চাইলে যোগ করার আগে দেখাতে পারে, test-এ যাচাই হয়।
class QuickTaskParse {
  final String title;
  final DateTime? deadline;
  final int priority;
  final String? category;
  final Recurrence? recurrence;
  final double? expectedCost;
  final List<TaskItem> items;

  /// লেখা থেকে সত্যিই কিছু বের হয়েছে কিনা (শুধু নাম নয়)।
  final bool parsed;

  const QuickTaskParse({
    required this.title,
    required this.deadline,
    required this.priority,
    required this.category,
    required this.recurrence,
    required this.expectedCost,
    required this.items,
    required this.parsed,
  });
}

abstract final class TaskQuickParse {
  /// "কাল সকালে জরুরি বাজার" → deadline কাল সকাল ৯টা, priority জরুরি,
  /// category বাজার-জাতীয় — বিদ্যমান [TaskBrain] parser দিয়েই, তার ওপরে
  /// বাংলা তারিখের শব্দের সংশোধন (নিচে দেখো)।
  static QuickTaskParse parse(String raw) {
    final text = raw.trim();
    final brain = TaskBrain.analyze(text);
    if (brain == null) {
      return QuickTaskParse(
        title: text,
        deadline: null,
        priority: 1,
        category: null,
        recurrence: null,
        expectedCost: null,
        items: const [],
        parsed: false,
      );
    }
    final deadline = _explicitDeadline(text, brain.deadline);
    final parsed =
        deadline != null ||
        brain.recurrence != null ||
        brain.priority >= 2 ||
        brain.category != null ||
        brain.items.isNotEmpty ||
        brain.expectedCost != null;
    return QuickTaskParse(
      title: _cleanTitle(brain.title.trim().isNotEmpty ? brain.title : text),
      deadline: deadline,
      priority: CommandParser.exportPriority(brain.priority),
      category: brain.category,
      recurrence: brain.recurrence,
      expectedCost: brain.expectedCost,
      items: brain.items,
      parsed: parsed,
    );
  }

  /// [CommandParser.parseDeadline] সবসময় একটা তারিখ ফেরত দেয় (আজ সন্ধ্যা
  /// ৬টা default) আর বাংলা "কাল\b" word-boundary-তে ধরা পড়ে না — তাই
  /// ঝটপট লেখায় তারিখের শব্দ নিজে যাচাই করা হয়:
  /// - তারিখ/সময়ের শব্দই না থাকলে deadline নেই (ভুয়া তারিখ বসানো হয় না;
  ///   কাজটা আজ view-তে deadline-ছাড়া হিসেবেই দেখাবে)।
  /// - "কাল/আগামীকাল" থাকলে সত্যিই আগামীকাল, "সকালে" থাকলে সকাল ৯টা
  ///   (দুপুর ১টা, বিকাল ৪টা, সন্ধ্যা ৭টা, রাত ৯টা, ভোর ৬টা) — ঘড়ির
  ///   সময় লেখা থাকলে সেটাই জেতে।
  static DateTime? _explicitDeadline(String text, DateTime? brainDeadline) {
    final lower = text.toLowerCase();
    final tomorrow = RegExp(r'আগামীকাল|(^|\s)কাল(কে)?(\s|$)|\btomorrow\b')
        .hasMatch(lower);
    final todayWord = RegExp(r'(^|\s)আজ(কে)?(\s|$)|\btoday\b').hasMatch(lower);
    final weekday = RegExp(
      r'রবিবার|সোমবার|মঙ্গলবার|বুধবার|বৃহস্পতিবার|শুক্রবার|শনিবার|'
      r'\b(sunday|monday|tuesday|wednesday|thursday|friday|saturday)\b',
    ).hasMatch(lower);
    final clockTime = RegExp(r'\d{1,2}(:\d{2})?\s*(am|pm|টা)').hasMatch(
      lower.replaceAllMapped(
        RegExp(r'[০-৯]'),
        (m) => '${'০১২৩৪৫৬৭৮৯'.indexOf(m.group(0)!)}',
      ),
    );
    final int? dayPartHour = lower.contains('ভোর')
        ? 6
        : (lower.contains('সকাল') || lower.contains('morning'))
        ? 9
        : lower.contains('দুপুর')
        ? 13
        : lower.contains('বিকাল')
        ? 16
        : lower.contains('সন্ধ্যা')
        ? 19
        : (lower.contains('রাত') || lower.contains('night'))
        ? 21
        : null;

    if (!tomorrow &&
        !todayWord &&
        !weekday &&
        !clockTime &&
        dayPartHour == null) {
      return null;
    }
    final now = DateTime.now();
    var base = brainDeadline ?? now;
    if (tomorrow) {
      final tomorrowDate = now.add(const Duration(days: 1));
      // brain আজকের তারিখ দিয়ে থাকলে আগামীকালে সরাও; weekday হিসাব
      // ইতিমধ্যে সামনে থাকলে সেটাই রাখো।
      if (base.year == now.year &&
          base.month == now.month &&
          base.day == now.day) {
        base = DateTime(
          tomorrowDate.year,
          tomorrowDate.month,
          tomorrowDate.day,
          base.hour,
          base.minute,
        );
      }
    } else if (todayWord && !weekday) {
      base = DateTime(now.year, now.month, now.day, base.hour, base.minute);
    }
    if (dayPartHour != null && !clockTime) {
      base = DateTime(base.year, base.month, base.day, dayPartHour);
    }
    return base;
  }

  /// তারিখ/সময়ের শব্দ নাম থেকে সরায় ("কাল সকালে বাজার" → "বাজার")।
  /// সরালে নাম খালি হয়ে গেলে আসল নামই থাকে।
  static String _cleanTitle(String title) {
    const dateWords = {
      'কাল',
      'কালকে',
      'আগামীকাল',
      'আজ',
      'আজকে',
      'সকালে',
      'সকাল',
      'দুপুরে',
      'দুপুর',
      'বিকালে',
      'বিকাল',
      'সন্ধ্যায়',
      'সন্ধ্যা',
      'রাতে',
      'রাত',
      'ভোরে',
      'ভোর',
      'tomorrow',
      'today',
      'morning',
      'night',
    };
    final kept = title
        .split(RegExp(r'\s+'))
        .where((word) => !dateWords.contains(word.toLowerCase()))
        .toList();
    final cleaned = kept.join(' ').trim();
    return cleaned.isEmpty ? title.trim() : cleaned;
  }

  /// লেখা parse করে কাজ তৈরি করে। হাতে বাছা মান (sheet-এর chip/তারিখ)
  /// parser-এর ওপরে জেতে — আগের quick capture-এর নিয়মই রাখা হলো।
  static Future<Task> createFromText(
    String raw, {
    String? description,
    int? priorityOverride,
    DateTime? deadlineOverride,
    String? categoryOverride,
    String historyDetail = 'ঝটপট লেখা থেকে যোগ হলো',
  }) async {
    final parsed = parse(raw);
    final category = categoryOverride ?? parsed.category;
    final task = await TaskOperations.createTask(
      title: parsed.title,
      description: (description == null || description.trim().isEmpty)
          ? null
          : description.trim(),
      priority: priorityOverride ?? parsed.priority,
      deadline: deadlineOverride ?? parsed.deadline,
      category: category,
      recurrence: parsed.recurrence?.toMap(),
      expectedCost: parsed.expectedCost,
      items: parsed.items,
      historyDetail: historyDetail,
    );
    // Deterministic cover config is not written here; auto mode is the
    // default and needs no row at all.
    final profile = TaskProfileRepository.get(task.id);
    profile.fieldsCategory = category;
    await TaskProfileRepository.put(profile);
    await TaskCoverRepository.delete(task.id);
    return task;
  }
}
