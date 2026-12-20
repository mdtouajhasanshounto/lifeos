import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/services/arabic_seed.dart';
import 'package:lifeos/services/deen_seed.dart';

/// আরবি শেখার সাজানো পথ: ৬ ধাপ, lesson, মাখরাজ, তাজবীদ, দুর্বল তালিকা।
/// অগ্রগতি deen_arabic box-এ (sync allowlist-এ যোগ করা)।

class PathItem {
  final String id;
  final String arabic;
  final String reading;
  final String bangla;
  final String? letter; // মাখরাজ দেখানোর জন্য মূল অক্ষর
  const PathItem(this.id, this.arabic, this.reading, this.bangla, {this.letter});
}

class PathLesson {
  final String id;
  final int stage; // 1..6
  final String title;
  final String subtitle;
  final List<PathItem> items;
  const PathLesson(this.id, this.stage, this.title, this.subtitle, this.items);
}

class PathStage {
  final int n;
  final String title;
  final String subtitle;
  const PathStage(this.n, this.title, this.subtitle);
}

const kPathStages = <PathStage>[
  PathStage(1, 'অক্ষর চেনা', '২৮ অক্ষর, নাম ও মাখরাজ'),
  PathStage(2, 'হরকত', 'ফতহা, কাসরা, দাম্মা'),
  PathStage(3, 'তানভীন · সুকুন · শাদ্দা', 'দুই হরকত, থামা, জোর'),
  PathStage(4, 'শব্দ পড়া', 'ছোট শব্দ নিজে পড়া'),
  PathStage(5, 'ছোট আয়াত', 'আয়াত ধরে ধরে পড়া'),
  PathStage(6, 'সূরা পড়া', 'ছোট সূরা পুরোটা'),
];

/// ২৮ অক্ষরের মাখরাজ — সহজ বাংলায়, মুখের কোথা থেকে বের হয়।
const kMakhraj = <String, String>{
  'ا': 'গলার সবচেয়ে ভেতর (বুকের দিক) থেকে, মুখ খোলা রেখে।',
  'ب': 'দুই ঠোঁট একসঙ্গে মিলিয়ে, তারপর খুলে।',
  'ت': 'জিভের ডগা ওপরের সামনের দাঁতের গোড়ায় লাগিয়ে।',
  'ث': 'জিভের ডগা ওপরের সামনের দাঁতের কিনারায় হালকা ছুঁয়ে, ফুঁ দিয়ে।',
  'ج': 'জিভের মাঝখান ওপরের তালুতে লাগিয়ে।',
  'ح': 'গলার মাঝখান থেকে, ঘষা গরম বাতাসের মতো।',
  'خ': 'গলার ওপরের অংশ (মুখের কাছের দিক) থেকে ঘষে।',
  'د': 'জিভের ডগা ওপরের সামনের দাঁতের গোড়ায়, তারের চেয়ে ভারী।',
  'ذ': 'জিভের ডগা ওপরের সামনের দাঁতের কিনারায় ছুঁয়ে, নরমভাবে।',
  'ر': 'জিভের ডগা ওপরের তালুর সামনে কাঁপিয়ে।',
  'ز': 'জিভের ডগা নিচের সামনের দাঁতের কাছে, শিসের মতো শব্দে।',
  'س': 'জিভের ডগা নিচের সামনের দাঁতের কাছে, সরু শিসে।',
  'ش': 'জিভের মাঝখান তালুর দিকে তুলে, বাতাস ছড়িয়ে।',
  'ص': 'সীনের মতোই, কিন্তু জিভের পেছন উঠে ভারী (মোটা) শব্দে।',
  'ض': 'জিভের পাশের কিনারা ওপরের পাশের দাঁতে চেপে — সবচেয়ে কঠিন অক্ষর।',
  'ط': 'জিভের ডগা দাঁতের গোড়ায়, জিভের পেছন উঠে ভারী শব্দে।',
  'ظ': 'জিভের ডগা দাঁতের কিনারায় ছুঁয়ে, ভারী (মোটা) শব্দে।',
  'ع': 'গলার মাঝখান চেপে, গভীর শব্দে।',
  'غ': 'গলার ওপরের অংশ থেকে, গড়গড় শব্দে।',
  'ف': 'ওপরের সামনের দাঁত নিচের ঠোঁটের ভেতরে হালকা ছুঁয়ে।',
  'ق': 'জিভের সবচেয়ে পেছন অংশ ওপরের নরম তালুতে লাগিয়ে, ভারী শব্দে।',
  'ك': 'জিভের পেছন অংশ তালুতে লাগিয়ে, ক্বফের চেয়ে একটু সামনে।',
  'ل': 'জিভের ডগা ওপরের দাঁতের গোড়ার পেছনে লাগিয়ে।',
  'م': 'দুই ঠোঁট মিলিয়ে, নাক দিয়ে গুনগুনসহ।',
  'ن': 'জিভের ডগা ওপরের তালুর সামনে, নাক দিয়ে গুনগুনসহ।',
  'ه': 'গলার সবচেয়ে ভেতর থেকে হালকা বাতাসে।',
  'و': 'ঠোঁট গোল করে সামনে এগিয়ে।',
  'ي': 'জিভের মাঝখান তালুর দিকে তুলে, ঠোঁট ছড়িয়ে।',
};

