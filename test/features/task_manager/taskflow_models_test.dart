import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/features/task_manager/models/taskflow_models.dart';

void main() {
  final created = DateTime.utc(2026, 4, 1, 9, 30);
  final updated = DateTime.utc(2026, 4, 2, 10, 45);

  group('TaskList', () {
    test('round-trips values and preserves unknown future keys', () {
      final list = TaskList(
        id: 'list-1',
        name: 'কাজ',
        description: 'আজকের কাজ',
        parentListId: 'list-0',
        order: 3,
        archived: true,
        createdAt: created,
        updatedAt: updated,
        extra: const {'futureField': 'kept', 'schemaNote': 7},
      );

      final restored = TaskList.fromMap(list.toMap());
      expect(restored.id, 'list-1');
      expect(restored.name, 'কাজ');
      expect(restored.description, 'আজকের কাজ');
      expect(restored.parentListId, 'list-0');
      expect(restored.order, 3);
      expect(restored.archived, isTrue);
      expect(restored.createdAt, created);
      expect(restored.updatedAt, updated);
      expect(restored.extra, {'futureField': 'kept', 'schemaNote': 7});
      expect(restored.toMap()['futureField'], 'kept');
    });

    test('malformed data falls back to safe defaults', () {
      final restored = TaskList.fromMap({
        'id': 42,
        'name': null,
        'order': 'many',
        'archived': 'yes',
        'createdAt': 'not-a-date',
      }, fallbackId: 'fallback-list');

      expect(restored.id, 'fallback-list');
      expect(restored.name, '');
      expect(restored.order, 0);
      expect(restored.archived, isFalse);
      expect(restored.createdAt, isA<DateTime>());
      expect(restored.updatedAt, restored.createdAt);
      expect(restored.schema, TaskflowMap.schemaVersion);
    });

    test('non-map input and empty id use the supplied fallback id', () {
      final fromNull = TaskList.fromMap(null, fallbackId: 'key-1');
      final fromString = TaskList.fromMap('junk', fallbackId: 'key-2');

      expect(fromNull.id, 'key-1');
      expect(fromNull.name, '');
      expect(fromString.id, 'key-2');
    });
  });

  group('Goal', () {
    test('round-trips target date and status', () {
      final goal = Goal(
        id: 'goal-1',
        title: 'সুস্থ থাকা',
        parentGoalId: 'goal-0',
        status: 'done',
        targetDate: updated,
        createdAt: created,
        updatedAt: updated,
      );

      final restored = Goal.fromMap(goal.toMap());
      expect(restored.title, 'সুস্থ থাকা');
      expect(restored.parentGoalId, 'goal-0');
      expect(restored.status, 'done');
      expect(restored.targetDate, updated);
      expect(restored.createdAt, created);
    });

    test('defaults status and tolerates malformed target date', () {
      final restored = Goal.fromMap({
        'id': 'g1',
        'title': 'x',
        'status': 5,
        'targetDate': 'invalid',
      });

      expect(restored.status, 'active');
      expect(restored.targetDate, isNull);
    });
  });

  group('Project', () {
    test('round-trips dates, goal link, and status', () {
      final project = Project(
        id: 'project-1',
        name: 'Taskflow',
        goalId: 'goal-1',
        status: 'paused',
        startAt: created,
        targetDate: updated,
        createdAt: created,
      );

      final restored = Project.fromMap(project.toMap());
      expect(restored.name, 'Taskflow');
      expect(restored.goalId, 'goal-1');
      expect(restored.status, 'paused');
      expect(restored.startAt, created);
      expect(restored.targetDate, updated);
      expect(restored.updatedAt, created);
    });

    test('malformed fields do not throw', () {
      final restored = Project.fromMap({
        'id': 'p1',
        'startAt': 'not-a-date',
        'targetDate': <String, dynamic>{},
      });

      expect(restored.name, '');
      expect(restored.status, 'active');
      expect(restored.startAt, isNull);
      expect(restored.targetDate, isNull);
    });
  });

  group('FocusSession', () {
    test('round-trips timing and mode', () {
      final session = FocusSession(
        id: 'focus-1',
        taskId: 'task-1',
        startedAt: created,
        endedAt: updated,
        minutes: 25,
        mode: 'break',
        createdAt: created,
      );

      final restored = FocusSession.fromMap(session.toMap());
      expect(restored.taskId, 'task-1');
      expect(restored.startedAt, created);
      expect(restored.endedAt, updated);
      expect(restored.minutes, 25);
      expect(restored.mode, 'break');
    });

    test('missing start time falls back to created time', () {
      final restored = FocusSession.fromMap({
        'id': 'f1',
        'createdAt': created.toIso8601String(),
      });

      expect(restored.startedAt, created);
      expect(restored.minutes, 0);
      expect(restored.mode, 'focus');
    });
  });

  group('ActivityHistory', () {
    test('round-trips action and detail', () {
      final activity = ActivityHistory(
        id: 'activity-1',
        taskId: 'task-1',
        at: created,
        action: 'completed',
        detail: 'সম্পন্ন হয়েছে',
        actor: 'user',
        extra: const {'device': 'local'},
      );

      final restored = ActivityHistory.fromMap(activity.toMap());
      expect(restored.taskId, 'task-1');
      expect(restored.at, created);
      expect(restored.action, 'completed');
      expect(restored.detail, 'সম্পন্ন হয়েছে');
      expect(restored.actor, 'user');
      expect(restored.extra, {'device': 'local'});
    });

    test('malformed activity keeps a timestamp', () {
      final restored = ActivityHistory.fromMap({'id': 'a1', 'at': 'bad'});
      expect(restored.at, isA<DateTime>());
      expect(restored.action, '');
    });
  });

  group('AIPlanDraft', () {
    test('round-trips preview and approval state', () {
      final draft = AIPlanDraft(
        id: 'draft-1',
        taskId: 'task-1',
        source: 'ai',
        status: 'approved',
        summary: 'পরিকল্পনা',
        preview: const {
          'steps': ['a', 'b'],
          'note': 'local only',
        },
        createdAt: created,
        updatedAt: updated,
        approvedAt: updated,
      );

      final restored = AIPlanDraft.fromMap(draft.toMap());
      expect(restored.taskId, 'task-1');
      expect(restored.source, 'ai');
      expect(restored.status, 'approved');
      expect(restored.summary, 'পরিকল্পনা');
      expect(restored.preview, {
        'steps': ['a', 'b'],
        'note': 'local only',
      });
      expect(restored.approvedAt, updated);
    });

    test('malformed preview is replaced with an empty map', () {
      final restored = AIPlanDraft.fromMap({
        'id': 'd1',
        'preview': 'not-a-map',
      });

      expect(restored.preview, isEmpty);
      expect(restored.source, 'local');
      expect(restored.status, 'draft');
    });
  });

  group('ReminderRecord', () {
    test('round-trips schedule and status', () {
      final reminder = ReminderRecord(
        id: 'reminder-1',
        taskId: 'task-1',
        scheduledAt: updated,
        status: 'fired',
        createdAt: created,
      );

      final restored = ReminderRecord.fromMap(reminder.toMap());
      expect(restored.taskId, 'task-1');
      expect(restored.scheduledAt, updated);
      expect(restored.status, 'fired');
    });

    test('missing schedule falls back to created time', () {
      final restored = ReminderRecord.fromMap({
        'id': 'r1',
        'createdAt': created.toIso8601String(),
      });

      expect(restored.scheduledAt, created);
      expect(restored.status, 'pending');
    });
  });

  group('schema and unknown data', () {
    test('future schema versions are preserved, not downgraded', () {
      final raw = <String, dynamic>{
        'id': 'future-1',
        'name': 'Future',
        'schema': 99,
        'futureLocalOnly': true,
      };
      final restored = TaskList.fromMap(raw);

      expect(restored.schema, 99);
      expect(restored.extra['futureLocalOnly'], isTrue);
      expect(restored.toMap()['schema'], 99);
      expect(restored.toMap()['futureLocalOnly'], isTrue);
    });

    test('dates accept ISO strings and epoch milliseconds', () {
      final fromString = Goal.fromMap({
        'id': 'g1',
        'createdAt': '2026-01-02T03:04:05.000Z',
      });
      final fromMillis = Goal.fromMap({
        'id': 'g2',
        'createdAt': created.millisecondsSinceEpoch,
      });

      expect(fromString.createdAt, DateTime.utc(2026, 1, 2, 3, 4, 5));
      expect(fromMillis.createdAt, created);
    });

    test('string lists ignore non-string members', () {
      final restored = TaskList.fromMap({
        'id': 'l1',
        'name': 'x',
        'futureList': ['a', 1, null, 'b'],
      });

      expect(restored.extra['futureList'], ['a', 1, null, 'b']);
      expect(TaskflowMap.stringsOf(restored.extra['futureList']), ['a', 'b']);
    });
  });
}
