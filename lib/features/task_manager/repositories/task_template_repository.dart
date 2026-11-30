import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'task_manager_boxes.dart';

/// Reusable task templates (title, defaults, category fields).
class TaskTemplateRepository {
  TaskTemplateRepository._();

  static Box<dynamic> get _box =>
      TaskManagerBoxes.box(TaskManagerBoxes.templates);

  static Listenable get listenable => _box.listenable();

  static List<TaskTemplate> all() {
    final out = <TaskTemplate>[];
    for (final key in _box.keys) {
      final raw = _box.get(key);
      if (raw is Map) {
        out.add(TaskTemplate.fromMap(key.toString(), raw));
      }
    }
    out.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return out;
  }

  static Future<String> save(TaskTemplate template) async {
    await _box.put(template.id, template.toMap());
    return template.id;
  }

  static Future<void> delete(String id) async {
    await _box.delete(id);
  }
}

class TaskTemplate {
  final String id;
  final String name;
  final String title;
  final String description;
  final String? category;
  final int priority;
  final int estimatedMinutes;
  final List<String> tags;
  final Map<String, dynamic> fields;
  final Map<String, String> customFields;
  final DateTime createdAt;

  const TaskTemplate({
    required this.id,
    required this.name,
    required this.title,
    this.description = '',
    this.category,
    this.priority = 1,
    this.estimatedMinutes = 0,
    this.tags = const [],
    this.fields = const {},
    this.customFields = const {},
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'title': title,
    'description': description,
    'category': category,
    'priority': priority,
    'estimatedMinutes': estimatedMinutes,
    'tags': tags,
    'fields': fields,
    'customFields': customFields,
    'createdAt': createdAt.toIso8601String(),
  };

  String encode() => jsonEncode(toMap());

  factory TaskTemplate.fromMap(String id, Map raw) {
    Map<String, dynamic> map(dynamic value) {
      if (value is! Map) return const {};
      return value.map((k, v) => MapEntry(k.toString(), v));
    }

    return TaskTemplate(
      id: id,
      name: (raw['name'] as String?) ?? '',
      title: (raw['title'] as String?) ?? '',
      description: (raw['description'] as String?) ?? '',
      category: raw['category'] as String?,
      priority: (raw['priority'] as num?)?.toInt() ?? 1,
      estimatedMinutes: (raw['estimatedMinutes'] as num?)?.toInt() ?? 0,
      tags: ((raw['tags'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
      fields: map(raw['fields']),
      customFields: map(raw['customFields'])
          .map((k, v) => MapEntry(k, v?.toString() ?? '')),
      createdAt:
          DateTime.tryParse((raw['createdAt'] as String?) ?? '') ??
          DateTime.now(),
    );
  }
}
