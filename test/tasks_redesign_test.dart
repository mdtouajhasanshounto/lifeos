import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/features/task_manager/models/taskflow_models.dart';
import 'package:lifeos/features/task_manager/repositories/taskflow_repositories.dart';
import 'package:lifeos/features/task_manager/screens/task_today_view.dart';
import 'package:lifeos/features/task_manager/screens/taskflow_calendar_screen.dart';
import 'package:lifeos/features/task_manager/screens/taskflow_kanban_screen.dart';
import 'package:lifeos/features/task_manager/screens/taskflow_workspace_screen.dart';
import 'package:lifeos/features/task_manager/services/task_operations.dart';
import 'package:lifeos/features/task_manager/services/task_quick_parse_service.dart';
import 'package:lifeos/features/task_manager/services/task_template_service.dart';
import 'package:lifeos/features/task_manager/services/taskflow_board_service.dart';
import 'package:lifeos/models/task.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/ocean_background.dart';

import 'features/task_manager/task_manager_test_harness.dart';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    if (!File(path).existsSync()) return;
    final bytes = await File(path).readAsBytes();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

/// কার্ডের নকশা/তরঙ্গ আস্তে নড়ে, তাই সামান্য pixel পার্থক্য মাফ।
class _TolerantComparator extends LocalFileComparator {
  _TolerantComparator(super.testFile);

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final result = await GoldenFileComparator.compareLists(
      imageBytes,
      await getGoldenBytes(golden),
    );
    if (!result.passed && result.diffPercent <= 0.02) return true;
    if (!result.passed) {
      throw FlutterError(await generateFailureOutput(result, golden, basedir));
    }
    return result.passed;
  }
}

