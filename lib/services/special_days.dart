import 'package:hive/hive.dart';
import 'package:lifeos/services/prayer_day_service.dart';
import 'package:lifeos/services/text_normalizer.dart';

/// 📅 হিজরি / বাংলা / ইংরেজি ক্যালেন্ডার + গুরুত্বপূর্ণ দিন।
///
/// - হিজরি: বিদ্যমান tabular (গাণিতিক) হিসাব — চাঁদ দেখার ওপর নির্ভর
///   করে একদিন এদিক-ওদিক হতে পারে, পর্দায় note থাকে।
/// - বাংলা: বাংলাদেশের সংশোধিত পঞ্জিকা (১৪ এপ্রিল = ১ বৈশাখ,
///   প্রথম ৬ মাস ৩১ দিন, ফাল্গুন ২৯/অধিবর্ষে ৩০)।
/// - দিনের তথ্য যাচাই করা উৎস থেকে সংক্ষেপে, সূত্রসহ; বিতর্কিত
///   তারিখ/ফজিলতে মতভেদের note দেওয়া আছে।

enum CalendarMode { hijri, bangla, gregorian }

enum DayCategory { islamic, bangla }

class SpecialDay {
  final String id;
  final String title;
  final String emoji;
  final DayCategory category;

  /// 3 = সবচেয়ে গুরুত্বপূর্ণ (full-screen), 2 = মাঝারি, 1 = সাধারণ।
  final int importance;
  final bool fasting;
  final bool moonDependent;
  final String why;
  final String history;
  final List<String> amal;
  final String? duaArabic;
  final String? duaMeaning;
  final String source;

  const SpecialDay({
    required this.id,
    required this.title,
    required this.emoji,
    required this.category,
    required this.importance,
    this.fasting = false,
    this.moonDependent = false,
    required this.why,
    required this.history,
    required this.amal,
    this.duaArabic,
    this.duaMeaning,
    required this.source,
  });
}

class SpecialDayOccurrence {
  final SpecialDay day;
  final DateTime date; // local midnight
  const SpecialDayOccurrence(this.day, this.date);

  int daysFrom(DateTime today) => DateTime(
    date.year,
    date.month,
    date.day,
  ).difference(DateTime(today.year, today.month, today.day)).inDays;
}

class SpecialDays {
  SpecialDays._();

  static String bn(Object v) => TextNormalizer.banglaDigits(v.toString());

  // ─── বাংলা ক্যালেন্ডার (বাংলাদেশ, সংশোধিত) ──────────────────────────
  static const banglaMonths = [
    'বৈশাখ',
    'জ্যৈষ্ঠ',
    'আষাঢ়',
    'শ্রাবণ',
    'ভাদ্র',
    'আশ্বিন',
    'কার্তিক',
    'অগ্রহায়ণ',
    'পৌষ',
    'মাঘ',
    'ফাল্গুন',
    'চৈত্র',
  ];

  static const gregMonths = [
    'জানুয়ারি',
    'ফেব্রুয়ারি',
    'মার্চ',
    'এপ্রিল',
    'মে',
    'জুন',
    'জুলাই',
    'আগস্ট',
    'সেপ্টেম্বর',
    'অক্টোবর',
    'নভেম্বর',
    'ডিসেম্বর',
  ];

  static bool _leap(int y) => (y % 4 == 0 && y % 100 != 0) || y % 400 == 0;

  /// বাংলা বছরের মাসের দৈর্ঘ্য; ফাল্গুন অধিবর্ষে (যে ফেব্রুয়ারি পড়ে) ৩০।
  static List<int> banglaMonthLengths(int banglaYear) => [
    31, 31, 31, 31, 31, 31, 30, 30, 30, 30,
    _leap(banglaYear + 594) ? 30 : 29,
    30,
  ];

