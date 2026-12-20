import 'dart:convert';

import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/hash.dart';
import 'package:lifeos/services/user_name.dart';

/// শিবির ব্যক্তিগত রিপোর্ট — ছাপা ফরমের ১৪ বিষয় হুবহু, লেখা ছাড়া
/// টিক আর +/− দিয়ে পূরণ। Settings-এ চালু করলেই কেবল দেখা যায়।
///
/// Data `deen_meta` box-এ দিন/মাস/ব্যক্তি ধরে আলাদা key-তে থাকে, যাতে
/// sync-এর প্রতি-record আকার-সীমা ছাড়িয়ে না যায়:
///   shibir_day_2026-12-20, shibir_plan_2026-12,
///   shibir_review_2026-12-20, shibir_person_<id>
class ShibirField {
  final String id;
  final String label;
  final double step;
  final double max;
  final bool isTick;
  final String unit;
  const ShibirField(
    this.id,
    this.label, {
    this.step = 1,
    this.max = 9999,
    this.isTick = false,
    this.unit = '',
  });
}

class ShibirSection {
  final String id;
  final String title;
  final List<ShibirField> fields;
  const ShibirSection(this.id, this.title, this.fields);
}

abstract final class ShibirForm {
  static const sections = <ShibirSection>[
    ShibirSection('quran', 'কুরআন অধ্যয়ন', [
      ShibirField('quran_surah', 'সূরা (সংখ্যা)', max: 114),
      ShibirField('quran_ayah', 'আয়াত', max: 6236),
    ]),
    ShibirSection('hadith', 'হাদিস অধ্যয়ন', [
      ShibirField('hadith_count', 'সংখ্যা'),
    ]),
    ShibirSection('literature', 'সাহিত্য অধ্যয়ন', [
      ShibirField('lit_islamic', 'ইসলামী (পৃষ্ঠা)'),
      ShibirField('lit_other', 'অন্যান্য (পৃষ্ঠা)'),
    ]),
    ShibirSection('textbook', 'পাঠ্যপুস্তক অধ্যয়ন', [
      ShibirField('textbook_hours', 'ঘণ্টা', step: 0.5, max: 24, unit: 'ঘণ্টা'),
    ]),
    ShibirSection('class', 'ক্লাস', [
      ShibirField('class_count', 'সংখ্যা', max: 20),
      ShibirField('class_present', 'উপস্থিতি', max: 20),
    ]),
    ShibirSection('prayer', 'নামাজ', [
      ShibirField('prayer_jamaat', 'জামায়াত (ওয়াক্ত)', max: 5),
      ShibirField('prayer_alone', 'একা (ওয়াক্ত)', max: 5),
      ShibirField('prayer_qada', 'কাজা (ওয়াক্ত)', max: 20),
    ]),
    ShibirSection('contact_org', 'যোগাযোগ', [
      ShibirField('contact_member', 'সদস্য', max: 999),
      ShibirField('contact_sathi', 'সাথী', max: 999),
      ShibirField('contact_worker', 'কর্মী', max: 999),
      ShibirField('contact_supporter', 'সমর্থক', max: 999),
    ]),
    ShibirSection('contact_people', 'যোগাযোগ', [
      ShibirField('contact_friend', 'বন্ধু', max: 999),
      ShibirField('contact_meritorious', 'মেধাবী ছাত্র', max: 999),
      ShibirField('contact_wellwisher', 'শুভাকাঙ্ক্ষী', max: 999),
      ShibirField('contact_muharrama', 'মুহাররমা', max: 999),
    ]),
    ShibirSection('distribution', 'বিতরণ', [
      ShibirField('dist_literature', 'সাহিত্য', max: 9999),
      ShibirField('dist_magazine', 'ম্যাগাজিন', max: 9999),
      ShibirField('dist_sticker_card', 'স্টিকার/কার্ড', max: 9999),
      ShibirField('dist_gift', 'উপহার', max: 9999),
    ]),
    ShibirSection('dawah', 'সাংগঠনিক দায়িত্ব পালন', [
      ShibirField(
        'dawah_hours',
        'দাওয়াতি কাজ (ঘণ্টা)',
        step: 0.5,
        max: 24,
        unit: 'ঘণ্টা',
      ),
    ]),
    ShibirSection('org', 'সাংগঠনিক দায়িত্ব পালন', [
      ShibirField(
        'org_hours',
        'অন্যান্য সাংগঠনিক কাজ (ঘণ্টা)',
        step: 0.5,
        max: 24,
        unit: 'ঘণ্টা',
      ),
    ]),
    ShibirSection('newspaper', 'পত্রিকা পাঠ', [
      ShibirField('newspaper', 'পত্রিকা পাঠ', max: 1, isTick: true),
    ]),
    ShibirSection('exercise', 'শরীরচর্চা', [
      ShibirField('exercise', 'শরীরচর্চা', max: 1, isTick: true),
    ]),
    ShibirSection('self_review', 'আত্মসমালোচনা', [
      ShibirField('self_review', 'আত্মসমালোচনা', max: 1, isTick: true),
    ]),
  ];

