import 'dart:convert';

import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;

/// হাদিস লাইব্রেরি — fawazahmed0/hadith-api (jsDelivr) থেকে
/// অধ্যায় ধরে আরবি+বাংলা টেনে Hive-তে cache, offline পড়া।
///
/// উৎস: open dataset; অনুবাদকের নাম dataset-এ নেই, তাই পর্দায়
/// যাচাইয়ের কথা (sunnah.com) লেখা থাকে। পুরো কিতাব একবারে
/// নামানো হয় না — অধ্যায় খুললেই শুধু সেই অধ্যায় আসে।
class HadithBook {
  final String id;
  final String nameBn;
  final String nameEn;

  /// আনুমানিক হাদিস সংখ্যা (dataset অনুযায়ী, প্রদর্শনের জন্য)।
  final int approxCount;
  const HadithBook(this.id, this.nameBn, this.nameEn, this.approxCount);
}

const List<HadithBook> kHadithBooks = [
  HadithBook('bukhari', 'সহিহ বুখারী', 'Sahih al Bukhari', 7563),
  HadithBook('muslim', 'সহিহ মুসলিম', 'Sahih Muslim', 7563),
  HadithBook('abudawud', 'সুনান আবু দাউদ', 'Sunan Abu Dawud', 5274),
  HadithBook('tirmidhi', 'জামে তিরমিজি', 'Jami At Tirmidhi', 3956),
  HadithBook('nasai', 'সুনান নাসাঈ', 'Sunan an Nasai', 5758),
  HadithBook('ibnmajah', 'সুনান ইবনে মাজাহ', 'Sunan Ibn Majah', 4341),
  HadithBook('malik', 'মুয়াত্তা মালিক', 'Muwatta Malik', 1858),
  HadithBook('nawawi', 'চল্লিশ হাদিস (নববী)', 'Forty Hadith of an-Nawawi', 42),
];

class HadithSection {
  final int number;
  final String name;
  const HadithSection(this.number, this.name);
}

class LibraryHadith {
  final String bookId;
  final int number;
  final String arabic;
  final String bangla;
  final String grade;
  const LibraryHadith({
    required this.bookId,
    required this.number,
    required this.arabic,
    required this.bangla,
    this.grade = '',
  });

  String get id => 'lib:$bookId:$number';

  Map<String, dynamic> toJson() => {
        'n': number,
        'a': arabic,
        'b': bangla,
        'g': grade,
      };

  factory LibraryHadith.fromJson(String bookId, Map<String, dynamic> m) =>
      LibraryHadith(
        bookId: bookId,
        number: (m['n'] as num?)?.toInt() ?? 0,
        arabic: (m['a'] as String?) ?? '',
        bangla: (m['b'] as String?) ?? '',
        grade: (m['g'] as String?) ?? '',
      );
}

typedef HadithFetcher = Future<String?> Function(Uri uri);

abstract final class HadithLibrary {
  static const _base =
      'https://cdn.jsdelivr.net/gh/fawazahmed0/hadith-api@1';
  static const _boxName = 'hadith_cache';

  /// Test-এ mock বসানো যায়।
  static HadithFetcher fetcher = _defaultFetch;

  static Future<String?> _defaultFetch(Uri uri) async {
    try {
      final r = await http.get(uri).timeout(const Duration(seconds: 25));
      if (r.statusCode != 200) return null;
      return utf8.decode(r.bodyBytes);
    } catch (_) {
      return null;
    }
  }

  static Future<Box> _box() async => Hive.isBoxOpen(_boxName)
      ? Hive.box(_boxName)
      : await Hive.openBox(_boxName);

  /// কিতাবের অধ্যায় তালিকা: cache আগে, না থাকলে info.json থেকে
  /// শুধু ওই কিতাবের অংশ রাখা হয়।
  static Future<List<HadithSection>> sections(String bookId) async {
    final box = await _box();
    final cached = box.get('sections:$bookId');
    if (cached is String && cached.isNotEmpty) {
      return _parseSections(cached);
    }
    final body = await fetcher(Uri.parse('$_base/info.json'));
    if (body == null) return const [];
    try {
      final data = jsonDecode(body) as Map<String, dynamic>;
      final meta =
          (data[bookId] as Map<String, dynamic>?)?['metadata']
              as Map<String, dynamic>?;
      final secs = meta?['sections'] as Map<String, dynamic>? ?? const {};
      final encoded = jsonEncode(secs);
      await box.put('sections:$bookId', encoded);
      return _parseSections(encoded);
    } catch (_) {
      return const [];
    }
  }

  static List<HadithSection> _parseSections(String encoded) {
    try {
      final secs = jsonDecode(encoded) as Map<String, dynamic>;
      final list = <HadithSection>[];
      for (final e in secs.entries) {
        final n = int.tryParse(e.key) ?? 0;
        final name = e.value.toString().trim();
        if (n <= 0 || name.isEmpty) continue;
        list.add(HadithSection(n, name));
      }
      list.sort((a, b) => a.number.compareTo(b.number));
      return list;
    } catch (_) {
      return const [];
    }
  }

