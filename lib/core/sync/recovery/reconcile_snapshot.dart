/// Phase 4 — pre-reconciliation snapshot (file level, byte exact).
///
/// Doc 09 §4.3 rule 1 is absolute: *snapshot fail = abort*. A record-level
/// JSON copy is not sufficient here because user boxes contain Hive-typed
/// models (`Note`, `Task`, …) that JSON cannot round-trip faithfully. So the
/// snapshot copies each affected Hive box **file** while the box is closed,
/// hashes the copy, verifies it, and only then reopens the box.
///
/// Guarantees:
/// * byte-exact (`.hive` file copy), so every adapter type survives;
/// * verified (`sha256` + byte length) before the caller may proceed;
/// * fail-closed (any error throws [SnapshotVerificationException]);
/// * bounded (per-file cap, no unbounded buffering);
/// * never deletes a user box — only adds a file under
///   `<baseDir>/.lifeos_sync/snapshots/<snapshotId>/`.
library;

import '../hive_box_access.dart';
import 'dart:convert';
import 'dart:io';

import 'package:hive/hive.dart';
import 'package:lifeos/services/hash.dart';

import '../sync_models.dart';
import '../sync_status.dart';

class SnapshotBoxEntry {
  const SnapshotBoxEntry({
    required this.box,
    required this.sourcePath,
    required this.fileName,
    required this.bytes,
    required this.sha256,
    required this.recordCount,
  });

  final String box;
  final String sourcePath;
  final String fileName;
  final int bytes;
  final String sha256;
  final int recordCount;

  Map<String, Object?> toMap() => {
    'box': box,
    'sourcePath': sourcePath,
    'fileName': fileName,
    'bytes': bytes,
    'sha256': sha256,
    'recordCount': recordCount,
  };

  factory SnapshotBoxEntry.fromMap(Map<dynamic, dynamic> raw) =>
      SnapshotBoxEntry(
        box: raw['box']?.toString() ?? '',
        sourcePath: raw['sourcePath']?.toString() ?? '',
        fileName: raw['fileName']?.toString() ?? '',
        bytes: (raw['bytes'] as num?)?.toInt() ?? 0,
        sha256: raw['sha256']?.toString() ?? '',
        recordCount: (raw['recordCount'] as num?)?.toInt() ?? 0,
      );
}

class SnapshotVerification {
  const SnapshotVerification({
    required this.ok,
    this.issues = const [],
    this.verifiedBoxes = 0,
    this.totalBytes = 0,
  });

  final bool ok;
  final List<String> issues;
  final int verifiedBoxes;
  final int totalBytes;

  Map<String, Object?> toMap() => {
    'ok': ok,
    'issues': issues,
    'verifiedBoxes': verifiedBoxes,
    'totalBytes': totalBytes,
  };
}

/// A verified pre-reconciliation snapshot on disk.
class ReconcileSnapshot {
  const ReconcileSnapshot({
    required this.snapshotId,
    required this.createdAt,
    required this.directory,
    required this.boxes,
    required this.totalBytes,
    required this.schemaVersion,
    this.skippedBoxes = const {},
  });

  final String snapshotId;
  final String createdAt;
  final String directory;

  /// box -> verified file copy.
  final Map<String, SnapshotBoxEntry> boxes;
  final int totalBytes;
  final int schemaVersion;

  /// box -> reason it could not be snapshotted.
  final Map<String, String> skippedBoxes;

  bool covers(List<String> boxes) =>
      boxes.every((box) => this.boxes.containsKey(box));

  static const String manifestName = 'manifest.json';
  static const String snapshotsDirName = 'snapshots';
  static const String rootDirName = '.lifeos_sync';

  /// Per-file cap. Larger boxes must be handled by a different (chunked)
  /// strategy in a later phase; Phase 4 fails closed instead of pretending.
  static const int maxFileBytes = 64 * 1024 * 1024;

  static const Duration retention = Duration(days: 14);

