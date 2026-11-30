import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart' as http_testing;
import 'package:lifeos/core/sync/sync_status.dart';
import 'package:lifeos/core/sync/transport/github_transport.dart';
import 'package:lifeos/core/sync/transport/remote_transport.dart';

import '_transport_helpers.dart';

const String _parentSha = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const String _treeSha = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
const String _commitSha = 'cccccccccccccccccccccccccccccccccccccccc';
const String _blobASha = 'dddddddddddddddddddddddddddddddddddddddd';
const String _blobBSha = 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee';

RemotePublishRequest _request({
  required List<RemoteChange> changes,
  String message = 'fixture commit',
}) => RemotePublishRequest(
  message: message,
  parentSha: _parentSha,
  baseTreeSha: _treeSha,
  changes: changes,
);

Future<http.Response> _publishFixture(
  http.Request request,
  Uint8List first,
  Uint8List second,
) async {
  final path = request.url.path;
  if (path.endsWith('/git/blobs') && request.method == 'POST') {
    final content = jsonBody(request)['content'] as String;
    final sha = content == base64.encode(first) ? _blobASha : _blobBSha;
    return http.Response(jsonEncode(objectRefBody(sha)), 201);
  }
  if (path.endsWith('/git/trees') && request.method == 'POST') {
    return http.Response(jsonEncode(objectRefBody(_treeSha)), 201);
  }
  if (path.endsWith('/git/commits') && request.method == 'POST') {
    return http.Response(jsonEncode(objectRefBody(_commitSha)), 201);
  }
  if (path.endsWith('/git/refs/heads/main') && request.method == 'PATCH') {
    return http.Response(jsonEncode(refBody(_commitSha)), 200);
  }
  return http.Response('unexpected fixture route', 404);
}

