import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/integrity/integrity_validator.dart';
import 'package:lifeos/core/sync/serialization/canonical_json.dart';
import 'package:lifeos/core/sync/sync_status.dart';

import '_upload_helpers.dart';

void main() {
  const validator = IntegrityValidator();

  Future<UploadHarness> verifiedHarness() async {
    final snapshot = defaultSnapshot(count: 2);
    final harness = await buildHarness(snapshot: snapshot);
    seedDefault(snapshot, harness.metadata);
    final report = await harness.engine.run();
    expect(report.verified, isTrue);
    return harness;
  }

  test('tampered remote blobs never become synced', () async {
    final snapshot = defaultSnapshot(count: 2);
    final harness = await buildHarness(snapshot: snapshot);
    seedDefault(snapshot, harness.metadata);
    harness.transport.corruptReadBlobs = true;

    await expectLater(
      harness.engine.run(),
      throwsA(
        isA<SyncException>().having(
          (error) => error.code,
          'code',
          SyncErrorCodes.integrityFailed,
        ),
      ),
    );
    expect(harness.metadata.markSyncedCalls, 0);
    expect(
      harness.metadata.events
          .where((event) => event.startsWith('failed:'))
          .length,
      2,
    );
    expect(
      harness.metadata.events
          .where((event) => event.startsWith('failed:'))
          .every((event) => event.endsWith(SyncErrorCodes.integrityFailed)),
      isTrue,
    );
    expect(
      harness.metadata.metas.values.every(
        (meta) => meta.syncStatus == SyncState.dirty,
      ),
      isTrue,
    );
  });

  test('manifest self-hash rejects canonical-field tampering', () async {
    final harness = await verifiedHarness();
    final decoded = jsonDecode(
      utf8.decode(harness.transport.manifestBytes!),
    ) as Map<String, Object?>;
    decoded['appVersion'] = 'tampered';
    final tampered = Uint8List.fromList(
      utf8.encode(CanonicalJson.encode(decoded)),
    );

    expect(
      () => validator.parse(tampered),
      throwsA(
        isA<SyncException>().having(
          (error) => error.code,
          'code',
          SyncErrorCodes.integrityFailed,
        ),
      ),
    );
  });

  test('missing blob fails whole-manifest verification', () async {
    final harness = await verifiedHarness();
    final bytes = harness.transport.manifestBytes!;
    final manifest = validator.parse(bytes);

    final result = await validator.verify(
      manifest: manifest,
      manifestBytes: bytes,
      blobs: const <String, Uint8List>{},
    );

    expect(result.ok, isFalse);
    expect(result.failures, contains('missing_blob'));
  });

  test('manifest carries pinned KDF metadata but no passphrase', () async {
    final harness = await verifiedHarness();
    final manifest = validator.parse(harness.transport.manifestBytes!);
    final encoded = CanonicalJson.encode(manifest.toMap());

    expect(manifest.encryption['alg'], 'AES-256-GCM');
    expect(manifest.encryption['envelopeVersion'], 1);
    expect(manifest.encryption['kdf'], 'argon2id');
    expect(manifest.encryption['kdfProfileId'], 'argon2id-64m-t3-p4');
    expect(manifest.encryption['kdfParams'], isA<Map<Object?, Object?>>());
    expect(encoded.contains(fixturePassphrase), isFalse);
    expect(encoded.contains('"key":'), isFalse);
    expect(encoded.contains('"token":'), isFalse);
  });
}
