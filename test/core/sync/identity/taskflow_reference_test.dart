import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/identity/reference_graph.dart';
import 'package:lifeos/core/sync/restore/restore_plan.dart';

void main() {
  test('task children include all Taskflow entity boxes', () {
    final children = ReferenceRelations.incomingFor('tasks')
        .map((relation) => relation.childBox)
        .toSet();

    expect(
      children,
      containsAll(<String>[
        'tasks',
        'focus_sessions',
        'activity_events',
        'ai_plan_drafts',
        'reminder_records',
      ]),
    );
  });

  test('tasks.dependencyIds is declared as a list reference', () {
    final self = ReferenceRelations.all.firstWhere(
      (relation) =>
          relation.parentBox == 'tasks' && relation.childBox == 'tasks',
    );

    expect(self.childIdFields, contains('parentId'));
    expect(self.childIdListFields, contains('dependencyIds'));
  });

  test('task lists, templates, goals, and projects are linked', () {
    final listChildren = ReferenceRelations.incomingFor('task_lists')
        .map((relation) => relation.childBox)
        .toSet();
    final templateChildren = ReferenceRelations.incomingFor('task_templates')
        .map((relation) => relation.childBox)
        .toSet();
    final goalChildren = ReferenceRelations.incomingFor('goals')
        .map((relation) => relation.childBox)
        .toSet();

    expect(listChildren, containsAll(<String>['tasks', 'task_lists']));
    expect(templateChildren, contains('tasks'));
    expect(goalChildren, containsAll(<String>['projects', 'goals']));
  });

  test('restoring tasks expands to Taskflow boxes and their parent', () {
    final expanded = RestoreDependencies.expand(<String>{'tasks'});

    expect(
      expanded,
      containsAll(<String>[
        'task_lists',
        'goals',
        'projects',
        'focus_sessions',
        'activity_events',
        'ai_plan_drafts',
        'reminder_records',
      ]),
    );
    expect(RestoreDependencies.parentsOf('task_lists'), contains('tasks'));
    expect(RestoreDependencies.parentsOf('projects'), contains('tasks'));
  });
}
