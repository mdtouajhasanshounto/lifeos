/// Phase 5 — privacy policy (Doc 03 §5.1/§5.2/§10, Doc 07 §11).
///
/// Three independent layers guard the backup payload:
/// 1. **Box exclusions** — local-only boxes are never opened.
/// 2. **Allowlists** — each module serializer copies only known fields, so a
///    new model field is excluded by default (fail-closed).
/// 3. **Forbidden-key guard** — a final invariant pass over the encoded payload
///    aborts the snapshot (`privacy_violation`) instead of silently filtering.
///
/// The guard intentionally does *not* include the field name `key`: it is a
/// structural field (`CollectionCategory.fields[].key`, `task.fields`) and
/// denying it would make a legitimate category unexportable. This is a
/// documented deviation from the literal deny-pattern list in Doc 03 §5.2.
library;

import 'package:lifeos/core/sync/sync_status.dart';

/// One field deliberately removed from a record, with the reason code that is
/// reported as redaction evidence.
class PrivacyExclusion {
  const PrivacyExclusion(this.path, this.reason);

  final String path;
  final String reason;

  Map<String, Object?> toMap() => {'path': path, 'reason': reason};

  @override
  String toString() => '$path ($reason)';
}

abstract final class PrivacyPolicy {
  static const int version = 1;

  /// Boxes that never enter a backup (Doc 03 §5.1, Doc 07 §11.1).
  ///
  /// `learned_fixes` and `nova_history` stay here until an explicit opt-in
  /// flag exists (Phase 6+); default is off.
  static const Set<String> excludedBoxes = {
    'clipboard',
    'content_data',
    'content_meta',
    'learned_fixes',
    'nova_history',
    'qr_history',
  };

  /// Boxes that belong to a module but are deferred to a later phase. They are
  /// reported (never silently dropped) and must not poison sibling records.
  static const Map<String, String> deferredBoxes = {
    'notes_media': 'media_deferred_phase_12',
  };

  /// Reason codes used by module serializers. Stable strings (no user data).
  static const String reasonPreciseLocation = 'precise_location_excluded';
  static const String reasonLocationName = 'location_name_excluded';
  static const String reasonVaultPin = 'vault_pin_excluded';
  static const String reasonClipboard = 'clipboard_text_excluded';
  static const String reasonLocalPath = 'local_path_excluded';
  static const String reasonAttachment = 'attachment_path_excluded';
  static const String reasonUnprocessedInbox = 'inbox_item_unprocessed';
  static const String reasonClipboardTree = 'clipboard_tree_excluded';
  static const String reasonUnknownField = 'field_not_in_allowlist';
  static const String reasonNullField = 'null_field_omitted';

  /// Keys denied at **any depth**. Compared after normalization (lowercase,
  /// `_`/`-`/space removed) so `_vault`, `apiKey` and `api_key` all match.
  static const Set<String> forbiddenKeys = {
    'pin',
    'password',
    'passwd',
    'passphrase',
    'secret',
    'token',
    'accesstoken',
    'refreshtoken',
    'apikey',
    'privatekey',
    'vault',
    'lat',
    'lng',
    'latitude',
    'longitude',
    'coords',
    'locationname',
    'lastclipboardtext',
    'clipboard',
    'clipboardtext',
    'path',
    'filepath',
    'imagepath',
    'coverimagepath',
    'backgroundimagepath',
    'attachmentpath',
  };

  /// Query parameter names whose values are stripped from URL strings.
  static const Set<String> secretQueryParams = {
    'token',
    'access_token',
    'refresh_token',
    'id_token',
    'api_key',
    'apikey',
    'key',
    'secret',
    'client_secret',
    'password',
    'passwd',
    'sig',
    'signature',
    'auth',
    'session',
  };

  static String normalizeKey(String key) =>
      key.toLowerCase().replaceAll(RegExp(r'[_\- ]'), '');

  static bool isForbiddenKey(String key) {
    final normalized = normalizeKey(key);
    // `__seeded__`, `_vault` style internal sentinels are never user data.
    if (normalized.startsWith('__')) return true;
    return forbiddenKeys.contains(normalized);
  }

  static bool isExcludedBox(String box) => excludedBoxes.contains(box);

  static String? deferReasonFor(String box) => deferredBoxes[box];

  /// Returns the first forbidden path (`$.data.token`) or `null`. Never
  /// includes the offending value, only the structural path.
  static String? firstForbiddenPath(Object? value, [String path = r'$']) {
    if (value is Map) {
      for (final entry in value.entries) {
        final key = entry.key.toString();
        final childPath = '$path.$key';
        if (isForbiddenKey(key)) return childPath;
        final nested = firstForbiddenPath(entry.value, childPath);
        if (nested != null) return nested;
      }
      return null;
    }
    if (value is List) {
      for (var i = 0; i < value.length; i++) {
        final nested = firstForbiddenPath(value[i], '$path[$i]');
        if (nested != null) return nested;
      }
    }
    return null;
  }

  /// Final invariant before an envelope is built. Throws
  /// `privacy_violation`; the message carries box/path only.
  static void assertClean(String box, Object? data) {
    final path = firstForbiddenPath(data);
    if (path != null) {
      throw SyncException(
        SyncErrorCodes.privacyViolation,
        'Privacy violation in box "$box" at $path.',
        details: {'box': box, 'path': path},
      );
    }
  }

  /// Removes secret query parameters from a URL. Returns the input unchanged
  /// when it is not a parseable absolute URI or has no query.
  static String redactUrlSecrets(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasQuery) return url;
    final keys = uri.queryParametersAll.keys;
    if (!keys.any((k) => secretQueryParams.contains(k.toLowerCase()))) {
      return url;
    }
    final kept = <String, List<String>>{};
    for (final entry in uri.queryParametersAll.entries) {
      if (secretQueryParams.contains(entry.key.toLowerCase())) continue;
      kept[entry.key] = entry.value;
    }
    final query = <String, String>{};
    for (final entry in kept.entries) {
      query[entry.key] = entry.value.first;
    }
    return uri
        .replace(queryParameters: query.isEmpty ? null : query)
        .toString();
  }

  static bool hasSecretQuery(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasQuery) return false;
    return uri.queryParametersAll.keys.any(
      (k) => secretQueryParams.contains(k.toLowerCase()),
    );
  }

  static bool looksLikeUrl(String key, String value) {
    final normalized = key.toLowerCase();
    if (!(normalized.endsWith('url') ||
        normalized.endsWith('uri') ||
        normalized.endsWith('link'))) {
      return false;
    }
    return value.startsWith('http://') || value.startsWith('https://');
  }
}