class TajweedRule {
  final String id;
  final String title;
  final String explain;
  final String exampleBefore;
  final String exampleMark; // রঙিন অংশ
  final String exampleAfter;
  final String exampleRef;
  final String exampleReading;
  const TajweedRule({
    required this.id,
    required this.title,
    required this.explain,
    required this.exampleBefore,
    required this.exampleMark,
    required this.exampleAfter,
    required this.exampleRef,
    required this.exampleReading,
  });
  String get example => '$exampleBefore$exampleMark$exampleAfter';
}

const kTajweedRules = <TajweedRule>[
  TajweedRule(
    id: 'noon',
    title: 'নূন সাকিন ও তানভীন',
    explain:
        'নূন সাকিন (نْ) বা তানভীনের পরে কোন অক্ষর আসছে তার ওপর পড়া বদলায়। '
        'গলার অক্ষর (ء ه ع ح غ خ) এলে পরিষ্কার করে পড়া (ইযহার)। '
        'ي ر م ل و ن এলে মিলিয়ে পড়া (ইদগাম)। ب এলে মীমের মতো করে পড়া (ইকলাব)। '
        'বাকি অক্ষরে নাক দিয়ে গুনগুন করে লুকিয়ে পড়া (ইখফা)।',
    exampleBefore: 'مِنْ ',
    exampleMark: 'قَبْلِ',
    exampleAfter: '',
    exampleRef: 'সূরা বাকারা ২৫',
    exampleReading: 'মিন ক্বাবলি — নূনের পর ক্বফ, তাই ইখফা (গুনগুন)',
  ),
  TajweedRule(
    id: 'madd',
    title: 'মাদ্দ (টেনে পড়া)',
    explain:
        'ফতহার পরে আলিফ, কাসরার পরে ইয়া সাকিন, দাম্মার পরে ওয়াও সাকিন এলে '
        'সেই স্বর টেনে পড়তে হয় — সাধারণত ২ হরকত (দুই আঙুল গোনার সময়)। '
        'এর পরে হামজা বা সুকুন এলে আরও লম্বা টান হয়।',
    exampleBefore: 'قَ',
    exampleMark: 'ا',
    exampleAfter: 'لَ',
    exampleRef: 'সাধারণ উদাহরণ',
    exampleReading: 'ক্বা-লা — আলিফের জন্য "ক্বা" টেনে',
  ),
  TajweedRule(
    id: 'qalqala',
    title: 'কালকালা (ঝাঁকুনি)',
    explain:
        'ق ط ب ج د — এই পাঁচ অক্ষরে সুকুন থাকলে হালকা ঝাঁকুনি/প্রতিধ্বনির মতো '
        'শব্দ করে ছাড়তে হয়, যাতে অক্ষরটা পরিষ্কার শোনা যায়।',
    exampleBefore: 'قُلْ أَعُوذُ بِرَ',
    exampleMark: 'بِّ',
    exampleAfter: ' الْفَلَقِ',
    exampleRef: 'সূরা ফালাক ১',
    exampleReading: 'কুল আঊযু বিরাব্বিল ফালাক্ব — শেষের ক্বফে সুকুন, কালকালা',
  ),
  TajweedRule(
    id: 'waqf',
    title: 'ওয়াকফের চিহ্ন (থামা)',
    explain:
        'মুসহাফে ছোট চিহ্ন থাকে কোথায় থামতে হবে বোঝাতে। '
        'م (লাযিম) এলে অবশ্যই থামতে হয়। ط এলে থামা ভালো। '
        'لا এলে থামা যাবে না। ج এলে থামা-না থামা দুটোই চলে। '
        'আয়াতের শেষে থামলে শেষ অক্ষরে সুকুন দিয়ে পড়তে হয়।',
    exampleBefore: 'الْحَمْدُ لِلَّهِ رَبِّ الْعَالَمِينَ',
    exampleMark: ' ۝',
    exampleAfter: '',
    exampleRef: 'সূরা ফাতিহা ২',
    exampleReading: 'আলহামদু লিল্লাহি রাব্বিল আ-লামীন — আয়াত শেষে থামা',
  ),
];

