import 'dart:convert';
import 'dart:io';

import 'package:hive/hive.dart';

import '../../../../models/task.dart';
import '../models/task_cover_config.dart';
import '../models/task_profile.dart';
import '../repositories/task_cover_repository.dart';
import '../repositories/task_manager_boxes.dart';
import '../repositories/task_profile_repository.dart';
import '../repositories/task_template_repository.dart';
import 'task_cover_store.dart';
import 'task_snapshot.dart';

class TaskImportResult {
  final int addedTasks;
  final int skippedTasks;
  final int importedProfiles;
  final int importedCovers;
  final int importedTemplates;
  final String? error;

  const TaskImportResult({
    this.addedTasks = 0,
    this.skippedTasks = 0,
    this.importedProfiles = 0,
    this.importedCovers = 0,
    this.importedTemplates = 0,
    this.error,
  });

  bool get ok => error == null;

  String get summary =>
      error ??
      'নতুন $addedTasks কাজ, আগে থেকেই ছিল $skippedTasks, '
          'প্রোফাইল $importedProfiles, কভার $importedCovers';
}

/// Portable, scoped backup for tasks + Task Manager extension boxes.
///
/// Import is merge-style by default: existing records are never deleted and
/// tasks with an existing id are skipped. `overwrite` only replaces matching
/// extension records, never unrelated LifeOS data.
class TaskBackupService {
  TaskBackupService._();

  static const schemaVersion = 1;
  static const _fileName = 'lifeos_tasks';

  static Map<String, dynamic> buildPayload() {
    final tasks = Hive.box<Task>('tasks');
    return {
      'schema': schemaVersion,
      'app': 'lifeos',
      'scope': 'task_manager',
      'exportedAt': DateTime.now().toIso8601String(),
      'tasks': tasks.values.map(TaskSnapshot.toMap).toList(),
      'profiles': TaskManagerBoxes.box(TaskManagerBoxes.profiles).values
          .whereType<Map>()
          .map((e) => e.map((k, v) => MapEntry(k.toString(), v)))
          .toList(),
      'covers': TaskManagerBoxes.box(TaskManagerBoxes.covers).values
          .whereType<Map>()
          .map((e) => e.map((k, v) => MapEntry(k.toString(), v)))
          .toList(),
      'templates': TaskTemplateRepository.all().map((t) => t.toMap()).toList(),
    };
  }

  static String exportJson() => jsonEncode(buildPayload());

  /// Writes a timestamped JSON file into the app's private exports folder.
  static Future<File?> exportToFile() async {
    try {
      final dir = await TaskCoverStore.exportsDirectory();
      final stamp = DateTime.now()
          .toIso8601String()
          .replaceAll(':', '-')
          .split('.')
          .first;
      final file = File(
        '${dir.path}${Platform.pathSeparator}${_fileName}_$stamp.json',
      );
      await file.writeAsString(exportJson(), flush: true);
      return file;
    } catch (_) {
      return null;
    }
  }

  static Future<TaskImportResult> importJson(
    String raw, {
    bool overwrite = false,
  }) async {
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return const TaskImportResult(error: 'ফাইলটি বৈধ JSON নয়');
    }
    if (decoded is! Map || decoded['scope'] != 'task_manager') {
      return const TaskImportResult(error: 'এটি Task Manager ব্যাকআপ নয়');
    }

    final taskMaps = _maps(decoded['tasks']);
    final profileMaps = _maps(decoded['profiles']);
    final coverMaps = _maps(decoded['covers']);
    final templateMaps = _maps(decoded['templates']);

    final live = Hive.box<Task>('tasks');
    final liveIds = live.values.map((t) => t.id).toSet();
    var added = 0;
    var skipped = 0;
    for (final map in taskMaps) {
      final task = TaskSnapshot.fromMap(map);
      if (task.id.isEmpty || task.title.trim().isEmpty) {
        skipped++;
        continue;
      }
      if (liveIds.contains(task.id)) {
        skipped++;
        continue;
      }
      live.add(task);
      liveIds.add(task.id);
      added++;
    }

    var profiles = 0;
    for (final map in profileMaps) {
      final profile = TaskProfile.fromMap(map);
      if (profile.taskId.isEmpty) continue;
      if (!overwrite && TaskProfileRepository.ids.contains(profile.taskId)) {
        continue;
      }
      await TaskProfileRepository.put(profile);
      profiles++;
    }

    var covers = 0;
    for (final map in coverMaps) {
      final cover = TaskCoverConfig.fromMap(map);
      if (cover.taskId.isEmpty) continue;
      if (!overwrite) {
        final current = TaskCoverRepository.get(cover.taskId);
        if (current.mode != TaskCoverConfig.modeAuto ||
            current.styleKey != null) {
          continue;
        }
      }
      await TaskCoverRepository.put(cover);
      covers++;
    }

    var templates = 0;
    for (final map in templateMaps) {
      final id = map['id']?.toString() ?? '';
      if (id.isEmpty) continue;
      final already = TaskTemplateRepository.all().any((t) => t.id == id);
      if (already && !overwrite) continue;
      await TaskTemplateRepository.save(TaskTemplate.fromMap(id, map));
      templates++;
    }

    return TaskImportResult(
      addedTasks: added,
      skippedTasks: skipped,
      importedProfiles: profiles,
      importedCovers: covers,
      importedTemplates: templates,
    );
  }

  static List<Map<String, dynamic>> _maps(dynamic value) {
    if (value is! List) return const [];
    return value
        .whereType<Map>()
        .map((e) => e.map((k, v) => MapEntry(k.toString(), v)))
        .toList();
  }
}