  static ({int year, int month, int day}) banglaOf(DateTime date) {
    final d = DateTime(date.year, date.month, date.day);
    var start = DateTime(date.year, 4, 14);
    var year = date.year - 593;
    if (d.isBefore(start)) {
      start = DateTime(date.year - 1, 4, 14);
      year = date.year - 594;
    }
    var remaining = d.difference(start).inDays;
    final lengths = banglaMonthLengths(year);
    var month = 0;
    while (remaining >= lengths[month]) {
      remaining -= lengths[month];
      month++;
    }
    return (year: year, month: month + 1, day: remaining + 1);
  }

  static DateTime gregorianOfBangla(int year, int month, int day) {
    var date = DateTime(year + 593, 4, 14);
    final lengths = banglaMonthLengths(year);
    var offset = day - 1;
    for (var m = 0; m < month - 1; m++) {
      offset += lengths[m];
    }
    return date.add(Duration(days: offset));
  }

  static int hijriMonthLength(int year, int month) {
    final start = PrayerDayService.gregorianOfHijri(year, month, 1);
    final next = month == 12
        ? PrayerDayService.gregorianOfHijri(year + 1, 1, 1)
        : PrayerDayService.gregorianOfHijri(year, month + 1, 1);
    return next.difference(start).inDays;
  }

  /// একটা মাসের সব তারিখ (Gregorian) — mode অনুযায়ী।
  static List<DateTime> monthDates(CalendarMode mode, int year, int month) {
    switch (mode) {
      case CalendarMode.hijri:
        final first = PrayerDayService.gregorianOfHijri(year, month, 1);
        return [
          for (var i = 0; i < hijriMonthLength(year, month); i++)
            first.add(Duration(days: i)),
        ];
      case CalendarMode.bangla:
        final first = gregorianOfBangla(year, month, 1);
        return [
          for (var i = 0; i < banglaMonthLengths(year)[month - 1]; i++)
            first.add(Duration(days: i)),
        ];
      case CalendarMode.gregorian:
        final count = DateTime(year, month + 1, 0).day;
        return [for (var d = 1; d <= count; d++) DateTime(year, month, d)];
    }
  }

  static String monthTitle(CalendarMode mode, int year, int month) {
    switch (mode) {
      case CalendarMode.hijri:
        return '${PrayerDayService.hijriMonthNames[month - 1]} ${bn(year)} হিজরি';
      case CalendarMode.bangla:
        return '${banglaMonths[month - 1]} ${bn(year)} বঙ্গাব্দ';
      case CalendarMode.gregorian:
        return '${gregMonths[month - 1]} ${bn(year)}';
    }
  }

  static ({int year, int month}) currentMonth(
    CalendarMode mode,
    DateTime date,
  ) {
    switch (mode) {
      case CalendarMode.hijri:
        final h = PrayerDayService.hijriOf(date);
        return (year: h.year, month: h.month);
      case CalendarMode.bangla:
        final b = banglaOf(date);
        return (year: b.year, month: b.month);
      case CalendarMode.gregorian:
        return (year: date.year, month: date.month);
    }
  }

  static String tripleLabel(DateTime date) {
    final h = PrayerDayService.hijriOf(date);
    final b = banglaOf(date);
    return '${bn(date.day)} ${gregMonths[date.month - 1]} ${bn(date.year)} · '
        '${bn(h.day)} ${PrayerDayService.hijriMonthNames[h.month - 1]} ${bn(h.year)} হিজরি · '
        '${bn(b.day)} ${banglaMonths[b.month - 1]} ${bn(b.year)} বঙ্গাব্দ';
  }

