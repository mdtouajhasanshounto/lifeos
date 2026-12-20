/// Phase 9 — backend implementation of the NEBULA UI contract.
///
/// The coordinator only emits typed, secret-free [SyncUiState] values. It
/// checks the feature flag and encryption gate before any auth/transport work,
/// and forwards progress from [SyncWriteEngine] as coarse UI stages.
library;

import 'dart:async';

import 'auth/auth_session.dart';
import 'auth/github_auth_provider.dart';
import 'sync_diagnostics.dart';
import 'sync_engine.dart';
import 'sync_models.dart';
import 'sync_repository.dart';
import 'sync_status.dart';
import 'ui/sync_ui_contract.dart';

/// Journaled adapter that turns verified upload results into sidecar state.
///
/// It never writes a user box. Every transition is guarded by the Phase 3
/// state graph and the metadata revision observed when the upload began.
class SyncRepositoryMetadataPort implements UploadMetadataPort {
  SyncRepositoryMetadataPort({
    SyncRepository? repository,
    DateTime Function()? clock,
  }) : _repo = repository ?? SyncRepository.instance,
       _clock = clock ?? DateTime.now;

  final SyncRepository _repo;
  final DateTime Function() _clock;

  @override
  RecordMeta? getMeta(String box, String canonicalId) =>
      _repo.getMeta(box, canonicalId);

  @override
  List<RecordMeta> listMeta(String box) {
    // Repository একবারে ৫০০টা দেয়; বড় box-এ বাকিগুলো না আনলে সেগুলো
    // "meta নেই" মনে হয়ে আবার create হিসেবে উঠত। Cursor ধরে সব আনা হয়।
    final out = <RecordMeta>[];
    String? cursor;
    while (true) {
      final page = _repo.listMeta(box, cursor: cursor);
      out.addAll(page);
      if (page.length < 500) return out;
      final next = SyncRepository.metaKey(box, page.last.canonicalId);
      if (next == cursor) return out;
      cursor = next;
    }
  }

  @override
  Future<void> markUploading(Iterable<UploadRecordRef> refs) async {
    for (final ref in refs) {
      if (_repo.getMeta(ref.box, ref.id) == null) {
        // প্রথম sync: এই record-এর sidecar metadata এখনো তৈরি হয়নি।
        // Uploading অবস্থাতেই বানিয়ে নেওয়া হয় — ব্যর্থ হলে markFailed
        // dirty করে রাখবে, সফল হলে markSynced synced করবে।
        await _repo.saveMeta(
          RecordMeta(
            canonicalId: ref.id,
            box: ref.box,
            module: ref.module ?? SyncModules.moduleForBox(ref.box),
            localKey: ref.localKeyTag == null
                ? ref.id
                : SyncLocalKey.decode(ref.localKeyTag!),
            rev: ref.rev,
            observedAt: SyncTime.iso(_clock()),
            contentHash: ref.hash,
            syncStatus: SyncState.uploading,
          ),
        );
        continue;
      }
      var current = _require(ref);
      if (current.syncStatus == SyncState.uploading) continue;
      if (current.syncStatus == SyncState.synced &&
          current.lastSyncedHash == ref.hash &&
          current.lastSyncedRev == ref.rev) {
        continue;
      }
      if (current.syncStatus != SyncState.dirty &&
          canTransitionSyncState(current.syncStatus, SyncState.dirty)) {
        await _repo.updateSyncState(
          ref.box,
          ref.id,
          from: current.syncStatus,
          to: SyncState.dirty,
          expectedRev: current.rev,
        );
        current = _require(ref);
      }
      if (current.syncStatus == SyncState.dirty) {
        await _repo.updateSyncState(
          ref.box,
          ref.id,
          from: SyncState.dirty,
          to: SyncState.queued,
          expectedRev: current.rev,
        );
        current = _require(ref);
      }
      if (current.syncStatus == SyncState.queued) {
        await _repo.updateSyncState(
          ref.box,
          ref.id,
          from: SyncState.queued,
          to: SyncState.uploading,
          expectedRev: current.rev,
        );
        continue;
      }
      throw InvalidStateTransitionException(
        syncStateToWire(current.syncStatus),
        syncStateToWire(SyncState.uploading),
      );
    }
  }

