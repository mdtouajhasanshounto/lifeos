import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/services/deen_seed.dart';
import 'package:lifeos/services/dua_hadith_titles.dart';
import 'package:lifeos/widgets/deen_library_card.dart';

const _dua = DuaItem(
  id: 'dua_bismik_allahumma',
  section: 'ঘুম ও ঘুম থেকে ওঠা',
  type: 'hadith',
  arabic: 'بِاسْمِكَ اللَّهُمَّ أَمُوتُ وَأَحْيَا',
  transliteration: 'বিস্মিকাল্লাহুম্মা আমুতু ওয়া আহইয়া',
  bangla: 'হে আল্লাহ! আপনার নামেই আমি মরি এবং আপনার নামেই আমি জীবিত হই।',
  source: 'সহিহ বুখারি ৬৩২৪',
  authenticity: 'sahih',
  count: 1,
);

const _hadith = HadithItem(
  id: 'hadith_niyyah',
  topic: 'নিয়ত ও কর্ম',
  arabic: 'إِنَّمَا الْأَعْمَالُ بِالنِّيَّاتِ وَإِنَّمَا لِكُلِّ امْرِئٍ مَا نَوَى',
  bangla:
      'নিশ্চয়ই সকল কাজ নিয়তের ওপর নির্ভরশীল; আর প্রত্যেক ব্যক্তি তাই পাবে, যা সে নিয়ত করেছে।',
  book: 'সহিহ বুখারি',
  number: '১',
  grade: 'সহিহ',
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('deen_preview');
    Hive.init(dir.path);
    await Hive.openBox('deen_meta');
    await _loadFont('MaterialIcons', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
    await _loadFont('HindSiliguri', [
      '/tmp/preview_fonts/HindSiliguri-Regular.ttf',
      '/tmp/preview_fonts/HindSiliguri-Bold.ttf',
    ]);
    await _loadFont('Amiri', [
      'assets/fonts/Amiri-Regular.ttf',
      'assets/fonts/Amiri-Bold.ttf',
    ]);
    await _loadFont('ScheherazadeNew', [
      'assets/fonts/ScheherazadeNew-Regular.ttf',
      'assets/fonts/ScheherazadeNew-Bold.ttf',
    ]);
  });

  test('title map covers 57 duas and 20 hadiths', () {
    expect(duaTitles.length, 57);
    expect(hadithTitles.length, 20);
    expect(_dua.displayTitle, 'ঘুমানোর আগের দোয়া');
    expect(_dua.displayWhen, contains('ঘুমাতে'));
    expect(_hadith.displayTitle, 'নিয়তের হাদিস');
    // JSON title এলে সেটাই অগ্রাধিকার পায়।
    const withTitle = DuaItem(
      id: 'dua_bismik_allahumma',
      section: 'ঘুম ও ঘুম থেকে ওঠা',
      type: 'hadith',
      arabic: '',
      transliteration: '',
      bangla: '',
      source: '',
      title: 'JSON title',
    );
    expect(withTitle.displayTitle, 'JSON title');
    // খোঁজায় title কাজ করে।
    expect(_dua.matches('ঘুমানোর'), isTrue);
    expect(_hadith.matches('নিয়তের'), isTrue);
  });

  testWidgets('preview: dua home + dua card + hadith card', (tester) async {
    tester.view.physicalSize = const Size(1260, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    Widget panel(String heading, Widget child) => Expanded(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              heading,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 12),
            Expanded(child: SingleChildScrollView(child: child)),
          ],
        ),
      ),
    );

    final sections = duaSectionStyles.keys.take(6).toList();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'HindSiliguri'),
        home: Scaffold(
          backgroundColor: const Color(0xFF0B1410),
          body: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              panel(
                '🤲 দুআ লাইব্রেরি (home)',
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _dua.card(compact: true),
                    const SizedBox(height: 16),
                    const Text(
                      '📂 বিষয় অনুযায়ী',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 10),
                    GridView.count(
                      crossAxisCount: 2,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      childAspectRatio: 1.25,
                      children: [
                        for (final s in sections)
                          LibraryCategoryCard(
                            style: duaStyle(s),
                            name: s,
                            count: 5,
                            onTap: () {},
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              panel('দুআ custom card', _dua.card()),
              panel('হাদিস custom card', _hadith.card()),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/dua_hadith_preview.png'),
    );
  });
}
