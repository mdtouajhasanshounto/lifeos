import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/services/deen_seed.dart';
import 'package:lifeos/services/deen_store.dart';

/// 🧠 মুখস্থ বিদ্যার পরিকল্পনা স্তর — আজকের তালিকা, আয়াত ধরে অগ্রগতি,
/// ভুলের খাতা আর লক্ষ্য। পুরোনো memorization box-এর data অপরিবর্তিত;
/// এই স্তরের হিসাব deen_meta box-এ 'memorize_plan' key-তে থাকে
/// (sync allowlist-এ যোগ করা)।
class MemorizePlan {
  MemorizePlan._();

  static Box get _box => Hive.box('deen_meta');
  static const _key = 'memorize_plan';

  static Map<String, dynamic> _all() {
    final v = _box.get(_key);
    if (v is Map) {
      return v.map((k, val) => MapEntry(k.toString(), val));
    }
    return {};
  }

  static void _save(Map<String, dynamic> m) => _box.put(_key, m);

  static Map<String, dynamic> _section(Map<String, dynamic> all, String name) {
    final v = all[name];
    if (v is Map) return v.map((k, val) => MapEntry(k.toString(), val));
    return {};
  }

  // ─── আজকের তালিকা ───

  /// আজ পর্যালোচনার সময় হয়েছে এমন item key — ভুলের খাতায় থাকাগুলো আগে,
  /// তারপর যার nextReview আগে।
  static List<String> dueKeys({DateTime? now}) {
    final at = now ?? DateTime.now();
    final mistakes = mistakeCounts();
    final due = DeenStore.memorizationAll()
        .entries
        .where((e) => !e.value.nextReview.isAfter(at))
        .toList()
      ..sort((a, b) {
        final ma = mistakes[a.key] ?? 0;
        final mb = mistakes[b.key] ?? 0;
        if (ma != mb) return mb.compareTo(ma);
        return a.value.nextReview.compareTo(b.value.nextReview);
      });
    return [for (final e in due) e.key];
  }

  /// আজ নতুন শেখার প্রস্তাব — ক্যাটালগের শুরু না-করা ছোট সূরা আগে,
  /// না থাকলে যেকোনো শুরু না-করা item।
  static MemItem? newSuggestion(List<MemItem> pool) {
    final started = DeenStore.memorizationAll().keys.toSet();
    final fresh = pool.where((m) => !started.contains(m.key)).toList();
    if (fresh.isEmpty) return null;
    fresh.sort((a, b) {
      int score(MemItem m) =>
          (m.isSurah ? 0 : 100000) + m.arabic.split(' ').length;
      return score(a).compareTo(score(b));
    });
    return fresh.first;
  }

  /// আজকের session-এর queue: পর্যালোচনা বাকিগুলো + নতুন প্রস্তাব (থাকলে)।
  static List<String> todayQueue(List<MemItem> pool, {DateTime? now}) {
    final queue = dueKeys(now: now);
    final fresh = newSuggestion(pool);
    if (fresh != null && !queue.contains(fresh.key)) queue.add(fresh.key);
    return queue;
  }

  /// আনুমানিক সময় (মিনিট): পর্যালোচনা ~২ মিনিট করে, নতুন ~৫ মিনিট।
  static int estimateMinutes(int dueCount, {required bool hasNew}) =>
      dueCount * 2 + (hasNew ? 5 : 0);

  // ─── আয়াত ধরে অগ্রগতি (সূরার ক্ষেত্রে) ───

  static Set<int> doneAyahs(String surahKey) {
    final ayah = _section(_all(), 'ayah');
    final entry = ayah[surahKey];
    if (entry is Map && entry['done'] is List) {
      return {
        for (final n in entry['done'] as List)
          if (n is num) n.toInt(),
      };
    }
    return {};
  }

  /// চলতি আয়াত — প্রথম শেষ-না-হওয়া নম্বর; সব শেষ হলে null।
  static int? currentAyah(String surahKey, List<int> ayahNumbers) {
    final done = doneAyahs(surahKey);
    for (final n in ayahNumbers) {
      if (!done.contains(n)) return n;
    }
    return null;
  }

  static void markAyahDone(String surahKey, int ayahNumber) {
    final all = _all();
    final ayah = _section(all, 'ayah');
    final done = doneAyahs(surahKey)..add(ayahNumber);
    ayah[surahKey] = {
      'done': done.toList()..sort(),
      'at': DateTime.now().millisecondsSinceEpoch,
    };
    all['ayah'] = ayah;
    _save(all);
  }

  static bool isSurahAyahComplete(String surahKey, int ayahCount) =>
      ayahCount > 0 && doneAyahs(surahKey).length >= ayahCount;

