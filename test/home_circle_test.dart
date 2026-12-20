import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/models/expense.dart';
import 'package:lifeos/models/task.dart';
import 'package:lifeos/screens/dashboard_screen.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/theme/theme_pack.dart';
import 'package:lifeos/widgets/theme_engine_screen.dart';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    final bytes = await File(path).readAsBytes();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

Widget _app(AppColors colors) {
  final theme = AppTheme.build(colors).copyWith(
    textTheme: AppTheme.build(colors).textTheme
        .apply(fontFamily: 'HindSiliguri'),
  );
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: theme,
    builder: (context, child) => DefaultTextStyle.merge(
      style: const TextStyle(fontFamily: 'HindSiliguri'),
      child: child!,
    ),
    home: Scaffold(
      body: DashboardScreen(
        themeIndex: ValueNotifier<int>(0),
        onOpenTab: (_) {},
      ),
    ),
  );
}

/// Countdown-এর সেকেন্ড প্রতি রানে বদলায়, তাই সামান্য pixel পার্থক্য মাফ
/// (audit ধাপ ৬-এ countdown বড় হওয়ায় পার্থক্য ~০.৩%)।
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  goldenFileComparator = _TolerantComparator(
    Uri.parse('test/home_circle_test.dart'),
  );

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('home_circle');
    Hive.init(dir.path);
    Hive.registerAdapter(TaskAdapter());
    Hive.registerAdapter(ExpenseAdapter());
    await Hive.openBox<Task>('tasks');
    await Hive.openBox<Expense>('expenses');
    for (final box in [
      'settings',
      'deen_settings',
      'salah_log',
      'amal_log',
      'tasbih_session',
      'deen_meta',
      'content_data',
      'content_meta',
    ]) {
      await Hive.openBox(box);
    }
    DeenStore.savePlaceName('মাগুরা');
    DeenStore.saveNotifSettings(
      enabled: true,
      toggles: {for (final p in DeenStore.prayers) p: true},
    );
    await _loadFont('HindSiliguri', [
      'assets/fonts/HindSiliguri-Regular.ttf',
      'assets/fonts/HindSiliguri-Bold.ttf',
    ]);
    await _loadFont('MaterialIcons', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
  });

  // Hive write fake-async zone-এ আটকে যেতে পারে, তাই reset runAsync-এ।
  Future<void> reset(WidgetTester tester, {String pack = 'glass'}) async {
    await tester.runAsync(() async {
      await Hive.box('settings').put('design_pack', pack);
      await Hive.box('salah_log').clear();
    });
  }

  testWidgets('ছোট স্ক্রিনে circle-এর লেখা বাইরে যায় না, ৫ ওয়াক্ত আছে', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await reset(tester);

    await tester.pumpWidget(_app(AppColors.minimalWhite));
    await tester.pump(const Duration(milliseconds: 600));

    expect(tester.takeException(), isNull);
    final circle = tester.getRect(find.byKey(const Key('prayer-circle')));
    final text = tester.getRect(find.byKey(const Key('prayer-circle-text')));
    // লেখার পুরো block ring-এর ভেতরের নিরাপদ জায়গায়।
    expect(text.left, greaterThan(circle.left + circle.width * 0.15));
    expect(text.right, lessThan(circle.right - circle.width * 0.15));
    expect(text.top, greaterThan(circle.top + circle.height * 0.15));
    expect(text.bottom, lessThan(circle.bottom - circle.height * 0.15));

    for (final kind in ['fajr', 'dhuhr', 'asr', 'maghrib', 'isha']) {
      expect(find.byKey(Key('mark-$kind')), findsOneWidget);
    }
    expect(find.text('ফজর'), findsWidgets);
    // ছোট arc-এর মাঝখানেও চলতি ওয়াক্তের নাম থাকে, তাই একই নাম
    // সারিতেও থাকতে পারে (audit ধাপ ৬)।
    expect(find.text('ইশা'), findsWidgets);
    expect(find.textContaining('সূর্যোদয়'), findsWidgets);
    expect(find.textContaining('সূর্যাস্ত'), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('preview render: গ্লাস হালকা', (tester) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await reset(tester);
    await tester.pumpWidget(_app(AppColors.minimalWhite));
    await tester.pump(const Duration(milliseconds: 700));
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/home_circle_glass.png'),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('preview render: গাঢ়', (tester) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await reset(tester);
    await tester.pumpWidget(_app(AppColors.obsidian));
    await tester.pump(const Duration(milliseconds: 700));
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/home_circle_dark.png'),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('preview render: খাতা', (tester) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await reset(tester, pack: 'notebook');
    final colors = const DesignSettings(pack: DesignPack.notebook)
        .effectiveColors(AppColors.obsidian);
    await tester.pumpWidget(_app(colors));
    await tester.pump(const Duration(milliseconds: 700));
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/home_circle_notebook.png'),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Theme Engine থেকে Design Pack বদলানো যায়', (tester) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await reset(tester);

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.build(AppColors.obsidian),
        home: Scaffold(
          body: ThemeEngineScreen(themeIndex: ValueNotifier<int>(0)),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byKey(const Key('pack-glass')), findsOneWidget);
    expect(find.byKey(const Key('pack-notebook')), findsOneWidget);
    expect(Hive.box('settings').get('design_pack'), 'glass');

    await tester.tap(find.byKey(const Key('pack-notebook')));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 300));
    expect(Hive.box('settings').get('design_pack'), 'notebook');
    // Settings-এর একই পছন্দ — DesignSettings.read-এও মিলবে।
    expect(DesignSettings.read(Hive.box('settings')).pack, DesignPack.notebook);

    await tester.tap(find.byKey(const Key('pack-glass')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(Hive.box('settings').get('design_pack'), 'glass');

    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('গোল বোতামে নামাজ mark ও unmark আসল tracker-এ যায়', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(_app(AppColors.obsidian));
    await tester.pump(const Duration(milliseconds: 600));

    final key = DeenStore.dayKey(DateTime.now());
    expect(DeenStore.dayLog(key)['fajr']?.done ?? false, isFalse);

    await tester.ensureVisible(find.byKey(const Key('mark-fajr')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('mark-fajr')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('কীভাবে আদায় করেছেন'), findsOneWidget);
    await tester.tap(find.textContaining('আদায় করেছি — একা'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    expect(DeenStore.dayLog(key)['fajr']?.done, isTrue);
    expect(DeenStore.dayLog(key)['fajr']?.mode, SalahMode.alone);

    await tester.tap(find.byKey(const Key('mark-fajr')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(find.text('চিহ্ন মুছুন'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    expect(DeenStore.dayLog(key)['fajr']?.done ?? false, isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
