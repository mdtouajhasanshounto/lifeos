import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/auth/auth_session.dart';
import 'package:lifeos/core/sync/auth/device_flow_auth_provider.dart';
import 'package:lifeos/core/sync/auth/token_store.dart';
import 'package:lifeos/core/sync/sync_status.dart';

class FakeDeviceFlowClient implements DeviceFlowClient {
  FakeDeviceFlowClient({required this.results, DeviceFlowChallenge? challenge})
    : challenge =
          challenge ??
          DeviceFlowChallenge(
            deviceCode: 'device_code_secret',
            userCode: 'ABCD-1234',
            verificationUri: 'https://github.com/login/device',
            intervalSeconds: 2,
            expiresAt: DateTime.utc(2026, 11, 14, 12, 1),
          );

  final DeviceFlowChallenge challenge;
  final List<DeviceFlowResult> results;
  final List<String> polled = <String>[];
  int startCallCount = 0;
  int _cursor = 0;

  @override
  Future<DeviceFlowChallenge> start() async {
    startCallCount++;
    return challenge;
  }

  @override
  Future<DeviceFlowResult> poll(String deviceCode) async {
    polled.add(deviceCode);
    if (_cursor >= results.length) return DeviceFlowResult.pending();
    return results[_cursor++];
  }
}

AuthCredential successCredential({
  Set<String> scopes = const {'repo', 'read:user'},
}) => AuthCredential(
  token: 'oauth_secret_token',
  mode: AuthMode.deviceFlow,
  scopes: scopes,
  expiresAt: DateTime.utc(2026, 11, 14, 13),
);

