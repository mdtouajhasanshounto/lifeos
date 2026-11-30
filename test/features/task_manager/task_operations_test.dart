import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/features/task_manager/services/task_operations.dart';

import 'task_manager_test_harness.dart';

void main() {
  final harness = TaskManagerTestHarness();

  setUp(harness.setUp);
  tearDown(harness.tearDown);

  test('completing a task keeps its id, title and history', () async {
    final task = await harness.seedTask(
      id: 'stable-id',
      title: 'English Grammar',
      category: 'Study',
    );

    final spawned = await TaskOperations.setCompleted(task, true);

    expect(spawned, isNull);
    expect(task.isCompleted, isTrue);
    expect(task.completedAt, isNotNull);
    expect(task.historyList.first.action, 'শেষ');

    final live = TaskOperations.findById('stable-id');
    expect(live, isNotNull);
    expect(live!.title, 'English Grammar');
    expect(live.isCompleted, isTrue);
  });

  test(
    'reopening clears the completion timestamp without deleting data',
    () async {
      final task = await harness.seedTask(id: 'stable-id', title: 'কাজ');
      await TaskOperations.setCompleted(task, true);
      await TaskOperations.setCompleted(task, false);

      expect(task.isCompleted, isFalse);
      expect(task.completedAt, isNull);
      expect(task.historyList.map((e) => e.action), contains('ফেরানো'));
      expect(TaskOperations.findById('stable-id'), isNotNull);
    },
  );

  test('archive only flags the task, it never deletes the record', () async {
    final task = await harness.seedTask(
      id: 'archived-id',
      title: 'আর্কাইভ কাজ',
    );

    await TaskOperations.archive(task, true);
    expect(task.archived, isTrue);
    expect(TaskOperations.findById('archived-id'), isNotNull);

    await TaskOperations.archive(task, false);
    expect(task.archived, isFalse);
    expect(harness.tasks.values, hasLength(1));
  });

  test('focus minutes accumulate on the original task', () async {
    final task = await harness.seedTask(id: 'stable-id', title: 'কাজ');

    await TaskOperations.addFocusMinutes(task, 25);
    await TaskOperations.addFocusMinutes(task, 15);

    expect(task.actualMinutes, 40);
    expect(task.historyList.first.detail, '15 মিনিট ফোকাস সেশন');
  });
}
