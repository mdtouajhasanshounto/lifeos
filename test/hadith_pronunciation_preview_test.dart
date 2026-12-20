import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/hadith_screen.dart';
import 'package:lifeos/services/hadith_library.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('hadith_preview');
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

    HadithLibrary.fetcher = (uri) async {
      final u = uri.toString();
      if (u.endsWith('info.json')) {
        return jsonEncode({
          'bukhari': {
            'metadata': {
              'sections': {
                '1': 'Revelation',
                '2': 'Belief',
                '3': 'Knowledge',
                '4': "Ablutions (Wudu')",
                '5': 'Bathing (Ghusl)',
                '6': 'Menstrual Periods',
                '7': 'Rubbing hands and feet with dust (Tayammum)',
                '8': 'Prayers (Salat)',
                '9': 'Times of the Prayers',
                '10': 'Call to Prayers (Adhaan)',
                '11': 'Friday Prayer',
                '12': 'Fear Prayer',
              },
            },
          },
        });
      }
      if (u.contains('ben-bukhari')) {
        return jsonEncode({
          'hadiths': [
            {
              'hadithnumber': 1,
              'text':
                  'সকল কাজ নিয়তের ওপর নির্ভরশীল; প্রত্যেক ব্যক্তি '
                  'তাই পাবে, যা সে নিয়ত করেছে।',
              'grades': [],
            },
          ],
        });
      }
      if (u.contains('ara-bukhari')) {
        return jsonEncode({
          'hadiths': [
            {'hadithnumber': 1, 'text': 'إِنَّمَا الْأَعْمَالُ بِالنِّيَّاتِ'},
          ],
        });
      }
      return null;
    };
    // Widget test-এর fake async-এ Hive I/O আটকে যায়, তাই
    // অধ্যায় ও হাদিস আগেই cache করে রাখা হয়।
    await HadithLibrary.sections('bukhari');
    await HadithLibrary.sectionHadiths('bukhari', 1);
    await HadithLibrary.favouriteIds();
  });

  testWidgets('preview: অধ্যায় তালিকা (বিন্দু pack)', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(const HadithBookScreen(book: kHadithBooksFirst)),
    );
    await tester.runAsync(
      () async => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump();
    expect(find.text('ওহী'), findsOneWidget);
    expect(find.text('Revelation'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(HadithBookScreen),
      matchesGoldenFile('goldens/hadith_chapters_preview.png'),
    );
  });

  testWidgets('preview: হাদিসে বাংলায় উচ্চারণ', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        const HadithSectionScreen(
          book: kHadithBooksFirst,
          section: HadithSection(1, 'Revelation'),
        ),
      ),
    );
    await tester.runAsync(
      () async => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump();
    expect(find.text('বাংলায় উচ্চারণ (আনুমানিক)'), findsOneWidget);
    expect(find.text('ইন্‌নামাল-আ’মালু বিন-নিয়্যাতি'), findsOneWidget);
    expect(find.textContaining('মূল আরবিই আসল'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(HadithSectionScreen),
      matchesGoldenFile('goldens/hadith_pronunciation_preview.png'),
    );
  });

  testWidgets('অধ্যায় কার্ড 320dp-তে overflow হয় না', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: HadithSectionCard(
              section: const HadithSection(
                97,
                "Holding Fast to the Qur'an and Sunnah",
              ),
              onTap: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('কুরআন ও সুন্নাহ আঁকড়ে ধরা'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

const kHadithBooksFirst = HadithBook(
  'bukhari',
  'সহিহ বুখারী',
  'Sahih al Bukhari',
  7563,
);
