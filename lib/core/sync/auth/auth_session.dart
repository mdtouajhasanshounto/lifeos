/// Phase 6 — credential/session value types.
///
/// Nothing here can print a secret: [AuthCredential] and [AuthSession] override
/// `toString()` and expose only a redacted map. Callers that need the raw token
/// for a future transport must call the explicitly named [AuthCredential.reveal].
library;

import 'package:lifeos/core/sync/sync_status.dart';

/// Credential acquisition mechanism. The sync engine only knows the provider
/// interface, never the concrete mechanism (Doc 02 §C5).
enum AuthMode {
  pat('pat'),
  deviceFlow('device_flow'),
  backendExchange('backend_exchange');

  const AuthMode(this.wire);

  final String wire;

  static AuthMode? fromWire(String? value) => switch (value) {
    'pat' => AuthMode.pat,
    'device_flow' => AuthMode.deviceFlow,
    'backend_exchange' => AuthMode.backendExchange,
    _ => null,
  };
}

/// Observable auth lifecycle. Used by [GitHubAuthProvider.changes].
enum AuthState {
  disconnected('disconnected'),
  connecting('connecting'),
  connected('connected'),
  expired('expired'),
  error('error');

  const AuthState(this.wire);

  final String wire;
}

/// Least-privilege GitHub scopes (Doc 10 Phase 6).
abstract final class GitHubScopes {
  /// Full private-repo access; implies `public_repo`.
  static const String repo = 'repo';

  /// Public repositories only.
  static const String publicRepo = 'public_repo';

  /// Required for the transport's `GET /user` validation (Doc 06).
  static const String readUser = 'read:user';

  static const Set<String> defaultRequired = {repo, readUser};

  static bool satisfies(Set<String> granted, Set<String> required) =>
      granted.containsAll(required) ||
      (granted.contains(repo) &&
          required.every(
            (scope) => scope == publicRepo || granted.contains(scope),
          ));
}

/// A secret plus its non-secret metadata. Never logged, never serialized by
/// `toMap()`. [expiresAt] is UTC; `null` means non-expiring (dev PAT).
class AuthCredential {
  const AuthCredential({
    required this.token,
    required this.mode,
    required this.scopes,
    this.expiresAt,
  });

  final String token;
  final AuthMode mode;
  final Set<String> scopes;
  final DateTime? expiresAt;

  /// Explicit, loud accessor for the transport layer. Do not log the result.
  String reveal() => token;

  bool isExpiredAt(DateTime now) =>
      expiresAt != null && !now.isBefore(expiresAt!.toUtc());

  bool hasScopes(Set<String> required) =>
      GitHubScopes.satisfies(scopes, required);

  /// Serialized only by [TokenStore] into encrypted storage; never in logs.
  Map<String, Object?> toStoredMap() => <String, Object?>{
    'v': 1,
    'mode': mode.wire,
    'scopes': scopes.toList()..sort(),
    if (expiresAt != null) 'expiresAt': expiresAt!.toUtc().toIso8601String(),
    'token': token,
  };

  /// Fail-closed parser. Returns `null` for any unknown/partial shape.
  static AuthCredential? fromStoredMap(Object? raw) {
    if (raw is! Map) return null;
    if (raw['v'] != 1) return null;
    final token = raw['token'];
    if (token is! String || token.isEmpty) return null;
    final mode = AuthMode.fromWire(raw['mode'] as String?);
    if (mode == null) return null;
    final rawScopes = raw['scopes'];
    if (rawScopes is! List) return null;
    final scopes = <String>{};
    for (final scope in rawScopes) {
      if (scope is! String || scope.isEmpty) return null;
      scopes.add(scope);
    }
    DateTime? expiresAt;
    final rawExpiry = raw['expiresAt'];
    if (rawExpiry != null) {
      if (rawExpiry is! String) return null;
      expiresAt = DateTime.tryParse(rawExpiry)?.toUtc();
      if (expiresAt == null) return null;
    }
    return AuthCredential(
      token: token,
      mode: mode,
      scopes: Set.unmodifiable(scopes),
      expiresAt: expiresAt,
    );
  }

  Map<String, Object?> toRedactedMap() => <String, Object?>{
    'mode': mode.wire,
    'scopes': scopes.toList()..sort(),
    if (expiresAt != null) 'expiresAt': expiresAt!.toUtc().toIso8601String(),
    'token': '***',
  };

  @override
  String toString() => 'AuthCredential(${toRedactedMap()})';
}

/// An authenticated session. [connectedAt] is supplied by the provider's
/// clock injection, never invented by the value type.
class AuthSession {
  const AuthSession({
    required this.providerId,
    required this.credential,
    required this.connectedAt,
    this.login,
  });

  final String providerId;
  final AuthCredential credential;
  final DateTime connectedAt;

  /// Optional non-secret GitHub login, when a transport already validated it.
  final String? login;

  AuthMode get mode => credential.mode;

  bool isExpiredAt(DateTime now) => credential.isExpiredAt(now);

  bool hasRequiredScopes(Set<String> required) =>
      credential.hasScopes(required);

  Map<String, Object?> toRedactedMap() => <String, Object?>{
    'providerId': providerId,
    'connectedAt': connectedAt.toUtc().toIso8601String(),
    if (login != null) 'login': login,
    'credential': credential.toRedactedMap(),
  };

  @override
  String toString() => 'AuthSession(${toRedactedMap()})';

  /// Creates a fresh session after a refresh, keeping provider identity.
  /// The caller supplies the clock value so tests stay deterministic.
  AuthSession withCredential(AuthCredential next, DateTime connectedAt) =>
      AuthSession(
        providerId: providerId,
        credential: next,
        connectedAt: connectedAt.toUtc(),
        login: login,
      );
}

/// Typed errors for auth failures. Messages and details never carry secrets.
class AuthException extends SyncException {
  const AuthException(super.code, super.message, {super.details});

  static AuthException required(String providerId) => AuthException(
    SyncErrorCodes.authRequired,
    'No stored GitHub credential for provider "$providerId".',
    details: <String, Object?>{'providerId': providerId},
  );

  static AuthException scopeMissing(String providerId) => AuthException(
    SyncErrorCodes.authScopeMissing,
    'GitHub credential for provider "$providerId" lacks required scopes.',
    details: <String, Object?>{'providerId': providerId},
  );

  static AuthException expired(String providerId) => AuthException(
    SyncErrorCodes.authExpired,
    'GitHub credential for provider "$providerId" has expired.',
    details: <String, Object?>{'providerId': providerId},
  );

  static AuthException denied(String providerId) => AuthException(
    SyncErrorCodes.authDenied,
    'GitHub authorization was denied for provider "$providerId".',
    details: <String, Object?>{'providerId': providerId},
  );

  static AuthException unsupported(String providerId, String reason) =>
      AuthException(
        SyncErrorCodes.authUnsupported,
        'GitHub provider "$providerId" is unavailable: $reason',
        details: <String, Object?>{'providerId': providerId},
      );

  static AuthException modeUnsupported(String providerId, AuthMode mode) =>
      AuthException(
        SyncErrorCodes.authModeUnsupported,
        'Provider "$providerId" does not support mode ${mode.wire}.',
        details: <String, Object?>{'providerId': providerId, 'mode': mode.wire},
      );

  static AuthException invalidCredential(String providerId) => AuthException(
    SyncErrorCodes.invalidCredential,
    'Stored GitHub credential for provider "$providerId" is malformed.',
    details: <String, Object?>{'providerId': providerId},
  );
}
