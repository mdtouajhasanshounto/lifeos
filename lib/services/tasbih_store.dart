import 'package:hive_flutter/hive_flutter.dart';

import 'amal_routine.dart';

/// Smart Tasbih v2 data layer. Same Hive box (`tasbih_session`) as v1;
/// old `current`/`runs` migrate into counters/history on first use and
/// are kept untouched as a fallback.
class TasbihCounter {
  final String id;
  String name;
  String arabic;
  int lapLimit;
  int count;
  int rounds;
  String? categoryId;
  String? waqtTag;
  final DateTime createdAt;
  DateTime updatedAt;
  int order;

  TasbihCounter({
    required this.id,
    required this.name,
    this.arabic = '',
    this.lapLimit = 33,
    this.count = 0,
    this.rounds = 0,
    this.categoryId,
    this.waqtTag,
    DateTime? createdAt,
    DateTime? updatedAt,
    this.order = 0,
  }) : createdAt = createdAt ?? DateTime.now(),
       updatedAt = updatedAt ?? DateTime.now();

  int get total => rounds * lapLimit + count;
  double get percent => lapLimit <= 0 ? 0 : count / lapLimit;

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'arabic': arabic,
    'lapLimit': lapLimit,
    'count': count,
    'rounds': rounds,
    'categoryId': categoryId,
    'waqtTag': waqtTag,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'order': order,
  };

  factory TasbihCounter.fromMap(Map<dynamic, dynamic> m) => TasbihCounter(
    id: m['id'] as String? ?? '',
    name: m['name'] as String? ?? 'জিকির',
    arabic: m['arabic'] as String? ?? '',
    lapLimit: ((m['lapLimit'] as num?) ?? 33).toInt(),
    count: ((m['count'] as num?) ?? 0).toInt(),
    rounds: ((m['rounds'] as num?) ?? 0).toInt(),
    categoryId: m['categoryId'] as String?,
    waqtTag: m['waqtTag'] as String?,
    createdAt: DateTime.tryParse(m['createdAt'] as String? ?? ''),
    updatedAt: DateTime.tryParse(m['updatedAt'] as String? ?? ''),
    order: ((m['order'] as num?) ?? 0).toInt(),
  );
}

class TasbihCategory {
  final String id;
  String name;
  int order;
  TasbihCategory({required this.id, required this.name, this.order = 0});

  Map<String, dynamic> toMap() => {'id': id, 'name': name, 'order': order};
  factory TasbihCategory.fromMap(Map<dynamic, dynamic> m) => TasbihCategory(
    id: m['id'] as String? ?? '',
    name: m['name'] as String? ?? 'বিভাগ',
    order: ((m['order'] as num?) ?? 0).toInt(),
  );
}

class TasbihHistoryEntry {
  final String date; // yyyy-MM-dd
  final String counterId;
  final String name;
  final String? waqtTag;
  int total;
  TasbihHistoryEntry({
    required this.date,
    required this.counterId,
    required this.name,
    this.waqtTag,
    this.total = 0,
  });

  Map<String, dynamic> toMap() => {
    'date': date,
    'counterId': counterId,
    'name': name,
    'waqtTag': waqtTag,
    'total': total,
  };
  factory TasbihHistoryEntry.fromMap(Map<dynamic, dynamic> m) =>
      TasbihHistoryEntry(
        date: m['date'] as String? ?? '',
        counterId: m['counterId'] as String? ?? '',
        name: m['name'] as String? ?? 'জিকির',
        waqtTag: m['waqtTag'] as String?,
        total: ((m['total'] as num?) ?? 0).toInt(),
      );
}

abstract final class TasbihStore {
  static Box get _box => Hive.box('tasbih_session');

