/// Phase 6 — OAuth Device Flow provider (state machine, no network by default).
///
/// A real client id is *not* configured in this phase. The default client is
/// an injectable stub that fails closed; tests supply a fake client to drive
/// pending / slow_down / expired / denied / success. Device codes and tokens
/// are never logged or persisted in plaintext.
library;

import 'dart:async';

import 'package:lifeos/core/sync/auth/auth_session.dart';
import 'package:lifeos/core/sync/auth/github_auth_provider.dart';
import 'package:lifeos/core/sync/auth/token_store.dart';
import 'package:lifeos/core/sync/sync_status.dart';

enum DeviceFlowStatus {
  pending('pending'),
  slowDown('slow_down'),
  expired('expired'),
  denied('denied'),
  success('success');

  const DeviceFlowStatus(this.wire);

  final String wire;

  static DeviceFlowStatus? fromWire(String? value) => switch (value) {
    'pending' => DeviceFlowStatus.pending,
    'slow_down' => DeviceFlowStatus.slowDown,
    'expired' => DeviceFlowStatus.expired,
    'denied' => DeviceFlowStatus.denied,
    'success' => DeviceFlowStatus.success,
    _ => null,
  };
}

/// Server challenge. [deviceCode] is secret and never appears in `toString()`.
class DeviceFlowChallenge {
  const DeviceFlowChallenge({
    required this.deviceCode,
    required this.userCode,
    required this.verificationUri,
    required this.intervalSeconds,
    required this.expiresAt,
  });

  final String deviceCode;
  final String userCode;
  final String verificationUri;
  final int intervalSeconds;
  final DateTime expiresAt;

  Map<String, Object?> toRedactedMap() => <String, Object?>{
    'userCode': userCode,
    'verificationUri': verificationUri,
    'intervalSeconds': intervalSeconds,
    'expiresAt': expiresAt.toUtc().toIso8601String(),
  };

  @override
  String toString() => 'DeviceFlowChallenge(${toRedactedMap()})';
}

/// The only part of a challenge that may be shown in UI/logs.
class DeviceFlowChallengeView {
  const DeviceFlowChallengeView({
    required this.userCode,
    required this.verificationUri,
    required this.intervalSeconds,
    required this.expiresAt,
  });

  final String userCode;
  final String verificationUri;
  final int intervalSeconds;
  final DateTime expiresAt;

  Map<String, Object?> toMap() => <String, Object?>{
    'userCode': userCode,
    'verificationUri': verificationUri,
    'intervalSeconds': intervalSeconds,
    'expiresAt': expiresAt.toUtc().toIso8601String(),
  };
}

/// Polling result. The credential is only present for [DeviceFlowStatus.success].
class DeviceFlowResult {
  const DeviceFlowResult._({
    required this.status,
    this.credential,
    this.intervalSeconds,
  });

  final DeviceFlowStatus status;
  final AuthCredential? credential;
  final int? intervalSeconds;

  factory DeviceFlowResult.pending() =>
      const DeviceFlowResult._(status: DeviceFlowStatus.pending);

  factory DeviceFlowResult.slowDown({int? intervalSeconds}) =>
      DeviceFlowResult._(
        status: DeviceFlowStatus.slowDown,
        intervalSeconds: intervalSeconds,
      );

  factory DeviceFlowResult.expired() =>
      const DeviceFlowResult._(status: DeviceFlowStatus.expired);

  factory DeviceFlowResult.denied() =>
      const DeviceFlowResult._(status: DeviceFlowStatus.denied);

  factory DeviceFlowResult.success(AuthCredential credential) =>
      DeviceFlowResult._(
        status: DeviceFlowStatus.success,
        credential: credential,
      );

  Map<String, Object?> toRedactedMap() => <String, Object?>{
    'status': status.wire,
    if (intervalSeconds != null) 'intervalSeconds': intervalSeconds,
    if (credential != null) 'credential': credential!.toRedactedMap(),
  };

  @override
  String toString() => 'DeviceFlowResult(${toRedactedMap()})';
}

/// Injectable transport boundary. No real HTTP client lives in Phase 6.
abstract interface class DeviceFlowClient {
  Future<DeviceFlowChallenge> start();
  Future<DeviceFlowResult> poll(String deviceCode);
}

/// Fail-closed default: no client id, no network, no silent fallback to PAT.
class UnsupportedDeviceFlowClient implements DeviceFlowClient {
  const UnsupportedDeviceFlowClient();

  static const String reason = 'no OAuth client id configured (dev PAT only)';

  @override
  Future<DeviceFlowChallenge> start() async {
    throw AuthException.unsupported('device_flow', reason);
  }

  @override
  Future<DeviceFlowResult> poll(String deviceCode) async {
    throw AuthException.unsupported('device_flow', reason);
  }
}

class DeviceFlowAuthProvider implements GitHubAuthProvider {
  DeviceFlowAuthProvider({
    required this.store,
    DeviceFlowClient? client,
    this.id = 'device_flow',
    Set<String> requiredScopes = const {},
    DateTime Function()? clock,
    Future<void> Function(Duration duration)? delay,
    this.maxPolls = 12,
    void Function(String message)? logger,
  }) : _client = client ?? const UnsupportedDeviceFlowClient(),
       _requiredScopes = requiredScopes.isEmpty
           ? GitHubScopes.defaultRequired
           : requiredScopes,
       _clock = clock ?? DateTime.now,
       _delay = delay ?? Future.delayed,
       // ignore: prefer_initializing_formals — keep `logger` as the public parameter name.
       _logger = logger;

