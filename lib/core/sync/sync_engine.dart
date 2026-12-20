/// Phase 9 — first-backend write path (serialize → encrypt → publish → verify).
///
/// This file is the only component that combines serialization, encryption,
/// transport and sidecar state transitions. It is driven through narrow ports
/// so fixture tests never open Hive, call GitHub or see secrets. No user box is
/// ever written here; only verified uploads reach `markSynced`.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'change_detector.dart';
import 'integrity/integrity_validator.dart';
import 'security/encryption_service.dart';
import 'security/key_store.dart';
import 'serialization/backup_serializer.dart';
import 'serialization/canonical_json.dart';
import 'sync_diagnostics.dart';
import 'sync_models.dart';
import 'sync_status.dart';
import 'transport/github_transport.dart' show GitHubTransportLimits;
import 'transport/remote_transport.dart';

abstract interface class BackupSnapshotSource {
  BackupSnapshot serialize({Iterable<String>? boxes, DateTime? now});
}

/// Transient unlocked key material. Never serialized and never logged.
class UploadKeyMaterial {
  const UploadKeyMaterial({required this.keyring, required this.masterKey});

  final Keyring keyring;
  final List<int> masterKey;

  @override
  String toString() =>
      'UploadKeyMaterial([redacted], active=${keyring.activeKeyId})';
}

abstract interface class UploadKeyGate {
  UploadKeyMaterial? current();
}

class StaticUploadKeyGate implements UploadKeyGate {
  StaticUploadKeyGate(this._material);

  UploadKeyMaterial? _material;

  @override
  UploadKeyMaterial? current() => _material;

  void clear() => _material = null;
}

/// One sidecar record participating in this upload.
class UploadRecordRef {
  const UploadRecordRef({
    required this.box,
    required this.id,
    required this.rev,
    required this.hash,
    this.module,
    this.localKeyTag,
  });

  final String box;
  final String id;
  final int rev;
  final String hash;

  /// Sidecar metadata এখনো না থাকলে (প্রথম sync) meta বানাতে লাগে।
  final String? module;
  final String? localKeyTag;

  Map<String, Object?> toSafeMap() => <String, Object?>{
    'box': box,
    'id': id,
    'rev': rev,
    'hash': hash,
  };

  @override
  String toString() => 'UploadRecordRef(${toSafeMap()})';
}

abstract interface class UploadMetadataPort {
  RecordMeta? getMeta(String box, String canonicalId);
  List<RecordMeta> listMeta(String box);
  Future<void> markUploading(Iterable<UploadRecordRef> refs);
  Future<void> markSynced(
    Iterable<UploadRecordRef> refs, {
    required DateTime at,
  });
  Future<void> markFailed(Iterable<UploadRecordRef> refs, String code);
}

/// Cooperative cancellation checked between bounded units of work.
class UploadCancelToken {
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void cancel() => _cancelled = true;

  void reset() => _cancelled = false;
}

class SyncCancelledException extends SyncException {
  const SyncCancelledException()
    : super('upload_cancelled', 'Backup was cancelled before completion.');
}

enum SyncUploadStage { preparing, encrypting, uploading, verifying, done }

class SyncUploadProgress {
  const SyncUploadProgress({
    required this.stage,
    required this.completed,
    required this.total,
    this.module,
    this.message,
  });

  final SyncUploadStage stage;
  final int completed;
  final int total;
  final String? module;
  final String? message;

  double get fraction => total == 0 ? 0 : completed / total;

  Map<String, Object?> toSafeMap() => <String, Object?>{
    'stage': stage.name,
    'completed': completed,
    'total': total,
    if (module != null) 'module': module,
    if (message != null) 'message': message,
  };
}

class SyncUploadReport {
  const SyncUploadReport({
    required this.ok,
    required this.generation,
    required this.records,
    required this.shards,
    required this.commits,
    required this.syncedRecords,
    required this.requestCount,
    this.verified = false,
    this.ackLost = false,
    this.changesDetected = 0,
  });

