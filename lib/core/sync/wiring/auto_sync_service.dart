/// Offline-first auto sync — app-এ wired scheduler.
///
/// কখন sync হয়:
/// - app খুললে (start)
/// - app resume হলে (background থেকে ফিরলে)
/// - নেট ফিরলে (offline → online ধরা পড়লে সঙ্গে সঙ্গে)
/// - foreground-এ থাকলে নির্দিষ্ট বিরতিতে (১৫ মিনিট)
///
/// নেট না থাকলে cycle বাদ যায়, data ফোনেই থাকে (offline-first); নেট
/// ফিরলেই scheduler backoff উপেক্ষা করে sync করে। Passphrase ছাড়া auto
/// sync সম্ভব শুধু opt-in "এই ফোনে unlock মনে রাখো" চালু থাকলে —
/// নইলে অবস্থা `needsPassphrase` দেখায়, জোর করে কিছু হয় না।
///
/// WorkManager background sync ইচ্ছা করে যোগ করা হয়নি: Hive একই box
/// দুটি isolate থেকে একসঙ্গে লিখলে corruption হতে পারে, আর foreground
/// app খোলা থাকা অবস্থায় background task চললে ঠিক সেটাই ঘটবে। তার বদলে
/// উপরের foreground trigger গুলো সম্পূর্ণ করা হয়েছে।
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart'
    show AppLifecycleState, WidgetsBinding, WidgetsBindingObserver;

import '../auth/token_store.dart' show FlutterSecureStorageBackend;
import '../scheduling/connectivity_monitor.dart';
import '../scheduling/sync_scheduler.dart';
import '../sync_boxes.dart' show SyncBoxes;
import '../sync_diagnostics.dart' show SyncDiagnostics;
import '../sync_repository.dart' show SyncRepository;
import '../sync_status.dart' show SyncErrorCodes, SyncException;
import 'production_sync.dart' show ProductionSyncBundle;
import 'sync_config_store.dart' show SyncConfigStore;
import 'sync_controller_provider.dart' show SyncControllerProvider;
import 'sync_setup_controller.dart' show DefaultProductionBundleFactory;

/// হালকা নেট যাচাই: DNS lookup। কোনো plugin লাগে না; GitHub-এর host
/// resolve হলেই online ধরা হয় (আসল ব্যর্থতা transport-এ ধরা পড়ে)।
class DnsConnectivityProvider implements ConnectivityProvider {
  DnsConnectivityProvider({
    this.host = 'api.github.com',
    this.pollInterval = const Duration(seconds: 45),
    Future<List<InternetAddress>> Function(String host)? lookup,
    DateTime Function()? clock,
  }) : _lookup = lookup ?? InternetAddress.lookup,
       _clock = clock ?? DateTime.now;

  final String host;
  final Duration pollInterval;
  final Future<List<InternetAddress>> Function(String host) _lookup;
  final DateTime Function() _clock;

  final StreamController<ConnectivitySnapshot> _changes =
      StreamController<ConnectivitySnapshot>.broadcast();
  Timer? _timer;
  bool? _lastOnline;

  @override
  Stream<ConnectivitySnapshot> get changes => _changes.stream;

  @override
  Future<ConnectivitySnapshot> sample() async {
    var online = false;
    try {
      final result = await _lookup(host).timeout(const Duration(seconds: 5));
      online = result.isNotEmpty && result.first.rawAddress.isNotEmpty;
    } catch (_) {
      online = false;
    }
    return ConnectivitySnapshot(
      kind: online ? ConnectivityKind.unknown : ConnectivityKind.offline,
      isOnline: online,
      isMetered: false,
      sampledAt: _clock(),
    );
  }

  /// Starts polling; emits only on offline↔online transitions.
  void start() {
    _timer ??= Timer.periodic(pollInterval, (_) => unawaited(_poll()));
    unawaited(_poll());
  }

  Future<void> _poll() async {
    final snapshot = await sample();
    if (_lastOnline != snapshot.isOnline) {
      _lastOnline = snapshot.isOnline;
      if (!_changes.isClosed) _changes.add(snapshot);
    }
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
    unawaited(_changes.close());
  }
}

