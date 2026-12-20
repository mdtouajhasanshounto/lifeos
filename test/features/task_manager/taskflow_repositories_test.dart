import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/features/task_manager/models/taskflow_models.dart';
import 'package:lifeos/features/task_manager/repositories/task_manager_boxes.dart';
import 'package:lifeos/features/task_manager/repositories/taskflow_repositories.dart';

import 'task_manager_test_harness.dart';

void main() {
  final harness = TaskManagerTestHarness();
  final created = DateTime.utc(2026, 5, 1, 12);

  setUp(harness.setUp);
  tearDown(harness.tearDown);

  test(
    'saving an empty id assigns a stable UUID and preserves the row',
    () async {
      final id = await TaskListRepository.save(
        TaskList(id: '   ', name: 'ইনবক্স', createdAt: created),
      );

      expect(id.trim(), isNotEmpty);
      expect(id, isNot('   '));

      final stored = TaskListRepository.get(id);
      expect(stored, isNotNull);
      expect(stored!.id, id);
      expect(stored.name, 'ইনবক্স');
      expect(TaskListRepository.get(id)!.id, id);
    },
  );

  test('all() ignores non-map rows and keeps map rows', () async {
    await TaskManagerBoxes.box(TaskManagerBoxes.lists).put('bad', 'not-a-map');
    await TaskManagerBoxes.box(TaskManagerBoxes.lists)
        .put('bad2', <int, int>{1: 2});
    await TaskListRepository.save(
      TaskList(id: 'good', name: 'Good', createdAt: created),
    );

    final values = TaskListRepository.all();
    expect(values.map((item) => item.id).toSet(), {'bad2', 'good'});
    expect(values.map((item) => item.id), isNot(contains('bad')));
  });

  test('all() sorts lists by order then name', () async {
    await TaskListRepository.save(
      TaskList(id: 'b', name: 'B', order: 2, createdAt: created),
    );
    await TaskListRepository.save(
      TaskList(id: 'a', name: 'A', order: 1, createdAt: created),
    );
    await TaskListRepository.save(
      TaskList(id: 'c', name: 'C', order: 2, createdAt: created),
    );

    expect(TaskListRepository.all().map((item) => item.id), ['a', 'b', 'c']);
  });

  test('every Taskflow entity round-trips through its repository', () async {
    final goalId = await GoalRepository.save(
      Goal(id: '', title: 'লক্ষ্য', createdAt: created),
    );
    final projectId = await ProjectRepository.save(
      Project(id: '', name: 'প্রজেক্ট', goalId: goalId, createdAt: created),
    );
    final focusId = await FocusSessionRepository.save(
      FocusSession(
        id: '',
        taskId: 'task-1',
        startedAt: created,
        minutes: 25,
        createdAt: created,
      ),
    );
    final activityId = await ActivityHistoryRepository.save(
      ActivityHistory(id: '', taskId: 'task-1', at: created, action: 'created'),
    );
    final draftId = await AIPlanDraftRepository.save(
      AIPlanDraft(
        id: '',
        taskId: 'task-1',
        summary: 'খসড়া',
        preview: const {
          'steps': ['one'],
        },
        createdAt: created,
      ),
    );
    final reminderId = await ReminderRecordRepository.save(
      ReminderRecord(
        id: '',
        taskId: 'task-1',
        scheduledAt: created,
        createdAt: created,
      ),
    );

    expect(GoalRepository.get(goalId)!.title, 'লক্ষ্য');
    expect(ProjectRepository.get(projectId)!.goalId, goalId);
    expect(FocusSessionRepository.get(focusId)!.minutes, 25);
    expect(ActivityHistoryRepository.get(activityId)!.action, 'created');
    expect(AIPlanDraftRepository.get(draftId)!.preview, {
      'steps': ['one'],
    });
    expect(ReminderRecordRepository.get(reminderId)!.scheduledAt, created);
  });

  test('unknown local fields survive a repository save/get cycle', () async {
    await TaskManagerBoxes.box(TaskManagerBoxes.goals).put('goal-future', {
      'id': 'goal-future',
      'title': 'ভবিষ্যৎ',
      'createdAt': created.toIso8601String(),
      'updatedAt': created.toIso8601String(),
      'schema': 99,
      'futureLocalField': {'nested': true},
    });

    final restored = GoalRepository.get('goal-future')!;
    expect(restored.schema, 99);
    expect(restored.extra, {
      'futureLocalField': {'nested': true},
    });

    await GoalRepository.save(restored);
    final reread = GoalRepository.get('goal-future')!;
    expect(reread.schema, 99);
    expect(reread.extra, {
      'futureLocalField': {'nested': true},
    });
  });

  test('get() returns null for missing or malformed rows', () async {
    await TaskManagerBoxes.box(TaskManagerBoxes.projects).put('broken', 7);

    expect(ProjectRepository.get('missing'), isNull);
    expect(ProjectRepository.get('broken'), isNull);
  });
}
