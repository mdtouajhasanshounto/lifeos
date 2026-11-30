import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:lifeos/core/sync/privacy_policy.dart';
import 'package:lifeos/core/sync/serialization/backup_serializer.dart';
import 'package:lifeos/core/sync/serialization/record_envelope.dart'
    show EnvelopeVersion;
import 'package:lifeos/core/sync/sync_status.dart';
import 'package:lifeos/core/sync/wiring/hive_backup_snapshot_source.dart';

import '_wiring_fakes.dart';

late Directory tempDir;

Future<void> initHive() async {
  tempDir = await Directory.systemTemp.createTemp('lifeos_wiring_snapshot_');
  Hive.init(tempDir.path);
}

Future<void> closeAndDelete() async {
  await Hive.close();
  try {
    if (tempDir.existsSync()) await tempDir.delete(recursive: true);
  } catch (_) {
    // Windows may keep a handle briefly; the OS temp dir is disposable.
  }
}

final DateTime fixedNow = DateTime.utc(2026, 11, 14, 12);

const BackupSnapshot emptySnapshot = BackupSnapshot(
  createdAt: '2026-11-14T12:00:00.000Z',
  deviceTag: fixtureDeviceTag,
  modules: <String, ModuleSnapshot>{},
  issues: <SerializationIssue>[],
  skippedBoxes: <String>[],
  deferredBoxes: <String>[],
);

class RecordingSerializer extends BackupSerializer {
  RecordingSerializer({required super.deviceTag, required this.snapshot});

  final BackupSnapshot snapshot;
  List<String>? boxes;
  DateTime? now;
  int calls = 0;

  @override
  BackupSnapshot serialize({Iterable<String>? boxes, DateTime? now}) {
    this.boxes = boxes?.toList(growable: false);
    this.now = now;
    calls++;
    return snapshot;
  }
}

void main() {
  test('delegates to a stable copy of configured boxes', () {
    final mutable = <String>{'notes'};
    final recorder = RecordingSerializer(
      deviceTag: fixtureDeviceTag,
      snapshot: emptySnapshot,
    );
    final source = HiveBackupSnapshotSource(
      deviceTag: fixtureDeviceTag,
      boxes: mutable,
      serializer: recorder,
    );

    // Mutating the caller's set after construction must not widen the export.
    mutable.add('settings');
    final result = source.serialize(now: fixedNow);

    expect(result, same(emptySnapshot));
    expect(recorder.calls, 1);
    expect(recorder.boxes, orderedEquals(<String>['notes']));
    expect(recorder.now, fixedNow);
  });

  test('explicit boxes override the configured restriction', () {
    final recorder = RecordingSerializer(
      deviceTag: fixtureDeviceTag,
      snapshot: emptySnapshot,
    );
    final source = HiveBackupSnapshotSource(
      deviceTag: fixtureDeviceTag,
      boxes: const <String>{'notes'},
      serializer: recorder,
    );

    source.serialize(boxes: const <String>['settings', 'notes'], now: fixedNow);

    expect(recorder.boxes, orderedEquals(<String>['settings', 'notes']));
  });

  group('real serializer bridge', () {
    setUp(initHive);
    tearDown(closeAndDelete);

    test('serializes requested boxes without writing user data', () async {
      final notes = await Hive.openBox<dynamic>('notes');
      final settings = await Hive.openBox<dynamic>('settings');
      await notes.put(0, <String, Object?>{
        'id': 'n1',
        'title': 'First',
        'content': 'Body 🙂',
        'createdAt': '2026-01-01T00:00:00.000Z',
        'updatedAt': '2026-01-02T00:00:00.000Z',
      });
      await settings.put('theme_index', 2);

      Map<dynamic, dynamic> notesBefore = notes.toMap();
      Map<dynamic, dynamic> settingsBefore = settings.toMap();

      final source = HiveBackupSnapshotSource(deviceTag: fixtureDeviceTag);
      final first = source.serialize(
        boxes: const <String>['notes', 'settings'],
        now: fixedNow,
      );
      final second = source.serialize(
        boxes: const <String>['notes', 'settings'],
        now: fixedNow,
      );

      expect(
        first.ok,
        isTrue,
        reason: first.issues.map((issue) => issue.detail).join(),
      );
      expect(first.deviceTag, fixtureDeviceTag);
      expect(second.toCanonicalJson(), first.toCanonicalJson());
      expect(notes.toMap(), equals(notesBefore));
      expect(settings.toMap(), equals(settingsBefore));
      expect(await notes.get(0), equals(notesBefore[0]));
      expect(await settings.get('theme_index'), 2);

      // Keep the fixture honest: privacy policy and issue codes are still the
      // serializer's contract, not duplicated in this adapter.
      expect(PrivacyPolicy.version, isNotNull);
      expect(SyncErrorCodes.privacyViolation, isNotEmpty);
      expect(EnvelopeVersion.current, isNotNull);
    });
  });
}
