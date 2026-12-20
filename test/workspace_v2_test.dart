/// Workspace v2: পাশের panel বদলে পুরো পেজ (preview v2)।
/// ভাগ (দ্বীন/কাজের tools/সিস্টেম), খোঁজা, ২-কলাম tile, dot pack-এ
/// DotIcon, বন্ধ/back, ৩২০dp overflow নয়, entry action আগের মতো।
/// Golden: flutter test --update-goldens test/workspace_v2_test.dart
/// তারপর goldens/workspace_v2_dot.png →
/// ~/workspace/your_files/workspace-v2-built-preview.png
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
import 'package:lifeos/screens/main_screen.dart';
import 'package:lifeos/screens/settings_screen.dart';
import 'package:lifeos/services/shibir_report.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/theme/theme_pack.dart';
import 'package:lifeos/widgets/dot_matrix.dart';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    if (!File(path).existsSync()) continue;
    final bytes = await File(path).readAsBytes();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

AppColors get _dotColors =>
    const DesignSettings(pack: DesignPack.dot)
        .effectiveColors(AppColors.obsidian);

Widget _app(AppColors colors) {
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
    home: MainScreen(themeIndex: ValueNotifier<int>(0)),
  );
}

Finder _wsText(String text) => find.descendant(
  of: find.byKey(const Key('workspace-page')),
  matching: find.text(text),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('workspace_v2');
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
  });

  void size(WidgetTester tester, [double width = 390, double height = 844]) {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
  }

  Future<void> pumpMain(WidgetTester tester, AppColors colors) async {
    await tester.pumpWidget(_app(colors));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  Future<void> openWorkspace(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('nav-logo')));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byKey(const Key('workspace-page')), findsOneWidget);
    expect(tester.takeException(), isNull);
  }

  testWidgets('preview: dot pack পুরো পেজ, ভাগ ও tile (শিবির চালু)', (
    tester,
  ) async {
    size(tester);
    await tester.runAsync(() => ShibirStore.setEnabled(true));
    await pumpMain(tester, _dotColors);
    await openWorkspace(tester);

    expect(_wsText('Workspace'), findsOneWidget);
    expect(_wsText('সব tools এক জায়গায়'), findsOneWidget);
    expect(find.byKey(const Key('workspace-search')), findsOneWidget);
    for (final section in ['দ্বীন', 'কাজের tools']) {
      expect(_wsText(section), findsWidgets);
    }
    for (final title in ['শিবির রিপোর্ট', 'সিলেবাস', 'কালেকশন', 'বাজার']) {
      expect(_wsText(title), findsOneWidget, reason: title);
    }
    // dot pack: tile-এ DotIcon।
    expect(
      find.descendant(
        of: find.byKey(const Key('workspace-page')),
        matching: find.byType(DotIcon),
      ),
      findsWidgets,
    );

    await expectLater(
      find.byKey(const Key('workspace-page')),
      matchesGoldenFile('goldens/workspace_v2_dot.png'),
    );

    // শেষ পর্যন্ত scroll: সিস্টেম ভাগের সব entry আছে, কোনোটা বাদ নয়।
    for (final title in [
      'দেনা-পাওনা',
      'QR স্ক্যানার',
      'Screenshot',
      'Clipboard',
      'সব খুঁজুন',
      'Life Timeline',
      'জীবনের tools',
      'PhoneX',
      'App Lock',
      'Backup',
      'Settings',
    ]) {
      await tester.scrollUntilVisible(
        _wsText(title),
        240,
        scrollable: find.descendant(
          of: find.byKey(const Key('workspace-scroll')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));
      expect(_wsText(title), findsOneWidget, reason: title);
    }
    expect(_wsText('সিস্টেম'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('শিবির বন্ধ থাকলে entry নেই, খোঁজা ও না-মেলা বার্তা', (
    tester,
  ) async {
    size(tester);
    await tester.runAsync(() => ShibirStore.setEnabled(false));
    await pumpMain(tester, _dotColors);
    await openWorkspace(tester);
    expect(_wsText('শিবির রিপোর্ট'), findsNothing);
    expect(_wsText('সিলেবাস'), findsOneWidget);

    // Title দিয়ে খোঁজা: শুধু মিলে যাওয়া tile, ভাগের শিরোনাম নেই।
    await tester.enterText(find.byKey(const Key('workspace-search')), 'বাজার');
    await tester.pump(const Duration(milliseconds: 200));
    expect(_wsText('ফলাফল'), findsOneWidget);
    expect(find.byKey(const Key('ws-tile-বাজার')), findsOneWidget);
    expect(_wsText('কালেকশন'), findsNothing);

    // পুরোনো নামেও মেলে (keywords): Backup & Sync।
    await tester.enterText(
      find.byKey(const Key('workspace-search')),
      'backup & sync',
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(_wsText('Backup'), findsOneWidget);

    // Subtitle দিয়েও মেলে।
    await tester.enterText(find.byKey(const Key('workspace-search')), 'PIN');
    await tester.pump(const Duration(milliseconds: 200));
    expect(_wsText('App Lock'), findsOneWidget);

    // না মিললে বার্তা, clear করলে পুরো তালিকা ফেরে।
    await tester.enterText(find.byKey(const Key('workspace-search')), 'zzzzqq');
    await tester.pump(const Duration(milliseconds: 200));
    expect(_wsText('কিছু মিলল না'), findsOneWidget);
    await tester.tap(find.byKey(const Key('workspace-search-clear')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(_wsText('দ্বীন'), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('বন্ধ বোতাম ও back, entry চাপলে আগের পর্দাই খোলে', (
    tester,
  ) async {
    size(tester);
    await pumpMain(tester, AppColors.obsidian);
    await openWorkspace(tester);
    // অন্য pack: সাধারণ icon, DotIcon নয়।
    expect(
      find.descendant(
        of: find.byKey(const Key('workspace-page')),
        matching: find.byType(DotIcon),
      ),
      findsNothing,
    );

    await tester.tap(find.byKey(const Key('workspace-close')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byKey(const Key('workspace-page')), findsNothing);
    expect(find.byKey(const Key('nav-logo')), findsOneWidget);

    // আবার খুলে system back: মূল পর্দায় ফেরে।
    await openWorkspace(tester);
    await tester.binding.handlePopRoute();
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byKey(const Key('workspace-page')), findsNothing);
    expect(find.byKey(const Key('nav-logo')), findsOneWidget);

    // Entry action হুবহু: Settings tile → Settings পর্দা।
    await openWorkspace(tester);
    await tester.scrollUntilVisible(
      _wsText('Settings'),
      240,
      scrollable: find.descendant(
        of: find.byKey(const Key('workspace-scroll')),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byKey(const Key('ws-tile-Settings')));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.byKey(const Key('workspace-page')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('৩২০dp: overflow নয়, scroll ঠিক', (tester) async {
    size(tester, 320, 640);
    await tester.runAsync(() => ShibirStore.setEnabled(true));
    await pumpMain(tester, _dotColors);
    await openWorkspace(tester);
    expect(tester.takeException(), isNull);
    await tester.drag(
      find.descendant(
        of: find.byKey(const Key('workspace-page')),
        matching: find.byType(CustomScrollView),
      ),
      const Offset(0, -900),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
