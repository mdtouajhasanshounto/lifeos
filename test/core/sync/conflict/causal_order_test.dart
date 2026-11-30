import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/conflict/causal_order.dart';

import '_conflict_fixtures.dart';

void main() {
  group('formal vector dominance', () {
    test('strict dominance requires every component and one greater', () {
      final a = <String, int>{'A': 2, 'B': 1};
      final b = <String, int>{'A': 2};
      expect(VectorClock.dominates(a, b), isTrue);
      expect(VectorClock.dominates(b, a), isFalse);
      expect(VectorClock.equal(a, b), isFalse);
      expect(VectorClock.dominates(a, a), isFalse);
      expect(VectorClock.dominates(<String, int>{'A': 2, 'B': 0}, b), isFalse);
    });
  });

  group('causal classification matrix', () {
    test('converged hash is a no-op even without a base', () {
      final verdict = CausalOrder.evaluate(
        local: revision(hash: 'same', baseHash: null),
        remote: revision(hash: 'same', baseHash: null, deviceTag: 'B'),
      );
      expect(verdict.kind, CausalClass.converged);
      expect(verdict.isConverged, isTrue);
    });

    test('both tombstones converge to delete', () {
      final verdict = CausalOrder.evaluate(
        local: revision(hash: 'h1', deleted: true),
        remote: revision(hash: 'h1', deleted: true, deviceTag: 'B'),
      );
      expect(verdict.kind, CausalClass.convergedDelete);
    });

    test('delete vs edit preserves the edited side (CF-05)', () {
      final verdict = CausalOrder.evaluate(
        local: revision(hash: 'h-edit', deleted: false),
        remote: revision(hash: 'h-del', deleted: true, deviceTag: 'B'),
      );
      expect(verdict.kind, CausalClass.deleteVsEdit);
      expect(verdict.editedSide, EditedSide.local);
    });

    test('same rev different hash is concurrent (CF-07)', () {
      final verdict = CausalOrder.evaluate(
        local: revision(
          hash: 'h-left',
          versionVector: const <String, int>{'A': 5},
        ),
        remote: revision(
          hash: 'h-right',
          versionVector: const <String, int>{'B': 5},
          deviceTag: 'B',
        ),
      );
      expect(verdict.kind, CausalClass.concurrent);
      expect(verdict.reason, 'divergent_vectors');
    });

    test('equal vectors with different content are concurrent', () {
      final verdict = CausalOrder.evaluate(
        local: revision(
          hash: 'h-left',
          versionVector: const <String, int>{'A': 3},
        ),
        remote: revision(
          hash: 'h-right',
          versionVector: const <String, int>{'A': 3},
          deviceTag: 'B',
        ),
      );
      expect(verdict.kind, CausalClass.concurrent);
      expect(verdict.reason, 'same_causal_point_different_content');
    });

    test('old device behind with no local change fast-forwards (CF-09)', () {
      final verdict = CausalOrder.evaluate(
        local: revision(hash: 'h-base'),
        remote: revision(
          hash: 'h-remote',
          versionVector: const <String, int>{'A': 1, 'B': 1},
          deviceTag: 'B',
        ),
      );
      expect(verdict.kind, CausalClass.remoteAhead);
      expect(verdict.isFastForward, isTrue);
    });

    test('old device behind with local change uploads (CF-10)', () {
      final verdict = CausalOrder.evaluate(
        local: revision(hash: 'h-local'),
        remote: revision(hash: 'h-base'),
      );
      expect(verdict.kind, CausalClass.localAhead);
    });

    test('dominance with unchanged other side is sequential (CV-01)', () {
      final verdict = CausalOrder.evaluate(
        local: revision(
          hash: 'h-local',
          versionVector: const <String, int>{'A': 2, 'B': 1},
        ),
        remote: revision(
          hash: 'h-base',
          versionVector: const <String, int>{'A': 2},
          deviceTag: 'B',
        ),
      );
      expect(verdict.kind, CausalClass.localAhead);
      expect(verdict.reason, 'remote_unchanged_from_base');
    });

    test('dominance over a changed peer stays concurrent', () {
      final verdict = CausalOrder.evaluate(
        local: revision(
          hash: 'h-local',
          versionVector: const <String, int>{'A': 2, 'B': 1},
        ),
        remote: revision(
          hash: 'h-peer-change',
          versionVector: const <String, int>{'A': 2},
          deviceTag: 'B',
        ),
      );
      expect(verdict.kind, CausalClass.concurrent);
      expect(verdict.reason, 'local_ahead_with_unseen_remote_change');
    });

    test('linear parent chain decides without vector dominance', () {
      final verdict = CausalOrder.evaluate(
        local: revision(hash: 'h-local', parentHash: 'h-remote'),
        remote: revision(hash: 'h-remote', deviceTag: 'B'),
      );
      expect(verdict.kind, CausalClass.localAhead);
      expect(verdict.reason, 'linear_parent_chain_local');
    });

    test('missing common base is unknown (CV-05, CF-08)', () {
      final verdict = CausalOrder.evaluate(
        local: revision(hash: 'h-local', baseHash: null),
        remote: revision(hash: 'h-remote', baseHash: null, deviceTag: 'B'),
      );
      expect(verdict.kind, CausalClass.unknownBase);
      expect(verdict.requiresUser, isTrue);
    });

    test('mismatched base hashes are treated as unknown', () {
      final verdict = CausalOrder.evaluate(
        local: revision(hash: 'h-local', baseHash: 'base-A'),
        remote: revision(hash: 'h-remote', baseHash: 'base-B', deviceTag: 'B'),
      );
      expect(verdict.kind, CausalClass.unknownBase);
    });

    test('wall clock and timestamps never affect ordering (CV-03, CV-04)', () {
      final normal = CausalOrder.evaluate(
        local: revision(hash: 'h-local'),
        remote: revision(hash: 'h-remote', deviceTag: 'B'),
      );
      final skewed = CausalOrder.evaluate(
        local: revision(hash: 'h-local', rev: 99),
        remote: revision(hash: 'h-remote', rev: 1, deviceTag: 'B'),
      );
      expect(normal.kind, CausalClass.concurrent);
      expect(skewed.kind, CausalClass.concurrent);
      expect(normal.reason, skewed.reason);
    });

    test('stale device cannot move a record forward (CF-12)', () {
      final verdict = CausalOrder.evaluate(
        local: revision(hash: 'h-local'),
        remote: revision(
          hash: 'h-base',
          deviceTag: 'B',
          deviceState: 'revoked',
        ),
      );
      expect(verdict.kind, CausalClass.staleDeviceBlocked);
    });

    test('newer schema blocks this build (CF-14)', () {
      final verdict = CausalOrder.evaluate(
        local: revision(hash: 'h-local'),
        remote: revision(hash: 'h-base', deviceTag: 'B', schemaVersion: 99),
      );
      expect(verdict.kind, CausalClass.schemaBlocked);
    });
  });
}
