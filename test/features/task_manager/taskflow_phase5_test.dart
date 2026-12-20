import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/features/task_manager/repositories/taskflow_repositories.dart';
import 'package:lifeos/features/task_manager/screens/taskflow_reminders_screen.dart';
import 'package:lifeos/features/task_manager/services/task_operations.dart';
import 'package:lifeos/features/task_manager/services/task_reminder_service.dart';
import 'package:lifeos/models/task.dart';
import 'package:lifeos/theme/app_theme.dart';

import 'task_manager_test_harness.dart';

class FakeGateway implements ReminderNotificationGateway {
  final scheduled = <int, DateTime>{};
  bool enabled = true;
  bool exact = true;

  @override
  Future<ReminderScheduleResult> schedule({
    required int id,
    required String title,
    required String body,
    required DateTime when,
    required String payload,
  }) async {
    if (!enabled) return ReminderScheduleResult.permissionDenied;
    scheduled[id] = when;
    return exact
        ? ReminderScheduleResult.scheduledExact
        : ReminderScheduleResult.scheduledInexact;
  }

  @override
  Future<void> cancel(int id) async => scheduled.remove(id);

  @override
  Future<Set<int>> pendingIds() async => scheduled.keys.toSet();

  @override
  Future<bool> notificationsEnabled() async => enabled;

  @override
  Future<bool> exactAllowed() async => exact;

  @override
  Future<bool> requestPermission() async => enabled;
}

