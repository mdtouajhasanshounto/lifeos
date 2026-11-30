library;

/// Phase 15 — connectivity abstraction for the sync scheduler.
///
/// No platform plugin is imported here. A real app can supply an adapter later;
/// tests and flag-off builds supply deterministic fixtures.

import 'dart:async';

import 'package:flutter/foundation.dart' show immutable;

/// Coarse network classification. Metered links are treated as online but are
/// subject to the injected scheduler policy.
enum ConnectivityKind { offline, wifi, cellular, ethernet, unknown }

@immutable
class ConnectivitySnapshot {
  const ConnectivitySnapshot({
    required this.kind,
    required this.isOnline,
    required this.isMetered,
    required this.sampledAt,
  });

  final ConnectivityKind kind;
  final bool isOnline;
  final bool isMetered;
  final DateTime sampledAt;

  bool get isWifi => kind == ConnectivityKind.wifi;
  bool get isCellular => kind == ConnectivityKind.cellular;

  Map<String, Object?> toSafeMap() => <String, Object?>{
    'kind': kind.name,
    'online': isOnline,
    'metered': isMetered,
    'sampledAt': sampledAt.toUtc().toIso8601String(),
  };

  @override
  String toString() => 'ConnectivitySnapshot(${toSafeMap()})';
}

/// Platform-independent source of connectivity samples.
abstract interface class ConnectivityProvider {
  Future<ConnectivitySnapshot> sample();
  Stream<ConnectivitySnapshot> get changes;
}

/// Test/adapter-controlled provider. It emits deterministic snapshots only.
class FakeConnectivityProvider implements ConnectivityProvider {
  FakeConnectivityProvider(ConnectivitySnapshot initial) : _current = initial;

  final StreamController<ConnectivitySnapshot> _changes =
      StreamController<ConnectivitySnapshot>.broadcast();

  ConnectivitySnapshot _current;

  ConnectivitySnapshot get current => _current;

  @override
  Stream<ConnectivitySnapshot> get changes => _changes.stream;

  @override
  Future<ConnectivitySnapshot> sample() async => _current;

  /// Applies a fixture transition and notifies listeners.
  void emit(ConnectivitySnapshot snapshot) {
    _current = snapshot;
    if (!_changes.isClosed) _changes.add(snapshot);
  }

  void close() {
    if (!_changes.isClosed) _changes.close();
  }
}

/// Caches the latest connectivity sample and exposes it to the scheduler.
class ConnectivityMonitor {
  ConnectivityMonitor({required this.provider, required this.clock});

  final ConnectivityProvider provider;
  final DateTime Function() clock;

  ConnectivitySnapshot? _last;

  ConnectivitySnapshot get last =>
      _last ??
      ConnectivitySnapshot(
        kind: ConnectivityKind.unknown,
        isOnline: false,
        isMetered: false,
        sampledAt: clock(),
      );

  bool get isOnline => last.isOnline;

  Stream<ConnectivitySnapshot> get changes => provider.changes;

  Future<ConnectivitySnapshot> refresh() async {
    final sample = await provider.sample();
    _last = sample;
    return sample;
  }
}
