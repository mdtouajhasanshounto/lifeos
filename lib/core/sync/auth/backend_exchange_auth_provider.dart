/// Phase 6 — production backend token exchange (interface-only stub).
///
/// Production is deliberately off: no endpoint, no client id, no network and
/// no credential is ever fabricated. Swapping this provider for a real one
/// later requires no engine change (Doc 02 §C5).
library;

import 'dart:async';

import 'package:lifeos/core/sync/auth/auth_session.dart';
import 'package:lifeos/core/sync/auth/github_auth_provider.dart';

class BackendExchangeAuthProvider implements GitHubAuthProvider {
  BackendExchangeAuthProvider({
    this.id = 'backend',
    void Function(String)? logger,
    // ignore: prefer_initializing_formals — keeps the public parameter `logger` readable.
  }) : _logger = logger;

  @override
  final String id;

  final void Function(String)? _logger;
  final StreamController<AuthState> _states =
      StreamController<AuthState>.broadcast();

  static const String reason = 'backend exchange is not implemented in Phase 6';

  @override
  Set<AuthMode> get supportedModes => const <AuthMode>{};

  @override
  Stream<AuthState> get changes => _states.stream;

  @override
  Future<AuthSession?> current() async => null;

  @override
  Future<AuthSession> connect(AuthMode mode) async {
    _logger?.call('backend_exchange_unavailable provider=$id');
    throw AuthException.unsupported(id, reason);
  }

  @override
  Future<AuthSession> ensureFresh() async {
    throw AuthException.unsupported(id, reason);
  }

  /// Nothing is stored, so disconnect is a safe no-op.
  @override
  Future<void> disconnect() async {
    _logger?.call('backend_disconnect provider=$id');
  }

  Future<void> dispose() => _states.close();
}
