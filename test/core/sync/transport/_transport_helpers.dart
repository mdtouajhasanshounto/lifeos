import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:lifeos/core/sync/auth/auth_session.dart';
import 'package:lifeos/core/sync/transport/github_transport.dart';
import 'package:lifeos/core/sync/transport/rate_limiter.dart';
import 'package:lifeos/core/sync/transport/retry_policy.dart';

const String testToken = 'unit_test_token_not_a_secret';
const String testProviderId = 'unit_test_provider';

class FakeClock {
  FakeClock(this.now);

  DateTime now;

  Future<void> sleep(Duration duration) async {
    // No real delay: tests record the requested duration and advance time.
    await Future<void>.delayed(Duration.zero);
    now = now.add(duration);
  }
}

AuthSession testSession(DateTime now, {String token = testToken}) =>
    AuthSession(
      providerId: testProviderId,
      credential: AuthCredential(
        token: token,
        mode: AuthMode.pat,
        scopes: const <String>{'repo', 'read:user'},
      ),
      connectedAt: now,
    );

String shaOf(String digit, [int length = 40]) => digit * length;

GitHubTransport buildTransport({
  required http.Client client,
  FakeClock? clock,
  RetryPolicy? retryPolicy,
  RateLimiter? rateLimiter,
  GitHubTransportLimits limits = GitHubTransportLimits.defaults,
  List<String>? logs,
}) {
  final effectiveClock = clock ?? FakeClock(DateTime.utc(2026, 11, 30, 12));
  return GitHubTransport(
    owner: 'testowner',
    repo: 'testrepo',
    sessionProvider: () async => testSession(effectiveClock.now),
    client: client,
    apiBase: Uri.parse('https://api.example.test/'),
    clock: () => effectiveClock.now,
    retryPolicy:
        retryPolicy ?? RetryPolicy(maxRetries: 0, sleep: effectiveClock.sleep),
    rateLimiter:
        rateLimiter ??
        RateLimiter(
          clock: () => effectiveClock.now,
          sleep: effectiveClock.sleep,
        ),
    timeout: const Duration(seconds: 5),
    limits: limits,
    logger: logs?.add,
  );
}

Map<String, Object?> jsonBody(http.Request request) =>
    jsonDecode(request.body) as Map<String, Object?>;

Map<String, Object?> refBody(String sha) => <String, Object?>{
  'ref': 'refs/heads/main',
  'object': <String, Object?>{'sha': sha, 'type': 'commit'},
};

Map<String, Object?> objectRefBody(String sha) => <String, Object?>{'sha': sha};

Map<String, Object?> contentsBody(
  Uint8List bytes, {
  String sha = 'cccccccccccccccccccccccccccccccccccccccc',
}) => <String, Object?>{
  'type': 'file',
  'encoding': 'base64',
  'size': bytes.length,
  'sha': sha,
  'content': base64.encode(bytes),
};

Map<String, Object?> blobBody(
  Uint8List bytes, {
  String sha = 'dddddddddddddddddddddddddddddddddddddddd',
}) => <String, Object?>{
  'sha': sha,
  'encoding': 'base64',
  'content': base64.encode(bytes),
};

Map<String, Object?> treeBody(
  String sha, {
  bool truncated = false,
  List<Object?>? entries,
}) => <String, Object?>{
  'sha': sha,
  'truncated': truncated,
  'tree': entries ?? <Object?>[],
};

Map<String, Object?> treeEntryBody(
  String path,
  String sha, {
  String mode = '100644',
  String type = 'blob',
  int size = 0,
}) => <String, Object?>{
  'path': path,
  'mode': mode,
  'type': type,
  'sha': sha,
  'size': size,
};

Map<String, Object?> commitBody(String sha, String treeSha, String parentSha) =>
    <String, Object?>{
      'sha': sha,
      'tree': <String, Object?>{'sha': treeSha},
      'parents': <Object?>[
        <String, Object?>{'sha': parentSha},
      ],
      'message': 'lifeos backup fixture',
    };
