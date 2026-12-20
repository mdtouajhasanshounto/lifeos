import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/bazar_screen.dart';
import 'package:lifeos/services/bazar.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/theme/theme_pack.dart';

Future<void> _loadFont() async {
  final loader = FontLoader('HindSiliguri');
  for (final path in [
    'assets/fonts/HindSiliguri-Regular.ttf',
    'assets/fonts/HindSiliguri-Bold.ttf',
  ]) {
    if (!File(path).existsSync()) continue;
    final bytes = await File(path).readAsBytes();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

Widget _app(Widget home) {
  final colors =
      DesignSettings(pack: DesignPack.notebook).effectiveColors(
    AppColors.themes[0],
  );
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
    final dir = await Directory.systemTemp.createTemp('bazar_migration');
    Hive.init(dir.path);
    for (final box in [
      'settings',
      'bazar',
      'shopping_list',
      'prices',
      'inventory',
    ]) {
      if (!Hive.isBoxOpen(box)) await Hive.openBox(box);
    }
    await _loadFont();
  });

  setUp(() async {
    for (final box in ['bazar', 'shopping_list', 'prices', 'inventory']) {
      await Hive.box(box).clear();
    }
  });

  // Hive box-এ লেখা memory-তে সঙ্গে সঙ্গে দেখা যায়; widget test-এর
  // fake-async-এ await আটকে যায় বলে এখানে await নয়।
  void seedLegacy() {
    final t1 = DateTime(2026, 12, 1).millisecondsSinceEpoch;
    final t2 = DateTime(2026, 12, 10).millisecondsSinceEpoch;
    Hive.box('prices').addAll([
      {
        'id': 'p1', 'item': 'আলু', 'qty': 1, 'unit': 'কেজি',
        'total': 50, 'time': t1, 'src': '',
      },
      {
        'id': 'p2', 'item': 'আলু', 'qty': 2, 'unit': 'কেজি',
        'total': 120, 'time': t2, 'src': '',
      },
      {
        'id': 'p3', 'item': 'ডিম', 'qty': 1, 'unit': 'হালি',
        'total': 55, 'time': t1, 'src': '',
      },
      // ১২টা = ১৮০৳ → হালি (৪টা) = ৬০৳, একক বদলে আসা উচিত।
      {
        'id': 'p4', 'item': 'ডিম', 'qty': 12, 'unit': 'টা',
        'total': 180, 'time': t2, 'src': '',
      },
      {
        'id': 'p5', 'item': 'লাউশাক', 'qty': 1, 'unit': 'পিস',
        'total': 30, 'time': t2, 'src': '',
      },
      // প্যাকেট → কেজি বদলানো যায় না, বাদ যাবে (পুরোনো box-এ থাকবে)।
      {
        'id': 'p6', 'item': 'চাল', 'qty': 1, 'unit': 'প্যাকেট',
        'total': 300, 'time': t2, 'src': '',
      },
    ]);
    Hive.box('shopping_list').addAll([
      {
        'id': 's1', 'name': 'আলু', 'qty': 2, 'unit': 'কেজি',
        'done': false, 'addedAt': t2,
      },
      {
        'id': 's2', 'name': 'ডিম', 'qty': 1, 'unit': 'হালি',
        'done': true, 'addedAt': t1,
      },
      {
        'id': 's3', 'name': 'লাউশাক', 'qty': 3, 'unit': 'পিস',
        'done': false, 'addedAt': t2,
      },
    ]);
    Hive.box('inventory').addAll([
      {'id': 'i1', 'name': 'ডিম', 'stock': 1, 'unit': 'টা', 'updatedAt': t2},
      {'id': 'i2', 'name': 'চাল', 'stock': 5, 'unit': 'কেজি', 'updatedAt': t2},
      {
        'id': 'i3', 'name': 'সয়াবিন তেল', 'stock': 0, 'unit': 'লিটার',
        'updatedAt': t2,
      },
    ]);
  }

  test('migration: shopping একবার, দামের ইতিহাস merge, পুরোনো box অক্ষত',
      () async {
    seedLegacy();
    final result = BazarStore.migrateLegacy(now: DateTime(2026, 12, 20));
    expect(result.shoppingImported, isTrue);
    expect(result.shoppingItems, 3);
    expect(result.priceEntries, 5);
    expect(result.priceSkipped, 1);
    expect(result.inventoryLow, 2);

    // পুরোনো data মোছা হয়নি।
    expect(Hive.box('shopping_list').length, 3);
    expect(Hive.box('prices').length, 6);
    expect(Hive.box('inventory').length, 3);

    final lists = BazarStore.lists();
    expect(lists.length, 1);
    final list = lists.first;
    expect(list.id, BazarStore.legacyShoppingListId);
    expect(list.title, 'পুরোনো কেনাকাটার তালিকা');
    expect(list.items.length, 3);
    expect(list.boughtCount, 1);
    final alu = list.items.firstWhere((i) => i.name == 'আলু');
    expect(alu.qty, 2);
    expect(alu.price, 60); // সবচেয়ে নতুন দাম
    final dim = list.items.firstWhere((i) => i.name == 'ডিম');
    expect(dim.bought, isTrue);
    expect(dim.price, 60);

    // দামের ইতিহাস পণ্যের এককে বদলে এসেছে, বর্তমান দাম হালনাগাদ।
    final aluProduct =
        BazarStore.products().firstWhere((p) => p.name == 'আলু');
    expect(aluProduct.price, 60);
    expect(BazarStore.priceHistory(aluProduct.id).map((h) => h.price),
        [50, 60]);
    final dimProduct =
        BazarStore.products().firstWhere((p) => p.name == 'ডিম');
    expect(BazarStore.priceHistory(dimProduct.id).map((h) => h.price),
        [55, 60]);
    // বাজারে ছিল না এমন পণ্য custom হয়ে এসেছে।
    final laushak =
        BazarStore.products().firstWhere((p) => p.name == 'লাউশাক');
    expect(laushak.custom, isTrue);
    expect(laushak.price, 30);
    // একক বদলানো যায়নি বলে চালের ইতিহাসে কিছু ওঠেনি।
    final chal = BazarStore.products().firstWhere((p) => p.name == 'চাল');
    expect(BazarStore.priceHistory(chal.id), isEmpty);

    // দ্বিতীয়বার: shopping আবার নয়, দামও দুবার নয়।
    final again = BazarStore.migrateLegacy(now: DateTime(2026, 12, 21));
    expect(again.shoppingImported, isFalse);
    expect(again.priceEntries, 0);
    expect(BazarStore.lists().length, 1);
    expect(BazarStore.priceHistory(aluProduct.id).length, 2);

    // নোট থেকে নতুন দাম এলে পরের merge-এ সেটা ওঠে।
    await Hive.box('prices').add({
      'id': 'p7', 'item': 'আলু', 'qty': 1, 'unit': 'কেজি', 'total': 70,
      'time': DateTime(2026, 12, 19).millisecondsSinceEpoch, 'src': 'note-1',
    });
    final merged = BazarStore.migrateLegacy(now: DateTime(2026, 12, 21));
    expect(merged.priceEntries, 1);
    expect(
        BazarStore.products().firstWhere((p) => p.name == 'আলু').price, 70);
    expect(BazarStore.priceHistory(aluProduct.id).map((h) => h.price),
        [50, 60, 70]);
  });

  test('migration: পুরোনো data খালি হলে তালিকা বানায় না, flag বসে', () async {
    final result = BazarStore.migrateLegacy(now: DateTime(2026, 12, 20));
    expect(result.shoppingImported, isTrue);
    expect(result.shoppingItems, 0);
    expect(BazarStore.lists(), isEmpty);
    // flag বসার পর পুরোনো box-এ কিছু এলেও আবার আমদানি হয় না।
    await Hive.box('shopping_list').add({
      'id': 's9', 'name': 'আলু', 'qty': 1, 'unit': 'কেজি', 'done': false,
      'addedAt': DateTime(2026, 12, 20).millisecondsSinceEpoch,
    });
    final again = BazarStore.migrateLegacy(now: DateTime(2026, 12, 21));
    expect(again.shoppingImported, isFalse);
    expect(BazarStore.lists(), isEmpty);
  });

  test('স্টক: কম-স্টক চেনা, বাজার তালিকায় যোগ, +/−', () async {
    seedLegacy();
    BazarStore.migrateLegacy(now: DateTime(2026, 12, 20));
    expect(BazarStore.isLowStock(1, 'টা'), isTrue);
    expect(BazarStore.isLowStock(2, 'টা'), isFalse);
    expect(BazarStore.isLowStock(0.5, 'কেজি'), isTrue);
    expect(BazarStore.isLowStock(5, 'কেজি'), isFalse);
    expect(BazarStore.isLowStock(0, 'লিটার'), isTrue);

    final stock = BazarStore.stockItems();
    expect(stock.length, 3);
    expect(stock.first.low, isTrue); // কম-স্টক আগে

    final now = DateTime(2026, 12, 20, 10);
    final list =
        BazarStore.addStockItemToBazar(name: 'ডিম', unit: 'টা', now: now);
    expect(list.title, 'স্টক থেকে বাজার');
    expect(list.items.length, 1);
    expect(list.items.first.name, 'ডিম');
    expect(list.items.first.unit, 'হালি'); // পণ্যের একক
    // আবার যোগ করলে একই তালিকায় পরিমাণ বাড়ে, নতুন তালিকা নয়।
    final again =
        BazarStore.addStockItemToBazar(name: 'ডিম', unit: 'টা', now: now);
    expect(again.id, list.id);
    expect(again.items.length, 1);
    expect(again.items.first.qty, 2);

    final dimStock = stock.firstWhere((s) => s.name == 'ডিম');
    BazarStore.setStock(dimStock.key, dimStock.stock + 11);
    expect(
        BazarStore.stockItems().firstWhere((s) => s.name == 'ডিম').stock, 12);
    // পুরোনো inventory box-এই বদলেছে, data হারায়নি।
    expect(Hive.box('inventory').length, 3);
  });

  testWidgets('preview: বাজার পর্দায় স্টক অংশ (খাতা)', (tester) async {
    seedLegacy();
    BazarStore.migrateLegacy(now: DateTime(2026, 12, 20));
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(const BazarHomeScreen()));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('স্টক'), findsOneWidget);
    expect(find.text('🛒 তালিকায়'), findsWidgets);
    expect(find.text('পুরোনো কেনাকাটার তালিকা'), findsOneWidget);
    await expectLater(
      find.byType(BazarHomeScreen),
      matchesGoldenFile('goldens/bazar_stock.png'),
    );
    // কম-স্টক থেকে তালিকায় যোগ করা যায়।
    await tester.tap(find.text('🛒 তালিকায়').first);
    await tester.pump(const Duration(milliseconds: 600));
    expect(
      BazarStore.lists().any((l) => l.title == 'স্টক থেকে বাজার'),
      isTrue,
    );
  });
}
