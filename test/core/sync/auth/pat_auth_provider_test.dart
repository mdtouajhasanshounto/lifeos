import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/auth/auth_session.dart';
import 'package:lifeos/core/sync/auth/pat_auth_provider.dart';
import 'package:lifeos/core/sync/auth/token_store.dart';
import 'package:lifeos/core/sync/sync_status.dart';

void main() {
  const secret = 'ghp_dev_pat_secret';
  final now = DateTime.utc(2026, 11, 14, 12);

  PatAuthProvider provider(TokenStore store, List<String> logs) =>
      PatAuthProvider(store: store, clock: () => now, logger: logs.add);

  Future<SyncException> codeOf(Future<dynamic> Function() action) async {
    try {
      await action();
      fail('expected an auth exception');
    } catch (error) {
      expect(error, isA<SyncException>());
      return error as SyncException;
    }
  }

  group('PatAuthProvider', () {
    test(
      'submitPat persists only after validation and returns a session',
      () async {
        final store = InMemoryTokenStore();
        final logs = <String>[];
        final auth = provider(store, logs);

        final session = await auth.submitPat('  $secret  ');

        expect(session.providerId, 'pat');
        expect(session.mode, AuthMode.pat);
        expect(session.connectedAt, now);
        expect((await store.read())!.reveal(), secret);
        expect(session.toString().contains(secret), isFalse);
        expect(logs.join().contains(secret), isFalse);
        expect(logs, contains('pat_accepted provider=pat'));
      },
    );

    test('empty and whitespace tokens are rejected with no write', () async {
      for (final value in ['', '   ', 'two words']) {
        final store = InMemoryTokenStore();
        final error = await codeOf(() => provider(store, []).submitPat(value));

        expect(error.code, SyncErrorCodes.invalidCredential);
        expect(await store.read(), isNull);
      }
    });

    test('current/connect/ensureFresh restore the stored credential', () async {
      final store = InMemoryTokenStore();
      final auth = provider(store, []);
      await auth.submitPat(secret);

      expect((await auth.current())!.credential.reveal(), secret);
      expect((await auth.connect(AuthMode.pat)).credential.reveal(), secret);
      expect((await auth.ensureFresh()).credential.reveal(), secret);
      expect(auth.supportsRefresh, isFalse);
    });

    test('missing credential fails with auth_required', () async {
      final error = await codeOf(
        () => provider(InMemoryTokenStore(), []).ensureFresh(),
      );
      expect(error.code, SyncErrorCodes.authRequired);
    });

    test('unsupported mode fails closed', () async {
      for (final mode in [AuthMode.deviceFlow, AuthMode.backendExchange]) {
        final error = await codeOf(
          () => provider(InMemoryTokenStore(), []).connect(mode),
        );
        expect(error.code, SyncErrorCodes.authModeUnsupported);
      }
    });

    test('expired credential blocks ensureFresh', () async {
      final store = InMemoryTokenStore();
      await store.write(
        AuthCredential(
          token: secret,
          mode: AuthMode.pat,
          scopes: GitHubScopes.defaultRequired,
          expiresAt: now.subtract(const Duration(seconds: 1)),
        ),
      );

      final error = await codeOf(() => provider(store, []).ensureFresh());
      expect(error.code, SyncErrorCodes.authExpired);
    });

    test('scope gap blocks ensureFresh', () async {
      final store = InMemoryTokenStore();
      await store.write(
        AuthCredential(
          token: secret,
          mode: AuthMode.pat,
          scopes: const {'public_repo'},
        ),
      );

      final error = await codeOf(() => provider(store, []).ensureFresh());
      expect(error.code, SyncErrorCodes.authScopeMissing);
    });

    test('disconnect purges the credential and emits disconnected', () async {
      final store = InMemoryTokenStore();
      final auth = provider(store, []);
      final states = <AuthState>[];
      auth.changes.listen(states.add);
      await auth.submitPat(secret);

      await auth.disconnect();
      await auth.disconnect(); // idempotent

      expect(await store.read(), isNull);
      expect(states, contains(AuthState.disconnected));
    });
  });
}
