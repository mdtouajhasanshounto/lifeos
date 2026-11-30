import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/auth/auth_session.dart';
import 'package:lifeos/core/sync/sync_status.dart';

void main() {
  group('AuthMode / AuthState wire names', () {
    test('round-trip without enum indexes', () {
      for (final mode in AuthMode.values) {
        expect(AuthMode.fromWire(mode.wire), mode);
      }
      expect(AuthMode.fromWire('future_mode'), isNull);
      expect(AuthState.connected.wire, 'connected');
    });
  });

  group('GitHubScopes', () {
    test('repo implies public_repo but not read:user', () {
      expect(
        GitHubScopes.satisfies(const {'repo'}, const {'public_repo'}),
        isTrue,
      );
      expect(
        GitHubScopes.satisfies(const {'repo'}, const {'repo', 'read:user'}),
        isFalse,
      );
      expect(
        GitHubScopes.satisfies(const {
          'repo',
          'read:user',
        }, GitHubScopes.defaultRequired),
        isTrue,
      );
    });

    test('public_repo alone cannot satisfy private repo access', () {
      expect(
        GitHubScopes.satisfies(const {
          'public_repo',
          'read:user',
        }, GitHubScopes.defaultRequired),
        isFalse,
      );
    });
  });

  group('AuthSession', () {
    const secret = 'secret_session_value';
    final credential = AuthCredential(
      token: secret,
      mode: AuthMode.deviceFlow,
      scopes: const {'repo', 'read:user'},
    );

    test('toString and redacted map omit the token', () {
      final session = AuthSession(
        providerId: 'device_flow',
        credential: credential,
        connectedAt: DateTime.utc(2026, 11, 14, 12),
        login: 'octocat',
      );

      expect(session.toString().contains(secret), isFalse);
      expect(session.toRedactedMap().toString().contains(secret), isFalse);
      expect(session.toRedactedMap()['providerId'], 'device_flow');
      expect(session.toRedactedMap()['login'], 'octocat');
      expect(session.hasRequiredScopes(GitHubScopes.defaultRequired), isTrue);
    });

    test('withCredential keeps provider identity and uses caller clock', () {
      final session = AuthSession(
        providerId: 'device_flow',
        credential: credential,
        connectedAt: DateTime.utc(2026, 1, 1),
      );
      final refreshed = session.withCredential(
        credential,
        DateTime.utc(2026, 11, 14, 12),
      );

      expect(refreshed.providerId, 'device_flow');
      expect(refreshed.connectedAt, DateTime.utc(2026, 11, 14, 12));
    });

    test('expired session is reported, not refreshed implicitly', () {
      final expired = AuthCredential(
        token: secret,
        mode: AuthMode.deviceFlow,
        scopes: const {'repo', 'read:user'},
        expiresAt: DateTime.utc(2026, 11, 14, 12),
      );
      final session = AuthSession(
        providerId: 'device_flow',
        credential: expired,
        connectedAt: DateTime.utc(2026, 11, 14, 11),
      );

      expect(session.isExpiredAt(DateTime.utc(2026, 11, 14, 12)), isTrue);
      expect(session.isExpiredAt(DateTime.utc(2026, 11, 14, 11, 59)), isFalse);
    });
  });

  group('AuthException factories', () {
    test('codes match the UI-facing taxonomy', () {
      expect(AuthException.required('pat').code, SyncErrorCodes.authRequired);
      expect(
        AuthException.scopeMissing('pat').code,
        SyncErrorCodes.authScopeMissing,
      );
      expect(AuthException.denied('x').code, SyncErrorCodes.authDenied);
      expect(AuthException.expired('x').code, SyncErrorCodes.authExpired);
      expect(
        AuthException.unsupported('x', 'off').code,
        SyncErrorCodes.authUnsupported,
      );
      expect(
        AuthException.modeUnsupported('x', AuthMode.pat).code,
        SyncErrorCodes.authModeUnsupported,
      );
    });
  });
}
