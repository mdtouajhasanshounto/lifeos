import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/features/task_manager/screens/taskflow_calendar_screen.dart';
import 'package:lifeos/features/task_manager/screens/taskflow_kanban_screen.dart';
import 'package:lifeos/features/task_manager/screens/taskflow_workspace_screen.dart';
import 'package:lifeos/features/task_manager/services/task_operations.dart';
import 'package:lifeos/features/task_manager/services/task_template_service.dart';
import 'package:lifeos/features/task_manager/services/taskflow_board_service.dart';
import 'package:lifeos/models/task.dart';
import 'package:lifeos/theme/app_theme.dart';

import 'task_manager_test_harness.dart';

void main() {
  final harness = TaskManagerTestHarness();

  setUp(harness.setUp);
  tearDown(harness.tearDown);

  Widget app(Widget home) {
    return MaterialApp(theme: AppTheme.build(AppColors.obsidian), home: home);
  }

  Task sample({
    String id = 't1',
    String title = 'কাজ',
    DateTime? deadline,
    String? status,
    bool isCompleted = false,
    int priority = 1,
    String? listId,
    List<String>? tags,
  }) {
    return Task(
      id: id,
      title: title,
      priority: priority,
      createdAt: DateTime(2026, 12, 1),
      deadline: deadline,
      isCompleted: isCompleted,
      status: status,
      listId: listId,
      tags: tags,
    );
  }

  group('calendar logic', () {
    test('groups by local deadline day and keeps no-deadline separate', () {
      final grouped = TaskflowBoard.calendar([
        sample(id: 'a', deadline: DateTime(2026, 12, 17, 9)),
        sample(id: 'b', deadline: DateTime(2026, 12, 17, 21)),
        sample(id: 'c', deadline: DateTime(2026, 12, 18, 9)),
        sample(id: 'd'),
      ]);

      expect(grouped.byDay[DateTime(2026, 12, 17)], hasLength(2));
      expect(grouped.byDay[DateTime(2026, 12, 18)], hasLength(1));
      expect(grouped.noDeadline.single.id, 'd');
    });

    test('week is Monday-first and month grid covers six weeks', () {
      // 2026-12-17 is a Thursday.
      final week = TaskflowBoard.weekOf(DateTime(2026, 12, 17));
      expect(week.first, DateTime(2026, 12, 14));
      expect(week.last, DateTime(2026, 12, 20));

      final grid = TaskflowBoard.monthGrid(DateTime(2026, 12, 17));
      expect(grid, hasLength(42));
      expect(grid.first.weekday, DateTime.monday);
      expect(
        grid.any((day) => TaskflowBoard.isSameDay(day, DateTime(2026, 12, 31))),
        isTrue,
      );
    });

    test('overdue excludes completed and no-deadline tasks', () {
      final now = DateTime(2026, 12, 17, 12);
      expect(
        TaskflowBoard.isOverdue(
          sample(deadline: DateTime(2026, 12, 16)),
          now: now,
        ),
        isTrue,
      );
      expect(
        TaskflowBoard.isOverdue(
          sample(deadline: DateTime(2026, 12, 16), isCompleted: true),
          now: now,
        ),
        isFalse,
      );
      expect(TaskflowBoard.isOverdue(sample(), now: now), isFalse);
    });

    test('reschedule preserves id, metadata and time of day', () async {
      final task = await TaskOperations.createTask(
        title: 'পড়া',
        deadline: DateTime(2026, 12, 17, 9, 30),
        listId: 'list-1',
        tags: ['focus'],
      );
      final historyBefore = task.historyList.length;

      await TaskOperations.reschedule(task, DateTime(2026, 12, 20, 9, 30));

      final saved = TaskOperations.findById(task.id)!;
      expect(saved.id, task.id);
      expect(saved.deadline, DateTime(2026, 12, 20, 9, 30));
      expect(saved.listId, 'list-1');
      expect(saved.tags, ['focus']);
      expect(saved.historyList.length, greaterThan(historyBefore));
    });
  });

  group('kanban logic', () {
    test('maps tasks to columns, completion wins over stale status', () {
      final board = TaskflowBoard.kanban([
        sample(id: 'a'),
        sample(id: 'b', status: 'in_progress'),
        sample(id: 'c', status: 'blocked'),
        sample(id: 'd', status: 'todo', isCompleted: true),
      ]);

      expect(board['todo']!.single.id, 'a');
      expect(board['in_progress']!.single.id, 'b');
      expect(board['blocked']!.single.id, 'c');
      expect(board['done']!.single.id, 'd');
    });

    test('moveToStatus completes, reopens and preserves the task', () async {
      final task = await TaskOperations.createTask(
        title: 'ভিডিও',
        listId: 'list-1',
        tags: ['youtube'],
      );

      await TaskOperations.moveToStatus(task, 'in_progress');
      expect(task.status, 'in_progress');
      expect(task.isCompleted, isFalse);

      await TaskOperations.moveToStatus(task, 'done');
      expect(task.isCompleted, isTrue);
      expect(task.status, 'done');
      expect(task.completedAt, isNotNull);

      await TaskOperations.moveToStatus(task, 'blocked');
      expect(task.isCompleted, isFalse);
      expect(task.status, 'blocked');
      expect(task.id, isNotEmpty);
      expect(task.listId, 'list-1');
      expect(task.tags, ['youtube']);
      // One record only: moving never duplicates the task.
      expect(harness.tasks.values.where((t) => t.id == task.id), hasLength(1));
    });

    test('filters apply without modifying records', () {
      final tasks = [
        sample(
          id: 'a',
          title: 'Grammar',
          priority: 2,
          listId: 'list-1',
          tags: ['study'],
          deadline: DateTime(2026, 12, 16),
        ),
        sample(id: 'b', title: 'বাজার', priority: 0),
      ];
      final now = DateTime(2026, 12, 17);

      expect(
        TaskflowBoard.applyFilter(
          tasks,
          const TaskflowFilter(query: 'gram'),
          now: now,
        ).single.id,
        'a',
      );
      expect(
        TaskflowBoard.applyFilter(
          tasks,
          const TaskflowFilter(overdueOnly: true),
          now: now,
        ).single.id,
        'a',
      );
      expect(
        TaskflowBoard.applyFilter(
          tasks,
          const TaskflowFilter(tag: 'STUDY'),
          now: now,
        ).single.id,
        'a',
      );
      expect(tasks, hasLength(2));
    });
  });

  group('calendar and kanban widgets', () {
    testWidgets('calendar renders month, today shortcut and empty states', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(const Scaffold(body: TaskflowCalendarView())),
      );
      await tester.pump(const Duration(milliseconds: 60));

      expect(find.text('আজ'), findsOneWidget);
      expect(find.text('মাস'), findsOneWidget);

      // The no-deadline section sits below the month grid, so the lazy
      // list has to be scrolled before it is built.
      await tester.drag(find.byType(ListView), const Offset(0, -700));
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.textContaining('তারিখ ছাড়া কাজ'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('kanban renders columns, counts and empty states', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await TaskOperations.createTask(title: 'বাকি কাজ');
        final doing = await TaskOperations.createTask(title: 'চলতি কাজ');
        await TaskOperations.moveToStatus(doing, 'in_progress');
      });

      await tester.pumpWidget(app(const Scaffold(body: TaskflowKanbanView())));
      await tester.pump(const Duration(milliseconds: 60));

      expect(find.text('বাকি'), findsWidgets);
      expect(find.text('চলছে'), findsWidgets);
      expect(find.text('আটকে'), findsWidgets);
      expect(find.text('শেষ'), findsWidgets);
      expect(find.text('বাকি কাজ'), findsOneWidget);
      expect(find.text('চলতি কাজ'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('workspace exposes calendar and kanban tabs at 720x1600', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(720, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.runAsync(() => TaskTemplateService.ensureYoutubeTemplate());
      await tester.pumpWidget(app(const TaskflowWorkspaceScreen()));
      await tester.pump(const Duration(milliseconds: 60));

      // নতুন ৫ chip: ক্যালেন্ডার ও বোর্ড সরাসরি উপরে।
      await tester.tap(find.text('ক্যালেন্ডার').first);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(TaskflowCalendarView), findsOneWidget);

      expect(find.text('বোর্ড'), findsWidgets);
      await tester.tap(find.text('বোর্ড').first);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(TaskflowKanbanView), findsOneWidget);

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
