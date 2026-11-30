library;

import 'dart:convert';
import 'dart:typed_data';

import '../../../services/hash.dart' show Sha256;
import '../sync_status.dart';

/// Threat model note: snapshot metadata never contains key material, personal
/// data values, canonical record bodies, or raw paths outside the snapshot root.
/// Error codes are reused from [SyncErrorCodes].

/// Metadata captured before a destructive restore. It is safe to include in a
/// log message because it contains counts and digests only.
class SafetySnapshotSummary {
  const SafetySnapshotSummary({
    required this.snapshotId,
    required this.entryCount,
    required this.sha256,
  });

  final String snapshotId;
  final int entryCount;
  final String sha256;

  Map<String, Object?> toDebugJson() => <String, Object?>{
    'snapshotId': snapshotId,
    'entryCount': entryCount,
    'sha256': sha256,
  };

  @override
  String toString() => 'SafetySnapshotSummary(${jsonEncode(toDebugJson())})';
}

/// Encrypted safety snapshot of the exact files a restore may change.
class SafetySnapshot {
  const SafetySnapshot._({
    required this.snapshotId,
    required this.encryptedPayload,
    required this.summary,
  });

  /// Rebuilds a snapshot from a durable journal record during startup recovery.
  factory SafetySnapshot.forRecovery({
    required String snapshotId,
    required Uint8List encryptedPayload,
    required SafetySnapshotSummary summary,
  }) => SafetySnapshot._(
    snapshotId: snapshotId,
    encryptedPayload: encryptedPayload,
    summary: summary,
  );

  final String snapshotId;
  final Uint8List encryptedPayload;
  final SafetySnapshotSummary summary;
}

/// Result of a safety snapshot verification.
class SafetySnapshotVerification {
  const SafetySnapshotVerification({
    required this.valid,
    required this.restoredEntryCount,
    required this.reasonCode,
  });

  final bool valid;
  final int restoredEntryCount;
  final String? reasonCode;
}

/// Stable file record embedded only in the encrypted snapshot payload.
class _SafetySnapshotEntry {
  const _SafetySnapshotEntry({
    required this.canonicalPath,
    required this.sha256,
    required this.bytes,
  });

  final String canonicalPath;
  final String sha256;
  final Uint8List bytes;

  Map<String, Object?> toJson() => <String, Object?>{
    'canonicalPath': canonicalPath,
    'sha256': sha256,
    'bytes': base64Encode(bytes),
  };

  static _SafetySnapshotEntry? fromJson(Object? value) {
    if (value is! Map<Object?, Object?>) {
      return null;
    }
    final canonicalPath = value['canonicalPath'];
    final sha256 = value['sha256'];
    final encodedBytes = value['bytes'];
    if (canonicalPath is! String || canonicalPath.isEmpty) {
      return null;
    }
    if (sha256 is! String || sha256.isEmpty) {
      return null;
    }
    if (encodedBytes is! String) {
      return null;
    }
    try {
      final bytes = base64Decode(encodedBytes);
      return _SafetySnapshotEntry(
        canonicalPath: canonicalPath,
        sha256: sha256,
        bytes: bytes,
      );
    } on FormatException {
      return null;
    }
  }
}

/// Reads and writes the exact files a restore may change.
abstract interface class SafetySnapshotFileStore {
  Future<Map<String, Uint8List>> readAll(List<String> canonicalPaths);

  Future<void> writeAll(Map<String, Uint8List> contents);
}

/// In-memory file store for fixtures and tests. It never touches real storage.
class InMemorySafetySnapshotFileStore implements SafetySnapshotFileStore {
  InMemorySafetySnapshotFileStore([Map<String, Uint8List>? seed]) {
    if (seed != null) {
      _files.addAll(seed);
    }
  }

  final Map<String, Uint8List> _files = <String, Uint8List>{};

  Map<String, Uint8List> get files => Map<String, Uint8List>.unmodifiable(
    _files.map(
      (key, value) =>
          MapEntry<String, Uint8List>(key, Uint8List.fromList(value)),
    ),
  );

  @override
  Future<Map<String, Uint8List>> readAll(List<String> canonicalPaths) async {
    final result = <String, Uint8List>{};
    for (final path in canonicalPaths) {
      final bytes = _files[path];
      if (bytes != null) {
        result[path] = Uint8List.fromList(bytes);
      }
    }
    return result;
  }

  @override
  Future<void> writeAll(Map<String, Uint8List> contents) async {
    for (final entry in contents.entries) {
      _files[entry.key] = Uint8List.fromList(entry.value);
    }
  }
}

/// Creates and verifies encrypted, byte-exact safety snapshots.
class SafetySnapshotService {
  SafetySnapshotService({
    required this.fileStore,
    required this.encryptBytes,
    required this.decryptBytes,
  });

  final SafetySnapshotFileStore fileStore;

  /// Platform adapters own codec details. They must not log key material.
  final Future<Uint8List> Function(Uint8List plaintext) encryptBytes;
  final Future<Uint8List?> Function(Uint8List ciphertext) decryptBytes;

