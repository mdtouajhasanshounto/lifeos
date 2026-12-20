// Fixture-only helpers for Phase 10 download tests. No GitHub, no filesystem,
// no Hive, no real key material and no network client are used here.
import 'dart:convert';
import 'dart:typed_data';

import 'package:lifeos/core/sync/download/download_models.dart';
import 'package:lifeos/core/sync/download/record_applier.dart';
import 'package:lifeos/core/sync/download/sync_download_engine.dart';
import 'package:lifeos/core/sync/integrity/integrity_validator.dart';
import 'package:lifeos/core/sync/security/encryption_service.dart';
import 'package:lifeos/core/sync/security/kdf_profiles.dart';
import 'package:lifeos/core/sync/security/key_store.dart';
import 'package:lifeos/core/sync/serialization/canonical_json.dart';
import 'package:lifeos/core/sync/serialization/record_envelope.dart';
import 'package:lifeos/core/sync/sync_status.dart';
import 'package:lifeos/core/sync/transport/remote_transport.dart';

import '../security/_fake_crypto.dart';

const String fixtureKeyId = 'mk-unit';
const String fixtureDeviceTag = 'devA1234';
const String fixtureModule = 'notes';
const String fixtureShardId = 'shard-00';
const String fixtureShardPath = 'data/notes/shard-00.json.enc';
const String fixtureIndexPath = 'data/notes/index.json.enc';

final Uint8List fixtureMasterKey = Uint8List.fromList(
  List<int>.generate(32, (index) => 0x41 + index),
);

Map<String, Object?> _kdfMap() => KdfParams(
  m: 8,
  t: 1,
  p: 1,
  salt: Uint8List.fromList(List<int>.filled(16, 7)),
).toMap();

Map<String, Object?> _fixtureKeyringMap() => <String, Object?>{
  'alg': Keyring.currentAlg,
  'envelopeVersion': Keyring.currentEnvelopeVersion,
  'backupId': 'fixture-backup-01',
  'kdf': KdfAlgorithmIds.legacy,
  'keyId': fixtureKeyId,
  'kdfParams': _kdfMap(),
  'keyCheck': base64.encode(Uint8List.fromList(List<int>.filled(8, 9))),
  'keyring': <String, Object?>{
    fixtureKeyId: <String, Object?>{
      'wrap': KeyringEntry.wrap,
      'wrappedBy': WrappedBy.passphrase,
      'keyId': fixtureKeyId,
      'nonceB64': base64.encode(Uint8List.fromList(List<int>.filled(12, 1))),
      'wrappedKeyB64': base64.encode(
        Uint8List.fromList(List<int>.filled(32, 2)),
      ),
      'tagB64': base64.encode(Uint8List.fromList(List<int>.filled(16, 3))),
      'checkB64': base64.encode(Uint8List.fromList(List<int>.filled(8, 4))),
      'kdfParams': _kdfMap(),
      'createdAt': '2026-01-01T00:00:00.000Z',
    },
  },
};

RecordEnvelope fixtureEnvelope({
  required String id,
  required int rev,
  required Map<String, Object?> data,
  bool deleted = false,
  String updatedAt = '2026-01-01T00:00:00.000Z',
}) => RecordEnvelope.build(
  box: fixtureModule,
  id: id,
  idSource: IdSources.embedded,
  rev: rev,
  deviceTag: fixtureDeviceTag,
  updatedAt: updatedAt,
  schemaVersion: 1,
  data: data,
  deleted: deleted,
);

RecordSnapshot fixtureLocalSnapshot(
  RecordEnvelope envelope, {
  bool dirty = false,
}) => RecordSnapshot(
  from: envelope.id,
  key: envelope.id,
  rev: envelope.rev,
  hash: envelope.hash,
  deleted: envelope.deleted,
  lastEditedAt:
      DateTime.tryParse(envelope.updatedAt)?.millisecondsSinceEpoch ?? 0,
  dirty: dirty,
  exists: true,
  value: envelope.data,
);

class FakeRemoteTransport implements RemoteTransport {
  FakeRemoteTransport({
    required this.manifestBytes,
    required this.blobs,
    this.manifestMissing = false,
  });

  /// প্রথম sync: repo আছে, manifest এখনো ওঠেনি (404)।
  final bool manifestMissing;

  final Uint8List manifestBytes;
  final Map<String, RemoteBlobSnapshot> blobs;
  bool closed = false;
  int manifestReads = 0;
  int blobReads = 0;
  int publishCalls = 0;

  @override
  bool get isClosed => closed;

