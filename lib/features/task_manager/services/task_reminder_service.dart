/// Phase 5 smart reminders.
///
/// [ReminderRecord] (existing Hive box, map-backed `extra` for title /
/// description / enabled / kind / offset) is the authoritative metadata.
/// This service is the single scheduling path: stable notification ids are
/// derived from the reminder id, duplicates collapse onto the same record,
/// and every task-lifecycle hook from `TaskOperations` lands here.
///
/// Platform delivery goes through [ReminderNotificationGateway] so tests
/// can inject a fake. Until the app marks the platform ready (after the
/// existing DeenNotifications initialization), scheduling is a no-op and
/// records are still stored locally — reconciliation on startup then
/// schedules everything that is still in the future.
library;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:hive/hive.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../../../models/task.dart';
import '../models/taskflow_models.dart';
import '../repositories/taskflow_repositories.dart';

enum ReminderScheduleResult {
  scheduledExact,
  scheduledInexact,
  permissionDenied,
  past,
  disabled,
  platformNotReady,
  failed,
}

abstract interface class ReminderNotificationGateway {
  Future<ReminderScheduleResult> schedule({
    required int id,
    required String title,
    required String body,
    required DateTime when,
    required String payload,
  });

  Future<void> cancel(int id);
  Future<Set<int>> pendingIds();
  Future<bool> notificationsEnabled();
  Future<bool> exactAllowed();
  Future<bool> requestPermission();
}

/// Real gateway over the existing flutter_local_notifications integration.
/// It deliberately does not initialize the plugin: DeenNotifications owns
/// initialization and routes `task|...` payloads back to this service, so
/// prayer and task notifications share one callback.
class PluginReminderGateway implements ReminderNotificationGateway {
  final FlutterLocalNotificationsPlugin _plugin;

  PluginReminderGateway([FlutterLocalNotificationsPlugin? plugin])
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  @override
  Future<ReminderScheduleResult> schedule({
    required int id,
    required String title,
    required String body,
    required DateTime when,
    required String payload,
  }) async {
    if (!await notificationsEnabled()) {
      return ReminderScheduleResult.permissionDenied;
    }
    final exact = await exactAllowed();
    // DeenNotifications sets the local location to UTC and schedules by
    // instant; do the same so wall-clock intent is preserved exactly.
    final instant = tz.TZDateTime.from(when.toUtc(), tz.UTC);
    await _plugin.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: instant,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'taskflow_reminders_v1',
          'কাজের রিমাইন্ডার',
          channelDescription: 'Taskflow কাজের সময়মতো স্মরণ',
          importance: Importance.high,
          priority: Priority.high,
          category: AndroidNotificationCategory.reminder,
          playSound: true,
          enableVibration: true,
          actions: [
            AndroidNotificationAction(
              'snooze10',
              '১০ মিনিট পরে',
              showsUserInterface: true,
            ),
            AndroidNotificationAction(
              'dismiss',
              'বাদ দাও',
              showsUserInterface: true,
            ),
          ],
        ),
        iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true),
      ),
      androidScheduleMode: exact
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
      payload: payload,
    );
    return exact
        ? ReminderScheduleResult.scheduledExact
        : ReminderScheduleResult.scheduledInexact;
  }

  @override
  Future<void> cancel(int id) => _plugin.cancel(id: id);

  @override
  Future<Set<int>> pendingIds() async {
    final pending = await _plugin.pendingNotificationRequests();
    return pending.map((request) => request.id).toSet();
  }

  @override
  Future<bool> notificationsEnabled() async =>
      await _android?.areNotificationsEnabled() ?? false;

  @override
  Future<bool> exactAllowed() async =>
      await _android?.canScheduleExactNotifications() ?? false;

  @override
  Future<bool> requestPermission() async =>
      await _android?.requestNotificationsPermission() ?? false;
}

abstract final class TaskReminderService {
  static const kindCustom = 'custom';
  static const kindRelative = 'relative';

  static const statusPending = 'pending';
  static const statusDisabled = 'disabled';
  static const statusDismissed = 'dismissed';
  static const statusExpired = 'expired';

  /// Deadline-relative presets, in minutes before the deadline.
  static const relativePresets = <int>[0, 5, 10, 30, 60, 1440];

