import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/asma_screen.dart';
import 'package:lifeos/services/asma_ul_husna.dart';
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

Widget _app(Widget home, {bool notebook = true}) {
  final colors = DesignSettings(
    pack: notebook ? DesignPack.notebook : DesignPack.glass,
  ).effectiveColors(AppColors.themes[0]);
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

void main() {
  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('asma');
    Hive.init(dir.path);
    for (final box in ['settings', 'deen_settings', 'deen_meta']) {
      if (!Hive.isBoxOpen(box)) await Hive.openBox(box);
    }
    await _loadFont('HindSiliguri', [
      'assets/fonts/HindSiliguri-Regular.ttf',
      'assets/fonts/HindSiliguri-Bold.ttf',
    ]);
    await _loadFont('BalooDa2', [
      'assets/fonts/BalooDa2-Regular.ttf',
      'assets/fonts/BalooDa2-Bold.ttf',
    ]);
    await _loadFont('Amiri', ['assets/fonts/Amiri-Regular.ttf']);
    await _loadFont('ScheherazadeNew', [
      'assets/fonts/ScheherazadeNew-Regular.ttf',
    ]);
  });

  test('৯৯ নাম পূর্ণ ও ঠিক ক্রমে', () {
    expect(asmaUlHusna.length, 99);
    for (var i = 0; i < 99; i++) {
      final n = asmaUlHusna[i];
      expect(n.number, i + 1);
      expect(n.arabic.trim(), isNotEmpty);
      expect(n.transliteration.trim(), isNotEmpty);
      expect(n.meaning.trim(), isNotEmpty);
    }
    expect(asmaUlHusna.first.transliteration, 'আর-রহমান');
    expect(asmaUlHusna.last.transliteration, 'আস-সাবূর');
    // অনন্য আরবি (মাজীদ/মাজিদ আলাদা)
    expect(asmaUlHusna.map((n) => n.arabic).toSet().length, 99);
  });

  test('আজকের নাম তারিখে স্থির, দিন বদলালে বদলায়', () {
    final a = asmaOfDay(DateTime(2026, 12, 19));
    final b = asmaOfDay(DateTime(2026, 12, 19, 23, 59));
    final next = asmaOfDay(DateTime(2026, 12, 20));
    expect(a.number, b.number);
    expect(next.number, a.number % 99 + 1);
  });

  test('শেখার অগ্রগতি save হয়', () async {
    AsmaProgress.toggle(1);
    AsmaProgress.toggle(2);
    expect(AsmaProgress.learned(), {1, 2});
    AsmaProgress.toggle(1);
    expect(AsmaProgress.learned(), {2});
    AsmaProgress.toggle(2);
    expect(AsmaProgress.learned(), isEmpty);
  });

  testWidgets('preview: ৯৯ নাম (খাতা pack)', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _app(
        AsmaScreen(
          debugDay: DateTime(2026, 1, 1), // আজকের নাম আর-রহমান
          debugLearned: {1, 2, 3, 4, 5, 6, 7, 8, 9},
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('আজকের নাম'), findsWidgets);
    expect(find.textContaining('আর-রহমান'), findsWidgets);
    expect(find.textContaining('৯ / ৯৯'), findsWidgets);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(AsmaScreen),
      matchesGoldenFile('goldens/asma_notebook.png'),
    );

    // খোঁজা
    await tester.enterText(find.byType(TextField), 'রিযিক');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('আর-রাযযাক'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('preview: নামের বিস্তারিত (Glass pack)', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _app(
        const AsmaDetailScreen(number: 44, debugLearned: {44}),
        notebook: false,
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('আল-মুজীব'), findsWidgets);
    expect(find.textContaining('এই নাম ধরে দুআ'), findsWidgets);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(AsmaDetailScreen),
      matchesGoldenFile('goldens/asma_detail.png'),
    );
  });
}
