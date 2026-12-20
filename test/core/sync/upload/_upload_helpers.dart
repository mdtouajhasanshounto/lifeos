// Fixture-only helpers for Phase 9 upload tests. No Hive, no HTTP, no real KDF.
import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' as crypto;
import 'package:lifeos/core/sync/change_detector.dart';
import 'package:lifeos/core/sync/privacy_policy.dart';
import 'package:lifeos/core/sync/security/encryption_service.dart';
import 'package:lifeos/core/sync/security/key_store.dart';
import 'package:lifeos/core/sync/serialization/backup_serializer.dart';
import 'package:lifeos/core/sync/serialization/record_envelope.dart';
import 'package:lifeos/core/sync/sync_engine.dart';
import 'package:lifeos/core/sync/sync_models.dart';
import 'package:lifeos/core/sync/sync_status.dart';
import 'package:lifeos/core/sync/transport/github_transport.dart';
import 'package:lifeos/core/sync/transport/remote_transport.dart';

import '../security/_fake_crypto.dart';

final DateTime fixtureNow = DateTime.utc(2026, 11, 30, 12);
const String fixturePassphrase = 'correct horse battery staple';
const String fixtureDeviceTag = 'dev00001';
const String fixtureBackupId = 'bkp_7c1f4e2a-9d3b-4a55-a1e0-5f0e2c8b7d10';

final String zeroSha = '0' * 40;

class FixedSnapshotSource implements BackupSnapshotSource {
  const FixedSnapshotSource(this.snapshot);

  final BackupSnapshot snapshot;

  @override
  BackupSnapshot serialize({Iterable<String>? boxes, DateTime? now}) =>
      snapshot;
}

class FakeMetaStore implements UploadMetadataPort {
  final Map<String, RecordMeta> metas = <String, RecordMeta>{};
  final List<String> events = <String>[];

  bool allowMarkSynced = true;
  int markSyncedCalls = 0;

  void seed(RecordMeta meta) =>
      metas[ChangeDetector.metaKey(meta.box, meta.canonicalId)] = meta;

  @override
  RecordMeta? getMeta(String box, String canonicalId) =>
      metas[ChangeDetector.metaKey(box, canonicalId)];

  @override
  List<RecordMeta> listMeta(String box) =>
      metas.values.where((meta) => meta.box == box).toList(growable: false);

  @override
  Future<void> markUploading(Iterable<UploadRecordRef> refs) async {
    for (final ref in refs) {
      events.add('uploading:${ref.id}');
      final meta = getMeta(ref.box, ref.id);
      if (meta == null) continue;
      seed(meta.copyWith(syncStatus: SyncState.uploading));
    }
  }

  @override
  Future<void> markSynced(
    Iterable<UploadRecordRef> refs, {
    required DateTime at,
  }) async {
    markSyncedCalls++;
    if (!allowMarkSynced) {
      throw const SyncException(
        SyncErrorCodes.integrityFailed,
        'Fixture refused markSynced.',
      );
    }
    for (final ref in refs) {
      events.add('synced:${ref.id}');
      final meta = getMeta(ref.box, ref.id);
      if (meta == null) continue;
      seed(
        meta.copyWith(
          syncStatus: SyncState.synced,
          lastSyncedHash: ref.hash,
          lastSyncedRev: ref.rev,
          lastSyncedAt: SyncTime.iso(at),
        ),
      );
    }
  }

  @override
  Future<void> markFailed(Iterable<UploadRecordRef> refs, String code) async {
    for (final ref in refs) {
      events.add('failed:${ref.id}:$code');
      final meta = getMeta(ref.box, ref.id);
      if (meta == null) continue;
      seed(meta.copyWith(syncStatus: SyncState.dirty, lastError: code));
    }
  }
}

class MemoryRemoteTransport implements RemoteTransport {
  MemoryRemoteTransport({this.failPublishAt, this.ackLostAt});

  final Set<int>? failPublishAt;
  final Set<int>? ackLostAt;

  final Map<String, Uint8List> blobsByPath = <String, Uint8List>{};
  final Map<String, Uint8List> blobsBySha = <String, Uint8List>{};
  final Map<String, RemoteCommitSnapshot> commits =
      <String, RemoteCommitSnapshot>{};
  final List<RemotePublishRequest> requests = <RemotePublishRequest>[];
  final List<String> log = <String>[];

  String refSha = zeroSha;
  Uint8List? manifestBytes;
  bool corruptReadBlobs = false;
  bool closed = false;
  int publishCalls = 0;
  int readRefCalls = 0;
  int readManifestCalls = 0;

  @override
  bool get isClosed => closed;

  @override
  Future<RemoteRef> readRef() async {
    readRefCalls++;
    log.add('readRef');
    return RemoteRef(
      name: 'refs/heads/main',
      sha: refSha,
      objectType: 'commit',
    );
  }

