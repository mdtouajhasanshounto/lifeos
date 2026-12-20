import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/surah_reader_screen.dart';
import 'package:lifeos/services/deen_seed.dart';
import 'package:lifeos/services/quran_studio_service.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/theme/theme_pack.dart';

SurahItem _surah(int index, String name, List<SurahAyah> ayahs) => SurahItem(
  id: 's$index',
  index: index,
  name: name,
  arabicName: '',
  nameMeaning: '',
  revelation: 'মক্কি',
  ayahCount: ayahs.length,
  tags: const [],
  arabic: '',
  bangla: '',
  transliteration: '',
  ayahs: ayahs,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final playedUrls = <String>[];
  var cached = 0;

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('quran_reader_plan');
    Hive.init(dir.path);
    for (final box in [
      'settings',
      'deen_settings',
      'deen_meta',
      'deen_arabic',
      'content_meta',
      'content_data',
      'quran_fallback_cache',
    ]) {
      await Hive.openBox(box);
    }
    await Hive.box('settings').put('design_pack', 'dot');
    for (final entry in {
      'HindSiliguri': [
        'assets/fonts/HindSiliguri-Regular.ttf',
        'assets/fonts/HindSiliguri-Bold.ttf',
      ],
      'Amiri': [
        'assets/fonts/Amiri-Regular.ttf',
        'assets/fonts/Amiri-Bold.ttf',
      ],
    }.entries) {
      final loader = FontLoader(entry.key);
      for (final path in entry.value) {
        if (!File(path).existsSync()) continue;
        loader.addFont(
          Future.value(ByteData.sublistView(await File(path).readAsBytes())),
        );
      }
      await loader.load();
    }
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('lifeos/audio'), (
          call,
        ) async {
          switch (call.method) {
            case 'play':
              playedUrls.add((call.arguments as Map)['url'] as String);
              return true;
            case 'cachedCount':
              return cached;
            case 'downloadAll':
              final urls = (call.arguments as Map)['urls'] as List;
              cached = urls.length;
              return urls.length;
            case 'resume':
              return true;
            default:
              return true;
          }
        });
  });

  setUp(() async {
    playedUrls.clear();
    cached = 0;
    await Hive.box('deen_meta').clear();
    await Hive.box('deen_arabic').clear();
    await Hive.box('content_data').clear();
    DeenSeed.resetSurahCacheForTest();
  });

  test('global আয়াত নম্বর metadata থেকে, তালিকা load ছাড়াই', () {
    expect(QuranStudio.globalAyahNumberByIndex(1, 1), 1);
    expect(QuranStudio.globalAyahNumberByIndex(2, 1), 8);
    expect(QuranStudio.globalAyahNumberByIndex(2, 255), 262);
    expect(QuranStudio.globalAyahNumberByIndex(114, 6), 6236);
    expect(QuranStudio.surahAudioUrls(112, 4).length, 4);
    expect(
      QuranStudio.ayahAudioUrlFor(112, 1),
      contains('/${QuranStudio.globalAyahNumberByIndex(112, 1)}.mp3'),
    );
  });

  test('lazy: index-এ পাঠ নেই, একটা সূরা চাইলে শুধু সেটাই আসে', () async {
    final box = Hive.box('content_data');
    await box.put(
      'quran/surahs_index.json',
      jsonEncode({
        'surahs': [
          {
            'id': 'ikhlas',
            'index': 112,
            'name': 'ইখলাস',
            'arabicName': 'الإخلاص',
            'nameMeaning': 'একনিষ্ঠতা',
            'revelation': 'মক্কি',
            'ayahCount': 4,
            'tags': <String>[],
          },
          {
            'id': 'falaq',
            'index': 113,
            'name': 'ফালাক',
            'arabicName': 'الفلق',
            'nameMeaning': 'ঊষা',
            'revelation': 'মক্কি',
            'ayahCount': 5,
            'tags': <String>[],
          },
        ],
      }),
    );
    await box.put(
      'quran/112_ikhlas.json',
      jsonEncode({
        'name': 'ইখলাস',
        'ayahCount': 4,
        'ayahs': [
          {
            'n': 1,
            'ar': 'قُلْ هُوَ اللَّهُ أَحَدٌ',
            'bn': 'বলুন, তিনি আল্লাহ, এক।',
            'tl': 'কুল হুওয়াল্লাহু আহাদ',
          },
          {
            'n': 2,
            'ar': 'اللَّهُ الصَّمَدُ',
            'bn': 'আল্লাহ অমুখাপেক্ষী।',
            'tl': 'আল্লাহুস সামাদ',
          },
        ],
      }),
    );
    final index = await DeenSeed.surahIndex();
    expect(index.length, 2);
    expect(index.every((s) => s.ayahs.isEmpty), isTrue);
    final loaded = await DeenSeed.surahByIndex(112);
    expect(loaded.ayahs.length, 2);
    // Cache: আবার চাইলে একই object।
    expect(identical(loaded, await DeenSeed.surahByIndex(112)), isTrue);
    // ensure: পাঠ থাকলে একই সূরা, network ছোঁয় না।
    final ensured = await DeenSeed.ensureSurahAyahs(loaded);
    expect(ensured.ayahs.length, 2);
  });

  test('প্রতি সূরার resume জায়গা আর reader পছন্দ save থাকে', () {
    QuranStudio.saveSurahPosition(36, 12);
    QuranStudio.saveSurahPosition(18, 5);
    expect(QuranStudio.surahPosition(36), 12);
    expect(QuranStudio.surahPosition(18), 5);
    expect(QuranStudio.surahPosition(2), 1);
    QuranStudio.saveReaderPrefs(
      arabicSize: 31,
      showArabic: false,
      showMeaning: true,
      showTranslit: false,
      wordByWord: false,
    );
    expect(QuranStudio.readerArabicSize, 31);
    expect(QuranStudio.readerShowArabic, isFalse);
    expect(QuranStudio.readerShowTranslit, isFalse);
  });

  Widget app(Widget home) {
    final colors = const DesignSettings(pack: DesignPack.dot)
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

  Future<void> pumpPhone(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(720, 1560);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(home));
    await tester.pump(const Duration(milliseconds: 600));
  }

  final ikhlas = _surah(112, 'ইখলাস', const [
    SurahAyah(
      n: 1,
      ar: 'قُلْ هُوَ اللَّهُ أَحَدٌ',
      bn: 'বলুন, তিনি আল্লাহ, এক।',
      tl: 'কুল হুওয়াল্লাহু আহাদ',
    ),
    SurahAyah(
      n: 2,
      ar: 'اللَّهُ الصَّمَدُ',
      bn: 'আল্লাহ অমুখাপেক্ষী।',
      tl: 'আল্লাহুস সামাদ',
    ),
    SurahAyah(
      n: 3,
      ar: 'لَمْ يَلِدْ وَلَمْ يُولَدْ',
      bn: 'তিনি কাউকে জন্ম দেননি, জন্ম নেননি।',
      tl: 'লাম ইয়ালিদ ওয়া লাম ইউলাদ',
    ),
    SurahAyah(
      n: 4,
      ar: 'وَلَمْ يَكُن لَّهُ كُفُوًا أَحَدٌ',
      bn: 'তাঁর সমকক্ষ কেউ নেই।',
      tl: 'ওয়া লাম ইয়াকুন লাহু কুফুওয়ান আহাদ',
    ),
  ]);

  testWidgets('preview: পুরো সূরা, download, resume, toggle, ⭐', (
    tester,
  ) async {
    QuranStudio.saveSurahPosition(112, 3);
    await pumpPhone(tester, SurahReaderScreen(surah: ikhlas));
    // সব আয়াত scroll-এ, resume banner, controls।
    expect(find.textContaining('যেখানে থেমেছিলেন'), findsOneWidget);
    expect(find.textContaining('পুরো সূরা শুনুন'), findsOneWidget);
    expect(find.textContaining('Offline download'), findsOneWidget);
    expect(find.textContaining('قُلْ'), findsOneWidget);

    await expectLater(
      find.byType(SurahReaderScreen),
      matchesGoldenFile('goldens/quran_reader_plan_preview.png'),
    );

    // এক click-এ পুরো সূরা: ১ নং আয়াত থেকে শুরু, playing bar।
    await tester.tap(find.textContaining('পুরো সূরা শুনুন'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(playedUrls.length, 1);
    expect(playedUrls.single, contains('/6222.mp3'));
    expect(find.textContaining('পুরো সূরা · আয়াত ১/৪'), findsOneWidget);
    expect(find.textContaining('▶ চলছে'), findsOneWidget);

    // আয়াত শেষ হলে নিজে পরের আয়াতে এগোয়।
    const codec = StandardMethodCodec();
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'lifeos/audio',
      codec.encodeMethodCall(const MethodCall('completed')),
      (_) {},
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(playedUrls.length, greaterThanOrEqualTo(2));
    expect(playedUrls.last, contains('/6223.mp3'));
    expect(find.textContaining('আয়াত ২/৪'), findsOneWidget);

    // Download: offline ready হয়ে যায়।
    await tester.tap(find.textContaining('Offline download'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('Offline আছে'), findsOneWidget);

    // ⭐ প্রিয় আয়াত।
    await tester.ensureVisible(find.byIcon(Icons.star_border_rounded).first);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byIcon(Icons.star_border_rounded).first);
    await tester.pump(const Duration(milliseconds: 300));
    expect(QuranStudio.ayahBookmarks(), contains('112:1'));

    // অর্থ toggle বন্ধ করলে অর্থ লুকায়, পছন্দ save থাকে।
    await tester.ensureVisible(find.text('অর্থ'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('অর্থ'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('বলুন, তিনি আল্লাহ'), findsNothing);
    expect(QuranStudio.readerShowMeaning, isFalse);

    // 320dp চওড়ায় overflow নেই।
    tester.view.physicalSize = const Size(640, 1400);
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
  });
}
