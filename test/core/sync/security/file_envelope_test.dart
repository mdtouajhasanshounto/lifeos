import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/security/file_envelope.dart';
import 'package:lifeos/core/sync/sync_status.dart';

import '_fake_crypto.dart';

void main() {
  late FakeCryptoBackend backend;
  late FileEnvelopeCodec codec;
  final subkey = Uint8List.fromList(List<int>.generate(32, (i) => i + 3));
  final salt = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
  final nonce = Uint8List.fromList(List<int>.generate(12, (i) => i + 9));
  const path = 'notes/abcdef.json';
  const version = 1;

  setUp(() {
    backend = FakeCryptoBackend();
    codec = FileEnvelopeCodec(backend);
  });

  Future<Uint8List> encrypt([String userPath = path]) => codec.encode(
    keyId: 'k1',
    fileSalt: salt,
    nonce: nonce,
    canonicalPath: userPath,
    formatVersion: version,
    subkey: subkey,
    plaintext: utf8.encode('{"id":"n1","text":"private"}'),
  );

  Future<List<int>> decrypt(Uint8List bytes, [String userPath = path]) =>
      codec.decode(
        bytes: bytes,
        canonicalPath: userPath,
        formatVersion: version,
        subkey: subkey,
      );

  test('binary round-trip with a fixed header layout', () async {
    final bytes = await encrypt();
    final header = FileEnvelopeCodec.parse(bytes);
    expect(header.keyId, 'k1');
    expect(header.fileSalt, salt);
    expect(header.nonce, nonce);
    expect(
      header.cipherTextLength,
      utf8.encode('{"id":"n1","text":"private"}').length,
    );
    expect(bytes.sublist(0, 8), FileEnvelopeFormat.magic);
    expect(bytes[8], 1);
    expect(bytes[9], 1);
    expect(bytes[10], 2);
    expect(await decrypt(bytes), utf8.encode('{"id":"n1","text":"private"}'));
  });

  test(
    'AAD binds header bytes, path and format version with length prefixes',
    () {
      final aad = FileEnvelopeCodec.aadFor(
        keyId: utf8.encode('k1'),
        fileSalt: salt,
        nonce: nonce,
        canonicalPathBytes: utf8.encode(path),
        formatVersion: version,
      );
      expect(aad.sublist(0, 8), FileEnvelopeFormat.magic);
      expect(aad[10], 2);
      expect(aad.sublist(57, 61), <int>[path.length, 0, 0, 0]);
      expect(aad.sublist(aad.length - 4), <int>[1, 0, 0, 0]);
      expect(
        FileEnvelopeCodec.aadFor(
          keyId: utf8.encode('k1'),
          fileSalt: salt,
          nonce: nonce,
          canonicalPathBytes: utf8.encode(path),
          formatVersion: version,
        ),
        aad,
      );
      expect(
        FileEnvelopeCodec.aadFor(
          keyId: utf8.encode('k1'),
          fileSalt: salt,
          nonce: nonce,
          canonicalPathBytes: utf8.encode('other/path.json'),
          formatVersion: version,
        ),
        isNot(aad),
      );
    },
  );

  test('ciphertext, tag and keyId tampering all fail authentication', () async {
    final original = await encrypt();
    final flippedCipherText = Uint8List.fromList(original)..[60] ^= 0x01;
    final flippedTag = Uint8List.fromList(original)
      ..[original.length - 1] ^= 0x01;
    final renamed = Uint8List.fromList(original)..[12] = 0x32; // 'k1' -> 'k2'

    for (final bytes in <Uint8List>[flippedCipherText, flippedTag, renamed]) {
      expect(
        decrypt(bytes),
        throwsA(
          isA<SyncException>().having(
            (error) => error.code,
            'code',
            SyncErrorCodes.integrityFailed,
          ),
        ),
      );
    }
  });

  test('path swap and format-version downgrade fail authentication', () async {
    final bytes = await encrypt();
    await expectLater(
      decrypt(bytes, 'tasks/abcdef.json'),
      throwsA(
        isA<SyncException>().having(
          (error) => error.code,
          'code',
          SyncErrorCodes.integrityFailed,
        ),
      ),
    );
    await expectLater(
      codec.decode(
        bytes: bytes,
        canonicalPath: path,
        formatVersion: 2,
        subkey: subkey,
      ),
      throwsA(
        isA<SyncException>().having(
          (error) => error.code,
          'code',
          SyncErrorCodes.integrityFailed,
        ),
      ),
    );
  });

  test('unsupported or truncated envelopes fail closed', () async {
    final bytes = await encrypt();
    final badMagic = Uint8List.fromList(bytes)..[0] = 0;
    final badVersion = Uint8List.fromList(bytes)..[8] = 2;
    final badAlg = Uint8List.fromList(bytes)..[9] = 2;
    final truncated = bytes.sublist(0, 20);

    for (final corrupted in <Uint8List>[
      badMagic,
      badVersion,
      badAlg,
      truncated,
    ]) {
      expect(
        () => FileEnvelopeCodec.parse(corrupted),
        throwsA(
          isA<SyncException>().having(
            (error) => error.code,
            'code',
            SyncErrorCodes.unsupportedEnvelope,
          ),
        ),
      );
    }
  });

  test('wrong subkey cannot decrypt', () async {
    final bytes = await encrypt();
    final wrong = Uint8List.fromList(subkey)..[0] ^= 0xff;
    expect(
      codec.decode(
        bytes: bytes,
        canonicalPath: path,
        formatVersion: version,
        subkey: wrong,
      ),
      throwsA(
        isA<SyncException>().having(
          (error) => error.code,
          'code',
          SyncErrorCodes.integrityFailed,
        ),
      ),
    );
  });

  test('invalid keyId in a parsed envelope is rejected', () async {
    final bytes = await encrypt();
    final invalidKeyId = Uint8List.fromList(bytes)..[11] = 0x21; // '!'
    expect(
      () => FileEnvelopeCodec.parse(invalidKeyId),
      throwsA(
        isA<SyncException>().having(
          (error) => error.code,
          'code',
          SyncErrorCodes.unsupportedEnvelope,
        ),
      ),
    );
  });
}
