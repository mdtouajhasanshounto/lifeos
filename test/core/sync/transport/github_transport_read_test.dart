import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart' as http_testing;
import 'package:lifeos/core/sync/transport/remote_transport.dart';

import '_transport_helpers.dart';

String? _header(http.Request request, String name) {
  final lower = name.toLowerCase();
  for (final entry in request.headers.entries) {
    if (entry.key.toLowerCase() == lower) return entry.value;
  }
  return null;
}

void main() {
  group('GitHubTransport reads (mock server only)', () {
    test('readRef uses a non-secret, bounded GET request', () async {
      final parent = shaOf('1');
      final requests = <http.Request>[];
      final transport = buildTransport(
        client: http_testing.MockClient((request) async {
          requests.add(request);
          return http.Response(jsonEncode(refBody(parent)), 200);
        }),
      );
      addTearDown(transport.dispose);

      final ref = await transport.readRef();

      expect(ref.sha, parent);
      expect(ref.objectType, 'commit');
      expect(requests.single.method, 'GET');
      expect(
        requests.single.url.path,
        '/repos/testowner/testrepo/git/ref/heads/main',
      );
      expect(_header(requests.single, 'authorization'), 'Bearer $testToken');
      expect(_header(requests.single, 'accept'), 'application/vnd.github+json');
      expect(_header(requests.single, 'x-github-api-version'), '2022-11-28');
      expect(ref.toString(), isNot(contains(testToken)));
      expect(transport.requestBudget()['requests'], 1);
    });

    test('manifest 200 decodes bytes and returns ETag', () async {
      final bytes = Uint8List.fromList(utf8.encode('{"generation":7}'));
      final captured = <http.Request>[];
      final transport = buildTransport(
        client: http_testing.MockClient((request) async {
          captured.add(request);
          return http.Response(
            jsonEncode(contentsBody(bytes)),
            200,
            headers: <String, String>{'etag': '"v7"'},
          );
        }),
      );
      addTearDown(transport.dispose);

      final manifest = await transport.readManifest(ifNoneMatch: '"v6"');

      expect(manifest.notModified, isFalse);
      expect(manifest.bytes, bytes);
      expect(manifest.etag, '"v7"');
      expect(_header(captured.single, 'if-none-match'), '"v6"');
      expect(captured.single.url.queryParameters['ref'], 'main');
      expect(manifest.toString(), isNot(contains('generation')));
    });

    test('manifest 304 returns no body and preserves ETag', () async {
      final captured = <http.Request>[];
      final transport = buildTransport(
        client: http_testing.MockClient((request) async {
          captured.add(request);
          return http.Response(
            'not-json-must-not-be-parsed',
            304,
            headers: <String, String>{'etag': '"v7"'},
          );
        }),
      );
      addTearDown(transport.dispose);

      final manifest = await transport.readManifest(ifNoneMatch: '"v7"');

      expect(manifest.notModified, isTrue);
      expect(manifest.bytes, isNull);
      expect(manifest.etag, '"v7"');
      expect(_header(captured.single, 'if-none-match'), '"v7"');
      expect(transport.requestBudget()['conditional304'], 1);
    });

    test(
      'blob, commit and recursive tree reads map to remote snapshots',
      () async {
        final parent = shaOf('1');
        final tree = shaOf('2');
        final commit = shaOf('3');
        final blob = shaOf('4');
        final blobBytes = Uint8List.fromList(<int>[0, 1, 2, 255]);
        final transport = buildTransport(
          client: http_testing.MockClient((request) async {
            final path = request.url.path;
            if (path.endsWith('/git/blobs/$blob')) {
              return http.Response(
                jsonEncode(blobBody(blobBytes, sha: blob)),
                200,
              );
            }
            if (path.endsWith('/git/commits/$commit')) {
              return http.Response(
                jsonEncode(commitBody(commit, tree, parent)),
                200,
              );
            }
            if (path.endsWith('/git/trees/$tree')) {
              expect(request.url.queryParameters['recursive'], '1');
              return http.Response(
                jsonEncode(
                  treeBody(
                    tree,
                    entries: <Object?>[
                      treeEntryBody('lifeos/manifest.json', blob, size: 42),
                    ],
                  ),
                ),
                200,
              );
            }
            fail('unexpected fixture path: $path');
          }),
        );
        addTearDown(transport.dispose);

        final blobSnapshot = await transport.readBlob(blob);
        final commitSnapshot = await transport.readCommit(commit);
        final treeSnapshot = await transport.readTree(tree);

        expect(blobSnapshot.bytes, blobBytes);
        expect(blobSnapshot.sha, blob);
        expect(commitSnapshot.treeSha, tree);
        expect(commitSnapshot.parentShas, <String>[parent]);
        expect(treeSnapshot.entries.single.sha, blob);
        expect(treeSnapshot.entries.single.size, 42);
        expect(treeSnapshot.toString(), isNot(contains('lifeos/')));
        expect(transport.requestBudget()['requests'], 3);
      },
    );

    test('invalid sha fails before any network call', () async {
      var calls = 0;
      final transport = buildTransport(
        client: http_testing.MockClient((request) async {
          calls++;
          return http.Response('{}', 200);
        }),
      );
      addTearDown(transport.dispose);

      expect(
        () => transport.readBlob('../not-a-sha'),
        throwsA(isA<TransportInvalidRequestException>()),
      );
      expect(calls, 0);
    });
  });
}
