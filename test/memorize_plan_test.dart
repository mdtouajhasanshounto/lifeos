import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/memorize_screen.dart';
import 'package:lifeos/services/deen_seed.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/memorize_plan.dart';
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

MemItem _surah(String id, String label, int words) => MemItem(
      key: 'surah:$id',
      label: label,
      arabic: List.filled(words, 'قُلْ').join(' '),
      bangla: 'অর্থ',
      source: 'কুরআন',
      isSurah: true,
    );

void _seedContent() {
  final box = Hive.box('content_data');
  box.put(
      'dua.json',
      jsonEncode({
        'sections': ['ঘুম'],
        'duas': [
          {
            'id': 'sleep-1',
            'section': 'ঘুমানোর আগের দুআ',
            'arabic': 'بِاسْمِكَ اللَّهُمَّ أَمُوتُ وَأَحْيَا',
            'transliteration': 'বিসমিকাল্লাহুম্মা আমূতু ওয়া আহইয়া',
            'bangla': 'হে আল্লাহ, তোমার নামেই আমি মরি ও বাঁচি।',
            'source': 'বুখারি',
          }
        ],
      }));
  box.put(
      'quran/surahs_index.json',
      jsonEncode({
        'surahs': [
          {'id': 'al-ikhlas', 'index': 112, 'name': 'ইখলাস'},
          {'id': 'al-falaq', 'index': 113, 'name': 'ফালাক'},
        ]
      }));
  Map<String, dynamic> surahJson(String name, List<List<String>> ayahs) => {
        'name': name,
        'arabicName': name,
        'ayahCount': ayahs.length,
        'arabic': ayahs.map((a) => a[0]).join(' '),
        'bangla': ayahs.map((a) => a[2]).join(' '),
        'transliteration': ayahs.map((a) => a[1]).join(' '),
        'ayahs': [
          for (var i = 0; i < ayahs.length; i++)
            {'n': i + 1, 'ar': ayahs[i][0], 'tl': ayahs[i][1], 'bn': ayahs[i][2]}
        ],
      };
  box.put(
      'quran/112_al-ikhlas.json',
      jsonEncode(surahJson('ইখলাস', [
        ['قُلْ هُوَ اللَّهُ أَحَدٌ', 'কুল হুওয়াল্লাহু আহাদ', 'বলুন, তিনি আল্লাহ, এক।'],
        ['اللَّهُ الصَّمَدُ', 'আল্লাহুস সামাদ', 'আল্লাহ অমুখাপেক্ষী।'],
        ['لَمْ يَلِدْ وَلَمْ يُولَدْ', 'লাম ইয়ালিদ ওয়া লাম ইউলাদ', 'তিনি কাউকে জন্ম দেননি, জন্ম নেননি।'],
        ['وَلَمْ يَكُن لَّهُ كُفُوًا أَحَدٌ', 'ওয়া লাম ইয়াকুল্লাহু কুফুওয়ান আহাদ', 'তাঁর সমকক্ষ কেউ নেই।'],
      ])));
  box.put(
      'quran/113_al-falaq.json',
      jsonEncode(surahJson('ফালাক', [
        ['قُلْ أَعُوذُ بِرَبِّ الْفَلَقِ', 'কুল আউযু বিরাব্বিল ফালাক', 'বলুন, আমি আশ্রয় চাই ঊষার রবের কাছে।'],
        ['مِن شَرِّ مَا خَلَقَ', 'মিন শাররি মা খালাক', 'তিনি যা সৃষ্টি করেছেন তার অনিষ্ট থেকে।'],
        ['وَمِن شَرِّ غَاسِقٍ إِذَا وَقَبَ', 'ওয়া মিন শাররি গাসিকিন ইযা ওয়াকাব', 'অন্ধকার রাতের অনিষ্ট থেকে, যখন তা ছেয়ে যায়।'],
        ['وَمِن شَرِّ النَّفَّاثَاتِ فِي الْعُقَدِ', 'ওয়া মিন শাররিন নাফফাসাতি ফিল উকাদ', 'গিরায় ফুঁকদানকারিণীদের অনিষ্ট থেকে।'],
        ['وَمِن شَرِّ حَاسِدٍ إِذَا حَسَدَ', 'ওয়া মিন শাররি হাসিদিন ইযা হাসাদ', 'হিংসুকের অনিষ্ট থেকে, যখন সে হিংসা করে।'],
      ])));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('memorize_plan');
    Hive.init(dir.path);
    for (final box in [
      'content_data',
      'content_meta',
      'settings',
      'deen_settings',
      'deen_meta',
      'memorization',
    ]) {
      if (!Hive.isBoxOpen(box)) await Hive.openBox(box);
    }
    _seedContent();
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
    await Hive.box('memorization').clear();
  });

  test('আজকের তালিকা: due আগে ভুলের খাতা, শেষে নতুন প্রস্তাব', () {
    final pool = [
      _surah('al-ikhlas', 'সূরা ইখলাস', 15),
      _surah('al-falaq', 'সূরা ফালাক', 23),
      _surah('an-nas', 'সূরা নাস', 20),
    ];
    final now = DateTime.now();
    Hive.box('memorization').put(
        'surah:al-ikhlas',
        MemorizationEntry(
                level: 2,
                nextReview: now.subtract(const Duration(days: 2)),
                streak: 1,
                wrong: 0)
            .toMap());
    Hive.box('memorization').put(
        'surah:al-falaq',
        MemorizationEntry(
                level: 3,
                nextReview: now.subtract(const Duration(days: 1)),
                streak: 0,
                wrong: 2)
            .toMap());
    MemorizePlan.recordMistake('surah:al-falaq', label: 'সূরা ফালাক');

    expect(MemorizePlan.dueKeys(now: now),
        ['surah:al-falaq', 'surah:al-ikhlas']);
    expect(MemorizePlan.newSuggestion(pool)?.key, 'surah:an-nas');
    expect(MemorizePlan.todayQueue(pool, now: now),
        ['surah:al-falaq', 'surah:al-ikhlas', 'surah:an-nas']);
    expect(MemorizePlan.estimateMinutes(2, hasNew: true), 9);
  });

  test('আয়াত ধাপ অগ্রগতি: চলতি আয়াত এগোয়, সব শেষে null', () {
    const key = 'surah:al-falaq';
    const numbers = [1, 2, 3, 4, 5];
    expect(MemorizePlan.currentAyah(key, numbers), 1);
    MemorizePlan.markAyahDone(key, 1);
    MemorizePlan.markAyahDone(key, 2);
    expect(MemorizePlan.doneAyahs(key), {1, 2});
    expect(MemorizePlan.currentAyah(key, numbers), 3);
    expect(MemorizePlan.isSurahAyahComplete(key, 5), isFalse);
    for (final n in [3, 4, 5]) {
      MemorizePlan.markAyahDone(key, n);
    }
    expect(MemorizePlan.currentAyah(key, numbers), isNull);
    expect(MemorizePlan.isSurahAyahComplete(key, 5), isTrue);
  });

  test('ভুলের খাতা: জমে, ঠিক হলে কমে, পুরোনো wrong-ও আসে', () {
    MemorizePlan.recordMistake('dua:sleep-1', label: 'ঘুমের দুআ');
    MemorizePlan.recordMistake('dua:sleep-1', label: 'ঘুমের দুআ');
    Hive.box('memorization').put(
        'surah:an-nas',
        MemorizationEntry(
                level: 1,
                nextReview: DateTime.now(),
                streak: 0,
                wrong: 3)
            .toMap());
    expect(MemorizePlan.mistakeCounts()['dua:sleep-1'], 2);
    expect(MemorizePlan.mistakeCounts()['surah:an-nas'], 3);
    expect(MemorizePlan.mistakeList().first.key, 'surah:an-nas');
    MemorizePlan.recordSuccess('dua:sleep-1');
    expect(MemorizePlan.mistakeCounts()['dua:sleep-1'], 1);
    MemorizePlan.recordSuccess('dua:sleep-1');
    expect(MemorizePlan.mistakeCounts().containsKey('dua:sleep-1'), isFalse);
  });

  test('লক্ষ্য হিসাব: শেষ সূরা, বাকি দিন, ratio', () {
    final pool = [
      _surah('al-ikhlas', 'সূরা ইখলাস', 15),
      _surah('al-falaq', 'সূরা ফালাক', 23),
    ];
    expect(MemorizePlan.goalProgress(pool), isNull);
    MemorizePlan.setGoal(count: 10, days: 30);
    DeenStore.memorizationStart('surah:al-ikhlas');
    DeenStore.memorizationComplete('surah:al-ikhlas');
    final p = MemorizePlan.goalProgress(pool)!;
    expect(p.done, 1);
    expect(p.target, 10);
    expect(p.daysLeft, 30);
    expect(p.ratio, closeTo(0.1, 0.001));
    MemorizePlan.clearGoal();
    expect(MemorizePlan.goal(), isNull);
  });

  testWidgets('preview: আজকের মুখস্থ ও আয়াত ধরে মুখস্থ', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    DeenStore.memorizationStart('surah:al-falaq');
    MemorizePlan.markAyahDone('surah:al-falaq', 1);
    MemorizePlan.recordMistake('surah:al-falaq',
        label: 'সূরা ফালাক · আয়াত ২');
    MemorizePlan.setGoal(count: 10, days: 30);
    // due করে দাও
    Hive.box('memorization').put(
        'surah:al-falaq',
        MemorizationEntry(
                level: 2,
                nextReview: DateTime.now().subtract(const Duration(hours: 1)),
                streak: 2,
                wrong: 1,
                lastReview:
                    DateTime.now().subtract(const Duration(days: 1)))
            .toMap());

    await tester.pumpWidget(_app(const MemorizeScreen()));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('আজকের মুখস্থ'), findsOneWidget);
    expect(find.text('শুরু করুন'), findsOneWidget);
    await expectLater(find.byType(MemorizeScreen),
        matchesGoldenFile('goldens/memorize_main.png'));

    await tester.pumpWidget(_app(const MemorizePracticeScreen(
        itemKey: 'surah:al-falaq', sessionLabel: 'আজকের মুখস্থ · ১/২')));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('জোড়া লাগানো'), findsOneWidget);
    expect(find.text('✓ মনে ছিল'), findsOneWidget);
    await expectLater(find.byType(MemorizePracticeScreen),
        matchesGoldenFile('goldens/memorize_ayah.png'));
  });
}
