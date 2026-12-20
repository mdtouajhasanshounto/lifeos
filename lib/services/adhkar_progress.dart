import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/services/deen_seed.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/prayer_day_service.dart';

/// 🌅 সকাল-সন্ধ্যার যিকিরের অগ্রগতি — গণনা, টানা দিন, মনে করানো পছন্দ।
///
/// সংরক্ষণ পুরোনো `amal_log` দিনের map-এই (sync-এ পুরো entry যায়):
/// - `adhkar_counts`: {'morning:<id>': n, 'evening:<id>': n}
/// - `adhkar_morning_done` / `adhkar_evening_done`: bool (টানা দিনের হিসাব)
/// - `adhkar_pos`: {'morning': idx, 'evening': idx} — মাঝপথে বের হলে ফেরত
/// পুরোনো `adhkar_done` তালিকাও মিলিয়ে রাখা হয়, যাতে আগের data/পর্দা
/// অপরিবর্তিত থাকে।

enum AdhkarPeriod { morning, evening }

extension AdhkarPeriodLabel on AdhkarPeriod {
  String get label => this == AdhkarPeriod.morning ? 'সকাল' : 'সন্ধ্যা';
  String get fullLabel =>
      this == AdhkarPeriod.morning ? 'সকালের যিকির' : 'সন্ধ্যার যিকির';
  bool includes(AdhkarItem a) =>
      this == AdhkarPeriod.morning ? a.isMorning : a.isEvening;
}

abstract final class AdhkarProgress {
  static Box get _amal => Hive.box('amal_log');
  static Box get _settings => Hive.box('deen_settings');

  /// সময় অনুযায়ী বেলা: ফজরের পর সকাল, আসরের পর সন্ধ্যা।
  /// ফজরের আগে (রাত) সন্ধ্যার যিকিরই প্রাসঙ্গিক ধরা হয়।
  static AdhkarPeriod periodFor(
    DateTime now, {
    required DateTime fajr,
    required DateTime asr,
  }) {
    if (!now.isBefore(asr)) return AdhkarPeriod.evening;
    if (!now.isBefore(fajr)) return AdhkarPeriod.morning;
    return AdhkarPeriod.evening;
  }

  /// নামাজের বিদ্যমান হিসাব দিয়ে এখনকার বেলা।
  static AdhkarPeriod currentPeriod([DateTime? now]) {
    final n = now ?? DateTime.now();
    final t = PrayerDayService.timesFor(n);
    return periodFor(n, fajr: t.fajr, asr: t.asr);
  }

  /// data-তে আলাদা title নেই — অর্থের প্রথম অংশটাই নাম
  /// (যেমন "আয়াতুল কুরসি — আল্লাহ ছাড়া…" থেকে "আয়াতুল কুরসি")।
  static String titleOf(AdhkarItem a) {
    if (a.title.trim().isNotEmpty) return a.title.trim();
    final bn = a.bangla.trim();
    final cut = bn.indexOf(' — ');
    if (cut > 0) return bn.substring(0, cut).trim();
    final words = bn.split(RegExp(r'\s+'));
    return words.take(4).join(' ');
  }

  static Map<String, dynamic> _dayMap(DateTime date) {
    final v = _amal.get(DeenStore.dayKey(date));
    return Map<String, dynamic>.from(v is Map ? v : const {});
  }

  static Map<String, int> _counts(DateTime date) {
    final v = _dayMap(date)['adhkar_counts'];
    if (v is! Map) return {};
    return v.map(
      (k, val) => MapEntry(k.toString(), (val as num?)?.toInt() ?? 0),
    );
  }

  static String _key(AdhkarPeriod p, String id) => '${p.name}:$id';

  /// আজকের গণনা। গণনা রেকর্ড না থাকলে পুরোনো tick থাকলে পুরো ধরা হয়।
  static int countFor(AdhkarPeriod p, AdhkarItem a, {DateTime? date}) {
    final d = date ?? DateTime.now();
    final counts = _counts(d);
    final recorded = counts[_key(p, a.id)];
    if (recorded != null) return recorded.clamp(0, a.repeat);
    // কোনো বেলায় গণনা রেকর্ড থাকলে পুরোনো tick আর ধরা হয় না —
    // নইলে সকালে শেষ করা দুই-বেলার যিকির সন্ধ্যাতেও শেষ দেখাত।
    final anyRecorded = AdhkarPeriod.values.any(
      (other) => counts.containsKey(_key(other, a.id)),
    );
    if (anyRecorded) return 0;
    final legacy = _dayMap(d)['adhkar_done'];
    if (legacy is List && legacy.map((e) => e.toString()).contains(a.id)) {
      return a.repeat;
    }
    return 0;
  }

  static bool isDone(AdhkarPeriod p, AdhkarItem a, {DateTime? date}) =>
      countFor(p, a, date: date) >= a.repeat;

