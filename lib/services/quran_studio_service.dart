import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/services/ai_enhancer.dart';
import 'package:lifeos/services/deen_seed.dart';
import 'package:lifeos/services/quran_meta_data.dart';

/// কুরআন + Creator Studio-র shared logic: পারা হিসাব, বিষয় খোঁজা,
/// খতম পরিকল্পনা, streak, SRT, তিলাওয়াত audio, AI বিস্তারিত cache,
/// creator content পরিকল্পনা/আইডিয়া/script সংরক্ষণ।
class QuranStudio {
  QuranStudio._();

  static Box get _meta => Hive.box('deen_meta');
  static Box get _arabic => Hive.box('deen_arabic');

  static String bnNum(Object n) {
    const bn = '০১২৩৪৫৬৭৮৯';
    return n.toString().split('').map((ch) {
      final i = ch.codeUnitAt(0);
      return i >= 0x30 && i <= 0x39 ? bn[i - 0x30] : ch;
    }).join();
  }

  // ─── পারা (জুয) ──────────────────────────────────────────────────────
  /// প্রতিটা পারা শুরুর (সূরা, আয়াত)।
  static const juzStarts = <(int, int)>[
    (1, 1),
    (2, 142),
    (2, 253),
    (3, 93),
    (4, 24),
    (4, 148),
    (5, 82),
    (6, 111),
    (7, 88),
    (8, 41),
    (9, 93),
    (11, 6),
    (12, 53),
    (15, 1),
    (17, 1),
    (18, 75),
    (21, 1),
    (23, 1),
    (25, 21),
    (27, 56),
    (29, 46),
    (33, 31),
    (36, 28),
    (39, 32),
    (41, 47),
    (46, 1),
    (51, 31),
    (58, 1),
    (67, 1),
    (78, 1),
  ];

  static int juzOf(int surah, int ayah) {
    var juz = 1;
    for (var i = 0; i < juzStarts.length; i++) {
      final (s, a) = juzStarts[i];
      if (surah > s || (surah == s && ayah >= a)) juz = i + 1;
    }
    return juz;
  }

  /// সূরাটা কোন কোন পারায় পড়েছে, যেমন "পারা ১-৩" বা "পারা ১৫"।
  static String juzLabel(SurahItem s) {
    final first = juzOf(s.index, 1);
    final last = juzOf(s.index, s.ayahCount);
    return first == last
        ? 'পারা ${bnNum(first)}'
        : 'পারা ${bnNum(first)}-${bnNum(last)}';
  }

  static bool surahInJuz(SurahItem s, int juz) =>
      juzOf(s.index, 1) <= juz && juzOf(s.index, s.ayahCount) >= juz;

  static String? specialHint(int surahIndex, {DateTime? now}) {
    final d = now ?? DateTime.now();
    if (surahIndex == 18 && d.weekday == DateTime.friday) {
      return 'জুমুআয় পড়ুন';
    }
    return switch (surahIndex) {
      36 => 'কুরআনের হৃদয়',
      67 => 'রাতে পড়ার সূরা',
      112 || 113 || 114 => 'তিন কুল',
      2 => 'আয়াতুল কুরসি আছে',
      _ => null,
    };
  }

  // ─── চালিয়ে যান / বুকমার্ক / প্রিয় ───────────────────────────────────
  static Map<String, dynamic>? get lastRead {
    final v = _meta.get('quranLastRead');
    if (v is Map) return Map<String, dynamic>.from(v);
    return null;
  }

  static void saveLastRead(int surah, int ayah) {
    _meta.put('quranLastRead', {
      'surah': surah,
      'ayah': ayah,
      'at': DateTime.now().toIso8601String(),
    });
    markReadDay(DateTime.now());
  }

  /// প্রতি সূরায় শেষ পড়ার আয়াত — সূরা আবার খুললে
  /// "যেখানে থেমেছিলেন" থেকে চালিয়ে যাওয়া যায়।
  static int surahPosition(int surah) {
    final v = _meta.get('quranSurahPositions');
    if (v is Map) return (v['$surah'] as num?)?.toInt() ?? 1;
    return 1;
  }

