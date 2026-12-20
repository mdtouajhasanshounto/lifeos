import 'package:hive/hive.dart';
import 'package:lifeos/services/prayer_day_service.dart';

/// রমজান mode-এর মূল যুক্তি ও সংরক্ষণ।
///
/// - তারিখ: tabular হিসাব + চাঁদ দেখা ±১ দিন সমন্বয়
///   ([PrayerDayService.moonOffset]) — countdown, বিশেষ কার্ড,
///   notification, ঈদ সব একই সমন্বিত তারিখ ব্যবহার করে।
/// - রোজা/তারাবি tick, কাযা, ইতিকাফ note, notification পছন্দ:
///   `deen_meta` box-এর `ramadan` key (sync allowlist-এ আছে)।
class RamadanDayContent {
  final String amal;
  final String duaArabic;
  final String duaTranslit;
  final String duaMeaning;
  final String duaSource;
  const RamadanDayContent(
    this.amal,
    this.duaArabic,
    this.duaTranslit,
    this.duaMeaning,
    this.duaSource,
  );
}

abstract final class Ramadan {
  static const key = 'ramadan';

  // ─── তারিখ ──────────────────────────────────────────────────────────

  static int yearFor(DateTime now) => PrayerDayService.ramadanYearFor(now);

  static DateTime startOf(int hijriYear) =>
      PrayerDayService.ramadanStart(hijriYear);

  static DateTime eidOf(int hijriYear) => PrayerDayService.eidFitr(hijriYear);

  /// আজ কত রমজান (১–৩০), রমজানে না থাকলে null।
  /// [now]-এর তারিখ দিয়েই গণনা (মাগরিবের পরও ওই দিনের রোজাই ধরা হয়)।
  static int? dayNumber(DateTime now) {
    final start = startOf(yearFor(now));
    final today = DateTime(now.year, now.month, now.day);
    final diff = today.difference(start).inDays;
    return (diff >= 0 && diff < 30) ? diff + 1 : null;
  }

  static bool isRamadan(DateTime now) => dayNumber(now) != null;

  /// রমজান শুরুর আগের দিন (চাঁদ দেখার সন্ধ্যা) কিনা।
  static bool isMoonEve(DateTime now) {
    final start = startOf(yearFor(now));
    final today = DateTime(now.year, now.month, now.day);
    return start.difference(today).inDays == 1;
  }

  static String decadeName(int day) => day <= 10
      ? 'রহমতের দশক'
      : day <= 20
      ? 'মাগফিরাতের দশক'
      : 'নাজাতের দশক';

  /// শেষ দশকের বিজোড় রাত — লাইলাতুল কদর খোঁজার রাত।
  static bool isQadrNight(int day) =>
      day >= 21 && day <= 29 && day.isOdd;

  // ─── Countdown ──────────────────────────────────────────────────────

  /// এখন থেকে পরের লক্ষ্য: সেহরির শেষ / ইফতার / ঈদ / রমজান শুরু।
  static ({String label, DateTime target}) countdownTarget(
    DateTime now, {
    List<RamadanDay>? schedule,
  }) {
    final days = schedule ?? PrayerDayService.ramadanSchedule(now: now);
    final today = DateTime(now.year, now.month, now.day);
    for (final d in days) {
      final date = DateTime(d.date.year, d.date.month, d.date.day);
      if (date.isBefore(today)) continue;
      if (date == today) {
        if (now.isBefore(d.sehriEnd)) {
          return (label: 'সেহরির শেষ হতে বাকি', target: d.sehriEnd);
        }
        if (now.isBefore(d.iftar)) {
          return (label: 'ইফতারের বাকি', target: d.iftar);
        }
        continue; // আজকের ইফতার শেষ — পরের দিন
      }
      // আগামী দিনের সেহরি (রমজান শুরুর আগেও এটাই প্রথম লক্ষ্য)।
      if (d.day == 1) {
        return (label: '১ম রোজার সেহরির শেষ হতে বাকি', target: d.sehriEnd);
      }
      return (label: 'সেহরির শেষ হতে বাকি', target: d.sehriEnd);
    }
    // ৩০ রোজা শেষ — ঈদের দিকে।
    final eid = eidOf(yearFor(now));
    return (
      label: 'ঈদুল ফিতরের বাকি (সম্ভাব্য)',
      target: DateTime(eid.year, eid.month, eid.day),
    );
  }