  /// এক অধ্যায়ের হাদিস (আরবি+বাংলা মিলিয়ে)। Cache থাকলে offline।
  static Future<List<LibraryHadith>> sectionHadiths(
      String bookId, int section) async {
    final box = await _box();
    final key = 'sec:$bookId:$section';
    final cached = box.get(key);
    if (cached is String && cached.isNotEmpty) {
      return _decodeHadiths(bookId, cached);
    }
    final ben = await fetcher(Uri.parse(
        '$_base/editions/ben-$bookId/sections/$section.min.json'));
    if (ben == null) return const [];
    final ara = await fetcher(Uri.parse(
        '$_base/editions/ara-$bookId/sections/$section.min.json'));
    final list = mergeEditions(bookId, ben, ara);
    if (list.isNotEmpty) {
      await box.put(key, jsonEncode([for (final h in list) h.toJson()]));
    }
    return list;
  }

  static List<LibraryHadith> _decodeHadiths(String bookId, String encoded) {
    try {
      final list = jsonDecode(encoded) as List;
      return [
        for (final e in list)
          LibraryHadith.fromJson(bookId, e as Map<String, dynamic>),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// বাংলা ও আরবি edition হাদিস নম্বর ধরে মেলানো।
  static List<LibraryHadith> mergeEditions(
      String bookId, String benJson, String? araJson) {
    Map<int, Map<String, dynamic>> byNumber(String? body) {
      final map = <int, Map<String, dynamic>>{};
      if (body == null) return map;
      try {
        final data = jsonDecode(body) as Map<String, dynamic>;
        for (final h in (data['hadiths'] as List? ?? const [])) {
          final m = h as Map<String, dynamic>;
          final n = (m['hadithnumber'] as num?)?.toInt();
          if (n != null) map[n] = m;
        }
      } catch (_) {}
      return map;
    }

    final ben = byNumber(benJson);
    final ara = byNumber(araJson);
    final numbers = ben.keys.toList()..sort();
    return [
      for (final n in numbers)
        LibraryHadith(
          bookId: bookId,
          number: n,
          arabic: (ara[n]?['text'] as String? ?? '').trim(),
          bangla: (ben[n]?['text'] as String? ?? '').trim(),
          grade: _gradeLabel(ben[n]?['grades']),
        ),
    ];
  }

  static String _gradeLabel(dynamic grades) {
    if (grades is List && grades.isNotEmpty) {
      final g = grades.first;
      if (g is Map && (g['grade'] as String? ?? '').isNotEmpty) {
        return g['grade'] as String;
      }
    }
    return '';
  }

  /// Cache-এ থাকা সব হাদিসে খোঁজা (offline; নামানো অধ্যায়গুলোতে)।
  static Future<List<LibraryHadith>> searchCached(String query) async {
    final q = query.trim();
    if (q.length < 2) return const [];
    final box = await _box();
    final out = <LibraryHadith>[];
    for (final key in box.keys) {
      final k = key.toString();
      if (!k.startsWith('sec:')) continue;
      final bookId = k.split(':')[1];
      final v = box.get(key);
      if (v is! String) continue;
      for (final h in _decodeHadiths(bookId, v)) {
        if (h.bangla.contains(q) ||
            h.arabic.contains(q) ||
            h.number.toString() == q) {
          out.add(h);
          if (out.length >= 100) return out;
        }
      }
    }
    return out;
  }

  static Future<int> cachedSectionCount() async {
    final box = await _box();
    return box.keys.where((k) => k.toString().startsWith('sec:')).length;
  }

  /// আজকের হাদিস: চল্লিশ হাদিস থেকে দিন অনুযায়ী, cache-এ রাখা
  /// হলে offline-ও পাওয়া যায়; না থাকলে null (আগের ২০টা চলবে)।
  static Future<LibraryHadith?> todayHadith(DateTime now) async {
    final box = await _box();
    final cached = box.get('nawawi:all');
    List<LibraryHadith> list;
    if (cached is String && cached.isNotEmpty) {
      list = _decodeHadiths('nawawi', cached);
    } else {
      final ben = await fetcher(
          Uri.parse('$_base/editions/ben-nawawi.min.json'));
      if (ben == null) return null;
      final ara = await fetcher(
          Uri.parse('$_base/editions/ara-nawawi.min.json'));
      list = mergeEditions('nawawi', ben, ara);
      if (list.isEmpty) return null;
      await box.put(
          'nawawi:all', jsonEncode([for (final h in list) h.toJson()]));
    }
    if (list.isEmpty) return null;
    final idx = now.difference(DateTime(2026)).inDays.abs() % list.length;
    return list[idx];
  }
}
