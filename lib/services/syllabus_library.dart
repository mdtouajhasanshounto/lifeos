import 'dart:io';

import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'content_repository.dart';
import 'deen_store.dart';
import 'shibir_report.dart';
import 'syllabus_books_data.dart';

/// ডিজিটাল সিলেবাস + বই পড়া + হাদিস পড়ার হিসাব।
///
/// বইয়ের তালিকা icsbook.info-র সিলেবাস পেজ থেকে (2026-12-20),
/// data ফাইল syllabus_books_data.dart-এ। PDF islamic_data repo-র
/// `books/<id>.pdf` থেকে, একবার নামালে offline cache-এ থাকে।
/// available=false বইয়ের PDF এখনো repo-তে নেই।
class SyllabusBook {
  final String id;
  final String title;
  final String author;
  final String level; // karmi | sathi | member
  final String subject;
  final int totalPages;
  final bool example;
  final bool available;

  const SyllabusBook({
    required this.id,
    required this.title,
    this.author = '',
    required this.level,
    required this.subject,
    this.totalPages = 0,
    this.example = false,
    this.available = true,
  });

  String get pdfPath => 'books/$id.pdf';
}

abstract final class SyllabusData {
  static const levels = <(String, String)>[
    ('karmi', 'কর্মী'),
    ('sathi', 'সাথী'),
    ('member', 'সদস্য'),
  ];

  static List<String> get subjects =>
      {for (final b in books) b.subject}.toList();

  static const books = syllabusBooksData;

  /// মুখস্থ সূরা (সাথী স্তরে ফাতিহা ও ফিল থেকে নাস — প্রকাশিত
  /// সিলেবাস সারাংশ অনুযায়ী)। সূরা নম্বর।
  static const memorizeSurahs = <int>[
    1,
    105,
    106,
    107,
    108,
    109,
    110,
    111,
    112,
    113,
    114,
  ];
}

class SyllabusStore {
  SyllabusStore._();

  static Box get _box => Hive.box('deen_meta');

  static String get level => _box.get('syllabus_level')?.toString() ?? 'sathi';
  static Future<void> setLevel(String v) => _box.put('syllabus_level', v);

  // ─── বইয়ের অগ্রগতি ────────────────────────────────────────────────
  static int pagesRead(String bookId) =>
      (_box.get('book_pages_$bookId') as num?)?.toInt() ?? 0;

  static bool bookDone(String bookId) => _box.get('book_done_$bookId') == true;

  static int lastPage(String bookId) =>
      (_box.get('book_lastpage_$bookId') as num?)?.toInt() ?? 1;

  static List<int> bookmarks(String bookId) {
    final v = _box.get('book_marks_$bookId');
    return v is List ? [for (final e in v) (e as num).toInt()] : const [];
  }

  /// পৃষ্ঠা এগিয়ে গেলে রিপোর্টে সাহিত্য পৃষ্ঠা নিজে যোগ হয়
  /// (একই পৃষ্ঠা আবার পড়লে দ্বিগুণ নয় — সর্বোচ্চ পৃষ্ঠা ধরে)।
  static Future<void> setPagesRead(SyllabusBook book, int pages) async {
    final before = pagesRead(book.id);
    final clamped = pages.clamp(
      0,
      book.totalPages == 0 ? 99999 : book.totalPages,
    );
    await _box.put('book_pages_${book.id}', clamped);
    if (clamped > before) {
      await ReportAutoAdd.add(
        'lit_islamic',
        (clamped - before).toDouble(),
        source: 'book:${book.id}',
      );
    }
    if (book.totalPages > 0 && clamped >= book.totalPages) {
      await _box.put('book_done_${book.id}', true);
    }
  }

  static Future<void> setBookDone(String bookId, bool done) =>
      _box.put('book_done_$bookId', done);

  static Future<void> setLastPage(String bookId, int page) =>
      _box.put('book_lastpage_$bookId', page);

  static Future<void> toggleBookmark(String bookId, int page) async {
    final marks = [...bookmarks(bookId)];
    marks.contains(page) ? marks.remove(page) : marks.add(page);
    marks.sort();
    await _box.put('book_marks_$bookId', marks);
  }

  // ─── মুখস্থ ─────────────────────────────────────────────────────────
  static bool surahMemorized(int surah) =>
      _box.get('syllabus_mem_$surah') == true;
  static Future<void> setSurahMemorized(int surah, bool v) =>
      _box.put('syllabus_mem_$surah', v);

