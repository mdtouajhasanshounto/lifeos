/// Taskflow Phase 1 map-backed repositories.
///
/// The repositories only read or write the new Taskflow boxes. They never
/// touch the existing `tasks` box, profile/cover rows, trash, versions, or
/// AI-tree records. Deleting records is intentionally not exposed in Phase 1.
library;

import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:uuid/uuid.dart';

import '../models/taskflow_models.dart';
import 'task_manager_boxes.dart';

const Uuid _uuid = Uuid();

String _stableIdOrNew(String id) => id.trim().isEmpty ? _uuid.v4() : id;

class TaskListRepository {
  TaskListRepository._();

  static Box<dynamic> get _box => TaskManagerBoxes.box(TaskManagerBoxes.lists);
  static Listenable get listenable => _box.listenable();

  static TaskList? get(String id) {
    final raw = _box.get(id);
    if (raw is! Map) return null;
    final value = TaskList.fromMap(raw, fallbackId: id);
    return value.id.isEmpty ? null : value;
  }

  static List<TaskList> all() {
    final out = <TaskList>[];
    for (final key in _box.keys) {
      final raw = _box.get(key);
      if (raw is! Map) continue;
      final value = TaskList.fromMap(raw, fallbackId: key.toString());
      if (value.id.isNotEmpty) out.add(value);
    }
    out.sort((a, b) {
      final order = a.order.compareTo(b.order);
      return order == 0 ? a.name.compareTo(b.name) : order;
    });
    return out;
  }

  static Future<String> save(TaskList value) async {
    final id = _stableIdOrNew(value.id);
    final map = value.toMap()..['id'] = id;
    await _box.put(id, map);
    return id;
  }
}

class GoalRepository {
  GoalRepository._();

  static Box<dynamic> get _box => TaskManagerBoxes.box(TaskManagerBoxes.goals);
  static Listenable get listenable => _box.listenable();

  static Goal? get(String id) {
    final raw = _box.get(id);
    if (raw is! Map) return null;
    final value = Goal.fromMap(raw, fallbackId: id);
    return value.id.isEmpty ? null : value;
  }

  static List<Goal> all() {
    final out = <Goal>[];
    for (final key in _box.keys) {
      final raw = _box.get(key);
      if (raw is! Map) continue;
      final value = Goal.fromMap(raw, fallbackId: key.toString());
      if (value.id.isNotEmpty) out.add(value);
    }
    out.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return out;
  }

  static Future<String> save(Goal value) async {
    final id = _stableIdOrNew(value.id);
    final map = value.toMap()..['id'] = id;
    await _box.put(id, map);
    return id;
  }
}

class ProjectRepository {
  ProjectRepository._();

  static Box<dynamic> get _box =>
      TaskManagerBoxes.box(TaskManagerBoxes.projects);
  static Listenable get listenable => _box.listenable();

  static Project? get(String id) {
    final raw = _box.get(id);
    if (raw is! Map) return null;
    final value = Project.fromMap(raw, fallbackId: id);
    return value.id.isEmpty ? null : value;
  }

  static List<Project> all() {
    final out = <Project>[];
    for (final key in _box.keys) {
      final raw = _box.get(key);
      if (raw is! Map) continue;
      final value = Project.fromMap(raw, fallbackId: key.toString());
      if (value.id.isNotEmpty) out.add(value);
    }
    out.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return out;
  }

  static Future<String> save(Project value) async {
    final id = _stableIdOrNew(value.id);
    final map = value.toMap()..['id'] = id;
    await _box.put(id, map);
    return id;
  }
}

class FocusSessionRepository {
  FocusSessionRepository._();

  static Box<dynamic> get _box =>
      TaskManagerBoxes.box(TaskManagerBoxes.focusSessions);
  static Listenable get listenable => _box.listenable();

  static FocusSession? get(String id) {
    final raw = _box.get(id);
    if (raw is! Map) return null;
    final value = FocusSession.fromMap(raw, fallbackId: id);
    return value.id.isEmpty ? null : value;
  }

