import 'dart:math' as math;

import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/services/hash.dart';

/// নতুন feature bundle-এর data layer — একটাই Hive box (`life_tools`),
/// key অনুযায়ী list/map। গোপন জিনিস (vault ছবি, emergency তথ্য,
/// app-lock PIN hash) sync allowlist-এর বাইরে রাখা হয়েছে
/// (serialization/modules/life_tools.dart দেখো)।
abstract final class LifeTools {
  static const boxName = 'life_tools';

  static Box get box => Hive.box(boxName);

  static Future<void> open() async {
    if (!Hive.isBoxOpen(boxName)) await Hive.openBox(boxName);
  }

  static String newId() =>
      '${DateTime.now().microsecondsSinceEpoch}-${math.Random().nextInt(99999)}';

  static List<Map<String, dynamic>> listOf(String key) {
    if (!Hive.isBoxOpen(boxName)) return [];
    final v = box.get(key);
    if (v is! List) return [];
    return [
      for (final e in v)
        if (e is Map) Map<String, dynamic>.from(e),
    ];
  }

  static Future<void> saveList(String key, List<Map<String, dynamic>> v) =>
      box.put(key, v);

  static Map<String, dynamic> mapOf(String key) {
    if (!Hive.isBoxOpen(boxName)) return <String, dynamic>{};
    final v = box.get(key);
    return v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
  }

  static Future<void> saveMap(String key, Map<String, dynamic> v) =>
      box.put(key, v);

  static String bnNum(Object n) {
    const bn = '০১২৩৪৫৬৭৮৯';
    return n.toString().split('').map((ch) {
      final i = ch.codeUnitAt(0);
      return i >= 0x30 && i <= 0x39 ? bn[i - 0x30] : ch;
    }).join();
  }

  static String dayKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

/// ─── বিশুদ্ধ হিসাব (test-যোগ্য, Hive ছাড়া) ─────────────────────────────

abstract final class SavingsMath {
  /// অগ্রগতি 0..1।
  static double progress(double saved, double target) =>
      target <= 0 ? 0 : (saved / target).clamp(0, 1).toDouble();

  /// লক্ষ্যের তারিখ পর্যন্ত প্রতিদিন/প্রতি সপ্তাহে/প্রতি মাসে কত জমাতে হবে।
  static ({double perDay, double perWeek, double perMonth, int daysLeft})
  needed({
    required double saved,
    required double target,
    required DateTime deadline,
    DateTime? now,
  }) {
    final today = now ?? DateTime.now();
    final days = DateTime(
      deadline.year,
      deadline.month,
      deadline.day,
    ).difference(DateTime(today.year, today.month, today.day)).inDays;
    final remaining = math.max(0.0, target - saved);
    if (days <= 0) {
      return (
        perDay: remaining,
        perWeek: remaining,
        perMonth: remaining,
        daysLeft: days,
      );
    }
    return (
      perDay: remaining / days,
      perWeek: remaining / (days / 7),
      perMonth: remaining / (days / 30),
      daysLeft: days,
    );
  }
}

abstract final class QazaMath {
  static const waqts = ['fajr', 'dhuhr', 'asr', 'maghrib', 'isha', 'witr'];
  static const names = {
    'fajr': 'ফজর',
    'dhuhr': 'যোহর',
    'asr': 'আসর',
    'maghrib': 'মাগরিব',
    'isha': 'ইশা',
    'witr': 'বিতর',
  };

  static int total(Map<String, dynamic> counts) => waqts.fold(
    0,
    (sum, w) => sum + ((counts[w] as num?)?.toInt() ?? 0).clamp(0, 1 << 30),
  );

