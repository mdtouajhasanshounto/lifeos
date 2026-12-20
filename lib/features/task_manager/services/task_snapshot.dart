import '../../../../models/task.dart';

/// Lossless map <-> Task helpers used by the recycle bin, templates, version
/// history and backup. Every field of the existing Hive model is preserved so
/// restore never loses user data or cross-module references.
class TaskSnapshot {
  TaskSnapshot._();

  static Map<String, dynamic> toMap(Task t) => {
    'id': t.id,
    'title': t.title,
    'description': t.description,
    'priority': t.priority,
    'createdAt': t.createdAt.toIso8601String(),
    'deadline': t.deadline?.toIso8601String(),
    'isCompleted': t.isCompleted,
    'estimatedMinutes': t.estimatedMinutes,
    'actualMinutes': t.actualMinutes,
    'category': t.category,
    'parentId': t.parentId,
    'order': t.order,
    'items': t.items,
    'expectedCost': t.expectedCost,
    'completedAt': t.completedAt?.toIso8601String(),
    'location': t.location,
    'archived': t.archived,
    'recurrence': t.recurrence,
    'history': t.history,
    'expenseSaved': t.expenseSaved,
    'listId': t.listId,
    'status': t.status,
    'tags': t.tags,
    'updatedAt': t.updatedAt?.toIso8601String(),
    'seriesId': t.seriesId,
    'dependencyIds': t.dependencyIds,
    'templateId': t.templateId,
  };

  static Task fromMap(dynamic src) {
    final m = src is Map ? src : const <String, dynamic>{};
    return Task(
      id:
          (m['id'] as String?) ??
          DateTime.now().microsecondsSinceEpoch.toString(),
      title: (m['title'] as String?) ?? '',
      description: m['description'] as String?,
      priority: _int(m['priority']),
      createdAt: _date(m['createdAt']) ?? DateTime.now(),
      deadline: _date(m['deadline']),
      isCompleted: m['isCompleted'] == true,
      estimatedMinutes: _int(m['estimatedMinutes']),
      actualMinutes: _int(m['actualMinutes']),
      category: m['category'] as String?,
      parentId: m['parentId'] as String?,
      order: _int(m['order']),
      items: _listOfMaps(m['items']),
      expectedCost: (m['expectedCost'] as num?)?.toDouble(),
      completedAt: _date(m['completedAt']),
      location: m['location'] as String?,
      archived: m['archived'] == true,
      recurrence: _mapOrNull(m['recurrence']),
      history: _listOfMaps(m['history']),
      expenseSaved: m['expenseSaved'] == true,
      listId: m['listId'] as String?,
      status: m['status'] as String?,
      tags: _listOfStrings(m['tags']),
      updatedAt: _date(m['updatedAt']),
      seriesId: m['seriesId'] as String?,
      dependencyIds: _listOfStrings(m['dependencyIds']),
      templateId: m['templateId'] as String?,
    );
  }

  static int _int(dynamic v) => v is num ? v.toInt() : 0;

  static DateTime? _date(dynamic v) {
    if (v is DateTime) return v;
    if (v is String) return DateTime.tryParse(v);
    return null;
  }

  static Map<String, dynamic>? _mapOrNull(dynamic v) {
    if (v is Map) return v.map((k, value) => MapEntry(k.toString(), value));
    return null;
  }

  static List<Map<String, dynamic>>? _listOfMaps(dynamic v) {
    if (v is! List) return null;
    return v
        .whereType<Map>()
        .map((e) => e.map((k, value) => MapEntry(k.toString(), value)))
        .toList();
  }

  static List<String>? _listOfStrings(dynamic v) {
    if (v is! List) return null;
    final out = <String>[];
    for (final item in v) {
      if (item is String) out.add(item);
    }
    return out;
  }
}
