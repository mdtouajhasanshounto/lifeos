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
import 'package:lifeos/screens/deen/jumua_screen.dart';
import 'package:lifeos/screens/main_screen.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/jumua_amal.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/theme/friday_theme.dart';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    if (!File(path).existsSync()) continue;
    final bytes = await File(path).readAsBytes();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

class _TolerantComparator extends LocalFileComparator {
  _TolerantComparator(super.testFile);
  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final result = await GoldenFileComparator.compareLists(
      imageBytes,
      await getGoldenBytes(golden),
    );
    if (!result.passed && result.diffPercent <= 0.05) return true;
    if (!result.passed) {
      throw FlutterError(await generateFailureOutput(result, golden, basedir));
    }
    return result.passed;
  }
}

Widget _fridayApp(Widget home) {
  final colors = FridayTheme.colors(
    AppColors.themes[0],
    FridayTheme.pairs[0],
  );
  final base = AppTheme.build(
    colors,
    titleFont: 'NotoSerifBengali',
    bodyFont: 'HindSiliguri',
  );
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: base,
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
    Uri.parse('test/friday_jumua_test.dart'),
  );

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('friday_jumua');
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
      'phonex_settings',
      'phonex_log',
      'collection_items',
      'collection_categories',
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
      if (!Hive.isBoxOpen(box)) await Hive.openBox(box);
    }
    DeenStore.savePlaceName('মাগুরা, মাগুরা সদর');
    DeenStore.saveSettings(
      method: DeenStore.methodKey,
      asr: DeenStore.asrKey,
      highLat: DeenStore.highLatKey,
      lat: 23.4873,
      lng: 89.4198,
      tzMinutes: 360,
    );
    await _loadFont('HindSiliguri', [
      'assets/fonts/HindSiliguri-Regular.ttf',
      'assets/fonts/HindSiliguri-Bold.ttf',
    ]);
    await _loadFont('NotoSerifBengali', [
      'assets/fonts/NotoSerifBengali.ttf',
    ]);
    await _loadFont('ScheherazadeNew', [
      'assets/fonts/ScheherazadeNew-Regular.ttf',
      'assets/fonts/ScheherazadeNew-Bold.ttf',
    ]);
    await _loadFont('BalooDa2', ['assets/fonts/BalooDa2.ttf']);
  });

  test('theme জানালা: বৃহস্পতি মাগরিব–শুক্র মাগরিব, অন্য দিনে নয়', () {
    // ২০২৬-১২-১৭ বৃহস্পতিবার, ১৮ শুক্রবার, ১৯ শনিবার।
    expect(DateTime(2026, 12, 17).weekday, DateTime.thursday);
    expect(DateTime(2026, 12, 18).weekday, DateTime.friday);
    bool at(DateTime t) => FridayTheme.activeAt(t, enabled: true);
    expect(at(DateTime(2026, 12, 17, 12)), isFalse); // বৃহস্পতি দুপুর
    expect(at(DateTime(2026, 12, 17, 19)), isTrue); // বৃহস্পতি সন্ধ্যা
    expect(at(DateTime(2026, 12, 18, 12)), isTrue); // শুক্র দুপুর
    expect(at(DateTime(2026, 12, 18, 19)), isFalse); // শুক্র সন্ধ্যা
    expect(at(DateTime(2026, 12, 19, 12)), isFalse); // শনিবার
    expect(at(DateTime(2026, 12, 14, 12)), isFalse); // সোমবার
    // Switch বন্ধ থাকলে জুমুআতেও চালু নয়।
    expect(
      FridayTheme.activeAt(DateTime(2026, 12, 18, 12), enabled: false),
      isFalse,
    );
    // জানালার কিনারা ঠিক মাগরিবে।
    final w = FridayTheme.windowFor(DateTime(2026, 12, 18, 12));
    expect(w.start.weekday, DateTime.thursday);
    expect(w.end.weekday, DateTime.friday);
    expect(
      FridayTheme.inWindow(w.start, thuMaghrib: w.start, friMaghrib: w.end),
      isTrue,
    );
    expect(
      FridayTheme.inWindow(w.end, thuMaghrib: w.start, friMaghrib: w.end),
      isFalse,
    );
  });

  test('আমল checklist tick save ও টানা জুমুআ', () async {
    final box = Hive.box('deen_meta');
    await box.delete(JumuaAmal.key);
    final fri = DateTime(2026, 12, 18);
    await JumuaAmal.toggle(box, fri, 'kahf');
    await JumuaAmal.toggle(box, fri, 'dorud');
    expect(JumuaAmal.doneFor(box, fri), {'kahf', 'dorud'});
    await JumuaAmal.toggle(box, fri, 'kahf');
    expect(JumuaAmal.doneFor(box, fri), {'dorud'});
    await JumuaAmal.toggle(
      box,
      fri.subtract(const Duration(days: 7)),
      'gosol',
    );
    expect(JumuaAmal.streak(box, DateTime(2026, 12, 18, 12)), 2);
    expect(JumuaAmal.items.length, 7);
  });

  testWidgets('preview: জুমুআর পেজ Friday theme-এ', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_fridayApp(const JumuaScreen()));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('জুমুআ মোবারক'), findsOneWidget);
    expect(find.textContaining('সূরা কাহফ পড়ুন'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(JumuaScreen),
      matchesGoldenFile('goldens/jumua_page.png'),
    );
  });

  testWidgets('preview: মূল পর্দা Friday theme + ঢেউ-বাঁক nav', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _fridayApp(MainScreen(themeIndex: ValueNotifier(0))),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('জুমুআ মোবারক'), findsOneWidget);
    expect(find.byKey(const Key('nav-logo')), findsOneWidget);
    expect(find.byKey(const Key('nav-wave')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MainScreen),
      matchesGoldenFile('goldens/friday_home.png'),
    );
  });

  testWidgets('ছোট পর্দায় overflow নয় (জুমুআ পেজ + মূল পর্দা)', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_fridayApp(const JumuaScreen()));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(ListView), const Offset(0, -900));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      _fridayApp(MainScreen(themeIndex: ValueNotifier(0))),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const Key('nav-logo')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
