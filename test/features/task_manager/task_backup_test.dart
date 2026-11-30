import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/features/task_manager/models/task_cover_config.dart';
import 'package:lifeos/features/task_manager/repositories/task_cover_repository.dart';
import 'package:lifeos/features/task_manager/repositories/task_profile_repository.dart';
import 'package:lifeos/features/task_manager/repositories/task_template_repository.dart';
import 'package:lifeos/features/task_manager/services/task_backup_service.dart';
import 'package:lifeos/features/task_manager/services/task_operations.dart';

import 'task_manager_test_harness.dart';

void main() {
  final harness = TaskManagerTestHarness();

  setUp(harness.setUp);
  tearDown(harness.tearDown);

  Future<void> seed() async {
    final task = await harness.seedTask(
      id: 'keep-1',
      title: 'বাজার করা',
      category: 'Shopping',
    );
    final profile = TaskProfileRepository.get(task.id)
      ..tags = ['বাজার']
      ..notes = 'ব্যক্তিগত নোট'
      ..fields = {'store': 'সদর বাজার'}
      ..fieldsCategory = 'Shopping';
    await TaskProfileRepository.put(profile);
    await TaskCoverRepository.put(
      TaskCoverConfig(
        taskId: task.id,
        mode: TaskCoverConfig.modeCustom,
        imagePath: '/data/covers/custom.jpg',
      ),
    );
    await TaskTemplateRepository.save(
      TaskTemplate(
        id: 'tpl-1',
        name: 'বাজার টেমপ্লেট',
        title: 'বাজার করা',
        category: 'Shopping',
        createdAt: DateTime(2026, 1, 1),
      ),
    );
  }

  test('export payload is scoped to task_manager only', () async {
    await seed();

    final payload = TaskBackupService.buildPayload();

    expect(payload['scope'], 'task_manager');
    expect(payload['app'], 'lifeos');
    expect(payload['schema'], TaskBackupService.schemaVersion);
    expect((payload['tasks'] as List), hasLength(1));
    expect((payload['profiles'] as List), hasLength(1));
    expect((payload['covers'] as List), hasLength(1));
    expect((payload['templates'] as List), hasLength(1));

    final json = TaskBackupService.exportJson();
    final decoded = jsonDecode(json) as Map<String, dynamic>;
    expect(decoded.keys.toSet(), isNot(contains('notes')));
    expect(decoded['scope'], 'task_manager');
  });

  test(
    'merge import restores missing tasks without duplicate records',
    () async {
      await seed();
      final backup = TaskBackupService.exportJson();

      final existing = TaskOperations.findById('keep-1')!;
      await existing.delete();

      final first = await TaskBackupService.importJson(backup);
      expect(first.ok, isTrue);
      expect(first.addedTasks, 1);
      expect(first.skippedTasks, 0);

      final restored = TaskOperations.findById('keep-1');
      expect(restored, isNotNull);
      expect(restored!.title, 'বাজার করা');
      expect(harness.tasks.values.where((t) => t.id == 'keep-1'), hasLength(1));

      final second = await TaskBackupService.importJson(backup);
      expect(second.addedTasks, 0);
      expect(second.skippedTasks, 1);
      expect(harness.tasks.values.where((t) => t.id == 'keep-1'), hasLength(1));
    },
  );

  test('merge import never overwrites a custom cover image', () async {
    await seed();
    final incoming = jsonEncode({
      'scope': 'task_manager',
      'schema': 1,
      'tasks': const [],
      'profiles': const [],
      'covers': [
        {'taskId': 'keep-1', 'mode': 'style', 'styleKey': 'shopping:1'},
      ],
      'templates': const [],
    });

    final result = await TaskBackupService.importJson(incoming);
    expect(result.ok, isTrue);
    expect(result.importedCovers, 0);

    final cover = TaskCoverRepository.get('keep-1');
    expect(cover.mode, TaskCoverConfig.modeCustom);
    expect(cover.imagePath, '/data/covers/custom.jpg');
  });

  test('existing profile data survives a merge import', () async {
    await seed();
    final incoming = jsonEncode({
      'scope': 'task_manager',
      'tasks': const [],
      'profiles': [
        {
          'taskId': 'keep-1',
          'notes': 'অন্য নোট',
          'tags': ['ভিন্ন'],
        },
      ],
      'covers': const [],
      'templates': const [],
    });

    final result = await TaskBackupService.importJson(incoming);
    expect(result.importedProfiles, 0);

    final profile = TaskProfileRepository.get('keep-1');
    expect(profile.notes, 'ব্যক্তিগত নোট');
    expect(profile.tags, ['বাজার']);
  });

  test('invalid or foreign files are rejected without touching data', () async {
    await seed();

    final malformed = await TaskBackupService.importJson('এটা JSON নয়');
    expect(malformed.ok, isFalse);
    expect(malformed.summary, isNotEmpty);

    final foreign = await TaskBackupService.importJson(
      jsonEncode({'scope': 'collection_studio', 'tasks': []}),
    );
    expect(foreign.ok, isFalse);

    expect(harness.tasks.values, hasLength(1));
    expect(TaskProfileRepository.get('keep-1').notes, 'ব্যক্তিগত নোট');
  });
}
