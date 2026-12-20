library;

/// Phase 15 — reliable, single-flight sync scheduling without WorkManager.
///
/// The scheduler is pure orchestration: it never imports Android APIs or the
/// WorkManager plugin. Connectivity, time, delays, battery/storage guards and
/// the actual sync cycle are all injected ports.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;

import '../sync_status.dart';
import 'connectivity_monitor.dart';

/// What caused a scheduling attempt. Values are safe to log.
enum SyncTrigger {
  appOpen,
  startupResume,
  periodic,
  connectivityRestored,
  manual,
}

enum SyncCycleOutcome { ran, skipped, failed }

@immutable
class SyncCycleResult {
  const SyncCycleResult({
    required this.outcome,
    required this.trigger,
    required this.completedAt,
    this.code,
  });

  final SyncCycleOutcome outcome;
  final SyncTrigger trigger;
  final DateTime completedAt;
  final String? code;

  bool get didRun => outcome == SyncCycleOutcome.ran;

  Map<String, Object?> toSafeMap() => <String, Object?>{
    'outcome': outcome.name,
    'trigger': trigger.name,
    'completedAt': completedAt.toUtc().toIso8601String(),
    if (code != null) 'code': code,
  };

  @override
  String toString() => 'SyncCycleResult(${toSafeMap()})';
}

/// The real cycle (sync engine) is injected; the scheduler does not own it.
abstract interface class SyncCyclePort {
  Future<SyncCycleResult> runCycle({required SyncTrigger trigger});
}

/// Device guards are read through this port so fixtures can simulate low
/// battery and low storage without touching real hardware or APIs.
@immutable
class DeviceGuardSnapshot {
  const DeviceGuardSnapshot({
    required this.batteryPercent,
    required this.isCharging,
    required this.freeBytes,
    required this.totalBytes,
  });

  final int batteryPercent;
  final bool isCharging;
  final int freeBytes;
  final int totalBytes;

  Map<String, Object?> toSafeMap() => <String, Object?>{
    'batteryPercent': batteryPercent,
    'isCharging': isCharging,
    'freeBytes': freeBytes,
    'totalBytes': totalBytes,
  };

  @override
  String toString() => 'DeviceGuardSnapshot(${toSafeMap()})';
}

/// Injectable battery/storage/connectivity policy.
abstract interface class SyncPolicy {
  bool allows({
    required ConnectivitySnapshot connectivity,
    required DeviceGuardSnapshot device,
  });

  Duration get baseBackoff;
  Duration get maxBackoff;
  int get maxConsecutiveFailures;
}

class DefaultSyncPolicy implements SyncPolicy {
  const DefaultSyncPolicy({
    this.minFreeBytes = 200 * 1024 * 1024,
    this.minBatteryPercent = 15,
    this.baseBackoff = const Duration(seconds: 30),
    this.maxBackoff = const Duration(hours: 6),
    this.maxConsecutiveFailures = 6,
  });

  final int minFreeBytes;
  final int minBatteryPercent;
  @override
  final Duration baseBackoff;
  @override
  final Duration maxBackoff;
  @override
  final int maxConsecutiveFailures;

  @override
  bool allows({
    required ConnectivitySnapshot connectivity,
    required DeviceGuardSnapshot device,
  }) {
    if (!connectivity.isOnline) return false;
    if (device.freeBytes < minFreeBytes) return false;
    if (!device.isCharging && device.batteryPercent < minBatteryPercent) {
      return false;
    }
    return true;
  }
}

/// Clock and delay are injectable so backoff tests never wait in real time.
abstract interface class SchedulerClock {
  DateTime now();
  Future<void> delay(Duration duration);
}

class SystemSchedulerClock implements SchedulerClock {
  const SystemSchedulerClock();

  @override
  DateTime now() => DateTime.now().toUtc();

  @override
  Future<void> delay(Duration duration) => Future<void>.delayed(duration);
}

/// Resume-safe persisted scheduler state.
@immutable
class SchedulerState {
  const SchedulerState({
    this.consecutiveFailures = 0,
    this.nextEligibleAt,
    this.lastCode,
    this.lastRunAt,
    this.cycleInProgress = false,
    this.appOpenCycleDone = false,
    this.lastTrigger,
  });

  final int consecutiveFailures;
  final DateTime? nextEligibleAt;
  final String? lastCode;
  final DateTime? lastRunAt;
  final bool cycleInProgress;
  final bool appOpenCycleDone;
  final String? lastTrigger;

  static SchedulerState get initial => const SchedulerState();

