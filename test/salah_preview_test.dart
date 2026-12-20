import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/salah_screen.dart';
import 'package:lifeos/screens/deen/salah_settings_page.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('salah_preview');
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
    // Preview-তে চালিয়ে যান কার্ড + চিহ্নিত ওয়াক্ত দেখানোর জন্য seed।
    final today = DeenStore.dayKey(DateTime.now());
    DeenStore.setSalah(today, 'fajr', SalahMode.jamaat);
    DeenStore.setSalah(today, 'dhuhr', SalahMode.alone);
    DeenStore.savePostPrayer(
      today,
      'dhuhr',
      step: 1,
      counts: [33, 12, 0, 0],
      done: false,
    );
    await _loadFont('Roboto', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/Roboto-Bold.ttf',
    ]);
    await _loadFont('MaterialIcons', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
    if (File('/tmp/preview_fonts/HindSiliguri-Regular.ttf').existsSync()) {
      await _loadFont('HindSiliguri', [
        '/tmp/preview_fonts/HindSiliguri-Regular.ttf',
        '/tmp/preview_fonts/HindSiliguri-Bold.ttf',
      ]);
    }
    if (File('/tmp/preview_fonts/NotoColorEmoji.ttf').existsSync()) {
      await _loadFont('NotoColorEmoji', [
        '/tmp/preview_fonts/NotoColorEmoji.ttf',
      ]);
    }
    await _loadFont('Amiri', [
      'assets/fonts/Amiri-Regular.ttf',
      'assets/fonts/Amiri-Bold.ttf',
    ]);
  });

  testWidgets('preview: আজ পর্দা + settings + mark sheet', (tester) async {
    tester.view.physicalSize = const Size(1290, 2050);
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

    final theme = AppTheme.build(AppColors.obsidian).copyWith(
      textTheme: AppTheme.build(AppColors.obsidian).textTheme.apply(
        fontFamily: 'HindSiliguri',
        fontFamilyFallback: const ['NotoColorEmoji'],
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
              panel('🕌 নামাজ — আজ', const SalahScreen()),
              panel('⚙️ নামাজ সেটিংস', const SalahSettingsPage()),
              panel(
                '✓ ওয়াক্ত চিহ্ন (mark sheet)',
                const SingleChildScrollView(
                  child: SalahMarkSheet(
                    prayer: 'maghrib',
                    timeLabel: '৫:৪২ PM',
                    entryDone: true,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/salah_preview.png'),
    );
    // PrayerDayCard-এর ticker বন্ধ করতে tree সরিয়ে দাও।
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