  static List<ShibirField> get fields => [
    for (final s in sections) ...s.fields,
  ];

  static ShibirField fieldById(String id) =>
      fields.firstWhere((f) => f.id == id);

  static const feedbackChips = <String>[
    'মাশাআল্লাহ, ভালো হয়েছে',
    'কুরআন অধ্যয়ন বাড়াও',
    'হাদিস বাড়াও',
    'নামাজে জামায়াত বাড়াও',
    'কাজা কমাও',
    'যোগাযোগ কম হয়েছে',
    'সাহিত্য পড়া বাড়াও',
    'পাঠ্যপুস্তকে সময় বাড়াও',
    'ক্লাসে উপস্থিতি বাড়াও',
    'বিতরণ বাড়াও',
    'শরীরচর্চা বাদ পড়েছে',
    'আত্মসমালোচনা নিয়মিত করো',
  ];
}

/// এক দিনের মান: field id → সংখ্যা (টিক = 0/1)।
typedef ShibirValues = Map<String, double>;

ShibirValues shibirValuesFrom(Object? raw) {
  final out = <String, double>{};
  if (raw is Map) {
    for (final f in ShibirForm.fields) {
      final v = raw[f.id];
      if (v is num) out[f.id] = v.toDouble().clamp(0, f.max);
    }
  }
  return out;
}

Map<String, Object?> shibirValuesToMap(ShibirValues v) => {
  for (final e in v.entries)
    if (e.value != 0)
      e.key: e.value == e.value.roundToDouble() ? e.value.toInt() : e.value,
};

String shibirMonthKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';

int shibirDaysInMonth(int year, int month) => DateTime(year, month + 1, 0).day;

String shibirNum(double v) =>
    v == v.roundToDouble() ? '${v.toInt()}' : v.toStringAsFixed(1);

/// এক বিষয়ের অর্জন 0..1। পরিকল্পনা থাকলে দিনের ভাগ ধরে,
/// না থাকলে কিছু হলেই পূর্ণ। নামাজে জামায়াত পূর্ণ, একা/কাজা আংশিক।
double shibirSectionScore(
  ShibirSection section,
  ShibirValues day, {
  ShibirValues? plan,
  int daysInMonth = 30,
}) {
  if (section.id == 'prayer') {
    final j = day['prayer_jamaat'] ?? 0;
    final a = day['prayer_alone'] ?? 0;
    final q = day['prayer_qada'] ?? 0;
    return ((j + a * 0.7 + q * 0.4) / 5).clamp(0, 1);
  }
  if (section.id == 'class') {
    final count = day['class_count'] ?? 0;
    final present = day['class_present'] ?? 0;
    if (count <= 0) return present > 0 ? 1 : 0;
    return (present / count).clamp(0, 1);
  }
  var sum = 0.0;
  for (final f in section.fields) {
    final actual = day[f.id] ?? 0;
    final target = plan == null ? 0 : (plan[f.id] ?? 0) / daysInMonth;
    sum += target > 0 ? (actual / target).clamp(0, 1) : (actual > 0 ? 1 : 0);
  }
  return sum / section.fields.length;
}

