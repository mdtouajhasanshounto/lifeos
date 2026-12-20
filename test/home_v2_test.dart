/// Home v2 layout (preview অনুযায়ী) সব theme pack-এ একই:
/// শুভেচ্ছা+নাম ছোট লাইন, বড় তারিখ, জায়গার pill, নামাজ hero কার্ড
/// (বিন্দু-আংটি + ওয়াক্ত সারি), অগ্রগতি আংটি + আমল bar, হিসাব
/// ৩ কলাম, আজকের কাজ সরল সারি। রঙ AppColors থেকে (dot-এ coral)।
/// Preview: flutter test --update-goldens test/home_v2_test.dart
/// তারপর goldens/home_v2_dot.png → your_files/home-v2-built-preview.png
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/models/expense.dart';
import 'package:lifeos/models/task.dart';
import 'package:lifeos/screens/dashboard_screen.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/tasbih_store.dart';
import 'package:lifeos/services/today_learn.dart';
import 'package:lifeos/services/user_name.dart';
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

/// Countdown-এর সেকেন্ড/কাঁটা প্রতি রানে বদলায়, তাই সামান্য pixel
/// পার্থক্য মাফ।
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

AppColors get _dotColors =>
    const DesignSettings(pack: DesignPack.dot)
        .effectiveColors(AppColors.obsidian);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  goldenFileComparator = _TolerantComparator(
    Uri.parse('test/home_v2_test.dart'),
  );

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('home_v2');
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
    await Hive.box('settings').put(UserName.key, 'শান্ত');
    // ফজর আদায় করা — আমলের হিসাবে ১।
    DeenStore.setSalah(DeenStore.dayKey(now), 'fajr', SalahMode.jamaat);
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
        title: 'ভিডিও স্ক্রিপ্ট শেষ করা',
        createdAt: now,
        deadline: DateTime(now.year, now.month, now.day, 21),
      ),
      Task(
        id: 't2',
        title: 'বাজারের তালিকা',
        createdAt: now,
        deadline: DateTime(now.year, now.month, now.day, 23, 59),
      ),
      Task(
        id: 't3',
        title: 'কুরআন তিলাওয়াত',
        createdAt: now,
        isCompleted: true,
        completedAt: now,
      ),
    ]);
    await Hive.box<Expense>('expenses').addAll([
      Expense(
        id: 'e1',
        title: 'বাজার',
        amount: 850,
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
        'total': 347,
      },
    ]);
    // আজকের শিক্ষা: আয়াত + দুআ শেষ, হাদিস + আরবি শব্দ বাকি (২/৪)।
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

  void size(WidgetTester tester, double width, double height) {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
  }

  Future<void> pumpHome(
    WidgetTester tester,
    AppColors colors, {
    ValueChanged<int>? onOpenTab,
  }) async {
    await tester.pumpWidget(_app(colors, onOpenTab: onOpenTab));
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  testWidgets('dot pack: Home v2 layout, আসল data', (tester) async {
    size(tester, 400, 920);
    int? openedTab;
    await pumpHome(tester, _dotColors, onOpenTab: (i) => openedTab = i);

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('home-dashboard')), findsOneWidget);
    // Header: শুভেচ্ছা+নাম ছোট এক লাইন, জায়গার pill, command।
    expect(find.text('আসসালামু আলাইকুম, শান্ত'), findsOneWidget);
    expect(find.byKey(const Key('home-place')), findsOneWidget);
    expect(find.text('মাগুরা'), findsOneWidget);
    expect(find.byKey(const Key('home-command')), findsOneWidget);
    // নামাজ hero: আংটি + ছয় সারি (সূর্যোদয়সহ), যোহর/জুমআ যেকোনো একটা।
    expect(find.text('নামাজ'), findsOneWidget);
    expect(find.byKey(const Key('home-prayer-circle')), findsOneWidget);
    for (final kind in ['fajr', 'sunrise', 'dhuhr', 'asr', 'maghrib', 'isha']) {
      expect(find.byKey(Key('mark-$kind')), findsOneWidget);
    }
    expect(find.text('ফজর'), findsWidgets);
    expect(find.text('সূর্যোদয়'), findsOneWidget);
    expect(
      find.text(DateTime.now().weekday == DateTime.friday ? 'জুমআ' : 'যোহর'),
      findsWidgets,
    );
    expect(find.text('সব দেখুন ›'), findsOneWidget);
    expect(find.textContaining('বাকি '), findsOneWidget); // আংটির মাঝে বড়
    // অগ্রগতি: কাজ ১/৩ (৩৩%), শিক্ষা ২/৪ (৫০%)।
    expect(find.text('আজকের অগ্রগতি'), findsOneWidget);
    expect(find.byKey(const Key('home-progress-tasks')), findsOneWidget);
    expect(find.byKey(const Key('home-progress-learn')), findsOneWidget);
    expect(find.text('৩৩%'), findsOneWidget);
    expect(find.text('কাজ ১/৩'), findsOneWidget);
    expect(find.text('৫০%'), findsOneWidget);
    expect(find.text('শিক্ষা ২/৪'), findsOneWidget);
    // আমল: নামাজ ১ + শিক্ষা ২ + কাজ ১ = ৪, মোট ৫+৪+৩ = ১২।
    expect(find.text('আজকের আমল'), findsOneWidget);
    expect(find.byKey(const Key('home-amal-bar')), findsOneWidget);
    expect(find.text('৪/১২'), findsOneWidget);
    // হিসাব ৩ কলাম: তসবিহ ৩৪৭ বার, দোয়া পড়ুন, খরচ ৮৫০ টাকা।
    expect(find.text('আজকের হিসাব'), findsOneWidget);
    expect(find.byKey(const Key('home-hisab-tasbih')), findsOneWidget);
    expect(find.text('তসবিহ'), findsOneWidget);
    expect(find.text('৩৪৭ বার'), findsOneWidget);
    expect(find.text('আজকের দোয়া'), findsOneWidget);
    expect(find.text('পড়ুন'), findsOneWidget);
    expect(find.text('আজকের খরচ'), findsOneWidget);
    expect(find.text('৮৫০ টাকা'), findsOneWidget);
    // আজকের কাজ তালিকা: আসল কাজ, শেষটায় কাটা দাগ। ListView lazy
    // বলে নিচের section scroll করলেই build হয় (lag fix)।
    await tester.drag(
      find.byKey(const Key('home-dashboard')),
      const Offset(0, -700),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('home-tasks-list')), findsOneWidget);
    expect(find.text('পুরোনো রিপোর্ট পাঠানো'), findsOneWidget);
    expect(find.text('মেয়াদ পেরিয়েছে'), findsOneWidget);
    expect(find.text('৯:০০'), findsOneWidget); // আজকের কাজের সময়
    expect(find.text('ভিডিও স্ক্রিপ্ট শেষ করা'), findsOneWidget);
    expect(find.text('বাজারের তালিকা'), findsOneWidget);
    final doneText = tester.widget<Text>(find.text('কুরআন তিলাওয়াত'));
    expect(doneText.style?.decoration, TextDecoration.lineThrough);

    // কাজের সারিতে চাপ দিলে কাজ tab।
    await tester.ensureVisible(find.byKey(const Key('home-task-row-1')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('home-task-row-1')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(openedTab, 1);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('dot pack: 320dp-তে overflow নয়', (tester) async {
    size(tester, 320, 740);
    await pumpHome(tester, _dotColors);
    expect(tester.takeException(), isNull);
    final circle = tester.getRect(find.byKey(const Key('home-prayer-circle')));
    expect(circle.right, lessThanOrEqualTo(320));
    // পুরো পর্দা scroll করে নিচ পর্যন্ত — কোথাও overflow নয়।
    for (var i = 0; i < 5; i++) {
      await tester.drag(
        find.byKey(const Key('home-dashboard')),
        const Offset(0, -500),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    }
    expect(find.byKey(const Key('home-tasks-list')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('নাম না থাকলে শুধু শুভেচ্ছা', (tester) async {
    size(tester, 400, 920);
    await tester.runAsync(() => Hive.box('settings').delete(UserName.key));
    await pumpHome(tester, _dotColors);
    expect(find.text('আসসালামু আলাইকুম'), findsOneWidget);
    expect(find.textContaining('শান্ত'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(
      () => Hive.box('settings').put(UserName.key, 'শান্ত'),
    );
  });

  testWidgets('ওয়াক্তে চাপে আদায় sheet আসল tracker-এ যায়', (tester) async {
    size(tester, 400, 920);
    await pumpHome(tester, _dotColors);
    final key = DeenStore.dayKey(DateTime.now());
    expect(DeenStore.dayLog(key)['asr']?.done ?? false, isFalse);
    await tester.ensureVisible(find.byKey(const Key('mark-asr')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('mark-asr')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('কীভাবে আদায় করেছেন'), findsOneWidget);
    await tester.tap(find.textContaining('আদায় করেছি — একা'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    expect(DeenStore.dayLog(key)['asr']?.done, isTrue);
    // পরের test-এর জন্য আগের অবস্থা ফেরাও।
    await tester.runAsync(() async {
      DeenStore.clearSalah(key, 'asr');
    });
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('সব pack-এ একই Home v2 layout (glass/notebook/friday/ramadan)', (
    tester,
  ) async {
    final packs = <String, AppColors>{
      'glass': AppColors.obsidian,
      'notebook': const DesignSettings(pack: DesignPack.notebook)
          .effectiveColors(AppColors.obsidian),
      'friday': FridayTheme.colors(AppColors.glass, FridayTheme.pairs.first),
      'ramadan': RamadanTheme.colors(AppColors.glass, RamadanTheme.pairs.first),
    };
    for (final entry in packs.entries) {
      size(tester, 320, 740);
      await pumpHome(tester, entry.value);
      expect(tester.takeException(), isNull, reason: entry.key);
      expect(find.byKey(const Key('home-dashboard')), findsOneWidget);
      expect(find.byKey(const Key('home-prayer-circle')), findsOneWidget);
      expect(find.byKey(const Key('home-progress-tasks')), findsOneWidget);
      expect(find.text('আসসালামু আলাইকুম, শান্ত'), findsOneWidget);
      // হিসাব নিচে — scroll করে দেখো, তারপর পুরো পর্দা overflow যাচাই।
      await tester.drag(
        find.byKey(const Key('home-dashboard')),
        const Offset(0, -450),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('৩৪৭ বার'), findsOneWidget);
      expect(find.text('৮৫০ টাকা'), findsOneWidget);
      for (var i = 0; i < 5; i++) {
        await tester.drag(
          find.byKey(const Key('home-dashboard')),
          const Offset(0, -500),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull, reason: entry.key);
      }
      expect(find.byKey(const Key('home-tasks-list')), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
    }
  });

  testWidgets('preview render: Home v2 কালো বিন্দু', (tester) async {
    size(tester, 400, 1400);
    await pumpHome(tester, _dotColors);
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/home_v2_dot.png'),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
