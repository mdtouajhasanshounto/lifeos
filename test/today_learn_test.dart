import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/learn_screen.dart';
import 'package:lifeos/services/arabic_path.dart';
import 'package:lifeos/services/today_learn.dart';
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
  final colors =
      const DesignSettings(pack: DesignPack.notebook)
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

const _dua = LearnItem(
  kind: LearnKind.dua,
  id: 'dua:test-1',
  title: 'ঘুমানোর আগের দুআ',
  arabic: 'بِاسْمِكَ اللَّهُمَّ أَمُوتُ وَأَحْيَا',
  reading: 'বিসমিকাল্লাহুম্মা আমূতু ওয়া আহইয়া',
  bangla: 'হে আল্লাহ, তোমার নামেই আমি মরি ও বাঁচি।',
  source: 'বুখারি',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('today_learn');
    Hive.init(dir.path);
    for (final box in [
      'deen_arabic',
      'content_data',
      'content_meta',
      'settings',
      'deen_settings',
      'salah_log',
      'amal_log',
      'tasbih_session',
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
    await Hive.box('deen_meta').clear();
    await Hive.box('deen_arabic').clear();
    await Hive.box('memorization').clear();
  });

  test('দৈনিক বাছাই একই দিনে স্থির, পরের দিন বদলায়', () {
    final pool = List.generate(57, (i) => 'item-$i');
    final day = DateTime(2026, 12, 19, 9);
    final sameDayLater = DateTime(2026, 12, 19, 23, 59);
    final nextDay = DateTime(2026, 12, 20, 1);
    expect(TodayLearn.pick(pool, day), TodayLearn.pick(pool, sameDayLater));
    expect(TodayLearn.pick(pool, day), isNot(TodayLearn.pick(pool, nextDay)));
    // salt দিলে kind অনুযায়ী আলাদা বাছাই
    expect(TodayLearn.pick(pool, day, salt: 11),
        isNot(TodayLearn.pick(pool, day)));
    expect(TodayLearn.pick(<String>[], day), isNull);
  });

  test('অগ্রগতি, টানা দিন ও সপ্তাহের হিসাব', () {
    final today = DateTime.now();
    TodayLearn.markDone(_dua, today);
    TodayLearn.markDone(
        const LearnItem(
            kind: LearnKind.ayah,
            id: 'ayah:2:255',
            title: 'বাকারা ২৫৫',
            arabic: 'اللَّهُ لَا إِلَٰهَ إِلَّا هُوَ',
            bangla: 'আল্লাহ, তিনি ছাড়া কোনো উপাস্য নেই।'),
        today);
    TodayLearn.markDone(_dua, today.subtract(const Duration(days: 1)));
    TodayLearn.markDone(_dua, today.subtract(const Duration(days: 2)));

    expect(TodayLearn.doneKinds(today), containsAll(['dua', 'ayah']));
    expect(TodayLearn.isDone(_dua, today), isTrue);
    expect(TodayLearn.streakDays(today: today), 3);

    final week = TodayLearn.weekCounts(today: today);
    expect(week[LearnKind.dua], 3);
    expect(week[LearnKind.ayah], 1);
    expect(week[LearnKind.hadith], 0);
  });

  test('আরবি শব্দ শেষ হলে পথের lesson-ও শেষ (দুই জায়গায় tick)', () {
    const word = LearnItem(
      kind: LearnKind.word,
      id: 'word:kitab',
      title: 'ধাপ ৪ · শব্দ পড়া ১',
      arabic: 'كِتَابٌ',
      reading: 'কিতাবুন',
      bangla: 'বই',
      lessonId: 's4-1',
    );
    expect(TodayLearn.isDone(word, DateTime.now()), isFalse);
    TodayLearn.markDone(word, DateTime.now());
    expect(ArabicPath.doneLessons(), contains('s4-1'));
    expect(TodayLearn.isDone(word, DateTime.now()), isTrue);
  });

  test('quiz ভুল হলে দুর্বল তালিকা + Quick Recall-এ ফেরত', () {
    TodayLearn.markQuizWrong(_dua);
    expect(ArabicPath.weakItems().containsKey(_dua.id), isTrue);
    // দুআ মুখস্থ ব্যবস্থাতেও গেছে, পর্যালোচনার সময় কাছাকাছি (৪ ঘণ্টা পর)
    final entry = Hive.box('memorization').get(_dua.id);
    expect(entry, isNotNull);

    TodayLearn.markQuizRight(_dua);
    expect(ArabicPath.weakItems().containsKey(_dua.id), isFalse);
  });

  testWidgets('preview: মূল পর্দা ও শেখার ধাপ', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    const items = [
      LearnItem(
          kind: LearnKind.ayah,
          id: 'ayah:2:255',
          title: 'সূরা বাকারা · আয়াত ২৫৫',
          arabic: 'اللَّهُ لَا إِلَٰهَ إِلَّا هُوَ',
          bangla: 'আল্লাহ, তিনি ছাড়া কোনো উপাস্য নেই।'),
      _dua,
      LearnItem(
          kind: LearnKind.hadith,
          id: 'hadith:test-1',
          title: 'নিয়তের হাদিস',
          arabic: 'إِنَّمَا الأَعْمَالُ بِالنِّيَّاتِ',
          bangla: 'সব কাজ নিয়তের ওপর নির্ভরশীল।',
          source: 'বুখারি ১'),
      LearnItem(
          kind: LearnKind.word,
          id: 'word:kitab',
          title: 'ধাপ ৪ · শব্দ পড়া ১',
          arabic: 'كِتَابٌ',
          reading: 'কিতাবুন',
          bangla: 'বই',
          lessonId: 's4-1'),
    ];
    TodayLearn.markDone(items[0], DateTime.now());
    TodayLearn.markDone(items[1], DateTime.now());
    await tester.pumpWidget(_app(const LearnScreen(itemsOverride: items)));
    await tester.pump(const Duration(milliseconds: 600));
    await expectLater(find.byType(LearnScreen),
        matchesGoldenFile('goldens/today_learn_main.png'));

    await tester.pumpWidget(_app(const LearnItemScreen(
      items: [_dua],
      startIndex: 0,
    )));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('পড়া হয়েছে'), findsOneWidget);
    await expectLater(find.byType(LearnItemScreen),
        matchesGoldenFile('goldens/today_learn_lesson.png'));
  });
}