/// Scheduler state persisted in the `sync_metadata` sidecar so backoff and
/// interrupted-cycle recovery survive process death.
class HiveSchedulerStateStore implements SchedulerStateStore {
  static const String _key = 'scheduler_state_v1';

  @override
  Future<SchedulerState> read() async {
    try {
      if (!SyncBoxes.isOpen) return SchedulerState.initial;
      final raw = SyncBoxes.box(SyncBoxes.metadata).get(_key);
      if (raw is String) {
        return SchedulerState.fromJson(jsonDecode(raw));
      }
    } catch (_) {
      // Corrupt state: start clean rather than crash auto sync.
    }
    return SchedulerState.initial;
  }

  @override
  Future<void> write(SchedulerState state) async {
    if (!SyncBoxes.isOpen) return;
    await SyncBoxes.box(SyncBoxes.metadata)
        .put(_key, jsonEncode(state.toJson()));
  }
}

enum AutoSyncPhase {
  notConfigured,
  idle,
  syncing,
  offlinePending,
  needsPassphrase,
  failed,
}

@immutable
class AutoSyncStatus {
  const AutoSyncStatus({
    this.phase = AutoSyncPhase.notConfigured,
    this.lastSyncAt,
    this.errorCode,
    this.diagnosticBn,
  });

  final AutoSyncPhase phase;
  final DateTime? lastSyncAt;
  final String? errorCode;
  final String? diagnosticBn;

  bool get configured => phase != AutoSyncPhase.notConfigured;

  /// Chip-এ দেখানোর বাংলা লেখা।
  String get labelBn => switch (phase) {
    AutoSyncPhase.notConfigured => 'Backup চালু হয়নি',
    AutoSyncPhase.syncing => 'Sync হচ্ছে…',
    AutoSyncPhase.offlinePending => 'নেট নেই — sync বাকি',
    AutoSyncPhase.needsPassphrase => 'Passphrase লাগবে',
    AutoSyncPhase.failed => 'Sync ব্যর্থ — চাপ দিন',
    AutoSyncPhase.idle =>
      lastSyncAt == null ? 'Sync বাকি' : 'Sync ✓ ${_timeBn(lastSyncAt!)}',
  };

  static String _timeBn(DateTime value) {
    final local = value.toLocal();
    final now = DateTime.now();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    final sameDay =
        local.year == now.year &&
        local.month == now.month &&
        local.day == now.day;
    return sameDay ? '$hh:$mm' : '${local.day}/${local.month} $hh:$mm';
  }
}

/// App-wide auto sync. One instance, started from main after first frame.
class AutoSyncService with WidgetsBindingObserver {
  AutoSyncService({
    SyncControllerProvider? provider,
    ConnectivityProvider? connectivity,
    this.periodicInterval = const Duration(minutes: 15),
    DateTime Function()? clock,
    Future<ProductionSyncBundle?> Function()? bundleResolver,
  }) : _provider =
           provider ??
           SyncControllerProvider(
             configStore: SyncConfigStore(),
             storage: const FlutterSecureStorageBackend(),
             repository: SyncRepository.instance,
             factory: const DefaultProductionBundleFactory(),
           ),
       _connectivity = connectivity ?? DnsConnectivityProvider(),
       _clock = clock ?? DateTime.now,
       _bundleResolver = bundleResolver;

  static final AutoSyncService instance = AutoSyncService();

  final SyncControllerProvider _provider;
  final ConnectivityProvider _connectivity;
  final Duration periodicInterval;
  final DateTime Function() _clock;

  /// Test seam: resolve a bundle without the full provider chain.
  final Future<ProductionSyncBundle?> Function()? _bundleResolver;

  final ValueNotifier<AutoSyncStatus> status = ValueNotifier(
    const AutoSyncStatus(),
  );

  SyncScheduler? _scheduler;
  StreamSubscription<ConnectivitySnapshot>? _connectivitySub;
  Timer? _periodicTimer;
  bool _started = false;
  bool _wasOnline = true;
  DateTime? _lastAttemptAt;

