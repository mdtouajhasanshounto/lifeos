/// Golden preview + আচরণ test: মূল পর্দা Home v2 layout সব pack-এ।
/// নামাজ hero কার্ড, অগ্রগতি আংটি, হিসাব ৩ কলাম, আজকের কাজ সারি
/// (Glass/খাতা pack, Friday/রমজান রঙে overflow যাচাই)।
/// চালান: flutter test --update-goldens test/audit_step6_preview_test.dart
/// তারপর goldens/audit_step6_*.png → ~/workspace/your_files/audit-step6-*.png
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/models/expense.dart';
import 'package:lifeos/models/task.dart';
import 'package:lifeos/screens/dashboard_screen.dart';
import 'package:lifeos/screens/deen/learn_screen.dart';
import 'package:lifeos/screens/deen/salah_screen.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/dua_recommender.dart';
import 'package:lifeos/services/tasbih_store.dart';
import 'package:lifeos/services/today_learn.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/theme/friday_theme.dart';
import 'package:lifeos/theme/ramadan_theme.dart';
import 'package:lifeos/theme/theme_pack.dart';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    final file = File(path);
    if (!file.existsSync()) continue;
    final bytes = await file.readAsBytes();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

/// Countdown-এর সেকেন্ড প্রতি রানে বদলায়, তাই সামান্য pixel পার্থক্য মাফ।
class _TolerantComparator extends LocalFileComparator {
  _TolerantComparator(super.testFile);

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final result = await GoldenFileComparator.compareLists(
      imageBytes,
      await getGoldenBytes(golden),
    );
    if (!result.passed && result.diffPercent <= 0.01) return true;
    if (!result.passed) {
      throw FlutterError(await generateFailureOutput(result, golden, basedir));
    }
    return result.passed;
  }
}

