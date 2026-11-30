/// Phase 7 — pinned Argon2id profiles and manifest parameter validation.
///
/// Device RAM never changes parameters silently. A manifest is either a new,
/// fully pinned profile, or a legacy backup whose exact `kdfParams` are
/// authoritative. Anything else fails closed with `kdf_profile_mismatch`.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../sync_status.dart';

abstract final class KdfAlgorithmIds {
  static const String argon2id = 'argon2id';
  static const String legacy = 'argon2id-legacy';
}

/// Argon2id parameters. [m] is KiB (Doc 07 §6 uses KiB, not MiB).
class KdfParams {
  KdfParams({
    required this.m,
    required this.t,
    required this.p,
    required List<int> salt,
  }) : salt = Uint8List.fromList(salt) {
    _validate();
  }

  final int m;
  final int t;
  final int p;

  /// Per-backup 16..64 byte CSPRNG salt. Generated as 32 bytes by new backups.
  final Uint8List salt;

  void _validate() {
    if (p < 1 || t < 1 || m < 8 * p || m > (1 << 20)) {
      throw const SyncException(
        SyncErrorCodes.kdfProfileMismatch,
        'Argon2id parameters are outside the supported range.',
      );
    }
    if (salt.length < 16 || salt.length > 64) {
      throw const SyncException(
        SyncErrorCodes.kdfProfileMismatch,
        'KDF salt must be 16..64 bytes.',
      );
    }
  }

  Map<String, Object?> toMap() => <String, Object?>{
    'm': m,
    't': t,
    'p': p,
    'saltB64': base64.encode(salt),
  };

  /// Fail-closed parser. Never fills in missing fields or rounds parameters.
  factory KdfParams.fromMap(Object? raw) {
    if (raw is! Map) {
      throw const SyncException(
        SyncErrorCodes.kdfProfileMismatch,
        'kdfParams is missing or malformed.',
      );
    }
    final m = (raw['m'] as num?)?.toInt();
    final t = (raw['t'] as num?)?.toInt();
    final p = (raw['p'] as num?)?.toInt();
    final rawSalt = raw['saltB64'];
    if (m == null || t == null || p == null || rawSalt is! String) {
      throw const SyncException(
        SyncErrorCodes.kdfProfileMismatch,
        'kdfParams is incomplete.',
      );
    }
    Uint8List salt;
    try {
      salt = Uint8List.fromList(base64.decode(rawSalt));
    } on FormatException {
      throw const SyncException(
        SyncErrorCodes.kdfProfileMismatch,
        'kdfParams.saltB64 is not valid base64.',
      );
    }
    return KdfParams(m: m, t: t, p: p, salt: salt);
  }

  @override
  bool operator ==(Object other) =>
      other is KdfParams &&
      other.m == m &&
      other.t == t &&
      other.p == p &&
      _bytesEqual(other.salt, salt);

  @override
  int get hashCode => Object.hash(m, t, p, Object.hashAll(salt));

  /// Salt is public metadata; wrapped keys and passphrases are never in params.
  @override
  String toString() => 'KdfParams(m: $m, t: $t, p: $p, salt: ${salt.length} B)';

  static bool _bytesEqual(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}

/// One immutable, supported profile. [legacy] is a read-only compatibility
/// view created from exact old-backup parameters.
class KdfProfile {
  const KdfProfile._({
    required this.id,
    required this.m,
    required this.t,
    required this.p,
    required this.legacy,
  });

  final String id;
  final int m;
  final int t;
  final int p;
  final bool legacy;

  bool matches(KdfParams params) =>
      legacy || (params.m == m && params.t == t && params.p == p);

  /// Default; target ≥3 GB RAM.
  static const KdfProfile defaultProfile = KdfProfile._(
    id: 'argon2id-64m-t3-p4',
    m: 65536,
    t: 3,
    p: 4,
    legacy: false,
  );

  /// 2 GB class. Must be chosen explicitly by the user with a warning.
  static const KdfProfile lowRam = KdfProfile._(
    id: 'argon2id-32m-t3-p2',
    m: 32768,
    t: 3,
    p: 2,
    legacy: false,
  );

  /// Future/high-memory profile. Existing backups are unaffected.
  static const KdfProfile highMemory = KdfProfile._(
    id: 'argon2id-128m-t4-p4',
    m: 131072,
    t: 4,
    p: 4,
    legacy: false,
  );

  static const List<KdfProfile> supported = <KdfProfile>[
    defaultProfile,
    lowRam,
    highMemory,
  ];

  static KdfProfile? byId(String id) {
    for (final profile in supported) {
      if (profile.id == id) return profile;
    }
    return null;
  }

  /// Read-only compatibility path: the old parameters are the only truth.
  static KdfProfile legacyFrom(KdfParams params) => KdfProfile._(
    id: KdfAlgorithmIds.legacy,
    m: params.m,
    t: params.t,
    p: params.p,
    legacy: true,
  );

  @override
  String toString() => 'KdfProfile($id, m=$m KiB, t=$t, p=$p)';
}

/// Resolves the profile a restore MUST use. No RAM-based adjustment exists.
KdfProfile resolveKdfProfile({
  required String? profileId,
  required KdfParams params,
  required bool? pinned,
}) {
  if (pinned == true) {
    if (profileId == null || profileId.isEmpty) {
      throw const SyncException(
        SyncErrorCodes.kdfProfileMismatch,
        'Pinned manifest has no kdfProfileId.',
      );
    }
    final profile = KdfProfile.byId(profileId);
    if (profile == null) {
      throw SyncException(
        SyncErrorCodes.kdfProfileMismatch,
        'Unsupported kdfProfileId "$profileId".',
      );
    }
    if (!profile.matches(params)) {
      throw SyncException(
        SyncErrorCodes.kdfProfileMismatch,
        'kdfParams do not match pinned profile "$profileId".',
      );
    }
    return profile;
  }

  // Legacy path: both fields absent means the old exact params are binding.
  // A present profile id or an explicit pinned=false on a new manifest is
  // malformed, not a license to downgrade.
  if (pinned == null && (profileId == null || profileId.isEmpty)) {
    return KdfProfile.legacyFrom(params);
  }
  throw const SyncException(
    SyncErrorCodes.kdfProfileMismatch,
    'Manifest KDF pinning is absent or inconsistent.',
  );
}
