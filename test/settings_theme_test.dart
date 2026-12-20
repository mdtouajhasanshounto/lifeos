import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/models/expense.dart';
import 'package:lifeos/models/habit.dart';
import 'package:lifeos/models/inbox_item.dart';
import 'package:lifeos/models/note.dart';
import 'package:lifeos/models/task.dart';
import 'package:lifeos/screens/dashboard_screen.dart';
import 'package:lifeos/screens/settings_screen.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/theme/theme_pack.dart';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    final bytes = await File(path).readAsBytes();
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  goldenFileComparator = _TolerantComparator(
    Uri.parse('test/settings_theme_test.dart'),
  );

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('settings_theme');
    Hive.init(dir.path);
    Hive.registerAdapter(TaskAdapter());
    Hive.registerAdapter(NoteAdapter());
    Hive.registerAdapter(ExpenseAdapter());
    Hive.registerAdapter(HabitAdapter());
    Hive.registerAdapter(InboxItemAdapter());
    await Hive.openBox<Task>('tasks');
    await Hive.openBox<Note>('notes');
    await Hive.openBox<Expense>('expenses');
    await Hive.openBox<Habit>('habits');
    await Hive.openBox<InboxItem>('inbox');
    for (final box in [
      'settings',
      'deen_settings',
      'salah_log',
      'amal_log',
      'amal_routines',
      'tasbih_session',
      'deen_meta',
      'memorization',
      'deen_arabic',
      'deen_review',
      'content_meta',
      'content_data',
      'debts',
      'inventory',
      'shopping_list',
      'clipboard',
      'note_meta',
    ]) {
      await Hive.openBox(box);
    }
    DeenStore.savePlaceName('মাগুরা');
    await _loadFont('Roboto', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/Roboto-Bold.ttf',
    ]);
    await _loadFont('MaterialIcons', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
    await _loadFont('BalooDa2', ['assets/fonts/BalooDa2.ttf']);
    await _loadFont('HindSiliguri', [
      'assets/fonts/HindSiliguri-Regular.ttf',
      'assets/fonts/HindSiliguri-Bold.ttf',
    ]);
  });

  test('pack বদল, রং ও font সংরক্ষণ', () async {
    final box = Hive.box('settings');
    await box.clear();
    expect(DesignSettings.read(box).pack, DesignPack.glass);

    await DesignSettings.savePack(box, DesignPack.notebook);
    var d = DesignSettings.read(box);
    expect(d.pack, DesignPack.notebook);
    // প্রথমবার খাতায় গেলে হাতে লেখা ধাঁচের font বসে।
    expect(d.titleFontId, 'baloo');
    expect(d.bodyFontId, 'hind');
    expect(d.titleFamily, 'BalooDa2');

    await box.put('paper_color', const Color(0xFFEEF7EE).toARGB32());
    await box.put('ink_color', const Color(0xFF14532D).toARGB32());
    await box.put('margin_color', const Color(0xFF34D399).toARGB32());
    await box.put('title_font', 'caveat');
    d = DesignSettings.read(box);
    expect(d.paper, const Color(0xFFEEF7EE));
    expect(d.ink, const Color(0xFF14532D));
    expect(d.margin, const Color(0xFF34D399));
    expect(d.titleFamily, 'Caveat');

    final colors = d.effectiveColors(AppColors.obsidian);
    expect(colors.notebook, isTrue);
    expect(colors.background, d.paper);
    expect(colors.textPrimary, d.ink);
    expect(colors.isLight, isTrue);

    await DesignSettings.savePack(box, DesignPack.glass);
    expect(
      DesignSettings.read(box).effectiveColors(AppColors.obsidian).notebook,
      isFalse,
    );
    // Glass-এ ফিরলেও font পছন্দ থাকে।
    expect(DesignSettings.read(box).titleFontId, 'caveat');
  });

  test('settings খোঁজা মিল', () {
    expect(settingsMatches('খাতা', 'Theme ও Design', 'glass খাতা'), isTrue);
    expect(settingsMatches('backup', 'Backup & Sync', 'github'), isTrue);
    expect(settingsMatches('xyz', 'AI', 'gemini'), isFalse);
    expect(settingsMatches('', 'AI', 'gemini'), isTrue);
  });

  testWidgets('preview: settings + খাতা pack-এ মূল পর্দা', (tester) async {
    final box = Hive.box('settings');
    await tester.runAsync(() async {
      await box.clear();
      await DesignSettings.savePack(box, DesignPack.notebook);
    });

    tester.view.physicalSize = const Size(880, 920);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final design = DesignSettings.read(box);
    final colors = design.effectiveColors(AppColors.obsidian);
    final theme = AppTheme.build(
      colors,
      titleFont: design.titleFamily,
      bodyFont: design.bodyFamily,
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
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: child,
              ),
            ),
          ],
        ),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        home: Scaffold(
          backgroundColor: const Color(0xFF20242E),
          body: Row(
            children: [
              panel('Settings', SettingsScreen(themeIndex: ValueNotifier(0))),
              panel(
                'খাতা pack-এ মূল পর্দা',
                DashboardScreen(
                  themeIndex: ValueNotifier(0),
                  onOpenTab: (_) {},
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 900));
    await expectLater(
      find.byType(Scaffold).first,
      matchesGoldenFile('goldens/settings_theme_preview.png'),
    );
  });
}