  Future<SafetySnapshot> capture({
    required String snapshotId,
    required List<String> canonicalPaths,
  }) async {
    if (snapshotId.isEmpty || canonicalPaths.isEmpty) {
      throw const SyncException(
        SyncErrorCodes.invalidState,
        'snapshot id and paths are required',
      );
    }
    final uniquePaths = <String>{...canonicalPaths};
    final sortedPaths = uniquePaths.toList()..sort();
    final existing = await fileStore.readAll(sortedPaths);
    final entries = <_SafetySnapshotEntry>[];
    for (final path in sortedPaths) {
      final bytes = existing[path];
      if (bytes == null) {
        continue;
      }
      final copy = Uint8List.fromList(bytes);
      entries.add(
        _SafetySnapshotEntry(
          canonicalPath: path,
          sha256: _sha256Hex(copy),
          bytes: copy,
        ),
      );
    }
    final payloadJson = <String, Object?>{
      'version': 1,
      'snapshotId': snapshotId,
      'entries': entries.map((entry) => entry.toJson()).toList(),
    };
    final plaintext = utf8.encode(jsonEncode(payloadJson));
    final ciphertext = await encryptBytes(Uint8List.fromList(plaintext));
    if (ciphertext.isEmpty) {
      throw const SyncException(
        SyncErrorCodes.invalidState,
        'snapshot encryption produced empty output',
      );
    }
    return SafetySnapshot._(
      snapshotId: snapshotId,
      encryptedPayload: Uint8List.fromList(ciphertext),
      summary: SafetySnapshotSummary(
        snapshotId: snapshotId,
        entryCount: entries.length,
        sha256: _sha256Hex(ciphertext),
      ),
    );
  }

  Future<SafetySnapshotVerification> verify(SafetySnapshot snapshot) async {
    final decrypted = await decryptBytes(snapshot.encryptedPayload);
    if (decrypted == null) {
      return const SafetySnapshotVerification(
        valid: false,
        restoredEntryCount: 0,
        reasonCode: SyncErrorCodes.snapshotVerificationFailed,
      );
    }
    if (_sha256Hex(snapshot.encryptedPayload) != snapshot.summary.sha256) {
      return const SafetySnapshotVerification(
        valid: false,
        restoredEntryCount: 0,
        reasonCode: SyncErrorCodes.snapshotVerificationFailed,
      );
    }
    final entries = _decodeEntries(decrypted, snapshot.snapshotId);
    if (entries == null) {
      return const SafetySnapshotVerification(
        valid: false,
        restoredEntryCount: 0,
        reasonCode: SyncErrorCodes.snapshotVerificationFailed,
      );
    }
    if (entries.length != snapshot.summary.entryCount) {
      return const SafetySnapshotVerification(
        valid: false,
        restoredEntryCount: 0,
        reasonCode: SyncErrorCodes.snapshotVerificationFailed,
      );
    }
    for (final entry in entries) {
      if (_sha256Hex(entry.bytes) != entry.sha256) {
        return const SafetySnapshotVerification(
          valid: false,
          restoredEntryCount: 0,
          reasonCode: SyncErrorCodes.snapshotVerificationFailed,
        );
      }
    }
    return SafetySnapshotVerification(
      valid: true,
      restoredEntryCount: entries.length,
      reasonCode: null,
    );
  }

  Future<void> rollback(SafetySnapshot snapshot) async {
    final decrypted = await decryptBytes(snapshot.encryptedPayload);
    if (decrypted == null) {
      throw const SyncException(
        SyncErrorCodes.partialWrite,
        'snapshot could not be decrypted for rollback',
      );
    }
    if (_sha256Hex(snapshot.encryptedPayload) != snapshot.summary.sha256) {
      throw const SyncException(
        SyncErrorCodes.partialWrite,
        'snapshot digest mismatch',
      );
    }
    final entries = _decodeEntries(decrypted, snapshot.snapshotId);
    if (entries == null || entries.length != snapshot.summary.entryCount) {
      throw const SyncException(
        SyncErrorCodes.partialWrite,
        'snapshot manifest is invalid',
      );
    }
    final restored = <String, Uint8List>{};
    for (final entry in entries) {
      if (_sha256Hex(entry.bytes) != entry.sha256) {
        throw const SyncException(
          SyncErrorCodes.partialWrite,
          'snapshot entry digest mismatch',
        );
      }
      restored[entry.canonicalPath] = entry.bytes;
    }
    await fileStore.writeAll(restored);
  }

  List<_SafetySnapshotEntry>? _decodeEntries(
    Uint8List plaintext,
    String expectedSnapshotId,
  ) {
    try {
      final decoded = jsonDecode(utf8.decode(plaintext));
      if (decoded is! Map<Object?, Object?> ||
          decoded['version'] != 1 ||
          decoded['snapshotId'] != expectedSnapshotId ||
          decoded['entries'] is! List<Object?>) {
        return null;
      }
      final entries = <_SafetySnapshotEntry>[];
      for (final item in decoded['entries'] as List<Object?>) {
        final entry = _SafetySnapshotEntry.fromJson(item);
        if (entry == null) {
          return null;
        }
        entries.add(entry);
      }
      return entries;
    } on FormatException {
      return null;
    } on Object {
      return null;
    }
  }
}

String _sha256Hex(List<int> bytes) =>
    Sha256.digestBytes(bytes)
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
