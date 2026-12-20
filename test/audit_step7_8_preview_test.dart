/// Golden preview + আচরণ test: audit ধাপ ৭+৮।
/// ধাপ ৭: ঢেউ-বাঁক nav bar (logo=Workspace, ৪ tab, theme অনুযায়ী রং,
/// Friday/রমজানে গম্বুজ nav বাদ, Command বোতামের সঙ্গে ধাক্কা নয়,
/// ৩২০dp overflow নয়)।
/// ধাপ ৮: কালো বিন্দু theme pack (DesignPack.dot, Settings/Theme
/// Engine-এ বেছে নেওয়া, কালো background/কার্ড, বিন্দু সংখ্যা/icon,
/// Friday/Ramadan overlay প্রাধান্য, splash)।
/// চালান: flutter test --update-goldens test/audit_step7_8_preview_test.dart
/// তারপর goldens/audit_step7_*.png → ~/workspace/your_files/audit-step7-*.png
/// আর goldens/audit_step8_*.png → ~/workspace/your_files/audit-step8-*.png
import 'dart:convert';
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
import 'package:lifeos/screens/deen/deen_home_screen.dart';
import 'package:lifeos/screens/main_screen.dart';
import 'package:lifeos/screens/money_screen.dart';
import 'package:lifeos/screens/notes_screen.dart';
import 'package:lifeos/screens/settings_screen.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/dua_recommender.dart';
import 'package:lifeos/services/tasbih_store.dart';
import 'package:lifeos/services/today_learn.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/theme/friday_theme.dart';
import 'package:lifeos/theme/lock_theme_bridge.dart';
import 'package:lifeos/theme/ramadan_theme.dart';
import 'package:lifeos/theme/theme_pack.dart';
import 'package:lifeos/widgets/dot_matrix.dart';
import 'package:lifeos/widgets/splash_screen.dart';
import 'package:lifeos/widgets/theme_engine_screen.dart';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    if (!File(path).existsSync()) continue;
    final bytes = await File(path).readAsBytes();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

/// Countdown-এর সেকেন্ড প্রতি রানে বদলায়, সামান্য pixel পার্থক্য মাফ।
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

AppColors get _dotColors =>
    const DesignSettings(pack: DesignPack.dot)
        .effectiveColors(AppColors.obsidian);
AppColors get _notebookColors =>
    const DesignSettings(pack: DesignPack.notebook)
        .effectiveColors(AppColors.obsidian);