  @override
  Future<RemoteRef> readRef() async =>
      RemoteRef(name: 'refs/heads/main', sha: 'a' * 40, objectType: 'commit');

  @override
  Future<RemoteManifestSnapshot> readManifest({
    String? ifNoneMatch,
    RemoteRequestPriority priority = RemoteRequestPriority.metadata,
  }) async {
    manifestReads++;
    if (manifestMissing) {
      throw TransportNotFoundException(RemoteOperation.readManifest, 404);
    }
    return RemoteManifestSnapshot.fetched(
      bytes: manifestBytes,
      etag: 'fixture-etag',
      sha: 'b' * 40,
    );
  }

  @override
  Future<RemoteBlobSnapshot> readBlob(
    String sha, {
    RemoteRequestPriority priority = RemoteRequestPriority.metadata,
  }) async {
    blobReads++;
    final blob = blobs[sha];
    if (blob == null) {
      throw TransportNotFoundException(RemoteOperation.readBlob, 404);
    }
    return blob;
  }

  @override
  Future<RemoteBlobSnapshot> readBlobByPath(
    String path, {
    required String expectedSha256,
    RemoteRequestPriority priority = RemoteRequestPriority.metadata,
  }) => readBlob(expectedSha256, priority: priority);

  @override
  Future<RemoteCommitSnapshot> readCommit(String sha) async =>
      throw UnimplementedError('Fixture transport has no commit reads.');

  @override
  Future<RemoteTreeSnapshot> readTree(String sha) async =>
      throw UnimplementedError('Fixture transport has no tree reads.');

  @override
  Future<RemotePublishResult> publish(RemotePublishRequest request) async {
    publishCalls++;
    throw UnimplementedError('Download fixture must never publish.');
  }

  @override
  Map<String, Object?> requestBudget() => <String, Object?>{
    'requests': manifestReads + blobReads,
    'retries': 0,
  };

  @override
  void dispose() {
    closed = true;
  }
}

class MemoryTarget implements DownloadTargetPort {
  MemoryTarget({this.failAtWrite, this._suppression});

  final Map<String, RecordSnapshot> records = <String, RecordSnapshot>{};
  final Map<String, String> idMap = <String, String>{};
  final int? failAtWrite;
  final CountingSuppression? _suppression;
  int _next = 1;
  int writeCalls = 0;
  int writesWhileSuppressed = 0;

  void seed(String key, RecordSnapshot value) {
    records[key] = value;
    idMap[value.from] = key;
  }

  RecordSnapshot? byId(String id) {
    final key = idMap[id];
    return key == null ? null : records[key];
  }

  @override
  Future<String?> localKeyOf(String module, String from) async => idMap[from];

  @override
  Future<String> nextKey(String module) async => '$module-${_next++}';

  @override
  Future<RecordSnapshot?> read(String module, String key) async => records[key];

  @override
  Future<void> put(String module, String key, RecordSnapshot value) async {
    writeCalls++;
    if (_suppression != null && _suppression.depth > 0) {
      writesWhileSuppressed++;
    }
    if (failAtWrite == writeCalls) {
      throw const SyncException(
        SyncErrorCodes.partialWrite,
        'Fixture write failure.',
      );
    }
    records[key] = value;
    idMap[value.from] = key;
  }

  @override
  Future<void> delete(String module, String key) async {
    writeCalls++;
    if (_suppression != null && _suppression.depth > 0) {
      writesWhileSuppressed++;
    }
    if (failAtWrite == writeCalls) {
      throw const SyncException(
        SyncErrorCodes.partialWrite,
        'Fixture write failure.',
      );
    }
    final removed = records.remove(key);
    if (removed != null) idMap.remove(removed.from);
  }
}

class MemoryMetadata implements DownloadMetadataPort {
  int generationValue = 0;
  Map<String, String> shardHashes = <String, String>{};

  @override
  Future<AppliedRecordMeta?> getMeta() async => AppliedRecordMeta(
    shardHashes: Map<String, String>.from(shardHashes),
    lastAppliedGeneration: generationValue,
  );

  @override
  Future<int> generation() async => generationValue;

  @override
  Future<void> saveApplied({
    required int generation,
    required Map<String, String> shardHashes,
  }) async {
    generationValue = generation;
    this.shardHashes = Map<String, String>.from(shardHashes);
  }
}

class MemoryJournal implements DownloadJournalPort {
  DownloadJournal? _current;
  DownloadJournalPhase? lastPhase;
  int staged = 0;
  int discarded = 0;

  DownloadJournal? get current => _current;

