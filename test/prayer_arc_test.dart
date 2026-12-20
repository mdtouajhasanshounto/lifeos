import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/salah_screen.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/theme/app_theme.dart';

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
    home: const Scaffold(body: SalahScreen()),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('prayer_arc');
    Hive.init(dir.path);
    for (final box in [
      'settings',
      'deen_settings',
      'salah_log',
      'amal_log',
      'tasbih_session',
      'deen_meta',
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

  Future<void> reset(WidgetTester tester, {String pack = 'glass'}) async {
    await tester.runAsync(() async {
      await Hive.box('settings').put('design_pack', pack);
      await Hive.box('salah_log').clear();
    });
  }

  testWidgets('ছোট স্ক্রিনে arc-এর লেখা ভেতরে, strip ও option দেখা যায়', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await reset(tester);

    await tester.pumpWidget(_app(AppColors.minimalWhite));
    await tester.pump(const Duration(milliseconds: 1000));

    expect(tester.takeException(), isNull);
    final arc = tester.getRect(find.byKey(const Key('prayer-arc')));
    final text = tester.getRect(find.byKey(const Key('prayer-arc-text')));
    expect(text.left, greaterThan(arc.left + arc.width * 0.15));
    expect(text.right, lessThan(arc.right - arc.width * 0.15));
    expect(text.top, greaterThan(arc.top));
    expect(text.bottom, lessThan(arc.bottom));

    // নিষিদ্ধ/মাকরুহ + রমজানের context strip এক পর্দাতেই।
    expect(find.byKey(const Key('salah-context-strip')), findsOneWidget);
    expect(find.textContaining('নিষিদ্ধ/মাকরুহ'), findsWidgets);
    expect(find.textContaining('রমজান'), findsWidgets);

    // Fixed option সারি scroll ছাড়া।
    expect(find.byKey(const Key('salah-options')), findsOneWidget);
    for (final label in [
      'অ্যালার্ম',
      'ক্যালেন্ডার',
      'তাসবিহ',
      'ইতিহাস',
      'সেটিংস',
    ]) {
      expect(find.byKey(Key('salah-option-$label')), findsOneWidget);
    }
    for (final kind in ['fajr', 'dhuhr', 'asr', 'maghrib', 'isha']) {
      expect(find.byKey(Key('salah-mark-$kind')), findsOneWidget);
    }

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('strip-এ চাপলে নিষিদ্ধ ও রমজানের পুরো তালিকার sheet খোলে', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await reset(tester);

    await tester.pumpWidget(_app(AppColors.minimalWhite));
    await tester.pump(const Duration(milliseconds: 1000));

    await tester.tap(find.byKey(const Key('salah-context-strip')));
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.byKey(const Key('salah-more-sheet')), findsOneWidget);
    expect(find.textContaining('নিষিদ্ধ/মাকরুহ সময় (আজ)'), findsOneWidget);
    expect(find.textContaining('সূর্যোদয়ের সময়'), findsOneWidget);
    expect(find.textContaining('দ্বিপ্রহর'), findsWidgets);
    expect(find.textContaining('সূর্যাস্তের আগে'), findsWidgets);
    expect(find.textContaining('রমজান'), findsWidgets);
    expect(find.textContaining('সেহরি'), findsWidgets);
    expect(find.textContaining('ইফতার'), findsWidgets);
    expect(find.text('১ রমজান'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('গোল বোতামে mark আসল tracker-এ যায়', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await reset(tester);

    await tester.pumpWidget(_app(AppColors.obsidian));
    await tester.pump(const Duration(milliseconds: 1000));

    final key = DeenStore.dayKey(DateTime.now());
    expect(DeenStore.dayLog(key)['fajr']?.done ?? false, isFalse);

    await tester.tap(find.byKey(const Key('salah-mark-fajr')));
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

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