  // ─── গুরুত্বপূর্ণ দিনের সংজ্ঞা ───────────────────────────────────────
  // (hijriMonth, hijriDay) অথবা (gregMonth, gregDay) অথবা (banglaMonth, banglaDay)
  static const _hijriDefs = <(int, int, SpecialDay)>[
    (
      9,
      1,
      SpecialDay(
        id: 'ramadan_start',
        title: 'রমজান শুরু',
        emoji: '🌙',
        category: DayCategory.islamic,
        importance: 3,
        fasting: true,
        moonDependent: true,
        why:
            'রোজার মাস শুরু। এই মাসে কুরআন নাজিল হয়েছে; রোজা ইসলামের পাঁচ স্তম্ভের একটি।',
        history:
            'দ্বিতীয় হিজরিতে রমজানের রোজা ফরজ হয়। চাঁদ দেখে মাস শুরু করা সুন্নত পদ্ধতি।',
        amal: [
          'সেহরি খেয়ে রোজার নিয়ত করা',
          'তারাবির নামাজ পড়া',
          'কুরআন তিলাওয়াতের পরিকল্পনা করা',
          'দান-সদকার অভ্যাস শুরু করা',
        ],
        duaArabic: 'اللَّهُمَّ أَهِلَّهُ عَلَيْنَا بِالْأَمْنِ وَالْإِيمَانِ',
        duaMeaning:
            'হে আল্লাহ, এই চাঁদ আমাদের ওপর নিরাপত্তা ও ঈমানসহ উদিত করুন।',
        source: 'কুরআন ২:১৮৩–১৮৫; তিরমিজি ৬৪৫',
      ),
    ),
    (
      10,
      1,
      SpecialDay(
        id: 'eid_fitr',
        title: 'ঈদুল ফিতর',
        emoji: '🎉',
        category: DayCategory.islamic,
        importance: 3,
        moonDependent: true,
        why: 'রমজানের রোজা শেষে আনন্দ ও কৃতজ্ঞতার দিন; ফিতরা আদায়ের দিন।',
        history:
            'দ্বিতীয় হিজরি থেকে মুসলিমরা ঈদুল ফিতর উদ্‌যাপন করে আসছেন। ঈদের নামাজের আগে ফিতরা দেওয়ার নির্দেশ এসেছে।',
        amal: [
          'ঈদের নামাজের আগে ফিতরা আদায় করা',
          'গোসল করে পরিষ্কার পোশাক পরা',
          'ঈদগাহে যাওয়ার আগে খেজুর খাওয়া',
          'তাকবির পড়া ও শুভেচ্ছা বিনিময়',
        ],
        duaMeaning: 'তাকাব্বালাল্লাহু মিন্না ওয়া মিনকুম — আল্লাহ আমাদের ও আপনাদের আমল কবুল করুন।',
        source: 'বুখারি ৯৫৩; বুখারি ১৫০৩ (ফিতরা)',
      ),
    ),
    (
      12,
      10,
      SpecialDay(
        id: 'eid_adha',
        title: 'ঈদুল আজহা',
        emoji: '🐄',
        category: DayCategory.islamic,
        importance: 3,
        moonDependent: true,
        why: 'কুরবানির ঈদ — হজরত ইবরাহিম (আ.)-এর ত্যাগের স্মরণে পশু কুরবানি করা হয়।',
        history:
            'ইবরাহিম (আ.) আল্লাহর নির্দেশে পুত্র ইসমাইল (আ.)-কে কুরবানি করতে উদ্যত হয়েছিলেন; আল্লাহ এর বদলে দুম্বা পাঠান। সেই স্মৃতিতেই কুরবানি।',
        amal: [
          'ঈদের নামাজ পড়া',
          'সামর্থ্য থাকলে কুরবানি করা',
          'গোশত আত্মীয় ও গরিবদের মধ্যে ভাগ করা',
          'তাশরিকের দিনগুলোতে তাকবির পড়া',
        ],
        duaArabic: 'اللَّهُ أَكْبَرُ، اللَّهُ أَكْبَرُ، لَا إِلَٰهَ إِلَّا اللَّهُ',
        duaMeaning: 'আল্লাহ সবচেয়ে বড়, আল্লাহ সবচেয়ে বড়, আল্লাহ ছাড়া কোনো ইলাহ নেই।',
        source: 'কুরআন ৩৭:১০২–১১১; কুরআন ২২:৩৬–৩৭',
      ),
    ),
    (
      12,
      9,
      SpecialDay(
        id: 'arafah',
        title: 'আরাফার দিন',
        emoji: '🏔️',
        category: DayCategory.islamic,
        importance: 3,
        fasting: true,
        moonDependent: true,
        why:
            'হাজিরা আরাফার ময়দানে অবস্থান করেন। হাজি নন এমনদের জন্য এই দিনের রোজা আগের ও পরের বছরের গুনাহের কাফফারা।',
        history:
            'বিদায় হজে রাসূলুল্লাহ (সা.) আরাফায় ভাষণ দেন; এই দিনেই দ্বীন পূর্ণাঙ্গ হওয়ার আয়াত নাজিল হয়।',
        amal: [
          'রোজা রাখা (হাজি ছাড়া)',
          'বেশি বেশি দুআ করা',
          'লা ইলাহা ইল্লাল্লাহ পড়া',
          'তাকবির পড়া',
        ],
        duaArabic:
            'لَا إِلَٰهَ إِلَّا اللَّهُ وَحْدَهُ لَا شَرِيكَ لَهُ',
        duaMeaning:
            'আল্লাহ ছাড়া কোনো ইলাহ নেই, তিনি এক, তাঁর কোনো শরিক নেই — আরাফার দিনের শ্রেষ্ঠ দুআ।',
        source: 'মুসলিম ১১৬২; তিরমিজি ৩৫৮৫; কুরআন ৫:৩',
      ),
    ),
    (
      1,
      10,
      SpecialDay(
        id: 'ashura',
        title: 'আশুরা',
        emoji: '🌊',
        category: DayCategory.islamic,
        importance: 2,
        fasting: true,
        moonDependent: true,
        why:
            'মুহাররমের ১০ তারিখ। এই দিনের রোজা বিগত এক বছরের গুনাহের কাফফারা আশা করা হয়।',
        history:
            'এই দিনে আল্লাহ হজরত মূসা (আ.) ও বনি ইসরাইলকে ফিরআউনের হাত থেকে রক্ষা করেন। এছাড়া ৬১ হিজরিতে কারবালায় ইমাম হুসাইন (রা.) শহিদ হন এই দিনেই।',
        amal: [
          '৯ ও ১০ অথবা ১০ ও ১১ মুহাররম রোজা রাখা',
          'পরিবারের জন্য খরচে প্রশস্ততা করা (প্রচলিত আমল)',
          'দুআ ও ইস্তিগফার করা',
        ],
        source: 'মুসলিম ১১৬২; বুখারি ২০০৪',
      ),
    ),
    (
      8,
      15,
      SpecialDay(
        id: 'shab_e_barat',
        title: 'শবে বরাত',
        emoji: '🕯️',
        category: DayCategory.islamic,
        importance: 2,
        moonDependent: true,
        why:
            'শাবানের ১৫ তারিখের রাত (আগের সন্ধ্যা থেকে)। এই রাতের ফজিলতের হাদিসের সনদ নিয়ে আলেমদের মতভেদ আছে; সাধারণ নফল ইবাদত করা যায়।',
        history:
            'উপমহাদেশে এই রাত বিশেষভাবে পালিত হয়। কুরআনে শাবানের এই রাতের নির্দিষ্ট উল্লেখ নেই বলে অনেক আলেম সতর্ক থাকতে বলেন।',
        amal: [
          'নফল নামাজ ও কুরআন তিলাওয়াত',
          'ইস্তিগফার ও দুআ করা',
          'পরদিন রোজা রাখা (কেউ কেউ রাখেন)',
          'আত্মীয়দের খোঁজ নেওয়া',
        ],
        source: 'তিরমিজি ৭৩৯ (সনদ নিয়ে মতভেদ আছে)',
      ),
    ),
    (
      7,
      27,
      SpecialDay(
        id: 'miraj',
        title: 'শবে মিরাজ',
        emoji: '✨',
        category: DayCategory.islamic,
        importance: 2,
        moonDependent: true,
        why:
            'রাসূলুল্লাহ (সা.)-এর ইসরা ও মিরাজের স্মরণ। এই সফরেই পাঁচ ওয়াক্ত নামাজ ফরজ হয়। তারিখটি প্রচলিত, নিশ্চিতভাবে প্রমাণিত নয়।',
        history:
            'মক্কা থেকে বাইতুল মুকাদ্দাস (ইসরা) ও সেখান থেকে ঊর্ধ্বজগতে (মিরাজ) সফরের ঘটনা কুরআন ও হাদিসে বর্ণিত। কোন তারিখে ঘটেছিল তা নিয়ে মতভেদ আছে; ২৭ রজব প্রচলিত।',
        amal: [
          'পাঁচ ওয়াক্ত নামাজের গুরুত্ব স্মরণ করা',
          'নফল নামাজ ও দুআ করা',
          'মিরাজের ঘটনা পড়া/শোনা',
        ],
        source: 'কুরআন ১৭:১; বুখারি ৩৮৮৭',
      ),
    ),
    (
      3,
      12,
      SpecialDay(
        id: 'mawlid',
        title: 'ঈদে মিলাদুন্নবী (সা.)',
        emoji: '🌹',
        category: DayCategory.islamic,
        importance: 1,
        moonDependent: true,
        why:
            'রাসূলুল্লাহ (সা.)-এর জন্মের স্মরণে পালিত দিন (প্রচলিত তারিখ ১২ রবিউল আউয়াল)। পালনের ধরন নিয়ে আলেমদের মতভেদ আছে।',
        history:
            'রাসূলুল্লাহ (সা.) হাতির বছরে রবিউল আউয়াল মাসে জন্মগ্রহণ করেন; নির্দিষ্ট তারিখ নিয়ে মতভেদ আছে, ১২ তারিখ প্রচলিত।',
        amal: [
          'রাসূলুল্লাহ (সা.)-এর জীবনী পড়া',
          'বেশি বেশি দরুদ পড়া',
          'তাঁর সুন্নতের ওপর আমলের নিয়ত করা',
        ],
        duaArabic: 'اللَّهُمَّ صَلِّ عَلَى مُحَمَّدٍ وَعَلَى آلِ مُحَمَّدٍ',
        duaMeaning: 'হে আল্লাহ, মুহাম্মদ (সা.) ও তাঁর পরিবারের ওপর রহমত বর্ষণ করুন।',
        source: 'মুসলিম ১১৬২ (সোমবারের রোজা প্রসঙ্গে জন্মের উল্লেখ)',
      ),
    ),
    (
      1,
      1,
      SpecialDay(
        id: 'hijri_new_year',
        title: 'হিজরি নববর্ষ',
        emoji: '🌙',
        category: DayCategory.islamic,
        importance: 1,
        moonDependent: true,
        why: 'নতুন হিজরি বছরের শুরু, মুহাররম মাসের প্রথম দিন। মুহাররম সম্মানিত চার মাসের একটি।',
        history:
            'হজরত উমর (রা.)-এর খিলাফতকালে রাসূলুল্লাহ (সা.)-এর হিজরতকে ভিত্তি করে হিজরি সন চালু হয়।',
        amal: [
          'বিগত বছরের হিসাব ও তওবা করা',
          'নতুন বছরের ভালো নিয়ত করা',
          'মুহাররমে নফল রোজা রাখা',
        ],
        source: 'কুরআন ৯:৩৬; মুসলিম ১১৬৩ (মুহাররমের রোজা)',
      ),
    ),
  ];

