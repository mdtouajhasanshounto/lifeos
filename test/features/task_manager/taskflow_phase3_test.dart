import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/features/task_manager/models/taskflow_models.dart';
import 'package:lifeos/features/task_manager/repositories/taskflow_repositories.dart';
import 'package:lifeos/features/task_manager/screens/taskflow_workspace_screen.dart';
import 'package:lifeos/features/task_manager/services/task_operations.dart';
import 'package:lifeos/features/task_manager/services/task_template_service.dart';
import 'package:lifeos/services/task_brain.dart';
import 'package:lifeos/theme/app_theme.dart';

import 'task_manager_test_harness.dart';

void main() {
  final harness = TaskManagerTestHarness();

  setUp(harness.setUp);
  tearDown(harness.tearDown);

  Widget app(Widget home) {
    return MaterialApp(theme: AppTheme.build(AppColors.obsidian), home: home);
  }

  group('central engine creation and metadata', () {
    test(
      'createTask, addSubtask and deleteSubtree go through the engine',
      () async {
        final parent = await TaskOperations.createTask(title: 'Parent');
        final child = await TaskOperations.addSubtask(parent, 'Child');

        expect(child.parentId, parent.id);
        expect(child.category, parent.category);
        expect(TaskOperations.childrenOf(parent.id), hasLength(1));

        final deleted = await TaskOperations.deleteSubtree(parent);
        expect(deleted, 2);
        expect(TaskOperations.findById(parent.id), isNull);
        expect(TaskOperations.findById(child.id), isNull);
      },
    );

    test(
      'updateMetadata persists legacy and Taskflow fields together',
      () async {
        final task = await TaskOperations.createTask(title: 'Old title');
        final deadline = DateTime(2026, 12, 20, 9);

        await TaskOperations.updateMetadata(task, {
          'title': 'New title',
          'description': 'Details',
          'category': 'Study',
          'deadline': deadline,
          'estimatedMinutes': 45,
          'listId': 'list-1',
          'status': 'in_progress',
          'tags': ['focus', 'focus'],
        });

        final saved = TaskOperations.findById(task.id)!;
        expect(saved.title, 'New title');
        expect(saved.description, 'Details');
        expect(saved.category, 'Study');
        expect(saved.deadline, deadline);
        expect(saved.estimatedMinutes, 45);
        expect(saved.listId, 'list-1');
        expect(saved.status, 'in_progress');
        expect(saved.tags, ['focus']);
        expect(saved.updatedAt, isNotNull);
      },
    );

    test('Bengali natural-language parsing still fills task fields', () {
      final brain = TaskBrain.analyze('কাল সকালে জরুরি পড়া শেষ করব');
      expect(brain, isNotNull);
      expect(brain!.deadline, isNotNull);
      expect(brain.priority, 2);
    });
  });

  group('taskflow workspace', () {
    testWidgets('empty states render and every tab is reachable', (
      tester,
    ) async {
      await tester.runAsync(() => TaskTemplateService.ensureYoutubeTemplate());
      await tester.pumpWidget(app(const TaskflowWorkspaceScreen()));
      await tester.pump(const Duration(milliseconds: 60));

      // নতুন কাজ পর্দা: header 'কাজ', প্রথম chip আজ; বাকি view 'আরও'-তে।
      expect(find.text('কাজ'), findsWidgets);
      expect(find.text('আজ কোনো কাজ নেই'), findsOneWidget);

      await tester.tap(find.text('আরও').first);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('ওভারভিউ').first);
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.text('আজকের অগ্রগতি'), findsWidgets);

      await tester.tap(find.text('আরও').first);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('তালিকা').first);
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.textContaining('কোনো TaskList নেই'), findsOneWidget);
      expect(find.text('সাজাও'), findsOneWidget);

      await tester.tap(find.text('আরও').first);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('প্রকল্প').first);
      await tester.pump(const Duration(milliseconds: 60));

      await tester.tap(find.text('লক্ষ্য').first);
      await tester.pump(const Duration(milliseconds: 60));

      await tester.tap(find.text('আরও').first);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('সব কাজ').first);
      await tester.pump(const Duration(milliseconds: 60));

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('populated list, project and goal states render', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final now = DateTime(2026, 12, 17);
        await TaskListRepository.save(
          TaskList(id: 'list-1', name: 'পড়াশোনা', createdAt: now),
        );
        await GoalRepository.save(
          Goal(id: 'goal-1', title: 'ইংরেজি শেখা', createdAt: now),
        );
        await ProjectRepository.save(
          Project(
            id: 'project-1',
            name: 'Grammar Project',
            goalId: 'goal-1',
            createdAt: now,
          ),
        );
        await TaskOperations.createTask(
          title: 'Grammar practice',
          listId: 'list-1',
        );
      });

      await tester.runAsync(() => TaskTemplateService.ensureYoutubeTemplate());
      await tester.pumpWidget(app(const TaskflowWorkspaceScreen()));
      await tester.pump(const Duration(milliseconds: 60));

      await tester.tap(find.text('আরও').first);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('তালিকা').first);
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.text('পড়াশোনা'), findsWidgets);

      await tester.tap(find.text('আরও').first);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('প্রকল্প').first);
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.text('Grammar Project'), findsWidgets);

      await tester.tap(find.text('লক্ষ্য').first);
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.text('ইংরেজি শেখা'), findsWidgets);

      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('720x1600 layout has no overflow', (tester) async {
      tester.view.physicalSize = const Size(720, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.runAsync(() => TaskTemplateService.ensureYoutubeTemplate());
      await tester.pumpWidget(app(const TaskflowWorkspaceScreen()));
      await tester.pump(const Duration(milliseconds: 60));

      expect(find.text('কাজ'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