void main() {
  final first = Uint8List.fromList(utf8.encode('fixture-encrypted-one'));
  final second = Uint8List.fromList(utf8.encode('fixture-encrypted-two'));

  group('GitHubTransport publish (mock server only)', () {
    test('blobs → tree → commit → ref creates one atomic commit', () async {
      final requests = <http.Request>[];
      final transport = buildTransport(
        client: http_testing.MockClient((request) async {
          requests.add(request);
          return _publishFixture(request, first, second);
        }),
      );
      addTearDown(transport.dispose);

      final result = await transport.publish(
        _request(
          changes: <RemoteChange>[
            RemoteChange.blob(
              path: 'lifeos/data/shard-00.json.enc',
              bytes: first,
            ),
            RemoteChange.delete(path: 'lifeos/data/old.json.enc'),
            RemoteChange.blob(path: 'lifeos/manifest.json', bytes: second),
          ],
        ),
      );

      expect(requests.map((request) => request.method).toList(), <String>[
        'POST',
        'POST',
        'POST',
        'POST',
        'PATCH',
      ]);
      expect(
        requests.last.url.path,
        '/repos/testowner/testrepo/git/refs/heads/main',
      );

      final blobBodies = requests
          .where((request) => request.url.path.endsWith('/git/blobs'))
          .map(jsonBody)
          .toList();
      expect(blobBodies.first['encoding'], 'base64');
      expect(base64.decode(blobBodies.first['content'] as String), first);
      expect(base64.decode(blobBodies.last['content'] as String), second);

      final treeBodyJson = jsonBody(
        requests.firstWhere(
          (request) => request.url.path.endsWith('/git/trees'),
        ),
      );
      expect(treeBodyJson['base_tree'], _treeSha);
      final entries = treeBodyJson['tree'] as List<Object?>;
      expect(entries.length, 3);
      expect(
        entries.first as Map<String, Object?>,
        containsPair('sha', _blobASha),
      );
      expect(entries[1], containsPair('sha', isNull));
      expect(entries.last, containsPair('sha', _blobBSha));

      final commitJson = jsonBody(
        requests.firstWhere(
          (request) => request.url.path.endsWith('/git/commits'),
        ),
      );
      expect(commitJson['tree'], _treeSha);
      expect(commitJson['parents'], <Object?>[_parentSha]);
      expect(commitJson['message'], 'fixture commit');

      final patchJson = jsonBody(requests.last);
      expect(patchJson['force'], isFalse);
      expect(patchJson['sha'], _commitSha);

      expect(result.commitSha, _commitSha);
      expect(result.refSha, _commitSha);
      expect(result.blobShas, <String>[_blobASha, _blobBSha]);
      expect(result.requestCount, 5);
      expect(
        transport.requestBudget()['byOperation'],
        containsPair('create_blob', 2),
      );
    });

    test(
      'ref 422 is a non-retryable conflict and never force-updates',
      () async {
        final patches = <http.Request>[];
        final logs = <String>[];
        final transport = buildTransport(
          logs: logs,
          client: http_testing.MockClient((request) async {
            if (request.method == 'PATCH') {
              patches.add(request);
              return http.Response('not a fast forward', 422);
            }
            return _publishFixture(request, first, second);
          }),
        );
        addTearDown(transport.dispose);

        final error = await _captureTransportError(
          () => transport.publish(
            _request(
              changes: <RemoteChange>[
                RemoteChange.blob(path: 'lifeos/manifest.json', bytes: first),
              ],
            ),
          ),
        );

        expect(error.code, SyncErrorCodes.transportConflict);
        expect(patches.length, 1);
        expect(jsonBody(patches.single)['force'], isFalse);
        expect(logs.join('\n'), contains('ref_unchanged'));
        expect(logs.join('\n'), isNot(contains(testToken)));
      },
    );

    test('partial failure before PATCH leaves ref unattempted', () async {
      final requests = <http.Request>[];
      final logs = <String>[];
      final transport = buildTransport(
        logs: logs,
        client: http_testing.MockClient((request) async {
          requests.add(request);
          if (request.url.path.endsWith('/git/trees')) {
            return http.Response('server error', 503);
          }
          return _publishFixture(request, first, second);
        }),
      );
      addTearDown(transport.dispose);

      await _captureTransportError(
        () => transport.publish(
          _request(
            changes: <RemoteChange>[
              RemoteChange.blob(path: 'lifeos/manifest.json', bytes: first),
            ],
          ),
        ),
      );

      expect(
        requests.map((request) => request.url.path).toList(),
        isNot(contains('/repos/testowner/testrepo/git/refs/heads/main')),
      );
      expect(logs.join('\n'), contains('stage=tree'));
      expect(logs.join('\n'), contains('ref_unchanged'));
    });

    test('payload and path guards fail before any request', () async {
      const limits = GitHubTransportLimits(
        maxBlobBytes: 8,
        maxChangesPerCommit: 2,
        maxTreeEntries: 2,
        maxCommitBytes: 12,
        maxPathChars: 20,
        maxMessageBytes: 20,
      );
      final cases = <({String code, RemotePublishRequest request})>[
        (
          code: SyncErrorCodes.transportPayloadTooLarge,
          request: _request(
            changes: <RemoteChange>[
              RemoteChange.blob(path: 'a', bytes: first),
              RemoteChange.blob(path: 'b', bytes: second),
              RemoteChange.delete(path: 'c'),
            ],
          ),
        ),
        (
          code: SyncErrorCodes.transportPayloadTooLarge,
          request: _request(
            changes: <RemoteChange>[
              RemoteChange.blob(path: 'a', bytes: first),
              RemoteChange.blob(path: 'b', bytes: second),
            ],
          ),
        ),
        (
          code: SyncErrorCodes.transportInvalidRequest,
          request: _request(
            changes: <RemoteChange>[
              RemoteChange.blob(path: '../bad', bytes: Uint8List(2)),
            ],
          ),
        ),
        (
          code: SyncErrorCodes.transportInvalidRequest,
          request: _request(
            changes: <RemoteChange>[
              RemoteChange.blob(path: 'a', bytes: Uint8List(2)),
              RemoteChange.blob(path: 'a', bytes: Uint8List(2)),
            ],
          ),
        ),
        (
          code: SyncErrorCodes.transportPayloadTooLarge,
          request: _request(
            message: 'toolongmessage12345678',
            changes: <RemoteChange>[
              RemoteChange.blob(path: 'a', bytes: Uint8List(2)),
            ],
          ),
        ),
      ];

      for (final entry in cases) {
        var calls = 0;
        final transport = buildTransport(
          limits: limits,
          client: http_testing.MockClient((request) async {
            calls++;
            return http.Response('{}', 200);
          }),
        );
        addTearDown(transport.dispose);
        final error = await _captureTransportError(
          () => transport.publish(entry.request),
        );
        expect(error.code, entry.code);
        expect(calls, 0);
      }
    });

    test('logs and value types never expose token or fixture bytes', () async {
      final logs = <String>[];
      final transport = buildTransport(
        logs: logs,
        client: http_testing.MockClient(
          (request) => _publishFixture(request, first, second),
        ),
      );
      addTearDown(transport.dispose);

      final result = await transport.publish(
        _request(
          changes: <RemoteChange>[
            RemoteChange.blob(path: 'lifeos/manifest.json', bytes: second),
          ],
        ),
      );
      final change = RemoteChange.blob(
        path: 'lifeos/manifest.json',
        bytes: second,
      );
      final joined = logs.join('\n');

      expect(joined, isNot(contains(testToken)));
      expect(joined, isNot(contains(utf8.decode(second))));
      expect(joined, isNot(contains('lifeos/')));
      expect(result.toString(), isNot(contains(utf8.decode(second))));
      expect(change.toString(), isNot(contains(utf8.decode(second))));
      expect(change.toString(), isNot(contains('lifeos/')));
    });

    test('dispose closes only owned clients and blocks later calls', () async {
      final transport = buildTransport(
        client: http_testing.MockClient(
          (_) async => http.Response(jsonEncode(refBody(_parentSha)), 200),
        ),
      );
      await transport.readRef();
      transport.dispose();
      transport.dispose();

      expect(transport.isClosed, isTrue);
      await _captureTransportError(() async {
        await transport.readRef();
      }).then(
        (error) => expect(error.code, SyncErrorCodes.transportInvalidRequest),
      );
    });
  });
}

Future<SyncException> _captureTransportError(
  Future<void> Function() action,
) async {
  try {
    await action();
  } on SyncException catch (error) {
    return error;
  }
  fail('expected a typed SyncException');
}