  static const _gregDefs = <(int, int, SpecialDay)>[
    (
      2,
      21,
      SpecialDay(
        id: 'ekushey',
        title: 'শহিদ দিবস ও আন্তর্জাতিক মাতৃভাষা দিবস',
        emoji: '🌺',
        category: DayCategory.bangla,
        importance: 2,
        why: 'মাতৃভাষা বাংলার জন্য জীবন দেওয়া ভাষাশহিদদের স্মরণের দিন।',
        history:
            '১৯৫২ সালের ২১ ফেব্রুয়ারি ঢাকায় রাষ্ট্রভাষা বাংলার দাবিতে মিছিলে গুলি চালানো হয়; সালাম, বরকত, রফিক, জব্বারসহ অনেকে শহিদ হন। ১৯৯৯ সালে ইউনেস্কো দিনটিকে আন্তর্জাতিক মাতৃভাষা দিবস ঘোষণা করে।',
        amal: [
          'শহিদদের জন্য দুআ করা',
          'বাংলা ভাষায় পড়া ও লেখার চর্চা',
          'ভাষা আন্দোলনের ইতিহাস জানা',
        ],
        source: 'ইউনেস্কো ঘোষণা ১৯৯৯; বাংলাদেশের ইতিহাস',
      ),
    ),
    (
      3,
      26,
      SpecialDay(
        id: 'independence',
        title: 'স্বাধীনতা দিবস',
        emoji: '🇧🇩',
        category: DayCategory.bangla,
        importance: 2,
        why: 'বাংলাদেশের স্বাধীনতা ঘোষণার দিন।',
        history:
            '১৯৭১ সালের ২৬ মার্চ স্বাধীনতার ঘোষণা দেওয়া হয়; নয় মাসের মুক্তিযুদ্ধের পর ১৬ ডিসেম্বর বিজয় অর্জিত হয়।',
        amal: [
          'শহিদ মুক্তিযোদ্ধাদের জন্য দুআ করা',
          'মুক্তিযুদ্ধের ইতিহাস পড়া',
          'দেশের জন্য ভালো কাজের নিয়ত করা',
        ],
        source: 'বাংলাদেশের ইতিহাস',
      ),
    ),
    (
      12,
      16,
      SpecialDay(
        id: 'victory',
        title: 'বিজয় দিবস',
        emoji: '🏆',
        category: DayCategory.bangla,
        importance: 2,
        why: '১৯৭১ সালের মুক্তিযুদ্ধে চূড়ান্ত বিজয়ের দিন।',
        history:
            '১৯৭১ সালের ১৬ ডিসেম্বর ঢাকায় পাকিস্তানি বাহিনী আত্মসমর্পণ করে; বাংলাদেশ স্বাধীন রাষ্ট্র হিসেবে প্রতিষ্ঠিত হয়।',
        amal: [
          'শহিদদের জন্য দুআ করা',
          'মুক্তিযুদ্ধের গল্প পরিবারের ছোটদের শোনানো',
          'জাতীয় পতাকার সম্মান রক্ষা করা',
        ],
        source: 'বাংলাদেশের ইতিহাস',
      ),
    ),
  ];