  // ─── PDF offline cache ─────────────────────────────────────────────
  /// islamic_data repo থেকে PDF নামিয়ে cache; থাকলে cache থেকেই।
  /// না পেলে null (repo-তে এখনো PDF নেই — সৎ বার্তা UI দেবে)।
  static Future<File?> pdfFile(SyllabusBook book) async {
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/books/${book.id}.pdf');
    if (await file.exists() && await file.length() > 0) return file;
    try {
      final res = await http
          .get(Uri.parse('${ContentRepository.repoBase}${book.pdfPath}'))
          .timeout(const Duration(seconds: 30));
      if (res.statusCode != 200 || res.bodyBytes.length < 100) return null;
      await file.parent.create(recursive: true);
      await file.writeAsBytes(res.bodyBytes);
      return file;
    } catch (_) {
      return null;
    }
  }

  static Future<bool> pdfCached(String bookId) async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/books/$bookId.pdf').exists();
  }
}

/// পড়া থেকে শিবির রিপোর্টে নিজে যোগ — একই জিনিস দ্বিগুণ নয়।
/// প্রতিটা উৎসের আজকের যোগ আলাদা key-তে মনে থাকে; রিপোর্টের
/// মান হাতে বদলানো থাকলেও তার ওপরে যোগ হয়।
abstract final class ReportAutoAdd {
  static Box get _box => Hive.box('deen_meta');

  static Future<void> add(
    String field,
    double delta, {
    required String source,
  }) async {
    if (delta <= 0 || !ShibirStore.enabled) return;
    final today = DateTime.now();
    final key = 'autoadd_${DeenStore.dayKey(today)}_${source}_$field';
    final already = (_box.get(key) as num?)?.toDouble() ?? 0;
    await _box.put(key, already + delta);
    final values = ShibirStore.day(today);
    final max = ShibirForm.fieldById(field).max;
    values[field] = ((values[field] ?? 0) + delta).clamp(0, max);
    await ShibirStore.saveDay(
      today,
      values,
      prayerManual: ShibirStore.prayerManual(today),
    );
  }

  /// কুরআন পড়া: আয়াত দেখা হলে একবারই গোনা (সূরা:আয়াত ধরে)।
  static Future<void> quranAyahSeen(int surah, int ayah) =>
      quranAyahsSeen(surah, [ayah]);

  /// একসঙ্গে অনেক আয়াত — reader scroll থামলে একবারই লেখে।
  /// আগে প্রতি কার্ড build-এ আলাদা Hive লেখা হতো, scroll-এ lag।
  static Future<void> quranAyahsSeen(int surah, Iterable<int> ayahs) async {
    if (!ShibirStore.enabled) return;
    final today = DateTime.now();
    final key = 'quran_seen_${DeenStore.dayKey(today)}';
    final seen = <String>{
      for (final e in (_box.get(key) as List? ?? const [])) e.toString(),
    };
    var added = 0;
    for (final ayah in ayahs) {
      if (seen.add('$surah:$ayah')) added++;
    }
    if (added == 0) return;
    await _box.put(key, seen.toList());
    final surahsToday = seen.map((s) => s.split(':').first).toSet().length;
    final values = ShibirStore.day(today);
    values['quran_ayah'] = ((values['quran_ayah'] ?? 0) + added).clamp(0, 6236);
    if ((values['quran_surah'] ?? 0) < surahsToday) {
      values['quran_surah'] = surahsToday.toDouble();
    }
    await ShibirStore.saveDay(
      today,
      values,
      prayerManual: ShibirStore.prayerManual(today),
    );
  }

  /// হাদিস পড়া টিক: একই হাদিস দিনে একবারই গোনা।
  static Future<bool> hadithRead(String hadithId) async {
    final today = DateTime.now();
    final key = 'hadith_read_${DeenStore.dayKey(today)}';
    final seen = <String>{
      for (final e in (_box.get(key) as List? ?? const [])) e.toString(),
    };
    final isNew = !seen.contains(hadithId);
    if (isNew) {
      seen.add(hadithId);
      await _box.put(key, seen.toList());
      await add('hadith_count', 1, source: 'hadith');
    }
    // সবসময়ের পড়া তালিকাও থাকে (progress-এর জন্য)।
    final allKey = 'hadith_read_all';
    final all = <String>{
      for (final e in (_box.get(allKey) as List? ?? const [])) e.toString(),
    }..add(hadithId);
    await _box.put(allKey, all.toList());
    return isNew;
  }

  static Set<String> hadithReadAll() {
    final v = Hive.box('deen_meta').get('hadith_read_all');
    return v is List ? {for (final e in v) e.toString()} : const {};
  }

  static int hadithReadToday() {
    final v = Hive.box('deen_meta')
        .get('hadith_read_${DeenStore.dayKey(DateTime.now())}');
    return v is List ? v.length : 0;
  }
}
