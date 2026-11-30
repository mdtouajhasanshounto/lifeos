/// Phase 9 — plaintext manifest model and fail-closed integrity checks.
///
/// The manifest contains no user payload and no secret. It is still verified
/// end-to-end: its canonical hash is pinned inside itself, every shard hash is
/// recomputed from the encrypted bytes, and record counts must agree. Nothing
/// here decrypts data or performs I/O.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' as crypto;

import '../security/key_store.dart';
import '../serialization/canonical_json.dart';
import '../sync_status.dart';

abstract final class BackupManifestFormat {
  static const String format = 'lifeos.backup';
  static const int formatVersion = 1;
  static const int minReaderVersion = 1;
  static const String branch = 'main';
  static const String baseDir = 'lifeos';
  static const String shardPrefix = 'data';
  static const int maxModules = 32;
  static const int maxShardsPerModule = 128;
  static const int maxManifestBytes = 48 * 1024;
}

final RegExp _sha256Pattern = RegExp(r'^[0-9a-f]{64}$');
final RegExp _modulePattern = RegExp(r'^[a-z0-9_]+$');
final RegExp _shardIdPattern = RegExp(r'^shard-[0-9]{2}$');

int? _int(Object? value) => value is num ? value.toInt() : null;
String? _str(Object? value) =>
    value is String && value.isNotEmpty ? value : null;

bool _isSha256(Object? value) =>
    value is String && _sha256Pattern.hasMatch(value);

bool _isSafeRelativePath(Object? value) {
  if (value is! String || value.isEmpty || value.startsWith('/')) return false;
  final segments = value.split('/');
  if (segments.any((part) => part.isEmpty || part == '.' || part == '..')) {
    return false;
  }
  return value.codeUnits.every((unit) => unit > 31 && unit != 127);
}

String _requireSha(Object? value, String field) {
  if (!_isSha256(value)) {
    throw SyncException(
      SyncErrorCodes.integrityFailed,
      'Manifest field $field is not a sha256 digest.',
    );
  }
  return value! as String;
}

class ManifestShardRef {
  const ManifestShardRef({
    required this.id,
    required this.path,
    required this.bytes,
    required this.sha256,
    required this.recordCount,
  });

  final String id;
  final String path;
  final int bytes;
  final String sha256;
  final int recordCount;

  Map<String, Object?> toMap() => <String, Object?>{
    'id': id,
    'path': path,
    'bytes': bytes,
    'sha256': sha256,
    'recordCount': recordCount,
  };

  factory ManifestShardRef.fromMap(Object? raw) {
    if (raw is! Map) {
      throw const SyncException(
        SyncErrorCodes.integrityFailed,
        'Manifest shard entry is malformed.',
      );
    }
    final id = _str(raw['id']);
    final path = raw['path'];
    final bytes = _int(raw['bytes']);
    final count = _int(raw['recordCount']);
    if (id == null || !_shardIdPattern.hasMatch(id)) {
      throw const SyncException(
        SyncErrorCodes.integrityFailed,
        'Manifest shard id is invalid.',
      );
    }
    if (!_isSafeRelativePath(path) || bytes == null || bytes < 0) {
      throw const SyncException(
        SyncErrorCodes.integrityFailed,
        'Manifest shard path/bytes are invalid.',
      );
    }
    if (count == null || count < 0) {
      throw const SyncException(
        SyncErrorCodes.integrityFailed,
        'Manifest shard recordCount is invalid.',
      );
    }
    return ManifestShardRef(
      id: id,
      path: path as String,
      bytes: bytes,
      sha256: _requireSha(raw['sha256'], 'shard.sha256'),
      recordCount: count,
    );
  }
}

class ManifestModuleRef {
  const ManifestModuleRef({
    required this.name,
    required this.schemaVersion,
    required this.recordCount,
    required this.tombstoneCount,
    required this.shards,
    required this.indexPath,
    required this.indexSha256,
    required this.indexBytes,
    required this.lastChangedGeneration,
    required this.privacyPolicyId,
  });

  final String name;
  final int schemaVersion;
  final int recordCount;
  final int tombstoneCount;
  final List<ManifestShardRef> shards;
  final String indexPath;
  final String indexSha256;
  final int indexBytes;
  final int lastChangedGeneration;
  final String privacyPolicyId;

  int get shardCount => shards.length;