  static const _banglaDefs = <(int, int, SpecialDay)>[
    (
      1,
      1,
      SpecialDay(
        id: 'pohela_boishakh',
        title: 'পহেলা বৈশাখ',
        emoji: '🎨',
        category: DayCategory.bangla,
        importance: 2,
        why: 'বাংলা নববর্ষের প্রথম দিন।',
        history:
            'মোগল আমলে খাজনা আদায়ের সুবিধার জন্য বাংলা সনের প্রচলন হয় বলে ধারণা করা হয়। বাংলাদেশে সংশোধিত পঞ্জিকা অনুযায়ী ১৪ এপ্রিল পহেলা বৈশাখ পালিত হয়।',
        amal: [
          'পরিবার ও আত্মীয়দের শুভেচ্ছা জানানো',
          'নতুন বছরের পরিকল্পনা করা',
          'হালখাতা/হিসাব মেলানো',
        ],
        source: 'বাংলা একাডেমি সংশোধিত পঞ্জিকা',
      ),
    ),
    (
      11,
      1,
      SpecialDay(
        id: 'pohela_falgun',
        title: 'পহেলা ফাল্গুন',
        emoji: '🌼',
        category: DayCategory.bangla,
        importance: 1,
        why: 'বসন্তের প্রথম দিন; বাংলাদেশে ১৪ ফেব্রুয়ারি পালিত হয়।',
        history:
            'সংশোধিত বাংলা পঞ্জিকা অনুযায়ী ফাল্গুন মাস শুরু হয় ১৪ ফেব্রুয়ারি; বসন্ত বরণ উৎসব হিসেবে পালিত হয়।',
        amal: ['প্রকৃতির সৌন্দর্য উপভোগ করা', 'পরিবারের সঙ্গে সময় কাটানো'],
        source: 'বাংলা একাডেমি সংশোধিত পঞ্জিকা',
      ),
    ),
    (
      8,
      1,
      SpecialDay(
        id: 'nabanna',
        title: 'নবান্ন',
        emoji: '🌾',
        category: DayCategory.bangla,
        importance: 1,
        why: 'নতুন আমন ধান ঘরে তোলার উৎসব, অগ্রহায়ণের প্রথম দিনে পালিত হয়।',
        history:
            'কৃষিনির্ভর বাংলায় নতুন ফসল উঠলে নবান্ন উৎসব পালনের ঐতিহ্য বহু পুরোনো; পিঠা-পায়েস ও নতুন চালের ভাত খাওয়া হয়।',
        amal: [
          'ফসলের জন্য আল্লাহর শুকরিয়া আদায়',
          'প্রতিবেশী ও গরিবদের সঙ্গে খাবার ভাগ করা',
        ],
        source: 'বাংলার লোকঐতিহ্য',
      ),
    ),
  ];

