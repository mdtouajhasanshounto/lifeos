// Fixture-only scheduling fakes. No plugin, timer, or device access is used.

import 'package:lifeos/core/sync/scheduling/connectivity_monitor.dart';
import 'package:lifeos/core/sync/scheduling/sync_scheduler.dart';
import 'package:lifeos/core/sync/sync_status.dart';

ConnectivitySnapshot onlineSnapshot({bool metered = false}) =>
    ConnectivitySnapshot(
      kind: metered ? ConnectivityKind.cellular : ConnectivityKind.wifi,
      isOnline: true,
      isMetered: metered,
      sampledAt: DateTime.utc(2026, 11, 30),
    );

ConnectivitySnapshot offlineSnapshot() => ConnectivitySnapshot(
  kind: ConnectivityKind.offline,
  isOnline: false,
  isMetered: false,
  sampledAt: DateTime.utc(2026, 11, 30),
);

DeviceGuardSnapshot healthyDevice() => const DeviceGuardSnapshot(
  batteryPercent: 80,
  isCharging: false,
  freeBytes: 1024 * 1024 * 1024,
  totalBytes: 2048 * 1024 * 1024,
);

class FakeSchedulerClock implements SchedulerClock {
  FakeSchedulerClock(this._now);

  DateTime _now;
  final List<Duration> delays = <Duration>[];

  @override
  DateTime now() => _now;

  void advance(Duration duration) => _now = _now.add(duration);

  @override
  Future<void> delay(Duration duration) async => delays.add(duration);
}

class RecordingCyclePort implements SyncCyclePort {
  RecordingCyclePort({this.error, this.outcome = SyncCycleOutcome.ran});

  SyncException? error;
  final SyncCycleOutcome outcome;
  int calls = 0;
  final List<SyncTrigger> triggers = <SyncTrigger>[];

  @override
  Future<SyncCycleResult> runCycle({required SyncTrigger trigger}) async {
    calls++;
    triggers.add(trigger);
    if (error != null) throw error!;
    return SyncCycleResult(
      outcome: outcome,
      trigger: trigger,
      completedAt: DateTime.utc(2026, 11, 30),
    );
  }
}

class SchedulingHarness {
  SchedulingHarness({
    required this.scheduler,
    required this.connectivity,
    required this.clock,
    required this.port,
    required this.store,
  });

  final SyncScheduler scheduler;
  final FakeConnectivityProvider connectivity;
  final FakeSchedulerClock clock;
  final RecordingCyclePort port;
  final InMemorySchedulerStateStore store;
}

SchedulingHarness buildScheduler({
  SyncException? error,
  ConnectivitySnapshot? connectivity,
  DeviceGuardSnapshot? device,
  Duration baseBackoff = const Duration(seconds: 30),
  Duration maxBackoff = const Duration(hours: 6),
}) {
  final clock = FakeSchedulerClock(DateTime.utc(2026, 11, 30, 12));
  final provider = FakeConnectivityProvider(connectivity ?? onlineSnapshot());
  final monitor = ConnectivityMonitor(provider: provider, clock: clock.now);
  final port = RecordingCyclePort(error: error);
  final store = InMemorySchedulerStateStore();
  final scheduler = SyncScheduler(
    cycle: port,
    connectivity: monitor,
    readDeviceGuards: () async => device ?? healthyDevice(),
    policy: DefaultSyncPolicy(baseBackoff: baseBackoff, maxBackoff: maxBackoff),
    clock: clock,
    stateStore: store,
  );
  return SchedulingHarness(
    scheduler: scheduler,
    connectivity: provider,
    clock: clock,
    port: port,
    store: store,
  );
}