  final bool ok;
  final int generation;
  final int records;
  final int shards;
  final int commits;
  final int syncedRecords;
  final int requestCount;
  final bool verified;
  final bool ackLost;
  final int changesDetected;

  Map<String, Object?> toSafeMap() => <String, Object?>{
    'ok': ok,
    'generation': generation,
    'records': records,
    'shards': shards,
    'commits': commits,
    'syncedRecords': syncedRecords,
    'requests': requestCount,
    'verified': verified,
    'ackLost': ackLost,
    'changesDetected': changesDetected,
  };

  @override
  String toString() => 'SyncUploadReport(${toSafeMap()})';
}

class _BuiltBlob {
  const _BuiltBlob({
    required this.path,
    required this.bytes,
    required this.sha256,
    required this.priority,
  });

  final String path;
  final Uint8List bytes;
  final String sha256;
  final RemoteRequestPriority priority;
}

class _BuiltShard {
  const _BuiltShard({
    required this.ref,
    required this.records,
    required this.blob,
  });

  final ManifestShardRef ref;
  final List<UploadRecordRef> records;
  final _BuiltBlob blob;
}

class _BuiltModule {
  const _BuiltModule({
    required this.name,
    required this.snapshot,
    required this.shards,
    required this.indexBlob,
  });

  final String name;
  final ModuleSnapshot snapshot;
  final List<_BuiltShard> shards;
  final _BuiltBlob indexBlob;
}

class _BaseState {
  const _BaseState(this.parentSha, this.baseTreeSha, this.generation);

  final String parentSha;
  final String baseTreeSha;
  final int generation;
}

final String _zeroSha = '0' * 40;
final String _zeroHash = '0' * 64;
final RegExp _moduleNamePattern = RegExp(r'^[a-z0-9_]+$');

class SyncWriteEngine {
  SyncWriteEngine({
    required this.snapshots,
    required this.transport,
    required this.encryption,
    required this.keys,
    required this.metadata,
    required this.deviceTag,
    required this.backupId,
    this.appVersion = '1.0.0+1',
    this.limits = GitHubTransportLimits.defaults,
    this.integrity = const IntegrityValidator(),
    this.detector = const ChangeDetector(),
    this.cancellation,
    DateTime Function()? clock,
    void Function(SyncUploadProgress)? onProgress,
  }) : _clock = clock ?? DateTime.now,
       // ignore: prefer_initializing_formals — keep `onProgress` public-named.
       _onProgress = onProgress;

  final BackupSnapshotSource snapshots;
  final RemoteTransport transport;
  final EncryptionService encryption;
  final UploadKeyGate keys;
  final UploadMetadataPort metadata;
  final String deviceTag;
  final String backupId;
  final String appVersion;
  final GitHubTransportLimits limits;
  final IntegrityValidator integrity;
  final ChangeDetector detector;
  final UploadCancelToken? cancellation;

  final DateTime Function() _clock;
  final void Function(SyncUploadProgress)? _onProgress;

  /// একটা shard-এর plaintext লক্ষ্য। Serializer শুধু record সংখ্যা ধরে
  /// shard বানায় — বড় নোটের module এক shard-এ এর বেশি হয়ে গেলে আগে
  /// payload_too_large হয়ে backup আটকে যেত। এখন byte ধরে ভাগ হয়।
  static const int maxShardPlaintextBytes = 512 * 1024;
  static const int shardChunkTargetBytes = 448 * 1024;
  static const int fileFormatVersion = 1;

  bool get canRun => !transport.isClosed && keys.current() != null;

  Future<SyncUploadReport> run({Iterable<String>? boxes}) async {
    var stage = 'snapshot';
    try {
      return await _run(boxes: boxes, onStage: (value) => stage = value);
    } on SyncCancelledException {
      rethrow;
    } on Object catch (error) {
      // অজানা exception আর হারিয়ে যাবে না: ধাপ + ধরনসহ
      // sync_unexpected হয়ে UI-তে যাবে, screenshot-এই ধরা যাবে।
      throw wrapSyncFailure(error, stage: stage);
    }
  }

