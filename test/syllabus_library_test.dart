import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/syllabus_screen.dart';
import 'package:lifeos/services/shibir_report.dart';
import 'package:lifeos/services/syllabus_library.dart';
import 'package:lifeos/theme/app_theme.dart';

void main() {
  late Directory dir;
  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('syllabus_test');
    Hive.init(dir.path);
    for (final b in ['deen_meta', 'settings', 'salah_log', 'deen_settings']) {
      await Hive.openBox(b);
    }
  });
  tearDownAll(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test('বই পৃষ্ঠা বাড়লে রিপোর্টে যোগ, আবার পড়লে দ্বিগুণ নয়', () async {
    await ShibirStore.setEnabled(true);
    const book = SyllabusBook(id: 'test-book', title: 'Test', level: 'karmi', subject: 'আল কুরআন', totalPages: 50);
    await SyllabusStore.setPagesRead(book, 10);
    expect(ShibirStore.day(DateTime.now())['lit_islamic'], 10);
    await SyllabusStore.setPagesRead(book, 10);
    expect(ShibirStore.day(DateTime.now())['lit_islamic'], 10);
    await SyllabusStore.setPagesRead(book, book.totalPages);
    expect(SyllabusStore.bookDone(book.id), isTrue);
  });

  test('কুরআন আয়াত ও হাদিস দিনে একবারই গোনা', () async {
    await ReportAutoAdd.quranAyahSeen(112, 1);
    await ReportAutoAdd.quranAyahSeen(112, 1);
    await ReportAutoAdd.quranAyahSeen(112, 2);
    final day = ShibirStore.day(DateTime.now());
    expect(day['quran_ayah'], 2);
    expect(day['quran_surah'], 1);
    expect(await ReportAutoAdd.hadithRead('h1'), isTrue);
    expect(await ReportAutoAdd.hadithRead('h1'), isFalse);
    expect(ShibirStore.day(DateTime.now())['hadith_count'], 1);
  });

  test('আসল তালিকা: বই আছে, উদাহরণ নেই, PDF-হীন চিহ্নিত', () {
    expect(SyllabusData.books.length, greaterThan(200));
    expect(SyllabusData.books.any((b) => b.example), isFalse);
    expect(SyllabusData.books.any((b) => !b.available), isTrue);
    expect(
        SyllabusData.books.where((b) => b.level == 'karmi').length,
        greaterThan(10));
  });

  testWidgets('সিলেবাস পর্দা 320dp overflow নয়, সব pack-এ', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final colors in [AppColors.obsidian, AppColors.aurora]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: [colors]),
          home: const SyllabusScreen(),
        ),
      );
      await tester.pump();
      expect(find.text('ডিজিটাল সিলেবাস'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
}
