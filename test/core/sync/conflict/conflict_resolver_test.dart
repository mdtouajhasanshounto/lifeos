import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/conflict/conflict_copy.dart';
import 'package:lifeos/core/sync/conflict/conflict_resolver.dart';
import 'package:lifeos/core/sync/conflict/merge_rules.dart';
import 'package:lifeos/core/sync/sync_status.dart';

import '_conflict_fixtures.dart';

ConflictCandidate concurrentCandidate({
  required Map<String, Object?> localData,
  required Map<String, Object?> remoteData,
  Map<String, Object?> baseData = const <String, Object?>{},
  ConflictPolicy policy = permissivePolicy,
  bool hasBaseSnapshot = false,
  bool localDeleted = false,
  bool remoteDeleted = false,
  String localHash = 'h-local',
  String remoteHash = 'h-remote',
  String? baseHash = 'h-base',
  List<MediaSlot> localMedia = const <MediaSlot>[],
  List<MediaSlot> remoteMedia = const <MediaSlot>[],
  int remoteSchema = 1,
  DateTime? now,
}) {
  final baseHashes = hashesFor(baseData);
  return candidate(
    local: party(
      snapshot: revision(
        hash: localHash,
        baseHash: baseHash,
        baseFieldHashes: baseHashes,
        versionVector: const <String, int>{'A': 2},
        deleted: localDeleted,
      ),
      data: localData,
      media: localMedia,
    ),
    remote: party(
      snapshot: revision(
        hash: remoteHash,
        baseHash: baseHash,
        baseFieldHashes: baseHashes,
        versionVector: const <String, int>{'B': 2},
        deviceTag: 'B',
        deleted: remoteDeleted,
        schemaVersion: remoteSchema,
      ),
      data: remoteData,
      media: remoteMedia,
    ),
    policy: policy,
    hasBaseSnapshot: hasBaseSnapshot,
    baseData: baseData,
    now: now ?? fixtureNow,
  );
}

NeedsUserResolution expectNeedsUser(ConflictResolution resolution) {
  expect(resolution, isA<NeedsUserResolution>(), reason: resolution.wire);
  return resolution as NeedsUserResolution;
}

