// Fixture-only fakes for Phase 14 restore tests. Nothing here touches Hive,
// the filesystem, a network, or real key material.

import 'dart:convert';
import 'dart:typed_data';

import 'package:lifeos/core/sync/restore/restore_manager.dart';
import 'package:lifeos/core/sync/restore/restore_plan.dart';
import 'package:lifeos/core/sync/restore/safety_snapshot.dart';
import 'package:lifeos/core/sync/sync_status.dart';
import 'package:lifeos/services/hash.dart' show Sha256;

Uint8List fixtureBytes(String text) => Uint8List.fromList(utf8.encode(text));

String fixtureHash(String text) => Sha256.hashHex(text);

Uint8List fixtureEncrypt(Uint8List input) => Uint8List.fromList(
  input.map((byte) => byte ^ 0x5a).toList(growable: false),
);

Uint8List? fixtureDecrypt(Uint8List input) => Uint8List.fromList(
  input.map((byte) => byte ^ 0x5a).toList(growable: false),
);

Uint8List? wrongKeyDecrypt(Uint8List input) => null;

RestoreManifest fixtureManifest({
  Set<String> modules = const <String>{'notes', 'tasks'},
  int formatVersion = 1,
}) {
  return RestoreManifest(
    formatVersion: formatVersion,
    minReaderVersion: 1,
    generation: 7,
    createdAt: '2026-11-30T00:00:00.000Z',
    modules: modules,
    dataBytes: 128,
    mediaBytes: 64,
    mediaCount: 1,
    sourceLabel: 'fixture',
  );
}

class FixtureRestoreSource implements RestoreSource {
  FixtureRestoreSource({
    Map<String, Map<String, RestoreRecordRef>>? records,
    Map<String, String>? bodies,
    List<RestoreMediaRef>? media,
    Map<String, Uint8List>? mediaBytes,
    RestoreManifest? manifest,
  }) : _records =
           records ??
           <String, Map<String, RestoreRecordRef>>{
             'notes': <String, RestoreRecordRef>{
               'n1': RestoreRecordRef(
                 module: 'notes',
                 id: 'n1',
                 hash: fixtureHash('note-one'),
               ),
             },
             'tasks': <String, RestoreRecordRef>{
               't1': RestoreRecordRef(
                 module: 'tasks',
                 id: 't1',
                 hash: fixtureHash('task-one'),
               ),
             },
           },
       _bodies =
           bodies ??
           <String, String>{'notes|n1': 'note-one', 'tasks|t1': 'task-one'},
       _media = media ?? const <RestoreMediaRef>[],
       _mediaBytes = mediaBytes ?? const <String, Uint8List>{},
       _manifest = manifest ?? fixtureManifest();

  final Map<String, Map<String, RestoreRecordRef>> _records;
  final Map<String, String> _bodies;
  final List<RestoreMediaRef> _media;
  final Map<String, Uint8List> _mediaBytes;
  final RestoreManifest _manifest;

  int recordReads = 0;
  int mediaReads = 0;

  @override
  Future<RestoreManifest> readManifest() async => _manifest;

  @override
  Future<Map<String, Map<String, RestoreRecordRef>>> readRecords(
    Set<String> modules,
  ) async {
    return <String, Map<String, RestoreRecordRef>>{
      for (final module in modules)
        module: Map<String, RestoreRecordRef>.from(
          _records[module] ?? const {},
        ),
    };
  }

  @override
  Future<Uint8List?> readRecordBytes(RestoreRecordRef ref) async {
    recordReads++;
    final value = _bodies['${ref.module}|${ref.id}'];
    return value == null ? null : fixtureBytes(value);
  }

  @override
  List<RestoreMediaRef> mediaRefs(Set<String> modules) => _media
      .where((ref) => modules.contains(ref.module))
      .toList(growable: false);

  @override
  Future<Uint8List?> readMediaBytes(RestoreMediaRef ref) async {
    mediaReads++;
    return _mediaBytes[ref.sha256];
  }
}

class FixtureRestoreTarget implements RestoreApplyTarget {
  FixtureRestoreTarget({
    InMemorySafetySnapshotFileStore? files,
    Map<String, Map<String, String>>? localHashes,
    this._failVerification = const <String>{},
    this._throwOnApply = const <String>{},
  }) : files = files ?? InMemorySafetySnapshotFileStore(),
       _localHashes = localHashes ?? const <String, Map<String, String>>{};