  SchedulerState copyWith({
    int? consecutiveFailures,
    DateTime? nextEligibleAt,
    bool clearNextEligibleAt = false,
    String? lastCode,
    bool clearLastCode = false,
    DateTime? lastRunAt,
    bool? cycleInProgress,
    bool? appOpenCycleDone,
    String? lastTrigger,
    bool clearLastTrigger = false,
  }) {
    return SchedulerState(
      consecutiveFailures: consecutiveFailures ?? this.consecutiveFailures,
      nextEligibleAt: clearNextEligibleAt
          ? null
          : nextEligibleAt ?? this.nextEligibleAt,
      lastCode: clearLastCode ? null : lastCode ?? this.lastCode,
      lastRunAt: lastRunAt ?? this.lastRunAt,
      cycleInProgress: cycleInProgress ?? this.cycleInProgress,
      appOpenCycleDone: appOpenCycleDone ?? this.appOpenCycleDone,
      lastTrigger: clearLastTrigger ? null : lastTrigger ?? this.lastTrigger,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'consecutiveFailures': consecutiveFailures,
    if (nextEligibleAt != null)
      'nextEligibleAt': nextEligibleAt!.toUtc().toIso8601String(),
    if (lastCode != null) 'lastCode': lastCode,
    if (lastRunAt != null) 'lastRunAt': lastRunAt!.toUtc().toIso8601String(),
    'cycleInProgress': cycleInProgress,
    'appOpenCycleDone': appOpenCycleDone,
    if (lastTrigger != null) 'lastTrigger': lastTrigger,
  };

  static SchedulerState fromJson(Object? value) {
    if (value is! Map<Object?, Object?>) return SchedulerState.initial;
    final failures = value['consecutiveFailures'];
    final next = value['nextEligibleAt'];
    final code = value['lastCode'];
    final last = value['lastRunAt'];
    final inProgress = value['cycleInProgress'];
    final appOpen = value['appOpenCycleDone'];
    final trigger = value['lastTrigger'];
    return SchedulerState(
      consecutiveFailures: failures is int && failures >= 0 ? failures : 0,
      nextEligibleAt: next is String ? DateTime.tryParse(next) : null,
      lastCode: code is String ? code : null,
      lastRunAt: last is String ? DateTime.tryParse(last) : null,
      cycleInProgress: inProgress == true,
      appOpenCycleDone: appOpen == true,
      lastTrigger: trigger is String ? trigger : null,
    );
  }

  Map<String, Object?> toSafeMap() => toJson();

  @override
  String toString() => 'SchedulerState(${toSafeMap()})';
}

abstract interface class SchedulerStateStore {
  Future<SchedulerState> read();
  Future<void> write(SchedulerState state);
}

/// Fixture state store. It JSON-round-trips to mirror durable storage.
class InMemorySchedulerStateStore implements SchedulerStateStore {
  InMemorySchedulerStateStore([SchedulerState? initial]) {
    if (initial != null) _encoded = _encode(initial);
  }

  String? _encoded;

  static String _encode(SchedulerState state) => jsonEncode(state.toJson());

  @override
  Future<SchedulerState> read() async {
    if (_encoded == null) return SchedulerState.initial;
    return SchedulerState.fromJson(jsonDecode(_encoded!));
  }

  @override
  Future<void> write(SchedulerState state) async {
    _encoded = _encode(state);
  }
}

/// Single-flight scheduler with bounded exponential backoff.
class SyncScheduler {
  SyncScheduler({
    required this.cycle,
    required this.connectivity,
    required this.readDeviceGuards,
    required this.policy,
    required this.clock,
    required this.stateStore,
  });

  final SyncCyclePort cycle;
  final ConnectivityMonitor connectivity;
  final Future<DeviceGuardSnapshot> Function() readDeviceGuards;
  final SyncPolicy policy;
  final SchedulerClock clock;
  final SchedulerStateStore stateStore;

  Future<SyncCycleResult>? _inFlight;

  /// App-open always attempts one cycle (subject only to safety guards).
  Future<SyncCycleResult> onAppOpen() =>
      _schedule(SyncTrigger.appOpen, ignoreBackoff: true);

  /// Connectivity restoration retries immediately, ignoring backoff.
  Future<SyncCycleResult> onConnectivityRestored() =>
      _schedule(SyncTrigger.connectivityRestored, ignoreBackoff: true);

  /// Normal periodic tick. Respects the persisted backoff deadline.
  Future<SyncCycleResult> tick() =>
      _schedule(SyncTrigger.periodic, ignoreBackoff: false);

  Future<SyncCycleResult> runNow() =>
      _schedule(SyncTrigger.manual, ignoreBackoff: true);

  /// Startup hook. A previous process killed mid-cycle is rolled back into a
  /// fresh attempt; a clean previous state does not force a duplicate run.
  Future<SyncCycleResult> resumeAfterRestart() async {
    final state = await stateStore.read();
    if (!state.cycleInProgress) {
      return SyncCycleResult(
        outcome: SyncCycleOutcome.skipped,
        trigger: SyncTrigger.startupResume,
        completedAt: clock.now(),
        code: 'no_interrupted_cycle',
      );
    }
    await stateStore.write(
      state.copyWith(cycleInProgress: false, clearNextEligibleAt: true),
    );
    return _schedule(SyncTrigger.startupResume, ignoreBackoff: true);
  }

