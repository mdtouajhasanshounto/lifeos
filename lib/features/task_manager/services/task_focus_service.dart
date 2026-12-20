/// Phase 9 focus sessions, Pomodoro state and productivity analytics.
///
/// Sessions use the existing FocusSession box; live state (running/paused,
/// accumulated seconds, pomodoro phase) lives in its existing `extra` map
/// so an active session survives an app restart. Analytics are computed
/// from existing Task/Activity/Focus records — nothing is fabricated.
library;

import '../../../../models/task.dart';
import '../models/taskflow_models.dart';
import '../repositories/taskflow_repositories.dart';

class PomodoroConfig {
  final int focusMinutes;
  final int shortBreakMinutes;
  final int longBreakMinutes;
  final int cyclesBeforeLongBreak;

  const PomodoroConfig({
    this.focusMinutes = 25,
    this.shortBreakMinutes = 5,
    this.longBreakMinutes = 15,
    this.cyclesBeforeLongBreak = 4,
  });
}

abstract final class TaskFocusService {
  static const stateRunning = 'running';
  static const statePaused = 'paused';
  static const stateCompleted = 'completed';
  static const stateCancelled = 'cancelled';

  static String stateOf(FocusSession session) =>
      (session.extra['state'] as String?) ??
      (session.endedAt == null ? stateRunning : stateCompleted);

  /// The single active session, if any (overlap is prevented by start()).
  static FocusSession? activeSession() {
    for (final session in FocusSessionRepository.all()) {
      final state = stateOf(session);
      if (state == stateRunning || state == statePaused) return session;
    }
    return null;
  }

  static Future<FocusSession> start(
    String taskId, {
    String mode = 'focus',
    PomodoroConfig config = const PomodoroConfig(),
    DateTime? now,
  }) async {
    final existing = activeSession();
    if (existing != null) return existing;
    final at = now ?? DateTime.now();
    final session = FocusSession(
      id: 'focus-${at.microsecondsSinceEpoch}',
      taskId: taskId,
      startedAt: at,
      mode: mode,
      createdAt: at,
      updatedAt: at,
      extra: {
        'state': stateRunning,
        'accumulatedSeconds': 0,
        'segmentStartedAt': at.toIso8601String(),
        'phase': 'focus',
        'cycle': 1,
        'focusMinutes': config.focusMinutes,
        'shortBreakMinutes': config.shortBreakMinutes,
        'longBreakMinutes': config.longBreakMinutes,
        'cyclesBeforeLongBreak': config.cyclesBeforeLongBreak,
      },
    );
    await FocusSessionRepository.save(session);
    return session;
  }

  static int elapsedSeconds(FocusSession session, {DateTime? now}) {
    final accumulated =
        (session.extra['accumulatedSeconds'] as num?)?.toInt() ?? 0;
    if (stateOf(session) != stateRunning) return accumulated;
    final segment = DateTime.tryParse(
      (session.extra['segmentStartedAt'] as String?) ?? '',
    );
    if (segment == null) return accumulated;
    final diff = (now ?? DateTime.now()).difference(segment).inSeconds;
    return accumulated + (diff < 0 ? 0 : diff);
  }

  static Future<FocusSession> pause(
    FocusSession session, {
    DateTime? now,
  }) async {
    final updated = _copy(
      session,
      extra: {
        ...session.extra,
        'state': statePaused,
        'accumulatedSeconds': elapsedSeconds(session, now: now),
        'segmentStartedAt': null,
      },
    );
    await FocusSessionRepository.save(updated);
    return updated;
  }

