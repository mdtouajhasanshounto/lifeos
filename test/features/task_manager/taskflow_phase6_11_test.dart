import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/features/task_manager/models/taskflow_models.dart';
import 'package:lifeos/features/task_manager/repositories/task_template_repository.dart';
import 'package:lifeos/features/task_manager/repositories/taskflow_repositories.dart';
import 'package:lifeos/features/task_manager/screens/taskflow_focus_screen.dart';
import 'package:lifeos/features/task_manager/screens/taskflow_planner_screen.dart';
import 'package:lifeos/features/task_manager/screens/taskflow_templates_screen.dart';
import 'package:lifeos/features/task_manager/services/task_cloud_planner_service.dart';
import 'package:lifeos/features/task_manager/services/task_dependency_service.dart';
import 'package:lifeos/features/task_manager/services/task_focus_service.dart';
import 'package:lifeos/features/task_manager/services/task_local_ai_service.dart';
import 'package:lifeos/features/task_manager/services/task_operations.dart';
import 'package:lifeos/features/task_manager/services/task_template_service.dart';
import 'package:lifeos/theme/app_theme.dart';

import 'task_manager_test_harness.dart';

void main() {
  final harness = TaskManagerTestHarness();
  setUp(harness.setUp);
  tearDown(harness.tearDown);

  Widget app(Widget home) =>
      MaterialApp(theme: AppTheme.build(AppColors.obsidian), home: home);

  group('phase 6 templates and dependencies', () {
    test('youtube template seeds once and instantiates chained stages',
        () async {
      final first = await TaskTemplateService.ensureYoutubeTemplate();
      final second = await TaskTemplateService.ensureYoutubeTemplate();
      expect(second.id, first.id);
      expect(
        TaskTemplateRepository.all()
            .where((t) => t.id == TaskTemplateService.youtubeTemplateId),
        hasLength(1),
      );

      final parent = await TaskTemplateService.instantiate(
        first,
        title: 'লুকমান আয়াত ১৭',
      );
      final children = TaskOperations.childrenOf(parent.id);
      expect(children.map((t) => t.title), [
        'Topic Research',
        'Script Writing',
        'Voice Recording',
        'Video Editing',
        'Thumbnail Design',
        'SEO & Upload',
      ]);
      expect(children.first.dependencyIds, isNull);
      expect(children[1].dependencyIds, [children.first.id]);
      expect(children.every((t) => !t.isCompleted), isTrue);
      expect(children.map((t) => t.id).toSet(), hasLength(6));

      // Reuse creates fresh ids.
      final again = await TaskTemplateService.instantiate(first);
      expect(again.id, isNot(parent.id));
    });

    test('circular dependency is prevented', () async {
      final a = await TaskOperations.createTask(title: 'A');
      final b = await TaskOperations.createTask(title: 'B');
      await TaskOperations.updateMetadata(b, {
        'dependencyIds': [a.id],
      });
      await TaskOperations.updateMetadata(a, {
        'dependencyIds': [b.id],
      });
      expect(TaskOperations.findById(a.id)!.dependencyIds, isNull);
      expect(
        TaskDependencyService.wouldCreateCycle(a.id, [b.id], [
          TaskOperations.findById(a.id)!,
          TaskOperations.findById(b.id)!,
        ]),
        isTrue,
      );
    });

    test('milestones store in project extra', () async {
      final now = DateTime.now();
      await ProjectRepository.save(
        Project(
          id: 'project-test',
          name: 'YouTube',
          createdAt: now,
          updatedAt: now,
        ),
      );
      final project = ProjectRepository.all().single;
      final updated = await TaskflowMilestones.addToProject(
        project,
        'প্রথম ভিডিও',
      );
      expect(TaskflowMilestones.progress(updated.extra).total, 1);
    });
  });

  group('phase 7 local ai', () {
    test('parses duration, tags and confident priority', () {
      final parsed = TaskLocalAiService.parse(
        'আগামী শুক্রবার ২ ঘণ্টা জরুরি English practice #study',
      );
      expect(parsed.estimatedMinutes, 120);
      expect(parsed.priority, 2);
      expect(parsed.priorityConfidence, ParseConfidence.confident);
      expect(parsed.tags, contains('study'));
    });

    test('daily plan puts overdue first and blocked last', () async {
      final blocker = await TaskOperations.createTask(title: 'আগে');
      final blocked = await TaskOperations.createTask(
        title: 'পরে',
        priority: 2,
      );
      await TaskOperations.updateMetadata(blocked, {
        'dependencyIds': [blocker.id],
      });
      final overdue = await TaskOperations.createTask(
        title: 'ওভারডিউ',
        deadline: DateTime.now().subtract(const Duration(days: 1)),
      );
      final plan = TaskLocalAiService.dailyPlan([
        TaskOperations.findById(blocker.id)!,
        TaskOperations.findById(blocked.id)!,
        overdue,
      ]);
      expect(plan.first.task.id, overdue.id);
      expect(plan.last.task.id, blocked.id);
      expect(plan.last.blocked, isTrue);
    });

    test('duplicate detection', () async {
      final a = await TaskOperations.createTask(title: 'English practice');
      final b = await TaskOperations.createTask(
        title: 'English practice আজ',
      );
      expect(TaskLocalAiService.possibleDuplicates([a, b]), hasLength(1));
    });
  });

  group('phase 8 cloud planner', () {
    test('malformed output is rejected, valid plan applies once', () async {
      expect(TaskCloudPlannerService.parsePlan('not json'), isNull);
      expect(TaskCloudPlannerService.parsePlan('{"items":[]}'), isNull);

      final plan = TaskCloudPlannerService.parsePlan(
        '{"summary":"সপ্তাহ","items":['
        '{"title":"পড়া","priority":9,"estimatedMinutes":30,"subtasks":["ধাপ ১"]},'
        '{"title":"ভিডিও","dependsOnIndexes":[0]}]}',
      );
      expect(plan, isNotNull);
      expect(plan!.items.first.priority, 2); // clamped

      final draft = await TaskCloudPlannerService.saveDraft(
        plan.summary,
        plan.items,
      );
      final created = await TaskCloudPlannerService.applyDraft(draft);
      expect(created, hasLength(2));
      expect(created[1].dependencyIds, [created[0].id]);
      expect(TaskOperations.childrenOf(created[0].id), hasLength(1));

      final applied = AIPlanDraftRepository.get(draft.id)!;
      expect(applied.status, 'applied');
      final again = await TaskCloudPlannerService.applyDraft(applied);
      expect(again, isEmpty); // idempotent
    });
  });

  group('phase 9 focus and analytics', () {
    test('session lifecycle, overlap prevention and pomodoro phases',
        () async {
      final task = await TaskOperations.createTask(title: 'পড়া');
      final start = DateTime.now();
      var session = await TaskFocusService.start(task.id, now: start);
      final second = await TaskFocusService.start(task.id, now: start);
      expect(second.id, session.id);

      session = await TaskFocusService.pause(
        session,
        now: start.add(const Duration(minutes: 10)),
      );
      expect(TaskFocusService.elapsedSeconds(session), 600);

      session = await TaskFocusService.resume(
        session,
        now: start.add(const Duration(minutes: 20)),
      );
      session = await TaskFocusService.finish(
        session,
        now: start.add(const Duration(minutes: 35)),
      );
      expect(session.minutes, 25);
      expect(TaskFocusService.activeSession(), isNull);

      const config = PomodoroConfig();
      expect(TaskFocusService.nextPhase('focus', 1, config).phase,
          'shortBreak');
      expect(TaskFocusService.nextPhase('focus', 4, config).phase,
          'longBreak');
      expect(TaskFocusService.nextPhase('shortBreak', 1, config).cycle, 2);
    });

    test('analytics counts completed and overdue honestly', () async {
      final done = await TaskOperations.createTask(title: 'শেষ');
      await TaskOperations.setCompleted(done, true);
      final late = await TaskOperations.createTask(
        title: 'দেরি',
        deadline: DateTime.now().subtract(const Duration(days: 2)),
      );
      final summary = TaskAnalyticsService.summarize(
        [
          TaskOperations.findById(done.id)!,
          late,
        ],
        const [],
      );
      expect(summary.completedToday, 1);
      expect(summary.overdue, 1);
      expect(summary.last7DaysCompleted.last, 1);
    });
  });

  group('phase 11 ui smoke', () {
    void setSize(WidgetTester tester) {
      tester.view.physicalSize = const Size(720, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    testWidgets('templates render at 720x1600', (tester) async {
      setSize(tester);
      await tester.runAsync(
        () => TaskTemplateService.ensureYoutubeTemplate(),
      );
      await tester.pumpWidget(
        app(const Scaffold(body: TaskflowTemplatesView())),
      );
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.textContaining('YouTube Content Planner'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('planner renders at 720x1600', (tester) async {
      setSize(tester);
      await tester.pumpWidget(
        app(const Scaffold(body: TaskflowPlannerView())),
      );
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.textContaining('আজকের সাজানো পরিকল্পনা'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('focus renders at 720x1600', (tester) async {
      setSize(tester);
      await tester.pumpWidget(
        app(const Scaffold(body: TaskflowFocusView())),
      );
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.textContaining('ফোকাস ও Pomodoro'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
    });
  });
}

