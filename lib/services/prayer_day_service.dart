/// Location-based prayer day: waqt windows, forbidden times, Hijri date
/// and Ramadan schedule, computed offline from the existing
/// [PrayTimesEngine] and the saved latitude/longitude.
///
/// Ramadan dates use the tabular (arithmetic) Hijri calendar and are an
/// estimate: the official start depends on moon sighting and may differ
/// by a day.
library;

import 'package:flutter/services.dart';
import 'package:hive/hive.dart';

import 'deen_store.dart';
import 'pray_times.dart';

class WaqtWindow {
  final PrayerKind kind;
  final String name;
  final DateTime start;
  final DateTime end;

  const WaqtWindow({
    required this.kind,
    required this.name,
    required this.start,
    required this.end,
  });

  Duration remainingFrom(DateTime now) => end.difference(now);
  bool contains(DateTime now) => !now.isBefore(start) && now.isBefore(end);
}

class ForbiddenWindow {
  final String name;
  final DateTime start;
  final DateTime end;

  const ForbiddenWindow({
    required this.name,
    required this.start,
    required this.end,
  });

  bool contains(DateTime now) => !now.isBefore(start) && now.isBefore(end);
}

class RamadanDay {
  final int day;
  final DateTime date;
  final DateTime sehriEnd;
  final DateTime iftar;

  const RamadanDay({
    required this.day,
    required this.date,
    required this.sehriEnd,
    required this.iftar,
  });
}

abstract final class PrayerDayService {
  static const _locationChannel = MethodChannel('lifeos/location');

  static const names = <PrayerKind, String>{
    PrayerKind.fajr: 'ফজর',
    PrayerKind.sunrise: 'সূর্যোদয়',
    PrayerKind.dhuhr: 'যোহর',
    PrayerKind.asr: 'আসর',
    PrayerKind.maghrib: 'মাগরিব',
    PrayerKind.isha: 'ইশা',
  };

