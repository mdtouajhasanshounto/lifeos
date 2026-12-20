import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lifeos/models/expense.dart';
import 'package:lifeos/models/note.dart';
import 'package:lifeos/models/task.dart';
import 'package:lifeos/screens/debts_screen.dart';
import 'package:lifeos/screens/money_screen.dart';
import 'package:lifeos/services/bazar.dart';
import 'package:lifeos/services/debt_store.dart';
import 'package:lifeos/services/money_intel.dart';
import 'package:lifeos/services/money_quick_parse.dart';
import 'package:lifeos/theme/app_theme.dart';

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
    await initializeDateFormatting('bn');
    final dir = await Directory.systemTemp.createTemp('money_redesign');
    Hive.init(dir.path);
    Hive.registerAdapter(ExpenseAdapter());
    Hive.registerAdapter(TaskAdapter());
    Hive.registerAdapter(NoteAdapter());
    await Hive.openBox<Expense>('expenses');
    await Hive.openBox<Task>('tasks');
    await Hive.openBox<Note>('notes');
    for (final b in [
      'money_settings',
      'debts',
      'shopping_list',
      'bazar',
      'inventory',
      'prices',
      'settings',
    ]) {
      await Hive.openBox(b);
    }

    final now = DateTime.now();
    await Hive.box<Expense>('expenses').addAll([
      Expense(
        id: 'e1',
        title: 'দুপুরের খাবার',
        amount: 250,
        category: 'food',
        date: now,
      ),
      Expense(
        id: 'e2',
        title: 'বাস ভাড়া',
        amount: 200,
        category: 'transport',
        date: now,
      ),
      Expense(
        id: 'e3',
        title: 'বাজার',
        amount: 1200,
        category: 'food',
        date: now.subtract(const Duration(days: 1)),
      ),
      Expense(
        id: 'i1',
        title: 'বেতন',
        amount: 25000,
        category: 'other',
        date: now,
        isIncome: true,
      ),
    ]);
    MoneyIntel.saveBudgets(Hive.box('money_settings'), {
      'food': 3000,
      'transport': 1000,
    });
    DebtStore.upsert(
      Debt(
        id: 'd1',
        name: 'রহিম',
        amount: 5000,
        kind: DebtKind.lent,
        date: now,
      ),
    );
    DebtStore.upsert(
      Debt(
        id: 'd2',
        name: 'করিম',
        amount: 2000,
        kind: DebtKind.borrowed,
        date: now,
      ),
    );
    DebtStore.upsert(
      Debt(
        id: 'd3',
        name: 'পুরনো',
        amount: 999,
        kind: DebtKind.lent,
        date: now,
        settled: true,
      ),
    );
    // বাজার তালিকায় ২টা বাকি — অর্থ পর্দার ছোট কার্ডে দেখায়।
    final bazarList = BazarStore.newList(title: 'আজকের বাজার');
    bazarList.items = [
      BazarItem(
        productId: 'seed-chal', name: 'চাল', icon: '🍚', category: 'মুদি',
        unit: 'কেজি', qty: 2, price: 65,
      ),
      BazarItem(
        productId: 'seed-dim', name: 'ডিম', icon: '🥚', category: 'মাছ-মাংস',
        unit: 'ডজন', qty: 1, price: 150,
      ),
    ];
    BazarStore.saveList(bazarList);

    await _loadFont('Roboto', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/Roboto-Bold.ttf',
    ]);
    await _loadFont('MaterialIcons', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
    await _loadFont('HindSiliguri', [
      '/usr/share/fonts/truetype/noto/NotoSansBengali-Regular.ttf',
      '/usr/share/fonts/truetype/noto/NotoSansBengali-Bold.ttf',
    ]);
    await _loadFont('NotoColorEmoji', [
      '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf',
    ]);
  });

  test('মাসের যোগফল ও বাজেট progress', () {
    final box = Hive.box<Expense>('expenses');
    final month = MoneyIntel.inMonth(box, DateTime.now());
    expect(MoneyIntel.spendOf(month), 1650);
    expect(MoneyIntel.incomeOf(month), 25000);
    final budgets = MoneyIntel.budgets(Hive.box('money_settings'));
    final total = budgets.values.fold<double>(0, (a, b) => a + b);
    expect(total, 4000);
    expect((1650 / total * 100).round(), 41);
    final cats = MoneyIntel.categoryTotals(month);
    expect(cats.first.category, 'food');
    expect(cats.first.total, 1450);
  });

  test('ঝটপট parser: বাংলা সংখ্যা, শেষে/শুরুতে টাকা, category', () {
    final a = MoneyQuickParse.parse('বাস ভাড়া ২০০')!;
    expect(a.title, 'বাস ভাড়া');
    expect(a.amount, 200);
    expect(a.category, 'transport');

    final b = MoneyQuickParse.parse('বাজার ৫০০ টাকা')!;
    expect(b.amount, 500);
    expect(b.category, 'food');

    final c = MoneyQuickParse.parse('120 tk lunch')!;
    expect(c.amount, 120);
    expect(c.category, 'food');

    final d = MoneyQuickParse.parse('খরচ 300 ওষুধ')!;
    expect(d.amount, 300);

    expect(MoneyQuickParse.parse('শুধু কথা'), isNull);
    expect(MoneyQuickParse.parse(''), isNull);
  });

  test('দেনা-পাওনা হিসাব: settled বাদ', () {
    final open = DebtStore.all().where((d) => !d.settled).toList();
    final lent = open.where((d) => d.isLent).fold(0.0, (s, d) => s + d.amount);
    final borrowed = open
        .where((d) => !d.isLent)
        .fold(0.0, (s, d) => s + d.amount);
    expect(lent, 5000);
    expect(borrowed, 2000);
    expect(lent - borrowed, 3000);
  });

  testWidgets('preview: সারাংশ + দেনা-পাওনা', (tester) async {
    tester.view.physicalSize = const Size(880, 920);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    Widget panel(String heading, Widget child) => Expanded(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              heading,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: child,
              ),
            ),
          ],
        ),
      ),
    );

    final base = AppTheme.build(AppColors.obsidian);
    final theme = base.copyWith(
      textTheme: base.textTheme.apply(
        fontFamily: 'HindSiliguri',
        fontFamilyFallback: const ['NotoColorEmoji'],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          backgroundColor: const Color(0xFF0B1026),
          body: Row(
            children: [
              panel('অর্থ — সারাংশ', const MoneyScreen()),
              panel(
                'দেনা-পাওনা',
                const Scaffold(body: DebtsScreen(embedded: true)),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 700));

    // সব tab chip আছে কিনা (scroll করে শেষেরগুলোও)।
    expect(find.text('সারাংশ'), findsWidgets);
    expect(find.text('দেনা-পাওনা'), findsWidgets);
    expect(find.text('এই মাসে মোট খরচ'), findsOneWidget);

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/money_preview.png'),
    );
  });
}