  /// Clears backoff after an external operator action or manual retry.
  Future<void> clearBackoff() async {
    final state = await stateStore.read();
    await stateStore.write(
      state.copyWith(
        consecutiveFailures: 0,
        clearNextEligibleAt: true,
        clearLastCode: true,
      ),
    );
  }

  Future<SyncCycleResult> _schedule(
    SyncTrigger trigger, {
    required bool ignoreBackoff,
  }) {
    final active = _inFlight;
    if (active != null) return active;
    final future = _run(trigger, ignoreBackoff);
    _inFlight = future;
    future.whenComplete(() => _inFlight = null);
    return future;
  }

  Future<SyncCycleResult> _run(SyncTrigger trigger, bool ignoreBackoff) async {
    var state = await stateStore.read();
    final now = clock.now();
    if (!ignoreBackoff &&
        state.nextEligibleAt != null &&
        state.nextEligibleAt!.isAfter(now)) {
      return SyncCycleResult(
        outcome: SyncCycleOutcome.skipped,
        trigger: trigger,
        completedAt: now,
        code: SyncErrorCodes.transportRateLimited,
      );
    }
    final network = await connectivity.refresh();
    final device = await readDeviceGuards();
    if (!policy.allows(connectivity: network, device: device)) {
      await stateStore.write(
        state.copyWith(
          lastCode: network.isOnline
              ? SyncErrorCodes.policyBlocked
              : SyncErrorCodes.transportNetwork,
          lastTrigger: trigger.name,
        ),
      );
      return SyncCycleResult(
        outcome: SyncCycleOutcome.skipped,
        trigger: trigger,
        completedAt: clock.now(),
        code: network.isOnline
            ? SyncErrorCodes.policyBlocked
            : SyncErrorCodes.transportNetwork,
      );
    }
    state = state.copyWith(cycleInProgress: true, lastTrigger: trigger.name);
    await stateStore.write(state);
    try {
      final result = await cycle.runCycle(trigger: trigger);
      if (result.outcome == SyncCycleOutcome.failed) {
        // ব্যর্থ cycle-এর আসল error code হারানো যাবে না — state-এ রেখে
        // backoff বসানো হয়, যাতে UI সঠিক বাংলা বার্তা দেখাতে পারে।
        final code = result.code ?? SyncErrorCodes.invalidState;
        final failures = state.consecutiveFailures + 1;
        await stateStore.write(
          state.copyWith(
            consecutiveFailures: failures > policy.maxConsecutiveFailures
                ? policy.maxConsecutiveFailures
                : failures,
            nextEligibleAt: clock.now().add(_backoff(failures)),
            lastCode: code,
            lastRunAt: clock.now(),
            cycleInProgress: false,
          ),
        );
        return SyncCycleResult(
          outcome: SyncCycleOutcome.failed,
          trigger: trigger,
          completedAt: clock.now(),
          code: code,
        );
      }
      await stateStore.write(
        state.copyWith(
          consecutiveFailures: 0,
          clearNextEligibleAt: true,
          clearLastCode: true,
          lastRunAt: clock.now(),
          cycleInProgress: false,
          appOpenCycleDone: trigger == SyncTrigger.appOpen
              ? true
              : state.appOpenCycleDone,
        ),
      );
      return SyncCycleResult(
        outcome: SyncCycleOutcome.ran,
        trigger: trigger,
        completedAt: clock.now(),
      );
    } on SyncException catch (error) {
      final failures = state.consecutiveFailures + 1;
      final delay = _backoff(failures);
      await stateStore.write(
        state.copyWith(
          consecutiveFailures: failures > policy.maxConsecutiveFailures
              ? policy.maxConsecutiveFailures
              : failures,
          nextEligibleAt: clock.now().add(delay),
          lastCode: error.code,
          cycleInProgress: false,
        ),
      );
      await clock.delay(delay);
      return SyncCycleResult(
        outcome: SyncCycleOutcome.failed,
        trigger: trigger,
        completedAt: clock.now(),
        code: error.code,
      );
    } on Object {
      await stateStore.write(
        state.copyWith(
          consecutiveFailures: 1,
          nextEligibleAt: clock.now().add(policy.baseBackoff),
          lastCode: SyncErrorCodes.unexpected,
          cycleInProgress: false,
        ),
      );
      return SyncCycleResult(
        outcome: SyncCycleOutcome.failed,
        trigger: trigger,
        completedAt: clock.now(),
        code: SyncErrorCodes.unexpected,
      );
    }
  }

  Duration _backoff(int failures) {
    final exponent = failures - 1 < 0 ? 0 : failures - 1;
    final multiplier = 1 << (exponent > 20 ? 20 : exponent);
    final candidate = Duration(
      milliseconds: policy.baseBackoff.inMilliseconds * multiplier,
    );
    if (candidate > policy.maxBackoff) return policy.maxBackoff;
    return candidate;
  }
}