  Map<String, Object?> toMap() => <String, Object?>{
    'schemaVersion': schemaVersion,
    'recordCount': recordCount,
    'tombstoneCount': tombstoneCount,
    'shardCount': shardCount,
    'shards': [for (final shard in shards) shard.toMap()],
    'index': <String, Object?>{
      'path': indexPath,
      'sha256': indexSha256,
      'bytes': indexBytes,
    },
    'lastChangedGeneration': lastChangedGeneration,
    'privacyPolicyId': privacyPolicyId,
  };

  factory ManifestModuleRef.fromMap(String name, Object? raw) {
    if (!_modulePattern.hasMatch(name) || raw is! Map) {
      throw const SyncException(
        SyncErrorCodes.integrityFailed,
        'Manifest module entry is malformed.',
      );
    }
    final schema = _int(raw['schemaVersion']);
    final count = _int(raw['recordCount']);
    final tombstones = _int(raw['tombstoneCount']);
    final changed = _int(raw['lastChangedGeneration']);
    final policy = _str(raw['privacyPolicyId']);
    final rawShards = raw['shards'];
    final index = raw['index'];
    if (schema == null ||
        schema < 1 ||
        count == null ||
        count < 0 ||
        tombstones == null ||
        tombstones < 0 ||
        changed == null ||
        changed < 0 ||
        policy == null ||
        rawShards is! List ||
        rawShards.length > BackupManifestFormat.maxShardsPerModule ||
        index is! Map) {
      throw const SyncException(
        SyncErrorCodes.integrityFailed,
        'Manifest module fields are invalid.',
      );
    }
    final indexBytes = _int(index['bytes']);
    if (!_isSafeRelativePath(index['path']) ||
        indexBytes == null ||
        indexBytes < 0) {
      throw const SyncException(
        SyncErrorCodes.integrityFailed,
        'Manifest index entry is invalid.',
      );
    }
    final shards = [
      for (final shard in rawShards) ManifestShardRef.fromMap(shard),
    ];
    final declaredShardCount = _int(raw['shardCount']);
    if (declaredShardCount != shards.length) {
      throw const SyncException(
        SyncErrorCodes.integrityFailed,
        'Manifest shardCount does not match the shard list.',
      );
    }
    if (shards.fold<int>(0, (sum, shard) => sum + shard.recordCount) != count) {
      throw const SyncException(
        SyncErrorCodes.integrityFailed,
        'Manifest record counts do not match shard counts.',
      );
    }
    return ManifestModuleRef(
      name: name,
      schemaVersion: schema,
      recordCount: count,
      tombstoneCount: tombstones,
      shards: List<ManifestShardRef>.unmodifiable(shards),
      indexPath: index['path']! as String,
      indexSha256: _requireSha(index['sha256'], 'index.sha256'),
      indexBytes: indexBytes,
      lastChangedGeneration: changed,
      privacyPolicyId: policy,
    );
  }
}

/// A validated plaintext manifest. [integritySha256] covers every field except
/// the integrity object itself.
class BackupManifest {
  const BackupManifest({
    required this.appVersion,
    required this.schemaEpoch,
    required this.shardEpoch,
    required this.backupId,
    required this.deviceTag,
    required this.createdAt,
    required this.updatedAt,
    required this.generation,
    required this.parentGeneration,
    required this.commitSha,
    required this.parentCommitSha,
    required this.encryption,
    required this.modules,
    required this.media,
    required this.checkpoints,
    required this.gc,
    required this.idRegistry,
    required this.integritySha256,
  }) : assert(generation > parentGeneration);

  final String appVersion;
  final int schemaEpoch;
  final int shardEpoch;
  final String backupId;
  final String deviceTag;
  final String createdAt;
  final String updatedAt;
  final int generation;
  final int parentGeneration;
  final String commitSha;
  final String parentCommitSha;
  final Map<String, Object?> encryption;
  final Map<String, ManifestModuleRef> modules;
  final Map<String, Object?> media;
  final Map<String, Object?> checkpoints;
  final Map<String, Object?> gc;
  final Map<String, Object?> idRegistry;
  final String integritySha256;

