import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/services/arabic_path.dart';
import 'package:lifeos/services/deen_seed.dart';
import 'package:lifeos/services/deen_store.dart';

/// 📚 আজকের শিক্ষা — প্রতিদিনের প্যাকেজ: আয়াত, দুআ, হাদিস, আরবি শব্দ।
/// বাছাই তারিখ অনুযায়ী স্থির (একই দিনে বদলায় না), লেখা বিদ্যমান data থেকে।
/// অগ্রগতি deen_meta box-এ 'today_learn' key-তে (sync allowlist-এ যোগ করা)।

enum LearnKind { ayah, dua, hadith, word }

extension LearnKindLabel on LearnKind {
  String get label => switch (this) {
        LearnKind.ayah => 'আয়াত',
        LearnKind.dua => 'দুআ',
        LearnKind.hadith => 'হাদিস',
        LearnKind.word => 'আরবি শব্দ',
      };
  String get key => name;
}

class LearnItem {
  final LearnKind kind;
  final String id; // quiz দুর্বল তালিকা / মুখস্থ key
  final String title;
  final String arabic;
  final String reading; // উচ্চারণ (থাকলে)
  final String bangla; // অর্থ
  final String source;
  final String? lessonId; // আরবি শব্দ হলে পথের lesson
  const LearnItem({
    required this.kind,
    required this.id,
    required this.title,
    required this.arabic,
    this.reading = '',
    required this.bangla,
    this.source = '',
    this.lessonId,
  });
}

class TodayLearn {
  static Box get _box => Hive.box('deen_meta');
  static const _key = 'today_learn';

  static String dayKey(DateTime d) => DeenStore.dayKey(d);

  /// 2024-01-01 থেকে দিনের সংখ্যা — দৈনিক বাছাইয়ের ভিত্তি।
  static int dayNumber(DateTime d) =>
      DateTime(d.year, d.month, d.day).difference(DateTime(2024, 1, 1)).inDays;

  /// তালিকা থেকে তারিখ অনুযায়ী স্থির বাছাই; [salt] দিয়ে kind অনুযায়ী আলাদা।
  static T? pick<T>(List<T> pool, DateTime date, {int salt = 0}) {
    if (pool.isEmpty) return null;
    return pool[(dayNumber(date) + salt) % pool.length];
  }

  // ─── আজকের প্যাকেজ তৈরি ───
  static Future<List<LearnItem>> packageFor(DateTime date) async {
    final out = <LearnItem>[];

    // আয়াত: অর্থ আছে এমন আয়াতগুলো থেকে (খুব লম্বা বাদ)।
    try {
      final surahs = await DeenSeed.surahs();
      final ayahs = <LearnItem>[
        for (final s in surahs)
          for (final a in s.ayahs)
            if (a.bn.trim().isNotEmpty && a.bn.length <= 220)
              LearnItem(
                kind: LearnKind.ayah,
                id: 'ayah:${s.index}:${a.n}',
                title: 'সূরা ${s.name} · আয়াত ${a.n}',
                arabic: a.ar,
                reading: a.tl,
                bangla: a.bn,
                source: 'সূরা ${s.name} ${s.index}:${a.n}',
              ),
      ];
      final ayah = pick(ayahs, date, salt: 11);
      if (ayah != null) out.add(ayah);
    } catch (_) {}

    // দুআ: আগের LearnScreen-এর একই সূত্র (salt 0) — ধারাবাহিকতা থাকে।
    try {
      final duas = (await DeenSeed.duas())
          .where((d) => d.arabic.trim().isNotEmpty)
          .toList();
      final d = pick(duas, date);
      if (d != null) {
        out.add(LearnItem(
          kind: LearnKind.dua,
          id: 'dua:${d.id}',
          title: d.displayTitle,
          arabic: d.arabic,
          reading: d.transliteration,
          bangla: d.bangla,
          source: d.hasSource ? d.source : '',
        ));
      }
    } catch (_) {}

    // হাদিস
    try {
      final hadiths = (await DeenSeed.hadiths())
          .where((h) => h.bangla.trim().isNotEmpty)
          .toList();
      final h = pick(hadiths, date, salt: 7);
      if (h != null) {
        out.add(LearnItem(
          kind: LearnKind.hadith,
          id: 'hadith:${h.id}',
          title: h.displayTitle,
          arabic: h.arabic,
          bangla: h.bangla,
          source: h.hasSource ? h.sourceLabel : '',
        ));
      }
    } catch (_) {}

    // আরবি শব্দ: পথের আজকের lesson-এর প্রথম item — দুই জায়গায় একই tick।
    try {
      final lessons = await ArabicPath.lessons();
      final lesson = ArabicPath.todaysLesson(lessons) ??
          (lessons.isEmpty ? null : lessons.last);
      if (lesson != null && lesson.items.isNotEmpty) {
        final item = lesson.items.first;
        out.add(LearnItem(
          kind: LearnKind.word,
          id: item.id,
          title: 'ধাপ ${lesson.stage} · ${lesson.title}',
          arabic: item.arabic,
          reading: item.reading,
          bangla: item.bangla,
          source: 'আরবি শেখার পথ',
          lessonId: lesson.id,
        ));
      }
    } catch (_) {}

    return out;
  }

