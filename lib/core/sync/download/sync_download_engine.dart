/// Phase 10 — fixture-safe download engine for two-way sync.
///
/// The engine has no filesystem, Hive, Git, HTTP or UI dependency. All I/O is
/// reached through injected ports. It reads the remote manifest, verifies and
/// decrypts only changed blobs, classifies each record against local state,
/// then delegates mutation to [RecordApplier]. Reports and progress events are
/// aggregate-only and never contain payloads, tokens, passphrases or key bytes.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../integrity/integrity_validator.dart';
import '../privacy_policy.dart';
import '../security/encryption_service.dart';
import '../security/key_store.dart';
import '../serialization/canonical_json.dart';
import '../serialization/record_envelope.dart';
import '../sync_diagnostics.dart';
import '../sync_status.dart';
import '../transport/remote_transport.dart';
import 'download_models.dart';
import 'record_applier.dart';

class _NeverCancelled implements DownloadCancelToken {
  const _NeverCancelled();
  @override
  bool get isCancelled => false;
}

/// Reads and applies one remote snapshot. All collaborators are explicit
/// constructor arguments; there are no globals or ambient credentials.
class SyncDownloadEngine {
  const SyncDownloadEngine({
    required this._transport,
    required this._integrity,
    required this._encryption,
    required this._keyGate,
    required this._metadata,
    required this._applier,
  });

  final RemoteTransport _transport;
  final IntegrityValidator _integrity;
  final EncryptionService _encryption;
  final DownloadKeyGate _keyGate;
  final DownloadMetadataPort _metadata;
  final RecordApplier _applier;

  /// Recovers a journal left by an interrupted apply. Safe to call more than
  /// once; returns the number of journals handled.
  Future<int> recoverPending() => _applier.recoverPending();