class ArabicPath {
  static Box get _box => Hive.box('deen_arabic');

  static List<String> _list(String key) {
    final v = _box.get(key);
    if (v is List) return List<String>.from(v.map((e) => e.toString()));
    return <String>[];
  }

  static Set<String> doneLessons() => _list('pathDone').toSet();

  static void markLessonDone(String id) {
    final l = _list('pathDone');
    if (!l.contains(id)) {
      l.add(id);
      _box.put('pathDone', l);
    }
    final days = _list('pathDays');
    final today = _dayKey(DateTime.now());
    if (!days.contains(today)) {
      days.add(today);
      _box.put('pathDays', days);
    }
  }

  static String _dayKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// টানা কয়দিন practice (আজ বা গতকাল থেকে পেছনে গুনে)।
  static int streakDays() {
    final days = _list('pathDays').toSet();
    var d = DateTime.now();
    if (!days.contains(_dayKey(d))) {
      d = d.subtract(const Duration(days: 1));
      if (!days.contains(_dayKey(d))) return 0;
    }
    var n = 0;
    while (days.contains(_dayKey(d))) {
      n++;
      d = d.subtract(const Duration(days: 1));
    }
    return n;
  }

  /// লাফ দিয়ে খোলা ধাপ (ব্যবহারকারী চাইলে তালা খুলতে পারে)।
  static int unlockedStage() =>
      (_box.get('pathUnlocked', defaultValue: 1) as num).toInt();

  static void unlockStage(int stage) {
    if (stage > unlockedStage()) _box.put('pathUnlocked', stage);
  }

