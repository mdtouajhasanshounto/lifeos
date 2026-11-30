import 'dart:io';

import 'package:hive/hive.dart';
import 'package:lifeos/features/task_manager/repositories/task_manager_boxes.dart';
import 'package:lifeos/features/task_manager/repositories/task_manager_migrations.dart';
import 'package:lifeos/models/task.dart';

/// Isolated Hive environment for Task Manager tests.
///
/// The existing `tasks` box is opened exactly like the app does, but inside a
/// throwaway temp directory. Extension boxes are the real production boxes.
class TaskManagerTestHarness {
  late Directory directory;

  Box<Task> get tasks => Hive.box<Task>('tasks');

  Future<void> setUp() async {
    directory = await Directory.systemTemp.createTemp('lifeos_task_');
    Hive.init(directory.path);
    if (!Hive.isAdapterRegistered(0)) {
      Hive.registerAdapter(TaskAdapter());
    }
    await Hive.openBox<Task>('tasks');
    await Hive.openBox<dynamic>('settings');
    await Hive.openBox<dynamic>('learned_fixes');
    await TaskManagerBoxes.openAll();
    await TaskManagerSchema.migrate();
  }

  Future<void> tearDown() async {
    await Hive.close();
    try {
      await directory.delete(recursive: true);
    } catch (_) {
      // Temp cleanup must never fail a test.
    }
  }

  Future<Task> seedTask({
    String id = 'task-1',
    String title = 'English Grammar',
    String? category = 'Study',
    String? description,
    int priority = 1,
    DateTime? deadline,
    String? parentId,
    List<Map<String, dynamic>>? history,
    bool isCompleted = false,
  }) async {
    final task = Task(
      id: id,
      title: title,
      description: description,
      priority: priority,
      createdAt: DateTime(2026, 1, 1),
      deadline: deadline,
      category: category,
      parentId: parentId,
      isCompleted: isCompleted,
      history: history,
    );
    await tasks.add(task);
    return task;
  }
}
