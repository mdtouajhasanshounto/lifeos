/// Phase 5 — deterministic, JSON-safe canonical encoding for the backup
/// envelope payload.
///
/// Differences from Phase 3's `SyncCanonical` (sidecar values, 64 KiB cap):
/// - a 1 MiB cap (Doc 03 §7 record hard limit);
/// - `DateTime` is converted to UTC ISO-8601 (seconds precision);
/// - nested values are made JSON-safe losslessly where possible: Hive can
///   legitimately hold non-finite doubles, byte lists, int-keyed maps and
///   deeply nested trees, and one such value must never block the whole
///   backup (2026-12-20 phone failure: unsupported_value at snapshot).
///   Values JSON cannot represent are tagged (`__lifeos_type`) so restore
///   can recognise them; ordinary values encode exactly as before, so
///   existing record hashes do not change.
///
/// This encoder is pure: it never reads or writes a Hive box.
library;

import 'dart:convert';
import 'dart:typed_data';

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
  /// AI trees / subtask trees nest far past the old cap of 16; 64 still
  /// bounds pathological or cyclic structures.
  static const int maxDepth = 64;
  static const int maxListLength = 100000;
  static const int maxMapLength = 10000;

  /// JSON-safe upper bound (`Number.MAX_SAFE_INTEGER`).
  static const int maxSafeInt = 9007199254740991;

  static Object? normalize(Object? value, {int depth = 0, String path = r'$'}) {
    if (depth > maxDepth) {
      // Extremely deep (or cyclic) structure: keep a tagged marker instead
      // of blocking the whole backup.
      return <String, Object?>{
        '__lifeos_type': 'too_deep',
        'runtimeType': value.runtimeType.toString(),
      };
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
        return <String, Object?>{
          '__lifeos_type': 'bigint',
          'value': value.toString(),
        };
      }
      return value;
    }
    if (value is double) {
      if (!value.isFinite) {
        return <String, Object?>{
          '__lifeos_type': 'double',
          'value': value.isNaN
              ? 'NaN'
              : (value.isNegative ? '-Infinity' : 'Infinity'),
        };
      }
      // `-0.0` and `0.0` must hash identically.
      return value == 0 ? 0.0 : value;
    }
    if (value is DateTime) return SyncTime.iso(value);
    if (value is Uint8List) {
      return <String, Object?>{
        '__lifeos_type': 'bytes',
        'base64': base64Encode(value),
      };
    }
    if (value is List) {
      final items = value.length > maxListLength
          ? value.sublist(0, maxListLength)
          : value;
      return <Object?>[
        for (var i = 0; i < items.length; i++)
          normalize(items[i], depth: depth + 1, path: '$path[$i]'),
      ];
    }
    if (value is Set) {
      final items = <Object?>[
        for (final item in value)
          normalize(item, depth: depth + 1, path: path),
      ]..sort((a, b) => encode(a).compareTo(encode(b)));
      return <String, Object?>{'__lifeos_type': 'set', 'items': items};
    }
    if (value is Map) {
      final out = <String, Object?>{};
      for (final entry in value.entries) {
        // Hive maps can carry int keys (counts by index, etc.); JSON keys
        // are strings, so stringify deterministically, disambiguating
        // collisions instead of dropping a value.
        var key = entry.key.toString();
        if (out.containsKey(key)) {
          var suffix = 2;
          while (out.containsKey('$key#$suffix')) {
            suffix++;
          }
          key = '$key#$suffix';
        }
        out[key] = normalize(entry.value, depth: depth + 1, path: '$path.$key');
      }
      return out;
    }
    if (value is Enum) return value.name;
    // Typed models that know how to describe themselves.
    try {
      final dynamic model = value;
      final Object? mapped = model.toMap();
      if (mapped is Map) {
        return normalize(mapped, depth: depth + 1, path: path);
      }
    } catch (_) {
      // Fall through to the tagged marker below.
    }
    try {
      final dynamic model = value;
      final Object? json = model.toJson();
      if (json is Map || json is List || json is String || json is num) {
        return normalize(json, depth: depth + 1, path: path);
      }
    } catch (_) {
      // Fall through to the tagged marker below.
    }
    // Last resort: keep the type and its text form. One odd value must not
    // block every other record in the backup.
    return <String, Object?>{
      '__lifeos_type': 'object',
      'runtimeType': value.runtimeType.toString(),
      'value': value.toString(),
    };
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