void main() {
  group('field-level 3-way outcomes', () {
    test('CF-01 non-overlapping fields merge without a conflict', () {
      final resolution = ConflictResolver().resolve(
        concurrentCandidate(
          baseData: const <String, Object?>{'title': 'old', 'rating': 4},
          localData: const <String, Object?>{'title': 'new', 'rating': 4},
          remoteData: const <String, Object?>{'title': 'old', 'rating': 5},
        ),
      );
      expect(resolution, isA<MergedResolution>());
      final merged = resolution as MergedResolution;
      expect(merged.data['title'], 'new');
      expect(merged.data['rating'], 5);
      expect(merged.changedFields, <String>['rating', 'title']);
    });

    test('CF-02 same scalar changed differently preserves both', () {
      final resolution = ConflictResolver().resolve(
        concurrentCandidate(
          baseData: const <String, Object?>{'title': 'old'},
          localData: const <String, Object?>{'title': 'mine'},
          remoteData: const <String, Object?>{'title': 'theirs'},
          hasBaseSnapshot: true,
        ),
      );
      final needsUser = expectNeedsUser(resolution);
      expect(needsUser.copyId, isNotNull);
      expect(needsUser.item.reason, ConflictCopyReason.sameField);
      expect(needsUser.item.changedFields, contains('title'));
    });

    test('CF-03 concurrent tag additions union', () {
      final resolution = ConflictResolver().resolve(
        concurrentCandidate(
          baseData: const <String, Object?>{
            'tags': <String>['a'],
          },
          localData: const <String, Object?>{
            'tags': <String>['a', 'x'],
          },
          remoteData: const <String, Object?>{
            'tags': <String>['a', 'y'],
          },
        ),
      );
      final merged = resolution as MergedResolution;
      expect(merged.data['tags'], <String>['a', 'x', 'y']);
    });

    test('CF-04 tag removal survives with an event', () {
      final resolution = ConflictResolver().resolve(
        concurrentCandidate(
          baseData: const <String, Object?>{
            'tags': <String>['a', 'b'],
          },
          localData: const <String, Object?>{
            'tags': <String>['b'],
          },
          remoteData: const <String, Object?>{
            'tags': <String>['a', 'b'],
          },
        ),
      );
      final merged = resolution as MergedResolution;
      expect(merged.data['tags'], <String>['b']);
      expect(merged.removals.map((event) => event.value), contains('a'));
    });

    test('free text is manualOnly even when one side is unchanged', () {
      final resolution = ConflictResolver().resolve(
        concurrentCandidate(
          baseData: const <String, Object?>{'content': 'old'},
          localData: const <String, Object?>{'content': 'new'},
          remoteData: const <String, Object?>{'content': 'old'},
        ),
      );
      final needsUser = expectNeedsUser(resolution);
      expect(needsUser.item.reason, ConflictCopyReason.manualOnly);
    });
  });

  group('causal resolver paths', () {
    test('CF-05 delete vs edit keeps a copy and the original tombstone', () {
      final resolver = ConflictResolver();
      final resolution = resolver.resolve(
        concurrentCandidate(
          localData: const <String, Object?>{'title': 'edited'},
          remoteData: const <String, Object?>{'title': 'previous'},
          localDeleted: false,
          remoteDeleted: true,
        ),
      );
      final needsUser = expectNeedsUser(resolution);
      expect(needsUser.item.reason, ConflictCopyReason.deletedElsewhere);
      final copies = resolver.copyBook.copiesFor(
        'notes',
        'rec-1',
        ConflictCopyReason.deletedElsewhere,
      );
      expect(copies, hasLength(1));
      expect(
        (copies.single.preservedData['local'] as Map<String, Object?>)['data'],
        containsPair('title', 'edited'),
      );
    });

    test('CF-07 same rev with different hash is a conflict', () {
      final resolution = ConflictResolver().resolve(
        fieldCandidate(
          field: 'title',
          baseValue: 'old',
          localValue: 'A',
          remoteValue: 'B',
          kind: MergePolicyKind.threeWayScalar,
        ),
      );
      expectNeedsUser(resolution);
    });

    test('CF-08 missing sidecar base is conservative', () {
      final resolution = ConflictResolver().resolve(
        concurrentCandidate(
          baseData: const <String, Object?>{'title': 'old'},
          localData: const <String, Object?>{'title': 'mine'},
          remoteData: const <String, Object?>{'title': 'theirs'},
          baseHash: null,
        ),
      );
      final needsUser = expectNeedsUser(resolution);
      expect(needsUser.item.reason, ConflictCopyReason.missingBase);
      expect(needsUser.reasonCode, SyncErrorCodes.metadataMissing);
    });

    test('CF-09 and CF-10 select the correct fast-forward', () {
      final download = ConflictResolver().resolve(
        candidate(
          local: party(
            snapshot: revision(hash: 'h-base'),
            data: const <String, Object?>{'title': 'old'},
          ),
          remote: party(
            snapshot: revision(
              hash: 'h-remote',
              versionVector: const <String, int>{'A': 1, 'B': 1},
              deviceTag: 'B',
            ),
            data: const <String, Object?>{'title': 'new'},
          ),
        ),
      );
      expect(download, isA<FastForwardRemoteResolution>());

      final upload = ConflictResolver().resolve(
        candidate(
          local: party(
            snapshot: revision(hash: 'h-local'),
            data: const <String, Object?>{'title': 'new'},
          ),
          remote: party(
            snapshot: revision(hash: 'h-base', deviceTag: 'B'),
            data: const <String, Object?>{'title': 'old'},
          ),
        ),
      );
      expect(upload, isA<FastForwardLocalResolution>());
    });

    test('CF-11 media slot divergence keeps both blobs in the copy', () {
      final resolver = ConflictResolver();
      final resolution = resolver.resolve(
        concurrentCandidate(
          localData: const <String, Object?>{'title': 'same'},
          remoteData: const <String, Object?>{'title': 'same'},
          localMedia: const <MediaSlot>[
            MediaSlot(slot: 'cover', sha256: 'sha-local'),
          ],
          remoteMedia: const <MediaSlot>[
            MediaSlot(slot: 'cover', sha256: 'sha-remote'),
          ],
        ),
      );
      final needsUser = expectNeedsUser(resolution);
      expect(needsUser.item.reason, ConflictCopyReason.mediaDiverged);
      final copy = resolver.copyBook
          .copiesFor('notes', 'rec-1', ConflictCopyReason.mediaDiverged)
          .single;
      final localMedia = copy.preservedData['local'] as Map<String, Object?>;
      final remoteMedia = copy.preservedData['remote'] as Map<String, Object?>;
      expect(
        (localMedia['media'] as List).first,
        containsPair('sha256', 'sha-local'),
      );
      expect(
        (remoteMedia['media'] as List).first,
        containsPair('sha256', 'sha-remote'),
      );
    });

    test('CF-12 stale or revoked devices cannot upload', () {
      final resolution = ConflictResolver().resolve(
        candidate(
          local: party(
            snapshot: revision(hash: 'h-local'),
            data: const <String, Object?>{'title': 'local'},
          ),
          remote: party(
            snapshot: revision(
              hash: 'h-base',
              deviceTag: 'B',
              deviceState: 'revoked',
            ),
            data: const <String, Object?>{'title': 'old'},
          ),
        ),
      );
      final needsUser = expectNeedsUser(resolution);
      expect(needsUser.reasonCode, SyncErrorCodes.staleRecord);
    });

    test('CF-13 fourth conflict forces detach instead of another copy', () {
      final resolver = ConflictResolver();
      for (var i = 0; i < 3; i++) {
        final result = resolver.resolve(
          concurrentCandidate(
            baseData: const <String, Object?>{'title': 'old'},
            localData: <String, Object?>{'title': 'mine-$i'},
            remoteData: <String, Object?>{'title': 'theirs-$i'},
            localHash: 'local-$i',
            remoteHash: 'remote-$i',
            hasBaseSnapshot: true,
          ),
        );
        expect(result, isA<NeedsUserResolution>());
      }
      final fourth = resolver.resolve(
        concurrentCandidate(
          baseData: const <String, Object?>{'title': 'old'},
          localData: const <String, Object?>{'title': 'mine-3'},
          remoteData: const <String, Object?>{'title': 'theirs-3'},
          localHash: 'local-3',
          remoteHash: 'remote-3',
          hasBaseSnapshot: true,
        ),
      );
      expect(fourth, isA<MergePendingDetachResolution>());
      final pending = fourth as MergePendingDetachResolution;
      expect(pending.item.requiresDetach, isTrue);
      expect(pending.item.state, 'merge_pending');
    });

    test('CF-14 newer schema and read-only modules block writes', () {
      final newer = ConflictResolver().resolve(
        concurrentCandidate(
          localData: const <String, Object?>{'title': 'mine'},
          remoteData: const <String, Object?>{'title': 'theirs'},
          remoteSchema: 99,
        ),
      );
      expect(newer, isA<BlockedReadOnlyResolution>());
      expect(
        (newer as BlockedReadOnlyResolution).code,
        SyncErrorCodes.unsupportedSchema,
      );

      final readOnly = ConflictResolver().resolve(
        concurrentCandidate(
          localData: const <String, Object?>{'title': 'mine'},
          remoteData: const <String, Object?>{'title': 'theirs'},
          policy: const ConflictPolicy(
            fieldPolicies: <String, MergePolicyKind>{
              'title': MergePolicyKind.threeWayScalar,
            },
            readOnlyModules: <String>{'notes'},
          ),
        ),
      );
      expect(
        (readOnly as BlockedReadOnlyResolution).code,
        SyncErrorCodes.readOnly,
      );
    });
  });

  group('session-derived fields and unsafe policies', () {
    test('MR-09 resolver ignores conflicting scalar minutes', () {
      final resolution = ConflictResolver().resolve(
        concurrentCandidate(
          baseData: const <String, Object?>{
            'sessions': <Object?>[],
            'actualMinutes': 30,
          },
          localData: <String, Object?>{
            'sessions': <Object?>[session('s1', 30).toMap()],
            'actualMinutes': 99,
          },
          remoteData: <String, Object?>{
            'sessions': <Object?>[
              session('s1', 30).toMap(),
              session('s2', 10).toMap(),
            ],
            'actualMinutes': 30,
          },
          policy: const ConflictPolicy(
            fieldPolicies: <String, MergePolicyKind>{
              'sessions': MergePolicyKind.sessionUnion,
              'actualMinutes': MergePolicyKind.threeWayScalar,
            },
          ),
        ),
      );
      final merged = resolution as MergedResolution;
      expect(merged.data['actualMinutes'], 40);
      expect(merged.derived['actualMinutes'], 40);
    });

    test('replaceWhole is rejected without an explicit audited override', () {
      final resolution = ConflictResolver().resolve(
        concurrentCandidate(
          baseData: const <String, Object?>{'snapshot': 'old'},
          localData: const <String, Object?>{'snapshot': 'mine'},
          remoteData: const <String, Object?>{'snapshot': 'theirs'},
          policy: const ConflictPolicy(
            fieldPolicies: <String, MergePolicyKind>{
              'snapshot': MergePolicyKind.replaceWhole,
            },
          ),
          hasBaseSnapshot: true,
        ),
      );
      expectNeedsUser(resolution);
    });

    test('no-data-loss property: every conflict copy holds both payloads', () {
      final resolver = ConflictResolver();
      const secrets = <String>['alpha', 'beta', 'gamma'];
      for (var i = 0; i < secrets.length; i++) {
        final result = resolver.resolve(
          concurrentCandidate(
            baseData: const <String, Object?>{'title': 'old'},
            localData: <String, Object?>{'title': 'L-${secrets[i]}'},
            remoteData: <String, Object?>{'title': 'R-${secrets[i]}'},
            localHash: 'L-$i',
            remoteHash: 'R-$i',
            hasBaseSnapshot: true,
          ),
        );
        final needsUser = expectNeedsUser(result);
        expect(needsUser.copyId, isNotNull);
        final copies = resolver.copyBook.copiesFor(
          'notes',
          'rec-1',
          ConflictCopyReason.sameField,
        );
        final joined = copies
            .map((copy) => copy.preservedData.toString())
            .join('\n');
        expect(joined, contains('L-${secrets[i]}'));
        expect(joined, contains('R-${secrets[i]}'));
      }
    });
  });

  group('Conflict Center data hygiene', () {
    test('typed item exposes hashes and field names but no payload', () {
      final result = ConflictResolver().resolve(
        concurrentCandidate(
          baseData: const <String, Object?>{'title': 'old'},
          localData: const <String, Object?>{'title': 'very-secret-local'},
          remoteData: const <String, Object?>{'title': 'very-secret-remote'},
          hasBaseSnapshot: true,
        ),
      );
      final item = expectNeedsUser(result).item;
      final flat = item.toSafeMap().toString();
      expect(flat, isNot(contains('very-secret')));
      expect(item.toSafeMap()['reason'], ConflictCopyReason.sameField);
      expect(item.safeHeadline, contains('notes'));
    });
  });
}