  static String dayKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static const presets = <(String, String, int)>[
    ('সুবহানাল্লাহ', 'سُبْحَانَ اللَّهِ', 33),
    ('আলহামদুলিল্লাহ', 'الْحَمْدُ لِلَّهِ', 33),
    ('আল্লাহু আকবার', 'اللَّهُ أَكْبَرُ', 33),
    ('ইস্তিগফার', 'أَسْتَغْفِرُ اللَّهَ', 100),
    ('দরূদ শরীফ', 'اللَّهُمَّ صَلِّ عَلَى مُحَمَّدٍ', 100),
  ];

  /// One-time migration: old current -> first counter, runs -> history.
  static void ensureMigrated() {
    if (_box.get('migratedV2') == true) return;
    final counters = <TasbihCounter>[];
    final current = _box.get('current');
    if (current is Map) {
      counters.add(
        TasbihCounter(
          id: 'c-migrated',
          name: current['name'] as String? ?? 'সুবহানাল্লাহ',
          arabic: current['arabic'] as String? ?? '',
          lapLimit: ((current['target'] as num?) ?? 33).toInt(),
          count: ((current['count'] as num?) ?? 0).toInt(),
          order: 0,
        ),
      );
    }
    var order = counters.length;
    for (final (name, arabic, limit) in presets) {
      if (counters.any((c) => c.name == name)) continue;
      counters.add(
        TasbihCounter(
          id: 'c-preset-$order',
          name: name,
          arabic: arabic,
          lapLimit: limit,
          order: order++,
        ),
      );
    }
    final history = <TasbihHistoryEntry>[];
    final runs = _box.get('runs');
    if (runs is List) {
      for (final r in runs) {
        if (r is! Map) continue;
        final ts = DateTime.tryParse(r['ts'] as String? ?? '');
        history.add(
          TasbihHistoryEntry(
            date: dayKey(ts ?? DateTime.now()),
            counterId: 'legacy',
            name: r['name'] as String? ?? 'জিকির',
            total: ((r['count'] as num?) ?? 0).toInt(),
          ),
        );
      }
    }
    _box.put('counters', [for (final c in counters) c.toMap()]);
    _box.put('categories', [
      TasbihCategory(id: 'cat-zikr', name: 'জিকির', order: 0).toMap(),
    ]);
    _box.put('history', [for (final h in history) h.toMap()]);
    _box.put('migratedV2', true);
  }

  static List<TasbihCounter> counters() {
    ensureMigrated();
    final v = _box.get('counters');
    if (v is! List) return [];
    final list = [
      for (final e in v)
        if (e is Map) TasbihCounter.fromMap(e),
    ]..sort((a, b) => a.order.compareTo(b.order));
    return list;
  }

  static void saveCounters(List<TasbihCounter> list) {
    for (var i = 0; i < list.length; i++) {
      list[i].order = i;
    }
    _box.put('counters', [for (final c in list) c.toMap()]);
  }

  static void saveCounter(TasbihCounter counter) {
    counter.updatedAt = DateTime.now();
    final list = counters();
    final i = list.indexWhere((c) => c.id == counter.id);
    if (i >= 0) {
      list[i] = counter;
    } else {
      list.add(counter);
    }
    saveCounters(list);
  }

  static void deleteCounter(String id) {
    saveCounters(counters().where((c) => c.id != id).toList());
  }

  static List<TasbihCategory> categories() {
    ensureMigrated();
    final v = _box.get('categories');
    if (v is! List) return [];
    return [
      for (final e in v)
        if (e is Map) TasbihCategory.fromMap(e),
    ]..sort((a, b) => a.order.compareTo(b.order));
  }

  static void saveCategories(List<TasbihCategory> list) {
    for (var i = 0; i < list.length; i++) {
      list[i].order = i;
    }
    _box.put('categories', [for (final c in list) c.toMap()]);
  }

  static List<TasbihHistoryEntry> history() {
    ensureMigrated();
    final v = _box.get('history');
    if (v is! List) return [];
    return [
      for (final e in v)
        if (e is Map) TasbihHistoryEntry.fromMap(e),
    ];
  }

