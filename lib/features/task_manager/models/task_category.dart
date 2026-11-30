import 'package:flutter/material.dart';

import 'task_field.dart';

/// Built-in task categories and their category-specific fields.
///
/// Keys intentionally match the strings already produced by
/// `services/task_brain.dart` (`Study`, `Shopping`, `Health`, `Work`, `Home`)
/// so existing task records keep working without a data migration. Custom
/// category names are stored verbatim on `Task.category`.
class TaskCategoryCatalog {
  TaskCategoryCatalog._();

  static const study = 'Study';
  static const development = 'Development';
  static const reading = 'Reading';
  static const exercise = 'Exercise';
  static const shopping = 'Shopping';
  static const health = 'Health';
  static const work = 'Work';
  static const home = 'Home';
  static const deen = 'Deen';
  static const entertainment = 'Entertainment';
  static const personal = 'Personal';
  static const other = 'Other';

  static const builtInKeys = <String>[
    study,
    development,
    reading,
    exercise,
    shopping,
    health,
    work,
    home,
    deen,
    entertainment,
    personal,
    other,
  ];

  static const _builtIns = <TaskCategorySpec>[
    TaskCategorySpec(
      key: study,
      label: 'পড়াশোনা',
      emoji: '📚',
      iconKey: 'study',
      fields: [
        TaskFieldSpec(
          key: 'subject',
          label: 'বিষয়',
          required: true,
          hint: 'যেমন: English Grammar',
        ),
        TaskFieldSpec(key: 'chapter', label: 'অধ্যায়'),
        TaskFieldSpec(key: 'lesson', label: 'পাঠ'),
        TaskFieldSpec(
          key: 'study_minutes',
          label: 'পড়ার সময় (মিনিট)',
          type: TaskFieldType.duration,
        ),
      ],
    ),
    TaskCategorySpec(
      key: development,
      label: 'ডেভেলপমেন্ট',
      emoji: '💻',
      iconKey: 'code',
      fields: [
        TaskFieldSpec(
          key: 'project',
          label: 'প্রজেক্ট',
          required: true,
          hint: 'যেমন: LifeOS',
        ),
        TaskFieldSpec(key: 'feature', label: 'ফিচার'),
        TaskFieldSpec(key: 'milestone', label: 'মাইলস্টোন'),
        TaskFieldSpec(
          key: 'build_minutes',
          label: 'কোডিং সময় (মিনিট)',
          type: TaskFieldType.duration,
        ),
      ],
    ),
    TaskCategorySpec(
      key: reading,
      label: 'পড়া',
      emoji: '📖',
      iconKey: 'book',
      fields: [
        TaskFieldSpec(
          key: 'book',
          label: 'বই',
          required: true,
          hint: 'যেমন: সিরাতুন নবী',
        ),
        TaskFieldSpec(
          key: 'page_target',
          label: 'পৃষ্ঠা লক্ষ্য',
          type: TaskFieldType.number,
        ),
        TaskFieldSpec(
          key: 'reading_minutes',
          label: 'পড়ার সময় (মিনিট)',
          type: TaskFieldType.duration,
        ),
      ],
    ),
    TaskCategorySpec(
      key: exercise,
      label: 'ব্যায়াম',
      emoji: '🏋️',
      iconKey: 'fitness',
      fields: [
        TaskFieldSpec(
          key: 'activity',
          label: 'অ্যাক্টিভিটি',
          required: true,
          hint: 'যেমন: দৌড় / পুশ-আপ',
        ),
        TaskFieldSpec(key: 'sets', label: 'সেট', type: TaskFieldType.number),
        TaskFieldSpec(key: 'reps', label: 'রেপ', type: TaskFieldType.number),
        TaskFieldSpec(
          key: 'exercise_minutes',
          label: 'সময় (মিনিট)',
          type: TaskFieldType.duration,
        ),
      ],
    ),
    TaskCategorySpec(
      key: shopping,
      label: 'বাজার',
      emoji: '🛒',
      iconKey: 'shopping',
      fields: [
        TaskFieldSpec(key: 'store', label: 'দোকান / জায়গা'),
        TaskFieldSpec(
          key: 'budget',
          label: 'বাজেট (৳)',
          type: TaskFieldType.number,
        ),
      ],
    ),
    TaskCategorySpec(
      key: health,
      label: 'স্বাস্থ্য',
      emoji: '💊',
      iconKey: 'health',
      fields: [
        TaskFieldSpec(key: 'doctor', label: 'ডাক্তার'),
        TaskFieldSpec(key: 'medicine', label: 'ওষুধ'),
        TaskFieldSpec(key: 'appointment_type', label: 'অ্যাপয়েন্টমেন্টের ধরন'),
      ],
    ),
    TaskCategorySpec(
      key: work,
      label: 'কাজ',
      emoji: '💼',
      iconKey: 'work',
      fields: [
        TaskFieldSpec(key: 'project', label: 'প্রজেক্ট / অফিস'),
        TaskFieldSpec(key: 'client', label: 'ক্লায়েন্ট'),
        TaskFieldSpec(key: 'meeting_link', label: 'মিটিং লিংক'),
      ],
    ),
    TaskCategorySpec(
      key: home,
      label: 'ঘর',
      emoji: '🏠',
      iconKey: 'home',
      fields: [
        TaskFieldSpec(key: 'area', label: 'কোন ঘর / জায়গা'),
        TaskFieldSpec(key: 'chore_type', label: 'কাজের ধরন'),
      ],
    ),
    TaskCategorySpec(
      key: deen,
      label: 'দ্বীন',
      emoji: '🕌',
      iconKey: 'deen',
      fields: [
        TaskFieldSpec(
          key: 'activity_type',
          label: 'ইবাদতের ধরন',
          required: true,
          type: TaskFieldType.choice,
          choices: ['কুরআন পাঠ', 'দুআ', 'সালাহ', 'হাদিস', 'যিকর', 'অন্যান্য'],
        ),
        TaskFieldSpec(key: 'target', label: 'লক্ষ্য', hint: 'যেমন: ১ পারা'),
        TaskFieldSpec(key: 'surah', label: 'সূরা'),
      ],
    ),
    TaskCategorySpec(
      key: entertainment,
      label: 'বিনোদন',
      emoji: '🎬',
      iconKey: 'movie',
      fields: [
        TaskFieldSpec(key: 'title_name', label: 'নাম'),
        TaskFieldSpec(key: 'platform', label: 'প্ল্যাটফর্ম'),
        TaskFieldSpec(
          key: 'episodes',
          label: 'এপিসোড',
          type: TaskFieldType.number,
        ),
      ],
    ),
    TaskCategorySpec(
      key: personal,
      label: 'ব্যক্তিগত',
      emoji: '🌿',
      iconKey: 'personal',
    ),
    TaskCategorySpec(
      key: other,
      label: 'অন্যান্য',
      emoji: '📌',
      iconKey: 'task',
    ),
  ];