  Future<SyncUploadReport> _run({
    Iterable<String>? boxes,
    required void Function(String stage) onStage,
  }) async {
    final material = keys.current();
    if (material == null || material.masterKey.length != 32) {
      throw const SyncException(
        SyncErrorCodes.encryptionKeyInvalid,
        'Encryption is not ready; upload refused.',
      );
    }
    if (transport.isClosed) {
      throw const SyncException(
        SyncErrorCodes.notInitialized,
        'Transport is closed; upload refused.',
      );
    }
    _checkCancelled();
    _emit(SyncUploadStage.preparing, 0, 1, null, 'Preparing backup plan');

    final now = _clock().toUtc();
    final snapshot = snapshots.serialize(boxes: boxes, now: now);
    if (!snapshot.ok) {
      // Generic invalid_state নয় — প্রথম blocking issue-র আসল code-ই
      // যাবে, যাতে UI বাংলায় আসল কারণ বলতে পারে (বড় record, duplicate
      // id, গোপনীয়তা ইত্যাদি)। Payload-এর কিছু details-এ যায় না।
      final first = snapshot.blockingIssues.first;
      throw SyncException(
        first.code,
        'Snapshot is not uploadable (${snapshot.blockingIssues.length} '
        'issues, first: ${first.code} in ${first.box}).',
        details: <String, Object?>{
          'issues': snapshot.blockingIssues.length,
          'box': first.box,
          if (first.module != null) 'module': first.module,
          // Detail carries only type/path names, never payload text.
          'detail': first.detail,
          if (first.path != null) 'path': first.path,
        },
      );
    }

    onStage('detect');
    final metaMap = _collectMeta(snapshot);
    final detection = detector.detect(snapshot: snapshot, metas: metaMap);
    if (detection.blockedCount > 0) {
      final blocked = detection.changes.firstWhere(
        (change) => change.kind == DetectedChangeKind.blocked,
      );
      throw SyncException(
        switch (blocked.reason) {
          'duplicate_serialized_id' => SyncErrorCodes.duplicateId,
          'future_schema' => SyncErrorCodes.unsupportedSchema,
          'identity_mismatch' => SyncErrorCodes.identityConflict,
          _ => SyncErrorCodes.invalidState,
        },
        'Change detection blocked the upload '
        '(${detection.blockedCount} unsafe records, '
        'first: ${blocked.reason} in ${blocked.box}).',
        details: <String, Object?>{
          'blocked': detection.blockedCount,
          'box': blocked.box,
          'module': blocked.module,
          if (blocked.reason != null) 'reason': blocked.reason,
        },
      );
    }
    if (!detection.hasChanges) {
      return SyncUploadReport(
        ok: true,
        generation: 0,
        records: snapshot.recordCount,
        shards: 0,
        commits: 0,
        syncedRecords: 0,
        requestCount: 0,
        changesDetected: 0,
      );
    }

    final targets = <UploadRecordRef>[];
    for (final change in detection.uploadable) {
      if (change.hash == null) {
        throw const SyncException(
          SyncErrorCodes.metadataMissing,
          'Changed record has no usable content hash.',
        );
      }
      // প্রথম sync-এ কোনো record-এরই sidecar metadata থাকে না — সেটা
      // ব্যর্থতা নয়। Meta না থাকলে rev 1 ধরে এগোনো হয়, আর
      // markUploading ওই record-এর meta বানিয়ে নেয়। আগে এখানেই
      // metadata_missing হয়ে প্রথম backup কখনোই উঠত না।
      final meta = metaMap[ChangeDetector.metaKey(change.box, change.id)];
      targets.add(
        UploadRecordRef(
          box: change.box,
          id: change.id,
          rev: meta?.rev ?? 1,
          hash: change.hash!,
          module: change.module,
          localKeyTag: change.localKeyTag,
        ),
      );
    }

    try {
      onStage('mark_uploading');
      await metadata.markUploading(targets);
      _checkCancelled();

      onStage('read_base');
      final base = await _readBase();
      _emit(
        SyncUploadStage.encrypting,
        0,
        snapshot.modules.values.fold<int>(
          0,
          (sum, module) => sum + module.shards.length,
        ),
        null,
        'Encrypting shards',
      );
      onStage('build_shards');
      final built = await _buildModules(snapshot, material, now);
      _checkCancelled();

      onStage('manifest');
      final generation = base.generation + 1;
      final provisional = _buildManifest(
        snapshot: snapshot,
        base: base,
        built: built,
        material: material,
        now: now,
        generation: generation,
        commitSha: base.parentSha,
      );
      final provisionalBytes = provisional.toBytes();
      if (provisionalBytes.length > limits.maxManifestBytes) {
        throw SyncException(
          SyncErrorCodes.payloadTooLarge,
          'Manifest is ${provisionalBytes.length} bytes '
          '(limit ${limits.maxManifestBytes}).',
        );
      }

      var parentSha = base.parentSha;
      var baseTreeSha = base.baseTreeSha;
      var requestCount = 0;
      var commits = 0;
      final dataBlobs = <_BuiltBlob>[
        for (final module in built) ...[
          for (final shard in module.shards) shard.blob,
          module.indexBlob,
        ],
      ];
      onStage('publish_data');
      final dataBatches = _chunk(dataBlobs, limits.maxBlobsPerCommit);
      for (var i = 0; i < dataBatches.length; i++) {
        _checkCancelled();
        _validateBatch(dataBatches[i]);
        _emit(
          SyncUploadStage.uploading,
          i,
          dataBatches.length + 1,
          null,
          'Publishing encrypted shard batch ${i + 1}',
        );
        final result = await transport.publish(
          RemotePublishRequest(
            message: 'lifeos: backup gen $generation shards ${i + 1}',
            parentSha: parentSha,
            baseTreeSha: baseTreeSha,
            changes: [
              for (final blob in dataBatches[i])
                RemoteChange.blob(
                  path: _remotePath(blob.path),
                  bytes: blob.bytes,
                  priority: blob.priority,
                ),
            ],
          ),
        );
        requestCount += result.requestCount;
        commits++;
        parentSha = result.commitSha;
        baseTreeSha = result.treeSha;
      }

      // Rebuilt after the data commits so `commit.sha` pins the last known
      // ref; the manifest's own commit cannot contain its future sha.
      final manifest = _buildManifest(
        snapshot: snapshot,
        base: base,
        built: built,
        material: material,
        now: now,
        generation: generation,
        commitSha: parentSha,
      );
      final manifestBytes = manifest.toBytes();
      if (manifestBytes.length > limits.maxManifestBytes) {
        throw SyncException(
          SyncErrorCodes.payloadTooLarge,
          'Manifest is ${manifestBytes.length} bytes '
          '(limit ${limits.maxManifestBytes}).',
        );
      }

      _checkCancelled();
      _emit(
        SyncUploadStage.uploading,
        dataBatches.length,
        dataBatches.length + 1,
        null,
        'Publishing verified manifest',
      );
      onStage('publish_manifest');
      var ackLost = false;
      try {
        final result = await transport.publish(
          RemotePublishRequest(
            message: 'lifeos: backup gen ${manifest.generation} manifest',
            parentSha: parentSha,
            baseTreeSha: baseTreeSha,
            changes: [
              RemoteChange.blob(
                path: '${BackupManifestFormat.baseDir}/manifest.json',
                bytes: manifestBytes,
                priority: RemoteRequestPriority.metadata,
              ),
            ],
          ),
        );
        requestCount += result.requestCount;
        commits++;
      } on SyncException catch (error) {
        if (error is TransportConflictException) rethrow;
        // The commit may already have landed. Only a full remote hash match
        // can turn an ambiguous acknowledgement into a verified success.
        final verification = await _verifyRemote(
          expected: manifest,
          expectedBytes: manifestBytes,
        );
        if (!verification.ok) rethrow;
        ackLost = true;
      }

      onStage('verify');
      _emit(
        SyncUploadStage.verifying,
        dataBatches.length + 1,
        dataBatches.length + 1,
        null,
        'Verifying remote backup',
      );
      final verification = await _verifyRemote(
        expected: manifest,
        expectedBytes: manifestBytes,
      );
      if (!verification.ok) {
        throw const SyncException(
          SyncErrorCodes.integrityFailed,
          'Remote backup failed manifest/shard verification.',
        );
      }

      _checkCancelled();
      onStage('mark_synced');
      await metadata.markSynced(targets, at: now);
      _emit(SyncUploadStage.done, 1, 1, null, 'Backup verified');
      return SyncUploadReport(
        ok: true,
        generation: manifest.generation,
        records: snapshot.recordCount,
        shards: built.fold(0, (sum, module) => sum + module.shards.length),
        commits: commits,
        syncedRecords: targets.length,
        requestCount: requestCount,
        verified: true,
        ackLost: ackLost,
        changesDetected: detection.uploadable.length,
      );
    } on SyncCancelledException {
      await _safeMarkFailed(targets, 'upload_cancelled');
      rethrow;
    } on Object catch (error) {
      final code = error is SyncException
          ? error.code
          : SyncErrorCodes.invalidState;
      await _safeMarkFailed(targets, code);
      rethrow;
    }
  }

