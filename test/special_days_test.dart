import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/calendar_screen.dart';
import 'package:lifeos/services/prayer_day_service.dart';
import 'package:lifeos/services/special_days.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/theme/theme_pack.dart';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    if (!File(path).existsSync()) continue;
    final bytes = await File(path).readAsBytes();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

Widget _app(Widget home, {bool notebook = true}) {
  final colors = DesignSettings(
    pack: notebook ? DesignPack.notebook : DesignPack.glass,
  ).effectiveColors(AppColors.themes[0]);
  final base = AppTheme.build(colors);
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: base.copyWith(
      textTheme: base.textTheme.apply(fontFamily: 'HindSiliguri'),
    ),
    builder: (context, child) => DefaultTextStyle.merge(
      style: const TextStyle(fontFamily: 'HindSiliguri'),
      child: child!,
    ),
    home: Scaffold(body: home),
  );
}

void main() {
  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('special_days');
    Hive.init(dir.path);
    for (final box in ['settings', 'deen_settings', 'deen_meta']) {
      if (!Hive.isBoxOpen(box)) await Hive.openBox(box);
    }
    await _loadFont('HindSiliguri', [
      'assets/fonts/HindSiliguri-Regular.ttf',
      'assets/fonts/HindSiliguri-Bold.ttf',
    ]);
  });

  test('বাংলা তারিখ: সংশোধিত পঞ্জিকা (১৪ এপ্রিল = ১ বৈশাখ)', () {
    var b = SpecialDays.banglaOf(DateTime(2026, 4, 14));
    expect((b.year, b.month, b.day), (1433, 1, 1));
    b = SpecialDays.banglaOf(DateTime(2026, 4, 13));
    expect((b.year, b.month, b.day), (1432, 12, 30)); // ৩০ চৈত্র
    b = SpecialDays.banglaOf(DateTime(2026, 2, 21));
    expect((b.month, b.day), (11, 8)); // ৮ ফাল্গুন
    b = SpecialDays.banglaOf(DateTime(2026, 12, 16));
    expect((b.month, b.day), (9, 1)); // ১ পৌষ
    b = SpecialDays.banglaOf(DateTime(2026, 2, 14));
    expect((b.month, b.day), (11, 1)); // পহেলা ফাল্গুন
    // অধিবর্ষে ফাল্গুন ৩০ দিন (২০২৮ ফেব্রুয়ারি ২৯ দিন)।
    b = SpecialDays.banglaOf(DateTime(2028, 3, 14));
    expect((b.month, b.day), (11, 30));
    // উল্টো রূপান্তর মিলে যায়।
    for (final d in [
      DateTime(2026, 1, 1),
      DateTime(2026, 12, 19),
      DateTime(2028, 2, 29),
      DateTime(2030, 7, 4),
    ]) {
      final bb = SpecialDays.banglaOf(d);
      expect(SpecialDays.gregorianOfBangla(bb.year, bb.month, bb.day), d);
    }
  });

  test('হিজরি রূপান্তর ঘুরে আসে, মাসের দৈর্ঘ্য ২৯/৩০', () {
    for (final d in [
      DateTime(2026, 2, 18),
      DateTime(2026, 12, 19),
      DateTime(2030, 5, 5),
    ]) {
      final h = PrayerDayService.hijriOf(d);
      expect(PrayerDayService.gregorianOfHijri(h.year, h.month, h.day), d);
    }
    for (var m = 1; m <= 12; m++) {
      expect(SpecialDays.hijriMonthLength(1448, m), anyOf(29, 30));
    }
    final ramadan = SpecialDays.monthDates(CalendarMode.hijri, 1447, 9);
    expect(ramadan.length, anyOf(29, 30));
    expect(PrayerDayService.hijriOf(ramadan.first).day, 1);
  });

  test('বিশেষ দিন: ঈদ/রমজান/জাতীয় দিবস ঠিক তারিখে আসে', () {
    final year = SpecialDays.occurrences(from: DateTime(2026, 1, 1), days: 365);
    final ids = year.map((e) => e.day.id).toSet();
    for (final id in [
      'ramadan_start',
      'eid_fitr',
      'eid_adha',
      'arafah',
      'ashura',
      'shab_e_barat',
      'miraj',
      'mawlid',
      'hijri_new_year',
      'qadr_27',
      'ayyam_beez',
      'ekushey',
      'independence',
      'victory',
      'pohela_boishakh',
      'pohela_falgun',
      'nabanna',
    ]) {
      expect(ids, contains(id), reason: id);
    }
    final ekushey = year.firstWhere((e) => e.day.id == 'ekushey');
    expect(ekushey.date, DateTime(2026, 2, 21));
    final boishakh = year.firstWhere((e) => e.day.id == 'pohela_boishakh');
    expect(boishakh.date, DateTime(2026, 4, 14));
    final eid = year.firstWhere((e) => e.day.id == 'eid_fitr');
    final h = PrayerDayService.hijriOf(eid.date);
    expect((h.month, h.day), (10, 1));
    expect(eid.day.importance, 3);
    expect(eid.day.moonDependent, isTrue);
    // প্রতিটা দিনের তথ্য পূর্ণ, সূত্রসহ।
    for (final e in year) {
      expect(e.day.why, isNotEmpty);
      expect(e.day.history, isNotEmpty);
      expect(e.day.amal, isNotEmpty);
      expect(e.day.source, isNotEmpty);
    }
    // আসন্ন তালিকা তারিখ অনুযায়ী সাজানো।
    final up = SpecialDays.upcoming(now: DateTime(2026, 12, 19), count: 8);
    for (var i = 1; i < up.length; i++) {
      expect(up[i].date.isBefore(up[i - 1].date), isFalse);
    }
  });

  test('আমল tick save হয়', () async {
    final occ = SpecialDays.onDate(DateTime(2026, 2, 21)).first;
    expect(SpecialDays.ticksFor(occ), isEmpty);
    await SpecialDays.toggleTick(occ, 0);
    expect(SpecialDays.ticksFor(occ), {0});
    await SpecialDays.toggleTick(occ, 0);
    expect(SpecialDays.ticksFor(occ), isEmpty);
  });

  testWidgets('preview: হিজরি ক্যালেন্ডার (খাতা pack)', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(CalendarScreen(debugToday: DateTime(2026, 12, 19))),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('আসন্ন বিশেষ দিন'), findsOneWidget);
    await expectLater(
      find.byType(CalendarScreen),
      matchesGoldenFile('goldens/calendar_hijri.png'),
    );
  });

  testWidgets('preview: বাংলা ক্যালেন্ডার (Glass) + ছোট পর্দায় overflow নেই', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        CalendarScreen(
          debugToday: DateTime(2026, 4, 14),
          debugMode: CalendarMode.bangla,
        ),
        notebook: false,
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('বৈশাখ'), findsWidgets);
    await expectLater(
      find.byType(CalendarScreen),
      matchesGoldenFile('goldens/calendar_bangla.png'),
    );

    // ছোট পর্দা (৩২০dp চওড়া): overflow error হলে test fail হবে।
    tester.view.physicalSize = const Size(960, 1920);
    await tester.pumpWidget(
      _app(
        CalendarScreen(
          key: const ValueKey('small'),
          debugToday: DateTime(2026, 12, 19),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.drag(find.byType(ListView), const Offset(0, -900));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  });

  testWidgets('preview: বিশেষ দিনের বিস্তারিত', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final occ = SpecialDays.occurrences(
      from: DateTime(2026, 1, 1),
      days: 365,
    ).firstWhere((e) => e.day.id == 'eid_fitr');
    await tester.pumpWidget(_app(SpecialDayDetailScreen(occurrence: occ)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('কেন গুরুত্বপূর্ণ'), findsOneWidget);
    await expectLater(
      find.byType(SpecialDayDetailScreen),
      matchesGoldenFile('goldens/special_day_detail.png'),
    );
  });
}