  /// Builds a manifest and pins its own canonical hash. [commitSha] is the last
  /// known ref sha: a commit cannot contain its own future hash.
  factory BackupManifest.build({
    required String appVersion,
    required int schemaEpoch,
    required int shardEpoch,
    required String backupId,
    required String deviceTag,
    required String createdAt,
    required String updatedAt,
    required int generation,
    required int parentGeneration,
    required String commitSha,
    required String parentCommitSha,
    required Map<String, Object?> encryption,
    required Map<String, ManifestModuleRef> modules,
    required Map<String, Object?> media,
    required Map<String, Object?> checkpoints,
    required Map<String, Object?> gc,
    required Map<String, Object?> idRegistry,
  }) {
    String hashOf(Map<String, ManifestModuleRef> moduleMap) =>
        CanonicalJson.hashHex(
          _mapWithoutIntegrity(
            appVersion: appVersion,
            schemaEpoch: schemaEpoch,
            shardEpoch: shardEpoch,
            backupId: backupId,
            deviceTag: deviceTag,
            createdAt: createdAt,
            updatedAt: updatedAt,
            generation: generation,
            parentGeneration: parentGeneration,
            commitSha: commitSha,
            parentCommitSha: parentCommitSha,
            encryption: encryption,
            modules: moduleMap,
            media: media,
            checkpoints: checkpoints,
            gc: gc,
            idRegistry: idRegistry,
          ),
        );
    final hash = hashOf(modules);
    return BackupManifest(
      appVersion: appVersion,
      schemaEpoch: schemaEpoch,
      shardEpoch: shardEpoch,
      backupId: backupId,
      deviceTag: deviceTag,
      createdAt: createdAt,
      updatedAt: updatedAt,
      generation: generation,
      parentGeneration: parentGeneration,
      commitSha: commitSha,
      parentCommitSha: parentCommitSha,
      encryption: encryption,
      modules: modules,
      media: media,
      checkpoints: checkpoints,
      gc: gc,
      idRegistry: idRegistry,
      integritySha256: hash,
    );
  }

  Map<String, Object?> toMap({bool includeIntegrity = true}) {
    final body = _mapWithoutIntegrity(
      appVersion: appVersion,
      schemaEpoch: schemaEpoch,
      shardEpoch: shardEpoch,
      backupId: backupId,
      deviceTag: deviceTag,
      createdAt: createdAt,
      updatedAt: updatedAt,
      generation: generation,
      parentGeneration: parentGeneration,
      commitSha: commitSha,
      parentCommitSha: parentCommitSha,
      encryption: encryption,
      modules: modules,
      media: media,
      checkpoints: checkpoints,
      gc: gc,
      idRegistry: idRegistry,
    );
    if (includeIntegrity) {
      body['integrity'] = <String, Object?>{'manifestSha256': integritySha256};
    }
    return body;
  }

  Uint8List toBytes() =>
      Uint8List.fromList(utf8.encode(CanonicalJson.encode(toMap())));