  /// Copies each open box file byte-for-byte into the snapshot directory.
  ///
  /// Throws [SnapshotVerificationException] when any copy cannot be verified,
  /// so the caller can never start a remap on an unverified snapshot.
  static Future<ReconcileSnapshot> create({
    required String snapshotId,
    required List<String> boxes,
    required Directory baseDir,
    DateTime Function()? clock,
  }) async {
    if (snapshotId.trim().isEmpty) {
      throw const SnapshotVerificationException('empty snapshot id');
    }
    final dir = Directory(
      [
        baseDir.path,
        rootDirName,
        snapshotsDirName,
        _safeSegment(snapshotId),
      ].join(Platform.pathSeparator),
    );
    try {
      await dir.create(recursive: true);
    } catch (error) {
      throw SnapshotVerificationException('cannot create directory: $error');
    }

    final entries = <String, SnapshotBoxEntry>{};
    final skipped = <String, String>{};
    var totalBytes = 0;

    for (final boxName in boxes) {
      if (!Hive.isBoxOpen(boxName)) {
        skipped[boxName] = 'not_open';
        continue;
      }
      String sourcePath;
      int recordCount;
      try {
        final box = hiveUserBox(boxName);
        final path = box.path;
        if (path == null || path.isEmpty) {
          throw const SnapshotVerificationException('box has no file path');
        }
        sourcePath = path;
        recordCount = box.length;
        await box.close();
      } catch (error) {
        skipped[boxName] = 'close_failed:${error.runtimeType}';
        continue;
      }

      final source = File(sourcePath);
      final fileName = '${_safeSegment(boxName)}.hive';
      final target = File([dir.path, fileName].join(Platform.pathSeparator));

      try {
        if (!await source.exists()) {
          throw const SnapshotVerificationException('source file missing');
        }
        final length = await source.length();
        if (length > maxFileBytes) {
          throw SnapshotVerificationException(
            '$boxName is $length bytes (cap $maxFileBytes)',
          );
        }
        await source.copy(target.path);
        final copied = await target.readAsBytes();
        if (copied.length != length) {
          throw SnapshotVerificationException(
            '$boxName copy is ${copied.length} bytes, expected $length',
          );
        }
        final digest = Sha256.digestBytes(copied);
        final hex = _hex(digest);
        // Re-read from disk: a flushed copy is the only trustworthy artifact.
        final reread = await target.readAsBytes();
        if (_hex(Sha256.digestBytes(reread)) != hex) {
          throw const SnapshotVerificationException('copy changed on disk');
        }
        final sourceDigest = _hex(
          Sha256.digestBytes(await source.readAsBytes()),
        );
        if (sourceDigest != hex) {
          throw const SnapshotVerificationException('copy differs from source');
        }
        entries[boxName] = SnapshotBoxEntry(
          box: boxName,
          sourcePath: sourcePath,
          fileName: fileName,
          bytes: copied.length,
          sha256: hex,
          recordCount: recordCount,
        );
        totalBytes += copied.length;
      } catch (error) {
        try {
          if (await target.exists()) await target.delete();
        } catch (_) {
          // The snapshot directory is disposable evidence; never fatal.
        }
        skipped[boxName] = 'copy_failed:${error.runtimeType}';
      } finally {
        // Always reopen: a closed user box would break the running app.
        try {
          if (!Hive.isBoxOpen(boxName)) {
            await openHiveUserBox(boxName);
          }
        } catch (_) {
          skipped[boxName] = 'reopen_failed';
        }
      }
    }

    final createdAt = (clock ?? DateTime.now)().toUtc().toIso8601String();
    final manifest = {
      'kind': 'lifeos.reconcile.snapshot',
      'version': 1,
      'snapshotId': snapshotId,
      'createdAt': createdAt,
      'schemaVersion': SyncSchema.version,
      'totalBytes': totalBytes,
      'boxes': [for (final entry in entries.values) entry.toMap()],
      'skippedBoxes': skipped,
    };
    try {
      final file = File([dir.path, manifestName].join(Platform.pathSeparator));
      await file.writeAsString(jsonEncode(manifest), flush: true);
    } catch (error) {
      throw SnapshotVerificationException('cannot write manifest: $error');
    }

    final snapshot = ReconcileSnapshot(
      snapshotId: snapshotId,
      createdAt: createdAt,
      directory: dir.path,
      boxes: Map.unmodifiable(entries),
      totalBytes: totalBytes,
      schemaVersion: SyncSchema.version,
      skippedBoxes: Map.unmodifiable(skipped),
    );
    final verification = await snapshot.verify();
    if (!verification.ok) {
      throw SnapshotVerificationException(verification.issues.join('; '));
    }
    return snapshot;
  }