  static ReminderNotificationGateway _gateway = PluginReminderGateway();
  static bool _platformReady = false;

  /// Test seam: inject a fake gateway and mark the platform ready.
  static void debugUseGateway(ReminderNotificationGateway gateway) {
    _gateway = gateway;
    _platformReady = true;
  }

  static void debugReset() {
    _gateway = PluginReminderGateway();
    _platformReady = false;
  }

  /// Called by app startup after DeenNotifications initialization.
  static void markPlatformReady() => _platformReady = true;

  static bool get platformReady => _platformReady;

  static Future<bool> notificationsEnabled() =>
      _platformReady ? _gateway.notificationsEnabled() : Future.value(false);

  static Future<bool> exactAllowed() =>
      _platformReady ? _gateway.exactAllowed() : Future.value(false);

  static Future<bool> requestPermission() =>
      _platformReady ? _gateway.requestPermission() : Future.value(false);

  // ── Identity ────────────────────────────────────────────────────────────

  /// Stable notification id in a range that cannot collide with the prayer
  /// notifications (200000+). Same reminder id always maps to the same
  /// notification id, across restarts and reschedules.
  static int notificationIdFor(String reminderId) {
    var hash = 0x811c9dc5;
    for (final unit in reminderId.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return 300000 + (hash % 90000);
  }

  static String relativeId(String taskId, int offsetMinutes) =>
      'rel-$taskId-$offsetMinutes';

  static String customId(String taskId, DateTime when, String title) =>
      'cus-$taskId-${when.millisecondsSinceEpoch}-${title.hashCode.abs()}';

  static String payloadFor(ReminderRecord record) =>
      'task|${record.taskId}|${record.id}';

  // ── Record helpers ──────────────────────────────────────────────────────

  static String titleOf(ReminderRecord record) =>
      (record.extra['title'] as String?)?.trim() ?? '';

  static String descriptionOf(ReminderRecord record) =>
      (record.extra['description'] as String?)?.trim() ?? '';

  static bool isEnabled(ReminderRecord record) =>
      record.extra['enabled'] != false && record.status != statusDisabled;

  static String kindOf(ReminderRecord record) =>
      record.extra['kind'] == kindRelative ? kindRelative : kindCustom;

  static int? offsetOf(ReminderRecord record) {
    final raw = record.extra['offsetMinutes'];
    return raw is int ? raw : int.tryParse('${raw ?? ''}');
  }

  static List<ReminderRecord> forTask(String taskId) =>
      ReminderRecordRepository.all()
          .where((record) => record.taskId == taskId)
          .toList();

  static List<ReminderRecord> upcoming({DateTime? now}) {
    final at = now ?? DateTime.now();
    return ReminderRecordRepository.all()
        .where(
          (record) =>
              isEnabled(record) &&
              record.status == statusPending &&
              record.scheduledAt.isAfter(at),
        )
        .toList();
  }

  static Task? _task(String taskId) {
    for (final task in Hive.box<Task>('tasks').values) {
      if (task.id == taskId) return task;
    }
    return null;
  }

  static ReminderRecord _with(
    ReminderRecord record, {
    DateTime? scheduledAt,
    String? status,
    Map<String, dynamic>? extra,
  }) {
    return ReminderRecord(
      id: record.id,
      taskId: record.taskId,
      scheduledAt: scheduledAt ?? record.scheduledAt,
      status: status ?? record.status,
      createdAt: record.createdAt,
      updatedAt: DateTime.now(),
      schema: record.schema,
      extra: extra ?? record.extra,
    );
  }

  // ── Create / update / delete ────────────────────────────────────────────

  /// Creates (or idempotently re-saves) a custom one-time reminder.
  static Future<ReminderRecord> createCustom({
    required Task task,
    required DateTime scheduledAt,
    String title = '',
    String description = '',
    bool enabled = true,
  }) async {
    final id = customId(task.id, scheduledAt, title);
    final existing = ReminderRecordRepository.get(id);
    final now = DateTime.now();
    final record = ReminderRecord(
      id: id,
      taskId: task.id,
      scheduledAt: scheduledAt,
      status: enabled ? statusPending : statusDisabled,
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
      extra: {
        ...?existing?.extra,
        'title': title,
        'description': description,
        'enabled': enabled,
        'kind': kindCustom,
      },
    );
    await ReminderRecordRepository.save(record);
    await scheduleRecord(record);
    return record;
  }

  /// Adds deadline-relative reminders. Saving the same offsets repeatedly
  /// never duplicates: the record id is derived from task + offset.
  static Future<List<ReminderRecord>> addRelative(
    Task task,
    Iterable<int> offsetsMinutes,
  ) async {
    final deadline = task.deadline;
    if (deadline == null) return const [];
    final out = <ReminderRecord>[];
    for (final offset in offsetsMinutes.toSet()) {
      final id = relativeId(task.id, offset);
      final existing = ReminderRecordRepository.get(id);
      final now = DateTime.now();
      final record = ReminderRecord(
        id: id,
        taskId: task.id,
        scheduledAt: deadline.subtract(Duration(minutes: offset)),
        status: statusPending,
        createdAt: existing?.createdAt ?? now,
        updatedAt: now,
        extra: {
          ...?existing?.extra,
          'enabled': true,
          'kind': kindRelative,
          'offsetMinutes': offset,
        },
      );
      await ReminderRecordRepository.save(record);
      await scheduleRecord(record);
      out.add(record);
    }
    return out;
  }

  static Future<ReminderRecord> updateReminder(
    ReminderRecord record, {
    DateTime? scheduledAt,
    String? title,
    String? description,
    bool? enabled,
  }) async {
    final extra = {...record.extra};
    if (title != null) extra['title'] = title;
    if (description != null) extra['description'] = description;
    if (enabled != null) extra['enabled'] = enabled;
    final updated = _with(
      record,
      scheduledAt: scheduledAt,
      status: (enabled ?? isEnabled(record)) ? statusPending : statusDisabled,
      extra: extra,
    );
    await ReminderRecordRepository.save(updated);
    await scheduleRecord(updated);
    return updated;
  }

  static Future<void> deleteReminder(ReminderRecord record) async {
    await _cancel(record);
    await ReminderRecordRepository.delete(record.id);
  }

  static Future<ReminderRecord> setEnabled(
    ReminderRecord record,
    bool enabled,
  ) => updateReminder(record, enabled: enabled);

  /// Snooze options: 5/10/30 minutes, 1 hour, or tomorrow morning (9:00).
  static Future<ReminderRecord> snooze(
    ReminderRecord record, {
    Duration? by,
    bool tomorrow = false,
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    final next = tomorrow
        ? DateTime(at.year, at.month, at.day + 1, 9)
        : at.add(by ?? const Duration(minutes: 10));
    final updated = _with(
      record,
      scheduledAt: next,
      status: statusPending,
      extra: {
        ...record.extra,
        'enabled': true,
        'snoozedFrom': record.scheduledAt.toIso8601String(),
      },
    );
    await ReminderRecordRepository.save(updated);
    await scheduleRecord(updated);
    return updated;
  }

  /// Dismisses this reminder only; the task and other reminders stay.
  static Future<ReminderRecord> dismiss(ReminderRecord record) async {
    await _cancel(record);
    final updated = _with(record, status: statusDismissed);
    await ReminderRecordRepository.save(updated);
    return updated;
  }

  // ── Scheduling ──────────────────────────────────────────────────────────

  static Future<ReminderScheduleResult> scheduleRecord(
    ReminderRecord record, {
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    if (!isEnabled(record) || record.status != statusPending) {
      await _cancel(record);
      return ReminderScheduleResult.disabled;
    }
    final task = _task(record.taskId);
    if (task == null || task.archived || task.isCompleted) {
      await _cancel(record);
      return ReminderScheduleResult.disabled;
    }
    if (!record.scheduledAt.isAfter(at)) {
      await _cancel(record);
      if (record.status == statusPending) {
        await ReminderRecordRepository.save(
          _with(record, status: statusExpired),
        );
      }
      return ReminderScheduleResult.past;
    }
    if (!_platformReady) return ReminderScheduleResult.platformNotReady;
    try {
      final title = titleOf(record);
      return await _gateway.schedule(
        id: notificationIdFor(record.id),
        title: title.isEmpty ? '⏰ ${task.title}' : '⏰ $title',
        body: descriptionOf(record).isEmpty
            ? task.title
            : descriptionOf(record),
        when: record.scheduledAt,
        payload: payloadFor(record),
      );
    } catch (_) {
      return ReminderScheduleResult.failed;
    }
  }

  static Future<void> _cancel(ReminderRecord record) async {
    if (!_platformReady) return;
    try {
      await _gateway.cancel(notificationIdFor(record.id));
    } catch (_) {
      // A failed cancel must never break the task engine.
    }
  }

  /// Startup reconciliation: expire past reminders, (re)schedule future
  /// ones, and cancel orphan platform notifications in our id range.
  static Future<void> reconcile({DateTime? now}) async {
    final at = now ?? DateTime.now();
    final records = ReminderRecordRepository.all();
    final knownIds = <int>{};
    for (final record in records) {
      knownIds.add(notificationIdFor(record.id));
      if (record.status == statusPending && !record.scheduledAt.isAfter(at)) {
        await ReminderRecordRepository.save(
          _with(record, status: statusExpired),
        );
        await _cancel(record);
      } else {
        await scheduleRecord(record, now: at);
      }
    }
    if (_platformReady) {
      try {
        final pending = await _gateway.pendingIds();
        for (final id in pending) {
          if (id >= 300000 && id < 390000 && !knownIds.contains(id)) {
            await _gateway.cancel(id);
          }
        }
      } catch (_) {
        // Reconciliation is best-effort; records remain authoritative.
      }
    }
  }

  // ── Task lifecycle hooks (called by TaskOperations) ─────────────────────

  /// Deadline changed: relative reminders move with it, custom ones stay.
  static Future<void> onDeadlineChanged(Task task) async {
    for (final record in forTask(task.id)) {
      if (kindOf(record) != kindRelative) continue;
      final offset = offsetOf(record);
      final deadline = task.deadline;
      if (offset == null || deadline == null) {
        await _cancel(record);
        continue;
      }
      final updated = _with(
        record,
        scheduledAt: deadline.subtract(Duration(minutes: offset)),
        status: isEnabled(record) ? statusPending : record.status,
      );
      await ReminderRecordRepository.save(updated);
      await scheduleRecord(updated);
    }
  }

  /// Complete/archive: cancel active notifications, keep the records.
  /// Reopen/restore: reconcile, which reschedules future reminders only.
  static Future<void> onTaskInactive(Task task) async {
    for (final record in forTask(task.id)) {
      await _cancel(record);
    }
  }

  static Future<void> onTaskActive(Task task) async {
    for (final record in forTask(task.id)) {
      await scheduleRecord(record);
    }
  }

  static Future<void> onTaskDeleted(String taskId) async {
    for (final record in forTask(taskId)) {
      await deleteReminder(record);
    }
  }

  /// Recurrence inheritance policy: deadline-relative reminders are copied
  /// to the new occurrence and recalculated from its deadline; custom
  /// one-time reminders belong to the old occurrence and are not copied.
  static Future<void> inheritForOccurrence(Task source, Task occurrence) async {
    final offsets = <int>[
      for (final record in forTask(source.id))
        if (kindOf(record) == kindRelative && offsetOf(record) != null)
          offsetOf(record)!,
    ];
    if (offsets.isNotEmpty) {
      await addRelative(occurrence, offsets);
    }
  }

  /// Notification tap/action routing. Returns the task id to open, or null
  /// when the payload is not ours or the task no longer exists. Snooze and
  /// dismiss actions are applied here and return null.
  static Future<String?> handlePayload(
    String? payload, {
    String? actionId,
  }) async {
    final parts = (payload ?? '').split('|');
    if (parts.length < 3 || parts[0] != 'task') return null;
    final taskId = parts[1];
    final reminderId = parts.sublist(2).join('|');
    final record = ReminderRecordRepository.get(reminderId);
    if (actionId == 'snooze10' && record != null) {
      await snooze(record, by: const Duration(minutes: 10));
      return null;
    }
    if (actionId == 'dismiss' && record != null) {
      await dismiss(record);
      return null;
    }
    return _task(taskId) == null ? null : taskId;
  }
}
