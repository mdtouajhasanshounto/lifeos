import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import 'task_manager_boxes.dart';

/// Saved filter presets for the centralized Edit Center.
class TaskFilterRepository {
  TaskFilterRepository._();

  static Box<dynamic> get _box =>
      TaskManagerBoxes.box(TaskManagerBoxes.filters);

  static Listenable get listenable => _box.listenable();

  static List<SavedTaskFilter> all() {
    final out = <SavedTaskFilter>[];
    for (final key in _box.keys) {
      final raw = _box.get(key);
      if (raw is Map) {
        out.add(SavedTaskFilter.fromMap(key.toString(), raw));
      }
    }
    out.sort((a, b) => a.name.compareTo(b.name));
    return out;
  }

  static Future<void> save(SavedTaskFilter filter) async {
    await _box.put(filter.id, filter.toMap());
  }

  static Future<void> delete(String id) async {
    await _box.delete(id);
  }
}

class SavedTaskFilter {
  final String id;
  final String name;
  final String query;
  final String? category;
  final String status; // all | pending | done
  final int priority; // -1 = all
  final String sort;
  final bool archivedOnly;

  const SavedTaskFilter({
    required this.id,
    required this.name,
    this.query = '',
    this.category,
    this.status = 'all',
    this.priority = -1,
    this.sort = 'modified',
    this.archivedOnly = false,
  });

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'query': query,
    'category': category,
    'status': status,
    'priority': priority,
    'sort': sort,
    'archivedOnly': archivedOnly,
  };

  factory SavedTaskFilter.fromMap(String id, Map raw) {
    return SavedTaskFilter(
      id: id,
      name: (raw['name'] as String?) ?? '',
      query: (raw['query'] as String?) ?? '',
      category: raw['category'] as String?,
      status: (raw['status'] as String?) ?? 'all',
      priority: (raw['priority'] as num?)?.toInt() ?? -1,
      sort: (raw['sort'] as String?) ?? 'modified',
      archivedOnly: raw['archivedOnly'] == true,
    );
  }
}