  factory BackupManifest.fromBytes(Uint8List bytes) {
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw const SyncException(
        SyncErrorCodes.integrityFailed,
        'Manifest is not valid UTF-8 JSON.',
      );
    }
    return BackupManifest.fromMap(decoded);
  }

  factory BackupManifest.fromMap(Object? raw) {
    if (raw is! Map) {
      throw const SyncException(
        SyncErrorCodes.integrityFailed,
        'Manifest is not an object.',
      );
    }
    if (raw['format'] != BackupManifestFormat.format ||
        _int(raw['formatVersion']) != BackupManifestFormat.formatVersion) {
      throw const SyncException(
        SyncErrorCodes.unsupportedSchema,
        'Unsupported backup manifest format/version.',
      );
    }
    final minReader = _int(raw['minReaderVersion']);
    if (minReader == null ||
        minReader > BackupManifestFormat.minReaderVersion) {
      throw const SyncException(
        SyncErrorCodes.schemaIncompatible,
        'Manifest requires a newer reader.',
      );
    }
    final appVersion = _str(raw['appVersion']);
    final backupId = _str(raw['backupId']);
    final deviceTag = _str(raw['deviceTag']);
    final createdAt = _str(raw['createdAt']);
    final updatedAt = _str(raw['updatedAt']);
    final schemaEpoch = _int(raw['schemaEpoch']);
    final shardEpoch = _int(raw['shardEpoch']);
    final generation = _int(raw['generation']);
    final parentGeneration = _int(raw['parentGeneration']);
    if (appVersion == null ||
        backupId == null ||
        backupId.length < 8 ||
        backupId.length > 64 ||
        deviceTag == null ||
        deviceTag.length != 8 ||
        createdAt == null ||
        updatedAt == null ||
        schemaEpoch == null ||
        schemaEpoch < 1 ||
        shardEpoch == null ||
        shardEpoch < 1 ||
        generation == null ||
        generation < 1 ||
        parentGeneration == null ||
        parentGeneration < 0 ||
        generation <= parentGeneration ||
        DateTime.tryParse(createdAt) == null ||
        DateTime.tryParse(updatedAt) == null) {
      throw const SyncException(
        SyncErrorCodes.integrityFailed,
        'Manifest identity/generation fields are invalid.',
      );
    }
    if (raw['branch'] != BackupManifestFormat.branch ||
        raw['baseDir'] != BackupManifestFormat.baseDir) {
      throw const SyncException(
        SyncErrorCodes.integrityFailed,
        'Manifest branch/baseDir are invalid.',
      );
    }
    final commit = raw['commit'];
    if (commit is! Map) {
      throw const SyncException(
        SyncErrorCodes.integrityFailed,
        'Manifest commit section is missing.',
      );
    }
    final commitSha = _str(commit['sha']);
    final parentCommitSha = _str(commit['parentSha']);
    if (commitSha == null ||
        parentCommitSha == null ||
        !RegExp(r'^[0-9a-f]{40,64}$').hasMatch(commitSha) ||
        !RegExp(r'^[0-9a-f]{40,64}$').hasMatch(parentCommitSha)) {
      throw const SyncException(
        SyncErrorCodes.integrityFailed,
        'Manifest commit shas are invalid.',
      );
    }
    final encryption = raw['encryption'];
    if (encryption is! Map) {
      throw const SyncException(
        SyncErrorCodes.integrityFailed,
        'Manifest encryption section is missing.',
      );
    }
    // Validates alg, envelope version, KDF pinning and keyId without secrets.
    Keyring.fromMap(encryption);
    final rawModules = raw['modules'];
    if (rawModules is! Map ||
        rawModules.isEmpty ||
        rawModules.length > BackupManifestFormat.maxModules) {
      throw const SyncException(
        SyncErrorCodes.integrityFailed,
        'Manifest modules are missing or too large.',
      );
    }
    final modules = <String, ManifestModuleRef>{
      for (final entry in rawModules.entries)
        entry.key.toString(): ManifestModuleRef.fromMap(
          entry.key.toString(),
          entry.value,
        ),
    };
    final media = raw['media'];
    final checkpoints = raw['checkpoints'];
    final gc = raw['gc'];
    final idRegistry = raw['idRegistry'];
    final integrity = raw['integrity'];
    if (media is! Map ||
        checkpoints is! Map ||
        gc is! Map ||
        idRegistry is! Map ||
        integrity is! Map) {
      throw const SyncException(
        SyncErrorCodes.integrityFailed,
        'Manifest required sections are missing.',
      );
    }
    final integritySha = _requireSha(
      integrity['manifestSha256'],
      'integrity.manifestSha256',
    );
    final manifest = BackupManifest(
      appVersion: appVersion,
      schemaEpoch: schemaEpoch,
      shardEpoch: shardEpoch,
      backupId: backupId,
      deviceTag: deviceTag,
      createdAt: createdAt,
      updatedAt: updatedAt,
      generation: generation,
      parentGeneration: parentGeneration,
      commitSha: commitSha,
      parentCommitSha: parentCommitSha,
      encryption: Map<String, Object?>.from(encryption),
      modules: modules,
      media: Map<String, Object?>.from(media),
      checkpoints: Map<String, Object?>.from(checkpoints),
      gc: Map<String, Object?>.from(gc),
      idRegistry: Map<String, Object?>.from(idRegistry),
      integritySha256: integritySha,
    );
    final computed = CanonicalJson.hashHex(
      manifest.toMap(includeIntegrity: false),
    );
    if (computed != integritySha) {
      throw const SyncException(
        SyncErrorCodes.integrityFailed,
        'Manifest hash does not match its canonical content.',
      );
    }
    return manifest;
  }

  static Map<String, Object?> _mapWithoutIntegrity({
    required String appVersion,
    required int schemaEpoch,
    required int shardEpoch,
    required String backupId,
    required String deviceTag,
    required String createdAt,
    required String updatedAt,
    required int generation,
    required int parentGeneration,
    required String commitSha,
    required String parentCommitSha,
    required Map<String, Object?> encryption,
    required Map<String, ManifestModuleRef> modules,
    required Map<String, Object?> media,
    required Map<String, Object?> checkpoints,
    required Map<String, Object?> gc,
    required Map<String, Object?> idRegistry,
  }) {
    final names = modules.keys.toList()..sort();
    return <String, Object?>{
      'format': BackupManifestFormat.format,
      'formatVersion': BackupManifestFormat.formatVersion,
      'minReaderVersion': BackupManifestFormat.minReaderVersion,
      'appVersion': appVersion,
      'schemaEpoch': schemaEpoch,
      'shardEpoch': shardEpoch,
      'backupId': backupId,
      'deviceTag': deviceTag,
      'branch': BackupManifestFormat.branch,
      'baseDir': BackupManifestFormat.baseDir,
      'createdAt': createdAt,
      'updatedAt': updatedAt,
      'generation': generation,
      'parentGeneration': parentGeneration,
      'commit': <String, Object?>{
        'sha': commitSha,
        'parentSha': parentCommitSha,
      },
      'encryption': encryption,
      'modules': <String, Object?>{
        for (final name in names) name: modules[name]!.toMap(),
      },
      'media': media,
      'checkpoints': checkpoints,
      'gc': gc,
      'idRegistry': idRegistry,
    };
  }
}

