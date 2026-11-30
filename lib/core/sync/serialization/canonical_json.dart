/// Phase 5 — deterministic, JSON-safe canonical encoding for the backup
/// envelope payload.
///
/// Differences from Phase 3's `SyncCanonical` (sidecar values, 64 KiB cap):
/// - a 1 MiB cap (Doc 03 §7 record hard limit);
/// - `DateTime` is converted to UTC ISO-8601 (seconds precision);
/// - nested values must be JSON-safe; anything else fails closed instead of
///   being silently stringified.
///
/// This encoder is pure: it never reads or writes a Hive box.
library;

import 'dart:convert';

import 'package:lifeos/core/sync/sync_models.dart';
import 'package:lifeos/core/sync/sync_status.dart';
import 'package:lifeos/services/hash.dart';

/// Unicode note: Dart's core library has no Unicode normalization API and the
/// project forbids adding dependencies in Phase 5, so NFC normalization is
/// **not** applied. Strings are serialized verbatim (line endings normalized),
/// which keeps identical device input byte-stable. Cross-device NFC convergence
/// is an explicitly documented Phase 5 limitation.
abstract final class CanonicalJson {
  static const int defaultMaxBytes = 1024 * 1024; // 1 MiB record hard cap
  static const int softMaxBytes = 256 * 1024;
  static const int maxDepth = 16;
  static const int maxListLength = 100000;
  static const int maxMapLength = 10000;

  /// JSON-safe upper bound (`Number.MAX_SAFE_INTEGER`).
  static const int maxSafeInt = 9007199254740991;

  static Object? normalize(Object? value, {int depth = 0, String path = r'$'}) {
    if (depth > maxDepth) {
      throw SyncException(
        SyncErrorCodes.unsupportedValue,
        'Value at $path is nested deeper than $maxDepth levels.',
      );
    }
    if (value == null) return null;
    if (value is bool) return value;
    if (value is String) {
      // Deterministic across platforms: CRLF and CR become LF. Content is
      // otherwise untouched (no trimming, no case folding).
      return value.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    }
    if (value is int) {
      if (value > maxSafeInt || value < -maxSafeInt) {
        throw SyncException(
          SyncErrorCodes.unsupportedValue,
          'Integer at $path exceeds the JSON-safe range.',
        );
      }
      return value;
    }
    if (value is double) {
      if (!value.isFinite) {
        throw SyncException(
          SyncErrorCodes.unsupportedValue,
          'Non-finite double at $path.',
        );
      }
      // `-0.0` and `0.0` must hash identically.
      return value == 0 ? 0.0 : value;
    }
    if (value is DateTime) return SyncTime.iso(value);
    if (value is List) {
      if (value.length > maxListLength) {
        throw SyncException(
          SyncErrorCodes.unsupportedValue,
          'List at $path is too long (${value.length}).',
        );
      }
      return <Object?>[
        for (var i = 0; i < value.length; i++)
          normalize(value[i], depth: depth + 1, path: '$path[$i]'),
      ];
    }
    if (value is Map) {
      if (value.length > maxMapLength) {
        throw SyncException(
          SyncErrorCodes.unsupportedValue,
          'Map at $path has too many keys (${value.length}).',
        );
      }
      final out = <String, Object?>{};
      for (final entry in value.entries) {
        final key = entry.key;
        if (key is! String) {
          throw SyncException(
            SyncErrorCodes.unsupportedValue,
            'Non-string map key at $path (${key.runtimeType}).',
          );
        }
        out[key] = normalize(entry.value, depth: depth + 1, path: '$path.$key');
      }
      return out;
    }
    // Typed models, Uint8List, Set, etc. are never guessed.
    throw SyncException(
      SyncErrorCodes.unsupportedValue,
      'Unsupported value type at $path (${value.runtimeType}).',
    );
  }

  /// Sorted-key, whitespace-free JSON. Throws [PayloadTooLargeException] when
  /// the UTF-8 representation exceeds [maxBytes].
  static String encode(Object? value, {int maxBytes = defaultMaxBytes}) {
    final normalized = normalize(value);
    final buffer = StringBuffer();
    _write(normalized, buffer);
    final text = buffer.toString();
    final bytes = utf8.encode(text).length;
    if (bytes > maxBytes) {
      throw PayloadTooLargeException(bytes, maxBytes);
    }
    return text;
  }

  static int byteLength(Object? value, {int maxBytes = defaultMaxBytes}) =>
      utf8.encode(encode(value, maxBytes: maxBytes)).length;

  /// Lowercase hex SHA-256 of the canonical UTF-8 bytes.
  static String hashHex(Object? value, {int maxBytes = defaultMaxBytes}) =>
      Sha256.hashHex(encode(value, maxBytes: maxBytes));

  /// `sha256:<hex>` — the envelope `hash` wire format.
  static String hashPrefixed(Object? value, {int maxBytes = defaultMaxBytes}) =>
      'sha256:${hashHex(value, maxBytes: maxBytes)}';

  static void _write(Object? value, StringBuffer out) {
    if (value == null) {
      out.write('null');
      return;
    }
    if (value is bool || value is int || value is double) {
      out.write(value.toString());
      return;
    }
    if (value is String) {
      out.write(jsonEncode(value));
      return;
    }
    if (value is List) {
      out.write('[');
      for (var i = 0; i < value.length; i++) {
        if (i > 0) out.write(',');
        _write(value[i], out);
      }
      out.write(']');
      return;
    }
    if (value is Map<String, Object?>) {
      final keys = value.keys.toList()..sort();
      out.write('{');
      for (var i = 0; i < keys.length; i++) {
        if (i > 0) out.write(',');
        out.write(jsonEncode(keys[i]));
        out.write(':');
        _write(value[keys[i]], out);
      }
      out.write('}');
      return;
    }
    throw SyncException(
      SyncErrorCodes.unsupportedValue,
      'Unsupported normalized type ${value.runtimeType}.',
    );
  }
}
