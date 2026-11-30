import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/auth/auth_session.dart';
import 'package:lifeos/core/sync/auth/backend_exchange_auth_provider.dart';
import 'package:lifeos/core/sync/auth/token_store.dart';
import 'package:lifeos/core/sync/sync_status.dart';

void main() {
  group('BackendExchangeAuthProvider (stub)', () {
    test('is unavailable and supports no modes', () async {
      final logs = <String>[];
      final auth = BackendExchangeAuthProvider(logger: logs.add);

      expect(auth.supportedModes, isEmpty);
      expect(await auth.current(), isNull);

      try {
        await auth.connect(AuthMode.backendExchange);
        fail('expected auth_unsupported');
      } on SyncException catch (error) {
        expect(error.code, SyncErrorCodes.authUnsupported);
      }
      try {
        await auth.ensureFresh();
        fail('expected auth_unsupported');
      } on SyncException catch (error) {
        expect(error.code, SyncErrorCodes.authUnsupported);
      }
      expect(logs, contains('backend_exchange_unavailable provider=backend'));
    });

    test('disconnect is a safe no-op and never touches a store', () async {
      final store = InMemoryTokenStore();
      await store.write(
        const AuthCredential(
          token: 'unrelated',
          mode: AuthMode.pat,
          scopes: {'repo', 'read:user'},
        ),
      );
      final auth = BackendExchangeAuthProvider();

      await auth.disconnect();

      expect((await store.read())!.reveal(), 'unrelated');
    });
  });
}
