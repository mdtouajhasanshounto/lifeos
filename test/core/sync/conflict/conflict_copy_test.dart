import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/conflict/conflict_copy.dart';

import '_conflict_fixtures.dart';

void main() {
  ConflictCopyBook book() => ConflictCopyBook();

  ConflictCopyDecision record(
    ConflictCopyBook target, {
    required String hash,
    String originalId = 'rec-1',
    String reason = ConflictCopyReason.sameField,
    DateTime? now,
    Map<String, Object?> local = const <String, Object?>{'title': 'mine'},
    Map<String, Object?> remote = const <String, Object?>{'title': 'theirs'},
  }) => target.record(
    box: 'notes',
    module: 'notes',
    originalId: originalId,
    reason: reason,
    preservedLocal: local,
    preservedRemote: remote,
    now: now ?? fixtureNow,
    safeLabel: 'Note',
    localHash: hash,
    remoteHash: 'remote-$hash',
  );

  group('deterministic copies', () {
    test('same conflict retries collapse to one copy', () {
      final target = book();
      final first = record(target, hash: 'h1');
      final retry = record(target, hash: 'h1');

      expect(first.kind, ConflictCopyDecisionKind.created);
      expect(retry.kind, ConflictCopyDecisionKind.suppressedDuplicate);
      expect(retry.copy?.copyId, first.copy?.copyId);
      expect(
        target.copiesFor('notes', 'rec-1', ConflictCopyReason.sameField),
        hasLength(1),
      );
    });

    test('copy id and display name are deterministic', () {
      const factory = ConflictCopyFactory();
      Map<String, Object?> request(String hash) => <String, Object?>{
        'box': 'notes',
        'module': 'notes',
        'originalId': 'rec-1',
        'reason': ConflictCopyReason.sameField,
        'preservedLocal': <String, Object?>{'title': 'mine'},
        'preservedRemote': <String, Object?>{'title': 'theirs'},
        'now': fixtureNow.toIso8601String(),
        'priorCopiesToday': 0,
        'existingCopies': <ConflictCopy>[],
        'safeLabel': 'Note',
        'localHash': hash,
        'remoteHash': 'remote-$hash',
      };

      final a = factory.plan(
        box: 'notes',
        module: 'notes',
        originalId: 'rec-1',
        reason: ConflictCopyReason.sameField,
        preservedLocal: const <String, Object?>{'title': 'mine'},
        preservedRemote: const <String, Object?>{'title': 'theirs'},
        now: fixtureNow,
        priorCopiesToday: 0,
        existingCopies: const <ConflictCopy>[],
        safeLabel: 'Note',
        localHash: 'h1',
        remoteHash: 'remote-h1',
      );
      final b = factory.plan(
        box: 'notes',
        module: 'notes',
        originalId: 'rec-1',
        reason: ConflictCopyReason.sameField,
        preservedLocal: const <String, Object?>{'title': 'mine'},
        preservedRemote: const <String, Object?>{'title': 'theirs'},
        now: fixtureNow,
        priorCopiesToday: 0,
        existingCopies: const <ConflictCopy>[],
        safeLabel: 'Note',
        localHash: 'h1',
        remoteHash: 'remote-h1',
      );
      expect(a.copy?.copyId, b.copy?.copyId);
      expect(a.copy?.displayName, b.copy?.displayName);
      expect(request('h1')['originalId'], 'rec-1');

      final second = factory.plan(
        box: 'notes',
        module: 'notes',
        originalId: 'rec-1',
        reason: ConflictCopyReason.sameField,
        preservedLocal: const <String, Object?>{'title': 'mine'},
        preservedRemote: const <String, Object?>{'title': 'other'},
        now: fixtureNow,
        priorCopiesToday: 1,
        existingCopies: const <ConflictCopy>[],
        safeLabel: 'Note',
        localHash: 'h2',
        remoteHash: 'remote-h2',
      );
      expect(second.copy?.copyId, isNot(a.copy?.copyId));
      expect(second.copy?.displayName, contains('#2'));
    });
  });

  group('copy bound and preservation', () {
    test('four distinct conflicts in 24h require detach (CF-13)', () {
      final target = book();
      for (var i = 0; i < 3; i++) {
        expect(
          record(target, hash: 'h$i').kind,
          ConflictCopyDecisionKind.created,
        );
      }
      final fourth = record(target, hash: 'h3');
      expect(fourth.kind, ConflictCopyDecisionKind.boundedPending);
      expect(fourth.requiresDetach, isTrue);
      expect(
        target.isPending('notes', 'rec-1', ConflictCopyReason.sameField),
        isTrue,
      );
    });

    test('copies older than 24h do not consume the bound', () {
      final target = book();
      for (var i = 0; i < 3; i++) {
        record(
          target,
          hash: 'old-$i',
          now: fixtureNow.subtract(const Duration(days: 2)),
        );
      }
      final fresh = record(target, hash: 'fresh');
      expect(fresh.kind, ConflictCopyDecisionKind.created);
    });

    test(
      'both sides are preserved verbatim and no secret reaches toString',
      () {
        const secret = 'super-secret-token';
        final target = book();
        final decision = record(
          target,
          hash: 'h-secret',
          local: const <String, Object?>{'title': 'mine', 'note': secret},
          remote: const <String, Object?>{'title': 'theirs'},
        );
        final copy = decision.copy!;
        final local = copy.preservedData['local'] as Map<String, Object?>;
        final remote = copy.preservedData['remote'] as Map<String, Object?>;
        expect(local['note'], secret);
        expect(remote['title'], 'theirs');
        expect(copy.toString(), isNot(contains(secret)));
        expect(copy.toMap()['conflictOf'], 'rec-1');
        expect(copy.toMap()['id'], copy.copyId);
      },
    );

    test('different reasons get independent bounds', () {
      final target = book();
      for (var i = 0; i < 3; i++) {
        record(target, hash: 'h$i');
      }
      final other = record(
        target,
        hash: 'other',
        reason: ConflictCopyReason.deletedElsewhere,
      );
      expect(other.kind, ConflictCopyDecisionKind.created);
    });
  });
}