  final InMemorySafetySnapshotFileStore files;
  final Map<String, Map<String, String>> _localHashes;
  final Set<String> _failVerification;
  final Set<String> _throwOnApply;

  final Map<String, int> _writeCounts = <String, int>{};
  int rollbackCalls = 0;

  Map<String, int> get writeCounts => Map<String, int>.from(_writeCounts);

  @override
  Future<List<String>> canonicalPaths(Set<String> modules) async {
    final prefixes = modules
        .map((module) => '$module|')
        .toList(growable: false);
    final paths =
        files.files.keys
            .where((path) => prefixes.any(path.startsWith))
            .toList(growable: true)
          ..addAll(prefixes)
          ..sort();
    return paths;
  }

  @override
  Future<int> estimateSnapshotBytes(List<String> canonicalPaths) async =>
      (await files.readAll(canonicalPaths)).values
          .fold<int>(0, (sum, bytes) => sum + bytes.length);

  @override
  Future<Map<String, Map<String, String>>> localHashes(
    Set<String> modules,
  ) async {
    return <String, Map<String, String>>{
      for (final module in modules)
        module: Map<String, String>.from(_localHashes[module] ?? const {}),
    };
  }

  @override
  Future<void> applyModule({
    required String module,
    required Map<String, Uint8List> records,
    required Map<String, RestoreAction> actions,
  }) async {
    if (_throwOnApply.contains(module)) {
      throw const SyncException(
        SyncErrorCodes.partialWrite,
        'fixture apply failure',
      );
    }
    final writes = <String, Uint8List>{};
    for (final entry in records.entries) {
      writes['$module|${entry.key}'] = entry.value;
    }
    await files.writeAll(writes);
    _writeCounts[module] = writes.length;
  }

  @override
  Future<RestoreModuleVerification> verifyModule({
    required String module,
    required RestoreModulePlan plan,
  }) async {
    if (_failVerification.contains(module)) {
      return const RestoreModuleVerification(
        valid: false,
        verifiedCount: 0,
        reasonCode: SyncErrorCodes.integrityFailed,
      );
    }
    return RestoreModuleVerification(
      valid: true,
      verifiedCount: _writeCounts[module] ?? 0,
    );
  }

  @override
  Future<void> rollbackModule(String module) async {
    rollbackCalls++;
    _writeCounts.remove(module);
  }
}

class ThrowingCrashHook implements RestoreCrashHook {
  const ThrowingCrashHook(this.points);

  final Set<String> points;

  @override
  Future<void> at(String point) async {
    if (points.contains(point)) {
      throw const SyncException(
        SyncErrorCodes.invalidState,
        'fixture crash point reached',
      );
    }
  }
}

class RestoreHarness {
  RestoreHarness({
    required this.source,
    required this.target,
    required this.snapshots,
    required this.journal,
    required this.manager,
    required this.files,
  });

  final FixtureRestoreSource source;
  final FixtureRestoreTarget target;
  final SafetySnapshotService snapshots;
  final InMemoryRestoreJournalStore journal;
  final RestoreManager manager;
  final InMemorySafetySnapshotFileStore files;
}

RestoreHarness buildRestoreHarness({
  FixtureRestoreSource? source,
  FixtureRestoreTarget? target,
  RestoreCrashHook? crashHook,
  Uint8List? Function(Uint8List)? decrypt,
}) {
  final effectiveSource = source ?? FixtureRestoreSource();
  final effectiveTarget = target ?? FixtureRestoreTarget();
  final snapshots = SafetySnapshotService(
    fileStore: effectiveTarget.files,
    encryptBytes: (bytes) async => fixtureEncrypt(bytes),
    decryptBytes: (bytes) async => (decrypt ?? fixtureDecrypt)(bytes),
  );
  final journal = InMemoryRestoreJournalStore();
  final manager = RestoreManager(
    source: effectiveSource,
    target: effectiveTarget,
    snapshots: snapshots,
    journal: journal,
    clock: () => DateTime.utc(2026, 11, 30, 12),
    crashHook: crashHook,
  );
  return RestoreHarness(
    source: effectiveSource,
    target: effectiveTarget,
    snapshots: snapshots,
    journal: journal,
    manager: manager,
    files: effectiveTarget.files,
  );
}

Future<RestorePlan> previewPlan(
  RestoreHarness harness, {
  RestoreMode mode = RestoreMode.merge,
  Set<String> selection = const <String>{},
}) {
  return harness.manager.preview(
    restoreId: 'rst_fixture',
    mode: mode,
    selection: selection,
  );
}
