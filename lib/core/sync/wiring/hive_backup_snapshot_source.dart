/// Phase 9 — production [BackupSnapshotSource] backed by [BackupSerializer].
///
/// This is the only bridge from the write path to the user's Hive boxes. It is
/// read-only by construction: `BackupSerializer` only calls `keys`/`get`, and a
/// blocked serialization issue makes the snapshot un-uploadable so the engine
/// refuses to publish. No transport, crypto or credential code lives here.
library;

import '../serialization/backup_serializer.dart';
import '../sync_engine.dart' show BackupSnapshotSource;

class HiveBackupSnapshotSource implements BackupSnapshotSource {
  HiveBackupSnapshotSource({
    required this.deviceTag,
    Set<String>? boxes,
    BackupSerializer? serializer,
  }) : _boxes = boxes == null
           ? null
           : Set<String>.unmodifiable(Set<String>.from(boxes)),
       // ignore: prefer_initializing_formals — keep `serializer` injectable by name.
       _serializer = serializer;

  final String deviceTag;

  /// Optional stable restriction of which boxes may be serialized. `null`
  /// means "every registered exportable box that is currently open".
  final Set<String>? _boxes;

  /// Injectable only for tests. Production always uses [BackupSerializer].
  final BackupSerializer? _serializer;

  @override
  BackupSnapshot serialize({Iterable<String>? boxes, DateTime? now}) {
    final selected = boxes ?? _boxes;
    final serializer = _serializer ?? BackupSerializer(deviceTag: deviceTag);
    return serializer.serialize(
      boxes: selected == null ? null : Set<String>.from(selected),
      now: now,
    );
  }
}
