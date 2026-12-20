import 'package:hive/hive.dart';

/// জুমুআর আমল checklist — প্রতি শুক্রবারের tick save থাকে
/// (`deen_meta` box, `jumua_amal` key, sync allowlist-এ আছে)।
class JumuaAmalItem {
  final String id;
  final String title;
  final String subtitle;
  final String emoji;
  const JumuaAmalItem(this.id, this.title, this.subtitle, this.emoji);
}

abstract final class JumuaAmal {
  static const key = 'jumua_amal';

  static const items = <JumuaAmalItem>[
    JumuaAmalItem('gosol', 'গোসল করা', 'জুমুআর দিন গোসল করা সুন্নত', '🚿'),
    JumuaAmalItem('poshak', 'পরিষ্কার পোশাক', 'সবচেয়ে ভালো পোশাক পরা', '👕'),
    JumuaAmalItem('sugondhi', 'সুগন্ধি ব্যবহার', 'আতর/সুগন্ধি লাগানো', '🌸'),
    JumuaAmalItem('age_mosjid', 'আগে মসজিদে যাওয়া', 'খুতবার আগে পৌঁছানো', '🕌'),
    JumuaAmalItem('kahf', 'সূরা কাহফ পড়া', 'দুই জুমুআর মাঝে নূর', '📖'),
    JumuaAmalItem('dorud', 'বেশি বেশি দরুদ', 'নবী ﷺ-এর ওপর দরুদ পড়া', '🤲'),
    JumuaAmalItem(
      'dua_kobul',
      'দুআ কবুলের সময় দুআ',
      'আসর থেকে মাগরিবের মধ্যে',
      '🌇',
    ),
  ];

  /// এই সপ্তাহের শুক্রবারের তারিখ (বৃহস্পতি সন্ধ্যা থেকে পরের শুক্রবার)।
  static DateTime fridayOf(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    var f = today.add(Duration(days: DateTime.friday - today.weekday));
    if (today.weekday == DateTime.saturday) {
      f = today.subtract(const Duration(days: 1));
    }
    return f;
  }

  static String dateKey(DateTime friday) =>
      '${friday.year}-${friday.month.toString().padLeft(2, '0')}-'
      '${friday.day.toString().padLeft(2, '0')}';

  static Map<String, List<String>> _read(Box<dynamic> box) {
    final raw = box.get(key);
    final out = <String, List<String>>{};
    if (raw is Map) {
      raw.forEach((k, v) {
        if (v is List) {
          out[k.toString()] = [for (final e in v) e.toString()];
        }
      });
    }
    return out;
  }

  static Set<String> doneFor(Box<dynamic> box, DateTime friday) =>
      (_read(box)[dateKey(friday)] ?? const <String>[]).toSet();

  static Future<void> toggle(
    Box<dynamic> box,
    DateTime friday,
    String id,
  ) async {
    final all = _read(box);
    final k = dateKey(friday);
    final list = [...?all[k]];
    if (list.contains(id)) {
      list.remove(id);
    } else {
      list.add(id);
    }
    all[k] = list;
    // পুরোনো ইতিহাস সীমিত রাখো (শেষ ৬০ জুমুআ)।
    if (all.length > 60) {
      final keys = all.keys.toList()..sort();
      for (final old in keys.take(all.length - 60)) {
        all.remove(old);
      }
    }
    await box.put(key, all);
  }

  /// টানা কয় জুমুআ অন্তত একটি আমল হয়েছে (চলতি সপ্তাহসহ পেছনে গুনে)।
  static int streak(Box<dynamic> box, DateTime now) {
    final all = _read(box);
    var friday = fridayOf(now);
    var count = 0;
    // চলতি জুমুআ এখনো শুরু না হলে (বৃহস্পতি দিনে) আগেরটা থেকে গুনো।
    if ((all[dateKey(friday)] ?? const []).isEmpty &&
        now.weekday < DateTime.friday) {
      friday = friday.subtract(const Duration(days: 7));
    }
    while ((all[dateKey(friday)] ?? const []).isNotEmpty) {
      count++;
      friday = friday.subtract(const Duration(days: 7));
    }
    return count;
  }
}