  // ─── দুর্বল তালিকা: itemId -> {wrong, due(dayKey)} ───
  static Map<String, Map<String, dynamic>> weakItems() {
    final v = _box.get('pathWeak');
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

  static void markWrong(String itemId) {
    final weak = weakItems();
    final cur = weak[itemId] ?? {};
    final wrong = ((cur['wrong'] as num?) ?? 0).toInt() + 1;
    weak[itemId] = {
      'wrong': wrong,
      // পরের দিন আবার আসবে; যত বেশি ভুল, তত ঘন।
      'due': _dayKey(DateTime.now().add(const Duration(days: 1))),
    };
    _box.put('pathWeak', weak);
  }

  static void markRight(String itemId) {
    final weak = weakItems();
    final cur = weak[itemId];
    if (cur == null) return;
    final wrong = ((cur['wrong'] as num?) ?? 1).toInt() - 1;
    if (wrong <= 0) {
      weak.remove(itemId);
    } else {
      weak[itemId] = {
        'wrong': wrong,
        'due': _dayKey(DateTime.now().add(Duration(days: wrong >= 2 ? 1 : 3))),
      };
    }
    _box.put('pathWeak', weak);
  }

  static int weakCount() => weakItems().length;

  // ─── Lesson তৈরি (বিদ্যমান data থেকে, না থাকলে built-in fallback) ───
  static Future<List<PathLesson>> lessons() async {
    final letters = await ArabicSeed.letters();
    final harakat = await ArabicSeed.harakat();
    final words = await ArabicSeed.words();
    final out = <PathLesson>[];

    // ধাপ ১: অক্ষর, ৪টা করে
    final letterItems = letters.isNotEmpty
        ? [
            for (final l in letters)
              PathItem('letter:${l.id}', l.letter, l.name,
                  '${l.example} — ${l.exampleBangla}',
                  letter: l.letter),
          ]
        : [
            for (final e in kMakhraj.entries)
              PathItem('letter:${e.key}', e.key, e.key, '', letter: e.key),
          ];
    for (var i = 0; i < letterItems.length; i += 4) {
      final chunk = letterItems.sublist(
          i, i + 4 > letterItems.length ? letterItems.length : i + 4);
      out.add(PathLesson('s1-${i ~/ 4 + 1}', 1,
          'অক্ষর ${i + 1}–${i + chunk.length}', 'নাম, মাখরাজ, উচ্চারণ', chunk));
    }

    // ধাপ ২ ও ৩: হরকত
    PathItem hItem(HarakaItem h) =>
        PathItem('haraka:${h.id}', h.mark, h.name, h.bangla);
    final basic = harakat
        .where((h) => !h.name.contains('তানভীন') &&
            !h.name.contains('সুকুন') &&
            !h.name.contains('শাদ্দা'))
        .toList();
    final advanced = harakat.where((h) => !basic.contains(h)).toList();
    if (basic.isNotEmpty) {
      out.add(PathLesson('s2-1', 2, 'মূল হরকত', 'ফতহা, কাসরা, দাম্মা',
          basic.map(hItem).toList()));
    } else {
      out.add(const PathLesson('s2-1', 2, 'মূল হরকত', 'ফতহা, কাসরা, দাম্মা', [
        PathItem('haraka:fatha', 'بَ', 'ফতহা', 'ওপরে ছোট দাগ — "আ" ধ্বনি'),
        PathItem('haraka:kasra', 'بِ', 'কাসরা', 'নিচে ছোট দাগ — "ই" ধ্বনি'),
        PathItem('haraka:damma', 'بُ', 'দাম্মা', 'ওপরে ছোট ওয়াও — "উ" ধ্বনি'),
      ]));
    }
    if (advanced.isNotEmpty) {
      out.add(PathLesson('s3-1', 3, 'তানভীন · সুকুন · শাদ্দা',
          'দুই হরকত, থামা, জোর', advanced.map(hItem).toList()));
    } else {
      out.add(const PathLesson(
          's3-1', 3, 'তানভীন · সুকুন · শাদ্দা', 'দুই হরকত, থামা, জোর', [
        PathItem('haraka:tanwin', 'بً', 'তানভীন', 'দুই ফতহা — "আন" ধ্বনি'),
        PathItem('haraka:sukun', 'بْ', 'সুকুন', 'গোল চিহ্ন — স্বর ছাড়া থামা'),
        PathItem('haraka:shadda', 'بَّ', 'শাদ্দা', 'ছোট সিনের মতো — অক্ষরে জোর'),
      ]));
    }

    // ধাপ ৪: শব্দ, ৫টা করে (সর্বোচ্চ ৪ lesson)
    final wordItems = words.isNotEmpty
        ? [
            for (final w in words.take(20))
              PathItem('word:${w.id}', w.arabic, w.reading, w.bangla),
          ]
        : const [
            PathItem('word:kitab', 'كِتَابٌ', 'কিতাবুন', 'বই'),
            PathItem('word:bab', 'بَابٌ', 'বাবুন', 'দরজা'),
            PathItem('word:qalam', 'قَلَمٌ', 'কলামুন', 'কলম'),
            PathItem('word:masjid', 'مَسْجِدٌ', 'মাসজিদুন', 'মসজিদ'),
            PathItem('word:noor', 'نُورٌ', 'নূরুন', 'আলো'),
          ];
    for (var i = 0; i < wordItems.length; i += 5) {
      final chunk = wordItems.sublist(
          i, i + 5 > wordItems.length ? wordItems.length : i + 5);
      out.add(PathLesson('s4-${i ~/ 5 + 1}', 4, 'শব্দ পড়া ${i ~/ 5 + 1}',
          'নিজে পড়ে অর্থ মেলাও', chunk));
    }

    // ধাপ ৫ ও ৬: ছোট আয়াত ও সূরা (data থাকলে সেখান থেকে)
    var ayahItems = <PathItem>[];
    var surahLessons = <PathLesson>[];
    try {
      final surahs = await DeenSeed.surahs();
      for (final idx in [112, 113, 114, 108]) {
        final s = surahs.where((x) => x.index == idx).firstOrNull;
        if (s == null) continue;
        surahLessons.add(PathLesson(
          's6-$idx',
          6,
          'সূরা ${s.name}',
          '${s.ayahs.length} আয়াত পুরোটা পড়া',
          [
            for (final a in s.ayahs)
              PathItem('ayah:$idx:${a.n}', a.ar, a.tl, a.bn),
          ],
        ));
        if (idx == 112) {
          ayahItems = [
            for (final a in s.ayahs)
              PathItem('ayah:$idx:${a.n}', a.ar, a.tl, a.bn),
          ];
        }
      }
    } catch (_) {}
    if (ayahItems.isEmpty) {
      ayahItems = const [
        PathItem('ayah:112:1', 'قُلْ هُوَ اللَّهُ أَحَدٌ', 'কুল হুওয়াল্লাহু আহাদ',
            'বলুন, তিনি আল্লাহ, এক।'),
        PathItem('ayah:112:2', 'اللَّهُ الصَّمَدُ', 'আল্লাহুস সামাদ',
            'আল্লাহ অমুখাপেক্ষী।'),
        PathItem('ayah:112:3', 'لَمْ يَلِدْ وَلَمْ يُولَدْ',
            'লাম ইয়ালিদ ওয়া লাম ইউলাদ', 'তিনি কাউকে জন্ম দেননি, জন্মও নেননি।'),
        PathItem('ayah:112:4', 'وَلَمْ يَكُن لَّهُ كُفُوًا أَحَدٌ',
            'ওয়া লাম ইয়াকুল্লাহু কুফুওয়ান আহাদ', 'তাঁর সমকক্ষ কেউ নেই।'),
      ];
      surahLessons = [
        PathLesson('s6-112', 6, 'সূরা ইখলাস', '৪ আয়াত পুরোটা পড়া', ayahItems),
      ];
    }
    out.add(PathLesson(
        's5-1', 5, 'ছোট আয়াত পড়া', 'সূরা ইখলাস ধরে ধরে', ayahItems));
    out.addAll(surahLessons);
    return out;
  }

  /// আজকের lesson: প্রথম শেষ-না-হওয়া, ধাপের ক্রমে।
  static PathLesson? todaysLesson(List<PathLesson> lessons) {
    final done = doneLessons();
    for (final l in lessons) {
      if (!done.contains(l.id)) return l;
    }
    return null;
  }

  static int currentStage(List<PathLesson> lessons) {
    final today = todaysLesson(lessons);
    return today?.stage ?? 6;
  }

  static bool stageUnlocked(int stage, List<PathLesson> lessons) {
    if (stage <= unlockedStage()) return true;
    final done = doneLessons();
    // আগের ধাপের সব lesson শেষ হলে খুলবে।
    return lessons
        .where((l) => l.stage == stage - 1)
        .every((l) => done.contains(l.id));
  }
}