  static String countdownLabel(Duration left) {
    if (left.isNegative) return '০০:০০:০০';
    final d = left.inDays;
    final h = left.inHours % 24;
    final m = left.inMinutes % 60;
    final s = left.inSeconds % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    if (d > 0) return '$d দিন ${two(h)}:${two(m)}:${two(s)}';
    return '${two(h)}:${two(m)}:${two(s)}';
  }

  // ─── প্রতিদিনের বিশেষ কার্ডের বিষয়বস্তু ────────────────────────────
  // আমল সাধারণ নির্দেশনা; দুআ যাচাই করা উৎস থেকে (সূত্রসহ), AI দিয়ে
  // আরবি বানানো হয়নি।

  static const _iftarDua = RamadanDayContent(
    '',
    'ذَهَبَ الظَّمَأُ وَابْتَلَّتِ الْعُرُوقُ وَثَبَتَ الْأَجْرُ إِنْ شَاءَ اللَّهُ',
    'যাহাবায যামাউ ওয়াবতাল্লাতিল উরূকু ওয়া সাবাতাল আজরু ইন শা আল্লাহ',
    'পিপাসা দূর হলো, শিরা-উপশিরা সিক্ত হলো এবং প্রতিদান সাব্যস্ত হলো, ইনশাআল্লাহ।',
    'আবু দাউদ ২৩৫৭',
  );

  static const _qadrDua = RamadanDayContent(
    '',
    'اللَّهُمَّ إِنَّكَ عَفُوٌّ تُحِبُّ الْعَفْوَ فَاعْفُ عَنِّي',
    'আল্লাহুম্মা ইন্নাকা আফুউন তুহিব্বুল আফওয়া ফা\'ফু আন্নি',
    'হে আল্লাহ, আপনি ক্ষমাশীল, ক্ষমা পছন্দ করেন — আমাকে ক্ষমা করুন।',
    'তিরমিজি ৩৫১৩',
  );

