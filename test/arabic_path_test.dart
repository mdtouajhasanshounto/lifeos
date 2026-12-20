import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/arabic_path_screen.dart';
import 'package:lifeos/services/arabic_path.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('arabic_path');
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

  test('মাখরাজ data ২৮ অক্ষরের সম্পূর্ণ', () {
    expect(kMakhraj.length, 28);
    for (final v in kMakhraj.values) {
      expect(v.trim().isNotEmpty, isTrue);
    }
  });

  test('তাজবীদ নিয়ম ৪টা, উদাহরণসহ', () {
    expect(kTajweedRules.length, 4);
    for (final r in kTajweedRules) {
      expect(r.exampleMark.isNotEmpty, isTrue);
      expect(r.explain.length, greaterThan(30));
    }
  });

  test('পথের অগ্রগতি, তালা ও লাফ দিয়ে খোলা', () async {
    final lessons = await ArabicPath.lessons();
    expect(lessons.where((l) => l.stage == 1).length, greaterThanOrEqualTo(7));
    expect(ArabicPath.todaysLesson(lessons)!.stage, 1);
    expect(ArabicPath.stageUnlocked(2, lessons), isFalse);
    ArabicPath.unlockStage(2);
    expect(ArabicPath.stageUnlocked(2, lessons), isTrue);
    for (final l in lessons.where((l) => l.stage == 1)) {
      ArabicPath.markLessonDone(l.id);
    }
    expect(ArabicPath.todaysLesson(lessons)!.stage, 2);
    expect(ArabicPath.streakDays(), 1);
  });

  test('দুর্বল তালিকা: ভুলে জমে, ঠিক হলে কমে', () {
    ArabicPath.markWrong('letter:test');
    ArabicPath.markWrong('letter:test');
    expect(ArabicPath.weakItems()['letter:test']!['wrong'], 2);
    ArabicPath.markRight('letter:test');
    expect(ArabicPath.weakItems()['letter:test']!['wrong'], 1);
    ArabicPath.markRight('letter:test');
    expect(ArabicPath.weakItems().containsKey('letter:test'), isFalse);
  });

  testWidgets('preview: শেখার পথ', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(const ArabicPathScreen()));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('আজকের lesson'), findsOneWidget);
    await expectLater(
      find.byType(ArabicPathScreen),
      matchesGoldenFile('goldens/arabic-path.png'),
    );
  });

  testWidgets('preview: lesson + quiz', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    const lesson = PathLesson('s4-1', 4, 'শব্দ পড়া ১', 'নিজে পড়ে অর্থ মেলাও', [
      PathItem('word:kitab', 'كِتَابٌ', 'কিতাবুন', 'বই'),
      PathItem('word:bab', 'بَابٌ', 'বাবুন', 'দরজা'),
      PathItem('word:qalam', 'قَلَمٌ', 'কলামুন', 'কলম'),
      PathItem('word:noor', 'نُورٌ', 'নূরুন', 'আলো'),
    ]);
    await tester.pumpWidget(_app(const ArabicLessonScreen(lesson: lesson)));
    await tester.pump(const Duration(milliseconds: 400));
    await expectLater(
      find.byType(ArabicLessonScreen),
      matchesGoldenFile('goldens/arabic-lesson.png'),
    );
    // quiz পর্যন্ত যাওয়া
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.text(i < 3 ? 'পরেরটা' : 'Quiz শুরু'));
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('শুনে সঠিকটা বাছুন'), findsOneWidget);
    await tester.tap(find.text('كِتَابٌ'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('পরের প্রশ্ন'), findsOneWidget);
  });

  testWidgets('preview: তাজবীদ', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(const TajweedScreen()));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('নূন সাকিন ও তানভীন'), findsOneWidget);
    await expectLater(
      find.byType(TajweedScreen),
      matchesGoldenFile('goldens/arabic-tajweed.png'),
    );
  });
}
