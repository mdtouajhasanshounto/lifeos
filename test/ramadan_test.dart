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
import 'package:lifeos/screens/deen/ramadan_screen.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/prayer_day_service.dart';
import 'package:lifeos/services/ramadan.dart';
import 'package:lifeos/services/special_days.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/theme/friday_theme.dart';
import 'package:lifeos/theme/ramadan_theme.dart';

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

Widget _ramadanApp(Widget home) {
  final colors = RamadanTheme.colors(
    AppColors.themes[0],
    RamadanTheme.pairs[0],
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
  goldenFileComparator = _TolerantComparator(Uri.parse('test/ramadan_test.dart'));

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('ramadan');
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
      'qr_history', 'nova_history', 'notes_media', 'note_meta',
      'notes_versions', 'clipboard', 'money_settings', 'settings',
      'ai_trees', 'debts', 'prices', 'market_items', 'shopping_list',
      'inventory', 'deen_settings', 'salah_log', 'amal_log',
      'amal_routines', 'tasbih_session', 'deen_meta', 'memorization',
      'deen_arabic', 'deen_review', 'content_meta', 'content_data',
      'phonex_settings', 'phonex_log', 'collection_items',
      'collection_categories', 'task_lists', 'goals', 'projects',
      'focus_sessions', 'activity_events', 'ai_plan_drafts',
      'task_templates', 'reminder_records', 'task_profiles',
      'task_covers', 'task_versions', 'task_trash', 'task_filters',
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
    await _loadFont('NotoSerifBengali', ['assets/fonts/NotoSerifBengali.ttf']);
    await _loadFont('ScheherazadeNew', [
      'assets/fonts/ScheherazadeNew-Regular.ttf',
      'assets/fonts/ScheherazadeNew-Bold.ttf',
    ]);
    await _loadFont('BalooDa2', ['assets/fonts/BalooDa2.ttf']);
  });

  // ১৪৪৮ হিজরির রমজান দিয়ে যুক্তি যাচাই (tabular তারিখ থেকে আপেক্ষিক)।
  const year = 1448;
  DateTime start() => PrayerDayService.tabularRamadanStart(year);

  tearDown(() async {
    await PrayerDayService.setMoonOffset(year, 0);
  });

  test('তারিখ: দিন গণনা, দশক, কদরের রাত, চাঁদ দেখার সন্ধ্যা', () {
    final s = start();
    expect(Ramadan.dayNumber(s.add(const Duration(hours: 10))), 1);
    expect(Ramadan.dayNumber(s.add(const Duration(days: 11, hours: 10))), 12);
    expect(Ramadan.dayNumber(s.add(const Duration(days: 29, hours: 10))), 30);
    expect(Ramadan.dayNumber(s.subtract(const Duration(days: 1))), isNull);
    expect(Ramadan.dayNumber(s.add(const Duration(days: 30))), isNull);
    expect(Ramadan.isMoonEve(s.subtract(const Duration(hours: 2))), isTrue);
    expect(Ramadan.decadeName(5), 'রহমতের দশক');
    expect(Ramadan.decadeName(15), 'মাগফিরাতের দশক');
    expect(Ramadan.decadeName(25), 'নাজাতের দশক');
    expect(Ramadan.isQadrNight(27), isTrue);
    expect(Ramadan.isQadrNight(26), isFalse);
    expect(Ramadan.isQadrNight(21), isTrue);
    // প্রতিদিনের কার্ড: আমল/দুআ খালি নয়, কদরের রাতে কদরের দুআ।
    for (var d = 1; d <= 30; d++) {
      final content = Ramadan.contentFor(d);
      expect(content.amal, isNotEmpty);
      expect(content.duaArabic, isNotEmpty);
      expect(content.duaSource, isNotEmpty);
    }
    expect(Ramadan.contentFor(27).duaSource, 'তিরমিজি ৩৫১৩');
    expect(Ramadan.paraFor(12), 12);
  });

  test('চাঁদ সমন্বয় ±১: তালিকা, দিন গণনা, ঈদ, বিশেষ দিন — সব সরে', () async {
    final s = start();
    await PrayerDayService.setMoonOffset(year, 1);
    expect(Ramadan.startOf(year), s.add(const Duration(days: 1)));
    expect(Ramadan.dayNumber(s.add(const Duration(days: 1, hours: 9))), 1);
    expect(Ramadan.eidOf(year), s.add(const Duration(days: 31)));
    final schedule = PrayerDayService.ramadanSchedule(
      now: s.add(const Duration(days: 2)),
    );
    expect(schedule.first.date, s.add(const Duration(days: 1)));
    // বিশেষ দিনের ক্যালেন্ডারেও ঈদ একদিন সরেছে।
    final occ = SpecialDays.occurrences(
      from: s.add(const Duration(days: 28)),
      days: 6,
    );
    final eid = occ.where((o) => o.day.id == 'eid_fitr').toList();
    expect(eid, hasLength(1));
    expect(eid.first.date, s.add(const Duration(days: 31)));

    await PrayerDayService.setMoonOffset(year, -1);
    expect(Ramadan.startOf(year), s.subtract(const Duration(days: 1)));
    expect(Ramadan.eidOf(year), s.add(const Duration(days: 29)));
    // ±১-এর বেশি বসে না।
    await PrayerDayService.setMoonOffset(year, 5);
    expect(PrayerDayService.moonOffset(year), 1);
  });

  test('countdown: সেহরি → ইফতার → পরের সেহরি → ঈদ', () {
    final s = start();
    final schedule = PrayerDayService.ramadanSchedule(
      now: s.add(const Duration(days: 1)),
    );
    final day1 = schedule[0];
    // ভোরে সেহরির শেষের আগে।
    var target = Ramadan.countdownTarget(
      day1.sehriEnd.subtract(const Duration(hours: 1)),
      schedule: schedule,
    );
    expect(target.target, day1.sehriEnd);
    expect(target.label, contains('সেহরি'));
    // দুপুরে ইফতারের দিকে।
    target = Ramadan.countdownTarget(
      day1.sehriEnd.add(const Duration(hours: 3)),
      schedule: schedule,
    );
    expect(target.target, day1.iftar);
    expect(target.label, contains('ইফতার'));
    // ইফতারের পর পরের দিনের সেহরি।
    target = Ramadan.countdownTarget(
      day1.iftar.add(const Duration(hours: 1)),
      schedule: schedule,
    );
    expect(target.target, schedule[1].sehriEnd);
    // রমজান শুরুর আগে প্রথম সেহরি।
    target = Ramadan.countdownTarget(
      s.subtract(const Duration(days: 2)),
      schedule: schedule,
    );
    expect(target.target, day1.sehriEnd);
    // শেষ ইফতারের পর ঈদ।
    target = Ramadan.countdownTarget(
      schedule[29].iftar.add(const Duration(hours: 2)),
      schedule: schedule,
    );
    expect(target.label, contains('ঈদ'));
    expect(Ramadan.countdownLabel(const Duration(hours: 2, minutes: 14, seconds: 36)), '02:14:36');
    expect(Ramadan.countdownLabel(const Duration(days: 2, hours: 3)), contains('2 দিন'));
  });

  test('theme জানালা ও শুক্রবার সংঘর্ষে রমজানের প্রাধান্য', () {
    final s = start();
    // আগের সন্ধ্যা মাগরিবের পর চালু, তার আগে নয়।
    final w = RamadanTheme.windowFor(s.add(const Duration(days: 5)));
    expect(RamadanTheme.activeAt(w.start, enabled: true), isTrue);
    expect(
      RamadanTheme.activeAt(
        w.start.subtract(const Duration(minutes: 1)),
        enabled: true,
      ),
      isFalse,
    );
    expect(RamadanTheme.activeAt(w.end, enabled: true), isFalse);
    expect(
      RamadanTheme.activeAt(s.add(const Duration(days: 5, hours: 12)), enabled: false),
      isFalse,
    );
    // রমজানের ভেতরের শুক্রবার: দুই theme-ই সক্রিয় হতে পারে,
    // app.dart-তে রমজান আগে বেছে নেওয়া হয় (colors-এ ramadan পতাকা)।
    var friday = s;
    while (friday.weekday != DateTime.friday) {
      friday = friday.add(const Duration(days: 1));
    }
    final friNoon = friday.add(const Duration(hours: 12));
    expect(RamadanTheme.activeAt(friNoon, enabled: true), isTrue);
    expect(FridayTheme.activeAt(friNoon, enabled: true), isTrue);
    final colors = RamadanTheme.colors(AppColors.themes[0], RamadanTheme.pairs[0]);
    expect(colors.ramadan, isTrue);
    expect(colors.friday, isFalse);
  });

  test('tick, কাযা, notification পছন্দ save হয়', () async {
    await Hive.box('deen_meta').delete(Ramadan.key);
    await Ramadan.toggleTick(year, 12, 'roza');
    await Ramadan.toggleTick(year, 12, 'tarabi');
    await Ramadan.toggleTick(year, 13, 'roza');
    expect(Ramadan.ticksFor(year, 12), {'roza', 'tarabi'});
    expect(Ramadan.totals(year).roza, 2);
    await Ramadan.toggleTick(year, 12, 'roza');
    expect(Ramadan.totals(year).roza, 1);
    await Ramadan.setQaza(3);
    expect(Ramadan.qaza, 3);
    await Ramadan.saveNotifPrefs(sehriBeforeMin: 45, iftarBeforeOn: false);
    expect(Ramadan.sehriBeforeMin, 45);
    expect(Ramadan.iftarBeforeOn, isFalse);
    expect(Ramadan.sehriBeforeOn, isTrue);
    // Preview-তে পরিষ্কার অবস্থা দেখাতে মুছে দাও (widget test-এর
    // fake-async zone-এ Hive IO আটকে যায়, তাই এখানেই)।
    await Hive.box('deen_meta').delete(Ramadan.key);
  });

  testWidgets('preview: রমজানের পেজ (১২ রমজান)', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final now = start().add(const Duration(days: 11, hours: 15));
    await tester.pumpWidget(_ramadanApp(RamadanScreen(nowOverride: now)));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('১২ রমজান'), findsWidgets);
    expect(find.textContaining('আজকের বিশেষ কার্ড'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(RamadanScreen),
      matchesGoldenFile('goldens/ramadan_page.png'),
    );
  });

  testWidgets('preview: মূল পর্দা রমজান theme + countdown কার্ড', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final now = start().add(const Duration(days: 11, hours: 15));
    await tester.pumpWidget(
      _ramadanApp(
        DashboardScreen(
          themeIndex: ValueNotifier(0),
          onOpenTab: (_) {},
          ramadanNowOverride: now,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('১২ রমজান'), findsWidgets);
    expect(find.textContaining('ইফতারের বাকি'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(DashboardScreen),
      matchesGoldenFile('goldens/ramadan_home.png'),
    );
  });

  testWidgets('ছোট পর্দায় overflow নয় (রমজান পেজ + মূল পর্দা)', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final now = start().add(const Duration(days: 26, hours: 15));
    await tester.pumpWidget(_ramadanApp(RamadanScreen(nowOverride: now)));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    // পুরো তালিকা scroll করে দেখো — কোনো row overflow করে কিনা।
    for (var i = 0; i < 6; i++) {
      await tester.drag(find.byType(ListView), const Offset(0, -900));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(
      _ramadanApp(
        DashboardScreen(
          themeIndex: ValueNotifier(0),
          onOpenTab: (_) {},
          ramadanNowOverride: now,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
  });
}