Widget _app(AppColors colors, {ValueChanged<int>? onOpenTab}) {
  final base = AppTheme.build(colors);
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: base.copyWith(
      textTheme: base.textTheme.apply(
        fontFamily: 'HindSiliguri',
        fontFamilyFallback: const ['Roboto'],
      ),
    ),
    builder: (context, child) => DefaultTextStyle.merge(
      style: const TextStyle(fontFamily: 'HindSiliguri'),
      child: child!,
    ),
    home: Scaffold(
      body: DashboardScreen(
        themeIndex: ValueNotifier<int>(0),
        onOpenTab: onOpenTab ?? (_) {},
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  goldenFileComparator = _TolerantComparator(
    Uri.parse('test/audit_step6_preview_test.dart'),
  );

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('audit_step6');
    Hive.init(dir.path);
    Hive.registerAdapter(TaskAdapter());
    Hive.registerAdapter(ExpenseAdapter());
    await Hive.openBox<Task>('tasks');
    await Hive.openBox<Expense>('expenses');
    for (final box in [
      'settings',
      'money_settings',
      'deen_settings',
      'salah_log',
      'amal_log',
      'amal_routines',
      'tasbih_session',
      'deen_meta',
      'memorization',
      'deen_arabic',
      'deen_review',
      'content_data',
      'content_meta',
    ]) {
      await Hive.openBox(box);
    }

    final now = DateTime.now();
    DeenStore.savePlaceName('মাগুরা');
    DeenStore.saveNotifSettings(
      enabled: true,
      toggles: {for (final p in DeenStore.prayers) p: true},
    );
    await Hive.box<Task>('tasks').addAll([
      Task(
        id: 't-overdue',
        title: 'পুরোনো রিপোর্ট পাঠানো',
        createdAt: now.subtract(const Duration(days: 2)),
        deadline: DateTime(now.year, now.month, now.day - 1, 18),
        priority: 2,
      ),
      Task(
        id: 't1',
        title: 'ভিডিও স্ক্রিপ্ট লেখা',
        createdAt: now,
        deadline: DateTime(now.year, now.month, now.day, 21),
      ),
      Task(
        id: 't2',
        title: 'বাজার করা',
        createdAt: now,
        deadline: DateTime(now.year, now.month, now.day, 23, 59),
      ),
      Task(
        id: 't3',
        title: 'সকালের পড়া',
        createdAt: now,
        isCompleted: true,
        completedAt: now,
      ),
    ]);
    await Hive.box<Expense>('expenses').addAll([
      Expense(
        id: 'e1',
        title: 'বাজার',
        amount: 450,
        category: 'food',
        date: now,
      ),
      Expense(
        id: 'e2',
        title: 'বাস ভাড়া',
        amount: 2550,
        category: 'transport',
        date: DateTime(now.year, now.month, 1),
      ),
    ]);
    await Hive.box('money_settings').put('budgets', {'food': 10000.0});
    await Hive.box('tasbih_session').put('migratedV2', true);
    await Hive.box('tasbih_session').put('history', [
      {
        'date': TasbihStore.dayKey(now),
        'counterId': 'c1',
        'name': 'সুবহানাল্লাহ',
        'total': 330,
      },
    ]);
    // আজকের শিক্ষা: আয়াত + দুআ শেষ, হাদিস + আরবি শব্দ বাকি।
    await Hive.box('deen_meta').put('today_learn', {
      TodayLearn.dayKey(now): {
        'done': ['ayah', 'dua'],
        'at': now.millisecondsSinceEpoch,
      },
    });
    await Hive.box('content_data').put(
      'dua.json',
      jsonEncode({
        'duas': [
          {
            'id': 'dua_auzu_ham',
            'section': 'বিপদ ও দুশ্চিন্তা',
            'type': 'hadith',
            'arabic':
                'اللَّهُمَّ إِنِّي أَعُوذُ بِكَ مِنَ الْهَمِّ وَالْحَزَنِ',
            'transliteration': '',
            'bangla': 'হে আল্লাহ! দুশ্চিন্তা ও বিষণ্ণতা থেকে আশ্রয় চাই।',
            'source': 'সহিহ বুখারি ৬৩৬৯',
            'authenticity': 'sahih',
          },
        ],
      }),
    );

    // দুআ সুপারিশের cache আসল async zone-এ গরম করে রাখো — নইলে
    // fake-async test-এ দ্বিতীয়বার future আটকে 'লোড হচ্ছে…' থাকে।
    await DuaRecommender.today();

    await _loadFont('Roboto', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/Roboto-Bold.ttf',
    ]);
    await _loadFont('MaterialIcons', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
    await _loadFont('HindSiliguri', [
      'assets/fonts/HindSiliguri-Regular.ttf',
      'assets/fonts/HindSiliguri-Bold.ttf',
    ]);
    await _loadFont('ScheherazadeNew', [
      'assets/fonts/ScheherazadeNew-Regular.ttf',
    ]);
    await _loadFont('NotoSerifBengali', [
      'assets/fonts/NotoSerifBengali-Regular.ttf',
      'assets/fonts/NotoSerifBengali-Bold.ttf',
    ]);
  });

  void size(WidgetTester tester, [double width = 400, double height = 920]) {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
  }

  Future<void> pumpHome(WidgetTester tester, AppColors colors) async {
    await tester.pumpWidget(_app(colors));
    // DuaRecommender-এর আসল async load শেষ হতে দাও (preview-তে
    // 'লোড হচ্ছে…' যেন না থাকে)।
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  void expectDashboardContent() {
    // নামাজ hero: আংটি + ছয় ওয়াক্তের সারি (সূর্যোদয়সহ)।
    expect(find.byKey(const Key('home-prayer-circle')), findsOneWidget);
    for (final kind in ['fajr', 'sunrise', 'dhuhr', 'asr', 'maghrib', 'isha']) {
      expect(find.byKey(Key('mark-$kind')), findsOneWidget);
    }
    expect(find.text('সব দেখুন ›'), findsOneWidget);
    // অগ্রগতি: কাজ ১/৩, শিক্ষা ২/৪ আংটি + আমল bar।
    expect(find.text('আজকের অগ্রগতি'), findsOneWidget);
    expect(find.text('কাজ ১/৩'), findsOneWidget);
    expect(find.text('শিক্ষা ২/৪'), findsOneWidget);
    expect(find.byKey(const Key('home-amal-bar')), findsOneWidget);
    // হিসাব ৩ কলাম: তসবিহ/দোয়া/খরচ।
    expect(find.text('আজকের হিসাব'), findsOneWidget);
    expect(find.text('তসবিহ'), findsOneWidget);
    expect(find.text('৩৩০ বার'), findsOneWidget);
    expect(find.text('আজকের দোয়া'), findsOneWidget);
    expect(find.text('পড়ুন'), findsOneWidget);
    expect(find.text('আজকের খরচ'), findsOneWidget);
    expect(find.text('৪৫০ টাকা'), findsOneWidget);
  }

  testWidgets('preview: মূল পর্দা Glass pack', (tester) async {
    size(tester);
    await pumpHome(tester, AppColors.obsidian);
    expect(tester.takeException(), isNull);
    expectDashboardContent();
    // নামাজ hero আংটি কার্ডের বাঁয়ে বড় (preview অনুযায়ী)।
    final arc = tester.getRect(find.byKey(const Key('home-prayer-circle')));
    expect(arc.width, greaterThan(110));
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/audit_step6_glass.png'),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('preview: মূল পর্দা খাতা pack', (tester) async {
    size(tester);
    final notebook = const DesignSettings(pack: DesignPack.notebook)
        .effectiveColors(AppColors.obsidian);
    await pumpHome(tester, notebook);
    expect(tester.takeException(), isNull);
    expectDashboardContent();
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/audit_step6_notebook.png'),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (name, colors) in <(String, AppColors)>[
    ('Friday', FridayTheme.colors(AppColors.glass, FridayTheme.pairs.first)),
    ('রমজান', RamadanTheme.colors(AppColors.glass, RamadanTheme.pairs.first)),
  ]) {
    testWidgets('ছোট পর্দায় overflow নয় ($name, 320dp)', (tester) async {
      size(tester, 320, 640);
      await pumpHome(tester, colors);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(find.text('আজকের অগ্রগতি'), 200);
      expect(find.text('আজকের অগ্রগতি'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('আজকের খরচ'), 200);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('চাপ: কাজ tab, খরচ tab, শিক্ষা পর্দা, নামাজ পর্দা', (
    tester,
  ) async {
    size(tester);
    final openedTabs = <int>[];
    await tester.pumpWidget(
      _app(AppColors.obsidian, onOpenTab: openedTabs.add),
    );
    await tester.pump(const Duration(milliseconds: 700));

    await tester.ensureVisible(find.byKey(const Key('home-progress-tasks')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byKey(const Key('home-progress-tasks')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(openedTabs, [1]);

    await tester.ensureVisible(find.byKey(const Key('home-hisab-expense')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byKey(const Key('home-hisab-expense')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(openedTabs, [1, 3]);

    await tester.ensureVisible(find.byKey(const Key('home-progress-learn')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byKey(const Key('home-progress-learn')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(LearnScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byIcon(Icons.arrow_back_rounded).first);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    // নামাজ hero আংটিতে চাপ দিলে নামাজ পর্দা।
    await tester.ensureVisible(find.byKey(const Key('home-prayer-circle')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byKey(const Key('home-prayer-circle')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(SalahScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