  static const _custom = TaskCategorySpec(
    key: 'Custom',
    label: 'কাস্টম',
    emoji: '✨',
    iconKey: 'custom',
    builtIn: false,
  );

  static List<TaskCategorySpec> get all => List.unmodifiable(_builtIns);

  /// Resolves a stored category string (built-in key, Bengali label or a
  /// user-authored custom name) to a spec. Unknown values become "Other".
  static TaskCategorySpec resolve(String? raw) {
    final value = (raw ?? '').trim();
    if (value.isEmpty) return _builtIns.last;
    for (final spec in _builtIns) {
      if (spec.key.toLowerCase() == value.toLowerCase() ||
          spec.label == value) {
        return spec;
      }
    }
    return custom(value);
  }

  /// A custom category keeps the user's own name so no data is rewritten.
  static TaskCategorySpec custom(String name) {
    final clean = name.trim();
    if (clean.isEmpty) return _builtIns.last;
    return TaskCategorySpec(
      key: clean,
      label: clean,
      emoji: _custom.emoji,
      iconKey: _custom.iconKey,
      builtIn: false,
    );
  }

  static bool isBuiltIn(String? raw) {
    final value = (raw ?? '').trim().toLowerCase();
    return builtInKeys.any((k) => k.toLowerCase() == value);
  }

  static String labelOf(String? raw) => resolve(raw).label;

  static String emojiOf(String? raw) => resolve(raw).emoji;

  static IconData iconOf(String? raw) => iconForKey(resolve(raw).iconKey);

  static IconData iconForKey(String key) {
    return switch (key) {
      'study' => Icons.menu_book_rounded,
      'code' => Icons.code_rounded,
      'book' => Icons.auto_stories_rounded,
      'fitness' => Icons.fitness_center_rounded,
      'shopping' => Icons.shopping_bag_rounded,
      'health' => Icons.medical_services_rounded,
      'work' => Icons.work_rounded,
      'home' => Icons.home_rounded,
      'deen' => Icons.mosque_rounded,
      'movie' => Icons.movie_rounded,
      'personal' => Icons.spa_rounded,
      'custom' => Icons.auto_awesome_rounded,
      _ => Icons.task_alt_rounded,
    };
  }

  static List<TaskFieldSpec> fieldsOf(String? raw) => resolve(raw).fields;

  /// Existing task categories plus a user's custom value (deduplicated).
  static List<TaskCategorySpec> withCurrent(String? current) {
    final list = [..._builtIns];
    final value = (current ?? '').trim();
    if (value.isNotEmpty && !isBuiltIn(value)) {
      list.add(custom(value));
    }
    return list;
  }
}