  @override
  Future<RemoteManifestSnapshot> readManifest({
    String? ifNoneMatch,
    RemoteRequestPriority priority = RemoteRequestPriority.metadata,
  }) async {
    readManifestCalls++;
    log.add('readManifest');
    final bytes = manifestBytes;
    if (bytes == null) {
      throw TransportNotFoundException(RemoteOperation.readManifest, 404);
    }
    return RemoteManifestSnapshot.fetched(bytes: bytes);
  }

  @override
  Future<RemoteBlobSnapshot> readBlob(
    String sha, {
    RemoteRequestPriority priority = RemoteRequestPriority.metadata,
  }) async {
    log.add('readBlob');
    final bytes = blobsBySha[sha];
    if (bytes == null) {
      throw TransportNotFoundException(RemoteOperation.readBlob, 404);
    }
    if (!corruptReadBlobs) {
      return RemoteBlobSnapshot(sha: sha, bytes: bytes, encoding: 'base64');
    }
    final tampered = Uint8List.fromList(bytes)..[0] = bytes[0] ^ 0xff;
    return RemoteBlobSnapshot(sha: sha, bytes: tampered, encoding: 'base64');
  }

  @override
  Future<RemoteCommitSnapshot> readCommit(String sha) async {
    log.add('readCommit');
    final commit = commits[sha];
    if (commit != null) return commit;
    if (sha == zeroSha) {
      return RemoteCommitSnapshot(
        sha: sha,
        treeSha: zeroSha,
        parentShas: const <String>[],
        messageLength: 0,
      );
    }
    throw TransportNotFoundException(RemoteOperation.readCommit, 404);
  }

  @override
  Future<RemoteTreeSnapshot> readTree(String sha) async =>
      RemoteTreeSnapshot(
        sha: sha,
        truncated: false,
        entries: <RemoteTreeEntrySnapshot>[
          for (final entry in blobsByPath.entries)
            RemoteTreeEntrySnapshot(
              path: entry.key,
              mode: '100644',
              type: 'blob',
              sha: entry.key,
              size: entry.value.length,
            ),
        ],
      );

  @override
  Future<RemoteBlobSnapshot> readBlobByPath(
    String path, {
    required String expectedSha256,
    RemoteRequestPriority priority = RemoteRequestPriority.metadata,
  }) async {
    log.add('readBlobByPath');
    final bytes = blobsByPath[path] ?? blobsBySha[expectedSha256];
    if (bytes == null) {
      throw TransportNotFoundException(RemoteOperation.readBlob, 404);
    }
    if (!corruptReadBlobs) {
      return RemoteBlobSnapshot(
        sha: expectedSha256,
        bytes: bytes,
        encoding: 'base64',
      );
    }
    final tampered = Uint8List.fromList(bytes)..[0] = bytes[0] ^ 0xff;
    return RemoteBlobSnapshot(
      sha: expectedSha256,
      bytes: tampered,
      encoding: 'base64',
    );
  }

  @override
  Future<RemotePublishResult> publish(RemotePublishRequest request) async {
    publishCalls++;
    requests.add(request);
    log.add('publish:$publishCalls');
    if (failPublishAt?.contains(publishCalls) ?? false) {
      throw TransportNetworkException.socket(RemoteOperation.createTree);
    }
    final shaOfBytes = <String>[];
    for (final change in request.changes) {
      final bytes = change.bytes;
      if (bytes == null) continue;
      blobsByPath[change.path] = bytes;
      final digest = await crypto.Sha256().hash(bytes);
      final sha = _hex(digest.bytes);
      blobsBySha[sha] = bytes;
      shaOfBytes.add(sha);
      if (change.path.endsWith('/manifest.json')) manifestBytes = bytes;
    }
    final treeSha = _shaFor('tree-$publishCalls');
    final commitSha = _shaFor('commit-$publishCalls');
    final baseCommit = commits[request.parentSha];
    commits[commitSha] = RemoteCommitSnapshot(
      sha: commitSha,
      treeSha: treeSha,
      parentShas: baseCommit == null
          ? <String>[request.parentSha]
          : <String>[request.parentSha],
      messageLength: utf8.encode(request.message).length,
    );
    if (ackLostAt?.contains(publishCalls) ?? false) {
      throw TransportNetworkException.socket(RemoteOperation.updateRef);
    }
    refSha = commitSha;
    return RemotePublishResult(
      commitSha: commitSha,
      treeSha: treeSha,
      refSha: commitSha,
      blobShas: shaOfBytes,
      requestCount: request.changes.length + 3,
    );
  }

  @override
  Map<String, Object?> requestBudget() => <String, Object?>{
    'requests': publishCalls,
  };

  @override
  void dispose() => closed = true;

  static String _hex(List<int> bytes) =>
      bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

  static String _shaFor(String seed) {
    final raw = _hex(utf8.encode(seed));
    return raw.padRight(40, '0').substring(0, 40);
  }
}

class UploadHarness {
  UploadHarness({
    required this.snapshot,
    required this.crypto,
    required this.keys,
    required this.metadata,
    required this.transport,
    required this.token,
    required this.engine,
    required this.progress,
  });