  static Future<FocusSession> resume(
    FocusSession session, {
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    final updated = _copy(
      session,
      extra: {
        ...session.extra,
        'state': stateRunning,
        'segmentStartedAt': at.toIso8601String(),
      },
    );
    await FocusSessionRepository.save(updated);
    return updated;
  }

  static Future<FocusSession> finish(
    FocusSession session, {
    bool cancelled = false,
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    final seconds = elapsedSeconds(session, now: at);
    final updated = FocusSession(
      id: session.id,
      taskId: session.taskId,
      startedAt: session.startedAt,
      endedAt: at,
      minutes: (seconds / 60).round(),
      mode: session.mode,
      createdAt: session.createdAt,
      updatedAt: at,
      schema: session.schema,
      extra: {
        ...session.extra,
        'state': cancelled ? stateCancelled : stateCompleted,
        'accumulatedSeconds': seconds,
        'segmentStartedAt': null,
      },
    );
    await FocusSessionRepository.save(updated);
    return updated;
  }

  /// Next pomodoro phase after [phase] completes in [cycle].
  static ({String phase, int cycle, int minutes}) nextPhase(
    String phase,
    int cycle,
    PomodoroConfig config,
  ) {
    if (phase != 'focus') {
      return (phase: 'focus', cycle: cycle + 1, minutes: config.focusMinutes);
    }
    final longBreak = cycle % config.cyclesBeforeLongBreak == 0;
    return (
      phase: longBreak ? 'longBreak' : 'shortBreak',
      cycle: cycle,
      minutes: longBreak ? config.longBreakMinutes : config.shortBreakMinutes,
    );
  }

  static FocusSession _copy(
    FocusSession session, {
    Map<String, dynamic>? extra,
  }) {
    return FocusSession(
      id: session.id,
      taskId: session.taskId,
      startedAt: session.startedAt,
      endedAt: session.endedAt,
      minutes: session.minutes,
      mode: session.mode,
      createdAt: session.createdAt,
      updatedAt: DateTime.now(),
      schema: session.schema,
      extra: extra ?? session.extra,
    );
  }
}

class ProductivitySummary {
  final int completedToday;
  final int completedWeek;
  final int completedMonth;
  final int overdue;
  final double completionRate;
  final int focusMinutesWeek;
  final int estimatedMinutesOpen;
  final int actualMinutesCompleted;
  final List<int> last7DaysCompleted;

  const ProductivitySummary({
    required this.completedToday,
    required this.completedWeek,
    required this.completedMonth,
    required this.overdue,
    required this.completionRate,
    required this.focusMinutesWeek,
    required this.estimatedMinutesOpen,
    required this.actualMinutesCompleted,
    required this.last7DaysCompleted,
  });
}

abstract final class TaskAnalyticsService {
  static ProductivitySummary summarize(
    Iterable<Task> tasks,
    Iterable<FocusSession> sessions, {
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final today = DateTime(at.year, at.month, at.day);
    final weekStart = today.subtract(Duration(days: today.weekday - 1));
    final monthStart = DateTime(at.year, at.month, 1);
    final list = tasks.where((t) => !t.archived).toList();

    int countCompleted(DateTime from) => list
        .where(
          (t) =>
              t.isCompleted &&
              t.completedAt != null &&
              !t.completedAt!.isBefore(from),
        )
        .length;
    final last7 = <int>[
      for (var i = 6; i >= 0; i--)
        list.where((t) {
          final done = t.completedAt;
          if (!t.isCompleted || done == null) return false;
          final day = today.subtract(Duration(days: i));
          return done.year == day.year &&
              done.month == day.month &&
              done.day == day.day;
        }).length,
    ];

    final total = list.length;
    final completed = list.where((t) => t.isCompleted).length;
    return ProductivitySummary(
      completedToday: countCompleted(today),
      completedWeek: countCompleted(weekStart),
      completedMonth: countCompleted(monthStart),
      overdue: list
          .where(
            (t) =>
                !t.isCompleted &&
                t.deadline != null &&
                t.deadline!.isBefore(at),
          )
          .length,
      completionRate: total == 0 ? 0 : completed / total,
      focusMinutesWeek: sessions
          .where(
            (s) =>
                !s.startedAt.isBefore(weekStart) &&
                TaskFocusService.stateOf(s) == TaskFocusService.stateCompleted,
          )
          .fold(0, (sum, s) => sum + s.minutes),
      estimatedMinutesOpen: list
          .where((t) => !t.isCompleted)
          .fold(0, (sum, t) => sum + t.estimatedMinutes),
      actualMinutesCompleted: list
          .where((t) => t.isCompleted)
          .fold(0, (sum, t) => sum + t.actualMinutes),
      last7DaysCompleted: last7,
    );
  }
}
