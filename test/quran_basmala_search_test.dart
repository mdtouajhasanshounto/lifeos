import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/surah_reader_screen.dart';
import 'package:lifeos/services/arabic_quran_text.dart';
import 'package:lifeos/services/deen_seed.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/theme/theme_pack.dart';

const _dataDir =
    '/home/hatch/workspace/projects-review/islamic-data/islamic_data-main/quran';

SurahItem _surah(int index, String name, List<SurahAyah> ayahs) => SurahItem(
  id: 's$index',
  index: index,
  name: name,
  arabicName: '',
  nameMeaning: '',
  revelation: index == 9 ? 'মাদানি' : 'মক্কি',
  ayahCount: ayahs.length,
  tags: const [],
  arabic: '',
  bangla: '',
  transliteration: '',
  ayahs: ayahs,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('quran_basmala');
    Hive.init(dir.path);
    for (final box in [
      'settings',
      'deen_settings',
      'deen_meta',
      'deen_arabic',
      'content_meta',
      'content_data',
    ]) {
      await Hive.openBox(box);
    }
    await Hive.box('settings').put('design_pack', 'notebook');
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
  });

  test('১১৪ সূরা: বিসমিল্লাহ duplicate নেই, ফাতিহা/তাওবাহ/নামল ৩০ ঠিক', () {
    final files = Directory(_dataDir)
        .listSync()
        .whereType<File>()
        .where((f) => RegExp(r'/\d{3}_').hasMatch(f.path))
        .toList();
    expect(files.length, 114);
    var stripped = 0;
    for (final f in files) {
      final d = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      final idx = d['index'] as int;
      final ayahs = d['ayahs'] as List;
      final first = ayahs.first as Map<String, dynamic>;
      final ar = (first['ar'] as String).trim();
      final tl = (first['tl'] as String? ?? '').trim();
      if (idx == 1) {
        // ফাতিহা: ১ নং আয়াতই পুরো বিসমিল্লাহ, অপরিবর্তিত।
        expect(stripBasmalaLen(ar), ar.length, reason: 'ফাতিহা ১');
        continue;
      }
      if (idx == 9) {
        // তাওবাহ: বিসমিল্লাহ নেই, অপরিবর্তিত।
        expect(stripBasmalaLen(ar), 0, reason: 'তাওবাহ ১');
        continue;
      }
      final r = stripBasmala(ar, tl, isFirstAyah: true);
      expect(r.ar, isNotEmpty, reason: 'সূরা $idx আয়াত ১ খালি');
      expect(stripBasmalaLen(r.ar), 0, reason: 'সূরা $idx duplicate');
      expect(r.tl.startsWith(basmalaTl), isFalse, reason: 'সূরা $idx tl');
      stripped++;
      if (idx == 27) {
        final a30 = (ayahs[29] as Map<String, dynamic>)['ar'] as String;
        expect(a30.contains('بِسۡمِ'), isTrue, reason: 'নামল ৩০ অক্ষত');
      }
    }
    expect(stripped, 112);
  });

  Widget app(Widget home) {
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

  Future<void> pumpPhone(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(720, 1560);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(home));
    await tester.pump(const Duration(milliseconds: 500));
  }

  final nas = _surah(114, 'নাস', const [
    SurahAyah(
      n: 1,
      ar: 'قُلۡ أَعُوذُ بِرَبِّ ٱلنَّاسِ',
      bn: 'বলুন, আমি আশ্রয় গ্রহণ করিতেছি মানুষের পালনকর্তার,',
      tl: 'কুল আ-‘উ-যু বি-রাব-বি আন-না-সি',
    ),
    SurahAyah(
      n: 2,
      ar: 'مَلِكِ ٱلنَّاسِ',
      bn: 'মানুষের অধিপতির,',
      tl: 'মা-লি-কি আন-না-সি',
    ),
  ]);

  testWidgets('preview: নাস header বিসমিল্লাহ একবার + search bar খোলা', (
    tester,
  ) async {
    await pumpPhone(tester, SurahReaderScreen(surah: nas));
    expect(find.textContaining('قُلۡ'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.search_rounded));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(find.byType(TextField), 'আশ্রয়');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('আয়াত ১'), findsOneWidget);
    expect(find.text('সব সূরায় খুঁজুন'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(TextField), findsOneWidget);
    await expectLater(
      find.byType(SurahReaderScreen),
      matchesGoldenFile('goldens/quran_search_nas.png'),
    );
  });

  testWidgets('preview: ফাতিহা header নেই, তাওবাহ header নেই', (tester) async {
    final fatiha = _surah(1, 'ফাতিহা', const [
      SurahAyah(
        n: 1,
        ar: 'بِسۡمِ ٱللَّهِ ٱلرَّحۡمَـٰنِ ٱلرَّحِیمِ',
        bn: 'পরম করুণাময় অসীম দয়ালু আল্লাহর নামে',
        tl: 'বিস-মি আল-লা-হি আর-রাহ-মা-নি আর-রা-হি-মি',
      ),
      SurahAyah(
        n: 2,
        ar: 'ٱلۡحَمۡدُ لِلَّهِ رَبِّ ٱلۡعَـٰلَمِینَ',
        bn: 'সমস্ত প্রশংসা আল্লাহরই, যিনি সৃষ্টিজগতের পালনকর্তা।',
        tl: 'আল-হাম-দু লিল-লা-হি রাব-বিল আ-লা-মি-ন',
      ),
    ]);
    await pumpPhone(tester, SurahReaderScreen(surah: fatiha));
    // Header-এর বাংলা বিসমিল্লাহ আলাদা করে নেই (আয়াতের অর্থেই আছে একবার)।
    expect(find.text('পরম করুণাময় অসীম দয়ালু আল্লাহর নামে'), findsOneWidget);
    await expectLater(
      find.byType(SurahReaderScreen),
      matchesGoldenFile('goldens/quran_fatiha.png'),
    );

    final tawbah = _surah(9, 'তাওবাহ', const [
      SurahAyah(
        n: 1,
        ar: 'بَرَآءَةࣱ مِّنَ ٱللَّهِ وَرَسُولِهِۦٓ',
        bn: 'সম্পর্কচ্ছেদ করা হল আল্লাহ ও তাঁর রসূলের পক্ষ থেকে',
        tl: 'বা-রা-আ-ত ম-মি-না আল-লা-হি ওয়া-রা-সু-লি-হি',
      ),
    ]);
    await pumpPhone(tester, SurahReaderScreen(surah: tawbah));
    expect(find.text('পরম করুণাময় অসীম দয়ালু আল্লাহর নামে'), findsNothing);
    await expectLater(
      find.byType(SurahReaderScreen),
      matchesGoldenFile('goldens/quran_tawbah.png'),
    );
  });

  testWidgets('search: নম্বর লিখলে প্রস্তাব, চাপে সেই আয়াতে scroll', (
    tester,
  ) async {
    final big = _surah(2, 'বাকারা', [
      for (var i = 1; i <= 286; i++)
        SurahAyah(
          n: i,
          ar: 'نَصٌّ $i',
          bn: 'আয়াত $i-এর অর্থ এখানে লম্বা করে লেখা আছে যাতে কার্ড বড় হয়।',
          tl: 'tl $i',
        ),
    ]);
    await pumpPhone(tester, SurahReaderScreen(surah: big));
    await tester.tap(find.byIcon(Icons.search_rounded));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(find.byType(TextField), '২৫৫');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('আয়াত ২৫৫-তে যান'), findsOneWidget);
    await tester.tap(find.text('আয়াত ২৫৫-তে যান'));
    // ধাপে ধাপে scroll + ensureVisible animation শেষ হতে দাও।
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('আয়াত 255-এর অর্থ'), findsOneWidget);
  });
}