/// Structural result only: never contains paths, payload bytes or secrets.
class ManifestVerification {
  const ManifestVerification({
    required this.ok,
    required this.failures,
    required this.moduleCount,
    required this.shardCount,
    required this.recordCount,
    required this.verifiedBytes,
  });

  final bool ok;
  final List<String> failures;
  final int moduleCount;
  final int shardCount;
  final int recordCount;
  final int verifiedBytes;

  Map<String, Object?> toSafeMap() => <String, Object?>{
    'ok': ok,
    'failures': failures,
    'modules': moduleCount,
    'shards': shardCount,
    'records': recordCount,
    'bytes': verifiedBytes,
  };
}

/// Pure verifier. [blobs] maps relative manifest paths to encrypted bytes.
class IntegrityValidator {
  const IntegrityValidator();

  BackupManifest parse(Uint8List bytes) => BackupManifest.fromBytes(bytes);

  /// Recomputes the manifest hash and every shard/index blob hash. Any missing
  /// or mismatching blob makes the whole verification fail closed.
  Future<ManifestVerification> verify({
    required BackupManifest manifest,
    required Uint8List manifestBytes,
    required Map<String, Uint8List> blobs,
  }) async {
    final failures = <String>[];
    final computed = CanonicalJson.hashHex(
      manifest.toMap(includeIntegrity: false),
    );
    if (computed != manifest.integritySha256) {
      failures.add('manifest_hash_mismatch');
    }
    if (!_bytesEqual(manifestBytes, manifest.toBytes())) {
      failures.add('manifest_bytes_mismatch');
    }

    var shardCount = 0;
    var recordCount = 0;
    var verifiedBytes = 0;
    for (final module in manifest.modules.values) {
      final allPaths = <String>[
        ...module.shards.map((shard) => shard.path),
        module.indexPath,
      ];
      for (final path in allPaths) {
        final bytes = blobs[path];
        if (bytes == null) {
          failures.add('missing_blob');
          continue;
        }
        final digest = await sha256Hex(bytes);
        final expected = path == module.indexPath
            ? module.indexSha256
            : module.shards.firstWhere((shard) => shard.path == path).sha256;
        final declaredBytes = path == module.indexPath
            ? module.indexBytes
            : module.shards.firstWhere((shard) => shard.path == path).bytes;
        if (digest != expected) failures.add('blob_hash_mismatch');
        if (bytes.length != declaredBytes) failures.add('blob_bytes_mismatch');
        verifiedBytes += bytes.length;
      }
      shardCount += module.shardCount;
      recordCount += module.recordCount;
    }

    return ManifestVerification(
      ok: failures.isEmpty,
      failures: List<String>.unmodifiable(failures),
      moduleCount: manifest.modules.length,
      shardCount: shardCount,
      recordCount: recordCount,
      verifiedBytes: verifiedBytes,
    );
  }

  Future<String> sha256Hex(List<int> bytes) async {
    final digest = await crypto.Sha256().hash(bytes);
    return _hex(digest.bytes);
  }

  static String _hex(List<int> bytes) =>
      bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

  static bool _bytesEqual(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
