/// Phase 7 — versioned binary file envelope (Doc 07 §5.1).
///
/// Layout: magic(8) | version(1) | alg(1) | keyIdLen(1) | keyId(n)
///         | fileSalt(32) | nonce(12) | ciphertext(m) | tag(16)
///
/// AAD binds every header byte plus canonicalPath and formatVersion, so a
/// shard cannot be moved to another path or downgraded without detection.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../sync_status.dart';
import 'key_derivation.dart';

abstract final class FileEnvelopeFormat {
  static const List<int> magic = <int>[
    0x4c, 0x49, 0x46, 0x45, 0x4f, 0x53, 0x31, 0x00, // "LIFEOS1\0"
  ];
  static const int version = 1;
  static const int algAes256Gcm = 1;
  static const int saltLength = 32;
  static const int nonceLength = 12;
  static const int tagLength = 16;
  static const int maxKeyIdLength = 32;
  static const int maxPathBytes = 4096;
  static const int maxBytes = 64 * 1024 * 1024;
}

/// Parsed, validated header. No key material is stored here.
class FileEnvelopeHeader {
  const FileEnvelopeHeader({
    required this.keyId,
    required this.fileSalt,
    required this.nonce,
    required this.cipherTextOffset,
    required this.cipherTextLength,
  });

  final String keyId;
  final Uint8List fileSalt;
  final Uint8List nonce;
  final int cipherTextOffset;
  final int cipherTextLength;

  @override
  String toString() =>
      'FileEnvelopeHeader(keyId: $keyId, $cipherTextLength B ct)';
}

class FileEnvelopeCodec {
  const FileEnvelopeCodec(this.backend);

  final CryptoBackend backend;

  /// Assembles the binary envelope from an already-authenticated AEAD box.
  /// The caller derives [subkey] with HKDF from the MK, [fileSalt] and path.
  Future<Uint8List> encode({
    required String keyId,
    required List<int> fileSalt,
    required List<int> nonce,
    required String canonicalPath,
    required int formatVersion,
    required List<int> subkey,
    required List<int> plaintext,
  }) async {
    final keyIdBytes = _validatedKeyId(keyId);
    final salt = Uint8List.fromList(fileSalt);
    final nonceBytes = Uint8List.fromList(nonce);
    _checkSalt(salt);
    _checkNonce(nonceBytes);
    final pathBytes = _validatedPath(canonicalPath);
    _checkFormatVersion(formatVersion);
    if (subkey.length != 32) {
      throw const SyncException(
        SyncErrorCodes.encryptionKeyInvalid,
        'File subkey must be 32 bytes.',
      );
    }
    final aad = aadFor(
      keyId: keyIdBytes,
      fileSalt: salt,
      nonce: nonceBytes,
      canonicalPathBytes: pathBytes,
      formatVersion: formatVersion,
    );
    final box = await backend.aesGcmEncrypt(
      key: subkey,
      nonce: nonceBytes,
      plaintext: plaintext,
      aad: aad,
    );
    if (box.tag.length != FileEnvelopeFormat.tagLength) {
      throw const SyncException(
        SyncErrorCodes.integrityFailed,
        'AES-GCM tag has an unexpected length.',
      );
    }
    final headerLength = 11 + keyIdBytes.length + 32 + 12;
    final total = headerLength + box.cipherText.length + box.tag.length;
    if (total > FileEnvelopeFormat.maxBytes) {
      throw const SyncException(
        SyncErrorCodes.payloadTooLarge,
        'Encrypted file exceeds the Phase 7 hard size cap.',
      );
    }
    final out = Uint8List(total);
    var offset = 0;
    out.setAll(offset, FileEnvelopeFormat.magic);
    offset += FileEnvelopeFormat.magic.length;
    out[offset++] = FileEnvelopeFormat.version;
    out[offset++] = FileEnvelopeFormat.algAes256Gcm;
    out[offset++] = keyIdBytes.length;
    out.setAll(offset, keyIdBytes);
    offset += keyIdBytes.length;
    out.setAll(offset, salt);
    offset += salt.length;
    out.setAll(offset, nonceBytes);
    offset += nonceBytes.length;
    out.setAll(offset, box.cipherText);
    offset += box.cipherText.length;
    out.setAll(offset, box.tag);
    return out;
  }

  /// Verifies the full buffer before returning any plaintext.
  Future<List<int>> decode({
    required Uint8List bytes,
    required String canonicalPath,
    required int formatVersion,
    required List<int> subkey,
  }) async {
    if (bytes.length > FileEnvelopeFormat.maxBytes) {
      throw const SyncException(
        SyncErrorCodes.payloadTooLarge,
        'Encrypted file exceeds the Phase 7 hard size cap.',
      );
    }
    final header = parse(bytes);
    final pathBytes = _validatedPath(canonicalPath);
    _checkFormatVersion(formatVersion);
    if (subkey.length != 32) {
      throw const SyncException(
        SyncErrorCodes.encryptionKeyInvalid,
        'File subkey must be 32 bytes.',
      );
    }
    final cipherText = Uint8List.sublistView(
      bytes,
      header.cipherTextOffset,
      header.cipherTextOffset + header.cipherTextLength,
    );
    final tag = Uint8List.sublistView(
      bytes,
      header.cipherTextOffset + header.cipherTextLength,
      bytes.length,
    );
    final aad = aadFor(
      keyId: utf8.encode(header.keyId),
      fileSalt: header.fileSalt,
      nonce: header.nonce,
      canonicalPathBytes: pathBytes,
      formatVersion: formatVersion,
    );
    try {
      return await backend.aesGcmDecrypt(
        key: subkey,
        nonce: header.nonce,
        ciphertext: cipherText,
        tag: tag,
        aad: aad,
      );
    } on CryptoAuthenticationException {
      throw const SyncException(
        SyncErrorCodes.integrityFailed,
        'File envelope authentication failed; no plaintext was returned.',
      );
    }
  }