  BackupManifest _buildManifest({
    required BackupSnapshot snapshot,
    required _BaseState base,
    required List<_BuiltModule> built,
    required UploadKeyMaterial material,
    required DateTime now,
    required int generation,
    required String commitSha,
  }) {
    return BackupManifest.build(
      appVersion: appVersion,
      schemaEpoch: 1,
      shardEpoch: 1,
      backupId: backupId,
      deviceTag: deviceTag,
      createdAt: snapshot.createdAt,
      updatedAt: SyncTime.iso(now),
      generation: generation,
      parentGeneration: base.generation,
      commitSha: commitSha,
      parentCommitSha: base.parentSha,
      encryption: material.keyring.toMap(),
      modules: {
        for (final module in built) module.name: _moduleRef(module, generation),
      },
      media: <String, Object?>{
        'count': 0,
        'totalBytes': 0,
        'indexPath': 'media/index.json.enc',
        'maxBlobBytes': limits.maxBlobBytes,
        'oversizePolicy': 'defer-external',
      },
      checkpoints: <String, Object?>{
        'lastFullScanAt': snapshot.createdAt,
        'lastUploadGeneration': generation,
        'lastDownloadGeneration': base.generation,
        'tombstoneGeneration': base.generation,
      },
      gc: <String, Object?>{
        'gcEpoch': 0,
        'minRetainedGeneration': 0,
        'lastGcAt': SyncTime.iso(now),
      },
      idRegistry: <String, Object?>{
        'generation': base.generation,
        'path': 'data/_ids/owners.json.enc',
        'sha256': _zeroHash,
      },
    );
  }

