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
import 'package:lifeos/screens/deen/arabic_path_screen.dart';
import 'package:lifeos/screens/main_screen.dart';
import 'package:lifeos/screens/settings_screen.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/command_sheet.dart';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    if (!File(path).existsSync()) continue;
    final bytes = await File(path).readAsBytes();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

Widget _app(Widget home) {
  final base = AppTheme.build(AppColors.obsidian);
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: base.copyWith(
      textTheme: base.textTheme.apply(fontFamily: 'HindSiliguri'),
    ),
    builder: (context, child) => DefaultTextStyle.merge(
      style: const TextStyle(fontFamily: 'HindSiliguri'),
      child: child!,
    ),
    home: home,
  );
}

/// কার্ডের নকশা দোলে + countdown বদলায়, তাই pixel পার্থক্য মাফ;
/// entry আছে/নেই assertion-ই আসল যাচাই।
class _TolerantComparator extends LocalFileComparator {
  _TolerantComparator(super.testFile);

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final result = await GoldenFileComparator.compareLists(
      imageBytes,
      await getGoldenBytes(golden),
    );
    if (!result.passed && result.diffPercent <= 0.10) return true;
    if (!result.passed) {
      throw FlutterError(await generateFailureOutput(result, golden, basedir));
    }
    return result.passed;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  goldenFileComparator = _TolerantComparator(
    Uri.parse('test/audit_step2_preview_test.dart'),
  );

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('audit_step2');
    Hive.init(dir.path);
    Hive.registerAdapter(TaskAdapter());
    Hive.registerAdapter(NoteAdapter());
    Hive.registerAdapter(ExpenseAdapter());
    Hive.registerAdapter(HabitAdapter());
    Hive.registerAdapter(InboxItemAdapter());
    await Hive.openBox<Task>('tasks');
    await Hive.openBox<Note>('notes');
    await Hive.openBox<Expense>('expenses');
    // অভ্যাসের data box আগের মতোই খোলে (restore না ভাঙতে)।
    await Hive.openBox<Habit>('habits');
    await Hive.openBox<InboxItem>('inbox');
    for (final box in [
      'qr_history',
      'notes_media',
      'note_meta',
      'notes_versions',
      'clipboard',
      'money_settings',
      'settings',
      'ai_trees',
      'debts',
      'prices',
      'market_items',
      'shopping_list',
      'inventory',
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
      'task_lists',
      'goals',
      'projects',
      'focus_sessions',
      'activity_events',
      'ai_plan_drafts',
      'task_templates',
      'reminder_records',
      'task_profiles',
      'task_covers',
      'task_versions',
      'task_trash',
      'task_filters',
      'task_meta',
      'learned_fixes',
      'life_tools',
    ]) {
      if (!Hive.isBoxOpen(box)) await Hive.openBox(box);
    }
    DeenStore.savePlaceName('মাগুরা');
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
    await _loadFont('Amiri', [
      'assets/fonts/Amiri-Regular.ttf',
      'assets/fonts/Amiri-Bold.ttf',
    ]);
  });

  void _size(WidgetTester tester) {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
  }

  testWidgets('preview: workspace একটাই তালিকা (More/Habit/Theme নেই)', (
    tester,
  ) async {
    _size(tester);
    await tester.pumpWidget(
      _app(MainScreen(themeIndex: ValueNotifier<int>(0))),
    );
    await tester.pump(const Duration(milliseconds: 700));
    // Nav-এর বাঁয়ের logo বোতামে Workspace খোলে (ধাপ ৭)।
    await tester.tap(find.byKey(const Key('nav-logo')));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('দ্বীন'), findsWidgets);
    expect(find.text('অভ্যাস'), findsNothing);
    expect(find.text('আরও (More)'), findsNothing);
    expect(find.text('Theme Engine'), findsNothing);
    await expectLater(
      find.byKey(const Key('workspace-page')),
      matchesGoldenFile('goldens/audit_step2_workspace.png'),
    );
    // তালিকার শেষে Backup ও Settings আছে কিনা।
    await tester.scrollUntilVisible(
      find.text('Backup'),
      200,
      scrollable: find.descendant(
        of: find.byKey(const Key('workspace-scroll')),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Backup'), findsOneWidget);
    expect(find.text('সব খুঁজুন'), findsWidgets);
    expect(find.text('অভ্যাস'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('preview: Settings Theme ও Design-এ সব theme option', (
    tester,
  ) async {
    _size(tester);
    await tester.pumpWidget(
      _app(SettingsScreen(themeIndex: ValueNotifier<int>(0))),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.scrollUntilVisible(
      find.text('About'),
      200,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('About'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Theme ও Design'),
      -200,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Theme ও Design'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('DESIGN PACK'), findsOneWidget);
    expect(find.text('থিমের রং'), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/audit_step2_settings_theme.png'),
    );
    await tester.scrollUntilVisible(
      find.text('Theme Engine'),
      200,
      scrollable: find.descendant(
        of: find.byType(ListView).last,
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Theme Engine'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('preview: আরবি path-এর ভেতরে পুরোনো পর্দা', (tester) async {
    _size(tester);
    await tester.pumpWidget(_app(const ArabicPathScreen()));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 600)),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('আরবি শেখার পথ'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('আরও অনুশীলন'), 300);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('আমার যাত্রা'), findsOneWidget);
    await expectLater(
      find.byType(ArabicPathScreen),
      matchesGoldenFile('goldens/audit_step2_arabic_path.png'),
    );
    await tester.scrollUntilVisible(find.text('কনটেন্ট-স্টোর'), 300);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('কনটেন্ট-স্টোর'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('preview: command sheet থেকে একটাই খোঁজা', (tester) async {
    _size(tester);
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: const CommandSheet(),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('সব খুঁজুন'), findsOneWidget);
    await expectLater(
      find.byType(CommandSheet),
      matchesGoldenFile('goldens/audit_step2_command_search.png'),
    );
    await tester.tap(find.text('সব খুঁজুন'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // একমাত্র খোঁজা পর্দা খুলেছে।
    expect(find.text('কী খুঁজছো?'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