  /// quiz-এর ভুল option-এর জন্য একই kind-এর অন্য অর্থ।
  static Future<List<String>> distractors(LearnItem item, DateTime date) async {
    final pool = <String>[];
    try {
      switch (item.kind) {
        case LearnKind.ayah:
          final surahs = await DeenSeed.surahs();
          pool.addAll([
            for (final s in surahs)
              for (final a in s.ayahs)
                if (a.bn.trim().isNotEmpty && a.bn.length <= 220) a.bn,
          ]);
        case LearnKind.dua:
          pool.addAll((await DeenSeed.duas()).map((d) => d.bangla));
        case LearnKind.hadith:
          pool.addAll((await DeenSeed.hadiths()).map((h) => h.bangla));
        case LearnKind.word:
          final lessons = await ArabicPath.lessons();
          pool.addAll([
            for (final l in lessons)
              for (final i in l.items)
                if (i.bangla.trim().isNotEmpty) i.bangla,
          ]);
      }
    } catch (_) {}
    final uniq = pool.where((b) => b.trim().isNotEmpty && b != item.bangla).toSet().toList();
    if (uniq.isEmpty) return const [];
    final start = (dayNumber(date) * 3 + item.id.length) % uniq.length;
    return [
      for (var i = 0; i < 3 && i < uniq.length; i++)
        uniq[(start + i * 5) % uniq.length],
    ].toSet().toList();
  }

  // ─── অগ্রগতি: {dayKey: {done: [kind...], at: millis}} ───
  static Map<String, Map<String, dynamic>> _all() {
    final v = _box.get(_key);
    if (v is Map) {
      return v.map((k, val) => MapEntry(
            k.toString(),
            val is Map
                ? val.map((a, b) => MapEntry(a.toString(), b))
                : <String, dynamic>{},
          ));
    }
    return {};
  }

  static Set<String> doneKinds(DateTime date) {
    final day = _all()[dayKey(date)];
    final done = day?['done'];
    final out = <String>{
      if (done is List) ...done.map((e) => e.toString()),
    };
    // পুরোনো ব্যবস্থা: আজ দুআ পড়া হয়ে থাকলে dua শেষ ধরা হবে।
    if (dayKey(date) == dayKey(DateTime.now()) &&
        DeenStore.dailyLearnDate == dayKey(date)) {
      out.add(LearnKind.dua.key);
    }
    return out;
  }

  static bool isDone(LearnItem item, DateTime date) {
    if (doneKinds(date).contains(item.kind.key)) return true;
    // আরবি শব্দ: পথের lesson শেষ হলেই এখানেও tick।
    if (item.lessonId != null &&
        ArabicPath.doneLessons().contains(item.lessonId)) {
      return true;
    }
    return false;
  }

  static void markDone(LearnItem item, DateTime date) {
    final all = _all();
    final key = dayKey(date);
    final day = all[key] ?? <String, dynamic>{};
    final done = <String>{
      if (day['done'] is List)
        ...(day['done'] as List).map((e) => e.toString()),
      item.kind.key,
    };
    day['done'] = done.toList();
    day['at'] = DateTime.now().millisecondsSinceEpoch;
    all[key] = day;
    _box.put(_key, all);
    // পুরোনো চিহ্নও রাখা — অন্য পর্দা/হিসাব যেন মিলে যায়।
    if (item.kind == LearnKind.dua) DeenStore.setDailyLearnDone();
    // আরবি শব্দ শেষ = পথের lesson-ও শেষ (দুই জায়গায় tick)।
    if (item.lessonId != null) ArabicPath.markLessonDone(item.lessonId!);
  }

  /// টানা কয়দিন অন্তত একটা item শেষ (আজ বা গতকাল থেকে পেছনে)।
  static int streakDays({DateTime? today}) {
    final all = _all();
    bool has(DateTime d) {
      final done = all[dayKey(d)]?['done'];
      return done is List && done.isNotEmpty;
    }

    var d = today ?? DateTime.now();
    if (!has(d)) {
      d = d.subtract(const Duration(days: 1));
      if (!has(d)) return 0;
    }
    var n = 0;
    while (has(d)) {
      n++;
      d = d.subtract(const Duration(days: 1));
    }
    return n;
  }

  /// শেষ ৭ দিনে (আজসহ) kind অনুযায়ী শেষ করা সংখ্যা।
  static Map<LearnKind, int> weekCounts({DateTime? today}) {
    final all = _all();
    final out = {for (final k in LearnKind.values) k: 0};
    final base = today ?? DateTime.now();
    for (var i = 0; i < 7; i++) {
      final done = all[dayKey(base.subtract(Duration(days: i)))]?['done'];
      if (done is List) {
        for (final e in done) {
          for (final k in LearnKind.values) {
            if (k.key == e.toString()) out[k] = out[k]! + 1;
          }
        }
      }
    }
    return out;
  }

  /// quiz ভুল → দুর্বল তালিকা + Quick Recall-এ ফেরত।
  /// দুআ হলে মুখস্থ ব্যবস্থাতেও যায় (আগের Quick Recall সেখান থেকেই আসে);
  /// বাকিগুলো দুর্বল তালিকার due দিয়ে Quick Recall কার্ডে ফেরে।
  static void markQuizWrong(LearnItem item) {
    ArabicPath.markWrong(item.id);
    if (item.kind != LearnKind.dua) return;
    final entry = DeenStore.memorizationGet(item.id);
    if (entry == null) {
      DeenStore.memorizationStart(item.id);
      final started = DeenStore.memorizationGet(item.id);
      if (started != null) DeenStore.memorizationMistake(item.id, started);
    } else {
      DeenStore.memorizationMistake(item.id, entry);
    }
  }

  static void markQuizRight(LearnItem item) => ArabicPath.markRight(item.id);
}