  static const String _lastSyncMetaKey = 'auto_last_sync_at';

  /// Wires lifecycle + connectivity + periodic triggers and runs the
  /// app-open cycle. No-op (status stays notConfigured) until setup exists.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    _connectivitySub = _connectivity.changes.listen((snapshot) {
      final restored = snapshot.isOnline && !_wasOnline;
      _wasOnline = snapshot.isOnline;
      if (!snapshot.isOnline) {
        if (status.value.configured &&
            status.value.phase != AutoSyncPhase.syncing) {
          status.value = AutoSyncStatus(
            phase: AutoSyncPhase.offlinePending,
            lastSyncAt: status.value.lastSyncAt,
          );
        }
      } else if (restored) {
        unawaited(_scheduler?.onConnectivityRestored());
      }
    });
    if (_connectivity is DnsConnectivityProvider) {
      _connectivity.start();
    }
    _periodicTimer = Timer.periodic(
      periodicInterval,
      (_) => unawaited(_scheduler?.tick()),
    );
    await _ensureScheduler();
    // Offline অবস্থায় খুললে chip-এ "sync বাকি" দেখাও (setup করা থাকলে)।
    try {
      final snapshot = await _connectivity.sample();
      _wasOnline = snapshot.isOnline;
      if (!snapshot.isOnline && await SyncBoxes.readFlag()) {
        status.value = AutoSyncStatus(
          phase: AutoSyncPhase.offlinePending,
          lastSyncAt: status.value.lastSyncAt,
        );
      }
    } catch (_) {}
    await _scheduler?.resumeAfterRestart();
    await _scheduler?.onAppOpen();
  }

  Future<void> _ensureScheduler() async {
    if (_scheduler != null) return;
    final monitor = ConnectivityMonitor(provider: _connectivity, clock: _clock);
    _scheduler = SyncScheduler(
      cycle: _AutoSyncCycle(this),
      connectivity: monitor,
      // Battery/storage guards: no plugin is bundled, so report a
      // permissive snapshot; connectivity is the real gate. (Documented
      // limitation — a low-battery phone still syncs on app open.)
      readDeviceGuards: () async => const DeviceGuardSnapshot(
        batteryPercent: 100,
        isCharging: true,
        freeBytes: 1 << 40,
        totalBytes: 1 << 40,
      ),
      policy: const DefaultSyncPolicy(),
      clock: const SystemSchedulerClock(),
      stateStore: HiveSchedulerStateStore(),
    );
    _restoreLastSyncAt();
  }

  void _restoreLastSyncAt() {
    try {
      if (!SyncBoxes.isOpen) return;
      final raw = SyncBoxes.box(SyncBoxes.metadata).get(_lastSyncMetaKey);
      if (raw is String) {
        final parsed = DateTime.tryParse(raw);
        if (parsed != null && status.value.lastSyncAt == null) {
          status.value = AutoSyncStatus(
            phase: status.value.phase,
            lastSyncAt: parsed,
            errorCode: status.value.errorCode,
          );
        }
      }
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Resume-এ sync, তবে ঘন ঘন app বদলালে প্রতি বার নয়।
      final last = _lastAttemptAt;
      if (last != null &&
          _clock().difference(last) < const Duration(minutes: 2)) {
        return;
      }
      unawaited(() async {
        await _ensureScheduler();
        await _scheduler?.runNow();
      }());
    }
  }

  /// Manual trigger (chip tap / settings). Ignores backoff.
  Future<void> syncNow() async {
    await _ensureScheduler();
    await _scheduler?.runNow();
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_connectivitySub?.cancel());
    _periodicTimer?.cancel();
    if (_connectivity is DnsConnectivityProvider) {
      _connectivity.dispose();
    }
    _started = false;
  }

  Future<SyncCycleResult> _runCycle(SyncTrigger trigger) async {
    _lastAttemptAt = _clock();
    ProductionSyncBundle? bundle;
    try {
      if (_bundleResolver != null) {
        bundle = await _bundleResolver();
      } else {
        final resolution = await _provider.resolve();
        bundle = resolution.isPreview ? null : resolution.bundle;
        if (bundle == null) {
          status.value = const AutoSyncStatus(
            phase: AutoSyncPhase.notConfigured,
          );
          return SyncCycleResult(
            outcome: SyncCycleOutcome.skipped,
            trigger: trigger,
            completedAt: _clock(),
            code: 'not_configured',
          );
        }
      }
      if (bundle == null) {
        status.value = const AutoSyncStatus(phase: AutoSyncPhase.notConfigured);
        return SyncCycleResult(
          outcome: SyncCycleOutcome.skipped,
          trigger: trigger,
          completedAt: _clock(),
          code: 'not_configured',
        );
      }

      status.value = AutoSyncStatus(
        phase: AutoSyncPhase.syncing,
        lastSyncAt: status.value.lastSyncAt,
      );
      final unlocked =
          bundle.keyGate.isUnlocked || await bundle.keyGate.unlockRemembered();
      if (!unlocked) {
        status.value = AutoSyncStatus(
          phase: AutoSyncPhase.needsPassphrase,
          lastSyncAt: status.value.lastSyncAt,
          errorCode: 'needs_passphrase',
        );
        return SyncCycleResult(
          outcome: SyncCycleOutcome.failed,
          trigger: trigger,
          completedAt: _clock(),
          code: 'needs_passphrase',
        );
      }

      final result = await bundle.runFullCycle();
      if (result.ok) {
        final now = _clock().toUtc();
        status.value = AutoSyncStatus(
          phase: AutoSyncPhase.idle,
          lastSyncAt: now,
        );
        try {
          if (SyncBoxes.isOpen) {
            await SyncBoxes.box(SyncBoxes.metadata)
                .put(_lastSyncMetaKey, now.toIso8601String());
          }
        } catch (_) {}
        return SyncCycleResult(
          outcome: SyncCycleOutcome.ran,
          trigger: trigger,
          completedAt: _clock(),
        );
      }
      status.value = AutoSyncStatus(
        phase: AutoSyncPhase.failed,
        lastSyncAt: status.value.lastSyncAt,
        errorCode: result.code,
        diagnosticBn: result.diagnostic?.lineBn,
      );
      return SyncCycleResult(
        outcome: SyncCycleOutcome.failed,
        trigger: trigger,
        completedAt: _clock(),
        code: result.code,
      );
    } on SyncException catch (error) {
      final diagnostic = SyncDiagnostics.record(
        stage: 'auto_sync',
        code: error.code,
        error: error,
      );
      status.value = AutoSyncStatus(
        phase: error.code == SyncErrorCodes.transportNetwork
            ? AutoSyncPhase.offlinePending
            : AutoSyncPhase.failed,
        lastSyncAt: status.value.lastSyncAt,
        errorCode: error.code,
        diagnosticBn: diagnostic.lineBn,
      );
      rethrow; // scheduler records backoff
    } catch (error) {
      // অপ্রত্যাশিত error ধাপ + ধরনসহ থাকে, হারিয়ে যাবে না।
      final diagnostic = SyncDiagnostics.record(
        stage: 'auto_sync',
        code: SyncErrorCodes.unexpected,
        error: error,
      );
      status.value = AutoSyncStatus(
        phase: AutoSyncPhase.failed,
        lastSyncAt: status.value.lastSyncAt,
        errorCode: SyncErrorCodes.unexpected,
        diagnosticBn: diagnostic.lineBn,
      );
      return SyncCycleResult(
        outcome: SyncCycleOutcome.failed,
        trigger: trigger,
        completedAt: _clock(),
        code: SyncErrorCodes.unexpected,
      );
    } finally {
      await bundle?.dispose();
    }
  }
}

class _AutoSyncCycle implements SyncCyclePort {
  _AutoSyncCycle(this._service);

  final AutoSyncService _service;

  @override
  Future<SyncCycleResult> runCycle({required SyncTrigger trigger}) =>
      _service._runCycle(trigger);
}
