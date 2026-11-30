import '../../../../models/task.dart';
import '../models/task_category.dart';
import '../models/task_cover_config.dart';

/// A fully local, lightweight cover design (no network, no large assets).
class TaskCoverStyle {
  final String key;
  final String label;
  final String iconKey;
  final int startColor;
  final int endColor;
  final int accentColor;

  const TaskCoverStyle({
    required this.key,
    required this.label,
    required this.iconKey,
    required this.startColor,
    required this.endColor,
    required this.accentColor,
  });
}

/// Deterministic cover selection.
///
/// Priority: user custom image (handled by the widget) -> saved style ->
/// category art -> title keyword art -> generic fallback. The same title and
/// category always map to the same palette, so covers never shuffle randomly.
class TaskCoverService {
  TaskCoverService._();

  static const _palettes = <_Palette>[
    _Palette(0xFF1B1035, 0xFF6D28D9, 0xFFB388FF, 'নিওন ভায়োলেট'),
    _Palette(0xFF0B1F2A, 0xFF0E7490, 0xFF67E8F9, 'ডিপ ওশান'),
    _Palette(0xFF2B0F1A, 0xFF9F1239, 0xFFFF5470, 'রুবি রোজ'),
    _Palette(0xFF13210F, 0xFF3F6212, 0xFFA3E635, 'ফরেস্ট ফ্রেশ'),
    _Palette(0xFF241606, 0xFF92400E, 0xFFFFC400, 'গোল্ডেন আওয়ার'),
    _Palette(0xFF120F2E, 0xFF1E3A8A, 0xFF93C5FD, 'মিডনাইট ব্লু'),
    _Palette(0xFF0D1B1E, 0xFF115E59, 0xFF99F6E4, 'টিল গ্লো'),
  ];

  /// Resolves the style that should be rendered for [task].
  ///
  /// A saved [TaskCoverConfig.styleKey] wins over automatic selection; an
  /// unknown/expired key falls back to auto instead of showing an empty cover.
  static TaskCoverStyle styleFor(Task task, TaskCoverConfig? config) {
    final options = stylesFor(task);
    final savedKey = config?.mode == TaskCoverConfig.modeStyle
        ? config?.styleKey
        : null;
    if (savedKey != null) {
      for (final style in options) {
        if (style.key == savedKey) return style;
      }
    }
    return options[_stableHash('${task.category}|${task.title}') %
        options.length];
  }

  /// Six deterministic alternatives shown in the Edit Center.
  static List<TaskCoverStyle> stylesFor(Task task) {
    final iconKey = iconKeyFor(task);
    final label = TaskCategoryCatalog.labelOf(task.category);
    return [
      for (var i = 0; i < _palettes.length; i++)
        TaskCoverStyle(
          key: '$iconKey:$i',
          label: '$label • ${_palettes[i].name}',
          iconKey: iconKey,
          startColor: _palettes[i].start,
          endColor: _palettes[i].end,
          accentColor: _palettes[i].accent,
        ),
    ];
  }

  /// Category first, then a title keyword override (e.g. English Grammar ->
  /// book illustration even if the category is Personal).
  static String iconKeyFor(Task task) {
    final byTitle = iconKeyForText(task.title);
    if (byTitle != null) return byTitle;
    return TaskCategoryCatalog.resolve(task.category).iconKey;
  }

  static String? iconKeyForText(String text) {
    final t = text.toLowerCase();
    if (_has(t, [
      'quran',
      'কুরআন',
      'কোরআন',
      'সূরা',
      'surah',
      'দুআ',
      'dua',
      'হাদিস',
      'hadith',
      'যিকর',
      'namaz',
      'সালাহ',
      'salah',
    ])) {
      return 'deen';
    }
    if (_has(t, [
      'flutter',
      'dart',
      'code',
      'coding',
      'programming',
      'development',
      'bug',
      'api',
      'কোডিং',
      'প্রজেক্ট',
    ])) {
      return 'code';
    }
    if (_has(t, [
      'grammar',
      'english',
      'বই',
      'book',
      'পড়া',
      'read',
      'study',
      'শেখা',
      'exam',
      'পরীক্ষা',
      'lesson',
      'chapter',
    ])) {
      return 'study';
    }
    if (_has(t, [
      'exercise',
      'workout',
      'gym',
      'run',
      'running',
      'ব্যায়াম',
      'দৌড়',
      'জিম',
      'পুশ',
      'সেট',
    ])) {
      return 'fitness';
    }
    if (_has(t, [
      'shopping',
      'bazar',
      'বাজার',
      'কেনা',
      'কিনবো',
      'shop',
      'grocery',
    ])) {
      return 'shopping';
    }
    if (_has(t, [
      'movie',
      'cinema',
      'series',
      'সিনেমা',
      'সিরিজ',
      'episode',
      'নাটক',
    ])) {
      return 'movie';
    }
    if (_has(t, [
      'doctor',
      'hospital',
      'medicine',
      'health',
      'ডাক্তার',
      'ওষুধ',
      'হাসপাতাল',
    ])) {
      return 'health';
    }
    if (_has(t, [
      'meeting',
      'office',
      'client',
      'মিটিং',
      'অফিস',
      'ক্লায়েন্ট',
    ])) {
      return 'work';
    }
    if (_has(t, [
      'clean',
      'laundry',
      'home',
      'ঘর',
      'বাসা',
      'পরিষ্কার',
      'লন্ড্রি',
    ])) {
      return 'home';
    }
    return null;
  }

  static bool _has(String text, List<String> needles) =>
      needles.any(text.contains);

  static int _stableHash(String value) {
    var hash = 0x811c9dc5;
    for (final unit in value.trim().toLowerCase().codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash;
  }
}

class _Palette {
  final int start;
  final int end;
  final int accent;
  final String name;

  const _Palette(this.start, this.end, this.accent, this.name);
}
