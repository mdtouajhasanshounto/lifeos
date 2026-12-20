/// শিবির রিপোর্ট: ১৪ বিষয়, নামাজ tracker থেকে, ফাইল সিল/import,
/// সই ফাইল, তুলনা/গড় হিসাব, পর্দা overflow ও golden preview।
/// Preview: flutter test --update-goldens test/shibir_report_test.dart
/// তারপর goldens/shibir_report.png → your_files/shibir-report-built-preview.png
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/core/sync/serialization/backup_serializer.dart';
import 'package:lifeos/screens/deen/shibir_report_screen.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/shibir_report.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/theme/theme_pack.dart';

Future<void> _loadFont() async {
  final loader = FontLoader('HindSiliguri');
  for (final path in [
    'assets/fonts/HindSiliguri-Regular.ttf',
    'assets/fonts/HindSiliguri-Bold.ttf',
  ]) {
    final file = File(path);
    if (file.existsSync()) {
      loader.addFont(
        Future.value(ByteData.sublistView(await file.readAsBytes())),
      );
    }
  }
  await loader.load();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('shibir_report');
    Hive.init(dir.path);
    for (final box in ['settings', 'deen_meta', 'salah_log']) {
      await Hive.openBox(box);
    }
    await _loadFont();
  });

  setUp(() async {
    await Hive.box('settings').clear();
    await Hive.box('deen_meta').clear();
    await Hive.box('salah_log').clear();
  });

  test('ফরমে হুবহু ১৪ বিষয়', () {
    expect(ShibirForm.sections.length, 14);
    expect(ShibirForm.sections.map((s) => s.title).toList(), [
      'কুরআন অধ্যয়ন',
      'হাদিস অধ্যয়ন',
      'সাহিত্য অধ্যয়ন',
      'পাঠ্যপুস্তক অধ্যয়ন',
      'ক্লাস',
      'নামাজ',
      'যোগাযোগ',
      'যোগাযোগ',
      'বিতরণ',
      'সাংগঠনিক দায়িত্ব পালন',
      'সাংগঠনিক দায়িত্ব পালন',
      'পত্রিকা পাঠ',
      'শরীরচর্চা',
      'আত্মসমালোচনা',
    ]);
  });

  test('নামাজ tracker থেকে আসে, হাতে বদলালে সেটাই থাকে', () async {
    final date = DateTime(2026, 12, 20);
    DeenStore.setSalah('2026-12-20', 'fajr', SalahMode.jamaat);
    DeenStore.setSalah('2026-12-20', 'dhuhr', SalahMode.jamaat);
    DeenStore.setSalah('2026-12-20', 'asr', SalahMode.alone);
    DeenStore.setSalah('2026-12-20', 'maghrib', SalahMode.qada);
    var day = ShibirStore.day(date);
    expect(day['prayer_jamaat'], 2);
    expect(day['prayer_alone'], 1);
    expect(day['prayer_qada'], 1);

    await ShibirStore.saveDay(date, {
      ...day,
      'prayer_jamaat': 5,
      'quran_ayah': 30,
    }, prayerManual: true);
    day = ShibirStore.day(date);
    expect(day['prayer_jamaat'], 5);
    expect(day['quran_ayah'], 30);
    expect(ShibirStore.dayTouched(date), isTrue);
  });

  test('মাসের হিসাব, পরিকল্পনা ও গড়', () async {
    await ShibirStore.savePlan('2026-12', {
      'quran_ayah': 300,
      'hadith_count': 60,
    });
    await ShibirStore.saveDay(DateTime(2026, 12, 1), {
      'quran_ayah': 30,
      'hadith_count': 10,
      'newspaper': 1,
    }, prayerManual: false);
    await ShibirStore.saveDay(DateTime(2026, 12, 2), {
      'quran_ayah': 30,
      'hadith_count': 20,
    }, prayerManual: false);
    final data = ShibirStore.monthData('2026-12');
    expect(data.daysInMonth, 31);
    expect(data.filledDates.length, 2);
    expect(data.totals['quran_ayah'], 60);
    expect(data.averages['hadith_count'], 15);
    expect(data.planScore, closeTo((0.2 + 0.5) / 2, 0.001));
  });

  test('ফাইল সিল: বদলালে import আটকায়, ঠিক থাকলে অন্যের নামে save', () async {
    // অন্যের ফাইল হাতে বানানো (নিজের id নয়)।
    final payload = <String, Object?>{
      'format': 'lifeos_shibir_report',
      'version': 1,
      'kind': 'month',
      'person': {'id': 'other1', 'name': 'সাথী'},
      'month': '2026-12',
      'days': {
        '2026-12-01': {'quran_ayah': 20, 'prayer_jamaat': 4},
      },
      'plan': {'quran_ayah': 300},
      'exportedAt': '2026-12-20T00:00:00.000Z',
    };
    payload['seal'] = shibirSeal(payload);
    final ok = await ShibirStore.importJson(jsonEncode(payload));
    expect(ok.ok, isTrue);
    expect(ShibirStore.people().single.name, 'সাথী');
    expect(
      ShibirStore.people().single.months['2026-12']!.totals['quran_ayah'],
      20,
    );

    final tampered = jsonDecode(jsonEncode(payload)) as Map<String, dynamic>;
    (tampered['days'] as Map)['2026-12-01'] = {'quran_ayah': 999};
    final bad = await ShibirStore.importJson(jsonEncode(tampered));
    expect(bad.ok, isFalse);
    expect(bad.message, contains('সিল'));
  });

  test('সইয়ের ফাইল import-এ নিজের দিনে দেখা হয়েছে চিহ্ন', () async {
    final payload = <String, Object?>{
      'format': 'lifeos_shibir_report',
      'version': 1,
      'kind': 'review',
      'targetPersonId': ShibirStore.myId,
      'month': '2026-12',
      'reviews': {
        '2026-12-01': {
          'reviewer': 'দায়িত্বশীল',
          'feedback': ['মাশাআল্লাহ, ভালো হয়েছে'],
          'signature': [
            [0.1, 0.5, 0.5, 0.2, 0.9, 0.5],
          ],
          'reviewedAt': '2026-12-21T00:00:00.000Z',
        },
      },
      'exportedAt': '2026-12-21T00:00:00.000Z',
    };
    payload['seal'] = shibirSeal(payload);
    final result = await ShibirStore.importJson(jsonEncode(payload));
    expect(result.ok, isTrue);
    final review = ShibirStore.ownReview(DateTime(2026, 12, 1));
    expect(review?.reviewer, 'দায়িত্বশীল');
    expect(review?.signature.single.length, 6);
  });

  test('sync serializer-এ shibir data যায়', () async {
    await ShibirStore.setEnabled(true);
    await ShibirStore.saveDay(DateTime(2026, 12, 1), {
      'quran_ayah': 10,
    }, prayerManual: false);
    final snapshot = BackupSerializer(deviceTag: 'test')
        .serialize(boxes: ['deen_meta', 'settings']);
    expect(snapshot.ok, isTrue);
    final json = snapshot.toCanonicalJson();
    expect(json, contains('shibir_day_2026-12-01'));
    expect(json, contains('shibir_enabled'));
  });

  testWidgets('পর্দা: ১৪ বিষয়, ট্যাব, 320dp overflow নয়', (tester) async {
    await tester.runAsync(() async {
      await ShibirStore.setEnabled(true);
      await ShibirStore.saveDay(DateTime.now(), {
        'quran_ayah': 30,
        'hadith_count': 10,
        'newspaper': 1,
      }, prayerManual: false);
    });
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    await tester.pump(const Duration(milliseconds: 900));
    expect(find.text('শিবির রিপোর্ট'), findsOneWidget);
    expect(find.text('কুরআন অধ্যয়ন'), findsOneWidget);
    // নিচের বিষয় scroll করে দেখা।
    for (var i = 0; i < 8; i++) {
      await tester.drag(find.byType(ListView).first, const Offset(0, -500));
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(find.text('আত্মসমালোচনা'), findsWidgets);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('মাস'));
    await tester.pump(const Duration(milliseconds: 900));
    expect(find.textContaining('দিন পূরণ'), findsOneWidget);
    await tester.tap(find.text('পরিকল্পনা'));
    await tester.pump(const Duration(milliseconds: 900));
    expect(find.textContaining('পরিকল্পনা'), findsWidgets);
    await tester.tap(find.text('অন্যেরা'));
    await tester.pump(const Duration(milliseconds: 900));
    expect(find.textContaining('import হয়নি'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('golden preview: আজকের ফরম', (tester) async {
    await tester.runAsync(() => ShibirStore.setEnabled(true));
    final now = DateTime.now();
    DeenStore.setSalah(DeenStore.dayKey(now), 'fajr', SalahMode.jamaat);
    DeenStore.setSalah(DeenStore.dayKey(now), 'dhuhr', SalahMode.jamaat);
    DeenStore.setSalah(DeenStore.dayKey(now), 'asr', SalahMode.alone);
    await tester.runAsync(
      () => ShibirStore.saveDay(now, {
        'quran_surah': 2,
        'quran_ayah': 30,
        'hadith_count': 20,
        'lit_islamic': 25,
        'lit_other': 10,
        'textbook_hours': 2.5,
        'class_count': 4,
        'class_present': 4,
        'prayer_jamaat': 4,
        'contact_member': 1,
        'contact_sathi': 2,
      }, prayerManual: true),
    );
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    await tester.pump(const Duration(milliseconds: 900));
    await expectLater(
      find.byType(ShibirReportScreen),
      matchesGoldenFile('goldens/shibir_report.png'),
    );
  });
}

Widget _app() {
  final colors = const DesignSettings(pack: DesignPack.dot)
      .effectiveColors(AppColors.obsidian);
  final base = AppTheme.build(colors);
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: base.copyWith(
      textTheme: base.textTheme.apply(
        fontFamily: 'HindSiliguri',
        fontFamilyFallback: const ['Roboto'],
      ),
    ),
    builder: (context, child) => DefaultTextStyle.merge(
      style: const TextStyle(fontFamily: 'HindSiliguri'),
      child: child!,
    ),
    home: const ShibirReportScreen(),
  );
}
