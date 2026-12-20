/// Phase 9 — backend-agnostic view contract for sync screens.
///
/// This file is the only channel between NEBULA UI and the future write path.
/// It contains no GitHub, crypto, Hive, transport or credential types, and all
/// state fields are safe to render or log as-is.
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show immutable;

enum SyncUiPhase {
  idle('idle'),
  connecting('connecting'),
  preparing('preparing'),
  encrypting('encrypting'),
  uploading('uploading'),
  verifying('verifying'),
  synced('synced'),
  blocked('blocked'),
  error('error');

  const SyncUiPhase(this.wire);

  final String wire;

  static SyncUiPhase? fromWire(String? value) => switch (value) {
    'idle' => SyncUiPhase.idle,
    'connecting' => SyncUiPhase.connecting,
    'preparing' => SyncUiPhase.preparing,
    'encrypting' => SyncUiPhase.encrypting,
    'uploading' => SyncUiPhase.uploading,
    'verifying' => SyncUiPhase.verifying,
    'synced' => SyncUiPhase.synced,
    'blocked' => SyncUiPhase.blocked,
    'error' => SyncUiPhase.error,
    _ => null,
  };
}

@immutable
class SyncUiState {
  const SyncUiState({
    this.phase = SyncUiPhase.idle,
    this.progress = 0,
    this.moduleLabel,
    this.generation,
    this.lastSyncAt,
    this.safeMessage,
    this.errorCode,
    this.diagnosticBn,
  });

  final SyncUiPhase phase;
  final double progress;
  final String? moduleLabel;
  final int? generation;
  final DateTime? lastSyncAt;
  final String? safeMessage;
  final String? errorCode;

  /// ব্যর্থতার ধাপ + কারণের ধরন (নিরাপদ, screenshot-এ দেখা যায়)।
  final String? diagnosticBn;

  bool get isBusy => switch (phase) {
    SyncUiPhase.connecting ||
    SyncUiPhase.preparing ||
    SyncUiPhase.encrypting ||
    SyncUiPhase.uploading ||
    SyncUiPhase.verifying => true,
    _ => false,
  };

  bool get canConnect =>
      phase == SyncUiPhase.idle ||
      phase == SyncUiPhase.blocked ||
      phase == SyncUiPhase.error;

  // Error/blocked থেকেও আবার শুরু করা যায় — আগে শুধু idle/synced থেকে
  // শুরু হতো বলে একবার ব্যর্থ হলে একই bundle-এ sync চিরকাল আটকে
  // থাকত, পুরোনো error code-ই বারবার দেখাত।
  bool get canStart => !isBusy;

  bool get canCancel => isBusy;

  double get clampedProgress => progress.clamp(0.0, 1.0);

  SyncUiState copyWith({
    SyncUiPhase? phase,
    double? progress,
    String? moduleLabel,
    int? generation,
    DateTime? lastSyncAt,
    String? safeMessage,
    String? errorCode,
    String? diagnosticBn,
  }) => SyncUiState(
    phase: phase ?? this.phase,
    progress: progress ?? this.progress,
    moduleLabel: moduleLabel ?? this.moduleLabel,
    generation: generation ?? this.generation,
    lastSyncAt: lastSyncAt ?? this.lastSyncAt,
    safeMessage: safeMessage ?? this.safeMessage,
    errorCode: errorCode ?? this.errorCode,
    diagnosticBn: diagnosticBn ?? this.diagnosticBn,
  );

  Map<String, Object?> toSafeMap() => <String, Object?>{
    'phase': phase.wire,
    'progress': clampedProgress,
    'module': moduleLabel,
    'generation': generation,
    'lastSyncAt': lastSyncAt?.toUtc().toIso8601String(),
    'message': safeMessage,
    'errorCode': errorCode,
    'diagnostic': diagnosticBn,
  };
}

/// Implemented later by the Phase 9 coordinator. The UI only calls these
/// methods and renders emitted states; it never performs I/O itself.
abstract interface class SyncUiController {
  Stream<SyncUiState> get states;
  SyncUiState get current;

  Future<void> connect();
  Future<void> startBackup();
  Future<void> cancel();
  void dispose();
}
