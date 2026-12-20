import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/models/expense.dart';
import 'package:lifeos/screens/bazar_screen.dart';
import 'package:lifeos/services/bazar.dart';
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

BazarList _sampleList() {
  final list = BazarStore.newList(title: 'আজকের বাজার');
  BazarItem item(String name, double qty, {bool bought = false}) {
    final p = BazarStore.products().firstWhere((x) => x.name == name);
    return BazarItem(
      productId: p.id,
      name: p.name,
      icon: p.icon,
      category: p.category,
      unit: p.unit,
      qty: qty,
      price: p.price,
      bought: bought,
    );
  }

  list.items = [
    item('আলু', 2, bought: true),
    item('পেঁয়াজ', 1),
    item('বেগুন', 1),
    item('কলা', 2),
    item('পেঁপে', 1, bought: true),
    item('চাল', 5),
    item('ডিম', 2),
    item('সয়াবিন তেল', 1),
    item('রুই', 1),
  ];
  BazarStore.saveList(list);
  return list;
}

void main() {
  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('bazar');
    Hive.init(dir.path);
    if (!Hive.isAdapterRegistered(2)) Hive.registerAdapter(ExpenseAdapter());
    for (final box in ['settings', 'bazar']) {
      if (!Hive.isBoxOpen(box)) await Hive.openBox(box);
    }
    if (!Hive.isBoxOpen('expenses')) {
      await Hive.openBox<Expense>('expenses');
    }
    await _loadFont('HindSiliguri', [
      'assets/fonts/HindSiliguri-Regular.ttf',
      'assets/fonts/HindSiliguri-Bold.ttf',
    ]);
  });

  setUp(() async {
    await Hive.box('bazar').clear();
    await Hive.box<Expense>('expenses').clear();
  });

  test('পণ্য: ৫০+ seed, বিভাগ ও icon পূর্ণ', () {
    final products = BazarStore.products();
    expect(products.length, greaterThanOrEqualTo(50));
    for (final p in products) {
      expect(p.name.isNotEmpty, isTrue);
      expect(p.icon.isNotEmpty, isTrue);
      expect(p.price, greaterThan(0));
      expect(kBazarCategories.map((c) => c.name), contains(p.category));
    }
    expect(products.firstWhere((p) => p.name == 'আলু').price, 40);
  });

  test('হিসাব: বিভাগের মোট ও সর্বমোট', () {
    final list = _sampleList();
    // আলু ৮০ + পেঁয়াজ ৮০ + বেগুন ৬০ = সবজি ২২০
    final veg = list.byCategory['সবজি']!
        .fold(0.0, (s, i) => s + i.total);
    expect(veg, 220);
    // মোট: ২২০ + কলা ১০০ + পেঁপে ৬০ + চাল ৩২৫ + ডিম ১০০ + তেল ১৭৫ + রুই ৩৫০
    expect(list.total, 1330);
    expect(list.boughtTotal, 140);
    expect(list.boughtCount, 2);
    expect(BazarStore.monthTotal(DateTime.now()), 1330);
  });

  test('তালিকা copy: tick মুছে, Money link ছাড়া, আলাদা id', () {
    final list = _sampleList();
    BazarStore.addToMoney(list);
    final copy = BazarStore.copyList(list);
    expect(copy.id, isNot(list.id));
    expect(copy.items.length, list.items.length);
    expect(copy.boughtCount, 0);
    expect(copy.inMoney, isFalse);
    expect(BazarStore.lists().length, 2);
  });

  test('Money link: একবারই যোগ হয়, তালিকার উল্লেখ থাকে', () {
    final list = _sampleList();
    final id = BazarStore.addToMoney(list);
    expect(id, isNotNull);
    final box = Hive.box<Expense>('expenses');
    expect(box.length, 1);
    final e = box.values.first;
    expect(e.amount, 1330);
    expect(e.title, contains('আজকের বাজার'));
    expect(e.category, 'food');
    // দ্বিতীয়বার যোগ হবে না।
    expect(BazarStore.addToMoney(list), isNull);
    expect(box.length, 1);
    // save/load-এর পরেও link থাকে।
    final reloaded =
        BazarStore.lists().firstWhere((l) => l.id == list.id);
    expect(reloaded.inMoney, isTrue);
  });

  test('দাম বদল ও ইতিহাস, নতুন পণ্য', () {
    final alu = BazarStore.products().firstWhere((p) => p.name == 'আলু');
    alu.price = 45;
    BazarStore.saveProduct(alu);
    expect(
        BazarStore.products().firstWhere((p) => p.name == 'আলু').price, 45);
    final history = BazarStore.priceHistory(alu.id);
    expect(history.map((h) => h.price), [40, 45]);

    final custom = BazarStore.addProduct(
      name: 'লাউশাক',
      price: 30,
      unit: 'পিস',
      icon: '🥬',
      category: 'সবজি',
    );
    expect(BazarStore.products().any((p) => p.id == custom.id), isTrue);
    BazarStore.deleteProduct(custom);
    expect(BazarStore.products().any((p) => p.id == custom.id), isFalse);
  });

  testWidgets('preview: বাজার মূল পর্দা (খাতা)', (tester) async {
    _sampleList();
    final old = BazarStore.newList(
        title: 'সাপ্তাহিক বাজার',
        date: DateTime.now().subtract(const Duration(days: 7)));
    old.items = _sampleList().items.take(4).toList();
    BazarStore.saveList(old);
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(const BazarHomeScreen()));
    await tester.pump(const Duration(milliseconds: 600));
    await expectLater(
      find.byType(BazarHomeScreen),
      matchesGoldenFile('goldens/bazar_home.png'),
    );
  });

  testWidgets('preview: তালিকার হিসাব (Glass)', (tester) async {
    final list = _sampleList();
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
        _app(BazarListScreen(listId: list.id), notebook: false));
    await tester.pump(const Duration(milliseconds: 600));
    await expectLater(
      find.byType(BazarListScreen),
      matchesGoldenFile('goldens/bazar_list.png'),
    );
  });

  testWidgets('preview: গাছ-বাছাই (খাতা) + tick', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(const BazarPickerScreen()));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('আলু'));
    await tester.tap(find.text('পেঁয়াজ'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('২টা বাছাই করা'), findsOneWidget);
    await expectLater(
      find.byType(BazarPickerScreen),
      matchesGoldenFile('goldens/bazar_tree.png'),
    );
  });

  testWidgets('ছোট পর্দায় overflow নয়', (tester) async {
    final list = _sampleList();
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(BazarListScreen(listId: list.id)));
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(_app(const BazarHomeScreen()));
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
  });
}
