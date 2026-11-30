import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/auth/auth_session.dart';
import 'package:lifeos/core/sync/auth/token_store.dart';
import 'package:lifeos/core/sync/sync_status.dart';

class FakeBackend implements SecureStorageBackend {
  final Map<String, String> values = <String, String>{};
  final List<String> operations = <String>[];

  @override
  Future<String?> read(String key) async {
    operations.add('read:$key');
    return values[key];
  }

  @override
  Future<void> write(String key, String value) async {
    operations.add('write:$key');
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    operations.add('delete:$key');
    values.remove(key);
  }
}

const String _secret = 'ghp_phase6_secret_do_not_log';

AuthCredential sampleCredential({DateTime? expiresAt}) => AuthCredential(
  token: _secret,
  mode: AuthMode.pat,
  scopes: const {'repo', 'read:user'},
  expiresAt: expiresAt,
);

void main() {
  group('SecureTokenStore', () {
    test('stores one encrypted blob under a stable key', () async {
      final backend = FakeBackend();
      final store = SecureTokenStore(backend: backend);

      await store.write(sampleCredential());
      final raw = backend.values[kCredentialStorageKey];

      expect(raw, isNotNull);
      expect(raw, contains(_secret)); // plaintext only inside the secure blob
      expect(backend.operations, contains('write:$kCredentialStorageKey'));
      expect((await store.read())!.reveal(), _secret);
    });

    test(
      'malformed or unknown-version payloads are treated as absent',
      () async {
        final backend = FakeBackend();
        final store = SecureTokenStore(backend: backend);

        backend.values[kCredentialStorageKey] = 'not json';
        expect(await store.read(), isNull);

        backend.values[kCredentialStorageKey] =
            '{"v":99,"mode":"pat","scopes":["repo"],"token":"x"}';
        expect(await store.read(), isNull);
      },
    );

    test('disconnect purge issues exactly one delete', () async {
      final backend = FakeBackend();
      final store = SecureTokenStore(backend: backend);
      await store.write(sampleCredential());

      await store.clear();

      expect(await store.read(), isNull);
      expect(
        backend.operations.where((op) => op == 'delete:$kCredentialStorageKey'),
        hasLength(1),
      );
    });
  });

  group('InMemoryTokenStore', () {
    test('isolates credentials between instances', () async {
      final first = InMemoryTokenStore();
      final second = InMemoryTokenStore();
      await first.write(sampleCredential());

      expect((await first.read())!.reveal(), _secret);
      expect(await second.read(), isNull);
    });
  });

  group('AuthCredential redaction', () {
    test('secret never appears in redacted map or toString', () {
      final credential = sampleCredential();

      expect(credential.reveal(), _secret);
      expect(credential.toRedactedMap().toString().contains(_secret), isFalse);
      expect(credential.toString().contains(_secret), isFalse);
      expect(credential.toRedactedMap()['token'], '***');
    });

    test('stored map is versioned and carries UTC expiry', () {
      final credential = sampleCredential(
        expiresAt: DateTime.parse('2026-11-14T12:00:00+06:00'),
      );
      final map = credential.toStoredMap();

      expect(map['v'], 1);
      expect(map['mode'], 'pat');
      expect(map['expiresAt'], '2026-11-14T06:00:00.000Z');
      expect(AuthCredential.fromStoredMap(map)!.reveal(), _secret);
    });

    test('expiry boundary is fail-closed', () {
      final at = DateTime.utc(2026, 11, 14, 12);
      final credential = sampleCredential(expiresAt: at);

      expect(credential.isExpiredAt(at), isTrue);
      expect(
        credential.isExpiredAt(at.subtract(const Duration(seconds: 1))),
        isFalse,
      );
    });
  });

  group('AuthException', () {
    test('carries typed codes without leaking the secret', () {
      final error = AuthException.invalidCredential('pat');
      expect(error.code, SyncErrorCodes.invalidCredential);
      expect(error.toString().contains(_secret), isFalse);
      expect(error.details?['providerId'], 'pat');
    });
  });
}