  static void saveSurahPosition(int surah, int ayah) {
    if (ayah < 1) return;
    final v = _meta.get('quranSurahPositions');
    final map = v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
    if (map['$surah'] == ayah) return;
    map['$surah'] = ayah;
    _meta.put('quranSurahPositions', map);
  }

  // ─── Reader পছন্দ (font/দেখানো) — পরেরবারও একই থাকে ────────────────
  static double get readerArabicSize =>
      (_meta.get('quranReaderArabicSize', defaultValue: 25) as num)
          .toDouble()
          .clamp(17, 40);
  static bool get readerShowArabic =>
      _meta.get('quranReaderShowArabic', defaultValue: true) == true;
  static bool get readerShowMeaning =>
      _meta.get('quranReaderShowMeaning', defaultValue: true) == true;
  static bool get readerShowTranslit =>
      _meta.get('quranReaderShowTranslit', defaultValue: true) == true;
  static bool get readerWordByWord =>
      _meta.get('quranReaderWordByWord', defaultValue: false) == true;

  static void saveReaderPrefs({
    required double arabicSize,
    required bool showArabic,
    required bool showMeaning,
    required bool showTranslit,
    required bool wordByWord,
  }) {
    _meta.putAll({
      'quranReaderArabicSize': arabicSize,
      'quranReaderShowArabic': showArabic,
      'quranReaderShowMeaning': showMeaning,
      'quranReaderShowTranslit': showTranslit,
      'quranReaderWordByWord': wordByWord,
    });
  }

  static Set<String> _strSet(String key) {
    final v = _arabic.get(key);
    if (v is List) return v.map((e) => e.toString()).toSet();
    return <String>{};
  }

  static bool toggleInSet(String key, String value) {
    final set = _strSet(key);
    final added = !set.contains(value);
    if (added) {
      set.add(value);
    } else {
      set.remove(value);
    }
    _arabic.put(key, set.toList());
    return added;
  }

  /// আয়াত বুকমার্ক: 'surah:ayah'।
  static Set<String> ayahBookmarks() => _strSet('quranBookmarks');
  static bool toggleAyahBookmark(int surah, int ayah) =>
      toggleInSet('quranBookmarks', '$surah:$ayah');

  /// প্রিয় সূরা নম্বর।
  static Set<int> favoriteSurahs() =>
      _strSet('quranFavSurahs').map(int.tryParse).whereType<int>().toSet();
  static bool toggleFavoriteSurah(int surah) =>
      toggleInSet('quranFavSurahs', '$surah');

  // ─── পড়ার streak ─────────────────────────────────────────────────────
  static String _dayKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static Set<String> readDays() => _strSet('quranReadDays');

  static void markReadDay(DateTime d) {
    final days = readDays()..add(_dayKey(d));
    _arabic.put('quranReadDays', days.toList());
  }