/// দিনের মোট অগ্রগতি 0..1 (১৪ বিষয়ের গড়)।
double shibirDayScore(
  ShibirValues day, {
  ShibirValues? plan,
  int daysInMonth = 30,
}) =>
    ShibirForm.sections
        .map(
          (s) =>
              shibirSectionScore(s, day, plan: plan, daysInMonth: daysInMonth),
        )
        .fold(0.0, (a, b) => a + b) /
    ShibirForm.sections.length;

class ShibirMonthData {
  final String month; // yyyy-MM
  final Map<String, ShibirValues> days; // yyyy-MM-dd → মান
  final ShibirValues plan;
  const ShibirMonthData({
    required this.month,
    required this.days,
    required this.plan,
  });

  int get daysInMonth {
    final p = month.split('-');
    return shibirDaysInMonth(int.parse(p[0]), int.parse(p[1]));
  }

  List<String> get filledDates =>
      days.keys.where((d) => days[d]!.isNotEmpty).toList()..sort();

  ShibirValues get totals {
    final out = <String, double>{};
    for (final day in days.values) {
      for (final e in day.entries) {
        out[e.key] = (out[e.key] ?? 0) + e.value;
      }
    }
    return out;
  }

  /// ভরা দিনের গড়।
  ShibirValues get averages {
    final n = filledDates.length;
    if (n == 0) return const {};
    return {for (final e in totals.entries) e.key: e.value / n};
  }

  double get averageScore {
    final dates = filledDates;
    if (dates.isEmpty) return 0;
    return dates
            .map(
              (d) => shibirDayScore(
                days[d]!,
                plan: plan.isEmpty ? null : plan,
                daysInMonth: daysInMonth,
              ),
            )
            .fold(0.0, (a, b) => a + b) /
        dates.length;
  }

  /// পরিকল্পনার কত অংশ হলো 0..1 (পরিকল্পনা না থাকলে null)।
  double? get planScore {
    if (plan.isEmpty) return null;
    final t = totals;
    var sum = 0.0;
    var count = 0;
    for (final f in ShibirForm.fields) {
      final target = plan[f.id] ?? 0;
      if (target <= 0) continue;
      sum += ((t[f.id] ?? 0) / target).clamp(0, 1);
      count++;
    }
    return count == 0 ? null : sum / count;
  }
}

class ShibirReview {
  final String reviewer;
  final List<String> feedback;
  final String note;

  /// আঙুলের সই: প্রতিটা রেখা [x,y,x,y,...] 0..1 অনুপাতে।
  final List<List<double>> signature;
  final String reviewedAt;
  const ShibirReview({
    required this.reviewer,
    required this.feedback,
    this.note = '',
    required this.signature,
    required this.reviewedAt,
  });

  Map<String, Object?> toMap() => {
    'reviewer': reviewer,
    'feedback': feedback,
    if (note.isNotEmpty) 'note': note,
    'signature': signature,
    'reviewedAt': reviewedAt,
  };

  factory ShibirReview.fromMap(Map<dynamic, dynamic> m) => ShibirReview(
    reviewer: m['reviewer']?.toString() ?? '',
    feedback: [
      for (final e in (m['feedback'] as List? ?? const [])) e.toString(),
    ],
    note: m['note']?.toString() ?? '',
    signature: [
      for (final line in (m['signature'] as List? ?? const []))
        if (line is List)
          [
            for (final n in line)
              if (n is num) n.toDouble(),
          ],
    ],
    reviewedAt: m['reviewedAt']?.toString() ?? '',
  );
}

class ShibirPerson {
  final String id;
  final String name;
  final Map<String, ShibirMonthData> months;

  /// মাস → তারিখ → দায়িত্বশীলের সই/মন্তব্য (নিজে দিয়েছেন)।
  final Map<String, Map<String, ShibirReview>> reviews;
  final String importedAt;
  const ShibirPerson({
    required this.id,
    required this.name,
    required this.months,
    required this.reviews,
    required this.importedAt,
  });