  Map<String, RecordMeta> _collectMeta(BackupSnapshot snapshot) {
    final boxes = <String>{};
    for (final module in snapshot.modules.values) {
      for (final shard in module.shards) {
        for (final record in shard.records) {
          boxes.add(record.box);
        }
      }
    }
    final out = <String, RecordMeta>{};
    for (final box in boxes) {
      for (final meta in metadata.listMeta(box)) {
        out[ChangeDetector.metaKey(meta.box, meta.canonicalId)] = meta;
      }
    }
    return out;
  }

  Future<_BaseState> _readBase() async {
    var parentSha = _zeroSha;
    var baseTreeSha = _zeroSha;
    var refParentShas = <String>[];
    var generation = 0;
    try {
      final ref = await transport.readRef();
      parentSha = ref.sha;
      try {
        final commit = await transport.readCommit(ref.sha);
        baseTreeSha = commit.treeSha;
        refParentShas = commit.parentShas;
      } on TransportNotFoundException {
        baseTreeSha = _zeroSha;
      }
      try {
        final remote = await transport.readManifest(
          priority: RemoteRequestPriority.metadata,
        );
        final bytes = remote.bytes;
        if (bytes != null && !remote.notModified) {
          final previous = integrity.parse(bytes);
          // `manifest.commit.sha` pins the ref *before* the manifest commit.
          // A later run must therefore accept either the current ref or its
          // immediate parent; anything else is an out-of-order manifest.
          final matchesRef = previous.commitSha == parentSha;
          final matchesParent =
              refParentShas.isNotEmpty &&
              previous.commitSha == refParentShas.first;
          if (!matchesRef && !matchesParent) {
            throw const SyncException(
              SyncErrorCodes.integrityFailed,
              'Remote manifest generation does not match the ref.',
            );
          }
          generation = previous.generation;
        }
      } on TransportNotFoundException {
        generation = 0;
      }
    } on TransportNotFoundException {
      parentSha = _zeroSha;
      baseTreeSha = _zeroSha;
      generation = 0;
    }
    return _BaseState(parentSha, baseTreeSha, generation);
  }