  @override
  Future<DownloadJournal?> pending() async => _current;

  @override
  Future<void> stage(DownloadJournal journal) async {
    staged++;
    lastPhase = DownloadJournalPhase.staged;
    _current = DownloadJournal(
      batchId: journal.batchId,
      generation: journal.generation,
      manifestHash: journal.manifestHash,
      phase: DownloadJournalPhase.staged,
      appliedShardHashes: Map<String, String>.from(journal.appliedShardHashes),
      entries: const <JournalEntry>[],
    );
  }

  @override
  Future<void> setPhase(DownloadJournalPhase phase) async {
    lastPhase = phase;
    final current = _current;
    if (current == null) return;
    _current = DownloadJournal(
      batchId: current.batchId,
      generation: current.generation,
      manifestHash: current.manifestHash,
      phase: phase,
      appliedShardHashes: Map<String, String>.from(current.appliedShardHashes),
      entries: List<JournalEntry>.from(current.entries),
    );
  }

  @override
  Future<void> addEntry(JournalEntry entry) async {
    final current = _current;
    if (current == null) return;
    _current = DownloadJournal(
      batchId: current.batchId,
      generation: current.generation,
      manifestHash: current.manifestHash,
      phase: current.phase,
      appliedShardHashes: Map<String, String>.from(current.appliedShardHashes),
      entries: <JournalEntry>[...current.entries, entry],
    );
  }

  @override
  Future<void> markApplied() async {
    await setPhase(DownloadJournalPhase.committed);
  }

  @override
  Future<void> discard() async {
    discarded++;
    _current = null;
  }
}

class CountingSuppression implements DownloadWatcherSuppression {
  int depth = 0;
  int acquisitions = 0;
  int releases = 0;

  @override
  Future<void> acquire() async {
    acquisitions++;
    depth++;
  }

  @override
  Future<void> release() async {
    releases++;
    depth--;
  }
}

class MemoryKeyGate implements DownloadKeyGate {
  const MemoryKeyGate(this.material);

  final DownloadKeyMaterial material;

  @override
  Future<DownloadKeyMaterial> require() async => material;
}

class DownloadHarness {
  DownloadHarness({
    required this.engine,
    required this.target,
    required this.metadata,
    required this.journal,
    required this.suppression,
    required this.transport,
    required this.keyMaterial,
  });

  final SyncDownloadEngine engine;
  final MemoryTarget target;
  final MemoryMetadata metadata;
  final MemoryJournal journal;
  final CountingSuppression suppression;
  final FakeRemoteTransport transport;
  final DownloadKeyMaterial keyMaterial;
}

DownloadHarness harnessFor(
  DownloadFixture fixture, {
  int? failAtWrite,
  CountingSuppression? suppression,
}) {
  final watcher = suppression ?? CountingSuppression();
  return harnessWithPorts(
    fixture,
    target: MemoryTarget(failAtWrite: failAtWrite, suppression: watcher),
    metadata: MemoryMetadata(),
    journal: MemoryJournal(),
    suppression: watcher,
  );
}

DownloadHarness harnessWithPorts(
  DownloadFixture fixture, {
  required MemoryTarget target,
  required MemoryMetadata metadata,
  required MemoryJournal journal,
  required CountingSuppression suppression,
}) {
  final applier = RecordApplier(
    journal: journal,
    target: target,
    metadata: metadata,
    suppression: suppression,
  );
  final engine = SyncDownloadEngine(
    transport: fixture.transport,
    integrity: const IntegrityValidator(),
    encryption: fixture.encryption,
    keyGate: MemoryKeyGate(fixture.keyMaterial),
    metadata: metadata,
    applier: applier,
  );
  return DownloadHarness(
    engine: engine,
    target: target,
    metadata: metadata,
    journal: journal,
    suppression: suppression,
    transport: fixture.transport,
    keyMaterial: fixture.keyMaterial,
  );
}

class DownloadFixture {
  DownloadFixture({
    required this.transport,
    required this.encryption,
    required this.keyMaterial,
    required this.manifest,
    required this.records,
  });

  final FakeRemoteTransport transport;
  final EncryptionService encryption;
  final DownloadKeyMaterial keyMaterial;
  final BackupManifest manifest;
  final List<RecordEnvelope> records;
}

