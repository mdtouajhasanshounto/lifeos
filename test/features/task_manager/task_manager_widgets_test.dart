import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/features/task_manager/screens/task_details_screen.dart';
import 'package:lifeos/features/task_manager/screens/task_edit_center_screen.dart';
import 'package:lifeos/features/task_manager/screens/task_edit_screen.dart';
import 'package:lifeos/theme/app_theme.dart';

import 'task_manager_test_harness.dart';

void main() {
  final harness = TaskManagerTestHarness();

  setUp(harness.setUp);
  tearDown(harness.tearDown);

  Widget app(Widget home) {
    return MaterialApp(theme: AppTheme.build(AppColors.obsidian), home: home);
  }

  testWidgets(
    'details screen is read-only and only offers operational actions',
    (tester) async {
      await tester.runAsync(() async {
        await harness.seedTask(
          id: 'task-1',
          title: 'English Grammar',
          category: 'Study',
        );
      });

      await tester.pumpWidget(app(const TaskDetailsScreen(taskId: 'task-1')));
      await tester.pump(const Duration(milliseconds: 60));

      expect(find.text('কাজের বিস্তারিত'), findsOneWidget);
      expect(find.text('শেষ করো'), findsOneWidget);
      expect(find.text('ফোকাস সেশন'), findsOneWidget);

      // The read-only note lives at the bottom of the body list, so the list
      // has to be scrolled before the lazily built note exists.
      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.textContaining('read-only'), findsOneWidget);

      // No metadata editor, no edit entry point.
      expect(find.byType(TextField), findsNothing);
      expect(find.byIcon(Icons.edit_rounded), findsNothing);
      expect(find.byIcon(Icons.edit_outlined), findsNothing);
      expect(find.text('Task সম্পাদনা'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('edit center is the only path into the metadata editor', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await harness.seedTask(
        id: 'task-1',
        title: 'English Grammar',
        category: 'Study',
      );
    });

    await tester.pumpWidget(app(const TaskEditCenterScreen()));
    await tester.pump(const Duration(milliseconds: 60));

    expect(find.text('Task Edit Center'), findsOneWidget);
    expect(find.text('English Grammar'), findsWidgets);

    await tester.tap(find.text('English Grammar').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));

    expect(find.byType(TaskEditScreen), findsOneWidget);
    expect(find.text('Task সম্পাদনা'), findsOneWidget);
    expect(find.text('English Grammar'), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