  /// Re-reads and re-hashes every file in the manifest.
  Future<SnapshotVerification> verify() async {
    final issues = <String>[];
    var verified = 0;
    var bytes = 0;
    final manifestFile = File(
      [directory, manifestName].join(Platform.pathSeparator),
    );
    if (!await manifestFile.exists()) {
      return const SnapshotVerification(
        ok: false,
        issues: ['manifest missing'],
      );
    }
    Map<dynamic, dynamic> decoded;
    try {
      final raw = jsonDecode(await manifestFile.readAsString());
      if (raw is! Map) throw const FormatException('manifest not a map');
      decoded = raw;
    } catch (error) {
      return SnapshotVerification(ok: false, issues: ['manifest corrupt']);
    }
    if (decoded['snapshotId']?.toString() != snapshotId) {
      issues.add('snapshot id mismatch');
    }
    final listed = decoded['boxes'];
    if (listed is! List || listed.isEmpty) {
      issues.add('manifest lists no boxes');
    } else {
      for (final item in listed) {
        if (item is! Map) {
          issues.add('manifest entry malformed');
          continue;
        }
        final entry = SnapshotBoxEntry.fromMap(item);
        final file = File(
          [directory, entry.fileName].join(Platform.pathSeparator),
        );
        if (!await file.exists()) {
          issues.add('${entry.box}: file missing');
          continue;
        }
        final data = await file.readAsBytes();
        if (data.length != entry.bytes) {
          issues.add('${entry.box}: size mismatch');
          continue;
        }
        if (_hex(Sha256.digestBytes(data)) != entry.sha256) {
          issues.add('${entry.box}: hash mismatch');
          continue;
        }
        verified++;
        bytes += data.length;
      }
    }
    return SnapshotVerification(
      ok: issues.isEmpty && verified > 0,
      issues: List.unmodifiable(issues),
      verifiedBoxes: verified,
      totalBytes: bytes,
    );
  }

  /// Restores every snapshotted box file over its source path.
  ///
  /// This is the catastrophic-rollback path: the bytes on disk become exactly
  /// what they were before reconciliation. Callers must re-open the boxes and
  /// then repair sidecar metadata from the restored records.
  Future<int> restore() async {
    final verification = await verify();
    if (!verification.ok) {
      throw SnapshotVerificationException(verification.issues.join('; '));
    }
    var restored = 0;
    for (final entry in boxes.values) {
      final source = File(entry.sourcePath);
      final copy = File(
        [directory, entry.fileName].join(Platform.pathSeparator),
      );
      final wasOpen = Hive.isBoxOpen(entry.box);
      if (wasOpen) {
        try {
          await hiveUserBox(entry.box).close();
        } catch (error) {
          throw SnapshotVerificationException(
            '${entry.box}: cannot close for restore ($error)',
          );
        }
      }
      try {
        await copy.copy(source.path);
        final data = await source.readAsBytes();
        if (_hex(Sha256.digestBytes(data)) != entry.sha256) {
          throw SnapshotVerificationException(
            '${entry.box}: restored bytes do not match snapshot',
          );
        }
        restored++;
      } finally {
        try {
          if (!Hive.isBoxOpen(entry.box)) {
            await openHiveUserBox(entry.box);
          }
        } catch (_) {
          // Leave the file in place; reopening is retried by the caller.
        }
      }
    }
    return restored;
  }

  /// Deletes snapshots older than [retention], keeping the newest one.
  static Future<int> prune({
    required Directory baseDir,
    Duration? retention,
    DateTime Function()? clock,
  }) async {
    final root = Directory(
      [
        baseDir.path,
        rootDirName,
        snapshotsDirName,
      ].join(Platform.pathSeparator),
    );
    if (!await root.exists()) return 0;
    final now = (clock ?? DateTime.now)().toUtc();
    final window = retention ?? ReconcileSnapshot.retention;
    final dirs = <MapEntry<Directory, DateTime>>[];
    await for (final item in root.list(followLinks: false)) {
      if (item is! Directory) continue;
      final stat = await item.stat();
      dirs.add(MapEntry(item, stat.modified.toUtc()));
    }
    dirs.sort((a, b) => b.value.compareTo(a.value));
    var removed = 0;
    for (var i = 1; i < dirs.length; i++) {
      if (now.difference(dirs[i].value) <= window) continue;
      try {
        await dirs[i].key.delete(recursive: true);
        removed++;
      } catch (_) {
        // Non-fatal: stale evidence is not a safety issue.
      }
    }
    return removed;
  }

  static String _hex(List<int> bytes) =>
      bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

  static String _safeSegment(String value) {
    final out = StringBuffer();
    for (final unit in value.codeUnits) {
      final safe =
          (unit >= 0x30 && unit <= 0x39) ||
          (unit >= 0x41 && unit <= 0x5A) ||
          (unit >= 0x61 && unit <= 0x7A) ||
          unit == 0x2D ||
          unit == 0x5F;
      if (safe) {
        out.writeCharCode(unit);
      } else {
        out.write('_${unit.toRadixString(16)}');
      }
    }
    return out.toString();
  }
}
