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

  String get bookNameBn => kHadithBooks
      .firstWhere(
        (b) => b.id == bookId,
        orElse: () => HadithBook(bookId, bookId, bookId, 0),
      )
      .nameBn;

  Map<String, dynamic> toJson() => {
    'n': number,
    'a': arabic,
    'b': bangla,
    'g': grade,
  };

  /// Favourite তালিকায় পুরো হাদিস থাকে (offline পড়ার জন্য),
  /// তাই bookId-ও সঙ্গে রাখা হয়।
  Map<String, dynamic> toFavJson() => {'book': bookId, ...toJson()};

  factory LibraryHadith.fromFavJson(Map<String, dynamic> m) =>
      LibraryHadith.fromJson((m['book'] as String?) ?? '', m);

  factory LibraryHadith.fromJson(String bookId, Map<String, dynamic> m) =>
      LibraryHadith(
        bookId: bookId,
        number: (m['n'] as num?)?.toInt() ?? 0,
        arabic: (m['a'] as String?) ?? '',
        bangla: (m['b'] as String?) ?? '',
        grade: (m['g'] as String?) ?? '',
      );
}

/// এক কিতাবে শেষ পড়ার জায়গা — অধ্যায় + হাদিস নম্বর।
class HadithResume {
  final String bookId;
  final int sectionNumber;
  final String sectionName;
  final int hadithNumber;
  final DateTime updatedAt;
  const HadithResume({
    required this.bookId,
    required this.sectionNumber,
    required this.sectionName,
    required this.hadithNumber,
    required this.updatedAt,
  });

  HadithBook get book => kHadithBooks.firstWhere(
    (b) => b.id == bookId,
    orElse: () => HadithBook(bookId, bookId, bookId, 0),
  );

  Map<String, dynamic> toJson() => {
    'book': bookId,
    'section': sectionNumber,
    'sectionName': sectionName,
    'hadith': hadithNumber,
    'at': updatedAt.toIso8601String(),
  };

  factory HadithResume.fromJson(Map<String, dynamic> m) => HadithResume(
    bookId: (m['book'] as String?) ?? '',
    sectionNumber: (m['section'] as num?)?.toInt() ?? 0,
    sectionName: (m['sectionName'] as String?) ?? '',
    hadithNumber: (m['hadith'] as num?)?.toInt() ?? 0,
    updatedAt:
        DateTime.tryParse((m['at'] as String?) ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0),
  );
}

typedef HadithFetcher = Future<String?> Function(Uri uri);