  bool get hasUnseen {
    for (final entry in months.entries) {
      final seen = reviews[entry.key] ?? const {};
      if (entry.value.filledDates.any((d) => !seen.containsKey(d))) {
        return true;
      }
    }
    return false;
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name,
    'importedAt': importedAt,
    'months': {
      for (final e in months.entries)
        e.key: {
          'days': {
            for (final d in e.value.days.entries)
              d.key: shibirValuesToMap(d.value),
          },
          'plan': shibirValuesToMap(e.value.plan),
        },
    },
    'reviews': {
      for (final e in reviews.entries)
        e.key: {for (final d in e.value.entries) d.key: d.value.toMap()},
    },
  };

  factory ShibirPerson.fromMap(Map<dynamic, dynamic> m) {
    final months = <String, ShibirMonthData>{};
    final rawMonths = m['months'];
    if (rawMonths is Map) {
      for (final e in rawMonths.entries) {
        final month = e.key.toString();
        final v = e.value;
        if (v is! Map) continue;
        months[month] = ShibirMonthData(
          month: month,
          days: {
            if (v['days'] is Map)
              for (final d in (v['days'] as Map).entries)
                d.key.toString(): shibirValuesFrom(d.value),
          },
          plan: shibirValuesFrom(v['plan']),
        );
      }
    }
    final reviews = <String, Map<String, ShibirReview>>{};
    final rawReviews = m['reviews'];
    if (rawReviews is Map) {
      for (final e in rawReviews.entries) {
        if (e.value is! Map) continue;
        reviews[e.key.toString()] = {
          for (final d in (e.value as Map).entries)
            if (d.value is Map)
              d.key.toString(): ShibirReview.fromMap(
                d.value as Map<dynamic, dynamic>,
              ),
        };
      }
    }
    return ShibirPerson(
      id: m['id']?.toString() ?? '',
      name: m['name']?.toString() ?? '',
      months: months,
      reviews: reviews,
      importedAt: m['importedAt']?.toString() ?? '',
    );
  }
}

/// ফাইলের সিল: payload-এর canonical JSON-এর SHA-256। সংখ্যা বদলালে
/// সিল মিলবে না (সিল আবার বানিয়ে দিলে ধরা যাবে না — এটা গোপন
/// signature নয়, বদল ধরার ব্যবস্থা মাত্র)।
String shibirSeal(Map<String, Object?> payload) {
  final copy = Map<String, Object?>.from(payload)..remove('seal');
  return Sha256.hashHex(_canonical(copy));
}

String _canonical(Object? v) {
  if (v == null) return 'null';
  if (v is num || v is bool) return v.toString();
  if (v is String) return jsonEncode(v);
  if (v is List) return '[${v.map(_canonical).join(',')}]';
  if (v is Map) {
    final keys = v.keys.map((k) => k.toString()).toList()..sort();
    return '{${keys.map((k) => '${jsonEncode(k)}:${_canonical(v[k])}').join(',')}}';
  }
  return jsonEncode(v.toString());
}

class ShibirImportResult {
  final bool ok;
  final String message;
  const ShibirImportResult(this.ok, this.message);
}

class ShibirStore {
  ShibirStore._();

  static Box get _box => Hive.box('deen_meta');
  static Box get _settings => Hive.box('settings');

  static const enabledKey = 'shibir_enabled';
  static const reminderKey = 'shibir_reminder';

  static bool get enabled => _settings.get(enabledKey) == true;
  static bool get reminderEnabled =>
      _settings.get(reminderKey, defaultValue: true) == true;

  static Future<void> setEnabled(bool v) => _settings.put(enabledKey, v);
  static Future<void> setReminder(bool v) => _settings.put(reminderKey, v);

  /// নিজের পরিচয়: নাম বসানো থাকলে সেটা, নইলে ফাইলে "আমি"।
  static String get myName => UserName.name.isEmpty ? 'আমি' : UserName.name;

  static String get myId {
    var id = _box.get('shibir_my_id')?.toString() ?? '';
    if (id.isEmpty) {
      id = 'p${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
      _box.put('shibir_my_id', id);
    }
    return id;
  }

  // ─── নিজের দিন ──────────────────────────────────────────────────────
  static String _dayKey(DateTime d) => 'shibir_day_${DeenStore.dayKey(d)}';