  /// Downloads and applies the current remote snapshot.
  Future<SyncDownloadReport> run({
    DownloadCancelToken? cancel,
    void Function(DownloadProgress progress)? onProgress,
  }) async {
    final token = cancel ?? const _NeverCancelled();
    final started = DateTime.now();
    final beforeBudget = _safeBudget();
    var recovered = 0;
    var startedGeneration = 0;
    var manifestGeneration = 0;
    var manifestHash = '';
    var modulesScanned = 0;
    var shardsScanned = 0;
    var shardsDownloaded = 0;
    var errorCode = '';

    void emit(
      DownloadStage stage,
      int completed,
      int total, {
      String? detail,
      String? code,
    }) {
      onProgress?.call(
        DownloadProgress(
          stage: stage,
          completed: completed,
          total: total,
          detail: detail,
          errorCode: code,
        ),
      );
    }

    SyncDownloadReport failure(String code) => SyncDownloadReport(
      ok: false,
      startedGeneration: startedGeneration,
      appliedGeneration: startedGeneration,
      manifestGeneration: manifestGeneration,
      manifestHash: manifestHash,
      modulesScanned: modulesScanned,
      shardsScanned: shardsScanned,
      shardsDownloaded: shardsDownloaded,
      recordsInserted: 0,
      recordsUpdated: 0,
      recordsTombstoned: 0,
      recordsUnchanged: 0,
      recordsSkippedConflict: 0,
      recordsSkippedTombstone: 0,
      recordsSkippedDirty: 0,
      journalsRecovered: recovered,
      retries: _retryDelta(beforeBudget),
      durationMs: DateTime.now().difference(started).inMilliseconds,
      errorCode: code,
      message: 'Download failed ($code).',
    );

    try {
      recovered = await _applier.recoverPending();
      _check(token);
      final meta = await _metadata.getMeta();
      startedGeneration = meta?.lastAppliedGeneration ?? 0;
      final appliedHashes = <String, String>{
        if (meta != null) ...meta.shardHashes,
      };

      emit(DownloadStage.recovering, recovered, recovered);
      final RemoteManifestSnapshot remote;
      try {
        remote = await _transport.readManifest(
          priority: RemoteRequestPriority.metadata,
        );
      } on TransportNotFoundException {
        // প্রথম sync: repo আছে (First.md commit-ও থাকতে পারে) কিন্তু
        // backup manifest এখনো ওঠেনি। এটা ব্যর্থতা নয় — খালি remote,
        // download-এ কিছু নেই, এরপর upload-ই প্রথম manifest বসাবে।
        // Repo/token-ই ভুল হলে পরের upload ধাপে আসল error আসবে।
        emit(DownloadStage.done, 0, 0);
        return _success(
          startedGeneration: startedGeneration,
          appliedGeneration: startedGeneration,
          manifestGeneration: 0,
          manifestHash: '',
          modulesScanned: 0,
          shardsScanned: 0,
          shardsDownloaded: 0,
          apply: const DownloadApplyResult(
            entriesApplied: 0,
            inserted: 0,
            updated: 0,
            tombstoned: 0,
            unchanged: 0,
            conflicts: 0,
            tombstonesSkipped: 0,
            dirtySkipped: 0,
            rolledBack: false,
          ),
          journalsRecovered: recovered,
          retries: _retryDelta(beforeBudget),
          started: started,
        );
      }
      final manifestBytes = remote.bytes;
      if (remote.notModified || manifestBytes == null) {
        throw const SyncException(
          SyncErrorCodes.transportNotFound,
          'Remote manifest is unavailable.',
        );
      }
      _check(token);
      final manifest = _integrity.parse(manifestBytes);
      manifestGeneration = manifest.generation;
      manifestHash = manifest.integritySha256;
      if (manifestGeneration < startedGeneration) {
        throw const SyncException(
          SyncErrorCodes.staleMetadata,
          'Remote manifest generation is older than local metadata.',
        );
      }
      emit(DownloadStage.manifest, 1, 1);

      final keyMaterial = await _keyGate.require();
      final keyring = Keyring.fromMap(manifest.encryption);
      final masterKeys = <String, List<int>>{
        keyMaterial.keyId: keyMaterial.decryptor,
      };

      final names = manifest.modules.keys.toList()..sort();
      modulesScanned = names.length;
      shardsScanned = manifest.modules.values.fold<int>(
        0,
        (sum, module) => sum + module.shards.length,
      );
      var changed = 0;
      for (final name in names) {
        final module = manifest.modules[name]!;
        for (final shard in module.shards) {
          if (appliedHashes[shard.path] != shard.sha256) changed++;
        }
      }
      emit(DownloadStage.moduleIndex, 0, changed);

      final plan = <PlannedRecordChange>[];
      for (var moduleIndex = 0; moduleIndex < names.length; moduleIndex++) {
        _check(token);
        final name = names[moduleIndex];
        final module = manifest.modules[name]!;
        final changedShards = <ManifestShardRef>[
          for (final shard in module.shards)
            if (appliedHashes[shard.path] != shard.sha256) shard,
        ];
        if (changedShards.isEmpty) continue;

        final indexCipher = await _fetchVerified(
          path: module.indexPath,
          sha: module.indexSha256,
          bytes: module.indexBytes,
          detail: name,
          stage: DownloadStage.moduleIndex,
          token: token,
        );
        final indexPlain = await _decrypt(
          bytes: indexCipher,
          path: module.indexPath,
          keyring: keyring,
          masterKeys: masterKeys,
        );
        final indexMap = _decodeObject(indexPlain);
        _validatePayloadFormat(
          raw: indexMap,
          expectedFormat: DownloadBlobFormat.indexFormat,
          module: name,
        );
        PrivacyPolicy.assertClean(name, indexMap);
        appliedHashes['$name:index'] = module.indexSha256;

        for (
          var shardIndex = 0;
          shardIndex < changedShards.length;
          shardIndex++
        ) {
          _check(token);
          final shard = changedShards[shardIndex];
          final cipher = await _fetchVerified(
            path: shard.path,
            sha: shard.sha256,
            bytes: shard.bytes,
            detail: shard.id,
            stage: DownloadStage.shard,
            token: token,
          );
          final plain = await _decrypt(
            bytes: cipher,
            path: shard.path,
            keyring: keyring,
            masterKeys: masterKeys,
          );
          final shardMap = _decodeObject(plain);
          _validatePayloadFormat(
            raw: shardMap,
            expectedFormat: DownloadBlobFormat.shardFormat,
            module: name,
          );
          final recordsRaw = shardMap['records'];
          if (recordsRaw is! List ||
              recordsRaw.length > DownloadBlobFormat.maxRecordsPerShard ||
              recordsRaw.length != shard.recordCount) {
            throw const SyncException(
              SyncErrorCodes.integrityFailed,
              'Shard record count does not match the manifest.',
            );
          }
          final records = <RecordEnvelope>[];
          for (final raw in recordsRaw) {
            if (raw is! Map) {
              throw const SyncException(
                SyncErrorCodes.corruptRecord,
                'Shard record is malformed.',
              );
            }
            final envelope = RecordEnvelope.fromMap(raw);
            PrivacyPolicy.assertClean(name, envelope.data);
            records.add(envelope);
          }
          appliedHashes[shard.path] = shard.sha256;
          shardsDownloaded++;
          emit(
            DownloadStage.shard,
            shardsDownloaded,
            changed,
            detail: shard.id,
          );
          await _classify(
            module: name,
            records: records,
            plan: plan,
            token: token,
          );
        }
      }

      if (plan.isEmpty) {
        emit(DownloadStage.done, 0, 0);
        return _success(
          startedGeneration: startedGeneration,
          appliedGeneration: startedGeneration,
          manifestGeneration: manifestGeneration,
          manifestHash: manifestHash,
          modulesScanned: modulesScanned,
          shardsScanned: shardsScanned,
          shardsDownloaded: shardsDownloaded,
          apply: const DownloadApplyResult(
            entriesApplied: 0,
            inserted: 0,
            updated: 0,
            tombstoned: 0,
            unchanged: 0,
            conflicts: 0,
            tombstonesSkipped: 0,
            dirtySkipped: 0,
            rolledBack: false,
          ),
          journalsRecovered: recovered,
          retries: _retryDelta(beforeBudget),
          started: started,
        );
      }

      emit(DownloadStage.committing, 0, 1);
      final apply = await _applier.apply(
        plan: plan,
        generation: manifestGeneration,
        manifestHash: manifestHash,
        appliedShardHashes: appliedHashes,
        cancel: token,
        onProgress: onProgress,
      );
      if (apply.rolledBack) {
        errorCode = apply.errorCode ?? DownloadErrorCodes.storage;
        emit(DownloadStage.failed, 0, 1, code: errorCode);
        return failure(errorCode);
      }
      emit(DownloadStage.done, 1, 1);
      return _success(
        startedGeneration: startedGeneration,
        appliedGeneration: manifestGeneration,
        manifestGeneration: manifestGeneration,
        manifestHash: manifestHash,
        modulesScanned: modulesScanned,
        shardsScanned: shardsScanned,
        shardsDownloaded: shardsDownloaded,
        apply: apply,
        journalsRecovered: recovered,
        retries: _retryDelta(beforeBudget),
        started: started,
      );
    } on DownloadCancelledException catch (error) {
      errorCode = error.code;
    } on SyncException catch (error) {
      errorCode = error.code;
      SyncDiagnostics.record(stage: 'download', code: error.code, error: error);
    } catch (error) {
      errorCode = DownloadErrorCodes.storage;
      SyncDiagnostics.record(stage: 'download', code: errorCode, error: error);
    }
    emit(DownloadStage.failed, 0, 1, code: errorCode);
    return failure(errorCode);
  }