  final BackupSnapshot snapshot;
  final FakeCryptoBackend crypto;
  final UploadKeyMaterial keys;
  final FakeMetaStore metadata;
  final MemoryRemoteTransport transport;
  final UploadCancelToken token;
  final SyncWriteEngine engine;
  final List<SyncUploadProgress> progress;
}

GitHubTransportLimits fixtureLimits({int maxBlobsPerCommit = 40}) =>
    GitHubTransportLimits(maxBlobsPerCommit: maxBlobsPerCommit);

Future<UploadHarness> buildHarness({
  required BackupSnapshot snapshot,
  Set<int>? failPublishAt,
  Set<int>? ackLostAt,
  GitHubTransportLimits limits = const GitHubTransportLimits(),
  MemoryRemoteTransport? transport,
  FakeMetaStore? metadata,
  void Function(SyncUploadProgress)? onProgress,
}) async {
  final crypto = FakeCryptoBackend();
  final material =
      await KeyStore(backend: crypto, probe: const FakeMemoryProbe()).setup(
        passphrase: fixturePassphrase,
        confirmation: fixturePassphrase,
        now: fixtureNow,
      );
  final keys = UploadKeyMaterial(
    keyring: material.keyring,
    masterKey: material.masterKey,
  );
  final metaStore = metadata ?? FakeMetaStore();
  final remote =
      transport ??
      MemoryRemoteTransport(failPublishAt: failPublishAt, ackLostAt: ackLostAt);
  final token = UploadCancelToken();
  final progress = <SyncUploadProgress>[];
  final encryption = EncryptionService(backend: crypto);
  final engine = SyncWriteEngine(
    snapshots: FixedSnapshotSource(snapshot),
    transport: remote,
    encryption: encryption,
    keys: StaticUploadKeyGate(keys),
    metadata: metaStore,
    deviceTag: fixtureDeviceTag,
    backupId: fixtureBackupId,
    limits: limits,
    cancellation: token,
    clock: () => fixtureNow,
    onProgress: (event) {
      progress.add(event);
      onProgress?.call(event);
    },
  );
  return UploadHarness(
    snapshot: snapshot,
    crypto: crypto,
    keys: keys,
    metadata: metaStore,
    transport: remote,
    token: token,
    engine: engine,
    progress: progress,
  );
}

SerializedRecord serializedRecord(String id, {String box = 'notes'}) {
  final envelope = RecordEnvelope.build(
    box: box,
    id: id,
    idSource: IdSources.embedded,
    updatedAt: '2026-11-30T11:00:00.000Z',
    schemaVersion: 1,
    data: <String, Object?>{'id': id, 'title': 'Record $id'},
    deviceTag: fixtureDeviceTag,
  );
  return SerializedRecord(
    box: box,
    localKeyTag: 's:$id',
    envelope: envelope,
    exclusions: const <PrivacyExclusion>[],
    bytes: envelope.toCanonicalJson().length,
    large: false,
  );
}

RecordMeta seedMeta(
  SerializedRecord record, {
  SyncState state = SyncState.dirty,
}) => RecordMeta(
  canonicalId: record.envelope.id,
  box: record.box,
  module: record.box,
  localKey: record.localKeyTag,
  rev: 1,
  observedAt: SyncTime.iso(fixtureNow),
  contentHash: record.envelope.hash,
  syncStatus: state,
);

BackupSnapshot snapshotOf(
  Map<String, List<SerializedRecord>> recordsByModule, {
  bool ok = true,
}) {
  final modules = <String, ModuleSnapshot>{
    for (final entry in recordsByModule.entries)
      entry.key: ModuleSnapshot(
        module: entry.key,
        schemaVersion: 1,
        privacyPolicyId: '${entry.key}.v1',
        shards: <ShardSnapshot>[ShardSnapshot(index: 0, records: entry.value)],
      ),
  };
  return BackupSnapshot(
    createdAt: SyncTime.iso(fixtureNow),
    deviceTag: fixtureDeviceTag,
    modules: modules,
    issues: ok
        ? const <SerializationIssue>[]
        : <SerializationIssue>[
            SerializationIssue(
              code: SyncErrorCodes.missingId,
              box: 'notes',
              detail: 'fixture blocking issue',
            ),
          ],
    skippedBoxes: const <String>[],
    deferredBoxes: const <String>[],
  );
}

BackupSnapshot defaultSnapshot({int count = 3}) =>
    snapshotOf(<String, List<SerializedRecord>>{
      'notes': [
        for (var i = 0; i < count; i++)
          serializedRecord('n${i.toString().padLeft(3, '0')}'),
      ],
    });

void seedDefault(BackupSnapshot snapshot, FakeMetaStore metadata) {
  for (final module in snapshot.modules.values) {
    for (final shard in module.shards) {
      for (final record in shard.records) {
        metadata.seed(seedMeta(record));
      }
    }
  }
}