  static const _duas = <RamadanDayContent>[
    _iftarDua,
    RamadanDayContent(
      '',
      'رَبَّنَا آتِنَا فِي الدُّنْيَا حَسَنَةً وَفِي الْآخِرَةِ حَسَنَةً وَقِنَا عَذَابَ النَّارِ',
      'রাব্বানা আতিনা ফিদ্দুনইয়া হাসানাতাও ওয়া ফিল আখিরাতি হাসানাতাও ওয়া কিনা আযাবান্নার',
      'হে আমাদের রব, দুনিয়াতে কল্যাণ দিন, আখিরাতেও কল্যাণ দিন এবং জাহান্নামের শাস্তি থেকে বাঁচান।',
      'সূরা বাকারা ২০১',
    ),
    RamadanDayContent(
      '',
      'أَسْتَغْفِرُ اللَّهَ وَأَتُوبُ إِلَيْهِ',
      'আস্তাগফিরুল্লাহা ওয়া আতূবু ইলাইহি',
      'আমি আল্লাহর কাছে ক্ষমা চাই এবং তাঁর দিকে ফিরে আসি।',
      'বুখারি ৬৩০৭',
    ),
    RamadanDayContent(
      '',
      'اللَّهُمَّ أَعِنِّي عَلَى ذِكْرِكَ وَشُكْرِكَ وَحُسْنِ عِبَادَتِكَ',
      'আল্লাহুম্মা আ\'ইন্নি আলা যিকরিকা ওয়া শুকরিকা ওয়া হুসনি ইবাদাতিক',
      'হে আল্লাহ, আপনার যিকির, শুকরিয়া ও সুন্দর ইবাদতে আমাকে সাহায্য করুন।',
      'আবু দাউদ ১৫২২',
    ),
    RamadanDayContent(
      '',
      'سُبْحَانَ اللَّهِ وَبِحَمْدِهِ',
      'সুবহানাল্লাহি ওয়া বিহামদিহি',
      'আল্লাহ পবিত্র, তাঁরই প্রশংসা। (দিনে ১০০ বার)',
      'মুসলিম ২৬৯২',
    ),
    RamadanDayContent(
      '',
      'لَا إِلَهَ إِلَّا اللَّهُ وَحْدَهُ لَا شَرِيكَ لَهُ، لَهُ الْمُلْكُ وَلَهُ الْحَمْدُ وَهُوَ عَلَى كُلِّ شَيْءٍ قَدِيرٌ',
      'লা ইলাহা ইল্লাল্লাহু ওয়াহদাহু লা শারিকা লাহু, লাহুল মুলকু ওয়া লাহুল হামদু ওয়া হুয়া আলা কুল্লি শাইয়িন কাদির',
      'আল্লাহ ছাড়া কোনো ইলাহ নেই, তিনি এক, তাঁর শরিক নেই; রাজত্ব ও প্রশংসা তাঁরই, তিনি সবকিছুর ওপর ক্ষমতাবান।',
      'বুখারি ৩২৯৩, মুসলিম ২৬৯১',
    ),
    RamadanDayContent(
      '',
      'اللَّهُمَّ إِنِّي أَسْأَلُكَ الْعَفْوَ وَالْعَافِيَةَ فِي الدُّنْيَا وَالْآخِرَةِ',
      'আল্লাহুম্মা ইন্নি আসআলুকাল আফওয়া ওয়াল আফিয়াতা ফিদ্দুনইয়া ওয়াল আখিরাহ',
      'হে আল্লাহ, দুনিয়া ও আখিরাতে আপনার ক্ষমা ও নিরাপত্তা চাই।',
      'তিরমিজি ৩৫৫৮',
    ),
    RamadanDayContent(
      '',
      'يَا مُقَلِّبَ الْقُلُوبِ ثَبِّتْ قَلْبِي عَلَى دِينِكَ',
      'ইয়া মুকাল্লিবাল কুলূব, সাব্বিত কালবি আলা দিনিক',
      'হে অন্তরসমূহের পরিবর্তনকারী, আমার অন্তরকে আপনার দ্বীনের ওপর স্থির রাখুন।',
      'তিরমিজি ৩৫২২',
    ),
    RamadanDayContent(
      '',
      'حَسْبُنَا اللَّهُ وَنِعْمَ الْوَكِيلُ',
      'হাসবুনাল্লাহু ওয়া নি\'মাল ওয়াকিল',
      'আল্লাহই আমাদের জন্য যথেষ্ট, তিনি উত্তম কর্মবিধায়ক।',
      'সূরা আলে ইমরান ১৭৩',
    ),
    RamadanDayContent(
      '',
      'لَا حَوْلَ وَلَا قُوَّةَ إِلَّا بِاللَّهِ',
      'লা হাওলা ওয়ালা কুওয়াতা ইল্লা বিল্লাহ',
      'আল্লাহর সাহায্য ছাড়া কোনো শক্তি ও সামর্থ্য নেই।',
      'বুখারি ৬৩৮৪',
    ),
    RamadanDayContent(
      '',
      'رَبَّنَا اغْفِرْ لِي وَلِوَالِدَيَّ وَلِلْمُؤْمِنِينَ يَوْمَ يَقُومُ الْحِسَابُ',
      'রাব্বানাগফিরলি ওয়ালি ওয়ালিদাইয়া ওয়ালিল মু\'মিনিনা ইয়াওমা ইয়াকুমুল হিসাব',
      'হে আমাদের রব, হিসাবের দিন আমাকে, আমার পিতা-মাতাকে ও মুমিনদের ক্ষমা করুন।',
      'সূরা ইবরাহিম ৪১',
    ),
    RamadanDayContent(
      '',
      'رَضِيتُ بِاللَّهِ رَبًّا وَبِالْإِسْلَامِ دِينًا وَبِمُحَمَّدٍ صَلَّى اللَّهُ عَلَيْهِ وَسَلَّمَ نَبِيًّا',
      'রাদিতু বিল্লাহি রাব্বাও ওয়া বিল ইসলামি দিনাও ওয়া বিমুহাম্মাদিন সাল্লাল্লাহু আলাইহি ওয়া সাল্লামা নাবিয়্যা',
      'আল্লাহকে রব, ইসলামকে দ্বীন এবং মুহাম্মাদ ﷺ-কে নবী হিসেবে মেনে সন্তুষ্ট হলাম।',
      'আবু দাউদ ১৫২৯',
    ),
  ];