  /// দিনের মান। নামাজ হাতে বদলানো না থাকলে tracker থেকে নিজে আসে।
  static ShibirValues day(DateTime date) {
    final raw = _box.get(_dayKey(date));
    final values = raw is Map
        ? shibirValuesFrom(raw['values'])
        : <String, double>{};
    final manual = raw is Map && raw['prayerManual'] == true;
    if (!manual) {
      final log = DeenStore.dayLog(DeenStore.dayKey(date));
      var jamaat = 0, alone = 0, qada = 0;
      for (final entry in log.values) {
        switch (entry.mode) {
          case SalahMode.jamaat:
            jamaat++;
          case SalahMode.alone:
            alone++;
          case SalahMode.qada:
            qada++;
          case null:
            break;
        }
      }
      if (jamaat + alone + qada > 0) {
        values['prayer_jamaat'] = jamaat.toDouble();
        values['prayer_alone'] = alone.toDouble();
        values['prayer_qada'] = qada.toDouble();
      }
    }
    return values;
  }

  static bool prayerManual(DateTime date) {
    final raw = _box.get(_dayKey(date));
    return raw is Map && raw['prayerManual'] == true;
  }

  static bool dayTouched(DateTime date) {
    final raw = _box.get(_dayKey(date));
    return raw is Map && raw['touched'] == true;
  }

  static Future<void> saveDay(
    DateTime date,
    ShibirValues values, {
    required bool prayerManual,
  }) async {
    await _box.put(_dayKey(date), {
      'values': shibirValuesToMap(values),
      'prayerManual': prayerManual,
      'touched': true,
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
    });
  }

  // ─── মাসিক পরিকল্পনা ────────────────────────────────────────────────
  static ShibirValues plan(String month) {
    final raw = _box.get('shibir_plan_$month');
    return raw is Map ? shibirValuesFrom(raw['values']) : const {};
  }

  static Future<void> savePlan(String month, ShibirValues values) =>
      _box.put('shibir_plan_$month', {
        'values': shibirValuesToMap(values),
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
      });

  static ShibirMonthData monthData(String month) {
    final p = month.split('-');
    final year = int.parse(p[0]), mon = int.parse(p[1]);
    final days = <String, ShibirValues>{};
    for (var d = 1; d <= shibirDaysInMonth(year, mon); d++) {
      final date = DateTime(year, mon, d);
      if (!dayTouched(date)) continue;
      days[DeenStore.dayKey(date)] = day(date);
    }
    return ShibirMonthData(month: month, days: days, plan: plan(month));
  }

  // ─── নিজের দিনে দায়িত্বশীলের সই ─────────────────────────────────────
  static ShibirReview? ownReview(DateTime date) {
    final raw = _box.get('shibir_review_${DeenStore.dayKey(date)}');
    return raw is Map ? ShibirReview.fromMap(raw) : null;
  }

  static Future<void> saveOwnReview(DateTime date, ShibirReview review) =>
      _box.put('shibir_review_${DeenStore.dayKey(date)}', review.toMap());

  // ─── অন্যের রিপোর্ট ─────────────────────────────────────────────────
  static List<ShibirPerson> people() {
    final out = <ShibirPerson>[];
    for (final key in _box.keys) {
      final k = key.toString();
      if (!k.startsWith('shibir_person_')) continue;
      final raw = _box.get(key);
      if (raw is Map) out.add(ShibirPerson.fromMap(raw));
    }
    out.sort((a, b) => a.name.compareTo(b.name));
    return out;
  }

  static Future<void> savePerson(ShibirPerson person) =>
      _box.put('shibir_person_${person.id}', person.toMap());

  static Future<void> deletePerson(String id) =>
      _box.delete('shibir_person_$id');

  static Future<void> deletePersonMonth(String id, String month) async {
    final person = people().where((p) => p.id == id).firstOrNull;
    if (person == null) return;
    final months = Map<String, ShibirMonthData>.from(person.months)
      ..remove(month);
    final reviews = Map<String, Map<String, ShibirReview>>.from(person.reviews)
      ..remove(month);
    if (months.isEmpty) {
      await deletePerson(id);
    } else {
      await savePerson(
        ShibirPerson(
          id: person.id,
          name: person.name,
          months: months,
          reviews: reviews,
          importedAt: person.importedAt,
        ),
      );
    }
  }