  Future<List<_BuiltModule>> _buildModules(
    BackupSnapshot snapshot,
    UploadKeyMaterial material,
    DateTime now,
  ) async {
    final built = <_BuiltModule>[];
    final names = snapshot.modules.keys.toList()..sort();
    for (final name in names) {
      if (!_moduleNamePattern.hasMatch(name)) {
        throw const SyncException(
          SyncErrorCodes.invalidState,
          'Module name is not safe for a remote path.',
        );
      }
      final module = snapshot.modules[name]!;
      final shards = <_BuiltShard>[];
      final indexEntries = <Map<String, Object?>>[];
      final ordered = module.shards.toList()
        ..sort((a, b) => a.index.compareTo(b.index));
      var shardSeq = 0;
      for (final shard in ordered) {
        _checkCancelled();
        final sorted = shard.records.toList()
          ..sort((a, b) => a.envelope.id.compareTo(b.envelope.id));
        // Byte ধরে chunk: বড় record একা যাবে, ছোটগুলো জমে লক্ষ্য পর্যন্ত।
        final chunks = <List<SerializedRecord>>[];
        var current = <SerializedRecord>[];
        var currentBytes = 0;
        for (final record in sorted) {
          final size = record.bytes + 256;
          if (current.isNotEmpty &&
              currentBytes + size > shardChunkTargetBytes) {
            chunks.add(current);
            current = <SerializedRecord>[];
            currentBytes = 0;
          }
          current.add(record);
          currentBytes += size;
        }
        if (current.isNotEmpty || chunks.isEmpty) chunks.add(current);
        for (final chunk in chunks) {
          final records = chunk;
          final shardId = 'shard-${(shardSeq++).toString().padLeft(2, '0')}';
          final relativePath = '$_shardRoot/$name/$shardId.json.enc';
          final plaintext = <String, Object?>{
            'format': 'lifeos.shard',
            'formatVersion': fileFormatVersion,
            'module': name,
            'schemaVersion': module.schemaVersion,
            'privacyPolicyId': module.privacyPolicyId,
            'createdAt': SyncTime.iso(now),
            'shard': shardId,
            'recordCount': records.length,
            'records': [for (final record in records) record.envelope.toMap()],
            'exclusions': <String, Object?>{
              for (final record in records)
                record.envelope.id: [
                  for (final exclusion in record.exclusions) exclusion.toMap(),
                ],
            },
          };
          final plainBytes = Uint8List.fromList(
            utf8.encode(
              CanonicalJson.encode(
                plaintext,
                maxBytes: maxShardPlaintextBytes * 4,
              ),
            ),
          );
          final cipher = await encryption.encryptFile(
            plaintext: plainBytes,
            keyring: material.keyring,
            masterKey: material.masterKey,
            canonicalPath: _remotePath(relativePath),
            formatVersion: fileFormatVersion,
            keyId: material.keyring.activeKeyId,
          );
          final blob = _BuiltBlob(
            path: relativePath,
            bytes: cipher,
            sha256: await integrity.sha256Hex(cipher),
            priority: RemoteRequestPriority.media,
          );
          shards.add(
            _BuiltShard(
              ref: ManifestShardRef(
                id: shardId,
                path: relativePath,
                bytes: cipher.length,
                sha256: blob.sha256,
                recordCount: records.length,
              ),
              records: [
                for (final record in records)
                  UploadRecordRef(
                    box: record.box,
                    id: record.envelope.id,
                    rev: record.envelope.rev,
                    hash: record.envelope.hash,
                  ),
              ],
              blob: blob,
            ),
          );
          for (final record in records) {
            indexEntries.add(<String, Object?>{
              'id': record.envelope.id,
              'box': record.box,
              'rev': record.envelope.rev,
              'hash': record.envelope.hash,
              'shard': shardId,
            });
          }
        }
      }
      indexEntries.sort(
        (a, b) => (a['id']! as String).compareTo(b['id']! as String),
      );
      final indexBlob = await _buildIndex(
        name: name,
        module: module,
        entries: indexEntries,
        material: material,
        now: now,
      );
      built.add(
        _BuiltModule(
          name: name,
          snapshot: module,
          shards: List<_BuiltShard>.unmodifiable(shards),
          indexBlob: indexBlob,
        ),
      );
    }
    return built;
  }

