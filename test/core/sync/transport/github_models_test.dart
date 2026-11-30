import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/transport/github_models.dart';
import 'package:lifeos/core/sync/transport/remote_transport.dart';

import '_transport_helpers.dart';

Uint8List _jsonBytes(Object? value) =>
    Uint8List.fromList(utf8.encode(jsonEncode(value)));

void main() {
  group('strict GitHub models', () {
    test('parses ref, object shas, blob, contents, tree and commit', () {
      final refSha = shaOf('1');
      final treeSha = shaOf('2');
      final commitSha = shaOf('3');
      final blobSha = shaOf('4');
      final payload = Uint8List.fromList(
        utf8.encode('fixture-encrypted-bytes'),
      );

      final ref = GithubRef.fromJson(refBody(refSha));
      expect(ref.name, 'refs/heads/main');
      expect(ref.sha, refSha);
      expect(ref.objectType, 'commit');
      expect(ref.toString(), isNot(contains('fixture')));

      expect(
        GithubObjectRef.fromJson(
          objectRefBody(blobSha),
          RemoteOperation.createBlob,
        ).sha,
        blobSha,
      );

      final blob = GithubBlob.fromJson(blobBody(payload, sha: blobSha));
      expect(blob.bytes, payload);
      expect(blob.toString(), isNot(contains('fixture-encrypted')));

      final contents = GithubContentsFile.fromJson(contentsBody(payload));
      expect(contents.bytes, payload);
      expect(contents.size, payload.length);
      expect(contents.toString(), isNot(contains('fixture-encrypted')));

      final tree = GithubTree.fromJson(
        treeBody(
          treeSha,
          entries: <Object?>[
            treeEntryBody(
              'lifeos/manifest.json',
              blobSha,
              size: payload.length,
            ),
          ],
        ),
      );
      expect(tree.truncated, isFalse);
      expect(tree.entries.single.path, 'lifeos/manifest.json');
      expect(tree.entries.single.toString(), isNot(contains('lifeos/')));

      final commit = GithubCommit.fromJson(
        commitBody(commitSha, treeSha, refSha),
      );
      expect(commit.treeSha, treeSha);
      expect(commit.parentShas, <String>[refSha]);
      expect(commit.messageLength, greaterThan(0));
      expect(commit.toString(), isNot(contains('backup fixture')));
    });

    test('base64 blob content tolerates GitHub line wrapping', () {
      final raw = base64.encode(Uint8List.fromList(utf8.encode('wrapped')));
      final wrapped = '${raw.substring(0, 8)}\n${raw.substring(8)}';
      final blob = GithubBlob.fromJson(<String, Object?>{
        'sha': shaOf('5'),
        'encoding': 'base64',
        'content': wrapped,
      });
      expect(utf8.decode(blob.bytes), 'wrapped');
    });

    test('decodeObject rejects invalid UTF-8 and non-map JSON', () {
      expect(
        () => decodeObject(
          Uint8List.fromList(<int>[0xff]),
          RemoteOperation.readRef,
        ),
        throwsA(isA<TransportMalformedResponseException>()),
      );
      expect(
        () => decodeObject(_jsonBytes(<Object?>[]), RemoteOperation.readRef),
        throwsA(isA<TransportMalformedResponseException>()),
      );
    });

    test('parsers fail closed on missing, mistyped or mismatched fields', () {
      const operation = RemoteOperation.readRef;
      expect(
        () => GithubRef.fromJson(<String, Object?>{
          'object': <String, Object?>{},
        }),
        throwsA(isA<TransportMalformedResponseException>()),
      );
      expect(
        () => GithubBlob.fromJson(<String, Object?>{
          'sha': shaOf('6'),
          'encoding': 'utf8',
          'content': 'aGVsbG8=',
        }),
        throwsA(isA<TransportMalformedResponseException>()),
      );
      expect(
        () => GithubBlob.fromJson(<String, Object?>{
          'sha': shaOf('6'),
          'encoding': 'base64',
          'content': '###not-base64###',
        }),
        throwsA(isA<TransportMalformedResponseException>()),
      );
      expect(
        () => GithubContentsFile.fromJson(<String, Object?>{
          'sha': shaOf('6'),
          'encoding': 'base64',
          'size': 99,
          'content': base64.encode(<int>[1, 2, 3]),
        }),
        throwsA(isA<TransportMalformedResponseException>()),
      );
      expect(
        () => GithubTreeEntry.fromJson(<String, Object?>{
          'path': 'x',
          'mode': '777777',
          'type': 'blob',
          'sha': shaOf('6'),
        }),
        throwsA(isA<TransportMalformedResponseException>()),
      );
      expect(
        () => GithubTree.fromJson(<String, Object?>{
          'sha': shaOf('6'),
          'truncated': 'false',
          'tree': <Object?>[],
        }),
        throwsA(isA<TransportMalformedResponseException>()),
      );
      expect(
        () => GithubCommit.fromJson(<String, Object?>{
          'sha': shaOf('6'),
          'tree': <String, Object?>{'sha': shaOf('7')},
          'parents': <Object?>[
            <String, Object?>{'sha': 42},
          ],
          'message': 'm',
        }),
        throwsA(isA<TransportMalformedResponseException>()),
      );
      expect(() => operation.wire, returnsNormally);
    });

    test('request bodies are explicit and force is always false', () {
      final tree = GithubTreeRequest(
        baseTreeSha: shaOf('2'),
        entries: <GithubTreeEntryRequest>[
          GithubTreeEntryRequest(path: 'a', mode: '100644', sha: shaOf('4')),
          GithubTreeEntryRequest(path: 'b', mode: '100644', sha: null),
        ],
      ).toJson();
      expect(tree['base_tree'], shaOf('2'));
      expect((tree['tree'] as List<Object?>).length, 2);
      expect((tree['tree'] as List<Object?>).last, isA<Map<String, Object?>>());
      expect(
        (tree['tree'] as List<Object?>).last as Map<String, Object?>,
        containsPair('sha', isNull),
      );

      final patch = GithubRefUpdateRequest(shaOf('3')).toJson();
      expect(patch['force'], isFalse);
      expect(patch['sha'], shaOf('3'));
      expect(
        GithubTreeEntryRequest(path: 'a', mode: '100644', sha: null).toString(),
        isNot(contains('a')),
      );
    });
  });
}