  /// প্রতিদিন [perDay] ওয়াক্ত আদায় করলে কত দিনে শেষ হবে।
  static int daysToFinish(int totalQaza, int perDay) =>
      totalQaza <= 0 ? 0 : (totalQaza / math.max(1, perDay)).ceil();
}

abstract final class ReminderMath {
  /// আজকের [hour]:[minute] পেরিয়ে গেলে আগামীকাল।
  static DateTime nextDaily(int hour, int minute, {DateTime? now}) {
    final n = now ?? DateTime.now();
    var t = DateTime(n.year, n.month, n.day, hour, minute);
    if (!t.isAfter(n)) t = t.add(const Duration(days: 1));
    return t;
  }

  /// পরের জন্মদিন/বিশেষ দিন ও কত দিন বাকি (আজ হলে 0)।
  static ({DateTime date, int daysLeft}) nextBirthday(
    int month,
    int day, {
    DateTime? now,
  }) {
    final n = now ?? DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    var d = DateTime(n.year, month, day);
    // ২৯ ফেব্রুয়ারি অধিবর্ষ না হলে ১ মার্চে গড়িয়ে যায় — ২৮ ফেব্রুয়ারিতে রাখো।
    if (month == 2 && day == 29 && d.month != 2) {
      d = DateTime(n.year, 2, 28);
    }
    if (d.isBefore(today)) {
      d = DateTime(n.year + 1, month, day);
      if (month == 2 && day == 29 && d.month != 2) {
        d = DateTime(n.year + 1, 2, 28);
      }
    }
    return (date: d, daysLeft: d.difference(today).inDays);
  }

  /// Subscription-এর পরের নবায়ন: শেষ তারিখ থেকে cycle যোগ করে ভবিষ্যতে নাও।
  /// cycle: 'weekly' | 'monthly' | 'yearly'।
  static DateTime nextRenewal(DateTime last, String cycle, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    var d = DateTime(last.year, last.month, last.day);
    var guard = 0;
    while (d.isBefore(today) && guard++ < 600) {
      d = switch (cycle) {
        'weekly' => d.add(const Duration(days: 7)),
        'yearly' => DateTime(d.year + 1, d.month, d.day),
        _ => DateTime(d.year, d.month + 1, d.day),
      };
    }
    return d;
  }

  /// মাসে গড় খরচ (সাপ্তাহিক/বার্ষিককে মাসে রূপান্তর)।
  static double monthlyCost(double amount, String cycle) => switch (cycle) {
    'weekly' => amount * 52 / 12,
    'yearly' => amount / 12,
    _ => amount,
  };

  /// ওষুধের পরের সময় — দিনের সময়গুলো ('HH:mm') থেকে।
  static DateTime? nextMedicineTime(List<String> times, {DateTime? now}) {
    if (times.isEmpty) return null;
    final n = now ?? DateTime.now();
    DateTime? best;
    for (final t in times) {
      final parts = t.split(':');
      if (parts.length != 2) continue;
      final h = int.tryParse(parts[0]);
      final m = int.tryParse(parts[1]);
      if (h == null || m == null) continue;
      final cand = nextDaily(h, m, now: n);
      if (best == null || cand.isBefore(best)) best = cand;
    }
    return best;
  }
}

/// PIN hash — plain PIN কখনো সংরক্ষণ হয় না। Salt সহ SHA-256,
/// কয়েক হাজার বার ঘুরিয়ে (brute-force ধীর করতে)।
abstract final class PinHash {
  static String makeSalt() {
    final r = math.Random.secure();
    return List.generate(
      16,
      (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  static String hash(String pin, String salt) {
    var h = Sha256.hashHex('$salt:$pin');
    for (var i = 0; i < 2000; i++) {
      h = Sha256.hashHex('$h:$salt');
    }
    return h;
  }

  static bool verify(String pin, String salt, String expected) =>
      hash(pin, salt) == expected;

  /// ভুল চেষ্টার পর অপেক্ষা (সেকেন্ড): ৩ বার পর থেকে বাড়ে।
  static int lockoutSeconds(int failedAttempts) {
    if (failedAttempts < 3) return 0;
    return math.min(300, 15 * (1 << math.min(5, failedAttempts - 3)));
  }
}
