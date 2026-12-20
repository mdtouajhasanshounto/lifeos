/// Backup & Sync fix: খালি repo bootstrap, repo বদলানো, বাধ্যতামূলক
/// সংযোগ পরীক্ষা, বাংলা বার্তা, theme redesign preview।
/// আসল GitHub-এ কোনো অনুরোধ যায় না — সব mock।
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data' show ByteData;
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart' show MockClient;
import 'package:lifeos/core/sync/auth/auth_session.dart';
import 'package:lifeos/core/sync/auth/pat_auth_provider.dart';
import 'package:lifeos/core/sync/auth/token_store.dart';
import 'package:lifeos/core/sync/scheduling/connectivity_monitor.dart';
import 'package:lifeos/core/sync/scheduling/sync_scheduler.dart';
import 'package:lifeos/core/sync/sync_repository.dart';
import 'package:lifeos/core/sync/sync_status.dart';
import 'package:lifeos/core/sync/transport/github_transport.dart';
import 'package:lifeos/core/sync/transport/remote_transport.dart';
import 'package:lifeos/core/sync/ui/sync_settings_screen.dart';
import 'package:lifeos/core/sync/ui/sync_setup_screen.dart';
import 'package:lifeos/core/sync/ui/sync_ui_contract.dart';
import 'package:lifeos/core/sync/wiring/sync_config_store.dart';
import 'package:lifeos/core/sync/wiring/sync_messages_bn.dart';
import 'package:lifeos/core/sync/wiring/sync_setup_controller.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/theme/theme_pack.dart';

import 'core/sync/wiring/_setup_fakes.dart';
import 'core/sync/wiring/_wiring_fakes.dart';

const String _sha = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

AuthSession _session() => AuthSession(
  providerId: 'pat',
  credential: const AuthCredential(
    token: 'fixture_token_not_real',
    mode: AuthMode.pat,
    scopes: <String>{'repo', 'read:user'},
  ),
  connectedAt: DateTime.utc(2026, 12, 20),
);

GitHubTransport _transport(http.Client client) => GitHubTransport(
  owner: 'mdtouajhasanshounto',
  repo: 'Lifeos-backup',
  sessionProvider: () async => _session(),
  client: client,
  apiBase: Uri.parse('https://api.example.test/'),
);

http.Response _json(Object body, int status) => http.Response(
  jsonEncode(body),
  status,
  headers: const {'content-type': 'application/json'},
);

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    if (!File(path).existsSync()) continue;
    final bytes = await File(path).readAsBytes();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

Widget _app(Widget home, {required bool notebook}) {
  final colors = DesignSettings(
    pack: notebook ? DesignPack.notebook : DesignPack.glass,
  ).effectiveColors(AppColors.glass);
  final base = AppTheme.build(colors);
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: base.copyWith(
      textTheme: base.textTheme.apply(fontFamily: 'HindSiliguri'),
    ),
    builder: (context, child) => DefaultTextStyle.merge(
      style: const TextStyle(fontFamily: 'HindSiliguri'),
      child: child!,
    ),
    home: Scaffold(body: home),
  );
}