void main() {
  final now = DateTime.utc(2026, 11, 14, 12);

  DeviceFlowAuthProvider makeProvider(
    TokenStore store,
    FakeDeviceFlowClient client,
    List<Duration> delays,
    List<String> logs, {
    int maxPolls = 12,
  }) => DeviceFlowAuthProvider(
    store: store,
    client: client,
    clock: () => now,
    delay: (duration) async => delays.add(duration),
    maxPolls: maxPolls,
    logger: logs.add,
  );

  Future<SyncException> codeOf(Future<dynamic> Function() action) async {
    try {
      await action();
      fail('expected an auth exception');
    } catch (error) {
      expect(error, isA<SyncException>());
      return error as SyncException;
    }
  }

  group('DeviceFlowAuthProvider', () {
    test('pending → slow_down → success stores the credential', () async {
      final store = InMemoryTokenStore();
      final client = FakeDeviceFlowClient(
        results: [
          DeviceFlowResult.pending(),
          DeviceFlowResult.slowDown(intervalSeconds: 7),
          DeviceFlowResult.success(successCredential()),
        ],
      );
      final delays = <Duration>[];
      final logs = <String>[];
      final auth = makeProvider(store, client, delays, logs);
      final states = <AuthState>[];
      auth.changes.listen(states.add);

      final view = await auth.start();
      expect(view.userCode, 'ABCD-1234');
      expect(view.toMap().toString().contains('device_code_secret'), isFalse);
      expect(view.toMap()['intervalSeconds'], 2);

      final session = await auth.waitForAuthorization();

      expect(session.credential.reveal(), 'oauth_secret_token');
      expect((await store.read())!.reveal(), 'oauth_secret_token');
      expect(delays, [const Duration(seconds: 2), const Duration(seconds: 7)]);
      expect(client.polled, [
        'device_code_secret',
        'device_code_secret',
        'device_code_secret',
      ]);
      expect(states, contains(AuthState.connected));
      expect(logs.join().contains('oauth_secret_token'), isFalse);
      expect(logs.join().contains('device_code_secret'), isFalse);
    });

    test('denied and expired results never persist a credential', () async {
      for (final result in [
        DeviceFlowResult.denied(),
        DeviceFlowResult.expired(),
      ]) {
        final store = InMemoryTokenStore();
        final auth = makeProvider(
          store,
          FakeDeviceFlowClient(results: [result]),
          [],
          [],
        );
        await auth.start();

        final error = await codeOf(auth.waitForAuthorization);

        expect(
          error.code,
          result.status == DeviceFlowStatus.denied
              ? SyncErrorCodes.authDenied
              : SyncErrorCodes.authExpired,
        );
        expect(await store.read(), isNull);
      }
    });

    test('local expiry is checked before polling', () async {
      final client = FakeDeviceFlowClient(
        results: [DeviceFlowResult.success(successCredential())],
        challenge: DeviceFlowChallenge(
          deviceCode: 'dc',
          userCode: 'ABCD',
          verificationUri: 'https://github.com/login/device',
          intervalSeconds: 2,
          expiresAt: now.subtract(const Duration(seconds: 1)),
        ),
      );
      final auth = makeProvider(InMemoryTokenStore(), client, [], []);
      await auth.start();

      final error = await codeOf(auth.waitForAuthorization);

      expect(error.code, SyncErrorCodes.authExpired);
      expect(client.polled, isEmpty);
    });

    test('insufficient scopes are rejected before the write', () async {
      final store = InMemoryTokenStore();
      final auth = makeProvider(
        store,
        FakeDeviceFlowClient(
          results: [
            DeviceFlowResult.success(
              successCredential(scopes: const {'public_repo'}),
            ),
          ],
        ),
        [],
        [],
      );
      await auth.start();

      final error = await codeOf(auth.waitForAuthorization);

      expect(error.code, SyncErrorCodes.authScopeMissing);
      expect(await store.read(), isNull);
    });

    test('malformed success result is rejected', () async {
      final store = InMemoryTokenStore();
      final auth = makeProvider(
        store,
        FakeDeviceFlowClient(
          results: [
            DeviceFlowResult.success(
              AuthCredential(
                token: 'x',
                mode: AuthMode.pat,
                scopes: GitHubScopes.defaultRequired,
              ),
            ),
          ],
        ),
        [],
        [],
      );
      await auth.start();

      final error = await codeOf(auth.waitForAuthorization);

      expect(error.code, SyncErrorCodes.invalidCredential);
      expect(await store.read(), isNull);
    });

    test('poll budget is bounded', () async {
      final auth = makeProvider(
        InMemoryTokenStore(),
        FakeDeviceFlowClient(results: const []),
        [],
        [],
        maxPolls: 3,
      );
      await auth.start();

      final error = await codeOf(auth.waitForAuthorization);

      expect(error.code, SyncErrorCodes.authExpired);
    });

    test('wrong mode and duplicate start are rejected', () async {
      final auth = makeProvider(
        InMemoryTokenStore(),
        FakeDeviceFlowClient(results: const []),
        [],
        [],
      );
      final wrongMode = await codeOf(() => auth.connect(AuthMode.pat));
      expect(wrongMode.code, SyncErrorCodes.authModeUnsupported);

      await auth.start();
      final duplicate = await codeOf(auth.start);
      expect(duplicate.code, SyncErrorCodes.invalidState);
    });

    test('default client fails closed without an OAuth client id', () async {
      final auth = DeviceFlowAuthProvider(store: InMemoryTokenStore());

      final error = await codeOf(() => auth.connect(AuthMode.deviceFlow));

      expect(error.code, SyncErrorCodes.authUnsupported);
      expect(error.toString().contains('OAuth'), isTrue);
    });

    test('refresh clears the old credential before re-auth', () async {
      final store = InMemoryTokenStore();
      await store.write(successCredential());
      final client = FakeDeviceFlowClient(
        results: [DeviceFlowResult.success(successCredential())],
      );
      final auth = makeProvider(store, client, [], []);

      final session = await auth.refresh();

      expect(session.mode, AuthMode.deviceFlow);
      expect(client.startCallCount, 1);
    });

    test(
      'disconnect purges the stored credential and pending challenge',
      () async {
        final store = InMemoryTokenStore();
        final auth = makeProvider(
          store,
          FakeDeviceFlowClient(results: const []),
          [],
          [],
        );
        await store.write(successCredential());
        await auth.start();

        await auth.disconnect();

        expect(await store.read(), isNull);
        expect(auth.pendingView, isNull);
      },
    );
  });
}