abstract final class HadithLibrary {
  static const _base = 'https://cdn.jsdelivr.net/gh/fawazahmed0/hadith-api@1';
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
    String bookId,
    int section,
  ) async {
    final box = await _box();
    final key = 'sec:$bookId:$section';
    final cached = box.get(key);
    if (cached is String && cached.isNotEmpty) {
      return _decodeHadiths(bookId, cached);
    }
    final ben = await fetcher(
      Uri.parse('$_base/editions/ben-$bookId/sections/$section.min.json'),
    );
    if (ben == null) return const [];
    final ara = await fetcher(
      Uri.parse('$_base/editions/ara-$bookId/sections/$section.min.json'),
    );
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
    String bookId,
    String benJson,
    String? araJson,
  ) {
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

  // ─── পছন্দের হাদিস (পরে পড়ব) ─────────────────────────────────────
  static const _favKey = 'favourites';

  static Future<List<LibraryHadith>> favourites() async {
    final box = await _box();
    final v = box.get(_favKey);
    if (v is! String || v.isEmpty) return const [];
    try {
      final list = jsonDecode(v) as List;
      return [
        for (final e in list)
          LibraryHadith.fromFavJson(e as Map<String, dynamic>),
      ];
    } catch (_) {
      return const [];
    }
  }

  static Future<Set<String>> favouriteIds() async =>
      (await favourites()).map((h) => h.id).toSet();

  /// যোগ/বাদ — ফেরত true হলে এখন পছন্দের তালিকায় আছে।
  static Future<bool> toggleFavourite(LibraryHadith h) async {
    final box = await _box();
    final list = [...await favourites()];
    final i = list.indexWhere((e) => e.id == h.id);
    final added = i < 0;
    if (added) {
      list.insert(0, h);
      if (list.length > 500) list.removeRange(500, list.length);
    } else {
      list.removeAt(i);
    }
    await box.put(_favKey, jsonEncode([for (final e in list) e.toFavJson()]));
    return added;
  }

  // ─── শেষ পড়ার জায়গা (resume) ────────────────────────────────────
  /// প্রতি কিতাবে আলাদা করে save — scroll থামলেই হালনাগাদ হয়,
  /// পরে এক চাপে সেই হাদিসে ফেরা যায়, নতুন করে scroll নয়।
  static Future<void> saveResume(HadithResume resume) async {
    if (resume.bookId.isEmpty ||
        resume.sectionNumber <= 0 ||
        resume.hadithNumber <= 0) {
      return;
    }
    final box = await _box();
    await box.put('resume:${resume.bookId}', jsonEncode(resume.toJson()));
  }

  static Future<HadithResume?> resumeFor(String bookId) async {
    final box = await _box();
    final v = box.get('resume:$bookId');
    if (v is! String || v.isEmpty) return null;
    try {
      return HadithResume.fromJson(jsonDecode(v) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  /// সব কিতাবের মধ্যে সবচেয়ে recent জায়গা (হাদিস home-এর কার্ডে)।
  static Future<HadithResume?> lastResume() async {
    final box = await _box();
    HadithResume? best;
    for (final key in box.keys) {
      if (!key.toString().startsWith('resume:')) continue;
      final v = box.get(key);
      if (v is! String) continue;
      try {
        final r = HadithResume.fromJson(jsonDecode(v) as Map<String, dynamic>);
        if (best == null || r.updatedAt.isAfter(best.updatedAt)) best = r;
      } catch (_) {}
    }
    return best;
  }

  /// অধ্যায়ের ইংরেজি নামের বাংলা রূপ — dataset-এ বাংলা নাম নেই,
  /// পরিচিত অধ্যায়গুলোর প্রচলিত বাংলা নাম দেওয়া হলো; না মিললে
  /// ইংরেজি নামই থাকে (বানানো নাম নয়)।
  static String sectionNameBn(String name) {
    final key = name.trim().toLowerCase();
    const map = <String, String>{
      'revelation': 'ওহী',
      'belief': 'ঈমান',
      'knowledge': 'জ্ঞান',
      'ablutions (wudu\')': 'অজু',
      'bathing (ghusl)': 'গোসল',
      'menstrual periods': 'হায়েজ',
      'rubbing hands and feet with dust (tayammum)': 'তায়াম্মুম',
      'prayers (salat)': 'নামাজ',
      'times of the prayers': 'নামাজের সময়',
      'call to prayers (adhaan)': 'আজান',
      'friday prayer': 'জুমুআর নামাজ',
      'fear prayer': 'ভয়ের নামাজ',
      'the two festivals (eids)': 'দুই ঈদ',
      'witr prayer': 'বিতর নামাজ',
      'invoking allah for rain (istisqaa)': 'বৃষ্টির দোয়া (ইস্তিসকা)',
      'eclipses': 'গ্রহণ',
      'prostration during recital of qur\'an': 'কুরআন তিলাওয়াতে সিজদা',
      'shortening the prayers (at-taqseer)': 'নামাজ কসর',
      'prayer at night (tahajjud)': 'তাহাজ্জুদ',
      'funerals (al-janaa\'iz)': 'জানাজা',
      'obligatory charity tax (zakat)': 'যাকাত',
      'pilgrimage (hajj)': 'হজ',
      'minor pilgrimage (\'umra)': 'উমরা',
      'fasting': 'রোজা',
      'praying at night in ramadan (taraweeh)': 'তারাবীহ',
      'virtues of the night of qadr': 'লাইলাতুল কদরের ফজিলত',
      'retiring to a mosque for remembrance of allah (i\'tikaf)': 'ইতিকাফ',
      'sales and trade': 'বেচাকেনা',
      'marriage (nikah)': 'বিয়ে (নিকাহ)',
      'divorce': 'তালাক',
      'good manners and form (al-adab)': 'আদব ও শিষ্টাচার',
      'invocations': 'দোয়া',
      'to make the heart tender (ar-riqaq)': 'মন নরম করা (রিকাক)',
      'divine will (al-qadar)': 'তাকদীর',
      'oaths and vows': 'কসম ও মানত',
      'expiation for unfulfilled oaths': 'কসমের কাফফারা',
      'laws of inheritance (al-faraa\'id)': 'মীরাস (উত্তরাধিকার)',
      'limits and punishments set by allah (hudood)': 'হুদূদ',
      'blood money (ad-diyat)': 'দিয়াত',
      'afflictions and the end of the world': 'ফিতনা ও কিয়ামত',
      'judgments (ahkaam)': 'বিচার (আহকাম)',
      'wishes': 'আকাঙ্ক্ষা',
      'holding fast to the qur\'an and sunnah': 'কুরআন ও সুন্নাহ আঁকড়ে ধরা',
      'oneness, uniqueness of allah (tawheed)': 'তাওহীদ',
      'purification (kitab al-taharah)': 'পবিত্রতা (তাহারাত)',
      'the book of purification': 'পবিত্রতা',
      'the book of prayer': 'নামাজ',
      'the book of zakat': 'যাকাত',
      'the book of fasting': 'রোজা',
      'the book of pilgrimage': 'হজ',
      'the book of marriage': 'বিয়ে',
      'the book of divorce': 'তালাক',
      'the book of business transactions': 'ব্যবসা-বাণিজ্য',
      'the book of hunting, slaughter, and what may be eaten': 'শিকার ও জবাই',
      'the book on food': 'খাবার',
      'the book on drinks': 'পানীয়',
      'the book on clothing': 'পোশাক',
      'the book on medicine': 'চিকিৎসা',
      'the book on general behavior': 'আচরণ',
      'the book on supplication': 'দোয়া',
      'the book on the description of paradise': 'জান্নাতের বর্ণনা',
      'the book on the description of the day of judgment': 'কিয়ামতের বর্ণনা',
      'the book on faith': 'ঈমান',
      'the book on knowledge': 'জ্ঞান',
      'the book on purification': 'পবিত্রতা',
      'chapters on purification': 'পবিত্রতা',
      'chapters on prayer': 'নামাজ',
      'chapters on fasting': 'রোজা',
      'chapters on zakat': 'যাকাত',
      'chapters on hajj': 'হজ',
      'chapters on marriage': 'বিয়ে',
      'chapters on divorce': 'তালাক',
      'chapters on business': 'ব্যবসা',
      'chapters on food': 'খাবার',
      'chapters on drinks': 'পানীয়',
      'chapters on clothing': 'পোশাক',
      'chapters on medicine': 'চিকিৎসা',
      'chapters on supplication': 'দোয়া',
      'chapters on knowledge': 'জ্ঞান',
      'the book of the virtues of the qur\'an': 'কুরআনের ফজিলত',
      'virtues of the qur\'an': 'কুরআনের ফজিলত',
      'virtues and merits of the prophet (pbuh) and his companions':
          'নবী (সা.) ও সাহাবাদের ফজিলত',
      'the book of the characteristics of the day of judgment':
          'কিয়ামতের বৈশিষ্ট্য',
      'the book of paradise, its description, its bounties and its inhabitants':
          'জান্নাতের বর্ণনা',
      'the book of tribulations and portents of the last hour':
          'ফিতনা ও কিয়ামতের আলামত',
      'the book of piety and softening of hearts': 'তাকওয়া ও মন নরম করা',
      'the book of destiny': 'তাকদীর',
      'the book of knowledge': 'জ্ঞান',
      'the book of remembrance, supplication, repentance and seeking forgiveness':
          'যিকির, দোয়া ও তওবা',
      'the book of the remembrance of death and softening of hearts':
          'মৃত্যু স্মরণ',
      'introduction': 'ভূমিকা',
    };
    return map[key] ?? name;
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
        Uri.parse('$_base/editions/ben-nawawi.min.json'),
      );
      if (ben == null) return null;
      final ara = await fetcher(
        Uri.parse('$_base/editions/ara-nawawi.min.json'),
      );
      list = mergeEditions('nawawi', ben, ara);
      if (list.isEmpty) return null;
      await box.put(
        'nawawi:all',
        jsonEncode([for (final h in list) h.toJson()]),
      );
    }
    if (list.isEmpty) return null;
    final idx = now.difference(DateTime(2026)).inDays.abs() % list.length;
    return list[idx];
  }
}