Task _task(
  String id, {
  DateTime? deadline,
  int priority = 1,
  bool completed = false,
  DateTime? completedAt,
  bool archived = false,
  String? status,
}) {
  return Task(
    id: id,
    title: id,
    priority: priority,
    createdAt: DateTime(2026, 12, 1),
    deadline: deadline,
    isCompleted: completed,
    completedAt: completedAt,
    archived: archived,
    status: status,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  goldenFileComparator = _TolerantComparator(
    Uri.parse('test/tasks_redesign_test.dart'),
  );

  final harness = TaskManagerTestHarness();
  setUp(harness.setUp);
  tearDown(harness.tearDown);

  setUpAll(() async {
    await _loadFont('Roboto', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/Roboto-Bold.ttf',
    ]);
    await _loadFont('MaterialIcons', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
    await _loadFont('NotoSansBengali', [
      '/usr/share/fonts/truetype/noto/NotoSansBengali-Regular.ttf',
      '/usr/share/fonts/truetype/noto/NotoSansBengali-Bold.ttf',
    ]);
    await _loadFont('NotoColorEmoji', [
      '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf',
    ]);
  });

  ThemeData theme() {
    final base = AppTheme.build(AppColors.obsidian);
    return base.copyWith(
      textTheme: base.textTheme.apply(
        fontFamily: 'NotoSansBengali',
        fontFamilyFallback: const ['NotoColorEmoji', 'Roboto'],
      ),
    );
  }

  group('আজ ভাগ করা logic', () {
    final now = DateTime(2026, 12, 18, 10);

    test('মেয়াদ পেরিয়েছে / আজ / শেষ হয়েছে ঠিকমতো ভাগ হয়', () {
      final groups = TaskflowBoard.todayGroups([
        _task('overdue', deadline: DateTime(2026, 12, 17, 23)),
        _task('today-urgent', deadline: DateTime(2026, 12, 18, 9), priority: 2),
        _task('today', deadline: DateTime(2026, 12, 18, 20)),
        _task('no-date'),
        _task('tomorrow', deadline: DateTime(2026, 12, 19, 9)),
        _task(
          'done-today',
          deadline: DateTime(2026, 12, 18, 8),
          completed: true,
          completedAt: DateTime(2026, 12, 18, 9, 30),
        ),
        _task(
          'done-yesterday',
          completed: true,
          completedAt: DateTime(2026, 12, 17, 21),
        ),
        _task(
          'done-legacy',
          deadline: DateTime(2026, 12, 18, 7),
          completed: true,
        ),
        _task('archived', deadline: DateTime(2026, 12, 18, 12), archived: true),
      ], now: now);

      expect(groups.overdue.map((t) => t.id), ['overdue']);
      // জরুরি আগে, তারপর deadline, deadline-ছাড়া শেষে।
      expect(groups.today.map((t) => t.id), [
        'today-urgent',
        'today',
        'no-date',
      ]);
      expect(
        groups.doneToday.map((t) => t.id),
        containsAll(['done-today', 'done-legacy']),
      );
      expect(
        groups.doneToday.map((t) => t.id),
        isNot(contains('done-yesterday')),
      );
    });

    test('আজ সকালে মেয়াদ গেলেও আজ ভাগেই থাকে, overdue নয়', () {
      final groups = TaskflowBoard.todayGroups([
        _task('morning', deadline: DateTime(2026, 12, 18, 7)),
      ], now: now);
      expect(groups.overdue, isEmpty);
      expect(groups.today.single.id, 'morning');
    });
  });

  group('ক্যালেন্ডার বিন্দু হিসাব', () {
    final now = DateTime(2026, 12, 18, 10);

    test('লাল/সোনালি/সবুজ/নীল নিয়ম', () {
      // আগের দিনের বাকি = লাল, শেষ = সবুজ।
      expect(
        TaskflowBoard.dayDots(
          [
            _task('a', deadline: DateTime(2026, 12, 16, 9)),
            _task('b', deadline: DateTime(2026, 12, 16, 10), completed: true),
          ],
          DateTime(2026, 12, 16),
          now: now,
        ),
        [TaskDayDot.overdue, TaskDayDot.done],
      );
      // আজকের বাকি = সোনালি।
      expect(
        TaskflowBoard.dayDots(
          [_task('a', deadline: DateTime(2026, 12, 18, 20))],
          DateTime(2026, 12, 18),
          now: now,
        ),
        [TaskDayDot.urgentOrToday],
      );
      // সামনের সাধারণ = নীল; সামনের জরুরি = সোনালি + নীল।
      expect(
        TaskflowBoard.dayDots(
          [_task('a', deadline: DateTime(2026, 12, 20, 9))],
          DateTime(2026, 12, 20),
          now: now,
        ),
        [TaskDayDot.upcoming],
      );
      expect(
        TaskflowBoard.dayDots(
          [_task('a', deadline: DateTime(2026, 12, 20, 9), priority: 2)],
          DateTime(2026, 12, 20),
          now: now,
        ),
        [TaskDayDot.urgentOrToday, TaskDayDot.upcoming],
      );
      // খালি দিন / আর্কাইভ = বিন্দু নেই।
      expect(
        TaskflowBoard.dayDots(const [], DateTime(2026, 12, 20), now: now),
        isEmpty,
      );
      expect(
        TaskflowBoard.dayDots(
          [_task('a', deadline: DateTime(2026, 12, 16, 9), archived: true)],
          DateTime(2026, 12, 16),
          now: now,
        ),
        isEmpty,
      );
    });
  });

  group('ঝটপট parser', () {
    test('“কাল সকালে বাজার” — deadline কাল, নাম পরিষ্কার', () {
      final parsed = TaskQuickParse.parse('কাল সকালে বাজার');
      expect(parsed.parsed, isTrue);
      expect(parsed.deadline, isNotNull);
      final tomorrow = DateTime.now().add(const Duration(days: 1));
      expect(parsed.deadline!.day, tomorrow.day);
      expect(parsed.deadline!.month, tomorrow.month);
      expect(parsed.deadline!.hour, 9);
      expect(parsed.title, 'বাজার');
    });

    test('“জরুরি” লিখলে priority 2', () {
      final parsed = TaskQuickParse.parse('কাল সকালে জরুরি পড়া শেষ করব');
      expect(parsed.priority, 2);
      expect(parsed.deadline, isNotNull);
    });

    test('সাধারণ লেখায় ভুয়া deadline বসে না', () {
      final parsed = TaskQuickParse.parse('নোটবুক কেনা');
      expect(parsed.deadline, isNull);
      expect(parsed.title, 'নোটবুক কেনা');
    });

    test('createFromText সত্যিই কাজ বানায় parser-এর মান দিয়ে', () async {
      final task = await TaskQuickParse.createFromText('কাল সকালে জরুরি বাজার');
      expect(task.deadline, isNotNull);
      expect(task.priority, 2);
      expect(TaskOperations.findById(task.id), isNotNull);
    });
  });

  group('বোর্ড অবস্থা বদল', () {
    test('moveToStatus column বদলায়, শেষ column-এ complete হয়', () async {
      final task = await TaskOperations.createTask(title: 'বোর্ডের কাজ');
      expect(TaskflowBoard.columnOf(task), TaskOperations.statusTodo);

      await TaskOperations.moveToStatus(task, TaskOperations.statusInProgress);
      var saved = TaskOperations.findById(task.id)!;
      expect(TaskflowBoard.columnOf(saved), TaskOperations.statusInProgress);
      expect(saved.isCompleted, isFalse);

      await TaskOperations.moveToStatus(task, TaskOperations.statusBlocked);
      saved = TaskOperations.findById(task.id)!;
      expect(TaskflowBoard.columnOf(saved), TaskOperations.statusBlocked);

      await TaskOperations.moveToStatus(task, TaskOperations.statusDone);
      saved = TaskOperations.findById(task.id)!;
      expect(saved.isCompleted, isTrue);
      expect(TaskflowBoard.columnOf(saved), TaskOperations.statusDone);

      final board = TaskflowBoard.kanban([saved]);
      expect(board[TaskOperations.statusDone]!.single.id, task.id);
      expect(board[TaskOperations.statusTodo], isEmpty);
    });
  });

  group('widget', () {
    Future<void> seedPreviewTasks() async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      await harness.tasks.addAll([
        _task(
          't-overdue',
          deadline: today
              .subtract(const Duration(days: 1))
              .add(const Duration(hours: 18)),
          priority: 2,
        )..title = 'বিদ্যুৎ বিল দেওয়া',
        _task(
          't-today-urgent',
          deadline: today.add(const Duration(hours: 17)),
          priority: 2,
          status: 'in_progress',
        )..title = 'ইংরেজি Grammar পড়া',
        _task(
          't-today',
          deadline: today.add(const Duration(hours: 20)),
          priority: 1,
        )..title = 'কালকের বাজারের তালিকা',
        _task('t-nodate', priority: 0)..title = 'নোটবুক কেনা',
        _task(
          't-done',
          deadline: today.add(const Duration(hours: 7)),
          completed: true,
          completedAt: today.add(const Duration(hours: 8)),
          status: 'done',
        )..title = 'ফজরের পর কুরআন পড়া',
        _task(
          't-tomorrow',
          deadline: today.add(const Duration(days: 1, hours: 9)),
          priority: 2,
        )..title = 'সকালে বাজার করা',
        _task(
          't-blocked',
          deadline: today.add(const Duration(days: 2, hours: 12)),
          priority: 1,
          status: 'blocked',
        )..title = 'ভিডিও এডিট — ফুটেজ বাকি',
        _task(
          't-later',
          deadline: today.add(const Duration(days: 4, hours: 10)),
          priority: 1,
        )..title = 'APK reverse শেখা',
      ]);
      await ReminderRecordRepository.save(
        ReminderRecord(
          id: 'rem-1',
          taskId: 't-today-urgent',
          scheduledAt: today.add(const Duration(hours: 16, minutes: 30)),
          createdAt: now,
          extra: const {'enabled': true, 'kind': 'custom'},
        ),
      );
    }

    testWidgets('কাজ পর্দা: ৫ chip, আরও grid থেকে সব view', (tester) async {
      tester.view.physicalSize = const Size(430, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      await tester.runAsync(() async {
        await seedPreviewTasks();
        // Templates view initState-এ Hive write করে; fake zone-এ সেটা
        // আটকে tearDown ঝুলিয়ে দেয়, তাই আগেই বসিয়ে রাখি।
        await TaskTemplateService.ensureYoutubeTemplate();
      });
      await tester.pumpWidget(
        MaterialApp(theme: theme(), home: const TaskflowWorkspaceScreen()),
      );
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('কাজ'), findsWidgets);
      for (final label in ['আজ', 'ক্যালেন্ডার', 'বোর্ড', 'লক্ষ্য', 'আরও']) {
        expect(find.text(label), findsWidgets, reason: label);
      }
      // আজ view-র তিন ভাগ।
      expect(find.text('মেয়াদ পেরিয়েছে'), findsOneWidget);
      expect(find.text('শেষ হয়েছে'), findsWidgets);
      expect(find.text('বিদ্যুৎ বিল দেওয়া'), findsOneWidget);

      // ক্যালেন্ডার chip।
      await tester.tap(find.text('ক্যালেন্ডার').first);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(TaskflowCalendarView), findsOneWidget);
      expect(find.text('মেয়াদ পেরিয়েছে'), findsWidgets); // legend

      // বোর্ড chip।
      await tester.tap(find.text('বোর্ড').first);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(TaskflowKanbanView), findsOneWidget);
      expect(find.text('যোগ করুন'), findsWidgets);

      // আরও grid: সব পুরনো feature আছে।
      await tester.tap(find.text('আরও').first);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      for (final label in [
        'ওভারভিউ',
        'তালিকা',
        'প্রকল্প',
        'সব কাজ',
        'রিমাইন্ডার',
        'টেমপ্লেট',
        'পরিকল্পনা',
        'ফোকাস',
        'রিসাইকেল বিন',
        'Edit Center',
      ]) {
        expect(find.text(label), findsWidgets, reason: label);
      }
      await tester.tap(find.text('ওভারভিউ').first);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('আজকের অগ্রগতি'), findsOneWidget);

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
    });

    testWidgets('আজ: গোল টিক দিলে শেষ হয়, SnackBar undo ফেরায়', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await harness.tasks.add(
          _task('tick-1', deadline: DateTime.now())..title = 'টিক দেওয়ার কাজ',
        );
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: theme(),
          home: const Scaffold(body: TaskTodayView()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('টিক দেওয়ার কাজ'), findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('tick-tick-1')));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump(const Duration(milliseconds: 600));
      expect(harness.tasks.values.single.isCompleted, isTrue);
      expect(find.text('ফেরাও'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));

      await tester.runAsync(() async {
        await tester.tap(find.byType(SnackBarAction));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pump(const Duration(milliseconds: 600));
      expect(harness.tasks.values.single.isCompleted, isFalse);

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('preview: আজ + ক্যালেন্ডার + বোর্ড পাশাপাশি', (tester) async {
      tester.view.physicalSize = const Size(1320, 940);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      await tester.runAsync(seedPreviewTasks);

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
                  child: OceanBackground(intensity: 0.55, child: child),
                ),
              ),
            ],
          ),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: theme(),
          builder: (context, child) => DefaultTextStyle.merge(
            style: const TextStyle(
              fontFamily: 'NotoSansBengali',
              fontFamilyFallback: ['NotoColorEmoji', 'Roboto'],
            ),
            child: child!,
          ),
          home: Scaffold(
            backgroundColor: const Color(0xFF080B16),
            body: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                panel('☀️ আজ', const TaskTodayView()),
                panel('📅 ক্যালেন্ডার', const TaskflowCalendarView()),
                panel('🗂️ বোর্ড', const TaskflowKanbanView()),
              ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 900));

      await expectLater(
        find.byType(Scaffold).first,
        matchesGoldenFile('goldens/tasks_preview.png'),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