  @override
  Future<void> markSynced(
    Iterable<UploadRecordRef> refs, {
    required DateTime at,
  }) async {
    final stamp = SyncTime.iso(at);
    for (final ref in refs) {
      var current = _require(ref);
      if (current.syncStatus == SyncState.synced &&
          current.lastSyncedHash == ref.hash &&
          current.lastSyncedRev == ref.rev) {
        continue;
      }
      if (current.rev != ref.rev) {
        throw StaleMetadataException(ref.rev, current.rev);
      }
      if (current.syncStatus != SyncState.uploading) {
        throw InvalidStateTransitionException(
          syncStateToWire(current.syncStatus),
          syncStateToWire(SyncState.synced),
        );
      }
      await _repo.updateMeta(
        ref.box,
        ref.id,
        (meta) => meta.copyWith(
          lastSyncedRev: ref.rev,
          lastSyncedHash: ref.hash,
          lastSyncedAt: stamp,
          observedAt: stamp,
        ),
        expectedRev: ref.rev,
      );
      await _repo.updateSyncState(
        ref.box,
        ref.id,
        from: SyncState.uploading,
        to: SyncState.synced,
        expectedRev: ref.rev,
      );
      current = _require(ref);
      if (current.syncStatus != SyncState.synced ||
          current.lastSyncedHash != ref.hash ||
          current.lastSyncedRev != ref.rev) {
        throw const SyncException(
          SyncErrorCodes.partialWrite,
          'Synced marker did not verify after write.',
        );
      }
    }
  }

  @override
  Future<void> markFailed(Iterable<UploadRecordRef> refs, String code) async {
    final stamp = SyncTime.iso(_clock());
    for (final ref in refs) {
      RecordMeta current;
      try {
        current = _require(ref);
      } on SyncException {
        continue;
      }
      if (current.syncStatus == SyncState.synced) continue;
      if (current.syncStatus != SyncState.uploading) continue;
      final target =
          canTransitionSyncState(SyncState.uploading, SyncState.dirty)
          ? SyncState.dirty
          : SyncState.error;
      await _repo.updateSyncState(
        ref.box,
        ref.id,
        from: SyncState.uploading,
        to: target,
        expectedRev: current.rev,
      );
      await _repo.updateMeta(
        ref.box,
        ref.id,
        (meta) => meta.copyWith(lastError: code, observedAt: stamp),
        expectedRev: current.rev,
      );
    }
  }

  RecordMeta _require(UploadRecordRef ref) {
    final meta = _repo.getMeta(ref.box, ref.id);
    if (meta == null) {
      throw const SyncException(
        SyncErrorCodes.metadataMissing,
        'No metadata for an upload target.',
      );
    }
    return meta;
  }
}