  static List<FocusSession> all() {
    final out = <FocusSession>[];
    for (final key in _box.keys) {
      final raw = _box.get(key);
      if (raw is! Map) continue;
      final value = FocusSession.fromMap(raw, fallbackId: key.toString());
      if (value.id.isNotEmpty) out.add(value);
    }
    out.sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return out;
  }

  static Future<String> save(FocusSession value) async {
    final id = _stableIdOrNew(value.id);
    final map = value.toMap()..['id'] = id;
    await _box.put(id, map);
    return id;
  }
}

class ActivityHistoryRepository {
  ActivityHistoryRepository._();

  static Box<dynamic> get _box =>
      TaskManagerBoxes.box(TaskManagerBoxes.activityEvents);
  static Listenable get listenable => _box.listenable();

  static ActivityHistory? get(String id) {
    final raw = _box.get(id);
    if (raw is! Map) return null;
    final value = ActivityHistory.fromMap(raw, fallbackId: id);
    return value.id.isEmpty ? null : value;
  }

  static List<ActivityHistory> all() {
    final out = <ActivityHistory>[];
    for (final key in _box.keys) {
      final raw = _box.get(key);
      if (raw is! Map) continue;
      final value = ActivityHistory.fromMap(raw, fallbackId: key.toString());
      if (value.id.isNotEmpty) out.add(value);
    }
    out.sort((a, b) => b.at.compareTo(a.at));
    return out;
  }

  static Future<String> save(ActivityHistory value) async {
    final id = _stableIdOrNew(value.id);
    final map = value.toMap()..['id'] = id;
    await _box.put(id, map);
    return id;
  }
}

class AIPlanDraftRepository {
  AIPlanDraftRepository._();

  static Box<dynamic> get _box =>
      TaskManagerBoxes.box(TaskManagerBoxes.aiPlanDrafts);
  static Listenable get listenable => _box.listenable();

  static AIPlanDraft? get(String id) {
    final raw = _box.get(id);
    if (raw is! Map) return null;
    final value = AIPlanDraft.fromMap(raw, fallbackId: id);
    return value.id.isEmpty ? null : value;
  }

  static List<AIPlanDraft> all() {
    final out = <AIPlanDraft>[];
    for (final key in _box.keys) {
      final raw = _box.get(key);
      if (raw is! Map) continue;
      final value = AIPlanDraft.fromMap(raw, fallbackId: key.toString());
      if (value.id.isNotEmpty) out.add(value);
    }
    out.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return out;
  }

  static Future<String> save(AIPlanDraft value) async {
    final id = _stableIdOrNew(value.id);
    final map = value.toMap()..['id'] = id;
    await _box.put(id, map);
    return id;
  }
}

class ReminderRecordRepository {
  ReminderRecordRepository._();

  static Box<dynamic> get _box =>
      TaskManagerBoxes.box(TaskManagerBoxes.reminderRecords);
  static Listenable get listenable => _box.listenable();

  static ReminderRecord? get(String id) {
    final raw = _box.get(id);
    if (raw is! Map) return null;
    final value = ReminderRecord.fromMap(raw, fallbackId: id);
    return value.id.isEmpty ? null : value;
  }

  static List<ReminderRecord> all() {
    final out = <ReminderRecord>[];
    for (final key in _box.keys) {
      final raw = _box.get(key);
      if (raw is! Map) continue;
      final value = ReminderRecord.fromMap(raw, fallbackId: key.toString());
      if (value.id.isNotEmpty) out.add(value);
    }
    out.sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
    return out;
  }

  static Future<String> save(ReminderRecord value) async {
    final id = _stableIdOrNew(value.id);
    final map = value.toMap()..['id'] = id;
    await _box.put(id, map);
    return id;
  }

  static Future<void> delete(String id) => _box.delete(id);
}
