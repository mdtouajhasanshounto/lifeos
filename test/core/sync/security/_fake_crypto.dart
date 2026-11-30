// Test-only deterministic crypto. NOT secure; used solely to exercise
// envelope/keyring structure and fail-closed paths without slow real KDF runs.
import 'dart:typed_data';

import 'package:lifeos/core/sync/security/key_derivation.dart';
import 'package:lifeos/core/sync/security/kdf_profiles.dart';

/// Test-only probe. A `false` result exercises the fail-closed KDF path.
class FakeMemoryProbe implements KdfMemoryProbe {
  const FakeMemoryProbe([this.allowed = true]);

  final bool allowed;

  @override
  bool canAllocate(int kib) => allowed;
}

class FakeCryptoBackend implements CryptoBackend {
  int _counter = 17;

  final List<KdfParams> argonCalls = <KdfParams>[];
  final List<List<int>> hkdfCalls = <List<int>>[];

  @override
  Future<List<int>> argon2id({
    required List<int> password,
    required KdfParams params,
  }) async {
    argonCalls.add(params);
    return _mix([
      ...password,
      ...params.salt,
      params.m >> 8,
      params.m & 0xff,
      params.t,
      params.p,
      0xa2,
    ]);
  }

  @override
  Future<List<int>> hkdfSha256({
    required List<int> ikm,
    required List<int> salt,
    required List<int> info,
    int outputLength = 32,
  }) async {
    hkdfCalls.add(info);
    final out = _mix([...ikm, ...salt, ...info, 0x48]);
    return out.sublist(0, outputLength);
  }

  @override
  Future<List<int>> sha256(List<int> bytes) async => _mix([...bytes, 0x53]);

  @override
  Future<AeadBox> aesGcmEncrypt({
    required List<int> key,
    required List<int> nonce,
    required List<int> plaintext,
    required List<int> aad,
  }) async {
    final stream = _stream(key, nonce, plaintext.length);
    final cipherText = Uint8List(plaintext.length);
    for (var i = 0; i < plaintext.length; i++) {
      cipherText[i] = plaintext[i] ^ stream[i];
    }
    final tag = Uint8List.fromList(
      _mix([...cipherText, ...key, ...nonce, ...aad, 0x67]).sublist(0, 16),
    );
    return AeadBox(cipherText, tag);
  }

  @override
  Future<List<int>> aesGcmDecrypt({
    required List<int> key,
    required List<int> nonce,
    required List<int> ciphertext,
    required List<int> tag,
    required List<int> aad,
  }) async {
    final expected = Uint8List.fromList(
      _mix([...ciphertext, ...key, ...nonce, ...aad, 0x67]).sublist(0, 16),
    );
    var diff = 0;
    for (var i = 0; i < 16; i++) {
      diff |= expected[i] ^ tag[i];
    }
    if (diff != 0) throw const CryptoAuthenticationException();
    final stream = _stream(key, nonce, ciphertext.length);
    final plaintext = Uint8List(ciphertext.length);
    for (var i = 0; i < ciphertext.length; i++) {
      plaintext[i] = ciphertext[i] ^ stream[i];
    }
    return plaintext;
  }

  @override
  Uint8List secureBytes(int length) {
    final seed = _mix([_counter, length, 0x52]);
    final out = Uint8List(length);
    for (var i = 0; i < length; i++) {
      out[i] = seed[i % seed.length] ^ ((_counter + i) & 0xff);
    }
    _counter++;
    return out;
  }

  List<int> _stream(List<int> key, List<int> nonce, int length) {
    final out = <int>[];
    var block = 0;
    while (out.length < length) {
      out.addAll(_mix([...key, ...nonce, block, 0x11]));
      block++;
    }
    return out;
  }

  static List<int> _mix(List<int> input) {
    var a = 0x811c9dc5;
    var b = 0x1000193;
    for (final byte in input) {
      a = ((a ^ byte) * 0x01000193) & 0xffffffff;
      b = (b + byte + ((a << 5) & 0xffffffff)) & 0xffffffff;
    }
    final out = Uint8List(32);
    for (var i = 0; i < 32; i++) {
      a = ((a ^ (i + 0x9e)) * 0x01000193) & 0xffffffff;
      b = ((b + a + (i << 7)) & 0xffffffff);
      out[i] = (a ^ (b >> (i % 17)) ^ (b >> 13)) & 0xff;
    }
    return out;
  }
}