  /// Asks Android for the last known GPS/network location. Returns null
  /// when permission is missing or no fix is available yet.
  static Future<({double lat, double lng})?> deviceLocation() async {
    try {
      final raw = await _locationChannel.invokeMapMethod<String, dynamic>(
        'lastKnownLocation',
      );
      final lat = (raw?['lat'] as num?)?.toDouble();
      final lng = (raw?['lng'] as num?)?.toDouble();
      if (lat == null || lng == null) return null;
      return (lat: lat, lng: lng);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Reverse-geocoded place name for the saved coordinates, or null when
  /// Android cannot resolve it (offline / no geocoder backend).
  static Future<String?> placeName(double lat, double lng) async {
    try {
      return await _locationChannel.invokeMethod<String>(
        'placeName',
        {'lat': lat, 'lng': lng},
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  static PrayerTimeResult timesFor(DateTime date) {
    final base = PrayTimesEngine.compute(
      date: date,
      lat: DeenStore.lat,
      lng: DeenStore.lng,
      tzMinutes: DeenStore.tzMinutes,
      method: PrayMethod.fromKey(DeenStore.methodKey),
      asr: AsrJuristic.fromKey(DeenStore.asrKey),
      highLat: HighLatRule.fromKey(DeenStore.highLatKey),
      offsets: DeenStore.offsets,
    );
    final custom = PrayTimesEngine.withCustomTimes(
      base,
      date,
      customMinutes: DeenStore.customTimes,
    );
    // A custom time that breaks the day's order (e.g. asr set at dhuhr's
    // time) would show a zero-length waqt; fall back to the calculated
    // times so every window stays sane.
    final ordered = [
      custom.fajr,
      custom.sunrise,
      custom.dhuhr,
      custom.asr,
      custom.maghrib,
      custom.isha,
    ];
    for (var i = 1; i < ordered.length; i++) {
      if (!ordered[i].isAfter(ordered[i - 1])) return base;
    }
    return custom;
  }

  /// Start/end window of every waqt today (isha ends at tomorrow's fajr).
  static List<WaqtWindow> windowsFor(DateTime date) {
    final today = timesFor(date);
    final tomorrow = timesFor(date.add(const Duration(days: 1)));
    return [
      WaqtWindow(
        kind: PrayerKind.fajr,
        name: names[PrayerKind.fajr]!,
        start: today.fajr,
        end: today.sunrise,
      ),
      WaqtWindow(
        kind: PrayerKind.dhuhr,
        name: names[PrayerKind.dhuhr]!,
        start: today.dhuhr,
        end: today.asr,
      ),
      WaqtWindow(
        kind: PrayerKind.asr,
        name: names[PrayerKind.asr]!,
        start: today.asr,
        end: today.maghrib,
      ),
      WaqtWindow(
        kind: PrayerKind.maghrib,
        name: names[PrayerKind.maghrib]!,
        start: today.maghrib,
        end: today.isha,
      ),
      WaqtWindow(
        kind: PrayerKind.isha,
        name: names[PrayerKind.isha]!,
        start: today.isha,
        end: tomorrow.fajr,
      ),
    ];
  }

  static WaqtWindow? currentWindow(DateTime now) {
    for (final window in windowsFor(now)) {
      if (window.contains(now)) return window;
    }
    // Before fajr, yesterday's isha is still running.
    final yesterday = windowsFor(now.subtract(const Duration(days: 1)));
    if (yesterday.last.contains(now)) return yesterday.last;
    return null;
  }

  static WaqtWindow? nextWindow(DateTime now) {
    for (final window in windowsFor(now)) {
      if (window.start.isAfter(now)) return window;
    }
    return windowsFor(now.add(const Duration(days: 1))).first;
  }

  /// Commonly used approximate forbidden (makruh) windows.
  static List<ForbiddenWindow> forbiddenFor(DateTime date) {
    final today = timesFor(date);
    return [
      ForbiddenWindow(
        name: 'সূর্যোদয়ের সময়',
        start: today.sunrise,
        end: today.sunrise.add(const Duration(minutes: 15)),
      ),
      ForbiddenWindow(
        name: 'দ্বিপ্রহর (যোহরের আগে)',
        start: today.dhuhr.subtract(const Duration(minutes: 10)),
        end: today.dhuhr,
      ),
      ForbiddenWindow(
        name: 'সূর্যাস্তের আগে',
        start: today.maghrib.subtract(const Duration(minutes: 15)),
        end: today.maghrib,
      ),
    ];
  }

  // ─── Tabular Hijri calendar ──────────────────────────────────────────

  static int _julianDay(DateTime date) {
    final a = (14 - date.month) ~/ 12;
    final y = date.year + 4800 - a;
    final m = date.month + 12 * a - 3;
    return date.day +
        ((153 * m + 2) ~/ 5) +
        365 * y +
        y ~/ 4 -
        y ~/ 100 +
        y ~/ 400 -
        32045;
  }

  static DateTime _dateFromJulianDay(int jd) {
    var l = jd + 68569;
    final n = (4 * l) ~/ 146097;
    l = l - (146097 * n + 3) ~/ 4;
    final i = (4000 * (l + 1)) ~/ 1461001;
    l = l - (1461 * i) ~/ 4 + 31;
    final j = (80 * l) ~/ 2447;
    final day = l - (2447 * j) ~/ 80;
    l = j ~/ 11;
    final month = j + 2 - 12 * l;
    final year = 100 * (n - 49) + i + l;
    return DateTime(year, month, day);
  }

  static ({int year, int month, int day}) hijriOf(DateTime date) {
    final jd = _julianDay(DateTime(date.year, date.month, date.day));
    var l = jd - 1948440 + 10632;
    final n = (l - 1) ~/ 10631;
    l = l - 10631 * n + 354;
    final j =
        ((10985 - l) ~/ 5316) * ((50 * l) ~/ 17719) +
        (l ~/ 5670) * ((43 * l) ~/ 15238);
    l =
        l -
        ((30 - j) ~/ 15) * ((17719 * j) ~/ 50) -
        (j ~/ 16) * ((15238 * j) ~/ 43) +
        29;
    final month = (24 * l) ~/ 709;
    final day = l - (709 * month) ~/ 24;
    final year = 30 * n + j - 30;
    return (year: year, month: month, day: day);
  }

  static DateTime gregorianOfHijri(int year, int month, int day) {
    final jd =
        (11 * year + 3) ~/ 30 +
        354 * year +
        30 * month -
        (month - 1) ~/ 2 +
        day +
        1948440 -
        385;
    return _dateFromJulianDay(jd);
  }

  static const hijriMonthNames = [
    'মুহাররম',
    'সফর',
    'রবিউল আউয়াল',
    'রবিউস সানি',
    'জমাদিউল আউয়াল',
    'জমাদিউস সানি',
    'রজব',
    'শাবান',
    'রমজান',
    'শাওয়াল',
    'জিলকদ',
    'জিলহজ',
  ];

  // ─── চাঁদ দেখা সমন্বয় (moon-sighting adjustment) ─────────────────────
  // Tabular হিসাব অনুমান মাত্র; চাঁদ দেখা গেলে ব্যবহারকারী ±১ দিন ঠিক
  // করেন ("আজ থেকে রমজান")। সমন্বয়টা deen_meta-র `ramadan_moon`-এ
  // হিজরি বছর অনুযায়ী থাকে এবং রমজানের তালিকা/countdown/notification/
  // ঈদ — সব জায়গায় একইভাবে প্রয়োগ হয়। সাধারণ হিজরি ক্যালেন্ডার ও
  // যাকাতের হিসাব tabular-ই থাকে।
  static const moonKey = 'ramadan_moon';

  static Map<String, int> _moonOffsets() {
    if (!Hive.isBoxOpen('deen_meta')) return const {};
    final raw = Hive.box('deen_meta').get(moonKey);
    if (raw is Map) {
      return {
        for (final e in raw.entries)
          e.key.toString(): (e.value as num?)?.toInt() ?? 0,
      };
    }
    return const {};
  }

  /// ওই হিজরি বছরের রমজান শুরুর সমন্বয় (-১, ০ বা +১ দিন)।
  static int moonOffset(int hijriYear) =>
      (_moonOffsets()['$hijriYear'] ?? 0).clamp(-1, 1);

  static Future<void> setMoonOffset(int hijriYear, int offset) async {
    final all = {..._moonOffsets()};
    if (offset == 0) {
      all.remove('$hijriYear');
    } else {
      all['$hijriYear'] = offset.clamp(-1, 1);
    }
    await Hive.box('deen_meta').put(moonKey, all);
  }

  /// Tabular ১ রমজান (সমন্বয় ছাড়া)।
  static DateTime tabularRamadanStart(int hijriYear) =>
      gregorianOfHijri(hijriYear, 9, 1);

  /// চাঁদ-সমন্বয়সহ ১ রমজান।
  static DateTime ramadanStart(int hijriYear) =>
      tabularRamadanStart(hijriYear).add(Duration(days: moonOffset(hijriYear)));

  /// সম্ভাব্য ঈদুল ফিতর: সমন্বিত শুরুর ৩০ দিন পর (শাওয়ালের চাঁদ
  /// দেখে একদিন বদলাতে পারে)।
  static DateTime eidFitr(int hijriYear) =>
      ramadanStart(hijriYear).add(const Duration(days: 30));

  /// [at]-এর কাছের রমজানের হিজরি বছর (চলতি বা পরের)।
  static int ramadanYearFor(DateTime at) {
    final hijri = hijriOf(at);
    // রমজান শেষের পরেও (শাওয়ালের শুরুতে) চলতি বছরেরটাই দেখাও,
    // যাতে ঈদ পর্যন্ত countdown/কার্ড ঠিক থাকে।
    if (hijri.month < 9) return hijri.year;
    if (hijri.month == 9) return hijri.year;
    final eid = eidFitr(hijri.year);
    final today = DateTime(at.year, at.month, at.day);
    return today.isAfter(eid) ? hijri.year + 1 : hijri.year;
  }

  /// The current Ramadan if we are in it, otherwise the next one.
  /// 30 rows; sehri ends at fajr, iftar is at maghrib (sunset), both
  /// computed for the saved location. চাঁদ-সমন্বয় প্রয়োগ হয়।
  static List<RamadanDay> ramadanSchedule({DateTime? now}) {
    final at = now ?? DateTime.now();
    final year = ramadanYearFor(at);
    final start = ramadanStart(year);
    return [
      for (var i = 0; i < 30; i++)
        () {
          final date = start.add(Duration(days: i));
          final times = timesFor(date);
          return RamadanDay(
            day: i + 1,
            date: date,
            sehriEnd: times.fajr,
            iftar: times.maghrib,
          );
        }(),
    ];
  }
}