  Future<Uint8List> _fetchVerified({
    required String path,
    required String sha,
    required int bytes,
    required String detail,
    required DownloadStage stage,
    required DownloadCancelToken token,
  }) async {
    _check(token);
    // Manifest-এর sha256 দিয়ে GitHub blob পড়া যায় না (SHA-1 লাগে);
    // path ধরে পড়ে নিচে sha256 digest মেলানো হয়।
    final blob = await _transport.readBlobByPath(
      path.startsWith(DownloadBlobFormat.canonicalPathPrefix)
          ? path
          : '${DownloadBlobFormat.canonicalPathPrefix}$path',
      expectedSha256: sha,
      priority: stage == DownloadStage.moduleIndex
          ? RemoteRequestPriority.metadata
          : RemoteRequestPriority.media,
    );
    if (blob.bytes.length != bytes) {
      throw const SyncException(
        SyncErrorCodes.integrityFailed,
        'Remote blob metadata does not match the manifest.',
      );
    }
    final digest = await _integrity.sha256Hex(blob.bytes);
    if (digest != sha) {
      throw const SyncException(
        SyncErrorCodes.integrityFailed,
        'Remote blob hash does not match the manifest.',
      );
    }
    _check(token);
    return blob.bytes;
  }

  Future<List<int>> _decrypt({
    required Uint8List bytes,
    required String path,
    required Keyring keyring,
    required Map<String, List<int>> masterKeys,
  }) async {
    final canonicalPath = '${DownloadBlobFormat.canonicalPathPrefix}$path';
    try {
      return await _encryption.decryptFile(
        bytes: bytes,
        keyring: keyring,
        masterKey: masterKeys.values.first,
        masterKeysByKeyId: masterKeys,
        canonicalPath: canonicalPath,
        formatVersion: DownloadBlobFormat.formatVersion,
      );
    } on SyncException {
      rethrow;
    } catch (_) {
      throw const SyncException(
        SyncErrorCodes.encryptionKeyInvalid,
        'Remote blob could not be decrypted.',
      );
    }
  }

