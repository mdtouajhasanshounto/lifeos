import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/security/key_derivation.dart';
import 'package:lifeos/core/sync/security/kdf_profiles.dart';
import 'package:lifeos/core/sync/sync_status.dart';

void main() {
  const backend = CryptographyBackend();

  test('locked Argon2id vector for argon2id-64m-t3-p4', () async {
    final password = Uint8List.fromList(
      utf8.encode('correct horse battery staple'),
    );
    final salt = Uint8List.fromList(List<int>.generate(32, (i) => i));
    final params = KdfParams(
      m: KdfProfile.defaultProfile.m,
      t: KdfProfile.defaultProfile.t,
      p: KdfProfile.defaultProfile.p,
      salt: salt,
    );

    final kek = await backend.argon2id(password: password, params: params);
    final hex = kek
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();

    expect(
      hex,
      '0b220637b2f1ea0425e3c3e4ea5c5c14fd91b0f26b5726839a04f2e387f75f73',
      reason:
          'KDF vector must be locked; any change is a breaking backup change',
    );
    expect(kek.length, 32);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('real AES-256-GCM round-trip and tag failure', () async {
    final key = Uint8List.fromList(List<int>.generate(32, (i) => i + 7));
    final nonce = Uint8List.fromList(List<int>.generate(12, (i) => i + 1));
    final aad = utf8.encode('lifeos-file-v1|test|aad');
    final plaintext = utf8.encode('{"module":"notes","id":"n1"}');

    final box = await backend.aesGcmEncrypt(
      key: key,
      nonce: nonce,
      plaintext: plaintext,
      aad: aad,
    );
    expect(box.cipherText.length, plaintext.length);
    expect(box.tag.length, 16);
    expect(box.cipherText, isNot(plaintext));

    expect(
      await backend.aesGcmDecrypt(
        key: key,
        nonce: nonce,
        ciphertext: box.cipherText,
        tag: box.tag,
        aad: aad,
      ),
      plaintext,
    );

    final tampered = Uint8List.fromList(box.cipherText)..[0] ^= 0x01;
    expect(
      backend.aesGcmDecrypt(
        key: key,
        nonce: nonce,
        ciphertext: tampered,
        tag: box.tag,
        aad: aad,
      ),
      throwsA(isA<CryptoAuthenticationException>()),
    );
    expect(
      backend.aesGcmDecrypt(
        key: key,
        nonce: nonce,
        ciphertext: box.cipherText,
        tag: box.tag,
        aad: utf8.encode('a different path'),
      ),
      throwsA(isA<CryptoAuthenticationException>()),
    );
  });

  test('real HKDF-SHA256 produces 32 deterministic bytes', () async {
    final ikm = Uint8List.fromList(List<int>.generate(32, (i) => i));
    final salt = Uint8List.fromList(List<int>.generate(32, (i) => 255 - i));
    final info = utf8.encode('lifeos-file-v1|test');
    final first = await backend.hkdfSha256(ikm: ikm, salt: salt, info: info);
    final second = await backend.hkdfSha256(ikm: ikm, salt: salt, info: info);
    expect(first.length, 32);
    expect(first, second);
    expect(
      await backend.hkdfSha256(
        ikm: ikm,
        salt: salt,
        info: utf8.encode('lifeos-file-v1|other'),
      ),
      isNot(first),
    );
  });

  test('CSPRNG output has the requested lengths and differs per call', () {
    expect(backend.secureBytes(32).length, 32);
    expect(backend.secureBytes(12).length, 12);
    expect(backend.secureBytes(32), isNot(backend.secureBytes(32)));
    expect(
      () => backend.secureBytes(0),
      throwsA(
        isA<SyncException>().having(
          (error) => error.code,
          'code',
          SyncErrorCodes.invalidState,
        ),
      ),
    );
  });
}