void main() {
  final harness = TaskManagerTestHarness();
  late FakeGateway gateway;

  setUp(() async {
    await harness.setUp();
    gateway = FakeGateway();
    TaskReminderService.debugUseGateway(gateway);
  });
  tearDown(() async {
    TaskReminderService.debugReset();
    await harness.tearDown();
  });

  Widget app(Widget home) {
    return MaterialApp(theme: AppTheme.build(AppColors.obsidian), home: home);
  }

  DateTime future([int hours = 5]) =>
      DateTime.now().add(Duration(hours: hours));

  group('reminder service', () {
    test('stable notification id and duplicate prevention', () async {
      final task = await TaskOperations.createTask(title: 'পড়া');
      final when = future();
      final first = await TaskReminderService.createCustom(
        task: task,
        scheduledAt: when,
        title: 'মনে করো',
      );
      final second = await TaskReminderService.createCustom(
        task: task,
        scheduledAt: when,
        title: 'মনে করো',
      );

      expect(second.id, first.id);
      expect(TaskReminderService.forTask(task.id), hasLength(1));
      expect(
        TaskReminderService.notificationIdFor(first.id),
        TaskReminderService.notificationIdFor(second.id),
      );
      expect(gateway.scheduled, hasLength(1));
    });

    test('multiple relative reminders and deadline reschedule', () async {
      final deadline = future(48);
      final task = await TaskOperations.createTask(
        title: 'ভিডিও',
        deadline: deadline,
      );
      await TaskReminderService.addRelative(task, [60, 1440, 60]);
      expect(TaskReminderService.forTask(task.id), hasLength(2));
      expect(gateway.scheduled, hasLength(2));

      final next = deadline.add(const Duration(days: 1));
      await TaskOperations.reschedule(task, next);
      final records = TaskReminderService.forTask(task.id);
      expect(
        records.map((r) => r.scheduledAt).toSet(),
        {
          next.subtract(const Duration(minutes: 60)),
          next.subtract(const Duration(minutes: 1440)),
        },
      );
    });

    test('enable/disable, snooze and dismiss', () async {
      final task = await TaskOperations.createTask(title: 'কাজ');
      var record = await TaskReminderService.createCustom(
        task: task,
        scheduledAt: future(),
      );
      final id = TaskReminderService.notificationIdFor(record.id);
      expect(gateway.scheduled.containsKey(id), isTrue);

      record = await TaskReminderService.setEnabled(record, false);
      expect(gateway.scheduled.containsKey(id), isFalse);

      record = await TaskReminderService.setEnabled(record, true);
      expect(gateway.scheduled.containsKey(id), isTrue);

      final now = DateTime.now();
      record = await TaskReminderService.snooze(
        record,
        by: const Duration(minutes: 10),
        now: now,
      );
      expect(record.scheduledAt, now.add(const Duration(minutes: 10)));

      record = await TaskReminderService.dismiss(record);
      expect(record.status, TaskReminderService.statusDismissed);
      expect(gateway.scheduled.containsKey(id), isFalse);
      // Dismiss never deletes the task.
      expect(TaskOperations.findById(task.id), isNotNull);
    });

    test('past reminder expires and permission denial is reported',
        () async {
      final task = await TaskOperations.createTask(title: 'কাজ');
      final past = await TaskReminderService.createCustom(
        task: task,
        scheduledAt: DateTime.now().subtract(const Duration(hours: 1)),
      );
      expect(
        ReminderRecordRepository.get(past.id)!.status,
        TaskReminderService.statusExpired,
      );

      gateway.enabled = false;
      final record = await TaskReminderService.createCustom(
        task: task,
        scheduledAt: future(),
        title: 'পরে',
      );
      final result = await TaskReminderService.scheduleRecord(record);
      expect(result, ReminderScheduleResult.permissionDenied);
    });

    test('reconcile cancels orphans and reschedules future records',
        () async {
      final task = await TaskOperations.createTask(title: 'কাজ');
      final record = await TaskReminderService.createCustom(
        task: task,
        scheduledAt: future(),
      );
      gateway.scheduled[310000] = future(); // orphan in our id range
      gateway.scheduled.remove(
        TaskReminderService.notificationIdFor(record.id),
      );

      await TaskReminderService.reconcile();

      expect(gateway.scheduled.containsKey(310000), isFalse);
      expect(
        gateway.scheduled.containsKey(
          TaskReminderService.notificationIdFor(record.id),
        ),
        isTrue,
      );
    });
  });

  group('task lifecycle', () {
    test('complete cancels, reopen reschedules, archive cancels', () async {
      final task = await TaskOperations.createTask(title: 'কাজ');
      final record = await TaskReminderService.createCustom(
        task: task,
        scheduledAt: future(),
      );
      final id = TaskReminderService.notificationIdFor(record.id);

      await TaskOperations.setCompleted(task, true);
      expect(gateway.scheduled.containsKey(id), isFalse);
      expect(TaskReminderService.forTask(task.id), hasLength(1));

      await TaskOperations.setCompleted(task, false);
      expect(gateway.scheduled.containsKey(id), isTrue);

      await TaskOperations.archive(task, true);
      expect(gateway.scheduled.containsKey(id), isFalse);

      await TaskOperations.restore(task);
      expect(gateway.scheduled.containsKey(id), isTrue);
    });

    test('delete removes reminders; recurrence inherits relative only',
        () async {
      final deadline = future(72);
      final task = await TaskOperations.createTask(
        title: 'প্রতিদিন পড়া',
        deadline: deadline,
      );
      await TaskOperations.updateMetadata(task, {
        'recurrence': const Recurrence(unit: 'daily', interval: 1).toMap(),
      });
      await TaskReminderService.addRelative(task, [60]);
      await TaskReminderService.createCustom(
        task: task,
        scheduledAt: future(2),
        title: 'একবারের',
      );

      final occurrence = await TaskOperations.setCompleted(task, true);
      expect(occurrence, isNotNull);
      final inherited = TaskReminderService.forTask(occurrence!.id);
      expect(inherited, hasLength(1));
      expect(
        TaskReminderService.kindOf(inherited.single),
        TaskReminderService.kindRelative,
      );
      expect(
        inherited.single.scheduledAt,
        occurrence.deadline!.subtract(const Duration(minutes: 60)),
      );

      await TaskOperations.deleteSubtree(occurrence);
      expect(TaskReminderService.forTask(occurrence.id), isEmpty);
    });

    test('payload routing handles tap, snooze, dismiss and missing task',
        () async {
      final task = await TaskOperations.createTask(title: 'কাজ');
      final record = await TaskReminderService.createCustom(
        task: task,
        scheduledAt: future(),
      );
      final payload = TaskReminderService.payloadFor(record);

      expect(await TaskReminderService.handlePayload(payload), task.id);
      expect(
        await TaskReminderService.handlePayload(
          payload,
          actionId: 'snooze10',
        ),
        isNull,
      );
      expect(
        await TaskReminderService.handlePayload(
          'task|missing-id|${record.id}',
        ),
        isNull,
      );
      expect(
        await TaskReminderService.handlePayload('salah|fajr|2026-12-17'),
        isNull,
      );
    });
  });

  group('reminders UI', () {
    testWidgets('empty state renders', (tester) async {
      await tester.pumpWidget(
        app(const Scaffold(body: TaskflowRemindersView())),
      );
      await tester.pump(const Duration(milliseconds: 60));

      expect(find.textContaining('কোনো রিমাইন্ডার নেই'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('populated state renders at 720x1600', (tester) async {
      tester.view.physicalSize = const Size(720, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.runAsync(() async {
        final task = await TaskOperations.createTask(title: 'আজকের কাজ');
        await TaskReminderService.createCustom(
          task: task,
          scheduledAt: DateTime.now().add(const Duration(hours: 2)),
        );
      });

      await tester.pumpWidget(
        app(const Scaffold(body: TaskflowRemindersView())),
      );
      await tester.pump(const Duration(milliseconds: 60));

      expect(find.text('আজকের কাজ'), findsOneWidget);
      expect(find.textContaining('আজ'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