void main() {
  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('backup_sync_fix');
    Hive.init(dir.path);
    if (!Hive.isBoxOpen('settings')) await Hive.openBox('settings');
    await _loadFont('HindSiliguri', [
      'assets/fonts/HindSiliguri-Regular.ttf',
      'assets/fonts/HindSiliguri-Bold.ttf',
    ]);
    await _loadFont('BalooDa2', [
      'assets/fonts/BalooDa2-Regular.ttf',
      'assets/fonts/BalooDa2-Bold.ttf',
    ]);
    await _loadFont('MaterialIcons', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
  });

  group('খালি repo bootstrap', () {
    test('readRef 409 empty পেলে প্রথম ফাইল বসিয়ে আবার পড়ে', () async {
      final requests = <String>[];
      var bootstrapped = false;
      final client = MockClient((request) async {
        requests.add('${request.method} ${request.url.path}');
        if (request.url.path.endsWith('/git/ref/heads/main')) {
          if (!bootstrapped) {
            return _json({'message': 'Git Repository is empty.'}, 409);
          }
          return _json({
            'ref': 'refs/heads/main',
            'object': {'sha': _sha, 'type': 'commit'},
          }, 200);
        }
        if (request.method == 'PUT' &&
            request.url.path.endsWith('/contents/lifeos/README.md')) {
          final body = jsonDecode(request.body) as Map;
          expect(body['branch'], 'main');
          expect(body['content'], isNotEmpty);
          bootstrapped = true;
          return _json({
            'content': {'sha': _sha},
            'commit': {'sha': _sha},
          }, 201);
        }
        return _json({'message': 'unexpected'}, 500);
      });
      final transport = _transport(client);
      final ref = await transport.readRef();
      expect(ref.sha, _sha);
      expect(requests.where((r) => r.startsWith('PUT')).length, 1);
      transport.dispose();
    });

    test('409 conflict হলে bootstrap হয় না, conflict-ই থাকে', () async {
      var puts = 0;
      final client = MockClient((request) async {
        if (request.method == 'PUT') puts++;
        return _json({'message': 'Update is not a fast forward'}, 409);
      });
      final transport = _transport(client);
      await expectLater(
        transport.readRef(),
        throwsA(isA<TransportConflictException>()),
      );
      expect(puts, 0);
      transport.dispose();
    });

    test(
      'সংযোগ পরীক্ষা: খালি repo ঠিক, লেখার অনুমতি না থাকলে ব্যর্থ',
      () async {
        MockClient clientWith({required bool push}) =>
            MockClient((request) async {
              if (request.url.path.endsWith(
                '/repos/mdtouajhasanshounto/Lifeos-backup',
              )) {
                return _json({
                  'private': true,
                  'permissions': {'push': push, 'pull': true},
                }, 200);
              }
              return _json({'message': 'Git Repository is empty.'}, 409);
            });

        final empty = await testGitHubConnection(
          owner: 'mdtouajhasanshounto',
          repo: 'Lifeos-backup',
          branch: 'main',
          pat: 'fixture_token_not_real',
          client: clientWith(push: true),
          apiBase: Uri.parse('https://api.example.test/'),
        );
        expect(empty.ok, isTrue);
        expect(empty.messageBn, contains('খালি'));

        final noPush = await testGitHubConnection(
          owner: 'mdtouajhasanshounto',
          repo: 'Lifeos-backup',
          branch: 'main',
          pat: 'fixture_token_not_real',
          client: clientWith(push: false),
          apiBase: Uri.parse('https://api.example.test/'),
        );
        expect(noPush.ok, isFalse);
        expect(noPush.messageBn, contains('Contents: Read and write'));
      },
    );
  });

  group('scheduler বার্তা', () {
    test('policy আটকালে policy_blocked, invalid_state নয়', () async {
      final store = InMemorySchedulerStateStore();
      final scheduler = SyncScheduler(
        cycle: _Cycle(),
        connectivity: ConnectivityMonitor(
          provider: FakeConnectivityProvider(
            ConnectivitySnapshot(
              kind: ConnectivityKind.wifi,
              isOnline: true,
              isMetered: false,
              sampledAt: DateTime.utc(2026, 12, 20),
            ),
          ),
          clock: () => DateTime.utc(2026, 12, 20),
        ),
        readDeviceGuards: () async => const DeviceGuardSnapshot(
          batteryPercent: 5,
          isCharging: false,
          freeBytes: 1024 * 1024 * 1024,
          totalBytes: 2 * 1024 * 1024 * 1024,
        ),
        policy: const DefaultSyncPolicy(),
        clock: _Clock(),
        stateStore: store,
      );
      final result = await scheduler.runNow();
      expect(result.code, SyncErrorCodes.policyBlocked);
      expect((await store.read()).lastCode, SyncErrorCodes.policyBlocked);
      expect(
        banglaSyncError(SyncErrorCodes.policyBlocked),
        contains('ব্যাটারি'),
      );
    });

    test('ব্যর্থ cycle-এর error code state-এ থাকে', () async {
      final store = InMemorySchedulerStateStore();
      final scheduler = SyncScheduler(
        cycle: _Cycle(
          outcome: SyncCycleOutcome.failed,
          code: SyncErrorCodes.transportNotFound,
        ),
        connectivity: ConnectivityMonitor(
          provider: FakeConnectivityProvider(
            ConnectivitySnapshot(
              kind: ConnectivityKind.wifi,
              isOnline: true,
              isMetered: false,
              sampledAt: DateTime.utc(2026, 12, 20),
            ),
          ),
          clock: () => DateTime.utc(2026, 12, 20),
        ),
        readDeviceGuards: () async => const DeviceGuardSnapshot(
          batteryPercent: 80,
          isCharging: true,
          freeBytes: 1024 * 1024 * 1024,
          totalBytes: 2 * 1024 * 1024 * 1024,
        ),
        policy: const DefaultSyncPolicy(),
        clock: _Clock(),
        stateStore: store,
      );
      final result = await scheduler.runNow();
      expect(result.outcome, SyncCycleOutcome.failed);
      expect(result.code, SyncErrorCodes.transportNotFound);
      final state = await store.read();
      expect(state.lastCode, SyncErrorCodes.transportNotFound);
      expect(state.consecutiveFailures, 1);
      expect(state.nextEligibleAt, isNotNull);
    });
  });

  group('প্রথম sync-এর বার্তা', () {
    test('আগে generic ছিল এমন code-গুলোর বাংলা কারণ আছে', () {
      for (final code in <String>[
        SyncErrorCodes.metadataMissing,
        SyncErrorCodes.recordTooLarge,
        SyncErrorCodes.duplicateId,
        SyncErrorCodes.missingId,
        SyncErrorCodes.integrityFailed,
        SyncErrorCodes.transportInvalidRequest,
        SyncErrorCodes.mediaUploadFailed,
        SyncErrorCodes.invalidState,
      ]) {
        final message = banglaSyncError(code);
        expect(message, isNot(contains('কিছু একটা আটকে গেছে')), reason: code);
        expect(message, isNot(contains(code)), reason: code);
      }
      // অজানা code হলে code-টা থাকে, যাতে জানানো যায়।
      expect(banglaSyncError('totally_unknown'), contains('totally_unknown'));
    });
  });

  group('repo বদলানো', () {
    late TempSetupDir temp;
    late MemorySecureStorageBackend storage;
    late SyncConfigStore configStore;

    setUp(() async {
      temp = await TempSetupDir.create('repo_change');
      storage = MemorySecureStorageBackend();
      configStore = SyncConfigStore(baseDir: temp.dir);
      await configStore.write(
        const SyncSetupConfig(
          owner: 'mdtouajhasanshounto',
          repo: 'wrong-repo',
          branch: 'main',
          deviceTag: 'dev00042',
          backupId: 'bkp_fixture_12345678',
          privateRepo: true,
          connectMode: AuthMode.pat,
        ),
      );
      final auth = PatAuthProvider(store: SecureTokenStore(backend: storage));
      await auth.submitPat('fixture_token_not_real');
      await storage.write('keyring_fixture', 'wrapped-keyring-unchanged');
    });

    tearDown(() async => temp.dispose());

    SyncSetupController controllerWith(bool testOk) => SyncSetupController(
      configStore: configStore,
      storage: storage,
      repository: SyncRepository.instance,
      factory: FakeBundleFactory(storage: storage),
      baseDir: temp.dir,
      connectionTester:
          ({
            required String owner,
            required String repo,
            required String branch,
            required String pat,
          }) async {
            expect(pat, 'fixture_token_not_real');
            return ConnectionTestResult(
              ok: testOk,
              messageBn: testOk ? 'ঠিক আছে' : 'পাওয়া যায়নি',
            );
          },
    );

    test('পরীক্ষা পাস করলে repo বদলায়, keyring/token ছোঁয়া হয় না', () async {
      final before = Map<String, String>.of(storage.values);
      final result = await controllerWith(true).changeRepoTarget(
        owner: 'mdtouajhasanshounto',
        repo: 'Lifeos-backup',
        branch: 'main',
        privateRepo: true,
      );
      expect(result.ok, isTrue);
      final config = await configStore.read();
      expect(config!.repo, 'Lifeos-backup');
      expect(config.backupId, 'bkp_fixture_12345678');
      expect(config.deviceTag, 'dev00042');
      expect(storage.values, before);
    });

    test('পরীক্ষা ব্যর্থ হলে config বদলায় না', () async {
      final result = await controllerWith(false).changeRepoTarget(
        owner: 'mdtouajhasanshounto',
        repo: 'Lifeos-backup',
        branch: 'main',
        privateRepo: true,
      );
      expect(result.ok, isFalse);
      expect((await configStore.read())!.repo, 'wrong-repo');
    });
  });

  group('পর্দা', () {
    testWidgets('settings: repo দেখায়, বদলান আছে, error বাংলায়', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      var changeCalls = 0;
      final controller = _FakeUiController(
        const SyncUiState(phase: SyncUiPhase.error, errorCode: 'invalid_state'),
      );
      await tester.pumpWidget(
        _app(
          SyncSettingsScreen(
            controller: controller,
            repoConfig: const SyncSetupConfig(
              owner: 'mdtouajhasanshounto',
              repo: 'wrong-repo',
              branch: 'main',
              deviceTag: 'dev00042',
              backupId: 'bkp_fixture_12345678',
              privateRepo: true,
              connectMode: AuthMode.pat,
            ),
            onChangeRepo: () async => changeCalls++,
            onBack: () {},
          ),
          notebook: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('mdtouajhasanshounto/wrong-repo'), findsOneWidget);
      expect(find.text('invalid_state'), findsNothing);
      expect(find.textContaining('অবস্থা মিলছে না'), findsOneWidget);
      await tester.ensureVisible(find.text('Repository বদলান'));
      await tester.tap(find.text('Repository বদলান'));
      expect(changeCalls, 1);
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(Scaffold).first,
        matchesGoldenFile('goldens/backup_sync_settings_notebook.png'),
      );
    });

    testWidgets('setup: বাংলা label ও উদাহরণ, পরীক্ষা ছাড়া চালু হয় না', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      var submits = 0;
      await tester.pumpWidget(
        _app(
          SyncSetupScreen(
            onSubmit: (_) async => submits++,
            onRestore: (_, _) async {},
            onPreview: () {},
            onTestConnection:
                ({
                  required String owner,
                  required String repo,
                  required String branch,
                  required String pat,
                }) async => const ConnectionTestResult(
                  ok: false,
                  messageBn: 'Repository খুঁজে পাওয়া যাচ্ছে না।',
                ),
            onBack: () {},
          ),
          notebook: false,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('GitHub username (owner)'), findsOneWidget);
      expect(find.text('Repository-র নাম'), findsOneWidget);
      expect(find.text('যেমন: Lifeos-backup'), findsOneWidget);

      Future<void> fill(String label, String value) async {
        final field = find.widgetWithText(TextField, label);
        await tester.ensureVisible(field);
        await tester.enterText(field, value);
      }

      await fill('GitHub username (owner)', 'mdtouajhasanshounto');
      await fill('Repository-র নাম', 'Lifeos-backup');
      await fill('GitHub token (PAT)', 'fixture_token_not_real');
      await fill('Passphrase', 'correct horse battery');
      await fill('Passphrase আবার লিখুন', 'correct horse battery');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      final check = find.textContaining('বুঝেছি — চালু করলে');
      await tester.ensureVisible(check);
      await tester.pumpAndSettle();
      await tester.tap(check);
      await tester.pumpAndSettle();

      final submit = find.widgetWithText(FilledButton, 'চালু করুন');
      await tester.scrollUntilVisible(
        submit,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(submit);
      await tester.pumpAndSettle();
      // সংযোগ পরীক্ষা ব্যর্থ — submit হয়নি, কারণ বাংলায় দেখাচ্ছে।
      expect(submits, 0);
      expect(find.textContaining('কিছুই save হয়নি'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(Scaffold).first,
        matchesGoldenFile('goldens/backup_sync_setup_glass.png'),
      );
    });

    testWidgets('repo বদলানোর পর্দা: আগের মান বসানো, token ঘর নেই', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          SyncSetupScreen(
            repoEditMode: true,
            initialOwner: 'mdtouajhasanshounto',
            initialRepo: 'wrong-repo',
            onSubmit: (_) async {},
            onPreview: () {},
            onTestStoredConnection: ({
              required String owner,
              required String repo,
              required String branch,
            }) async => const ConnectionTestResult(ok: true, messageBn: 'ঠিক'),
            onSubmitRepoChange:
                ({
                  required String owner,
                  required String repo,
                  required String branch,
                  required bool privateRepo,
                }) async =>
                    const ConnectionTestResult(ok: true, messageBn: 'হয়েছে'),
            onBack: () {},
          ),
          notebook: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Repository বদলান'), findsWidgets);
      expect(find.text('wrong-repo'), findsOneWidget);
      expect(find.text('GitHub token (PAT)'), findsNothing);
      expect(find.text('Passphrase'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}

class _Cycle implements SyncCyclePort {
  _Cycle({this.outcome = SyncCycleOutcome.ran, this.code});

  final SyncCycleOutcome outcome;
  final String? code;

  @override
  Future<SyncCycleResult> runCycle({required SyncTrigger trigger}) async =>
      SyncCycleResult(
        outcome: outcome,
        trigger: trigger,
        completedAt: DateTime.utc(2026, 12, 20),
        code: code,
      );
}

class _FakeUiController implements SyncUiController {
  _FakeUiController(this.current);

  @override
  final SyncUiState current;

  @override
  Stream<SyncUiState> get states => const Stream.empty();

  @override
  Future<void> connect() async {}

  @override
  Future<void> startBackup() async {}

  @override
  Future<void> cancel() async {}

  @override
  void dispose() {}
}

class _Clock implements SchedulerClock {
  @override
  DateTime now() => DateTime.utc(2026, 12, 20);

  @override
  Future<void> delay(Duration duration) async {}
}
