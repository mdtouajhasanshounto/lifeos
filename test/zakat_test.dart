import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/zakat_screen.dart';
import 'package:lifeos/services/prayer_day_service.dart';
import 'package:lifeos/services/zakat.dart';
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

/// Preview-র উদাহরণ হিসাব: নেট ১২,০০,০০০, নিসাব ৮,২৫,০০০, যাকাত ৩০,০০০।
ZakatInput _example() => ZakatInput(
  cash: 200000,
  bank: 300000,
  mobileBanking: 0,
  goldAmount: 5,
  goldPricePerVori: 110000,
  silverAmount: 10,
  silverPricePerVori: 3000,
  business: 200000,
  debt: 80000,
  zakatDate: DateTime(2025, 3, 1),
);

void main() {
  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('zakat');
    Hive.init(dir.path);
    for (final box in ['settings', 'deen_settings', 'deen_meta']) {
      if (!Hive.isBoxOpen(box)) await Hive.openBox(box);
    }
    await _loadFont('HindSiliguri', [
      'assets/fonts/HindSiliguri-Regular.ttf',
      'assets/fonts/HindSiliguri-Bold.ttf',
    ]);
  });

  test('হিসাব: preview-র উদাহরণ মেলে', () {
    final r = Zakat.calculate(_example());
    expect(r.goldValue, 550000);
    expect(r.silverValue, 30000);
    expect(r.totalAssets, 1280000);
    expect(r.netWealth, 1200000);
    expect(r.nisab, 825000);
    expect(r.aboveNisab, isTrue);
    expect(r.zakatDue, 30000);
  });

  test('গ্রাম থেকে ভরি রূপান্তর', () {
    // ১১.৬৬৪ গ্রাম = ১ ভরি।
    expect(Zakat.toVori(11.664, inGram: true), closeTo(1, 0.0001));
    final r = Zakat.calculate(
      ZakatInput(
        goldAmount: 87.48, // ৭.৫ ভরি
        goldInGram: true,
        goldPricePerVori: 100000,
      ),
    );
    expect(r.goldValue, closeTo(750000, 1));
    expect(r.nisab, 750000);
    expect(r.aboveNisab, isTrue);
    expect(r.zakatDue, closeTo(18750, 0.1));
  });

  test('রুপার ভিত্তিতে নিসাব', () {
    final input = _example()
      ..basis = NisabBasis.silver
      ..silverPricePerVori = 3000;
    final r = Zakat.calculate(input);
    expect(r.nisab, 52.5 * 3000);
    expect(r.aboveNisab, isTrue);
  });

  test('নিসাবের নিচে যাকাত ০, ঋণ বেশি হলে নেট ০', () {
    final below = Zakat.calculate(
      ZakatInput(cash: 100000, goldPricePerVori: 110000),
    );
    expect(below.aboveNisab, isFalse);
    expect(below.zakatDue, 0);

    final indebted = Zakat.calculate(
      ZakatInput(cash: 50000, debt: 90000, goldPricePerVori: 110000),
    );
    expect(indebted.netWealth, 0);
    expect(indebted.zakatDue, 0);
  });

  test('দাম বসানো না থাকলে নিসাব অজানা', () {
    final r = Zakat.calculate(ZakatInput(cash: 5000000));
    expect(r.nisabKnown, isFalse);
    expect(r.aboveNisab, isFalse);
    expect(r.zakatDue, 0);
  });

  test('দেওয়ার হিসাব: বাকি কত', () {
    final payments = [
      ZakatPayment(
        id: '1',
        toWhom: 'ক',
        amount: 10000,
        date: DateTime(2026, 3, 1),
      ),
      ZakatPayment(
        id: '2',
        toWhom: 'খ',
        amount: 5000,
        date: DateTime(2026, 3, 2),
      ),
    ];
    expect(Zakat.totalPaid(payments), 15000);
    expect(Zakat.remaining(30000, payments), 15000);
    expect(Zakat.remaining(10000, payments), 0); // বেশি দিলে ঋণাত্মক নয়
  });

  test('হিজরি বছর ঘোরা: একই মাস/দিন পরের বছর', () {
    // ১ রমজান ১৪৪৬-কে যাকাতের তারিখ ধরে, তার পরের দিন থেকে
    // পরের তারিখ হবে ১ রমজান ১৪৪৭।
    final start = PrayerDayService.gregorianOfHijri(1446, 9, 1);
    final next = Zakat.nextDueDate(
      start,
      now: start.add(const Duration(days: 1)),
    );
    final h = PrayerDayService.hijriOf(next);
    expect(h.year, 1447);
    expect(h.month, 9);
    expect(h.day, 1);
    // প্রায় ৩৫৪ দিন পর।
    expect(next.difference(start).inDays, inInclusiveRange(353, 356));
    expect(Zakat.hijriLabel(start), contains('রমজান'));
  });

  test('টাকার বাংলা রূপ', () {
    expect(Zakat.tk(1200000), '১২,০০,০০০ ৳');
    expect(Zakat.tk(500000), '৫,০০,০০০ ৳');
    expect(Zakat.tk(30000), '৩০,০০০ ৳');
    expect(Zakat.tk(0), '০ ৳');
  });

  test('save/load roundtrip', () {
    final payments = [
      ZakatPayment(
        id: 'p1',
        toWhom: 'মাদরাসা',
        amount: 7000,
        date: DateTime(2026, 3, 5),
        inMoney: true,
      ),
    ];
    Zakat.save(_example(), payments);
    final loaded = Zakat.loadInput();
    expect(loaded.cash, 200000);
    expect(loaded.goldAmount, 5);
    expect(loaded.goldPricePerVori, 110000);
    expect(loaded.basis, NisabBasis.gold);
    expect(loaded.zakatDate, DateTime(2025, 3, 1));
    final loadedPayments = Zakat.loadPayments();
    expect(loadedPayments.length, 1);
    expect(loadedPayments.first.toWhom, 'মাদরাসা');
    expect(loadedPayments.first.inMoney, isTrue);
  });

  testWidgets('preview: যাকাত হিসাব (খাতা pack)', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _app(
        ZakatScreen(
          debugInput: _example(),
          debugPayments: [
            ZakatPayment(
              id: '1',
              toWhom: 'পাড়ার মাদরাসা',
              amount: 10000,
              date: DateTime(2026, 3, 1),
              inMoney: true,
            ),
          ],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('যাকাত হিসাব'), findsWidgets);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(ZakatScreen),
      matchesGoldenFile('goldens/zakat_notebook.png'),
    );

    // নিচে scroll করে ফলাফল/দেওয়ার হিসাব — overflow থাকলে exception।
    await tester.drag(find.byType(ListView), const Offset(0, -1400));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('৩০,০০০'), findsWidgets);
    expect(find.textContaining('বাকি'), findsWidgets);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(ZakatScreen),
      matchesGoldenFile('goldens/zakat_result.png'),
    );
  });

  testWidgets('preview: নিসাবের নিচে (Glass pack)', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _app(
        ZakatScreen(
          debugInput: ZakatInput(cash: 100000, goldPricePerVori: 110000),
          debugPayments: const [],
        ),
        notebook: false,
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.drag(find.byType(ListView), const Offset(0, -1400));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('নিসাবের নিচে'), findsWidgets);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(ZakatScreen),
      matchesGoldenFile('goldens/zakat_glass.png'),
    );
  });
}