  static const _amals = <String>[
    'প্রথম রোজা: সেহরি খেয়ে নিয়ত ঠিক করুন, পাঁচ ওয়াক্ত জামাতে পড়ার চেষ্টা শুরু করুন।',
    'আজ কুরআনের আজকের অংশ অর্থসহ পড়ুন, একটি আয়াত বেছে আমল ঠিক করুন।',
    'ইফতারের আগে দুআর সময় রাখুন — রোজাদারের দুআ কবুলের আশা করা যায়।',
    'আজ একজন রোজাদারকে ইফতার করান বা সামর্থ্য অনুযায়ী দান করুন।',
    'জুমুআ হলে সূরা কাহফ পড়ুন; না হলে সূরা মূলক রাতে পড়ুন।',
    'আজ গীবত ও অপ্রয়োজনীয় কথা থেকে জিহ্বা হেফাজত করুন।',
    'তারাবির পর কিছুক্ষণ যিকির ও ইস্তিগফার করুন।',
    'আজ পিতা-মাতার জন্য বিশেষ দুআ করুন, খোঁজ নিন।',
    'সেহরিতে উঠে দুই রাকাত তাহাজ্জুদ পড়ার চেষ্টা করুন।',
    'রহমতের দশকের শেষ দিন: আল্লাহর রহমত চেয়ে লম্বা দুআ করুন।',
    'মাগফিরাতের দশক শুরু: আগের ভুলের জন্য তওবা নবায়ন করুন।',
    'আজ কারো হক নষ্ট হয়ে থাকলে ফিরিয়ে দিন বা ক্ষমা চান।',
    'কুরআনের আজকের অংশ তিলাওয়াতের পাশাপাশি একটি সূরা মুখস্থ শুরু করুন।',
    'আজ সদকা দিন গোপনে, পরিমাণ ছোট হলেও।',
    'ইফতারের টেবিলে অপচয় কমান, বাড়তি খাবার ভাগ করে দিন।',
    'আজ আত্মীয়তার সম্পর্ক রক্ষায় ফোন করুন বা দেখা করুন।',
    'রাতে সূরা বাকারার শেষ দুই আয়াত পড়ুন।',
    'আজ নিজের একটি খারাপ অভ্যাস ছাড়ার সংকল্প করে লিখে রাখুন।',
    'তারাবি ও বিতর শেষ করে ঘুমের আগে ইস্তিগফার পড়ুন।',
    'মাগফিরাতের দশকের শেষ দিন: ক্ষমা চেয়ে কান্নাকাটি করে দুআ করুন।',
    'নাজাতের দশক ও কদরের রাত খোঁজা শুরু: রাতে বেশি ইবাদত করুন।',
    'আজ ইতিকাফের নিয়ত/পরিকল্পনা থাকলে প্রস্তুতি নিন।',
    'কদরের সম্ভাব্য রাত: কদরের দুআ বারবার পড়ুন, রাত জাগুন।',
    'আজ যাকাতের হিসাব বাকি থাকলে শেষ করুন।',
    'কদরের সম্ভাব্য রাত: দান-সদকা ও দুআতে রাত কাটান।',
    'আজ ফিতরার হিসাব করে রাখুন, ঈদের আগেই দেওয়ার ব্যবস্থা করুন।',
    'কদরের সবচেয়ে সম্ভাব্য রাতগুলোর একটি: পুরো রাত ইবাদতে মন দিন।',
    'আজ কুরআন খতমের বাকি অংশ মিলিয়ে নিন।',
    'কদরের সম্ভাব্য শেষ রাত: ক্ষমার দুআ ও ইস্তিগফারে রাত কাটান।',
    'শেষ রোজা: মাসের আমল কবুলের দুআ করুন, ঈদের প্রস্তুতি নিন।',
  ];

