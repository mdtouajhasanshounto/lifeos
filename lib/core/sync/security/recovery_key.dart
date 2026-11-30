/// Phase 7 — user-held Recovery Key (Doc 07 §4.3).
///
/// 32 CSPRNG bytes → unpadded RFC 4648 Base32 (52 chars) + 4-char checksum,
/// shown in 4-char groups. The formatted string is secret: it is never
/// persisted, uploaded, logged, or included in `toString()`.
library;

import 'dart:typed_data';

import '../sync_status.dart';
import 'key_derivation.dart';

abstract final class _Base32 {
  static const String alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

  static String encode(List<int> bytes) {
    final out = StringBuffer();
    var buffer = 0;
    var bits = 0;
    for (final byte in bytes) {
      buffer = (buffer << 8) | byte;
      bits += 8;
      while (bits >= 5) {
        out.write(alphabet[(buffer >> (bits - 5)) & 31]);
        bits -= 5;
      }
    }
    if (bits > 0) out.write(alphabet[(buffer << (5 - bits)) & 31]);
    return out.toString();
  }

  /// Fail-closed decode: rejects non-alphabet chars, wrong length and
  /// non-canonical trailing bits.
  static Uint8List decode(String input) {
    var buffer = 0;
    var bits = 0;
    final out = <int>[];
    for (final char in input.codeUnits) {
      final value = alphabet.codeUnits.indexOf(char);
      if (value < 0) {
        throw const SyncException(
          SyncErrorCodes.recoveryKeyInvalid,
          'Recovery Key contains a non-Base32 character.',
        );
      }
      buffer = (buffer << 5) | value;
      bits += 5;
      if (bits >= 8) {
        out.add((buffer >> (bits - 8)) & 0xff);
        bits -= 8;
      }
    }
    if (bits > 0 && (buffer & ((1 << bits) - 1)) != 0) {
      throw const SyncException(
        SyncErrorCodes.recoveryKeyInvalid,
        'Recovery Key has non-canonical trailing bits.',
      );
    }
    return Uint8List.fromList(out);
  }
}

class RecoveryKey {
  RecoveryKey._(this._bytes, this.display);

  final Uint8List _bytes;

  /// 56 chars in 14 groups of four. Handle as a secret.
  final String display;

  static const int byteLength = 32;
  static const int checksumChars = 4;

  /// Fresh 32-byte CSPRNG key with checksum.
  static Future<RecoveryKey> generate({required CryptoBackend backend}) =>
      fromBytes(backend.secureBytes(byteLength), backend: backend);

  static Future<RecoveryKey> fromBytes(
    List<int> bytes, {
    required CryptoBackend backend,
  }) async {
    if (bytes.length != byteLength) {
      throw const SyncException(
        SyncErrorCodes.recoveryKeyInvalid,
        'Recovery Key must be exactly 32 bytes.',
      );
    }
    final key = Uint8List.fromList(bytes);
    final checksum = await _checksum(key, backend);
    return RecoveryKey._(key, _group('${_Base32.encode(key)}$checksum'));
  }

  /// Parses grouped or ungrouped input. Checksum is verified before the key
  /// is returned; a typo never yields a usable key.
  static Future<RecoveryKey> parse(
    String input, {
    required CryptoBackend backend,
  }) async {
    final compact = input
        .toUpperCase()
        .replaceAll('-', '')
        .replaceAll(RegExp(r'\s'), '');
    if (compact.length != 56) {
      throw const SyncException(
        SyncErrorCodes.recoveryKeyInvalid,
        'Recovery Key must have 56 characters.',
      );
    }
    final body = compact.substring(0, 52);
    final expected = compact.substring(52);
    final bytes = _Base32.decode(body);
    if (bytes.length != byteLength) {
      throw const SyncException(
        SyncErrorCodes.recoveryKeyInvalid,
        'Recovery Key body must decode to 32 bytes.',
      );
    }
    final actual = await _checksum(bytes, backend);
    if (actual != expected) {
      throw const SyncException(
        SyncErrorCodes.recoveryKeyInvalid,
        'Recovery Key checksum does not match.',
      );
    }
    return RecoveryKey._(bytes, _group(compact));
  }

  /// Returns a copy; mutating it cannot alter this instance.
  List<int> get bytes => Uint8List.fromList(_bytes);

  /// Safe for logs/UI previews.
  String get masked =>
      display.split('-').map((group) => '${group[0]}***').join('-');

  @override
  String toString() => 'RecoveryKey([redacted], ${masked.length} chars masked)';

  static Future<String> _checksum(List<int> key, CryptoBackend backend) async {
    final digest = await backend.sha256(key);
    final value = (digest[0] << 12) | (digest[1] << 4) | (digest[2] >> 4);
    final chars = StringBuffer();
    for (var shift = 15; shift >= 0; shift -= 5) {
      chars.write(_Base32.alphabet[(value >> shift) & 31]);
    }
    return chars.toString();
  }

  static String _group(String value) {
    final out = StringBuffer();
    for (var i = 0; i < value.length; i += 4) {
      if (i > 0) out.write('-');
      out.write(value.substring(i, i + 4));
    }
    return out.toString();
  }
}