  /// Fail-closed structural parser. Never trusts an unsupported version/alg.
  static FileEnvelopeHeader parse(Uint8List bytes) {
    final minLength = 11 + 1 + 32 + 12 + FileEnvelopeFormat.tagLength;
    if (bytes.length < minLength) {
      throw const SyncException(
        SyncErrorCodes.unsupportedEnvelope,
        'File envelope is truncated.',
      );
    }
    for (var i = 0; i < FileEnvelopeFormat.magic.length; i++) {
      if (bytes[i] != FileEnvelopeFormat.magic[i]) {
        throw const SyncException(
          SyncErrorCodes.unsupportedEnvelope,
          'File envelope magic does not match.',
        );
      }
    }
    if (bytes[8] != FileEnvelopeFormat.version) {
      throw const SyncException(
        SyncErrorCodes.unsupportedEnvelope,
        'Unsupported file envelope version.',
      );
    }
    if (bytes[9] != FileEnvelopeFormat.algAes256Gcm) {
      throw const SyncException(
        SyncErrorCodes.unsupportedEnvelope,
        'Unsupported file envelope algorithm.',
      );
    }
    final keyIdLen = bytes[10];
    if (keyIdLen < 1 || keyIdLen > FileEnvelopeFormat.maxKeyIdLength) {
      throw const SyncException(
        SyncErrorCodes.unsupportedEnvelope,
        'File envelope keyId length is invalid.',
      );
    }
    String keyId;
    try {
      keyId = utf8.decode(Uint8List.sublistView(bytes, 11, 11 + keyIdLen));
    } on FormatException {
      throw const SyncException(
        SyncErrorCodes.unsupportedEnvelope,
        'File envelope keyId is not valid UTF-8.',
      );
    }
    if (keyId.isEmpty ||
        keyId.length > FileEnvelopeFormat.maxKeyIdLength ||
        !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(keyId)) {
      throw const SyncException(
        SyncErrorCodes.unsupportedEnvelope,
        'File envelope keyId is invalid.',
      );
    }
    var offset = 11 + keyIdLen;
    final salt = Uint8List.fromList(
      Uint8List.sublistView(
        bytes,
        offset,
        offset + FileEnvelopeFormat.saltLength,
      ),
    );
    offset += FileEnvelopeFormat.saltLength;
    final nonce = Uint8List.fromList(
      Uint8List.sublistView(
        bytes,
        offset,
        offset + FileEnvelopeFormat.nonceLength,
      ),
    );
    offset += FileEnvelopeFormat.nonceLength;
    final cipherTextLength =
        bytes.length - offset - FileEnvelopeFormat.tagLength;
    if (cipherTextLength < 0) {
      throw const SyncException(
        SyncErrorCodes.unsupportedEnvelope,
        'File envelope is truncated after the nonce.',
      );
    }
    return FileEnvelopeHeader(
      keyId: keyId,
      fileSalt: salt,
      nonce: nonce,
      cipherTextOffset: offset,
      cipherTextLength: cipherTextLength,
    );
  }

  /// magic | version | alg | keyIdLen | keyId | salt | nonce
  /// | pathLen(4 LE) | path | formatVersion(4 LE).
  static List<int> aadFor({
    required List<int> keyId,
    required List<int> fileSalt,
    required List<int> nonce,
    required List<int> canonicalPathBytes,
    required int formatVersion,
  }) {
    final builder = BytesBuilder(copy: true)
      ..add(FileEnvelopeFormat.magic)
      ..addByte(FileEnvelopeFormat.version)
      ..addByte(FileEnvelopeFormat.algAes256Gcm)
      ..addByte(keyId.length)
      ..add(keyId)
      ..add(fileSalt)
      ..add(nonce)
      ..add(_uint32Le(canonicalPathBytes.length))
      ..add(canonicalPathBytes)
      ..add(_uint32Le(formatVersion));
    return builder.takeBytes();
  }

  static Uint8List _uint32Le(int value) {
    final out = Uint8List(4);
    out.buffer.asByteData().setUint32(0, value, Endian.little);
    return out;
  }

  static List<int> _validatedKeyId(String keyId) {
    if (keyId.isEmpty ||
        keyId.length > FileEnvelopeFormat.maxKeyIdLength ||
        !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(keyId)) {
      throw const SyncException(
        SyncErrorCodes.invalidState,
        'keyId must be 1..32 safe ASCII characters.',
      );
    }
    return utf8.encode(keyId);
  }

  static List<int> _validatedPath(String path) {
    final bytes = utf8.encode(path);
    if (bytes.isEmpty || bytes.length > FileEnvelopeFormat.maxPathBytes) {
      throw const SyncException(
        SyncErrorCodes.invalidState,
        'canonicalPath must be 1..4096 UTF-8 bytes.',
      );
    }
    return bytes;
  }

  static void _checkSalt(List<int> salt) {
    if (salt.length != FileEnvelopeFormat.saltLength) {
      throw const SyncException(
        SyncErrorCodes.invalidState,
        'fileSalt must be 32 bytes.',
      );
    }
  }

  static void _checkNonce(List<int> nonce) {
    if (nonce.length != FileEnvelopeFormat.nonceLength) {
      throw const SyncException(
        SyncErrorCodes.integrityFailed,
        'nonce must be 12 bytes.',
      );
    }
  }

  static void _checkFormatVersion(int version) {
    if (version < 1 || version > 0xffffffff) {
      throw const SyncException(
        SyncErrorCodes.unsupportedSchema,
        'formatVersion is outside the supported range.',
      );
    }
  }
}
