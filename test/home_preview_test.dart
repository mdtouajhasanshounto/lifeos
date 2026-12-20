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
import 'package:lifeos/screens/dashboard_screen.dart';
import 'package:lifeos/screens/main_screen.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/tasbih_store.dart';
import 'package:lifeos/theme/app_theme.dart';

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
    Uri.parse('test/home_preview_test.dart'),
  );

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('home_preview');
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
      'nova_history',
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
    ]) {
      await Hive.openBox(box);
    }

    final now = DateTime.now();
    DeenStore.savePlaceName('মাগুরা');
    await Hive.box<Task>('tasks').addAll([
      Task(
        id: 't1',
        title: 'ভিডিও স্ক্রিপ্ট',
        createdAt: now,
        deadline: DateTime(now.year, now.month, now.day, 23, 59),
      ),
      Task(
        id: 't2',
        title: 'বাজার',
        createdAt: now,
        deadline: DateTime(now.year, now.month, now.day, 20),
      ),
      Task(
        id: 't3',
        title: 'সকালের পড়া',
        createdAt: now,
        isCompleted: true,
        completedAt: now,
      ),
    ]);
    await Hive.box<Expense>('expenses').add(
      Expense(
        id: 'e1',
        title: 'বাজার',
        amount: 450,
        category: 'food',
        date: now,
      ),
    );
    await Hive.box('tasbih_session').put('migratedV2', true);
    await Hive.box('tasbih_session').put('history', [
      {
        'date': TasbihStore.dayKey(now),
        'counterId': 'c1',
        'name': 'সুবহানাল্লাহ',
        'total': 330,
      },
    ]);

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
  });

  testWidgets('preview: মূল পর্দা + Workspace খোলা', (tester) async {
    tester.view.physicalSize = const Size(880, 920);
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
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: child,
              ),
            ),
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
    final themeIndex = ValueNotifier<int>(0);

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
              panel('🏠 মূল পর্দা', MainScreen(themeIndex: themeIndex)),
              panel(
                '🧩 Workspace খোলা',
                MainScreen(key: const Key('ws'), themeIndex: themeIndex),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 700));

    // ডান পাশের পর্দায় Workspace চাপো।
    final wsNav = find.descendant(
      of: find.byKey(const Key('ws')),
      matching: find.byKey(const Key('nav-logo')),
    );
    await tester.tap(wsNav.last);
    // Implicit animation এগোতে ধাপে ধাপে pump (repeat animation থাকায়
    // pumpAndSettle চলবে না)।
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    await expectLater(
      find.byType(Scaffold).first,
      matchesGoldenFile('goldens/home_preview.png'),
    );
    // Timer/animation বন্ধ করতে tree সরিয়ে দাও।
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('বাংলা তারিখ হিসাব', () {
    // ১৪ এপ্রিল = ১ বৈশাখ, ১৬ ডিসেম্বর = ১ পৌষ।
    expect(banglaDate(DateTime(2026, 4, 14)).day, 1);
    expect(banglaDate(DateTime(2026, 4, 14)).month, 'বৈশাখ');
    expect(banglaDate(DateTime(2026, 12, 16)).day, 1);
    expect(banglaDate(DateTime(2026, 12, 16)).month, 'পৌষ');
    expect(banglaDate(DateTime(2026, 12, 18)).day, 3);
  });
}