  Future<void> _classify({
    required String module,
    required List<RecordEnvelope> records,
    required List<PlannedRecordChange> plan,
    required DownloadCancelToken token,
  }) async {
    final applier = _applier.target;
    for (final envelope in records) {
      _check(token);
      final localKey =
          await applier.localKeyOf(module, envelope.id) ??
          await applier.nextKey(module);
      final local = await applier.read(module, localKey);
      final after = _snapshot(
        id: envelope.id,
        key: localKey,
        envelope: envelope,
      );

      if (local == null) {
        plan.add(
          envelope.deleted
              ? PlannedRecordChange(
                  kind: RecordChangeKind.unchanged,
                  module: module,
                  from: envelope.id,
                  key: localKey,
                  after: after,
                )
              : PlannedRecordChange(
                  kind: RecordChangeKind.insert,
                  module: module,
                  from: envelope.id,
                  key: localKey,
                  after: after,
                ),
        );
        continue;
      }
      if (local.dirty) {
        plan.add(
          PlannedRecordChange(
            kind: RecordChangeKind.dirty,
            module: module,
            from: envelope.id,
            key: localKey,
            after: after,
          ),
        );
        continue;
      }
      if (local.deleted && !envelope.deleted) {
        plan.add(
          PlannedRecordChange(
            kind: RecordChangeKind.tombstone,
            module: module,
            from: envelope.id,
            key: localKey,
            after: after,
          ),
        );
        continue;
      }
      if (local.hash == envelope.hash) {
        plan.add(
          PlannedRecordChange(
            kind: RecordChangeKind.unchanged,
            module: module,
            from: envelope.id,
            key: localKey,
            after: after,
          ),
        );
        continue;
      }
      if (envelope.deleted) {
        plan.add(
          PlannedRecordChange(
            kind: envelope.rev >= local.rev
                ? RecordChangeKind.delete
                : RecordChangeKind.conflict,
            module: module,
            from: envelope.id,
            key: localKey,
            after: after,
          ),
        );
        continue;
      }
      if (envelope.rev <= local.rev) {
        plan.add(
          PlannedRecordChange(
            kind: RecordChangeKind.conflict,
            module: module,
            from: envelope.id,
            key: localKey,
            after: after,
          ),
        );
        continue;
      }
      plan.add(
        PlannedRecordChange(
          kind: RecordChangeKind.update,
          module: module,
          from: envelope.id,
          key: localKey,
          after: after,
        ),
      );
    }
  }