  /// Records [delta] counts for today; also credits Amal routine.
  static void recordCount(TasbihCounter counter, int delta) {
    if (delta == 0) return;
    final today = dayKey(DateTime.now());
    final list = history();
    final i = list.indexWhere(
      (h) =>
          h.date == today &&
          h.counterId == counter.id &&
          h.waqtTag == counter.waqtTag,
    );
    if (i >= 0) {
      list[i].total += delta;
      if (list[i].total <= 0) list.removeAt(i);
    } else if (delta > 0) {
      list.add(
        TasbihHistoryEntry(
          date: today,
          counterId: counter.id,
          name: counter.name,
          waqtTag: counter.waqtTag,
          total: delta,
        ),
      );
    }
    _box.put('history', [for (final h in list) h.toMap()]);
    if (delta > 0) {
      try {
        final item = AmalRoutineStore.tasbihByName(counter.name);
        if (item != null) {
          AmalRoutineStore.addTodayProgress(item.id, delta);
        }
      } catch (_) {
        // Amal box may be closed in tests; tasbih must not break.
      }
    }
  }

  // ─── Settings ────────────────────────────────────────────────────────
  static Map<String, dynamic> settings() {
    final v = _box.get('settings');
    if (v is Map) return Map<String, dynamic>.from(v);
    return {};
  }

  static void saveSettings(Map<String, dynamic> values) {
    _box.put('settings', {...settings(), ...values});
  }

  static String get layout => settings()['layout'] as String? ?? 'classic';
  static int get themeIndex => ((settings()['theme'] as num?) ?? 0).toInt();
  static String get fontFamily =>
      settings()['font'] as String? ?? 'TasbihRoboto';
  static bool get soundOn => settings()['sound'] as bool? ?? true;
  static bool get vibrateOn => settings()['vibrate'] as bool? ?? true;
  static bool get volumeKeysOn => settings()['volumeKeys'] as bool? ?? false;
  static bool get showPercent => settings()['showPercent'] as bool? ?? true;
  static bool get showName => settings()['showName'] as bool? ?? true;
  static String? get reminderTime => settings()['reminder'] as String?;

  // ─── Analytics ───────────────────────────────────────────────────────
  static int totalBetween(DateTime from, DateTime to) {
    final f = dayKey(from);
    final t = dayKey(to);
    return history()
        .where((h) => h.date.compareTo(f) >= 0 && h.date.compareTo(t) <= 0)
        .fold(0, (sum, h) => sum + h.total);
  }

  static Map<String, int> dailyTotals(DateTime from, DateTime to) {
    final f = dayKey(from);
    final t = dayKey(to);
    final map = <String, int>{};
    for (final h in history()) {
      if (h.date.compareTo(f) < 0 || h.date.compareTo(t) > 0) continue;
      map[h.date] = (map[h.date] ?? 0) + h.total;
    }
    return map;
  }

  static Map<String, int> byName(DateTime from, DateTime to) {
    final f = dayKey(from);
    final t = dayKey(to);
    final map = <String, int>{};
    for (final h in history()) {
      if (h.date.compareTo(f) < 0 || h.date.compareTo(t) > 0) continue;
      map[h.name] = (map[h.name] ?? 0) + h.total;
    }
    return map;
  }

  static ({int current, int best, int activeDays}) streaks() {
    final days = dailyTotals(DateTime(2000), DateTime.now()).keys.toSet();
    if (days.isEmpty) return (current: 0, best: 0, activeDays: 0);
    var best = 0;
    var run = 0;
    final sorted = days.toList()..sort();
    DateTime? prev;
    for (final d in sorted) {
      final date = DateTime.parse(d);
      run = (prev != null && date.difference(prev).inDays == 1) ? run + 1 : 1;
      if (run > best) best = run;
      prev = date;
    }
    var current = 0;
    var cursor = DateTime.now();
    if (!days.contains(dayKey(cursor))) {
      cursor = cursor.subtract(const Duration(days: 1));
    }
    while (days.contains(dayKey(cursor))) {
      current++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return (current: current, best: best, activeDays: days.length);
  }
}