  @override
  final String id;

  @override
  Set<AuthMode> get supportedModes => const {AuthMode.deviceFlow};

  final TokenStore store;
  final DeviceFlowClient _client;
  final Set<String> _requiredScopes;
  final DateTime Function() _clock;
  final Future<void> Function(Duration duration) _delay;
  final int maxPolls;
  final void Function(String message)? _logger;
  final StreamController<AuthState> _states =
      StreamController<AuthState>.broadcast();

  DeviceFlowChallenge? _pending;
  int _intervalSeconds = 5;

  @override
  Stream<AuthState> get changes => _states.stream;

  /// The in-flight challenge, redacted for UI/log use. Never a device code.
  DeviceFlowChallengeView? get pendingView {
    final challenge = _pending;
    if (challenge == null) return null;
    return DeviceFlowChallengeView(
      userCode: challenge.userCode,
      verificationUri: challenge.verificationUri,
      intervalSeconds: challenge.intervalSeconds,
      expiresAt: challenge.expiresAt,
    );
  }

  void _emit(AuthState state) {
    if (!_states.isClosed) _states.add(state);
  }

  void _log(String message) => _logger?.call(message);

  /// Starts a flow and returns only the user-displayable part.
  Future<DeviceFlowChallengeView> start() async {
    if (_pending != null) {
      throw AuthException(
        SyncErrorCodes.invalidState,
        'A device flow is already pending.',
        details: {'providerId': id},
      );
    }
    _emit(AuthState.connecting);
    final challenge = await _client.start();
    _pending = challenge;
    _intervalSeconds = challenge.intervalSeconds < 1
        ? 5
        : challenge.intervalSeconds;
    _log('device_flow_started provider=$id');
    return pendingView!;
  }

  @override
  Future<AuthSession> connect(AuthMode mode) async {
    if (mode != AuthMode.deviceFlow) {
      throw AuthException.modeUnsupported(id, mode);
    }
    if (_pending == null) await start();
    return waitForAuthorization();
  }

  /// Drives the polling loop. Every attempt respects `interval` and backs off
  /// on `slow_down`; a bounded poll budget prevents runaway loops.
  Future<AuthSession> waitForAuthorization() async {
    final challenge = _pending;
    if (challenge == null) {
      throw AuthException.required(id);
    }
    for (var attempt = 0; attempt < maxPolls; attempt++) {
      if (!_clock().toUtc().isBefore(challenge.expiresAt.toUtc())) {
        _pending = null;
        _emit(AuthState.expired);
        throw AuthException.expired(id);
      }
      final result = await _client.poll(challenge.deviceCode);
      switch (result.status) {
        case DeviceFlowStatus.success:
          final credential = result.credential;
          if (credential == null || credential.mode != AuthMode.deviceFlow) {
            _pending = null;
            _emit(AuthState.error);
            throw AuthException.invalidCredential(id);
          }
          if (!credential.hasScopes(_requiredScopes)) {
            _pending = null;
            _emit(AuthState.error);
            throw AuthException.scopeMissing(id);
          }
          await store.write(credential);
          _pending = null;
          _log('device_flow_success provider=$id');
          _emit(AuthState.connected);
          return _sessionOf(credential);
        case DeviceFlowStatus.slowDown:
          final next = result.intervalSeconds ?? _intervalSeconds + 5;
          _intervalSeconds = next < 1 ? 5 : next;
          _log('device_flow_slow_down provider=$id interval=$_intervalSeconds');
          await _delay(Duration(seconds: _intervalSeconds));
        case DeviceFlowStatus.pending:
          await _delay(Duration(seconds: _intervalSeconds));
        case DeviceFlowStatus.expired:
          _pending = null;
          _emit(AuthState.expired);
          throw AuthException.expired(id);
        case DeviceFlowStatus.denied:
          _pending = null;
          _emit(AuthState.error);
          throw AuthException.denied(id);
      }
    }
    _pending = null;
    _emit(AuthState.expired);
    throw AuthException.expired(id);
  }

  @override
  Future<AuthSession?> current() async {
    final credential = await store.read();
    if (credential == null || credential.mode != AuthMode.deviceFlow) {
      return null;
    }
    return _sessionOf(credential);
  }

  @override
  Future<AuthSession> ensureFresh() async {
    final credential = await store.read();
    if (credential == null) throw AuthException.required(id);
    if (credential.mode != AuthMode.deviceFlow) {
      throw AuthException.invalidCredential(id);
    }
    if (credential.isExpiredAt(_clock())) throw AuthException.expired(id);
    if (!credential.hasScopes(_requiredScopes)) {
      throw AuthException.scopeMissing(id);
    }
    return _sessionOf(credential);
  }

  /// Device Flow cannot silently refresh: re-auth is the only safe path.
  Future<AuthSession> refresh() async {
    await store.clear();
    _pending = null;
    return connect(AuthMode.deviceFlow);
  }

  @override
  Future<void> disconnect() async {
    _pending = null;
    await store.clear();
    _emit(AuthState.disconnected);
  }

  AuthSession _sessionOf(AuthCredential credential) => AuthSession(
    providerId: id,
    credential: credential,
    connectedAt: _clock().toUtc(),
  );

  Future<void> dispose() => _states.close();
}