  /// ওই দিনের বিশেষ কার্ড (১–৩০)। কদরের রাতে কদরের দুআই আসে।
  static RamadanDayContent contentFor(int day) {
    final d = day.clamp(1, 30);
    final dua = isQadrNight(d) ? _qadrDua : _duas[(d - 1) % _duas.length];
    return RamadanDayContent(
      _amals[d - 1],
      dua.duaArabic,
      dua.duaTranslit,
      dua.duaMeaning,
      dua.duaSource,
    );
  }

  /// খতম পরিকল্পনা: প্রতিদিন ১ পারা করে ৩০ দিনে খতম।
  static int paraFor(int day) => day.clamp(1, 30);

  // ─── সংরক্ষণ (deen_meta / ramadan) ──────────────────────────────────

  static Box<dynamic> get _box => Hive.box('deen_meta');

  static Map<String, dynamic> _load() {
    if (!Hive.isBoxOpen('deen_meta')) return {};
    final raw = _box.get(key);
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return {};
  }

  static Future<void> _save(Map<String, dynamic> data) =>
      _box.put(key, data);

  static String _dayKey(int hijriYear, int day) => '$hijriYear-$day';

  static Set<String> _ticks(String field, int hijriYear, int day) {
    final all = _load()[field];
    if (all is Map) {
      final list = all[_dayKey(hijriYear, day)];
      if (list is List) return {for (final e in list) e.toString()};
    }
    return {};
  }

  /// ওই দিনের tick: 'roza' / 'tarabi'।
  static Set<String> ticksFor(int hijriYear, int day) =>
      _ticks('ticks', hijriYear, day);

  static Future<void> toggleTick(int hijriYear, int day, String id) async {
    final data = _load();
    final all = data['ticks'] is Map
        ? Map<String, dynamic>.from(data['ticks'] as Map)
        : <String, dynamic>{};
    final current = ticksFor(hijriYear, day);
    if (!current.remove(id)) current.add(id);
    all[_dayKey(hijriYear, day)] = current.toList()..sort();
    data['ticks'] = all;
    await _save(data);
  }

  /// এই রমজানে কয়টা রোজা/তারাবি tick হয়েছে।
  static ({int roza, int tarabi}) totals(int hijriYear) {
    var roza = 0, tarabi = 0;
    for (var d = 1; d <= 30; d++) {
      final t = ticksFor(hijriYear, d);
      if (t.contains('roza')) roza++;
      if (t.contains('tarabi')) tarabi++;
    }
    return (roza: roza, tarabi: tarabi);
  }

  /// কাযা রোজার হিসাব (নিজে বসানো সংখ্যা, কমানো-বাড়ানো যায়)।
  static int get qaza => (_load()['qaza'] as num?)?.toInt() ?? 0;

  static Future<void> setQaza(int v) async {
    final data = _load();
    data['qaza'] = v.clamp(0, 999);
    await _save(data);
  }

  static String get itikafNote => (_load()['itikaf'] as String?) ?? '';

  static Future<void> setItikafNote(String v) async {
    final data = _load();
    data['itikaf'] = v;
    await _save(data);
  }

  // Notification পছন্দ: সেহরি/ইফতারের কত মিনিট আগে মনে করাবে।
  static bool get sehriBeforeOn => _load()['sehriBeforeOn'] != false;
  static bool get iftarBeforeOn => _load()['iftarBeforeOn'] != false;
  static int get sehriBeforeMin =>
      ((_load()['sehriBeforeMin'] as num?)?.toInt() ?? 30).clamp(5, 120);
  static int get iftarBeforeMin =>
      ((_load()['iftarBeforeMin'] as num?)?.toInt() ?? 10).clamp(5, 120);

  static Future<void> saveNotifPrefs({
    bool? sehriBeforeOn,
    bool? iftarBeforeOn,
    int? sehriBeforeMin,
    int? iftarBeforeMin,
  }) async {
    final data = _load();
    if (sehriBeforeOn != null) data['sehriBeforeOn'] = sehriBeforeOn;
    if (iftarBeforeOn != null) data['iftarBeforeOn'] = iftarBeforeOn;
    if (sehriBeforeMin != null) data['sehriBeforeMin'] = sehriBeforeMin;
    if (iftarBeforeMin != null) data['iftarBeforeMin'] = iftarBeforeMin;
    await _save(data);
  }
}
