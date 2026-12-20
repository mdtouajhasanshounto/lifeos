import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/auth/auth_session.dart';
import 'package:lifeos/core/sync/auth/github_auth_provider.dart';
import 'package:lifeos/core/sync/sync_coordinator.dart';
import 'package:lifeos/core/sync/sync_engine.dart';
import 'package:lifeos/core/sync/sync_status.dart';
import 'package:lifeos/core/sync/ui/sync_ui_contract.dart';

import '_upload_helpers.dart';

class FakeAuthProvider implements GitHubAuthProvider {
  FakeAuthProvider({this.session, this.failRefresh = false});

  final AuthSession? session;
  final bool failRefresh;
  final StreamController<AuthState> _states =
      StreamController<AuthState>.broadcast();

  int currentCalls = 0;
  int connectCalls = 0;
  int ensureFreshCalls = 0;

  @override
  String get id => 'fixture_provider';

  @override
  Set<AuthMode> get supportedModes => const <AuthMode>{AuthMode.pat};

  @override
  Stream<AuthState> get changes => _states.stream;

  @override
  Future<AuthSession?> current() async {
    currentCalls++;
    return session;
  }

  @override
  Future<AuthSession> connect(AuthMode mode) async {
    connectCalls++;
    final found = session;
    if (found == null) throw AuthException.required(id);
    return found;
  }

  @override
  Future<AuthSession> ensureFresh() async {
    ensureFreshCalls++;
    if (failRefresh || session == null) throw AuthException.required(id);
    return session!;
  }

  @override
  Future<void> disconnect() async {}

  void dispose() => _states.close();
}

AuthSession fixtureSession({Set<String>? scopes}) => AuthSession(
  providerId: 'fixture_provider',
  credential: AuthCredential(
    token: 'unit_test_token_not_a_secret',
    mode: AuthMode.pat,
    scopes: scopes ?? GitHubScopes.defaultRequired,
  ),
  connectedAt: fixtureNow,
);

void main() {
  test(
    'flag off emits blocked and performs no auth or transport work',
    () async {
      final snapshot = defaultSnapshot(count: 1);
      final harness = await buildHarness(snapshot: snapshot);
      seedDefault(snapshot, harness.metadata);
      final auth = FakeAuthProvider(session: fixtureSession());
      final coordinator = SyncCoordinator(
        engine: harness.engine,
        auth: auth,
        enabled: () => false,
        cancellation: harness.token,
        clock: () => fixtureNow,
      );
      final states = <SyncUiState>[];
      final subscription = coordinator.states.listen(states.add);

      await coordinator.connect();
      await coordinator.startBackup();

      expect(coordinator.current.phase, SyncUiPhase.blocked);
      expect(coordinator.current.errorCode, SyncErrorCodes.notInitialized);
      expect(auth.currentCalls, 0);
      expect(auth.connectCalls, 0);
      expect(harness.transport.readRefCalls, 0);
      expect(harness.transport.publishCalls, 0);
      expect(harness.metadata.markSyncedCalls, 0);
      // connect() emits the blocked state; startBackup() then refuses to
      // start without emitting a duplicate.
      expect(states.length, 1);

      await subscription.cancel();
      coordinator.dispose();
      auth.dispose();
    },
  );

  test(
    'connect then backup drives UI phases without exposing secrets',
    () async {
      final snapshot = defaultSnapshot(count: 2);
      late SyncCoordinator coordinator;
      final harness = await buildHarness(
        snapshot: snapshot,
        onProgress: (progress) => coordinator.reportProgress(progress),
      );
      seedDefault(snapshot, harness.metadata);
      final auth = FakeAuthProvider(session: fixtureSession());
      coordinator = SyncCoordinator(
        engine: harness.engine,
        auth: auth,
        enabled: () => true,
        cancellation: harness.token,
        clock: () => fixtureNow,
      );
      final states = <SyncUiState>[];
      final subscription = coordinator.states.listen(states.add);

      await coordinator.connect();
      expect(coordinator.current.phase, SyncUiPhase.idle);

      await coordinator.startBackup();
      // Broadcast stream delivery is scheduled asynchronously; let pending
      // progress/terminal states reach the listener before asserting them.
      await Future<void>.delayed(Duration.zero);

      expect(coordinator.current.phase, SyncUiPhase.synced);
      expect(coordinator.current.generation, 1);
      final phases = states.map((state) => state.phase).toList();
      expect(phases, contains(SyncUiPhase.connecting));
      expect(phases, contains(SyncUiPhase.preparing));
      expect(phases, contains(SyncUiPhase.encrypting));
      expect(phases, contains(SyncUiPhase.uploading));
      expect(phases, contains(SyncUiPhase.verifying));
      expect(phases, contains(SyncUiPhase.synced));
      expect(
        states.every((state) => state.progress >= 0 && state.progress <= 1),
        isTrue,
      );
      expect(harness.transport.publishCalls, 2);
      expect(harness.metadata.markSyncedCalls, 1);

      final rendered = states
          .map((state) => state.toSafeMap().toString())
          .join();
      expect(rendered.contains('unit_test_token_not_a_secret'), isFalse);
      expect(rendered.contains(fixturePassphrase), isFalse);

      await subscription.cancel();
      coordinator.dispose();
      auth.dispose();
    },
  );

  test('progress can be reported directly with a module label', () async {
    final harness = await buildHarness(snapshot: defaultSnapshot(count: 1));
    final auth = FakeAuthProvider(session: fixtureSession());
    final coordinator = SyncCoordinator(
      engine: harness.engine,
      auth: auth,
      enabled: () => true,
      cancellation: harness.token,
    );

    coordinator.reportProgress(
      const SyncUploadProgress(
        stage: SyncUploadStage.encrypting,
        completed: 1,
        total: 2,
        module: 'notes',
        message: 'Encrypting notes',
      ),
    );

    expect(coordinator.current.phase, SyncUiPhase.encrypting);
    expect(coordinator.current.progress, 0.5);
    expect(coordinator.current.moduleLabel, 'notes');
    expect(coordinator.current.safeMessage, 'Encrypting notes');

    coordinator.dispose();
    auth.dispose();
  });

  test('auth failure is blocked without touching the engine', () async {
    final snapshot = defaultSnapshot(count: 1);
    final harness = await buildHarness(snapshot: snapshot);
    seedDefault(snapshot, harness.metadata);
    final auth = FakeAuthProvider(session: null, failRefresh: true);
    final coordinator = SyncCoordinator(
      engine: harness.engine,
      auth: auth,
      enabled: () => true,
      cancellation: harness.token,
      clock: () => fixtureNow,
    );
    final states = <SyncUiState>[];
    final subscription = coordinator.states.listen(states.add);

    await coordinator.connect();
    await coordinator.startBackup();

    expect(coordinator.current.phase, SyncUiPhase.blocked);
    // Blocked অবস্থা থেকে startBackup আবার চেষ্টা করে (আগে চিরকাল
    // আটকে থাকত), তাই auth দ্বিতীয়বারও ডাকা হয়; engine ছোঁয়া হয় না।
    expect(auth.ensureFreshCalls, 2);
    expect(harness.transport.readRefCalls, 0);
    expect(harness.transport.publishCalls, 0);

    await subscription.cancel();
    coordinator.dispose();
    auth.dispose();
  });
}
