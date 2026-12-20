import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/hadith_screen.dart';
import 'package:lifeos/services/deen_seed.dart';
import 'package:lifeos/services/hadith_library.dart';
import 'package:lifeos/services/quran_fallback.dart';
import 'package:lifeos/services/quran_meta_data.dart';
import 'package:lifeos/theme/app_theme.dart';

const _dotColors = AppColors(
  primary: DotPalette.accent,
  secondary: DotPalette.accent,
  background: DotPalette.background,
  cardColor: DotPalette.card,
  surfaceColor: DotPalette.surface,
  textPrimary: DotPalette.textPrimary,
  textSecondary: DotPalette.textSecondary,
  gradientTop: DotPalette.gradientTop,
  gradientBottom: DotPalette.background,
  glow: DotPalette.accent,
  dot: true,
);

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    if (!File(path).existsSync()) return;
    final bytes = await File(path).readAsBytes();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

Widget _app(Widget home) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: AppTheme.build(
    _dotColors,
    titleFont: 'HindSiliguri',
    bodyFont: 'HindSiliguri',
  ),
  home: home,
);

String _editionsJson() => jsonEncode({
  'code': 200,
  'status': 'OK',
  'data': [
    {
      'number': 112,
      'edition': {'identifier': 'quran-uthmani'},
      'ayahs': [
        {
          'numberInSurah': 1,
          'text': 'بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ قُلْ هُوَ ٱللَّهُ أَحَدٌ',
        },
        {'numberInSurah': 2, 'text': 'ٱللَّهُ ٱلصَّمَدُ'},
      ],
    },
    {
      'number': 112,
      'edition': {'identifier': 'bn.bengali'},
      'ayahs': [
        {'numberInSurah': 1, 'text': 'বলুন, তিনি আল্লাহ, এক।'},
        {'numberInSurah': 2, 'text': 'আল্লাহ অমুখাপেক্ষী।'},
      ],
    },
  ],
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // ignore: unused_local_variable
  late Directory dir;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('resume_fallback_test');
    Hive.init(dir.path);
    await Hive.openBox('deen_meta');
    final settings = await Hive.openBox('settings');
    await settings.put('design_pack', 'dot');
    await _loadFont('MaterialIcons', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/'
          'material_fonts/MaterialIcons-Regular.otf',
    ]);
    await _loadFont('HindSiliguri', [
      'assets/fonts/HindSiliguri-Regular.ttf',
      'assets/fonts/HindSiliguri-Bold.ttf',
    ]);
    await _loadFont('Amiri', [
      'assets/fonts/Amiri-Regular.ttf',
      'assets/fonts/Amiri-Bold.ttf',
    ]);

    // বুখারী ১ নং অধ্যায়ে ৩০টা হাদিস cache (resume jump পরীক্ষা)।
    HadithLibrary.fetcher = (uri) async {
      final u = uri.toString();
      if (u.endsWith('info.json')) {
        return jsonEncode({
          'bukhari': {
            'metadata': {
              'sections': {'1': 'Revelation', '2': 'Belief'},
            },
          },
        });
      }
      if (u.contains('ben-bukhari')) {
        return jsonEncode({
          'hadiths': [
            for (var i = 1; i <= 30; i++)
              {
                'hadithnumber': i,
                'text': 'বাংলা অর্থ $i — লম্বা লেখা যাতে কার্ড বড় হয়। ' * 4,
                'grades': [],
              },
          ],
        });
      }
      if (u.contains('ara-bukhari')) {
        return jsonEncode({
          'hadiths': [
            for (var i = 1; i <= 30; i++)
              {'hadithnumber': i, 'text': 'إِنَّمَا الْأَعْمَالُ بِالنِّيَّاتِ'},
          ],
        });
      }
      return null;
    };
    await HadithLibrary.sections('bukhari');
    await HadithLibrary.sectionHadiths('bukhari', 1);
  });

  // Hive.close এখানে আটকে যায় (widget test-এর pending I/O),
  // আগের preview test-এর মতোই teardown ছাড়া রাখা হলো।

  test('resume প্রতি কিতাবে save, lastResume সবচেয়ে recent', () async {
    await HadithLibrary.saveResume(
      HadithResume(
        bookId: 'bukhari',
        sectionNumber: 1,
        sectionName: 'Revelation',
        hadithNumber: 25,
        updatedAt: DateTime(2026, 12, 20, 18),
      ),
    );
    await HadithLibrary.saveResume(
      HadithResume(
        bookId: 'muslim',
        sectionNumber: 2,
        sectionName: 'Belief',
        hadithNumber: 7,
        updatedAt: DateTime(2026, 12, 20, 19),
      ),
    );
    final bukhari = await HadithLibrary.resumeFor('bukhari');
    expect(bukhari?.hadithNumber, 25);
    expect(bukhari?.sectionName, 'Revelation');
    final last = await HadithLibrary.lastResume();
    expect(last?.bookId, 'muslim');
    expect(last?.hadithNumber, 7);
    // আবার বুখারী পড়লে সেটাই recent হয়।
    await HadithLibrary.saveResume(
      HadithResume(
        bookId: 'bukhari',
        sectionNumber: 1,
        sectionName: 'Revelation',
        hadithNumber: 26,
        updatedAt: DateTime(2026, 12, 20, 20),
      ),
    );
    expect((await HadithLibrary.lastResume())?.hadithNumber, 26);
  });

  test('metadata ১১৪ সূরা, মোট ৬২৩৬ আয়াত', () {
    expect(kSurahMeta.length, 114);
    expect(kSurahMeta.fold<int>(0, (s, m) => s + m.ayahCount), 6236);
    expect(kSurahMeta.first.name, 'ফাতিহা');
    expect(kSurahMeta.last.index, 114);
  });

  test('QuranFallback parse + cache offline', () async {
    var calls = 0;
    QuranFallback.fetcher = (uri) async {
      calls++;
      expect(uri.toString(), contains('/surah/112/editions/'));
      return _editionsJson();
    };
    final list = await QuranFallback.ayahs(112);
    expect(list.length, 2);
    expect(list.first.bn, contains('তিনি আল্লাহ'));
    // দ্বিতীয়বার cache থেকে, network নয়।
    final again = await QuranFallback.ayahs(112);
    expect(again.length, 2);
    expect(calls, 1);
    expect((await QuranFallback.cachedAyahs(112)).length, 2);
  });

  test('repo ছাড়া surahs() তালিকা + ensureSurahAyahs fallback', () async {
    QuranFallback.fetcher = (uri) async => _editionsJson();
    final surahs = await DeenSeed.surahs();
    expect(surahs.length, 114);
    final ikhlas = surahs.firstWhere((s) => s.index == 112);
    expect(ikhlas.name, isNotEmpty);
    // cache থেকে আগেই ভরা থাকতে পারে; না থাকলে ensure টানে।
    final filled = await DeenSeed.ensureSurahAyahs(ikhlas);
    expect(filled.ayahs.length, 2);
    expect(filled.fromFallback, isTrue);
    // ১ নং আয়াতের বিসমিল্লাহ ছাঁটা, উচ্চারণ বসেছে।
    expect(filled.ayahs.first.ar, contains('قُلْ'));
    expect(filled.ayahs.first.ar, isNot(contains('بِسْمِ')));
    expect(filled.ayahs.first.tl, isNotEmpty);
  });

  testWidgets('preview: কিতাবে resume কার্ড', (tester) async {
    await tester.runAsync(
      () => HadithLibrary.saveResume(
        HadithResume(
          bookId: 'bukhari',
          sectionNumber: 1,
          sectionName: 'Revelation',
          hadithNumber: 26,
          updatedAt: DateTime(2026, 12, 20, 20),
        ),
      ),
    );
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(const HadithBookScreen(book: _bukhari)),
    );
    await tester.runAsync(
      () async => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump();
    expect(find.text('যেখানে থেমেছিলেন'), findsOneWidget);
    expect(find.textContaining('হাদিস ২৬'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(HadithBookScreen),
      matchesGoldenFile('goldens/hadith_resume_preview.png'),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () async => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
    }
  });

  testWidgets('resume কার্ডের হাদিসে scroll করে যায়', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        const HadithSectionScreen(
          book: _bukhari,
          section: HadithSection(1, 'Revelation'),
          resumeHadithNumber: 25,
        ),
      ),
    );
    await tester.runAsync(
      () async => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.textContaining('সহিহ বুখারী 25'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // ScrollEnd/dispose-এর resume save (Hive I/O) flush,
    // নইলে teardown-এ Hive.close আটকায়।
    await tester.runAsync(
      () async => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () async => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
    }
  });
}

const _bukhari = HadithBook(
  'bukhari',
  'সহিহ বুখারী',
  'Sahih al Bukhari',
  7563,
);