Widget _app(AppColors colors, Widget home) {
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
    home: home,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  goldenFileComparator = _TolerantComparator(
    Uri.parse('test/audit_step7_8_preview_test.dart'),
  );

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('audit_step7_8');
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

    final now = DateTime.now();
    DeenStore.savePlaceName('মাগুরা');
    DeenStore.saveNotifSettings(
      enabled: true,
      toggles: {for (final p in DeenStore.prayers) p: true},
    );
    await Hive.box<Task>('tasks').addAll([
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
    await Hive.box<Note>('notes').addAll([
      Note(
        id: 'n1',
        title: 'আজকের পরিকল্পনা',
        content: 'ফজরের পর কুরআন পড়া, তারপর ভিডিওর স্ক্রিপ্ট।',
        createdAt: now,
        updatedAt: now,
        isPinned: true,
      ),
      Note(
        id: 'n2',
        title: 'বাজারের তালিকা',
        content: 'চাল, ডাল, তেল, পেঁয়াজ',
        createdAt: now,
        updatedAt: now,
      ),
      Note(
        id: 'n3',
        title: 'শেখার নোট',
        content: 'Remotion-এ caption timing বোঝা হলো।',
        createdAt: now,
        updatedAt: now,
      ),
    ]);
    await Hive.box('tasbih_session').put('migratedV2', true);
    await Hive.box('tasbih_session').put('history', [
      {
        'date': TasbihStore.dayKey(now),
        'counterId': 'c1',
        'name': 'সুবহানাল্লাহ',
        'total': 330,
      },
    ]);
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
    // দ্বীন home-এর ContentGate যেন আসল পর্দা দেখায় (ডাউনলোড নয়)।
    await Hive.box('content_meta').put('ready', true);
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
    ]);
    await _loadFont('Amiri', [
      'assets/fonts/Amiri-Regular.ttf',
      'assets/fonts/Amiri-Bold.ttf',
    ]);
  });

  void size(WidgetTester tester, [double width = 400, double height = 920]) {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
  }

  Future<void> pumpMain(WidgetTester tester, AppColors colors) async {
    await tester.pumpWidget(
      _app(colors, MainScreen(themeIndex: ValueNotifier<int>(0))),
    );
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  // ─── ধাপ ৮: pack-এর হিসাব ──────────────────────────────────────────────
  test(
    'কালো বিন্দু pack: save/read, রং, overlay প্রাধান্য, splash, lock',
    () async {
      final box = Hive.box('settings');
      await DesignSettings.savePack(box, DesignPack.dot);
      expect(DesignSettings.read(box).pack, DesignPack.dot);

      final colors = _dotColors;
      expect(colors.dot, isTrue);
      expect(colors.notebook, isFalse);
      expect(colors.friday, isFalse);
      expect(colors.ramadan, isFalse);
      // কালো background/কার্ডে সাদা লেখা পড়া যায়।
      expect(colors.background.computeLuminance(), lessThan(0.02));
      expect(colors.cardColor.computeLuminance(), lessThan(0.03));
      expect(colors.textPrimary.computeLuminance(), greaterThan(0.85));
      expect(colors.textSecondary.computeLuminance(), greaterThan(0.35));

      // Friday/Ramadan overlay pack-এর ওপরে: dot বন্ধ, overlay-র রং।
      final friday = FridayTheme.colors(colors, FridayTheme.pairs.first);
      expect(friday.friday, isTrue);
      expect(friday.dot, isFalse);
      final ramadan = RamadanTheme.colors(colors, RamadanTheme.pairs.first);
      expect(ramadan.ramadan, isTrue);
      expect(ramadan.dot, isFalse);

      // Splash: Theme অনুযায়ী → dot pack-এ dot splash।
      expect(
        SplashSettings.resolve(SplashStyle.theme, DesignPack.dot),
        SplashStyle.dot,
      );
      expect(SplashSettings.labels[SplashStyle.dot], 'কালো বিন্দু');
      // Lock পর্দা: কালো বিন্দুর নিজের native ধাঁচ।
      expect(
        LockThemeBridge.styleFor(DesignPack.dot, isLightTheme: false),
        'dot',
      );

      // হাতে লেখা font থাকলে dot pack-এ সাধারণ font বসে।
      await box.put('title_font', 'baloo');
      await box.put('body_font', 'kalam');
      await DesignSettings.savePack(box, DesignPack.dot);
      expect(box.get('title_font'), 'hind');
      expect(box.get('body_font'), 'hind');

      // বিন্দু লেখার মাপ: ৬ অক্ষর, উচ্চতা ২৮ → প্রস্থ নির্দিষ্ট।
      expect(DotMatrixText.widthFor('LIFEOS', 28), closeTo(140, 0.01));
      expect(DotMatrixText.widthFor('', 28), 0);

      await DesignSettings.savePack(box, DesignPack.glass);
      await box.delete('title_font');
      await box.delete('body_font');
    },
  );

  // ─── ধাপ ৭: nav আচরণ ──────────────────────────────────────────────────
  testWidgets('nav: logo=Workspace, ৪ tab, বিন্দু সরে, Command ধাক্কা নয়', (
    tester,
  ) async {
    size(tester);
    await pumpMain(tester, AppColors.obsidian);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('nav-logo')), findsOneWidget);
    expect(find.byKey(const Key('nav-wave')), findsOneWidget);
    for (final label in ['হোম', 'কাজ', 'নোট', 'অর্থ']) {
      expect(find.text(label), findsWidgets);
    }
    // Command বোতাম nav bar-এর ওপরে, গায়ে লাগে না।
    final command = tester.getRect(find.byKey(const Key('command-core')));
    final nav = tester.getRect(find.byKey(const Key('nav-wave')));
    expect(command.bottom, lessThanOrEqualTo(nav.top));

    double dotOpacity(int i) => tester
        .widget<AnimatedOpacity>(
          find.ancestor(
            of: find.byKey(Key('nav-dot-$i')),
            matching: find.byType(AnimatedOpacity),
          ),
        )
        .opacity;
    expect(dotOpacity(0), 1);
    expect(dotOpacity(1), 0);

    // কাজ tab-এ চাপ: বিন্দু সরে আসে, ঢেউয়ের animation চলে।
    await tester.tap(find.byKey(const Key('nav-tab-1')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(dotOpacity(0), 0);
    expect(dotOpacity(1), 1);
    expect(tester.takeException(), isNull);

    // Logo বোতামে Workspace পুরো পেজ খোলে (v2), বন্ধ বোতামে ফেরে।
    await tester.tap(find.byKey(const Key('nav-logo')));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('সব tools এক জায়গায়'), findsOneWidget);
    await tester.tap(find.byKey(const Key('workspace-close')));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (name, colors, golden) in <(String, AppColors, String)>[
    ('Glass', AppColors.obsidian, 'audit_step7_glass'),
    ('খাতা', _notebookColors, 'audit_step7_notebook'),
    (
      'Friday',
      FridayTheme.colors(AppColors.glass, FridayTheme.pairs.first),
      'audit_step7_friday',
    ),
    (
      'রমজান',
      RamadanTheme.colors(AppColors.glass, RamadanTheme.pairs.first),
      'audit_step7_ramadan',
    ),
    ('কালো বিন্দু', _dotColors, 'audit_step7_dot'),
  ]) {
    testWidgets('preview: ঢেউ-বাঁক nav ($name) + ৩২০dp overflow নয়', (
      tester,
    ) async {
      size(tester);
      await pumpMain(tester, colors);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('nav-logo')), findsOneWidget);
      await expectLater(
        find.byType(MainScreen),
        matchesGoldenFile('goldens/$golden.png'),
      );
      // ছোট পর্দা ৩২০dp: logo + ৪ tab overflow নয়।
      size(tester, 320, 640);
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      for (var i = 0; i < 4; i++) {
        expect(find.byKey(Key('nav-tab-$i')), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  // ─── ধাপ ৮: dot pack-এ পর্দা ───────────────────────────────────────────
  testWidgets('preview: কালো বিন্দু মূল পর্দা (বিন্দু countdown/icon)', (
    tester,
  ) async {
    size(tester);
    await pumpMain(tester, _dotColors);
    expect(tester.takeException(), isNull);
    // Home v2: নামাজ hero কার্ড ও অগ্রগতি প্রথম পর্দায়, সংখ্যা
    // পরিষ্কার font-এ (বিন্দু শুধু আংটি/icon-এ)।
    expect(find.text('নামাজ'), findsOneWidget);
    expect(find.text('আজকের অগ্রগতি'), findsOneWidget);
    expect(find.byType(DotIcon), findsWidgets);
    await expectLater(
      find.byType(MainScreen),
      matchesGoldenFile('goldens/audit_step8_home.png'),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('preview: কালো বিন্দু দ্বীন পর্দা', (tester) async {
    size(tester);
    await tester.pumpWidget(_app(_dotColors, const DeenHomeScreen()));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('কনটেন্ট লাগবে'), findsNothing);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(DeenHomeScreen),
      matchesGoldenFile('goldens/audit_step8_deen.png'),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('preview: কালো বিন্দু নোট পর্দা', (tester) async {
    size(tester);
    await tester.pumpWidget(
      _app(_dotColors, const Scaffold(body: NotesScreen())),
    );
    await tester.pump(const Duration(milliseconds: 700));
    expect(tester.takeException(), isNull);
    expect(find.text('আজকের পরিকল্পনা'), findsWidgets);
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/audit_step8_notes.png'),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('preview: কালো বিন্দু অর্থ পর্দা', (tester) async {
    size(tester);
    await tester.pumpWidget(
      _app(_dotColors, const Scaffold(body: MoneyScreen())),
    );
    await tester.pump(const Duration(milliseconds: 700));
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/audit_step8_money.png'),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('preview: কালো বিন্দু splash', (tester) async {
    size(tester);
    await tester.pumpWidget(
      _app(
        _dotColors,
        const Scaffold(body: SplashView(style: SplashStyle.dot, progress: 0.7)),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/audit_step8_splash.png'),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Settings Theme ও Design-এ কালো বিন্দু বেছে নেওয়া যায়', (
    tester,
  ) async {
    size(tester);
    // Dot pack বেছে নেওয়া অবস্থায় Settings — golden-এ মিল থাকবে।
    await tester.runAsync(
      () => DesignSettings.savePack(Hive.box('settings'), DesignPack.dot),
    );
    await tester.pumpWidget(
      _app(_dotColors, SettingsScreen(themeIndex: ValueNotifier<int>(0))),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Theme ও Design').first);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('DESIGN PACK'), findsOneWidget);
    expect(find.byKey(const Key('pack-dot')), findsOneWidget);
    expect(find.text('কালো বিন্দু'), findsWidgets);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/audit_step8_settings.png'),
    );
    // বেছে নিলে Hive-এ save হয়। (Hive-এর file write আসল async —
    // runAsync-এ flush না করলে পরের save আটকে যায়।)
    await tester.tap(find.byKey(const Key('pack-dot')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(Hive.box('settings').get('design_pack'), 'dot');
    expect(DesignSettings.read(Hive.box('settings')).pack, DesignPack.dot);
    await tester.runAsync(
      () => DesignSettings.savePack(Hive.box('settings'), DesignPack.glass),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Theme Engine-এও কালো বিন্দু pack আছে', (tester) async {
    size(tester);
    await tester.pumpWidget(
      _app(_dotColors, ThemeEngineScreen(themeIndex: ValueNotifier<int>(0))),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('pack-dot')), findsOneWidget);
    await tester.tap(find.byKey(const Key('pack-dot')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(Hive.box('settings').get('design_pack'), 'dot');
    await tester.runAsync(
      () => DesignSettings.savePack(Hive.box('settings'), DesignPack.glass),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