  Future<_BuiltBlob> _buildIndex({
    required String name,
    required ModuleSnapshot module,
    required List<Map<String, Object?>> entries,
    required UploadKeyMaterial material,
    required DateTime now,
  }) async {
    final relativePath = '$_shardRoot/$name/index.json.enc';
    final payload = <String, Object?>{
      'format': 'lifeos.index',
      'formatVersion': fileFormatVersion,
      'module': name,
      'schemaVersion': module.schemaVersion,
      'createdAt': SyncTime.iso(now),
      'records': entries,
    };
    final cipher = await encryption.encryptFile(
      plaintext: utf8.encode(
        CanonicalJson.encode(payload, maxBytes: 16 * 1024 * 1024),
      ),
      keyring: material.keyring,
      masterKey: material.masterKey,
      canonicalPath: _remotePath(relativePath),
      formatVersion: fileFormatVersion,
      keyId: material.keyring.activeKeyId,
    );
    return _BuiltBlob(
      path: relativePath,
      bytes: cipher,
      sha256: await integrity.sha256Hex(cipher),
      priority: RemoteRequestPriority.metadata,
    );
  }

  ManifestModuleRef _moduleRef(_BuiltModule module, int generation) {
    final shardRefs = <ManifestShardRef>[
      for (final shard in module.shards) shard.ref,
    ]..sort((a, b) => a.id.compareTo(b.id));
    return ManifestModuleRef(
      name: module.name,
      schemaVersion: module.snapshot.schemaVersion,
      recordCount: module.snapshot.recordCount,
      tombstoneCount: 0,
      shards: shardRefs,
      indexPath: module.indexBlob.path,
      indexSha256: module.indexBlob.sha256,
      indexBytes: module.indexBlob.bytes.length,
      lastChangedGeneration: generation,
      privacyPolicyId: module.snapshot.privacyPolicyId,
    );
  }

