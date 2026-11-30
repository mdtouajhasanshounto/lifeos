import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/features/task_manager/repositories/task_manager_boxes.dart';
import 'package:lifeos/features/task_manager/repositories/task_manager_migrations.dart';
import 'package:lifeos/features/task_manager/repositories/task_profile_repository.dart';

import 'task_manager_test_harness.dart';

void main() {
  final harness = TaskManagerTestHarness();

  setUp(harness.setUp);
  tearDown(harness.tearDown);

  test('migration records a schema version exactly once', () async {
    expect(TaskManagerSchema.version, TaskManagerSchema.currentVersion);

    await TaskManagerSchema.migrate();
    expect(TaskManagerSchema.version, TaskManagerSchema.currentVersion);

    final meta = TaskManagerBoxes.box(TaskManagerBoxes.meta);
    expect(meta.get('migrated_at'), isA<String>());
  });

  test('legacy task records are never rewritten or deleted', () async {
    await harness.seedTask(id: 'legacy-1', title: 'পুরোনো কাজ');
    await harness.seedTask(id: 'legacy-2', title: 'আরেকটি কাজ');

    await TaskManagerSchema.migrate();

    expect(harness.tasks.values, hasLength(2));
    expect(harness.tasks.values.map((t) => t.title).toSet(), {
      'পুরোনো কাজ',
      'আরেকটি কাজ',
    });
    expect(harness.tasks.values.map((t) => t.id).toSet(), {
      'legacy-1',
      'legacy-2',
    });
  });

  test(
    'unreadable extension rows are removed but valid profiles are kept',
    () async {
      final box = TaskManagerBoxes.box(TaskManagerBoxes.profiles);
      await box.put('broken', 'not-a-map');
      await box.put('repair-me', {'notes': 'নোট আছে'});
      await box.put('valid', {
        'taskId': 'valid',
        'tags': ['ঠিক আছে'],
        'notes': 'সংরক্ষিত',
      });

      await TaskManagerSchema.migrate();

      expect(box.get('broken'), isNull);
      expect(TaskProfileRepository.get('repair-me').taskId, 'repair-me');
      expect(TaskProfileRepository.get('repair-me').notes, 'নোট আছে');
      expect(TaskProfileRepository.get('valid').tags, ['ঠিক আছে']);
      expect(TaskProfileRepository.get('valid').notes, 'সংরক্ষিত');
    },
  );

  test('missing profile ids degrade to a blank profile, not a crash', () {
    final profile = TaskProfileRepository.get('ghost-task');
    expect(profile.taskId, 'ghost-task');
    expect(profile.isEmpty, isTrue);
    expect(profile.fields, isEmpty);
    expect(profile.tags, isEmpty);
  });
}
