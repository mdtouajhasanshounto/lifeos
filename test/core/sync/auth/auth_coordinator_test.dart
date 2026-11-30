import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/auth/auth_session.dart';
import 'package:lifeos/core/sync/auth/backend_exchange_auth_provider.dart';
import 'package:lifeos/core/sync/auth/github_auth_provider.dart';
import 'package:lifeos/core/sync/auth/pat_auth_provider.dart';
import 'package:lifeos/core/sync/auth/token_store.dart';
import 'package:lifeos/core/sync/sync_status.dart';

/// Minimal provider used to test coordinator-level scope enforcement.
class FakeProvider implements GitHubAuthProvider {
  FakeProvider(this.session);

  final AuthSession session;
  final StreamController<AuthState> _states =
      StreamController<AuthState>.broadcast();

  @override
  String get id => 'fake';

  @override
  Set<AuthMode> get supportedModes => const {AuthMode.pat};

  @override
  Stream<AuthState> get changes => _states.stream;

  @override
  Future<AuthSession?> current() async => session;

  @override
  Future<AuthSession> connect(AuthMode mode) async => session;

  @override
  Future<AuthSession> ensureFresh() async => session;

  @override
  Future<void> disconnect() async {}
}

void main() {
  const secret = 'ghp_coordinator_secret';
  final now = DateTime.utc(2026, 11, 14, 12);

  group('AuthCoordinator', () {
    test('provider swap never changes the credential store', () async {
      final store = InMemoryTokenStore();
      final pat = PatAuthProvider(store: store, clock: () => now);
      final backend = BackendExchangeAuthProvider();
      final logs = <String>[];
      final coordinator = AuthCoordinator(
        providers: [pat, backend],
        providerId: 'pat',
        clock: () => now,
        logger: logs.add,
      );
      final states = <AuthState>[];
      coordinator.changes.listen(states.add);
      await pat.submitPat(secret);

      expect(coordinator.select('does_not_exist'), isFalse);
      expect(coordinator.activeProviderId, 'pat');
      expect(
        (await coordinator.connect(AuthMode.pat)).credential.reveal(),
        secret,
      );
      expect((await coordinator.current())!.credential.reveal(), secret);
      expect((await coordinator.ensureFresh()).credential.reveal(), secret);

      expect(coordinator.select('backend'), isTrue);
      try {
        await coordinator.connect(AuthMode.backendExchange);
        fail('expected auth_mode_unsupported');
      } on SyncException catch (error) {
        expect(error.code, SyncErrorCodes.authModeUnsupported);
      }
      await coordinator.disconnect();
      expect(
        (await store.read())!.reveal(),
        secret,
      ); // backend stub owns no store

      expect(coordinator.select('pat'), isTrue);
      await coordinator.disconnect();
      expect(await store.read(), isNull);

      // Re-connect without a credential now fails and is reported as an error.
      try {
        await coordinator.connect(AuthMode.pat);
        fail('expected auth_required');
      } on SyncException catch (error) {
        expect(error.code, SyncErrorCodes.authRequired);
      }
      // Broadcast stream delivery is scheduled in a microtask.
      await Future<void>.delayed(Duration.zero);

      expect(states, contains(AuthState.connected));
      expect(states, contains(AuthState.error));
      expect(states, contains(AuthState.disconnected));
      expect(logs.join().contains(secret), isFalse);
      await coordinator.dispose();
    });

    test(
      'rejects a session with insufficient scopes before publishing it',
      () async {
        final weakSession = AuthSession(
          providerId: 'fake',
          credential: const AuthCredential(
            token: secret,
            mode: AuthMode.pat,
            scopes: {'public_repo'},
          ),
          connectedAt: now,
        );
        final coordinator = AuthCoordinator(
          providers: [FakeProvider(weakSession)],
          providerId: 'fake',
          clock: () => now,
        );

        try {
          await coordinator.connect(AuthMode.pat);
          fail('expected auth_scope_missing');
        } on SyncException catch (error) {
          expect(error.code, SyncErrorCodes.authScopeMissing);
        }

        try {
          await coordinator.ensureFresh();
          fail('expected auth_scope_missing');
        } on SyncException catch (error) {
          expect(error.code, SyncErrorCodes.authScopeMissing);
        }
        await coordinator.dispose();
      },
    );

    test('unknown provider id is rejected at construction', () {
      expect(
        () => AuthCoordinator(
          providers: [BackendExchangeAuthProvider()],
          providerId: 'nope',
        ),
        throwsA(isA<AuthException>()),
      );
    });
  });
}