  RecordSnapshot _snapshot({
    required String id,
    required String key,
    required RecordEnvelope envelope,
  }) {
    final value = <String, Object?>{
      'box': envelope.box,
      'data': envelope.data,
      'media': [
        for (final ref in envelope.media)
          <String, Object?>{
            'kind': ref.kind,
            'sha256': ref.sha256,
            'bytes': ref.bytes,
            'mime': ref.mime,
            if (ref.durationMs != null) 'durationMs': ref.durationMs,
            if (ref.width != null) 'width': ref.width,
            if (ref.height != null) 'height': ref.height,
          },
      ],
      'updatedAt': envelope.updatedAt,
    };
    return RecordSnapshot(
      from: id,
      key: key,
      rev: envelope.rev,
      hash: envelope.hash,
      deleted: envelope.deleted,
      lastEditedAt:
          DateTime.tryParse(envelope.updatedAt)?.millisecondsSinceEpoch ?? 0,
      dirty: false,
      exists: true,
      value: value,
    );
  }

  Map<String, dynamic> _decodeObject(List<int> plain) {
    if (plain.length > CanonicalJson.defaultMaxBytes) {
      throw const SyncException(
        SyncErrorCodes.payloadTooLarge,
        'Remote payload exceeds the plaintext limit.',
      );
    }
    final decoded = jsonDecode(utf8.decode(plain));
    if (decoded is! Map) {
      throw const SyncException(
        SyncErrorCodes.integrityFailed,
        'Remote payload is not a JSON object.',
      );
    }
    return decoded.map(
      (key, value) => MapEntry<String, dynamic>(key.toString(), value),
    );
  }

  void _validatePayloadFormat({
    required Map<String, dynamic> raw,
    required String expectedFormat,
    required String module,
  }) {
    if (raw['format'] != expectedFormat ||
        (raw['formatVersion'] as num?)?.toInt() !=
            DownloadBlobFormat.formatVersion ||
        raw['module'] != module) {
      throw const SyncException(
        SyncErrorCodes.integrityFailed,
        'Remote payload format is invalid.',
      );
    }
  }

  void _check(DownloadCancelToken token) {
    if (token.isCancelled) throw const DownloadCancelledException();
  }

  int _safeBudget() {
    try {
      final value = _transport.requestBudget()['retries'];
      return value is num ? value.toInt() : 0;
    } catch (_) {
      return 0;
    }
  }

  int _retryDelta(int before) {
    final delta = _safeBudget() - before;
    return delta < 0 ? 0 : delta;
  }

  SyncDownloadReport _success({
    required int startedGeneration,
    required int appliedGeneration,
    required int manifestGeneration,
    required String manifestHash,
    required int modulesScanned,
    required int shardsScanned,
    required int shardsDownloaded,
    required DownloadApplyResult apply,
    required int journalsRecovered,
    required int retries,
    required DateTime started,
  }) => SyncDownloadReport(
    ok: true,
    startedGeneration: startedGeneration,
    appliedGeneration: appliedGeneration,
    manifestGeneration: manifestGeneration,
    manifestHash: manifestHash,
    modulesScanned: modulesScanned,
    shardsScanned: shardsScanned,
    shardsDownloaded: shardsDownloaded,
    recordsInserted: apply.inserted,
    recordsUpdated: apply.updated,
    recordsTombstoned: apply.tombstoned,
    recordsUnchanged: apply.unchanged,
    recordsSkippedConflict: apply.conflicts,
    recordsSkippedTombstone: apply.tombstonesSkipped,
    recordsSkippedDirty: apply.dirtySkipped,
    journalsRecovered: journalsRecovered,
    retries: retries,
    durationMs: DateTime.now().difference(started).inMilliseconds,
  );
}
