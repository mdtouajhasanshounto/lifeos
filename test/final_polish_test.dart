import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/salah_screen.dart';
import 'package:lifeos/screens/deen/tasbih_screen.dart';
import 'package:lifeos/services/deen_store.dart';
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
    final dir = await Directory.systemTemp.createTemp('final_polish');
    Hive.init(dir.path);
    for (final box in [
      'salah_log',
      'deen_settings',
      'amal_log',
      'deen_meta',
      'tasbih_session',
      'settings',
    ]) {
      await Hive.openBox(box);
    }
    final now = DateTime.now();
    for (var i = 0; i < 3; i++) {
      final key = DeenStore.dayKey(now.subtract(Duration(days: i)));
      DeenStore.setSalah(key, 'fajr', SalahMode.jamaat);
      DeenStore.setSalah(key, 'dhuhr', SalahMode.alone);
      DeenStore.setSalah(key, 'maghrib', SalahMode.qada);
    }
    await _loadFont('Roboto', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/Roboto-Bold.ttf',
    ]);
    await _loadFont('MaterialIcons', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
    await _loadFont('HindSiliguri', [
      '/tmp/preview_fonts/HindSiliguri-Regular.ttf',
      '/tmp/preview_fonts/HindSiliguri-Bold.ttf',
    ]);
    await _loadFont('NotoColorEmoji', ['/tmp/preview_fonts/NotoColorEmoji.ttf']);
    await _loadFont('Amiri', [
      'assets/fonts/Amiri-Regular.ttf',
      'assets/fonts/Amiri-Bold.ttf',
    ]);
  });

  test('streak ও আগের দিনের চিহ্ন বদলানো/মুছা', () {
    final now = DateTime.now();
    expect(DeenStore.salahStreak(now), greaterThanOrEqualTo(3));
    final pastKey = DeenStore.dayKey(now.subtract(const Duration(days: 2)));
    // ভুল করে বাদ পড়েছিল ধরে পরে কাজা বসানো, তারপর বাদ করা।
    DeenStore.setSalah(pastKey, 'isha', SalahMode.qada);
    expect(DeenStore.dayLog(pastKey)['isha']?.mode, SalahMode.qada);
    DeenStore.clearSalah(pastKey, 'isha');
    expect(DeenStore.dayLog(pastKey)['isha']?.done ?? false, isFalse);
  });

  testWidgets('preview: তাসবিহ + নামাজ ইতিহাস, overflow নেই', (tester) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final base = AppTheme.build(AppColors.obsidian);
    final theme = base.copyWith(
      textTheme: base.textTheme.apply(
        fontFamily: 'HindSiliguri',
        fontFamilyFallback: const ['NotoColorEmoji', 'Roboto'],
      ),
    );

    Widget panel(String heading, Widget child) => Expanded(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              heading,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 10),
            Expanded(child: child),
          ],
        ),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        builder: (context, child) => DefaultTextStyle.merge(
          style: const TextStyle(
            fontFamily: 'HindSiliguri',
            fontFamilyFallback: ['NotoColorEmoji', 'Roboto'],
          ),
          child: child!,
        ),
        home: Scaffold(
          backgroundColor: const Color(0xFF080B16),
          body: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              panel('📿 স্মার্ট তাসবিহ', const TasbihScreen()),
              panel('🕌 নামাজ ইতিহাস', const SalahScreen()),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('ইতিহাস').last);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('টানা'), findsWidgets);
    expect(find.textContaining('চাপ দিলে বদলানো যাবে'), findsOneWidget);
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/polish_preview.png'),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