  Future<ManifestVerification> _verifyRemote({
    required BackupManifest expected,
    required Uint8List expectedBytes,
  }) async {
    ManifestVerification failure(String reason) => ManifestVerification(
      ok: false,
      failures: <String>[reason],
      moduleCount: 0,
      shardCount: 0,
      recordCount: 0,
      verifiedBytes: 0,
    );
    try {
      final snapshot = await transport.readManifest(
        priority: RemoteRequestPriority.metadata,
      );
      final bytes = snapshot.bytes;
      if (snapshot.notModified || bytes == null) {
        return failure('manifest_missing');
      }
      if (!_bytesEqual(bytes, expectedBytes)) {
        return failure('manifest_bytes_mismatch');
      }
      final remote = integrity.parse(bytes);
      if (remote.integritySha256 != expected.integritySha256 ||
          remote.generation != expected.generation ||
          CanonicalJson.encode(remote.toMap()) !=
              CanonicalJson.encode(expected.toMap())) {
        return failure('manifest_mismatch');
      }
      final remoteBlobs = <String, Uint8List>{};
      for (final module in remote.modules.values) {
        for (final shard in module.shards) {
          // GitHub git blob চায় SHA-1; manifest-এর sha256 দিয়ে পড়লে
          // production-এ সবসময় 404 হতো। Path ধরে পড়া হয়, sha256
          // যাচাই integrity.verify-তেই হয়।
          final blob = await transport.readBlobByPath(
            _remotePath(shard.path),
            expectedSha256: shard.sha256,
            priority: RemoteRequestPriority.media,
          );
          remoteBlobs[shard.path] = blob.bytes;
        }
        final index = await transport.readBlobByPath(
          _remotePath(module.indexPath),
          expectedSha256: module.indexSha256,
          priority: RemoteRequestPriority.metadata,
        );
        remoteBlobs[module.indexPath] = index.bytes;
      }
      return await integrity.verify(
        manifest: remote,
        manifestBytes: bytes,
        blobs: remoteBlobs,
      );
    } on TransportNotFoundException {
      return failure('manifest_missing');
    } on SyncException catch (error) {
      return failure(error.code);
    }
  }

  void _validateBatch(List<_BuiltBlob> batch) {
    if (batch.isEmpty || batch.length > limits.maxBlobsPerCommit) {
      throw const SyncException(
        SyncErrorCodes.payloadTooLarge,
        'Blob batch exceeds the transport blob limit.',
      );
    }
    if (batch.length > limits.maxChangesPerCommit ||
        batch.length > limits.maxTreeEntries) {
      throw const SyncException(
        SyncErrorCodes.payloadTooLarge,
        'Blob batch exceeds the transport change/tree limit.',
      );
    }
    final total = batch.fold<int>(0, (sum, blob) => sum + blob.bytes.length);
    if (total > limits.maxCommitBytes) {
      throw const SyncException(
        SyncErrorCodes.payloadTooLarge,
        'Blob batch exceeds the transport commit byte budget.',
      );
    }
    for (final blob in batch) {
      if (blob.bytes.length > limits.maxBlobBytes) {
        throw const SyncException(
          SyncErrorCodes.payloadTooLarge,
          'Blob exceeds the transport single-blob limit.',
        );
      }
    }
  }

  List<List<T>> _chunk<T>(List<T> values, int size) {
    if (size < 1) {
      throw const SyncException(
        SyncErrorCodes.invalidState,
        'Transport batch size must be positive.',
      );
    }
    final out = <List<T>>[];
    for (var i = 0; i < values.length; i += size) {
      final end = (i + size).clamp(0, values.length);
      out.add(List<T>.unmodifiable(values.sublist(i, end)));
    }
    return out;
  }

  String _remotePath(String relative) =>
      relative.startsWith('$_baseDir/') ? relative : '$_baseDir/$relative';

  static const String _baseDir = BackupManifestFormat.baseDir;
  static const String _shardRoot = BackupManifestFormat.shardPrefix;

  static bool _bytesEqual(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Future<void> _safeMarkFailed(List<UploadRecordRef> refs, String code) async {
    try {
      await metadata.markFailed(refs, code);
    } on Object {
      // The original transport/crypto failure is authoritative.
    }
  }

  void _checkCancelled() {
    if (cancellation?.isCancelled ?? false) {
      throw const SyncCancelledException();
    }
  }

  void _emit(
    SyncUploadStage stage,
    int completed,
    int total,
    String? module,
    String message,
  ) {
    _onProgress?.call(
      SyncUploadProgress(
        stage: stage,
        completed: completed,
        total: total,
        module: module,
        message: message,
      ),
    );
  }
}
