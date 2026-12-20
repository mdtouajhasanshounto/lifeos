import 'dart:convert';

import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;

/// কুরআনের দ্বিতীয় উৎস — islamic_data repo থেকে সূরার পাঠ
/// না এলে alquran.cloud (free, key লাগে না) থেকে সেই সূরা
/// টেনে Hive-তে cache করা হয়; একবার এলে offline-ও চলে।
///
/// আরবি: quran-uthmani edition, বাংলা অর্থ: bn.bengali edition।
/// উচ্চারণ এই উৎসে নেই — DeenSeed অক্ষরভিত্তিক আনুমানিক বানায়,
/// পর্দায় তা লেখা থাকে।
class FallbackAyah {
  final int n;
  final String ar;
  final String bn;
  const FallbackAyah(this.n, this.ar, this.bn);
}

typedef QuranFetcher = Future<String?> Function(Uri uri);

abstract final class QuranFallback {
  static const _base = 'https://api.alquran.cloud/v1';
  static const _boxName = 'quran_fallback_cache';

  /// Test-এ mock বসানো যায়।
  static QuranFetcher fetcher = _defaultFetch;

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

  /// শুধু cache থেকে (network নয়) — surahs() তালিকা বানানোর সময়।
  static Future<List<FallbackAyah>> cachedAyahs(int surahIndex) async {
    final box = await _box();
    final v = box.get('surah:$surahIndex');
    if (v is! String || v.isEmpty) return const [];
    return _decode(v);
  }

  /// Cache থাকলে সেখান থেকে, না থাকলে দ্বিতীয় উৎস থেকে টেনে
  /// cache করে ফেরত। ব্যর্থ হলে খালি তালিকা।
  static Future<List<FallbackAyah>> ayahs(int surahIndex) async {
    final cached = await cachedAyahs(surahIndex);
    if (cached.isNotEmpty) return cached;
    final body = await fetcher(
      Uri.parse('$_base/surah/$surahIndex/editions/quran-uthmani,bn.bengali'),
    );
    if (body == null) return const [];
    final list = parseEditions(body);
    if (list.isEmpty) return const [];
    final box = await _box();
    await box.put(
      'surah:$surahIndex',
      jsonEncode([
        for (final a in list) {'n': a.n, 'ar': a.ar, 'bn': a.bn},
      ]),
    );
    return list;
  }

  static List<FallbackAyah> _decode(String encoded) {
    try {
      final list = jsonDecode(encoded) as List;
      return [
        for (final e in list)
          FallbackAyah(
            ((e as Map)['n'] as num?)?.toInt() ?? 0,
            (e['ar'] as String? ?? '').trim(),
            (e['bn'] as String? ?? '').trim(),
          ),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// alquran.cloud editions response: data = edition অনুযায়ী তালিকা,
  /// প্রতিটিতে ayahs[{numberInSurah, text}]। আরবি ও বাংলা
  /// আয়াত নম্বর ধরে মেলানো হয়।
  static List<FallbackAyah> parseEditions(String body) {
    try {
      final data = (jsonDecode(body) as Map<String, dynamic>)['data'];
      if (data is! List || data.isEmpty) return const [];
      Map<int, String> textsOf(String identifier) {
        for (final ed in data) {
          final m = ed as Map<String, dynamic>;
          final id =
              ((m['edition'] as Map<String, dynamic>?)?['identifier']
                  as String?) ??
              '';
          if (id != identifier) continue;
          return {
            for (final a in (m['ayahs'] as List? ?? const []))
              ((a as Map)['numberInSurah'] as num?)?.toInt() ?? 0:
                  (a['text'] as String? ?? '').trim(),
          };
        }
        return const {};
      }

      final ar = textsOf('quran-uthmani');
      final bn = textsOf('bn.bengali');
      if (ar.isEmpty) return const [];
      final numbers = ar.keys.where((n) => n > 0).toList()..sort();
      return [
        for (final n in numbers) FallbackAyah(n, ar[n] ?? '', bn[n] ?? ''),
      ];
    } catch (_) {
      return const [];
    }
  }
}