  // ─── ভুলের খাতা ───

  /// key → ভুলের সংখ্যা। পুরোনো entry-র wrong-ও হিসাবের মধ্যে আসে,
  /// যাতে আগের ভুল হারিয়ে না যায়।
  static Map<String, int> mistakeCounts() {
    final out = <String, int>{};
    final mistakes = _section(_all(), 'mistakes');
    mistakes.forEach((key, v) {
      if (v is Map) {
        final count = ((v['count'] as num?) ?? 0).toInt();
        if (count > 0) out[key] = count;
      }
    });
    DeenStore.memorizationAll().forEach((key, e) {
      if (e.wrong > 0 && (out[key] ?? 0) < e.wrong) out[key] = e.wrong;
    });
    return out;
  }

  static String? mistakeLabel(String key) {
    final v = _section(_all(), 'mistakes')[key];
    if (v is Map) return v['label'] as String?;
    return null;
  }

  /// ভুলের খাতা সাজানো: বেশি ভুল আগে।
  static List<MapEntry<String, int>> mistakeList() {
    final list = mistakeCounts().entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return list;
  }

  static void recordMistake(String key, {String? label}) {
    final all = _all();
    final mistakes = _section(all, 'mistakes');
    final prev = mistakes[key];
    final count =
        (prev is Map ? ((prev['count'] as num?) ?? 0).toInt() : 0) + 1;
    mistakes[key] = {
      'count': count,
      if (label != null) 'label': label,
      'at': DateTime.now().millisecondsSinceEpoch,
    };
    all['mistakes'] = mistakes;
    _save(all);
  }

  /// ঠিক হলে ভুলের খাতা থেকে এক ধাপ কমে; শূন্য হলে মুছে যায়।
  static void recordSuccess(String key) {
    final all = _all();
    final mistakes = _section(all, 'mistakes');
    final prev = mistakes[key];
    if (prev is! Map) return;
    final count = ((prev['count'] as num?) ?? 0).toInt() - 1;
    if (count <= 0) {
      mistakes.remove(key);
    } else {
      mistakes[key] = {...prev.map((k, v) => MapEntry(k.toString(), v)),
        'count': count};
    }
    all['mistakes'] = mistakes;
    _save(all);
  }

  // ─── লক্ষ্য ───

  static ({int count, int days, DateTime start})? goal() {
    final g = _section(_all(), 'goal');
    if (g.isEmpty) return null;
    final count = ((g['count'] as num?) ?? 0).toInt();
    final days = ((g['days'] as num?) ?? 0).toInt();
    final start = DateTime.tryParse(g['start'] as String? ?? '');
    if (count <= 0 || days <= 0 || start == null) return null;
    return (count: count, days: days, start: start);
  }

  static void setGoal({required int count, required int days}) {
    final all = _all();
    all['goal'] = {
      'count': count,
      'days': days,
      'start': DeenStore.dayKey(DateTime.now()),
    };
    _save(all);
  }

  static void clearGoal() {
    final all = _all()..remove('goal');
    _save(all);
  }

  /// লক্ষ্যের অগ্রগতি: মুখস্থ শেষ হওয়া সূরার সংখ্যা (ধাপ ৫-এ পৌঁছানো
  /// অথবা সব আয়াত শেষ), বাকি দিনসহ।
  static ({int done, int target, int daysLeft, double ratio})?
      goalProgress(List<MemItem> pool, {DateTime? now}) {
    final g = goal();
    if (g == null) return null;
    final at = now ?? DateTime.now();
    final entries = DeenStore.memorizationAll();
    var done = 0;
    for (final m in pool.where((m) => m.isSurah)) {
      final e = entries[m.key];
      if (e == null) continue;
      if (e.level >= 5) {
        done++;
      }
    }
    // আয়াত ধরে শেষ হওয়া সূরা (pool-এ আয়াত সংখ্যা জানা নেই বলে
    // doneAyahs-এর হিসাব আলাদাভাবে যোগ হয় না — level দিয়েই ধরা হয়,
    // আয়াত শেষ হলে practice পর্দা level ৫ বসিয়ে দেয়)।
    final elapsed = DateTime(at.year, at.month, at.day)
        .difference(DateTime(g.start.year, g.start.month, g.start.day))
        .inDays;
    final daysLeft = (g.days - elapsed).clamp(0, g.days);
    return (
      done: done.clamp(0, g.count),
      target: g.count,
      daysLeft: daysLeft,
      ratio: g.count == 0 ? 0 : (done / g.count).clamp(0.0, 1.0),
    );
  }
}