class SyncCoordinator implements SyncUiController {
  SyncCoordinator({
    required this.engine,
    required this.auth,
    required this.enabled,
    required this.cancellation,
    this.connectMode = AuthMode.pat,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    _states.add(_state);
  }

  final SyncWriteEngine engine;
  final GitHubAuthProvider auth;
  final bool Function() enabled;
  final UploadCancelToken cancellation;
  final AuthMode connectMode;

  final DateTime Function() _clock;
  final StreamController<SyncUiState> _states =
      StreamController<SyncUiState>.broadcast();

  SyncUiState _state = const SyncUiState();
  bool _connected = false;
  bool _disposed = false;

  @override
  Stream<SyncUiState> get states => _states.stream;

  @override
  SyncUiState get current => _state;

  @override
  Future<void> connect() async {
    if (!_enabledForWork()) return;
    final key = engine.keys.current();
    if (key == null || key.masterKey.length != 32) {
      _emitBlocked(
        SyncErrorCodes.encryptionKeyInvalid,
        'Set up encryption before connecting.',
      );
      return;
    }
    _emit(const SyncUiState(phase: SyncUiPhase.connecting));
    try {
      final session = await auth.current() ?? await auth.ensureFresh();
      if (!session.hasRequiredScopes(GitHubScopes.defaultRequired)) {
        throw AuthException.scopeMissing(auth.id);
      }
      _connected = true;
      _emit(
        SyncUiState(
          phase: SyncUiPhase.idle,
          safeMessage: 'Connected. Ready to back up.',
        ),
      );
    } on SyncException catch (error) {
      _connected = false;
      SyncDiagnostics.record(stage: 'connect', code: error.code, error: error);
      _emitBlocked(error.code, 'Connection needs attention.');
    } on Object catch (error) {
      _connected = false;
      SyncDiagnostics.record(
        stage: 'connect',
        code: SyncErrorCodes.authRequired,
        error: error,
      );
      _emitBlocked(SyncErrorCodes.authRequired, 'Connection needs attention.');
    }
  }

  @override
  Future<void> startBackup() async {
    if (!current.canStart) return;
    if (!_enabledForWork()) return;
    final key = engine.keys.current();
    if (key == null || key.masterKey.length != 32) {
      _emitBlocked(
        SyncErrorCodes.encryptionKeyInvalid,
        'Set up encryption before backing up.',
      );
      return;
    }
    if (!_connected) {
      await connect();
      if (!_connected || current.phase == SyncUiPhase.blocked) return;
    }

    cancellation.reset();
    _emit(
      SyncUiState(
        phase: SyncUiPhase.preparing,
        progress: 0,
        safeMessage: 'Preparing backup',
      ),
    );
    try {
      final report = await engine.run();
      _emit(
        SyncUiState(
          phase: SyncUiPhase.synced,
          progress: 1,
          generation: report.generation > 0 ? report.generation : null,
          lastSyncAt: report.generation > 0 ? _clock().toUtc() : null,
          safeMessage: report.changesDetected == 0
              ? 'Everything is already backed up.'
              : 'Backup verified',
        ),
      );
    } on SyncCancelledException {
      _emit(
        const SyncUiState(
          phase: SyncUiPhase.idle,
          safeMessage: 'Backup cancelled.',
        ),
      );
    } on SyncException catch (error) {
      _emit(
        SyncUiState(
          phase: SyncUiPhase.error,
          safeMessage: _safeMessage(error.code),
          errorCode: error.code,
          diagnosticBn: diagnosticOf(error)?.lineBn,
        ),
      );
    } on Object catch (error) {
      final diagnostic = SyncDiagnostics.record(
        stage: 'unknown',
        code: SyncErrorCodes.unexpected,
        error: error,
      );
      _emit(
        SyncUiState(
          phase: SyncUiPhase.error,
          safeMessage: 'Backup could not complete.',
          errorCode: SyncErrorCodes.unexpected,
          diagnosticBn: diagnostic.lineBn,
        ),
      );
    }
  }

  @override
  Future<void> cancel() async {
    cancellation.cancel();
    _emit(
      const SyncUiState(
        phase: SyncUiPhase.idle,
        safeMessage: 'Cancelling backup…',
      ),
    );
  }

  /// Maps engine-level progress into the backend-agnostic UI contract.
  void reportProgress(SyncUploadProgress progress) {
    final phase = switch (progress.stage) {
      SyncUploadStage.preparing => SyncUiPhase.preparing,
      SyncUploadStage.encrypting => SyncUiPhase.encrypting,
      SyncUploadStage.uploading => SyncUiPhase.uploading,
      SyncUploadStage.verifying => SyncUiPhase.verifying,
      SyncUploadStage.done => SyncUiPhase.synced,
    };
    _emit(
      SyncUiState(
        phase: phase,
        progress: progress.fraction,
        moduleLabel: progress.module,
        safeMessage: progress.message,
      ),
    );
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _states.close();
  }

  bool _enabledForWork() {
    if (enabled()) return true;
    _emitBlocked(SyncErrorCodes.notInitialized, 'Backup & Sync is turned off.');
    return false;
  }

  void _emitBlocked(String code, String message) {
    // একই blocked অবস্থা বারবার emit নয় — retry চালু হওয়ার পর
    // connect+start দুটোই এখানে এলে duplicate state যেত।
    if (_state.phase == SyncUiPhase.blocked && _state.errorCode == code) {
      return;
    }
    _emit(
      SyncUiState(
        phase: SyncUiPhase.blocked,
        safeMessage: message,
        errorCode: code,
        diagnosticBn: SyncDiagnostics.last?.lineBn,
      ),
    );
  }

  String _safeMessage(String code) => switch (code) {
    SyncErrorCodes.transportAuth ||
    SyncErrorCodes.authRequired ||
    SyncErrorCodes.authExpired ||
    SyncErrorCodes.authScopeMissing => 'Connection needs attention.',
    SyncErrorCodes.transportRateLimited ||
    SyncErrorCodes.transportTimeout ||
    SyncErrorCodes.transportNetwork => 'Network is busy; try again shortly.',
    SyncErrorCodes.integrityFailed ||
    SyncErrorCodes.corruptRecord ||
    SyncErrorCodes.partialWrite => 'Backup could not be verified.',
    SyncErrorCodes.encryptionKeyInvalid ||
    SyncErrorCodes.wrongPassphrase ||
    SyncErrorCodes.kdfProfileMismatch => 'Encryption needs attention.',
    _ => 'Backup could not complete.',
  };

  void _emit(SyncUiState state) {
    if (_disposed) return;
    _state = state;
    _states.add(state);
  }
}