  static SpecialDay _qadr(int ramadanDay) => SpecialDay(
    id: 'qadr_$ramadanDay',
    title: 'শবে কদর খোঁজার রাত (${bn(ramadanDay)} রমজান)',
    emoji: '🌌',
    category: DayCategory.islamic,
    importance: ramadanDay == 27 ? 3 : 2,
    moonDependent: true,
    why:
        'রমজানের শেষ দশকের বিজোড় রাতগুলোতে লাইলাতুল কদর খুঁজতে বলা হয়েছে; এই রাত হাজার মাসের চেয়ে উত্তম। রাতটি আগের সন্ধ্যা থেকে শুরু।',
    history:
        'এই রাতে কুরআন নাজিল শুরু হয়। রাসূলুল্লাহ (সা.) শেষ দশকে ইতিকাফ করতেন ও পরিবারকে জাগিয়ে দিতেন।',
    amal: [
      'রাতে নফল নামাজ পড়া',
      'কদরের দুআ বেশি পড়া',
      'কুরআন তিলাওয়াত ও ইস্তিগফার',
      'দান-সদকা করা',
    ],
    duaArabic:
        'اللَّهُمَّ إِنَّكَ عَفُوٌّ تُحِبُّ الْعَفْوَ فَاعْفُ عَنِّي',
    duaMeaning:
        'হে আল্লাহ, আপনি ক্ষমাশীল, ক্ষমা ভালোবাসেন; সুতরাং আমাকে ক্ষমা করুন।',
    source: 'কুরআন ৯৭:১–৫; বুখারি ২০১৭; তিরমিজি ৩৫১৩',
  );

