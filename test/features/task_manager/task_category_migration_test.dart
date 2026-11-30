import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/features/task_manager/models/task_category.dart';
import 'package:lifeos/features/task_manager/models/task_profile.dart';
import 'package:lifeos/features/task_manager/services/task_category_service.dart';
import 'package:lifeos/features/task_manager/services/task_snapshot.dart';
import 'package:lifeos/models/task.dart';

void main() {
  group('category change', () {
    test(
      'blocks save until required fields of the new category are filled',
      () {
        final profile = TaskProfile(
          taskId: 't1',
          fieldsCategory: 'Study',
          fields: const {'subject': 'English', 'chapter': '৩'},
          tags: const ['grammar'],
          notes: 'নোট',
          attachments: const [
            TaskAttachment(name: 'a.jpg', path: '/tmp/a.jpg'),
          ],
          relatedTaskIds: const ['t2'],
        );

        final plan = TaskCategoryService.planChange(profile, 'Development');
        expect(plan.target.key, 'Development');
        expect(plan.canSave, isFalse);
        expect(plan.missingLabels, contains('প্রজেক্ট'));

        final errors = TaskCategoryService.validate('Development', const {});
        expect(errors.containsKey('project'), isTrue);

        final ok = TaskCategoryService.validate('Development', const {
          'project': 'LifeOS',
          'feature': 'Task Manager',
        });
        expect(ok, isEmpty);
      },
    );

    test('moves incompatible values to legacy instead of deleting them', () {
      final profile = TaskProfile(
        taskId: 't1',
        fieldsCategory: 'Study',
        fields: const {
          'subject': 'English',
          'chapter': '৩',
          'study_minutes': 30,
        },
      );

      final plan = TaskCategoryService.planChange(profile, 'Exercise');
      expect(plan.hasLegacy, isTrue);
      expect(plan.movedToLegacy['subject'], 'English');
      expect(plan.movedToLegacy['study_minutes'], 30);

      TaskCategoryService.applyPlan(profile, plan);
      expect(profile.fieldsCategory, 'Exercise');
      expect(profile.fields, isEmpty);
      expect(profile.legacyFields['subject'], 'English');
      expect(profile.legacyFields['chapter'], '৩');
    });

    test('repeat category moves keep the original legacy data', () {
      final profile = TaskProfile(
        taskId: 't1',
        fieldsCategory: 'Study',
        fields: const {'subject': 'English'},
        legacyFields: const {'old_key': 'old value'},
      );

      final first = TaskCategoryService.planChange(profile, 'Reading');
      TaskCategoryService.applyPlan(profile, first);
      expect(profile.legacyFields['old_key'], 'old value');
      expect(profile.legacyFields['subject'], 'English');

      final second = TaskCategoryService.planChange(profile, 'Study');
      TaskCategoryService.applyPlan(profile, second);
      expect(profile.legacyFields['old_key'], 'old value');
      expect(profile.legacyFields['subject'], 'English');
    });

    test(
      'custom category is preserved verbatim and has no required fields',
      () {
        final plan = TaskCategoryService.planChange(
          TaskProfile(taskId: 't1'),
          'গবেষণা',
        );
        expect(plan.target.key, 'গবেষণা');
        expect(plan.target.builtIn, isFalse);
        expect(plan.canSave, isTrue);

        final resolved = TaskCategoryCatalog.resolve('গবেষণা');
        expect(resolved.label, 'গবেষণা');
        // Unknown values are not silently rewritten to a built-in key.
        expect(resolved.key, 'গবেষণা');
      },
    );
  });

  group('data preservation', () {
    test('snapshot round-trip preserves id, history, notes and completion', () {
      final task = Task(
        id: 'stable-id',
        title: 'Quran Reading',
        description: 'সূরা কাহাফ',
        priority: 2,
        createdAt: DateTime(2026, 2, 3, 4, 5),
        deadline: DateTime(2026, 2, 4, 18),
        isCompleted: true,
        completedAt: DateTime(2026, 2, 4, 17),
        estimatedMinutes: 25,
        actualMinutes: 20,
        category: 'Deen',
        history: [
          {
            'at': '2026-02-04T17:00:00.000',
            'action': 'শেষ',
            'detail': 'কাজটি শেষ হলো ✓',
          },
        ],
      );

      final restored = TaskSnapshot.fromMap(TaskSnapshot.toMap(task));
      expect(restored.id, 'stable-id');
      expect(restored.title, 'Quran Reading');
      expect(restored.isCompleted, isTrue);
      expect(restored.completedAt, DateTime(2026, 2, 4, 17));
      expect(restored.historyList, hasLength(1));
      expect(restored.historyList.first.action, 'শেষ');
      expect(restored.category, 'Deen');
    });
  });
}
