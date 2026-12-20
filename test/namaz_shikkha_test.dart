import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/namaz_shikkha_screen.dart';
import 'package:lifeos/services/namaz_shikkha.dart';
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
    final dir = await Directory.systemTemp.createTemp('namaz_shikkha');
    Hive.init(dir.path);
    for (final box in ['settings', 'deen_settings', 'deen_meta']) {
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

  test('ধাপের তালিকা সম্পূর্ণ ও দুআর তথ্য খালি নয়', () {
    expect(kNamazSteps.length, 9);
    expect(kNamazSteps.first.id, 'wudu');
    expect(kNamazSteps.last.id, 'salam');
    final ids = kNamazSteps.map((s) => s.id).toSet();
    expect(ids.length, kNamazSteps.length);
    for (final step in kNamazSteps) {
      expect(step.title, isNotEmpty);
      expect(step.how, isNotEmpty, reason: step.id);
      expect(step.duas, isNotEmpty, reason: step.id);
      for (final dua in step.duas) {
        expect(dua.arabic, isNotEmpty, reason: dua.title);
        expect(dua.transliteration, isNotEmpty, reason: dua.title);
        expect(dua.meaning, isNotEmpty, reason: dua.title);
        expect(dua.source, isNotEmpty, reason: dua.title);
      }
    }
  });

  test('অগ্রগতি save ও পরের ধাপ', () async {
    await Hive.box('deen_meta').delete('namaz_shikkha');
    expect(NamazShikkhaProgress.nextUndoneIndex(), 0);
    NamazShikkhaProgress.setDone('wudu', true);
    NamazShikkhaProgress.setDone('takbir', true);
    expect(NamazShikkhaProgress.doneIds(), {'wudu', 'takbir'});
    expect(NamazShikkhaProgress.nextUndoneIndex(), 2);
    NamazShikkhaProgress.setDone('wudu', false);
    expect(NamazShikkhaProgress.nextUndoneIndex(), 0);
    NamazShikkhaProgress.setLastIndex(3);
    expect(NamazShikkhaProgress.lastIndex(), 3);
    for (final s in kNamazSteps) {
      NamazShikkhaProgress.setDone(s.id, true);
    }
    expect(NamazShikkhaProgress.nextUndoneIndex(), -1);
    await Hive.box('deen_meta').delete('namaz_shikkha');
  });

  testWidgets('preview: ধাপ তালিকা (খাতা pack)', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    NamazShikkhaProgress.setDone('wudu', true);
    NamazShikkhaProgress.setDone('takbir', true);
    NamazShikkhaProgress.setDone('qiyam', true);

    await tester.pumpWidget(_app(const NamazShikkhaScreen()));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('পরের ধাপ: রুকু'), findsOneWidget);
    await expectLater(
      find.byType(NamazShikkhaScreen),
      matchesGoldenFile('goldens/namaz_shikkha_list.png'),
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('preview: রুকু ধাপ (Glass pack) + পরের ধাপে যাওয়া',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _app(const NamazStepScreen(initialIndex: 3), notebook: false),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('রুকুর তাসবিহ'), findsWidgets);
    await expectLater(
      find.byType(NamazStepScreen),
      matchesGoldenFile('goldens/namaz_shikkha_ruku.png'),
    );

    await tester.tap(find.text('পরের ধাপ'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('কাওমা'), findsWidgets);
    expect(NamazShikkhaProgress.isDone('ruku'), isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
