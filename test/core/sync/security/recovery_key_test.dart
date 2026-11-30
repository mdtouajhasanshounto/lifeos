import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/security/recovery_key.dart';
import 'package:lifeos/core/sync/sync_status.dart';

import '_fake_crypto.dart';

void main() {
  final backend = FakeCryptoBackend();

  test('generated key is 32 bytes, grouped and reparsable', () async {
    final key = await RecoveryKey.generate(backend: backend);
    final compact = key.display.replaceAll('-', '');
    expect(key.bytes.length, 32);
    expect(compact.length, 56);
    expect(RegExp(r'^[A-Z2-7]{56}$').hasMatch(compact), isTrue);
    expect(key.display.split('-').length, 14);
    expect(key.display.split('-').every((group) => group.length == 4), isTrue);

    final parsed = await RecoveryKey.parse(key.display, backend: backend);
    expect(parsed.bytes, key.bytes);
    expect(parsed.display, key.display);
  });

  test('accepts compact and lowercase input with whitespace', () async {
    final key = await RecoveryKey.generate(backend: backend);
    final loose = ' ${key.display.replaceAll('-', '').toLowerCase()} ';
    final parsed = await RecoveryKey.parse(loose, backend: backend);
    expect(parsed.bytes, key.bytes);
  });

  test('rejects a wrong checksum before yielding any key', () async {
    final key = await RecoveryKey.generate(backend: backend);
    final chars = key.display.replaceAll('-', '').split('');
    chars[55] = chars[55] == 'A' ? 'B' : 'A';
    final corrupt = chars.join();
    expect(
      RecoveryKey.parse(corrupt, backend: backend),
      throwsA(
        isA<SyncException>().having(
          (error) => error.code,
          'code',
          SyncErrorCodes.recoveryKeyInvalid,
        ),
      ),
    );
  });

  test('rejects wrong lengths and non-Base32 characters', () async {
    expect(
      RecoveryKey.parse('ABCD', backend: backend),
      throwsA(isA<SyncException>()),
    );
    final key = await RecoveryKey.generate(backend: backend);
    final withBadChar = '1${key.display.replaceAll('-', '').substring(1)}';
    expect(
      RecoveryKey.parse(withBadChar, backend: backend),
      throwsA(
        isA<SyncException>().having(
          (error) => error.code,
          'code',
          SyncErrorCodes.recoveryKeyInvalid,
        ),
      ),
    );
  });

  test('rejects non-canonical trailing bits', () async {
    final key = await RecoveryKey.generate(backend: backend);
    final chars = key.display.replaceAll('-', '').split('');
    // 32 bytes = 256 bits; the 52nd Base32 char has 4 padding bits that must
    // be zero. 'B' (index 1) sets one of them.
    chars[51] = 'B';
    expect(
      RecoveryKey.parse(chars.join(), backend: backend),
      throwsA(
        isA<SyncException>().having(
          (error) => error.code,
          'code',
          SyncErrorCodes.recoveryKeyInvalid,
        ),
      ),
    );
  });

  test('byte accessor returns a defensive copy', () async {
    final key = await RecoveryKey.generate(backend: backend);
    final copy = key.bytes;
    copy[0] ^= 0xff;
    expect(copy, isNot(key.bytes));
  });

  test('toString and masked never expose the full secret', () async {
    final key = await RecoveryKey.generate(backend: backend);
    expect(key.toString(), isNot(contains(key.display)));
    expect(key.toString(), contains('redacted'));
    expect(key.masked, isNot(key.display));
    expect(key.masked.split('-').every((group) => group.length == 4), isTrue);
  });
}
