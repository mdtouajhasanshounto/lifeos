import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/serialization/canonical_json.dart';
import 'package:lifeos/core/sync/sync_status.dart';

void main() {
  group('CanonicalJson', () {
    test('sorts keys deterministically regardless of insertion order', () {
      final first = <String, Object?>{
        'b': 1,
        'a': <String, Object?>{'z': true, 'y': 'x'},
      };
      final second = <String, Object?>{
        'a': <String, Object?>{'y': 'x', 'z': true},
        'b': 1,
      };

      expect(CanonicalJson.encode(first), '{"a":{"y":"x","z":true},"b":1}');
      expect(CanonicalJson.encode(second), CanonicalJson.encode(first));
      expect(CanonicalJson.hashHex(second), CanonicalJson.hashHex(first));
    });

    test('encodes DateTime as UTC ISO-8601 with milliseconds', () {
      final local = DateTime.parse('2026-11-14T12:34:56+06:00');
      expect(
        CanonicalJson.encode({'at': local}),
        '{"at":"2026-11-14T06:34:56.000Z"}',
      );
    });

    test('normalizes CRLF/CR but keeps all other content', () {
      final value = 'line1\r\nline2\rline3\nline4';
      expect(
        CanonicalJson.encode({'text': value}),
        '{"text":"line1\\nline2\\nline3\\nline4"}',
      );
    });

    test('keeps Bengali and emoji bytes stable', () {
      final data = <String, Object?>{
        'title': 'আসসালামু আলাইকুম 🙂',
        'tags': ['দুআ', 'যিকর'],
      };
      final encoded = CanonicalJson.encode(data);
      expect(encoded.contains('আসসালামু আলাইকুম'), isTrue);
      expect(encoded.contains('🙂'), isTrue);
      expect(CanonicalJson.hashHex(data), CanonicalJson.hashHex(data));
    });

    test('rejects non-finite doubles', () {
      expect(
        () => CanonicalJson.encode({'v': double.nan}),
        throwsA(isA<SyncException>()),
      );
      expect(
        () => CanonicalJson.encode({'v': double.infinity}),
        throwsA(isA<SyncException>()),
      );
    });

    test('rejects integers outside the JSON-safe range', () {
      expect(
        () => CanonicalJson.encode({'v': 1 << 54}),
        throwsA(isA<SyncException>()),
      );
    });

    test('rejects non-string map keys instead of guessing', () {
      expect(
        () => CanonicalJson.encode({1: 'x'}),
        throwsA(isA<SyncException>()),
      );
    });

    test('rejects unsupported value types', () {
      expect(
        () => CanonicalJson.encode({
          'v': <int>{1, 2},
        }),
        throwsA(isA<SyncException>()),
      );
    });

    test('enforces the record byte cap', () {
      final big = List<String>.filled(1024 * 1024, 'a').join();
      expect(
        () => CanonicalJson.encode({'v': big}),
        throwsA(isA<PayloadTooLargeException>()),
      );
      expect(
        () => CanonicalJson.byteLength({'v': big}),
        throwsA(isA<PayloadTooLargeException>()),
      );
    });

    test('hashPrefixed uses the sha256: wire format', () {
      final hash = CanonicalJson.hashPrefixed({'a': 1});
      expect(hash, startsWith('sha256:'));
      expect(hash.length, 'sha256:'.length + 64);
    });
  });
}