  // ─── ফাইল export / import ───────────────────────────────────────────
  static Map<String, Object?> monthFilePayload(String month) {
    final data = monthData(month);
    final payload = <String, Object?>{
      'format': 'lifeos_shibir_report',
      'version': 1,
      'kind': 'month',
      'person': {'id': myId, 'name': myName},
      'month': month,
      'days': {
        for (final e in data.days.entries) e.key: shibirValuesToMap(e.value),
      },
      'plan': shibirValuesToMap(data.plan),
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
    };
    payload['seal'] = shibirSeal(payload);
    return payload;
  }

  static String monthFileJson(String month) =>
      const JsonEncoder.withIndent('  ').convert(monthFilePayload(month));

  static Map<String, Object?> reviewFilePayload(
    ShibirPerson person,
    String month,
  ) {
    final reviews = person.reviews[month] ?? const {};
    final payload = <String, Object?>{
      'format': 'lifeos_shibir_report',
      'version': 1,
      'kind': 'review',
      'targetPersonId': person.id,
      'month': month,
      'reviews': {for (final e in reviews.entries) e.key: e.value.toMap()},
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
    };
    payload['seal'] = shibirSeal(payload);
    return payload;
  }

  static String reviewFileJson(ShibirPerson person, String month) =>
      const JsonEncoder.withIndent('  ')
          .convert(reviewFilePayload(person, month));

  /// ফাইল import: মাসের রিপোর্ট হলে অন্যের নামে save, সইয়ের ফাইল
  /// হলে নিজের দিনে "দেখা হয়েছে" চিহ্ন।
  static Future<ShibirImportResult> importJson(String raw) async {
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return const ShibirImportResult(
        false,
        'ফাইলটি পড়া যায়নি — বৈধ ফাইল নয়।',
      );
    }
    if (decoded is! Map) {
      return const ShibirImportResult(false, 'এটি শিবির রিপোর্টের ফাইল নয়।');
    }
    final root = <String, Object?>{
      for (final e in decoded.entries) e.key.toString(): e.value,
    };
    if (root['format'] != 'lifeos_shibir_report') {
      return const ShibirImportResult(false, 'এটি শিবির রিপোর্টের ফাইল নয়।');
    }
    final seal = root['seal']?.toString() ?? '';
    if (seal.isEmpty || seal != shibirSeal(root)) {
      return const ShibirImportResult(
        false,
        'ফাইলের সিল মিলছে না — সংখ্যা বদলানো হয়ে থাকতে পারে।',
      );
    }
    final month = root['month']?.toString() ?? '';
    if (!RegExp(r'^\d{4}-\d{2}$').hasMatch(month)) {
      return const ShibirImportResult(false, 'ফাইলে মাস ঠিক নেই।');
    }

    if (root['kind'] == 'review') {
      final target = root['targetPersonId']?.toString() ?? '';
      if (target != myId) {
        return const ShibirImportResult(
          false,
          'এই সইয়ের ফাইলটি অন্য কারও জন্য।',
        );
      }
      final reviews = root['reviews'];
      if (reviews is! Map || reviews.isEmpty) {
        return const ShibirImportResult(false, 'ফাইলে সই নেই।');
      }
      var count = 0;
      for (final e in reviews.entries) {
        final date = DateTime.tryParse(e.key.toString());
        if (date == null || e.value is! Map) continue;
        await saveOwnReview(
          date,
          ShibirReview.fromMap(e.value as Map<dynamic, dynamic>),
        );
        count++;
      }
      return ShibirImportResult(
        true,
        '$count দিনে দায়িত্বশীলের সই ও মন্তব্য যোগ হয়েছে।',
      );
    }

