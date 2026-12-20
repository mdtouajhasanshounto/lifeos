import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/services/deen_seed.dart';
import 'package:lifeos/services/quran_studio_service.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/quran_cards.dart';

SurahItem _surah(int index, int ayahs, {String name = 'পরীক্ষা'}) {
  return SurahItem(
    id: 's$index',
    index: index,
    name: name,
    arabicName: 'الكهف',
    nameMeaning: 'গুহা',
    revelation: 'মাক্কি',
    ayahCount: ayahs,
    tags: const [],
    arabic: '',
    bangla: '',
    transliteration: '',
    ayahs: [
      for (var i = 1; i <= ayahs; i++)
        SurahAyah(
          n: i,
          ar: 'الْحَمْدُ لِلَّهِ',
          bn: i == 2
              ? 'ধৈর্য ধরো, আল্লাহ ধৈর্যশীলদের সঙ্গে আছেন।'
              : 'সকল প্রশংসা আল্লাহর।',
          tl: 'আলহামদু লিল্লাহ',
        ),
    ],
  );
}

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    if (!File(path).existsSync()) continue;
    final bytes = await File(path).readAsBytes();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('quran_test');
    Hive.init(dir.path);
    await Hive.openBox('deen_meta');
    await Hive.openBox('deen_arabic');
    await Hive.openBox('deen_settings');
    await _loadFont('Amiri', ['assets/fonts/Amiri-Regular.ttf']);
    await _loadFont('HindSiliguri', ['assets/fonts/HindSiliguri-Regular.ttf']);
  });

  test('পারা হিসাব', () {
    expect(QuranStudio.juzOf(1, 1), 1);
    expect(QuranStudio.juzOf(2, 141), 1);
    expect(QuranStudio.juzOf(2, 142), 2);
    expect(QuranStudio.juzOf(18, 1), 15);
    expect(QuranStudio.juzOf(18, 75), 16);
    expect(QuranStudio.juzOf(114, 6), 30);
    expect(QuranStudio.juzLabel(_surah(2, 286)), 'পারা ১-৩');
    expect(QuranStudio.surahInJuz(_surah(18, 110), 15), isTrue);
  });

  test('খতম হিসাব ও streak', () {
    final plan = QuranStudio.khatmPlan(
      days: 30,
      alreadyRead: 0,
      start: DateTime(2026, 1, 1),
    );
    expect(plan.perDay, 208);
    expect(plan.endDate, DateTime(2026, 1, 30));
    final half = QuranStudio.khatmPlan(days: 10, alreadyRead: 3118);
    expect(half.perDay, 312);

    final days = {'2026-01-03', '2026-01-02', '2026-01-01', '2025-12-30'};
    expect(
      QuranStudio.streak(today: DateTime(2026, 1, 3), days: days),
      3,
    );
    expect(
      QuranStudio.streak(today: DateTime(2026, 1, 4), days: days),
      3,
    );
    expect(
      QuranStudio.streak(today: DateTime(2026, 1, 6), days: days),
      0,
    );
  });

  test('বিষয় খোঁজা ও global ayah নম্বর', () {
    final surahs = [_surah(1, 7), _surah(2, 286), _surah(18, 110)];
    final found = QuranStudio.searchTopic(surahs, 'ধৈর্য');
    expect(found.length, 3);
    expect(found.first.ayah.n, 2);
    expect(QuranStudio.searchTopic(surahs, 'রিজিক'), isEmpty);
    // ২:২৫৫ = ৭ + ২৫৫ = ২৬২ (আয়াতুল কুরসি, CDN উদাহরণের সঙ্গে মিলে)।
    expect(QuranStudio.globalAyahNumber(surahs, 2, 255), 262);
    expect(
      QuranStudio.ayahAudioUrl(262),
      'https://cdn.islamic.network/quran/audio/128/ar.alafasy/262.mp3',
    );
  });

  test('SRT তৈরি', () {
    final srt = QuranStudio.buildSrt(
      arabic: 'الْحَمْدُ لِلَّهِ',
      meaning: 'সকল প্রশংসা আল্লাহর। তিনি কিতাব নাযিল করেছেন।',
      reference: 'সূরা আল-কাহফ ১৮:১',
    );
    expect(srt, contains('00:00:00,000 -->'));
    expect(srt, contains('সকল প্রশংসা আল্লাহর।'));
    expect(srt, contains('সূরা আল-কাহফ ১৮:১'));
    expect(RegExp(r'^\d+$', multiLine: true).allMatches(srt).length, 4);
  });

  testWidgets('আয়াত ছবি render ও preview golden', (tester) async {
    tester.view.physicalSize = const Size(1260, 560);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final cardKey = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          fontFamily: 'HindSiliguri',
          extensions: [AppColors.obsidian],
        ),
        home: Scaffold(
          backgroundColor: const Color(0xFF0B1026),
          body: RepaintBoundary(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // তালিকার নমুনা
              SizedBox(
                width: 400,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      QuranCard(
                        borderColor: const Color(0xFFFFD782),
                        child: Row(
                          children: [
                            const Icon(Icons.menu_book_rounded, color: Color(0xFFFFD782)),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: const [
                                  Text('চালিয়ে যান — সূরা আল-কাহফ',
                                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                                  Text('আয়াত ৪৫ থেকে',
                                      style: TextStyle(color: Colors.white70, fontSize: 11)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      QuranCard(
                        decor: '🦋',
                        child: Row(
                          children: [
                            const DiamondNumber(number: 18, color: Color(0xFFFFD782)),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: const [
                                  Text('আল-কাহফ',
                                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                                  Text('মাক্কি · ১১০ আয়াত · পারা ১৫-১৬ · জুমুআয় পড়ুন',
                                      style: TextStyle(color: Colors.white70, fontSize: 11)),
                                ],
                              ),
                            ),
                            const Text('الكهف',
                                style: TextStyle(fontFamily: 'Amiri', color: Colors.white, fontSize: 19)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // পড়ার পর্দার আয়াত কার্ড
              SizedBox(
                width: 420,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: QuranCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: const [
                            DiamondNumber(number: 1, color: Color(0xFFFFD782), size: 32),
                            Spacer(),
                            Icon(Icons.bookmark_border_rounded, color: Colors.white70, size: 19),
                            SizedBox(width: 8),
                            Icon(Icons.play_circle_outline_rounded, color: Colors.white70, size: 20),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'الْحَمْدُ لِلَّهِ الَّذِي أَنزَلَ عَلَىٰ عَبْدِهِ الْكِتَابَ',
                          textDirection: TextDirection.rtl,
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontFamily: 'Amiri',
                            color: Colors.white,
                            fontSize: 25,
                            height: 1.95,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.white10,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            'সকল প্রশংসা আল্লাহর, যিনি তাঁর বান্দার প্রতি কিতাব নাযিল করেছেন।',
                            style: TextStyle(color: Colors.white, fontSize: 13, height: 1.65),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // Creator Shorts কার্ড
              SizedBox(
                width: 300,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: RepaintBoundary(
                    key: cardKey,
                    child: const AyahImageCard(
                      arabic: 'الْحَمْدُ لِلَّهِ الَّذِي أَنزَلَ عَلَىٰ عَبْدِهِ الْكِتَابَ',
                      meaning: 'সকল প্রশংসা আল্লাহর, যিনি তাঁর বান্দার প্রতি কিতাব নাযিল করেছেন।',
                      reference: 'সূরা আল-কাহফ ১৮:১',
                      channel: 'SHANTO',
                      bgA: Color(0xFF14532D),
                      bgB: Color(0xFF0A2E22),
                      ratio: 9 / 16,
                    ),
                  ),
                ),
              ),
            ],
          ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    final bytes = await tester.runAsync(
      () => capturePng(cardKey, pixelRatio: 2),
    );
    expect(bytes, isNotNull);
    expect(bytes!.length, greaterThan(1000));

    // Preview PNG সরাসরি লেখা (golden তুলনা নয়, দেখার ছবি)।
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byType(RepaintBoundary).first,
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final out = File(
        '${Platform.environment['HOME']}/workspace/your_files/quran-creator-preview.png',
      );
      await out.parent.create(recursive: true);
      await out.writeAsBytes(data!.buffer.asUint8List());
    });
  });
}
