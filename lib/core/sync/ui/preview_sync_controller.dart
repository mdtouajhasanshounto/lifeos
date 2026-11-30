/// Phase 9 — UI-only preview controller.
///
/// This implements [SyncUiController] with deterministic, local-only state
/// transitions so the NEBULA page can be experienced without GitHub, Hive,
/// encryption, credentials or network access. It never touches user data and
/// never performs a real backup.
library;

import 'dart:async';

import 'sync_ui_contract.dart';

class PreviewSyncController implements SyncUiController {
  PreviewSyncController({this.step = const Duration(milliseconds: 520)}) {
    _states.add(_state);
  }

  /// Delay between simulated pipeline stages.
  final Duration step;

  final StreamController<SyncUiState> _states =
      StreamController<SyncUiState>.broadcast();

  SyncUiState _state = const SyncUiState(
    safeMessage: 'Preview mode · no real backup will be uploaded',
  );

  int _generation = 0;
  bool _disposed = false;

  @override
  Stream<SyncUiState> get states => _states.stream;

  @override
  SyncUiState get current => _state;

  @override
  Future<void> connect() async {
    final generation = ++_generation;
    _emit(
      const SyncUiState(
        phase: SyncUiPhase.connecting,
        safeMessage: 'Preview · opening secure channel',
      ),
    );
    await _pause();
    if (!_alive(generation)) return;
    _emit(
      const SyncUiState(
        phase: SyncUiPhase.idle,
        safeMessage: 'Preview connected · no GitHub account used',
      ),
    );
  }

  @override
  Future<void> startBackup() async {
    if (_state.isBusy) return;
    final generation = ++_generation;

    const stages =
        <({SyncUiPhase phase, double progress, String module, String message})>[
          (
            phase: SyncUiPhase.preparing,
            progress: 0.08,
            module: 'tasks',
            message: 'Preparing backup plan',
          ),
          (
            phase: SyncUiPhase.encrypting,
            progress: 0.26,
            module: 'notes',
            message: 'Encrypting locally',
          ),
          (
            phase: SyncUiPhase.uploading,
            progress: 0.52,
            module: 'expenses',
            message: 'Streaming encrypted shards',
          ),
          (
            phase: SyncUiPhase.uploading,
            progress: 0.76,
            module: 'habits',
            message: 'Streaming encrypted shards',
          ),
          (
            phase: SyncUiPhase.verifying,
            progress: 0.92,
            module: 'settings',
            message: 'Verifying remote manifest',
          ),
        ];

    for (final stage in stages) {
      _emit(
        SyncUiState(
          phase: stage.phase,
          progress: stage.progress,
          moduleLabel: stage.module,
          safeMessage: 'Preview · ${stage.message}',
        ),
      );
      await _pause();
      if (!_alive(generation)) return;
    }

    _emit(
      SyncUiState(
        phase: SyncUiPhase.synced,
        progress: 1,
        generation: 1,
        lastSyncAt: DateTime.now().toUtc(),
        safeMessage: 'Preview verified · nothing was uploaded',
      ),
    );
  }

  @override
  Future<void> cancel() async {
    _generation++;
    _emit(
      const SyncUiState(
        phase: SyncUiPhase.idle,
        safeMessage: 'Preview cancelled',
      ),
    );
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    _states.close();
  }

  Future<void> _pause() => Future<void>.delayed(step);

  bool _alive(int generation) => !_disposed && generation == _generation;

  void _emit(SyncUiState state) {
    if (_disposed || _states.isClosed) return;
    _state = state;
    _states.add(state);
  }
}
