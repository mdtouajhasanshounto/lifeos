/// Phase 6 — dev PAT provider (Doc 02 §C5, Doc 10 Phase 6).
///
/// The PAT is accepted through [submitPat], validated, and handed straight to
/// the [TokenStore]; it is never placed in an exception, log, stream event or
/// redacted map. `connect()` only *restores* an already stored credential.
library;

import 'dart:async';

import 'package:lifeos/core/sync/auth/auth_session.dart';
import 'package:lifeos/core/sync/auth/github_auth_provider.dart';
import 'package:lifeos/core/sync/auth/token_store.dart';
import 'package:lifeos/core/sync/sync_status.dart';

class PatAuthProvider implements GitHubAuthProvider {
  PatAuthProvider({
    required this.store,
    this.id = 'pat',
    Set<String> requiredScopes = const {},
    DateTime Function()? clock,
    void Function(String message)? logger,
  }) : _requiredScopes = requiredScopes.isEmpty
           ? GitHubScopes.defaultRequired
           : requiredScopes,
       _clock = clock ?? DateTime.now,
       // ignore: prefer_initializing_formals — keep `logger` as the public parameter name.
       _logger = logger;

  @override
  final String id;

  /// The PAT is the only mode; no network, no OAuth client id.
  @override
  Set<AuthMode> get supportedModes => const {AuthMode.pat};

  final TokenStore store;
  final Set<String> _requiredScopes;
  final DateTime Function() _clock;
  final void Function(String message)? _logger;
  final StreamController<AuthState> _states =
      StreamController<AuthState>.broadcast();

  @override
  Stream<AuthState> get changes => _states.stream;

  void _emit(AuthState state) {
    if (!_states.isClosed) _states.add(state);
  }

  void _log(String message) => _logger?.call(message);

  /// Dev-only credential intake. Returns a redacted session; a rejected token
  /// is never persisted.
  Future<AuthSession> submitPat(String rawToken) async {
    _emit(AuthState.connecting);
    try {
      final token = rawToken.trim();
      if (token.isEmpty || RegExp(r'\s').hasMatch(token)) {
        throw AuthException.invalidCredential(id);
      }
      final credential = AuthCredential(
        token: token,
        mode: AuthMode.pat,
        // A classic `repo` PAT implies `public_repo`; `read:user` is required
        // by the transport's identity check (Doc 06).
        scopes: <String>{..._requiredScopes, GitHubScopes.publicRepo},
      );
      if (!credential.hasScopes(_requiredScopes)) {
        throw AuthException.scopeMissing(id);
      }
      await store.write(credential);
      final session = _sessionOf(credential);
      _log('pat_accepted provider=$id');
      _emit(AuthState.connected);
      return session;
    } on SyncException catch (error) {
      _log('pat_rejected=${error.code} provider=$id');
      _emit(AuthState.error);
      rethrow;
    }
  }

  @override
  Future<AuthSession?> current() async {
    final credential = await store.read();
    if (credential == null) return null;
    return _sessionOf(credential);
  }

  @override
  Future<AuthSession> connect(AuthMode mode) async {
    if (mode != AuthMode.pat) throw AuthException.modeUnsupported(id, mode);
    _emit(AuthState.connecting);
    final session = await restore();
    _emit(AuthState.connected);
    return session;
  }

  /// Restores the stored credential with full validation.
  Future<AuthSession> restore() async {
    final credential = await store.read();
    if (credential == null) throw AuthException.required(id);
    if (credential.mode != AuthMode.pat) {
      throw AuthException.invalidCredential(id);
    }
    if (credential.isExpiredAt(_clock())) throw AuthException.expired(id);
    if (!credential.hasScopes(_requiredScopes)) {
      throw AuthException.scopeMissing(id);
    }
    return _sessionOf(credential);
  }

  @override
  Future<AuthSession> ensureFresh() => restore();

  @override
  Future<void> disconnect() async {
    await store.clear();
    _emit(AuthState.disconnected);
  }

  /// A PAT cannot be refreshed in-app; re-auth is the only safe path.
  bool get supportsRefresh => false;

  AuthSession _sessionOf(AuthCredential credential) => AuthSession(
    providerId: id,
    credential: credential,
    connectedAt: _clock().toUtc(),
  );

  Future<void> dispose() => _states.close();
}
