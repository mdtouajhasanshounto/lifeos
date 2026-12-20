import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/scheduling/sync_scheduler.dart';
import 'package:lifeos/core/sync/sync_status.dart';

import '_scheduling_fakes.dart';

void main() {
  test('app-open cycle runs and concurrent callers share one flight', () async {
    final harness = buildScheduler();

    final first = harness.scheduler.onAppOpen();
    final second = harness.scheduler.onAppOpen();
    final results = await Future.wait<SyncCycleResult>(
      <Future<SyncCycleResult>>[first, second],
    );

    expect(harness.port.calls, 1);
    expect(results.first.didRun, isTrue);
    expect(identical(results.first, results.last), isTrue);
    expect((await harness.store.read()).appOpenCycleDone, isTrue);
  });

  test(
    'failures use bounded exponential backoff and respect the deadline',
    () async {
      final harness = buildScheduler(
        error: const SyncException(
          SyncErrorCodes.transportNetwork,
          'fixture failure',
        ),
        baseBackoff: const Duration(seconds: 30),
        maxBackoff: const Duration(minutes: 2),
      );

      final first = await harness.scheduler.tick();
      expect(first.outcome, SyncCycleOutcome.failed);
      expect(harness.clock.delays.single, const Duration(seconds: 30));
      final afterFailure = await harness.store.read();
      expect(afterFailure.consecutiveFailures, 1);
      expect(afterFailure.nextEligibleAt, isNotNull);

      final skipped = await harness.scheduler.tick();
      expect(skipped.outcome, SyncCycleOutcome.skipped);
      expect(harness.port.calls, 1);

      for (var i = 0; i < 4; i++) {
        harness.clock.advance(const Duration(hours: 1));
        await harness.scheduler.tick();
      }
      expect(harness.clock.delays, <Duration>[
        const Duration(seconds: 30),
        const Duration(minutes: 1),
        const Duration(minutes: 2),
        const Duration(minutes: 2),
        const Duration(minutes: 2),
      ]);
    },
  );

  test(
    'offline and low battery skip the cycle before the port is called',
    () async {
      final offline = buildScheduler(connectivity: offlineSnapshot());
      final offlineResult = await offline.scheduler.onAppOpen();
      expect(offlineResult.outcome, SyncCycleOutcome.skipped);
      expect(offlineResult.code, SyncErrorCodes.transportNetwork);
      expect(offline.port.calls, 0);

      final lowBattery = buildScheduler(
        device: const DeviceGuardSnapshot(
          batteryPercent: 5,
          isCharging: false,
          freeBytes: 1024 * 1024 * 1024,
          totalBytes: 2048 * 1024 * 1024,
        ),
      );
      final lowResult = await lowBattery.scheduler.onAppOpen();
      expect(lowResult.outcome, SyncCycleOutcome.skipped);
      expect(lowResult.code, SyncErrorCodes.policyBlocked);
      expect(lowBattery.port.calls, 0);
    },
  );

  test('connectivity restoration bypasses backoff after a failure', () async {
    final harness = buildScheduler(
      error: const SyncException(
        SyncErrorCodes.transportNetwork,
        'fixture failure',
      ),
    );
    await harness.scheduler.tick();
    expect((await harness.store.read()).nextEligibleAt, isNotNull);

    harness.port.error = null;
    final restored = await harness.scheduler.onConnectivityRestored();
    expect(restored.didRun, isTrue);
    expect(harness.port.calls, 2);
    expect(harness.port.triggers.last, SyncTrigger.connectivityRestored);
  });

  test('startup resumes an interrupted cycle after an OS kill', () async {
    final harness = buildScheduler();
    await harness.store.write(const SchedulerState(cycleInProgress: true));

    final result = await harness.scheduler.resumeAfterRestart();

    expect(result.didRun, isTrue);
    expect(result.trigger, SyncTrigger.startupResume);
    expect(harness.port.calls, 1);
    expect((await harness.store.read()).cycleInProgress, isFalse);
  });

  test('a clean restart does not replay a completed cycle', () async {
    final harness = buildScheduler();
    final result = await harness.scheduler.resumeAfterRestart();

    expect(result.outcome, SyncCycleOutcome.skipped);
    expect(result.code, 'no_interrupted_cycle');
    expect(harness.port.calls, 0);
  });
}
