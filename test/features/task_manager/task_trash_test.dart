import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/features/task_manager/models/task_cover_config.dart';
import 'package:lifeos/features/task_manager/repositories/task_cover_repository.dart';
import 'package:lifeos/features/task_manager/repositories/task_profile_repository.dart';
import 'package:lifeos/features/task_manager/repositories/task_trash_repository.dart';
import 'package:lifeos/features/task_manager/services/task_operations.dart';

import 'task_manager_test_harness.dart';

void main() {
  final harness = TaskManagerTestHarness();

  setUp(harness.setUp);
  tearDown(harness.tearDown);

  test(
    'soft delete moves a subtree to trash without losing metadata',
    () async {
      final parent = await harness.seedTask(
        id: 'parent-1',
        title: 'মূল কাজ',
        category: 'Study',
      );
      final child = await harness.seedTask(
        id: 'child-1',
        title: 'সাব-কাজ',
        category: 'Study',
        parentId: parent.id,
      );

      final profile = TaskProfileRepository.get(parent.id)
        ..tags = ['পড়া']
        ..notes = 'গুরুত্বপূর্ণ নোট'
        ..relatedTaskIds = [child.id];
      await TaskProfileRepository.put(profile);
      await TaskCoverRepository.put(
        TaskCoverConfig(
          taskId: parent.id,
          mode: TaskCoverConfig.modeCustom,
          imagePath: '/data/covers/parent.jpg',
        ),
      );

      final trashId = await TaskTrashRepository.softDelete([parent, child]);

      expect(trashId, isNotEmpty);
      expect(harness.tasks.values, isEmpty);
      expect(TaskTrashRepository.entries(), hasLength(1));
      expect(TaskTrashRepository.entries().first.count, 2);
      expect(TaskTrashRepository.entries().first.title, 'মূল কাজ');

      // Extension rows are kept so restore has everything it needs.
      expect(TaskProfileRepository.get(parent.id).notes, 'গুরুত্বপূর্ণ নোট');
      expect(
        TaskCoverRepository.get(parent.id).imagePath,
        '/data/covers/parent.jpg',
      );
    },
  );

  test('restore returns original ids, history, relations and cover', () async {
    final parent = await harness.seedTask(
      id: 'parent-1',
      title: 'মূল কাজ',
      category: 'Study',
      history: const [
        {
          'at': '2026-01-01T10:00:00.000',
          'action': 'তৈরি',
          'detail': 'আগের ইতিহাস',
        },
      ],
    );
    final child = await harness.seedTask(
      id: 'child-1',
      title: 'সাব-কাজ',
      category: 'Study',
      parentId: parent.id,
    );
    final profile = TaskProfileRepository.get(parent.id)
      ..tags = ['পড়া']
      ..notes = 'গুরুত্বপূর্ণ নোট'
      ..relatedTaskIds = [child.id];
    await TaskProfileRepository.put(profile);
    await TaskCoverRepository.put(
      TaskCoverConfig(
        taskId: parent.id,
        mode: TaskCoverConfig.modeCustom,
        imagePath: '/data/covers/parent.jpg',
      ),
    );

    final trashId = await TaskTrashRepository.softDelete([parent, child]);
    final count = await TaskTrashRepository.restore(trashId);

    expect(count, 2);
    expect(TaskTrashRepository.entries(), isEmpty);

    final restored = TaskOperations.findById('parent-1');
    expect(restored, isNotNull);
    expect(restored!.title, 'মূল কাজ');
    expect(restored.historyList.first.detail, 'আগের ইতিহাস');
    expect(TaskOperations.childrenOf('parent-1'), hasLength(1));

    final restoredProfile = TaskProfileRepository.get('parent-1');
    expect(restoredProfile.tags, ['পড়া']);
    expect(restoredProfile.notes, 'গুরুত্বপূর্ণ নোট');
    expect(restoredProfile.relatedTaskIds, ['child-1']);

    final cover = TaskCoverRepository.get('parent-1');
    expect(cover.mode, TaskCoverConfig.modeCustom);
    expect(cover.imagePath, '/data/covers/parent.jpg');

    // A second restore must not create duplicates.
    expect(await TaskTrashRepository.restore(trashId), 0);
    expect(harness.tasks.values, hasLength(2));
  });

  test('restore skips ids that are already live', () async {
    final parent = await harness.seedTask(id: 'parent-1', title: 'মূল কাজ');
    final trashId = await TaskTrashRepository.softDelete([parent]);

    await harness.seedTask(id: 'parent-1', title: 'নতুন করে বানানো');

    final restored = await TaskTrashRepository.restore(trashId);
    expect(restored, 0);
    expect(harness.tasks.values.where((t) => t.id == 'parent-1'), hasLength(1));
    expect(TaskOperations.findById('parent-1')!.title, 'নতুন করে বানানো');
  });

  test('purge and clear permanently drop trash entries only', () async {
    final first = await harness.seedTask(id: 'a', title: 'A');
    final second = await harness.seedTask(id: 'b', title: 'B');

    final firstId = await TaskTrashRepository.softDelete([first]);
    final secondId = await TaskTrashRepository.softDelete([second]);
    expect(TaskTrashRepository.entries(), hasLength(2));

    await TaskTrashRepository.purge(firstId);
    expect(
      TaskTrashRepository.entries().map((e) => e.id),
      isNot(contains(firstId)),
    );
    expect(TaskTrashRepository.entries().map((e) => e.id), contains(secondId));

    await TaskTrashRepository.clear();
    expect(TaskTrashRepository.entries(), isEmpty);
  });
}