Future<DownloadFixture> buildFixture({
  required int generation,
  required List<RecordEnvelope> records,
  String? corruptShardPath,
  String deviceTag = fixtureDeviceTag,
}) async {
  final backend = FakeCryptoBackend();
  final encryption = EncryptionService(backend: backend);
  final integrity = const IntegrityValidator();

  final indexPayload = <String, Object?>{
    'format': DownloadBlobFormat.indexFormat,
    'formatVersion': DownloadBlobFormat.formatVersion,
    'module': fixtureModule,
    'schemaVersion': 1,
    'createdAt': '2026-01-01T00:00:00.000Z',
    'records': <Object?>[
      for (final record in records)
        <String, Object?>{
          'id': record.id,
          'box': record.box,
          'rev': record.rev,
          'hash': record.hash,
          'shard': fixtureShardId,
        },
    ],
  };
  final shardPayload = <String, Object?>{
    'format': DownloadBlobFormat.shardFormat,
    'formatVersion': DownloadBlobFormat.formatVersion,
    'module': fixtureModule,
    'schemaVersion': 1,
    'privacyPolicyId': 'fixture-policy',
    'createdAt': '2026-01-01T00:00:00.000Z',
    'shard': fixtureShardId,
    'recordCount': records.length,
    'records': <Object?>[for (final record in records) record.toMap()],
    'exclusions': <String, Object?>{},
  };

  Future<RemoteBlobSnapshot> encryptBlob({
    required String path,
    required Map<String, Object?> payload,
    required RemoteRequestPriority priority,
    bool corrupt = false,
  }) async {
    final plain = Uint8List.fromList(
      utf8.encode(CanonicalJson.encode(payload)),
    );
    final cipher = await encryption.encryptFile(
      plaintext: plain,
      keyring: Keyring.fromMap(_fixtureKeyringMap()),
      masterKey: fixtureMasterKey,
      canonicalPath: 'lifeos/$path',
      formatVersion: DownloadBlobFormat.formatVersion,
      keyId: fixtureKeyId,
    );
    final declared = await integrity.sha256Hex(cipher);
    final stored = corrupt
        ? Uint8List.fromList(<int>[...cipher, 0xff])
        : cipher;
    return RemoteBlobSnapshot(
      sha: declared,
      bytes: stored,
      encoding: priority.wire,
    );
  }

  final indexBlob = await encryptBlob(
    path: fixtureIndexPath,
    payload: indexPayload,
    priority: RemoteRequestPriority.metadata,
  );
  final shardBlob = await encryptBlob(
    path: fixtureShardPath,
    payload: shardPayload,
    priority: RemoteRequestPriority.media,
    corrupt: corruptShardPath == fixtureShardPath,
  );

  final shardRef = ManifestShardRef(
    id: fixtureShardId,
    path: fixtureShardPath,
    bytes:
        shardBlob.bytes.length - (corruptShardPath == fixtureShardPath ? 1 : 0),
    sha256: shardBlob.sha,
    recordCount: records.length,
  );
  final moduleRef = ManifestModuleRef(
    name: fixtureModule,
    schemaVersion: 1,
    recordCount: records.length,
    tombstoneCount: 0,
    shards: <ManifestShardRef>[shardRef],
    indexPath: fixtureIndexPath,
    indexSha256: indexBlob.sha,
    indexBytes: indexBlob.bytes.length,
    lastChangedGeneration: generation,
    privacyPolicyId: 'fixture-policy',
  );
  final manifest = BackupManifest.build(
    appVersion: '1.0.0-fixture',
    schemaEpoch: 1,
    shardEpoch: 1,
    backupId: 'fixture-backup-01',
    deviceTag: deviceTag,
    createdAt: '2026-01-01T00:00:00.000Z',
    updatedAt: '2026-01-01T01:00:00.000Z',
    generation: generation,
    parentGeneration: generation - 1,
    commitSha: 'c' * 40,
    parentCommitSha: 'd' * 40,
    encryption: _fixtureKeyringMap(),
    modules: <String, ManifestModuleRef>{fixtureModule: moduleRef},
    media: <String, Object?>{
      'count': 0,
      'totalBytes': 0,
      'indexPath': 'media/index.json.enc',
    },
    checkpoints: <String, Object?>{},
    gc: <String, Object?>{},
    idRegistry: <String, Object?>{},
  );

  final blobs = <String, RemoteBlobSnapshot>{
    indexBlob.sha: indexBlob,
    shardBlob.sha: shardBlob,
  };
  return DownloadFixture(
    transport: FakeRemoteTransport(
      manifestBytes: manifest.toBytes(),
      blobs: blobs,
    ),
    encryption: encryption,
    keyMaterial: DownloadKeyMaterial(
      keyId: fixtureKeyId,
      decryptor: fixtureMasterKey,
    ),
    manifest: manifest,
    records: records,
  );
}
