import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/adhkar_screen.dart';
import 'package:lifeos/services/adhkar_progress.dart';
import 'package:lifeos/services/deen_seed.dart';
import 'package:lifeos/services/hisnul_muslim_adhkar.dart';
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

Widget _app(Widget home) {
  final colors = const DesignSettings(pack: DesignPack.notebook)
      .effectiveColors(AppColors.themes[0]);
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

const _items = <AdhkarItem>[
  AdhkarItem(
    id: 'm1',
    time: 'morning',
    arabic: 'اللَّهُ لَا إِلَهَ إِلَّا هُوَ الْحَيُّ الْقَيُّومُ',
    bangla: 'আয়াতুল কুরসি — আল্লাহ ছাড়া কোনো উপাস্য নেই।',
    repeat: 1,
    source: 'কুরআন: আল-বাকারা ২:২৫৫',
  ),
  AdhkarItem(
    id: 'm2',
    time: 'morning',
    arabic: 'قُلْ هُوَ اللَّهُ أَحَدٌ',
    bangla: 'সূরা ইখলাস, ফালাক ও নাস — প্রতিটি তিনবার।',
    repeat: 3,
    source: 'আবু দাউদ ৫০৮২',
  ),
  AdhkarItem(
    id: 'e1',
    time: 'evening',
    arabic: 'اللَّهُمَّ أَنْتَ رَبِّي لَا إِلَهَ إِلَّا أَنْتَ',
    bangla: 'সাইয়্যিদুল ইস্তিগফার — হে আল্লাহ! আপনিই আমার রব।',
    repeat: 1,
    source: 'সহিহ বুখারি ৬৩০৬',
  ),
  AdhkarItem(
    id: 'b1',
    time: 'both',
    arabic: 'سُبْحَانَ اللَّهِ وَبِحَمْدِهِ',
    bangla: 'সুবহানাল্লাহি ওয়া বিহামদিহি — একশত বার।',
    repeat: 100,
    source: 'সহিহ মুসলিম ২৬৯২',
  ),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('adhkar');
    Hive.init(dir.path);
    for (final box in [
      'settings',
      'deen_settings',
      'salah_log',
      'amal_log',
      'deen_meta',
      'memorization',
    ]) {
      if (!Hive.isBoxOpen(box)) await Hive.openBox(box);
    }
    await _loadFont('HindSiliguri', [
      'assets/fonts/HindSiliguri-Regular.ttf',
      'assets/fonts/HindSiliguri-Bold.ttf',
    ]);
    await _loadFont('Amiri', [
      'assets/fonts/Amiri-Regular.ttf',
      'assets/fonts/Amiri-Bold.ttf',
    ]);
  });

  setUp(() async {
    await Hive.box('amal_log').clear();
    await Hive.box('deen_settings').clear();
    await Hive.box('salah_log').clear();
    await Hive.box('deen_meta').clear();
    await Hive.box('memorization').clear();
  });

  test('সময় অনুযায়ী বেলা বাছাই: ফজরের পর সকাল, আসরের পর সন্ধ্যা', () {
    final fajr = DateTime(2026, 12, 19, 5, 18);
    final asr = DateTime(2026, 12, 19, 15, 0);
    AdhkarPeriod at(int h, int m) => AdhkarProgress.periodFor(
      DateTime(2026, 12, 19, h, m),
      fajr: fajr,
      asr: asr,
    );
    expect(at(4, 0), AdhkarPeriod.evening); // ফজরের আগে রাত
    expect(at(5, 18), AdhkarPeriod.morning);
    expect(at(9, 0), AdhkarPeriod.morning);
    expect(at(14, 59), AdhkarPeriod.morning);
    expect(at(15, 0), AdhkarPeriod.evening);
    expect(at(20, 0), AdhkarPeriod.evening);
  });

  test('নাম অর্থের প্রথম অংশ থেকে', () {
    expect(AdhkarProgress.titleOf(_items[0]), 'আয়াতুল কুরসি');
    expect(AdhkarProgress.titleOf(_items[2]), 'সাইয়্যিদুল ইস্তিগফার');
  });

  test('গণনা save, বেলা অনুযায়ী আলাদা, পুরোনো tick মিলে থাকে', () {
    final subhan = _items[3];
    // সকালে ৪০ বার — সন্ধ্যার গণনায় প্রভাব নেই।
    AdhkarProgress.setCount(AdhkarPeriod.morning, subhan, 40, _items);
    expect(AdhkarProgress.countFor(AdhkarPeriod.morning, subhan), 40);
    expect(AdhkarProgress.countFor(AdhkarPeriod.evening, subhan), 0);
    expect(AdhkarProgress.isDone(AdhkarPeriod.morning, subhan), isFalse);

    // শেষ হলে পুরোনো adhkar_done-এও id ওঠে।
    AdhkarProgress.setCount(AdhkarPeriod.morning, subhan, 100, _items);
    final day = Hive.box('amal_log').values.first as Map;
    expect((day['adhkar_done'] as List), contains('b1'));
    expect(AdhkarProgress.isDone(AdhkarPeriod.evening, subhan), isFalse);

    // tick বদলালে শূন্য হয় ও পুরোনো তালিকা থেকে নামে।
    AdhkarProgress.toggle(AdhkarPeriod.morning, subhan, _items);
    expect(AdhkarProgress.countFor(AdhkarPeriod.morning, subhan), 0);
    final day2 = Hive.box('amal_log').values.first as Map;
    expect((day2['adhkar_done'] as List), isNot(contains('b1')));

    // পুরোনো data: শুধু adhkar_done থাকলে পুরো ধরা হয়।
    final key = Hive.box('amal_log').keys.first;
    Hive.box('amal_log').put(key, {
      'adhkar_done': ['m1'],
    });
    expect(AdhkarProgress.isDone(AdhkarPeriod.morning, _items[0]), isTrue);
    expect(AdhkarProgress.countFor(AdhkarPeriod.morning, _items[0]), 1);
  });

  test('টানা দুটো বেলাই শেষ দিনের হিসাব', () {
    final today = DateTime.now();
    void finishDay(DateTime date) {
      for (final p in AdhkarPeriod.values) {
        for (final a in _items.where(p.includes)) {
          AdhkarProgress.setCount(p, a, a.repeat, _items, date: date);
        }
      }
    }

    finishDay(today.subtract(const Duration(days: 1)));
    finishDay(today.subtract(const Duration(days: 2)));
    // আজ এখনো শেষ নয় — গতকাল থেকে গুনে ২।
    expect(AdhkarProgress.streakDays(today: today), 2);
    finishDay(today);
    expect(AdhkarProgress.streakDays(today: today), 3);
    expect(AdhkarProgress.periodComplete(AdhkarPeriod.morning, _items), isTrue);
    expect(
      AdhkarProgress.doneCount(AdhkarPeriod.evening, _items),
      AdhkarProgress.totalCount(AdhkarPeriod.evening, _items),
    );
  });

  test('মাঝপথের অবস্থান ও মনে করানো পছন্দ save হয়', () {
    AdhkarProgress.savePos(AdhkarPeriod.morning, 2);
    expect(AdhkarProgress.posFor(AdhkarPeriod.morning), 2);
    expect(AdhkarProgress.posFor(AdhkarPeriod.evening), 0);
    expect(AdhkarProgress.reminderEnabled, isTrue);
    AdhkarProgress.saveReminderEnabled(false);
    expect(AdhkarProgress.reminderEnabled, isFalse);
  });

  test('হিসনুল মুসলিম পুরো তালিকা: সংখ্যা, ভাগ, সব field পূর্ণ', () {
    final morning = kHisnulMuslimAdhkar.where((a) => a.isMorning).toList();
    final evening = kHisnulMuslimAdhkar.where((a) => a.isEvening).toList();
    expect(morning.length, 23);
    expect(evening.length, 21);
    // পুরোনো adhkar.json-এর id গুলো আছে — আগের tick data ভাঙবে না।
    final ids = kHisnulMuslimAdhkar.map((a) => a.id).toSet();
    expect(ids.length, kHisnulMuslimAdhkar.length);
    for (final old in [
      'adkhar_morning_quran_2_255',
      'adkhar_morning_3surah',
      'adkhar_morning_asbahna',
      'adkhar_morning_bika',
      'adkhar_evening_sayyid',
      'adkhar_evening_amsayna',
      'adkhar_both_subhan100',
    ]) {
      expect(ids, contains(old), reason: old);
    }
    for (final a in kHisnulMuslimAdhkar) {
      expect(a.title.trim(), isNotEmpty, reason: a.id);
      expect(a.arabic.trim(), isNotEmpty, reason: a.id);
      expect(a.arabic, isNot(contains('...')), reason: a.id);
      expect(a.transliteration.trim(), isNotEmpty, reason: a.id);
      expect(a.bangla.trim(), isNotEmpty, reason: a.id);
      expect(a.source.trim(), isNotEmpty, reason: a.id);
      expect(a.repeat, greaterThan(0), reason: a.id);
      expect(['morning', 'evening', 'both'], contains(a.time), reason: a.id);
    }
    // বেলা-নির্দিষ্ট: আউযু বিকালিমাত শুধু সন্ধ্যায়, ইলমান নাফিআ শুধু সকালে।
    expect(evening.map((a) => a.id), contains('hisn_evening_audhu_kalimaat'));
    expect(
      morning.map((a) => a.id),
      isNot(contains('hisn_evening_audhu_kalimaat')),
    );
    expect(morning.map((a) => a.id), contains('hisn_morning_ilman'));
    expect(evening.map((a) => a.id), isNot(contains('hisn_morning_ilman')));
    // সংখ্যা যাচাই: রাদিতু ৩, হাসবিয়াল্লাহ ৭, দরূদ ১০, সুবহানাল্লাহ ১০০।
    int rep(String id) =>
        kHisnulMuslimAdhkar.firstWhere((a) => a.id == id).repeat;
    expect(rep('hisn_both_raditu'), 3);
    expect(rep('hisn_both_hasbiyallah'), 7);
    expect(rep('hisn_both_salawat'), 10);
    expect(rep('adkhar_both_subhan100'), 100);
  });

  testWidgets('preview: হিসনুল মুসলিম তালিকা ও পড়ার mode-এ উচ্চারণ/ফজিলত', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _app(
        const AdhkarScreen(
          itemsOverride: kHisnulMuslimAdhkar,
          periodOverride: AdhkarPeriod.morning,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('০/২৩'), findsWidgets);
    await expectLater(
      find.byType(AdhkarScreen),
      matchesGoldenFile('goldens/hisnul_main.png'),
    );

    final morning = kHisnulMuslimAdhkar.where((a) => a.isMorning).toList();
    final raditu = morning.indexWhere((a) => a.id == 'hisn_both_raditu');
    await tester.pumpWidget(
      _app(
        AdhkarReaderScreen(
          period: AdhkarPeriod.morning,
          items: morning,
          startAt: raditu,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('রাদিতু বিল্লাহি রাব্বা'), findsWidgets);
    expect(find.textContaining('ফজিলত:'), findsOneWidget);
    await expectLater(
      find.byType(AdhkarReaderScreen),
      matchesGoldenFile('goldens/hisnul_read.png'),
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('preview: মূল পর্দা ও পড়ার mode, কার্ডে চাপে গণনা', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    AdhkarProgress.setCount(AdhkarPeriod.morning, _items[0], 1, _items);
    AdhkarProgress.setCount(AdhkarPeriod.morning, _items[1], 3, _items);

    await tester.pumpWidget(
      _app(
        const AdhkarScreen(
          itemsOverride: _items,
          periodOverride: AdhkarPeriod.morning,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('আজকের অগ্রগতি'), findsOneWidget);
    expect(find.textContaining('পড়া চালিয়ে যান'), findsOneWidget);
    await expectLater(
      find.byType(AdhkarScreen),
      matchesGoldenFile('goldens/adhkar_main.png'),
    );

    // পড়ার mode: তৃতীয়টা (সুবহানাল্লাহ ১০০ বার) থেকে, চাপে গণনা বাড়ে।
    await tester.pumpWidget(
      _app(
        const AdhkarReaderScreen(
          period: AdhkarPeriod.morning,
          items: _items,
          startAt: 2,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('০/১০০'), findsOneWidget);
    await tester.tap(find.text('সুবহানাল্লাহি ওয়া বিহামদিহি'));
    await tester.pump();
    expect(find.text('১/১০০'), findsOneWidget);
    expect(AdhkarProgress.countFor(AdhkarPeriod.morning, _items[3]), 1);
    await expectLater(
      find.byType(AdhkarReaderScreen),
      matchesGoldenFile('goldens/adhkar_read.png'),
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
