/// Phase 6 — provider-agnostic GitHub auth contract (Doc 02 §C5).
///
/// The sync engine depends only on [GitHubAuthProvider]. Concrete mechanisms
/// (dev PAT, OAuth Device Flow, backend exchange) are swappable without any
/// engine rewrite. No method accepts or returns a raw secret except through
/// [AuthCredential.reveal], which the transport calls explicitly.
library;

import 'dart:async';

import 'package:lifeos/core/sync/auth/auth_session.dart';
import 'package:lifeos/core/sync/sync_status.dart';

abstract interface class GitHubAuthProvider {
  /// Stable, non-secret identifier (`pat`, `device_flow`, `backend`).
  String get id;

  /// Modes this provider can actually perform.
  Set<AuthMode> get supportedModes;

  Future<AuthSession?> current();

  /// Acquires (or restores) a credential. Implementations must reject modes
  /// they do not support with [SyncErrorCodes.authModeUnsupported].
  Future<AuthSession> connect(AuthMode mode);

  /// Returns a usable session or throws a typed auth exception.
  Future<AuthSession> ensureFresh();

  /// Purges the stored credential. Must be safe to call repeatedly.
  Future<void> disconnect();

  Stream<AuthState> get changes;
}

/// Thin coordinator for provider selection and state broadcasting.
///
/// [logger] is only ever called with structural messages (provider id, mode,
/// state) — never with a token, user code or device code.
class AuthCoordinator {
  AuthCoordinator({
    required Iterable<GitHubAuthProvider> providers,
    required String providerId,
    DateTime Function()? clock,
    void Function(String message)? logger,
  }) : _providers = <String, GitHubAuthProvider>{
         for (final provider in providers) provider.id: provider,
       },
       _activeId = providerId,
       _clock = clock ?? DateTime.now,
       // ignore: prefer_initializing_formals — keep `logger` as the public parameter name.
       _logger = logger {
    if (!_providers.containsKey(providerId)) {
      throw AuthException.unsupported(providerId, 'unknown provider');
    }
  }

  final Map<String, GitHubAuthProvider> _providers;
  String _activeId;
  final DateTime Function() _clock;
  final void Function(String message)? _logger;
  final StreamController<AuthState> _states =
      StreamController<AuthState>.broadcast();

  String get activeProviderId => _activeId;

  Iterable<String> get providerIds => _providers.keys;

  Stream<AuthState> get changes => _states.stream;

  bool get isClosed => _states.isClosed;

  /// Switches mechanism without touching credentials. Returns `false` for an
  /// unknown id so callers cannot accidentally fall back to a stub provider.
  bool select(String providerId) {
    if (!_providers.containsKey(providerId)) return false;
    _activeId = providerId;
    return true;
  }

  GitHubAuthProvider get _active => _providers[_activeId]!;

  void _emit(AuthState state) {
    if (!_states.isClosed) {
      _states.add(state);
      _log('auth_state=${state.wire} provider=$_activeId');
    }
  }

  void _log(String message) => _logger?.call(message);

  Future<AuthSession?> current() => _active.current();

  Future<AuthSession> connect(AuthMode mode) async {
    if (!_active.supportedModes.contains(mode)) {
      throw AuthException.modeUnsupported(_activeId, mode);
    }
    _emit(AuthState.connecting);
    try {
      final session = await _active.connect(mode);
      if (!session.hasRequiredScopes(GitHubScopes.defaultRequired)) {
        throw AuthException.scopeMissing(_activeId);
      }
      _emit(AuthState.connected);
      return session;
    } on SyncException catch (error) {
      _log('auth_error=${error.code} provider=$_activeId');
      _emit(
        error.code == SyncErrorCodes.authExpired
            ? AuthState.expired
            : AuthState.error,
      );
      rethrow;
    }
  }

  Future<AuthSession> ensureFresh() async {
    final session = await _active.ensureFresh();
    if (session.isExpiredAt(_clock())) {
      throw AuthException.expired(_activeId);
    }
    if (!session.hasRequiredScopes(GitHubScopes.defaultRequired)) {
      throw AuthException.scopeMissing(_activeId);
    }
    return session;
  }

  Future<void> disconnect() async {
    await _active.disconnect();
    _emit(AuthState.disconnected);
  }

  Future<void> dispose() async {
    await _states.close();
  }
}
