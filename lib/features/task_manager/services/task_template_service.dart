/// Phase 6 templates and milestones.
///
/// Templates live in the existing `task_templates` box; stages are stored
/// in the template's existing `fields` map, so no schema change is needed.
/// Instantiation always creates fresh task ids through [TaskOperations]
/// and never copies completion state or history.
library;

import '../../../../models/task.dart';
import '../models/taskflow_models.dart';
import '../repositories/task_template_repository.dart';
import '../repositories/taskflow_repositories.dart';
import 'task_operations.dart';

class TemplateStage {
  final String title;
  final int estimatedMinutes;
  final int priority;
  final List<String> tags;
  final int? deadlineOffsetDays;

  const TemplateStage({
    required this.title,
    this.estimatedMinutes = 0,
    this.priority = 1,
    this.tags = const [],
    this.deadlineOffsetDays,
  });

  Map<String, dynamic> toMap() => {
    'title': title,
    'estimatedMinutes': estimatedMinutes,
    'priority': priority,
    'tags': tags,
    if (deadlineOffsetDays != null) 'deadlineOffsetDays': deadlineOffsetDays,
  };

  factory TemplateStage.fromMap(Map raw) => TemplateStage(
    title: (raw['title'] as String?) ?? '',
    estimatedMinutes: (raw['estimatedMinutes'] as num?)?.toInt() ?? 0,
    priority: (raw['priority'] as num?)?.toInt() ?? 1,
    tags: ((raw['tags'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList(),
    deadlineOffsetDays: (raw['deadlineOffsetDays'] as num?)?.toInt(),
  );
}

abstract final class TaskTemplateService {
  static const youtubeTemplateId = 'youtube-content-planner';

  static const youtubeStages = <TemplateStage>[
    TemplateStage(
      title: 'Topic Research',
      estimatedMinutes: 60,
      tags: ['youtube'],
      deadlineOffsetDays: 0,
    ),
    TemplateStage(
      title: 'Script Writing',
      estimatedMinutes: 90,
      tags: ['youtube'],
      deadlineOffsetDays: 1,
    ),
    TemplateStage(
      title: 'Voice Recording',
      estimatedMinutes: 45,
      tags: ['youtube'],
      deadlineOffsetDays: 2,
    ),
    TemplateStage(
      title: 'Video Editing',
      estimatedMinutes: 180,
      tags: ['youtube'],
      deadlineOffsetDays: 3,
    ),
    TemplateStage(
      title: 'Thumbnail Design',
      estimatedMinutes: 45,
      tags: ['youtube'],
      deadlineOffsetDays: 4,
    ),
    TemplateStage(
      title: 'SEO & Upload',
      estimatedMinutes: 60,
      priority: 2,
      tags: ['youtube'],
      deadlineOffsetDays: 5,
    ),
  ];

  static List<TemplateStage> stagesOf(TaskTemplate template) {
    final raw = template.fields['stages'];
    if (raw is! List) return const [];
    return [
      for (final entry in raw)
        if (entry is Map) TemplateStage.fromMap(entry),
    ].where((stage) => stage.title.trim().isNotEmpty).toList();
  }

  /// Seeds the mandatory YouTube template exactly once (stable id).
  static Future<TaskTemplate> ensureYoutubeTemplate() async {
    for (final template in TaskTemplateRepository.all()) {
      if (template.id == youtubeTemplateId) return template;
    }
    final template = TaskTemplate(
      id: youtubeTemplateId,
      name: 'YouTube Content Planner',
      title: 'YouTube Video',
      description: 'একটি ভিডিওর পুরো production ধাপ',
      category: 'Work',
      priority: 1,
      tags: const ['youtube'],
      fields: {
        'stages': [for (final stage in youtubeStages) stage.toMap()],
      },
      createdAt: DateTime.now(),
    );
    await TaskTemplateRepository.save(template);
    return template;
  }

  static Future<TaskTemplate> createTemplate({
    required String name,
    required List<TemplateStage> stages,
    String description = '',
    String? category,
    int priority = 1,
    List<String> tags = const [],
  }) async {
    final template = TaskTemplate(
      id: 'tpl-${DateTime.now().microsecondsSinceEpoch}',
      name: name.trim(),
      title: name.trim(),
      description: description,
      category: category,
      priority: priority.clamp(0, 2),
      tags: tags,
      fields: {
        'stages': [for (final stage in stages) stage.toMap()],
      },
      createdAt: DateTime.now(),
    );
    await TaskTemplateRepository.save(template);
    return template;
  }

  static Future<TaskTemplate> duplicate(TaskTemplate source) async {
    final copy = TaskTemplate(
      id: 'tpl-${DateTime.now().microsecondsSinceEpoch}',
      name: '${source.name} (কপি)',
      title: source.title,
      description: source.description,
      category: source.category,
      priority: source.priority,
      estimatedMinutes: source.estimatedMinutes,
      tags: [...source.tags],
      fields: {...source.fields},
      customFields: {...source.customFields},
      createdAt: DateTime.now(),
    );
    await TaskTemplateRepository.save(copy);
    return copy;
  }

  /// Creates a parent task plus one subtask per stage, chained by
  /// dependencies in stage order. Returns the parent task.
  static Future<Task> instantiate(
    TaskTemplate template, {
    String? title,
    DateTime? startDate,
    String? listId,
  }) async {
    final start = startDate ?? DateTime.now();
    final parent = await TaskOperations.createTask(
      title: (title == null || title.trim().isEmpty)
          ? template.title
          : title.trim(),
      description: template.description.isEmpty ? null : template.description,
      priority: template.priority,
      category: template.category,
      listId: listId,
      tags: template.tags,
      historyDetail: 'টেমপ্লেট থেকে তৈরি: ${template.name}',
    );
    await TaskOperations.updateMetadata(parent, {'templateId': template.id});

    Task? previous;
    for (final stage in stagesOf(template)) {
      final child = await TaskOperations.addSubtask(parent, stage.title);
      await TaskOperations.updateMetadata(child, {
        'priority': stage.priority,
        'estimatedMinutes': stage.estimatedMinutes,
        'tags': stage.tags,
        'templateId': template.id,
        if (stage.deadlineOffsetDays != null)
          'deadline': DateTime(
            start.year,
            start.month,
            start.day + stage.deadlineOffsetDays!,
            23,
            59,
          ),
        if (previous != null) 'dependencyIds': [previous.id],
      });
      previous = child;
    }
    return parent;
  }
}

/// Milestones stored in the existing Project/Goal `extra` map:
/// `extra['milestones'] = [{id, title, done, taskId}]`. No new box.
abstract final class TaskflowMilestones {
  static List<Map<String, dynamic>> of(Map<String, dynamic> extra) {
    final raw = extra['milestones'];
    if (raw is! List) return const [];
    return [
      for (final entry in raw)
        if (entry is Map) entry.map((k, v) => MapEntry(k.toString(), v)),
    ];
  }

  static Future<Project> addToProject(
    Project project,
    String title, {
    String? taskId,
  }) async {
    final milestones = [
      ...of(project.extra),
      {
        'id': 'ms-${DateTime.now().microsecondsSinceEpoch}',
        'title': title.trim(),
        'done': false,
        if (taskId != null) 'taskId': taskId,
      },
    ];
    final updated = Project(
      id: project.id,
      name: project.name,
      description: project.description,
      goalId: project.goalId,
      status: project.status,
      startAt: project.startAt,
      targetDate: project.targetDate,
      createdAt: project.createdAt,
      updatedAt: DateTime.now(),
      schema: project.schema,
      extra: {...project.extra, 'milestones': milestones},
    );
    await ProjectRepository.save(updated);
    return updated;
  }

  static Future<Goal> addToGoal(
    Goal goal,
    String title, {
    String? taskId,
  }) async {
    final milestones = [
      ...of(goal.extra),
      {
        'id': 'ms-${DateTime.now().microsecondsSinceEpoch}',
        'title': title.trim(),
        'done': false,
        if (taskId != null) 'taskId': taskId,
      },
    ];
    final updated = Goal(
      id: goal.id,
      title: goal.title,
      description: goal.description,
      parentGoalId: goal.parentGoalId,
      status: goal.status,
      targetDate: goal.targetDate,
      createdAt: goal.createdAt,
      updatedAt: DateTime.now(),
      schema: goal.schema,
      extra: {...goal.extra, 'milestones': milestones},
    );
    await GoalRepository.save(updated);
    return updated;
  }

  static ({int done, int total}) progress(Map<String, dynamic> extra) {
    final milestones = of(extra);
    return (
      done: milestones.where((m) => m['done'] == true).length,
      total: milestones.length,
    );
  }
}
