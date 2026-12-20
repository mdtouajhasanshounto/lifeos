import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/ui/sync_ui_contract.dart';

void main() {
  group('SyncUiPhase', () {
    test('wire names round-trip without enum indexes', () {
      for (final phase in SyncUiPhase.values) {
        expect(SyncUiPhase.fromWire(phase.wire), phase);
      }
      expect(SyncUiPhase.fromWire('unknown'), isNull);
      expect(SyncUiPhase.fromWire(null), isNull);
    });
  });

  group('SyncUiState', () {
    test('idle state allows connect and start but not cancel', () {
      const state = SyncUiState();
      expect(state.phase, SyncUiPhase.idle);
      expect(state.isBusy, isFalse);
      expect(state.canConnect, isTrue);
      expect(state.canStart, isTrue);
      expect(state.canCancel, isFalse);
      expect(state.clampedProgress, 0);
    });

    test('all active phases are busy and cancellable', () {
      const active = <SyncUiPhase>[
        SyncUiPhase.connecting,
        SyncUiPhase.preparing,
        SyncUiPhase.encrypting,
        SyncUiPhase.uploading,
        SyncUiPhase.verifying,
      ];
      for (final phase in active) {
        final state = SyncUiState(phase: phase, progress: 0.4);
        expect(state.isBusy, isTrue, reason: phase.wire);
        expect(state.canCancel, isTrue, reason: phase.wire);
        expect(state.canStart, isFalse, reason: phase.wire);
      }
    });

    test('terminal states are not busy', () {
      for (final phase in <SyncUiPhase>[
        SyncUiPhase.synced,
        SyncUiPhase.blocked,
        SyncUiPhase.error,
      ]) {
        expect(SyncUiState(phase: phase).isBusy, isFalse);
      }
      expect(SyncUiState(phase: SyncUiPhase.blocked).canConnect, isTrue);
      expect(SyncUiState(phase: SyncUiPhase.error).canConnect, isTrue);
      expect(SyncUiState(phase: SyncUiPhase.synced).canStart, isTrue);
      // ব্যর্থতার পর আবার চেষ্টা করা যায় — নইলে sync আটকে থাকে।
      expect(SyncUiState(phase: SyncUiPhase.error).canStart, isTrue);
      expect(SyncUiState(phase: SyncUiPhase.blocked).canStart, isTrue);
    });

    test('progress is clamped and copyWith preserves safe fields', () {
      const state = SyncUiState(
        phase: SyncUiPhase.uploading,
        progress: 9,
        moduleLabel: 'notes',
        generation: 7,
        safeMessage: 'Streaming encrypted shards',
        errorCode: null,
      );
      expect(state.clampedProgress, 1.0);
      final next = state.copyWith(
        progress: 0.25,
        errorCode: 'transport_timeout',
      );
      expect(next.phase, SyncUiPhase.uploading);
      expect(next.moduleLabel, 'notes');
      expect(next.generation, 7);
      expect(next.safeMessage, 'Streaming encrypted shards');
      expect(next.errorCode, 'transport_timeout');
      expect(next.clampedProgress, 0.25);
    });

    test('toSafeMap contains no secret-bearing keys', () {
      final state = SyncUiState(
        phase: SyncUiPhase.synced,
        lastSyncAt: DateTime.utc(2026, 11, 30, 12, 34, 56),
        safeMessage: 'Backup verified',
      );
      final map = state.toSafeMap();
      expect(map['phase'], 'synced');
      expect(map['lastSyncAt'], '2026-11-30T12:34:56.000Z');
      final serialized = map.toString().toLowerCase();
      for (final forbidden in <String>['token', 'passphrase', 'sha', 'path']) {
        expect(serialized, isNot(contains(forbidden)));
      }
    });
  });
}
