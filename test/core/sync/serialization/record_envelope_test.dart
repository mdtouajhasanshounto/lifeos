import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/serialization/record_envelope.dart';
import 'package:lifeos/core/sync/sync_status.dart';

RecordEnvelope buildEnvelope({
  Map<String, Object?>? data,
  int rev = 1,
  List<MediaRef> media = const [],
  bool deleted = false,
}) {
  return RecordEnvelope.build(
    box: 'notes',
    id: '5f0e2c8b-7d10-4a55-a1e0-9d3b7c1f4e2a',
    idSource: IdSources.embedded,
    updatedAt: '2026-11-12T09:31:10.000Z',
    schemaVersion: 1,
    data:
        data ??
        <String, Object?>{
          'title': 'hello',
          'tags': ['a'],
        },
    deviceTag: 'dev00001',
    rev: rev,
    media: media,
    deleted: deleted,
  );
}

void main() {
  group('RecordEnvelope', () {
    test('round-trips through its map form', () {
      final envelope = buildEnvelope();
      final parsed = RecordEnvelope.fromMap(envelope.toMap());

      expect(parsed.box, 'notes');
      expect(parsed.id, envelope.id);
      expect(parsed.idSource, IdSources.embedded);
      expect(parsed.data, envelope.data);
      expect(parsed.hash, envelope.hash);
      expect(parsed.schemaVersion, 1);
      expect(parsed.deleted, isFalse);
    });

    test('hash is content-based and excludes rev/updatedAt', () {
      final first = buildEnvelope(rev: 1);
      final second = buildEnvelope(rev: 9);

      expect(second.hash, first.hash);
      expect(second.toMap()['rev'], 9);
      expect(second.versionVector, {'dev00001': 9});
      expect(second.hash, startsWith('sha256:'));
    });

    test('media and deleted flag participate in the hash', () {
      final plain = buildEnvelope();
      final withMedia = buildEnvelope(
        media: const [MediaRef(kind: 'image', sha256: 'abc', bytes: 10)],
      );
      final deleted = buildEnvelope(deleted: true);

      expect(withMedia.hash, isNot(plain.hash));
      expect(deleted.hash, isNot(plain.hash));
      expect(withMedia.toMap()['media'], [
        {'kind': 'image', 'sha256': 'abc', 'bytes': 10},
      ]);
    });

    test('rejects a tampered payload', () {
      final envelope = buildEnvelope();
      final tampered = envelope.toMap();
      final data = Map<String, Object?>.from(tampered['data'] as Map);
      data['title'] = 'tampered';
      tampered['data'] = data;

      expect(
        () => RecordEnvelope.fromMap(tampered),
        throwsA(
          isA<SyncException>().having(
            (error) => error.code,
            'code',
            SyncErrorCodes.corruptRecord,
          ),
        ),
      );
    });

    test('rejects an unknown envelope version (fail closed)', () {
      final map = buildEnvelope().toMap();
      map['e'] = 2;
      expect(
        () => RecordEnvelope.fromMap(map),
        throwsA(
          isA<SyncException>().having(
            (error) => error.code,
            'code',
            SyncErrorCodes.unsupportedSchema,
          ),
        ),
      );
    });

    test('rejects missing identity fields', () {
      expect(
        () => RecordEnvelope.fromMap({'e': 1, 'data': <String, Object?>{}}),
        throwsA(
          isA<SyncException>().having(
            (error) => error.code,
            'code',
            SyncErrorCodes.corruptRecord,
          ),
        ),
      );
    });

    test('preserves unknown future data fields on decode (SER-09)', () {
      final envelope = buildEnvelope(
        data: <String, Object?>{
          'title': 'hello',
          'futureField': <String, Object?>{'nested': true},
        },
      );
      final parsed = RecordEnvelope.fromMap(envelope.toMap());
      expect(parsed.data['futureField'], {'nested': true});
      expect(parsed.data, envelope.data);
    });

    test('canonical JSON form is deterministic', () {
      final first = buildEnvelope();
      final reordered = RecordEnvelope.build(
        box: 'notes',
        id: '5f0e2c8b-7d10-4a55-a1e0-9d3b7c1f4e2a',
        idSource: IdSources.embedded,
        updatedAt: '2026-11-12T09:31:10.000Z',
        schemaVersion: 1,
        data: <String, Object?>{
          'tags': ['a'],
          'title': 'hello',
        },
        deviceTag: 'dev00001',
      );
      expect(reordered.toCanonicalJson(), first.toCanonicalJson());
    });
  });
}
