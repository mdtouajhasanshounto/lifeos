// Fixture-only three-device continuity matrix. No hardware, account, network,
// GitHub repository, or real Hive profile is involved.

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/restore/restore_manager.dart';
import 'package:lifeos/core/sync/restore/restore_plan.dart';
import 'package:lifeos/core/sync/restore/safety_snapshot.dart';
import 'package:lifeos/services/hash.dart' show Sha256;

import '../core/sync/restore/_restore_fakes.dart';

class SimulatedDevice {
  SimulatedDevice(this.name, Map<String, String> files) {
    _files = InMemorySafetySnapshotFileStore(
      files.map(
        (path, value) => MapEntry<String, Uint8List>(path, fixtureBytes(value)),
      ),
    );
  }

  final String name;
  late final InMemorySafetySnapshotFileStore _files;

  InMemorySafetySnapshotFileStore get files => _files;
}

void main() {
  test(
    'three simulated devices converge and keep stable hashes for 10 cycles',
    () async {
      final devices = <SimulatedDevice>[
        SimulatedDevice('A', <String, String>{'notes|n1': 'device-a'}),
        SimulatedDevice('B', <String, String>{}),
        SimulatedDevice('C', <String, String>{
          'notes|n1': 'note-one',
          'notes|local-only': 'kept-locally',
        }),
      ];

      final hashes = <String, List<String>>{
        for (final device in devices) device.name: <String>[],
      };

      for (var cycle = 0; cycle < 10; cycle++) {
        for (final device in devices) {
          final hash = await runCycle(device);
          hashes[device.name]!.add(hash);
        }
      }

      for (final entry in hashes.entries) {
        final unique = entry.value.toSet();
        expect(
          unique.length,
          1,
          reason: '${entry.key} produced unstable hashes: ${entry.value}',
        );
      }
      expect(hashes['A']!.first, hashes['B']!.first);

      final cFiles = devices.last.files.files;
      expect(
        String.fromCharCodes(cFiles['notes|local-only']!),
        'kept-locally',
        reason: 'merge restore must not delete local-only records',
      );
    },
  );
}

Future<String> runCycle(SimulatedDevice device) async {
  final localHashes = <String, Map<String, String>>{
    'notes': <String, String>{
      for (final entry in device.files.files.entries)
        if (entry.key.startsWith('notes|') &&
            !entry.key.substring('notes|'.length).contains('|'))
          entry.key.substring('notes|'.length): hashBytes(entry.value),
    },
  };
  final target = FixtureRestoreTarget(
    files: device.files,
    localHashes: localHashes,
  );
  final harness = buildRestoreHarness(
    source: FixtureRestoreSource(
      manifest: fixtureManifest(modules: const <String>{'notes'}),
      records: <String, Map<String, RestoreRecordRef>>{
        'notes': <String, RestoreRecordRef>{
          'n1': RestoreRecordRef(
            module: 'notes',
            id: 'n1',
            hash: fixtureHash('note-one'),
          ),
        },
      },
      bodies: <String, String>{'notes|n1': 'note-one'},
    ),
    target: target,
  );
  final plan = await harness.manager.preview(
    restoreId: 'rst_matrix_${device.name}',
    mode: RestoreMode.merge,
    selection: const <String>{},
  );
  final result = await harness.manager.apply(
    plan: plan,
    gate: const TypedRestoreKeyGate(),
    typedConfirmation: '',
    previewAcknowledged: false,
  );
  expect(result.committed, isTrue, reason: '${device.name} restore failed');

  final entries = device.files.files.entries.toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  final canonical = jsonEncode(<Object?>[
    for (final entry in entries)
      <String, Object?>{'path': entry.key, 'sha': hashBytes(entry.value)},
  ]);
  return Sha256.hashHex(canonical);
}

String hashBytes(List<int> bytes) =>
    Sha256.digestBytes(bytes)
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