  static int doneCount(
    AdhkarPeriod p,
    List<AdhkarItem> items, {
    DateTime? date,
  }) => items.where((a) => p.includes(a) && isDone(p, a, date: date)).length;

  static int totalCount(AdhkarPeriod p, List<AdhkarItem> items) =>
      items.where(p.includes).length;

  static bool periodComplete(
    AdhkarPeriod p,
    List<AdhkarItem> items, {
    DateTime? date,
  }) {
    final total = totalCount(p, items);
    return total > 0 && doneCount(p, items, date: date) >= total;
  }

  /// গণনা বসানো + পুরোনো tick তালিকা ও বেলা-শেষ পতাকা মেলানো।
  /// [items] পুরো তালিকা (বেলা শেষ কিনা বুঝতে)।
  static void setCount(
    AdhkarPeriod p,
    AdhkarItem a,
    int count,
    List<AdhkarItem> items, {
    DateTime? date,
  }) {
    final d = date ?? DateTime.now();
    final day = _dayMap(d);
    final counts = _counts(d);
    counts[_key(p, a.id)] = count.clamp(0, a.repeat);
    day['adhkar_counts'] = counts;

    // পুরোনো adhkar_done: যেকোনো বেলায় শেষ হলেই id থাকে।
    final legacy = <String>{
      if (day['adhkar_done'] is List)
        ...(day['adhkar_done'] as List).map((e) => e.toString()),
    };
    final doneEither = AdhkarPeriod.values.any((other) {
      if (other == p) return count >= a.repeat;
      final recorded = counts[_key(other, a.id)];
      return recorded != null && recorded >= a.repeat;
    });
    if (doneEither) {
      legacy.add(a.id);
    } else {
      legacy.remove(a.id);
    }
    day['adhkar_done'] = legacy.toList();

    _amal.put(DeenStore.dayKey(d), day);

    // বেলা শেষ পতাকা (টানা দিনের জন্য) — গণনা বসার পর হিসাব।
    final updated = _dayMap(d);
    updated['adhkar_${p.name}_done'] = periodComplete(p, items, date: d);
    _amal.put(DeenStore.dayKey(d), updated);
  }

  /// একবার বাড়ানো; নতুন গণনা ফেরত।
  static int increment(
    AdhkarPeriod p,
    AdhkarItem a,
    List<AdhkarItem> items, {
    DateTime? date,
  }) {
    final next = (countFor(p, a, date: date) + 1).clamp(0, a.repeat);
    setCount(p, a, next, items, date: date);
    return next;
  }

  /// তালিকা থেকে tick বদলানো: শেষ থাকলে শূন্য, না থাকলে পুরো।
  static void toggle(
    AdhkarPeriod p,
    AdhkarItem a,
    List<AdhkarItem> items, {
    DateTime? date,
  }) {
    setCount(p, a, isDone(p, a, date: date) ? 0 : a.repeat, items, date: date);
  }

  static bool _bothDoneOn(DateTime date) {
    final day = _dayMap(date);
    return day['adhkar_morning_done'] == true &&
        day['adhkar_evening_done'] == true;
  }

  /// টানা কয়দিন দুটো বেলাই শেষ। আজ এখনো শেষ না হলে গতকাল থেকে গোনা।
  static int streakDays({DateTime? today}) {
    var d = today ?? DateTime.now();
    d = DateTime(d.year, d.month, d.day);
    if (!_bothDoneOn(d)) d = d.subtract(const Duration(days: 1));
    var streak = 0;
    while (_bothDoneOn(d)) {
      streak++;
      d = d.subtract(const Duration(days: 1));
    }
    return streak;
  }

  // ─── মাঝপথের অবস্থান (পড়ার mode) ───
  static int posFor(AdhkarPeriod p, {DateTime? date}) {
    final v = _dayMap(date ?? DateTime.now())['adhkar_pos'];
    if (v is Map) return (v[p.name] as num?)?.toInt() ?? 0;
    return 0;
  }

  static void savePos(AdhkarPeriod p, int index, {DateTime? date}) {
    final d = date ?? DateTime.now();
    final day = _dayMap(d);
    final pos = <String, int>{
      if (day['adhkar_pos'] is Map)
        ...(day['adhkar_pos'] as Map).map(
          (k, v) => MapEntry(k.toString(), (v as num?)?.toInt() ?? 0),
        ),
    };
    pos[p.name] = index;
    day['adhkar_pos'] = pos;
    _amal.put(DeenStore.dayKey(d), day);
  }

  // ─── মনে করানো notification পছন্দ ───
  static bool get reminderEnabled =>
      _settings.get('adhkarReminder', defaultValue: true) as bool;

  static void saveReminderEnabled(bool v) => _settings.put('adhkarReminder', v);
}