  static const _beez = SpecialDay(
    id: 'ayyam_beez',
    title: 'আইয়ামে বীজের রোজা',
    emoji: '🌕',
    category: DayCategory.islamic,
    importance: 1,
    fasting: true,
    moonDependent: true,
    why:
        'প্রতি হিজরি মাসের ১৩, ১৪ ও ১৫ তারিখের রোজা; এই তিন দিনের রোজা সারা বছর রোজার সমান সওয়াবের আশা করা হয়।',
    history: 'রাসূলুল্লাহ (সা.) সাহাবিদের এই দিনগুলোতে রোজা রাখতে উৎসাহ দিতেন।',
    amal: ['১৩, ১৪, ১৫ তারিখ রোজা রাখা', 'দুআ ও যিকির করা'],
    source: 'তিরমিজি ৭৬১; আবু দাউদ ২৪৪৯',
  );

  /// [from] থেকে [days] দিনের মধ্যে সব occurrence, তারিখ অনুযায়ী।
  static List<SpecialDayOccurrence> occurrences({
    required DateTime from,
    required int days,
  }) {
    final start = DateTime(from.year, from.month, from.day);
    final end = start.add(Duration(days: days));
    final out = <SpecialDayOccurrence>[];

    bool inRange(DateTime d) => !d.isBefore(start) && d.isBefore(end);

    // হিজরি নির্দিষ্ট দিন: পরিসরের হিজরি বছরগুলো ঘুরে দেখো।
    final hStart = PrayerDayService.hijriOf(start).year - 1;
    final hEnd = PrayerDayService.hijriOf(end).year + 1;
    for (var y = hStart; y <= hEnd; y++) {
      for (final (m, d, def) in _hijriDefs) {
        var date = PrayerDayService.gregorianOfHijri(y, m, d);
        // রমজান ও ঈদুল ফিতর চাঁদ-সমন্বিত তারিখে (Ramadan mode-এর
        // ±১ দিন ঠিক করা সব জায়গায় একইভাবে প্রয়োগ হয়)।
        if (m == 9 || (m == 10 && d == 1)) {
          date = date.add(Duration(days: PrayerDayService.moonOffset(y)));
        }
        if (inRange(date)) out.add(SpecialDayOccurrence(def, date));
      }
      for (final rd in [21, 23, 25, 27, 29]) {
        final date = PrayerDayService.gregorianOfHijri(y, 9, rd)
            .add(Duration(days: PrayerDayService.moonOffset(y)));
        if (inRange(date)) out.add(SpecialDayOccurrence(_qadr(rd), date));
      }
      // আইয়ামে বীজ: প্রতি মাসের ১৩ তারিখ (তিন দিনের শুরু)।
      for (var m = 1; m <= 12; m++) {
        final date = PrayerDayService.gregorianOfHijri(y, m, 13);
        if (inRange(date)) out.add(SpecialDayOccurrence(_beez, date));
      }
    }
    for (var y = start.year - 1; y <= end.year + 1; y++) {
      for (final (m, d, def) in _gregDefs) {
        final date = DateTime(y, m, d);
        if (inRange(date)) out.add(SpecialDayOccurrence(def, date));
      }
      for (final (m, d, def) in _banglaDefs) {
        final date = gregorianOfBangla(y - 593, m, d);
        if (inRange(date)) out.add(SpecialDayOccurrence(def, date));
      }
    }
    out.sort((a, b) {
      final c = a.date.compareTo(b.date);
      return c != 0 ? c : b.day.importance.compareTo(a.day.importance);
    });
    return out;
  }