    if (root['kind'] != 'month') {
      return const ShibirImportResult(false, 'ফাইলের ধরন চেনা যায়নি।');
    }
    final personRaw = root['person'];
    final personId = personRaw is Map ? personRaw['id']?.toString() ?? '' : '';
    final personName = personRaw is Map
        ? personRaw['name']?.toString() ?? ''
        : '';
    if (personId.isEmpty) {
      return const ShibirImportResult(false, 'ফাইলে নাম/পরিচয় নেই।');
    }
    if (personId == myId) {
      return const ShibirImportResult(false, 'এটি আপনার নিজের রিপোর্টের ফাইল।');
    }
    final daysRaw = root['days'];
    final monthData = ShibirMonthData(
      month: month,
      days: {
        if (daysRaw is Map)
          for (final e in daysRaw.entries)
            e.key.toString(): shibirValuesFrom(e.value),
      },
      plan: shibirValuesFrom(root['plan']),
    );
    final existing = people().where((p) => p.id == personId).firstOrNull;
    final months = <String, ShibirMonthData>{
      ...?existing?.months,
      month: monthData,
    };
    await savePerson(
      ShibirPerson(
        id: personId,
        name: personName.isEmpty ? 'নামহীন' : personName,
        months: months,
        reviews: existing?.reviews ?? const {},
        importedAt: DateTime.now().toUtc().toIso8601String(),
      ),
    );
    return ShibirImportResult(
      true,
      '${personName.isEmpty ? 'নামহীন' : personName}-এর $month মাসের রিপোর্ট যোগ হয়েছে।',
    );
  }

  // ─── সারাংশ ─────────────────────────────────────────────────────────
  /// গত ৭ দিন বনাম তার আগের ৭ দিন, আর সবচেয়ে কম বিষয়গুলো।
  static ({ShibirValues last7, ShibirValues prev7, List<ShibirSection> weakest})
  weekSummary(DateTime now) {
    ShibirValues sumRange(DateTime end, int days) {
      final out = <String, double>{};
      for (var i = 0; i < days; i++) {
        final date = DateTime(end.year, end.month, end.day - i);
        if (!dayTouched(date)) continue;
        for (final e in day(date).entries) {
          out[e.key] = (out[e.key] ?? 0) + e.value;
        }
      }
      return out;
    }

    final last7 = sumRange(now, 7);
    final prev7 = sumRange(now.subtract(const Duration(days: 7)), 7);
    final scores = <(ShibirSection, double)>[];
    for (final section in ShibirForm.sections) {
      var sum = 0.0;
      var n = 0;
      for (var i = 0; i < 7; i++) {
        final date = DateTime(now.year, now.month, now.day - i);
        if (!dayTouched(date)) continue;
        sum += shibirSectionScore(section, day(date));
        n++;
      }
      scores.add((section, n == 0 ? 0 : sum / n));
    }
    scores.sort((a, b) => a.$2.compareTo(b.$2));
    return (
      last7: last7,
      prev7: prev7,
      weakest: [for (final s in scores.take(3)) s.$1],
    );
  }

  /// text আকারে মাসের রিপোর্ট (share করার জন্য)।
  static String monthText(String month, {String? name}) {
    final data = monthData(month);
    final buf = StringBuffer()
      ..writeln('শিবির রিপোর্ট — ${name ?? myName}')
      ..writeln(
        'মাস: $month · ভরা দিন: ${data.filledDates.length}/${data.daysInMonth}',
      )
      ..writeln('গড় অগ্রগতি: ${(data.averageScore * 100).round()}%');
    final totals = data.totals;
    for (final section in ShibirForm.sections) {
      final parts = [
        for (final f in section.fields)
          '${f.label}: ${shibirNum(totals[f.id] ?? 0)}',
      ];
      buf.writeln('${section.title} — ${parts.join(', ')}');
    }
    return buf.toString();
  }

  static String dayText(DateTime date) {
    final values = day(date);
    final buf = StringBuffer()
      ..writeln('শিবির রিপোর্ট — $myName')
      ..writeln('তারিখ: ${DeenStore.dayKey(date)}');
    for (final section in ShibirForm.sections) {
      final parts = [
        for (final f in section.fields)
          f.isTick
              ? '${f.label}: ${(values[f.id] ?? 0) > 0 ? 'হ্যাঁ' : 'না'}'
              : '${f.label}: ${shibirNum(values[f.id] ?? 0)}',
      ];
      buf.writeln('${section.title} — ${parts.join(', ')}');
    }
    return buf.toString();
  }
}