  /// আজ (বা গতকাল) থেকে টানা কত দিন পড়া হয়েছে।
  static int streak({DateTime? today, Set<String>? days}) {
    final set = days ?? readDays();
    var cursor = today ?? DateTime.now();
    if (!set.contains(_dayKey(cursor))) {
      cursor = cursor.subtract(const Duration(days: 1));
      if (!set.contains(_dayKey(cursor))) return 0;
    }
    var count = 0;
    while (set.contains(_dayKey(cursor))) {
      count++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return count;
  }

  // ─── খতম পরিকল্পনা ────────────────────────────────────────────────────
  static const totalAyahs = 6236;

  static ({int perDay, int pagesPerDay, DateTime endDate}) khatmPlan({
    required int days,
    required int alreadyRead,
    DateTime? start,
  }) {
    final remaining = (totalAyahs - alreadyRead).clamp(0, totalAyahs);
    final perDay = days <= 0 ? remaining : (remaining / days).ceil();
    // মুসহাফে প্রায় ৬০৪ পৃষ্ঠা।
    final pages = days <= 0 ? 604 : (604 / days).ceil();
    final s = start ?? DateTime.now();
    return (
      perDay: perDay,
      pagesPerDay: pages,
      endDate: s.add(Duration(days: days <= 0 ? 0 : days - 1)),
    );
  }

  static int get khatmDays =>
      (_meta.get('khatmDays', defaultValue: 30) as num).toInt();
  static void saveKhatmDays(int days) => _meta.put('khatmDays', days);

  // ─── বিষয় খোঁজা ───────────────────────────────────────────────────────
  /// পরিচিত বিষয় → অর্থের লেখায় খোঁজার শব্দ।
  static const topicSynonyms = <String, List<String>>{
    'ধৈর্য': ['ধৈর্য', 'সবর'],
    'রিজিক': ['রিজিক', 'রিযিক', 'জীবিকা'],
    'ক্ষমা': ['ক্ষমা', 'মাফ'],
    'দান': ['দান', 'সদকা'],
    'নামাজ': ['নামাজ', 'সালাত'],
    'জান্নাত': ['জান্নাত'],
    'জাহান্নাম': ['জাহান্নাম'],
    'তাওবা': ['তাওবা', 'তওবা'],
    'কৃতজ্ঞতা': ['কৃতজ্ঞ', 'শুকরিয়া'],
    'পরীক্ষা': ['পরীক্ষা'],
    'মৃত্যু': ['মৃত্যু'],
    'পিতা-মাতা': ['পিতা-মাতা', 'মা-বাবা'],
    'সত্যবাদিতা': ['সত্য'],
    'আল্লাহর রহমত': ['রহমত', 'দয়া'],
  };

  static List<({SurahItem surah, SurahAyah ayah})> searchTopic(
    List<SurahItem> surahs,
    String query, {
    int limit = 60,
  }) {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final terms = topicSynonyms[q] ?? [q];
    final out = <({SurahItem surah, SurahAyah ayah})>[];
    for (final s in surahs) {
      for (final a in s.ayahs) {
        if (terms.any((t) => a.bn.contains(t))) {
          out.add((surah: s, ayah: a));
          if (out.length >= limit) return out;
        }
      }
    }
    return out;
  }

  // ─── তিলাওয়াত audio ───────────────────────────────────────────────────
  /// Islamic Network CDN (AlQuran Cloud), Mishary Rashid Alafasy 128kbps।
  /// URL pattern যাচাই করা: /quran/audio/{bitrate}/{edition}/{globalAyah}.mp3
  static int globalAyahNumber(List<SurahItem> surahs, int surah, int ayah) =>
      globalAyahNumberByIndex(surah, ayah);

  /// পুরো তালিকা load না করেই global নম্বর — metadata থেকেই।
  static int globalAyahNumberByIndex(int surah, int ayah) {
    var sum = 0;
    for (final m in kSurahMeta) {
      if (m.index < surah) sum += m.ayahCount;
    }
    return sum + ayah;
  }

  static String ayahAudioUrl(int globalAyah) =>
      'https://cdn.islamic.network/quran/audio/128/ar.alafasy/$globalAyah.mp3';

  static String ayahAudioUrlFor(int surah, int ayah) =>
      ayahAudioUrl(globalAyahNumberByIndex(surah, ayah));

  /// পুরো সূরার সব আয়াতের audio URL (offline download-এর জন্য)।
  static List<String> surahAudioUrls(int surah, int ayahCount) => [
    for (var a = 1; a <= ayahCount; a++) ayahAudioUrlFor(surah, a),
  ];

  // ─── AI বিস্তারিত ──────────────────────────────────────────────────────
  static Map<String, dynamic>? cachedAiDetail(int surah, int ayah) {
    final v = _meta.get('aiDetail:$surah:$ayah');
    if (v is Map) return Map<String, dynamic>.from(v);
    return null;
  }

  static Future<Map<String, dynamic>?> aiDetail({
    required SurahItem surah,
    required SurahAyah ayah,
  }) async {
    final cached = cachedAiDetail(surah.index, ayah.n);
    if (cached != null) return cached;
    final raw = await AiEnhancer.completeJson(
      'তুমি কুরআন অধ্যয়নের সহায়ক। শুধু JSON দাও, অন্য কিছু নয়। '
          'নিশ্চিত না হলে অনুমানকে তথ্য হিসেবে লিখো না; কাহিনি/শানে নুযূল '
          'জানা না থাকলে খালি রাখো।',
      'সূরা ${surah.name} (${surah.index}), আয়াত ${ayah.n}।\n'
          'আরবি: ${ayah.ar}\nবাংলা অর্থ: ${ayah.bn}\n\n'
          'JSON আকারে দাও: {"context":"প্রসঙ্গ ও পটভূমি বাংলায়",'
          '"story":"কাহিনি থাকলে বাংলায়, না থাকলে খালি",'
          '"explanation":"সহজ ব্যাখ্যা বাংলায়",'
          '"relatedAyahs":[{"surah":2,"ayah":255,"why":"কেন সম্পর্কিত"}],'
          '"relatedHadith":"সম্পর্কিত হাদিসের সারাংশ ও সূত্র, না জানলে খালি",'
          '"amal":"আজকের আমল এক লাইনে"}',
      task: 'কুরআন বিস্তারিত',
    );
    if (raw == null) return null;
    try {
      final cleaned = raw.replaceAll(RegExp(r'```json|```'), '').trim();
      final map = jsonDecode(cleaned);
      if (map is! Map) return null;
      final detail = Map<String, dynamic>.from(map);
      _meta.put('aiDetail:${surah.index}:${ayah.n}', detail);
      return detail;
    } catch (_) {
      return null;
    }
  }

  static List<Map<String, dynamic>> savedDetails() {
    final v = _meta.get('savedAiDetails');
    if (v is List) {
      return v
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return [];
  }

  static void saveDetail(Map<String, dynamic> entry) {
    final list = savedDetails()
      ..removeWhere(
        (e) => e['surah'] == entry['surah'] && e['ayah'] == entry['ayah'],
      )
      ..insert(0, entry);
    _meta.put('savedAiDetails', list);
  }

  // ─── Creator Studio সংরক্ষণ ───────────────────────────────────────────
  static String get channelName =>
      _meta.get('creatorChannel', defaultValue: '') as String;
  static void saveChannelName(String name) =>
      _meta.put('creatorChannel', name.trim());

  static List<Map<String, dynamic>> _mapList(String key) {
    final v = _meta.get(key);
    if (v is List) {
      return v
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return [];
  }

  /// Content পরিকল্পনা: {surah, ayah, title, date, done}
  static List<Map<String, dynamic>> contentPlan() =>
      _mapList('creatorContentPlan');
  static void saveContentPlan(List<Map<String, dynamic>> list) =>
      _meta.put('creatorContentPlan', list);

  /// আইডিয়া খাতা: {text, at}
  static List<Map<String, dynamic>> ideas() => _mapList('creatorIdeas');
  static void saveIdeas(List<Map<String, dynamic>> list) =>
      _meta.put('creatorIdeas', list);

  /// Script: {title, body, at}
  static List<Map<String, dynamic>> scripts() => _mapList('creatorScripts');
  static void saveScripts(List<Map<String, dynamic>> list) =>
      _meta.put('creatorScripts', list);

  // ─── SRT caption ──────────────────────────────────────────────────────
  /// আয়াতের অর্থকে বাক্য ধরে ভাগ করে SRT বানায় (প্রতি বাক্য ~৩ সেকেন্ড,
  /// লম্বা বাক্যে বেশি)। Remotion-এ সরাসরি বসানো যাবে।
  static String buildSrt({
    required String arabic,
    required String meaning,
    required String reference,
    int secondsPerCue = 3,
  }) {
    final cues = <String>[];
    if (arabic.trim().isNotEmpty) cues.add(arabic.trim());
    final sentences = meaning
        .split(RegExp(r'(?<=[।.!?])\s+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty);
    cues.addAll(sentences);
    if (reference.trim().isNotEmpty) cues.add(reference.trim());
    if (cues.isEmpty) return '';

    String stamp(int seconds) {
      final h = seconds ~/ 3600;
      final m = (seconds % 3600) ~/ 60;
      final s = seconds % 60;
      String two(int v) => v.toString().padLeft(2, '0');
      return '${two(h)}:${two(m)}:${two(s)},000';
    }

    final buf = StringBuffer();
    var t = 0;
    for (var i = 0; i < cues.length; i++) {
      final extra = (cues[i].length / 45).floor();
      final dur = secondsPerCue + extra;
      buf.writeln(i + 1);
      buf.writeln('${stamp(t)} --> ${stamp(t + dur)}');
      buf.writeln(cues[i]);
      buf.writeln();
      t += dur;
    }
    return buf.toString();
  }
}

/// Native MediaPlayer channel — তিলাওয়াত streaming + download cache।
/// Kotlin পাশে MainActivity-তে `lifeos/audio` channel।
/// Cache ফাইল: filesDir/tilawat_cache/{globalAyah}.mp3 — একবার
/// download হলে পরে internet ছাড়াই বাজে।
class TilawatPlayer {
  TilawatPlayer._();
  static const _ch = MethodChannel('lifeos/audio');

  static void Function()? _onCompleted;
  static void Function()? _onError;
  static void Function(int done, int total)? _onDownloadProgress;
  static bool _handlerReady = false;

  static void _ensureHandler() {
    if (_handlerReady) return;
    _handlerReady = true;
    _ch.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'completed':
          _onCompleted?.call();
        case 'error':
          _onError?.call();
        case 'downloadProgress':
          final args = call.arguments;
          if (args is Map) {
            _onDownloadProgress?.call(
              (args['done'] as num?)?.toInt() ?? 0,
              (args['total'] as num?)?.toInt() ?? 0,
            );
          }
      }
      return null;
    });
  }

  /// [url] চালায়; cache থাকলে সেখান থেকে, না থাকলে download
  /// করে cache-এ রেখে। শুরু হলে true, ব্যর্থ হলে false।
  static Future<bool> play(String url, {bool cache = true}) async {
    _ensureHandler();
    try {
      final r = await _ch.invokeMethod<bool>('play', {
        'url': url,
        'cache': cache,
      });
      return r ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<void> pause() async {
    try {
      await _ch.invokeMethod('pause');
    } catch (_) {}
  }

  static Future<bool> resume() async {
    try {
      return await _ch.invokeMethod<bool>('resume') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> stop() async {
    try {
      await _ch.invokeMethod('stop');
    } catch (_) {}
  }

  /// কয়টা URL ইতিমধ্যে offline cache-এ আছে।
  static Future<int> cachedCount(List<String> urls) async {
    try {
      return await _ch.invokeMethod<int>('cachedCount', {'urls': urls}) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  /// সব URL download করে cache-এ রাখে (আগে থাকলে বাদ)।
  /// ফেরত: সফল সংখ্যা। [onProgress] প্রতি ফাইলে ডাকে।
  static Future<int> downloadAll(
    List<String> urls, {
    void Function(int done, int total)? onProgress,
  }) async {
    _ensureHandler();
    _onDownloadProgress = onProgress;
    try {
      return await _ch.invokeMethod<int>('downloadAll', {'urls': urls}) ?? 0;
    } catch (_) {
      return 0;
    } finally {
      if (identical(_onDownloadProgress, onProgress)) {
        _onDownloadProgress = null;
      }
    }
  }

  static Future<void> cancelDownload() async {
    try {
      await _ch.invokeMethod('cancelDownload');
    } catch (_) {}
  }

  /// শেষ হওয়ার খবর: native পাশ থেকে 'completed' আসে।
  static void onCompleted(void Function() handler) {
    _ensureHandler();
    _onCompleted = handler;
  }

  /// বাজাতে গিয়ে ভুল হলে (network/cache নষ্ট) — পরের আয়াতে
  /// নিজে এগোয় না, পর্দা থামিয়ে জানায়।
  static void onError(void Function() handler) {
    _ensureHandler();
    _onError = handler;
  }
}