  static List<SpecialDayOccurrence> onDate(DateTime date) {
    final d = DateTime(date.year, date.month, date.day);
    return occurrences(from: d, days: 1);
  }

  /// আজসহ সামনের বিশেষ দিন (আইয়ামে বীজ বাদে মূল তালিকা আগে)।
  static List<SpecialDayOccurrence> upcoming({DateTime? now, int count = 8}) {
    final all = occurrences(from: now ?? DateTime.now(), days: 400);
    return all.take(count).toList();
  }

  static String countdownLabel(SpecialDayOccurrence occ, {DateTime? now}) {
    final d = occ.daysFrom(now ?? DateTime.now());
    if (d <= 0) return 'আজ';
    if (d == 1) return 'আগামীকাল';
    return 'আর ${bn(d)} দিন';
  }

  // ─── সংরক্ষণ: আমল tick + notification পছন্দ (deen_meta) ─────────────
  static Box<dynamic> get _box => Hive.box('deen_meta');
  static const _key = 'special_days';

  static Map<String, dynamic> _load() {
    final raw = _box.get(_key);
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return {};
  }

  static bool get notifEnabled => _load()['notif'] != false;

  static Future<void> setNotifEnabled(bool v) async {
    final data = _load();
    data['notif'] = v;
    await _box.put(_key, data);
  }

  static String _tickKey(SpecialDayOccurrence occ) =>
      '${occ.day.id}|${occ.date.year}-${occ.date.month}-${occ.date.day}';

  static Set<int> ticksFor(SpecialDayOccurrence occ) {
    final ticks = _load()['ticks'];
    if (ticks is Map) {
      final list = ticks[_tickKey(occ)];
      if (list is List) return {for (final i in list) (i as num).toInt()};
    }
    return {};
  }

  static Future<void> toggleTick(SpecialDayOccurrence occ, int index) async {
    final data = _load();
    final ticks = data['ticks'] is Map
        ? Map<String, dynamic>.from(data['ticks'] as Map)
        : <String, dynamic>{};
    final current = ticksFor(occ);
    if (!current.remove(index)) current.add(index);
    ticks[_tickKey(occ)] = current.toList()..sort();
    data['ticks'] = ticks;
    await _box.put(_key, data);
  }
}
