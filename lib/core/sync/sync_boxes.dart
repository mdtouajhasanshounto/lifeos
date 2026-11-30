/// Phase 3 — sidecar box definitions and feature-flag bootstrap.
///
/// The flag deliberately lives in a tiny JSON file, not in a Hive box:
/// reading a Hive-stored flag would require opening a box that the disabled
/// flag is supposed to keep unopened. Flag OFF therefore performs no Hive
/// open/create at all.
///
/// Nothing here migrates, renames, or deletes an existing user box.
library;

import 'dart:convert';
import 'dart:io';

import 'package:hive/hive.dart';
import 'package:path_provider/path_provider.dart';

import 'sync_models.dart';
import 'sync_status.dart';

abstract final class SyncBoxes {
  static const String metadata = 'sync_metadata';
  static const String queue = 'sync_queue';
  static const String conflicts = 'sync_conflicts';
  static const String devices = 'sync_devices';

  /// The only boxes Phase 3 may open. Order is stable.
  static const List<String> all = [metadata, queue, conflicts, devices];

  static const String flagDirName = '.lifeos_sync';
  static const String flagFileName = 'foundation.json';
  static const int flagSchemaVersion = 1;

  static bool _readOnly = false;

  /// True when all four sidecar boxes are currently open.
  static bool get isOpen => all.every(Hive.isBoxOpen);

  /// True when no sidecar box is open (the flag-off steady state).
  static bool get isClosed => all.every((name) => !Hive.isBoxOpen(name));

  /// True when a newer sidecar schema was found on disk. Reads stay
  /// available; every write must fail closed.
  static bool get isReadOnly => _readOnly;

  static Box<dynamic> box(String name) {
    if (!all.contains(name)) {
      throw SyncException(
        SyncErrorCodes.forbiddenTarget,
        'Box "$name" is not a Phase 3 sidecar box.',
      );
    }
    if (!Hive.isBoxOpen(name)) {
      throw const SyncNotInitializedException();
    }
    return Hive.box<dynamic>(name);
  }

  /// Opens the four sidecar boxes. Idempotent: already-open boxes are reused
  /// and the schema marker is only written once.
  static Future<void> openAll() async {
    for (final name in all) {
      if (!Hive.isBoxOpen(name)) {
        await Hive.openBox<dynamic>(name);
      }
    }
    await _ensureSchemaMarker();
  }

  /// Closes only the sidecar boxes. User boxes are never touched.
  static Future<void> closeAll() async {
    for (final name in all) {
      if (Hive.isBoxOpen(name)) {
        await Hive.box<dynamic>(name).close();
      }
    }
  }

  /// Test-only: forget the in-memory read-only flag. Does not delete data.
  static void resetStateForTesting() {
    _readOnly = false;
  }

  /// Reads the bootstrap flag without opening any Hive box.
  ///
  /// Any unreadable/corrupt/newer flag file resolves to `false` (fail closed:
  /// no boxes open, nothing created).
  static Future<bool> readFlag({Directory? baseDir}) async {
    try {
      final file = await _flagFile(baseDir);
      if (!await file.exists()) return false;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return false;
      if (decoded['enabled'] != true) return false;
      final version = decoded['schemaVersion'];
      return version is int && version == flagSchemaVersion;
    } catch (_) {
      return false;
    }
  }

  /// Writes the bootstrap flag. Enable is an explicit user action in a later
  /// phase; Phase 3 exposes the API but never calls it from app startup.
  static Future<File> writeFlag({
    required bool enabled,
    Directory? baseDir,
  }) async {
    final file = await _flagFile(baseDir);
    await file.parent.create(recursive: true);
    await file.writeAsString(
      jsonEncode({
        'enabled': enabled,
        'schemaVersion': flagSchemaVersion,
        'updatedAt': SyncTime.nowIso(),
      }),
      flush: true,
    );
    return file;
  }

  /// Opens the sidecars only when the flag says so.
  ///
  /// Returns `false` (and touches no box) when disabled or unreadable.
  static Future<bool> openIfEnabled({Directory? baseDir}) async {
    if (!await readFlag(baseDir: baseDir)) return false;
    await openAll();
    return true;
  }

  static Future<File> _flagFile(Directory? baseDir) async {
    final base = baseDir ?? await getApplicationSupportDirectory();
    final separator = Platform.pathSeparator;
    return File([base.path, flagDirName, flagFileName].join(separator));
  }

  static Future<void> _ensureSchemaMarker() async {
    _readOnly = false;
    final box = Hive.box<dynamic>(metadata);
    final existing = box.get(SyncSchema.boxMetaKey);
    if (existing == null) {
      await box.put(SyncSchema.boxMetaKey, {
        'schemaVersion': SyncSchema.version,
        'createdAt': SyncTime.nowIso(),
        'appVersion': 'phase3-foundation',
      });
      return;
    }
    if (existing is Map) {
      final version = existing['schemaVersion'];
      if (version is int && version > SyncSchema.version) {
        _readOnly = true;
      }
    }
  }
}
