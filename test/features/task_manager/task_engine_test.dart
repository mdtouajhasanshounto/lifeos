import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/features/task_manager/models/taskflow_models.dart';
import 'package:lifeos/features/task_manager/repositories/task_profile_repository.dart';
import 'package:lifeos/features/task_manager/repositories/task_trash_repository.dart';
import 'package:lifeos/features/task_manager/repositories/taskflow_repositories.dart';
import 'package:lifeos/features/task_manager/services/reschedule_service.dart';
import 'package:lifeos/features/task_manager/services/task_activity_service.dart';
import 'package:lifeos/features/task_manager/services/task_duplicate_service.dart';
import 'package:lifeos/features/task_manager/services/task_operations.dart';
import 'package:lifeos/features/task_manager/services/taskflow_link_service.dart';
import 'package:lifeos/models/task.dart';

import 'task_manager_test_harness.dart';

void main() {
  final harness = TaskManagerTestHarness();
  final created = DateTime.utc(2026, 1, 1, 9);

  setUp(harness.setUp);
  tearDown(harness.tearDown);

  Map<String, dynamic> daily() => {
    'unit': 'daily',
    'interval': 1,
    'hour': 18,
    'minute': 0,
  };

  Future<Task> addTask(Task task) async {
    await harness.tasks.add(task);
    return task;
  }

  group('completion engine', () {
    test(
      'completion records status, updatedAt, history and activity',
      () async {
        final task = await harness.seedTask(id: 't1', title: 'কাজ');

        await TaskOperations.setCompleted(task, true);

        expect(task.isCompleted, isTrue);
        expect(task.completedAt, isNotNull);
        expect(task.status, TaskOperations.statusDone);
        expect(task.updatedAt!.isAfter(task.createdAt), isTrue);
        expect(task.id, 't1');
        expect(task.historyList.first.action, 'শেষ');
        expect(TaskActivityService.lastAction('t1'), 'completed');
        expect(TaskOperations.findById('t1'), isNotNull);
      },
    );

    test('repeated completion is idempotent', () async {
      final task = await harness.seedTask(id: 't2', title: 'কাজ');

      final first = await TaskOperations.setCompleted(task, true);
      final second = await TaskOperations.setCompleted(task, true);

      expect(first, isNull);
      expect(second, isNull);
      expect(harness.tasks.values, hasLength(1));
      expect(
        TaskActivityService.forTask('t2')
            .where((entry) => entry.action == 'completed'),
        hasLength(1),
      );
    });

    test('reopening preserves identity and resets status', () async {
      final task = await harness.seedTask(id: 't3', title: 'ফেরানো কাজ');
      await TaskOperations.setCompleted(task, true);

      await TaskOperations.setCompleted(task, false);

      expect(task.isCompleted, isFalse);
      expect(task.completedAt, isNull);
      expect(task.status, TaskOperations.statusTodo);
      expect(task.id, 't3');
      expect(task.title, 'ফেরানো কাজ');
      expect(task.historyList.map((e) => e.action), contains('ফেরানো'));
      expect(TaskActivityService.lastAction('t3'), 'reopened');
      expect(TaskOperations.findById('t3'), isNotNull);
    });

    test('legacy task with no Taskflow fields completes safely', () async {
      final task = await harness.seedTask(id: 'legacy', title: 'পুরোনো কাজ');
      expect(task.listId, isNull);
      expect(task.tags, isNull);

      await TaskOperations.setCompleted(task, true);

      expect(task.isCompleted, isTrue);
      expect(task.status, TaskOperations.statusDone);
      expect(task.seriesId, isNull);
      expect(task.id, 'legacy');
      expect(task.title, 'পুরোনো কাজ');
      expect(TaskOperations.findById('legacy')!.title, 'পুরোনো কাজ');
      expect(TaskOperations.linkProblems(task), isEmpty);
    });
  });

  group('archive and restore', () {
    test(
      'archive flags the task and restore clears it without deleting',
      () async {
        final task = await harness.seedTask(id: 'a1', title: 'আর্কাইভ কাজ');

        await TaskOperations.archive(task, true);
        expect(task.archived, isTrue);
        expect(task.updatedAt!.isAfter(task.createdAt), isTrue);
        expect(TaskActivityService.lastAction('a1'), 'archived');
        expect(TaskOperations.findById('a1'), isNotNull);

        await TaskOperations.restore(task);
        expect(task.archived, isFalse);
        expect(TaskActivityService.lastAction('a1'), 'restored');
        expect(harness.tasks.values, hasLength(1));
      },
    );

    test('restore from trash delegates to the existing repository', () async {
      final task = await harness.seedTask(id: 'a2', title: 'ট্র্যাশ কাজ');
      final trashId = await TaskTrashRepository.softDelete([task]);

      final restored = await TaskOperations.restoreFromTrash(trashId);

      expect(restored, 1);
      expect(TaskOperations.findById('a2'), isNotNull);
      expect(TaskOperations.findById('a2')!.title, 'ট্র্যাশ কাজ');
    });
  });

  group('metadata updates', () {
    test('applies and normalizes all Taskflow metadata fields', () async {
      final task = await harness.seedTask(id: 'm1', title: 'মেটাডেটা');
      final before = task.updatedAt;
      final listId = await TaskListRepository.save(
        TaskList(id: '', name: 'Work', createdAt: created),
      );

      await TaskOperations.updateMetadata(task, {
        'listId': '  $listId ',
        'status': 'in_progress',
        'tags': [' a ', 'A', 'b', '', 3],
        'seriesId': ' series-1 ',
        'dependencyIds': [' t0 ', 't0', 'm1', 't2'],
        'templateId': ' tpl-1 ',
        'futureKey': 'ignored',
      });

      expect(task.listId, listId);
      expect(task.status, 'in_progress');
      expect(task.tags, ['a', 'b']);
      expect(task.seriesId, 'series-1');
      expect(task.dependencyIds, ['t0', 't2']);
      expect(task.templateId, 'tpl-1');
      expect(task.updatedAt!.isAfter(before!), isTrue);
      expect(task.historyList.first.action, 'সম্পাদনা');
      expect(TaskActivityService.lastAction('m1'), 'metadata');
    });

    test(
      'unknown references are preserved and reported, never dropped',
      () async {
        final task = await harness.seedTask(id: 'm2', title: 'ভাঙা লিংক');

        await TaskOperations.updateMetadata(task, {
          'listId': 'missing-list',
          'templateId': 'missing-template',
          'dependencyIds': ['missing-task'],
        });

        expect(task.listId, 'missing-list');
        expect(task.templateId, 'missing-template');
        expect(task.dependencyIds, ['missing-task']);

        final problems = TaskOperations.linkProblems(task);
        expect(problems.any((p) => p.contains('missing list')), isTrue);
        expect(problems.any((p) => p.contains('missing template')), isTrue);
        expect(problems.any((p) => p.contains('missing task')), isTrue);
      },
    );

    test('blank values clear safely and unknown keys are ignored', () async {
      final task = await harness.seedTask(id: 'm3', title: 'ফাঁকা');
      await TaskOperations.updateMetadata(task, {
        'listId': 'list-1',
        'tags': ['x'],
      });

      await TaskOperations.updateMetadata(task, {
        'listId': '   ',
        'tags': <String>[],
      });
      expect(task.listId, isNull);
      expect(task.tags, isNull);

      final historyLength = task.history?.length ?? 0;
      await TaskOperations.updateMetadata(task, {'unknown': 'value'});
      expect(task.history?.length ?? 0, historyLength);
      expect(task.id, 'm3');
    });
  });

  group('rescheduling', () {
    test('persists a new deadline with history and activity', () async {
      final task = await harness.seedTask(id: 'r1', title: 'সময়');
      final date = DateTime(2026, 6, 1, 18);

      await TaskOperations.reschedule(task, date, reason: 'পুনরায় সাজানো');

      expect(task.deadline, date);
      expect(task.updatedAt!.isAfter(task.createdAt), isTrue);
      expect(task.historyList.first.action, 'ডেডলাইন');
      expect(TaskActivityService.lastAction('r1'), 'rescheduled');
      expect(TaskOperations.findById('r1'), isNotNull);
    });

    test('suggestion waits for unfinished dependencies', () async {
      final now = DateTime(2026, 1, 2, 9);
      final dependency = Task(
        id: 'dep',
        title: 'নির্ভরশীল',
        createdAt: created,
        deadline: DateTime(2026, 1, 10, 18),
      );
      final task = Task(
        id: 'main',
        title: 'মূল',
        createdAt: created,
        dependencyIds: const ['dep'],
      );

      final pending = RescheduleService.suggest(
        task,
        now: now,
        dependencies: [dependency],
      );
      expect(pending.date.isAfter(DateTime(2026, 1, 10, 18)), isTrue);
      expect(pending.reason, contains('নির্ভরশীল'));

      dependency.isCompleted = true;
      final unblocked = RescheduleService.suggest(
        task,
        now: now,
        dependencies: [dependency],
      );
      expect(unblocked.reason, isNot(contains('নির্ভরশীল')));
    });
  });

  group('focus sessions', () {
    test('records a session and activity for each focus block', () async {
      final task = await harness.seedTask(id: 'f1', title: 'ফোকাস');

      await TaskOperations.addFocusMinutes(task, 25);
      await TaskOperations.addFocusMinutes(task, 15);

      expect(task.actualMinutes, 40);
      final sessions = FocusSessionRepository.all();
      expect(sessions, hasLength(2));
      expect(sessions.every((session) => session.taskId == 'f1'), isTrue);
      expect(sessions.map((session) => session.minutes).toSet(), {25, 15});
      expect(
        TaskActivityService.forTask('f1').where((e) => e.action == 'focus'),
        hasLength(2),
      );
    });
  });

  group('recurrence', () {
    test('spawns one linked occurrence carrying Taskflow fields', () async {
      final task = await addTask(
        Task(
          id: 'rec-1',
          title: 'দৈনিক',
          createdAt: created,
          recurrence: daily(),
          listId: 'list-1',
          tags: const ['a'],
          dependencyIds: const ['dep'],
          templateId: 'tpl',
        ),
      );

      final spawned = await TaskOperations.setCompleted(task, true);

      expect(spawned, isNotNull);
      expect(spawned!.id, isNot(task.id));
      expect(task.seriesId, 'rec-1');
      expect(spawned.seriesId, 'rec-1');
      expect(spawned.listId, 'list-1');
      expect(spawned.tags, ['a']);
      expect(spawned.dependencyIds, ['dep']);
      expect(spawned.templateId, 'tpl');
      expect(spawned.status, TaskOperations.statusTodo);
      expect(spawned.isCompleted, isFalse);
      expect(spawned.recurrenceObj, isNotNull);
      expect(spawned.historyList.first.action, 'তৈরি');
      expect(task.isCompleted, isTrue);
      expect(harness.tasks.values, hasLength(2));
    });

    test('same series and deadline never spawns twice', () async {
      final task = await addTask(
        Task(
          id: 'rec-2',
          title: 'দৈনিক',
          createdAt: created,
          recurrence: daily(),
        ),
      );
      final recurrence = task.recurrenceObj!;

      final first = await TaskOperations.spawnNextOccurrence(task, recurrence);
      final second = await TaskOperations.spawnNextOccurrence(task, recurrence);

      expect(second.id, first.id);
      expect(harness.tasks.values, hasLength(2));
      expect(
        harness.tasks.values.where(
          (t) => t.id != task.id && t.seriesId == task.id,
        ),
        hasLength(1),
      );
    });

    test('reopen and re-complete reuses the existing occurrence', () async {
      final task = await addTask(
        Task(
          id: 'rec-3',
          title: 'দৈনিক',
          createdAt: created,
          recurrence: daily(),
        ),
      );

      await TaskOperations.setCompleted(task, true);
      await TaskOperations.setCompleted(task, false);
      await TaskOperations.setCompleted(task, true);

      expect(harness.tasks.values, hasLength(2));
      expect(
        harness.tasks.values.where(
          (t) => t.id != task.id && t.seriesId == task.id,
        ),
        hasLength(1),
      );
    });
  });

  group('duplication', () {
    test('creates a fresh standalone copy and keeps the original', () async {
      final source = await addTask(
        Task(
          id: 'src-1',
          title: 'মূল কাজ',
          createdAt: created,
          listId: 'list-1',
          tags: const ['x'],
          dependencyIds: const ['d'],
          templateId: 'tpl',
          items: const [
            {'name': 'milk', 'qty': 1.0},
          ],
          actualMinutes: 30,
          isCompleted: true,
          archived: true,
          expectedCost: 50,
        ),
      );
      final profile = TaskProfileRepository.get(source.id)
        ..tags = ['পড়া']
        ..notes = 'নোট';
      await TaskProfileRepository.put(profile);

      final copy = await TaskDuplicateService.duplicate(source);

      expect(copy.id, isNot(source.id));
      expect(copy.id.trim(), isNotEmpty);
      expect(copy.title, 'মূল কাজ');
      expect(copy.listId, 'list-1');
      expect(copy.tags, ['x']);
      expect(copy.dependencyIds, ['d']);
      expect(copy.templateId, 'tpl');
      expect(copy.items, [
        {'name': 'milk', 'qty': 1.0},
      ]);
      expect(copy.isCompleted, isFalse);
      expect(copy.completedAt, isNull);
      expect(copy.actualMinutes, 0);
      expect(copy.archived, isFalse);
      expect(copy.status, TaskOperations.statusTodo);
      expect(copy.seriesId, isNull);
      expect(copy.historyList.first.action, 'নকল');
      expect(TaskActivityService.lastAction(copy.id), 'duplicated');

      final original = TaskOperations.findById('src-1');
      expect(original, isNotNull);
      expect(original!.isCompleted, isTrue);
      expect(original.actualMinutes, 30);
      expect(harness.tasks.values, hasLength(2));

      expect(TaskProfileRepository.get(copy.id).tags, ['পড়া']);
      expect(TaskProfileRepository.get(copy.id).notes, 'নোট');
      expect(TaskProfileRepository.get(source.id).notes, 'নোট');
    });
  });

  group('links and progress', () {
    test('list resolution and progress count only assigned tasks', () async {
      final listId = await TaskListRepository.save(
        TaskList(id: '', name: 'Work', createdAt: created),
      );
      final a = await harness.seedTask(id: 'p1', title: 'A');
      final b = await harness.seedTask(id: 'p2', title: 'B');
      await TaskOperations.updateMetadata(a, {'listId': listId});
      await TaskOperations.updateMetadata(b, {'listId': listId});
      await TaskOperations.setCompleted(a, true);

      expect(TaskOperations.listOf(a)!.name, 'Work');
      expect(TaskflowLinkService.listOf(b)!.id, listId);
      expect(TaskOperations.listProgress(listId), (done: 1, total: 2));
      expect(TaskflowProgress.forList(listId, harness.tasks.values), (
        done: 1,
        total: 2,
      ));
    });

    test('resolves goal and project relations without mutation', () async {
      final goalId = await GoalRepository.save(
        Goal(id: '', title: 'Health', createdAt: created),
      );
      final projectId = await ProjectRepository.save(
        Project(id: '', name: 'Run', goalId: goalId, createdAt: created),
      );

      final project = TaskflowLinkService.projectById(projectId)!;
      expect(TaskflowLinkService.goalOfProject(project)!.title, 'Health');
      expect(TaskflowLinkService.projectsOfGoal(goalId).map((p) => p.id), [
        projectId,
      ]);
    });
  });
}
