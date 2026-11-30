/// Phase 9 — NEBULA sync screen shell.
///
/// This screen renders [SyncUiState] only. It has no transport, encryption,
/// Hive or credential imports, so it cannot trigger a real upload on its own.
library;

import 'dart:async' show StreamSubscription, unawaited;

import 'package:flutter/material.dart';

import 'nebula/nebula_button.dart';
import 'nebula/nebula_glass_card.dart';
import 'nebula/nebula_orb.dart';
import 'nebula/nebula_page.dart';
import 'nebula/nebula_progress.dart';
import 'nebula/nebula_tokens.dart';
import 'sync_ui_contract.dart';

class SyncSettingsScreen extends StatefulWidget {
  const SyncSettingsScreen({
    super.key,
    required this.controller,
    this.config,
    this.onBack,
  });

  final SyncUiController controller;
  final NebulaPerfConfig? config;
  final VoidCallback? onBack;

  @override
  State<SyncSettingsScreen> createState() => _SyncSettingsScreenState();
}

class _SyncSettingsScreenState extends State<SyncSettingsScreen> {
  late final StreamSubscription<SyncUiState> _subscription;
  late SyncUiState _state;

  @override
  void initState() {
    super.initState();
    _state = widget.controller.current;
    _subscription = widget.controller.states.listen((state) {
      if (!mounted) return;
      setState(() => _state = state);
    });
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }

  Future<void> _act(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      // The controller contract should emit a typed error state. If it throws
      // instead, keep the UI alive with a generic, secret-free fallback.
      if (!mounted) return;
      setState(() {
        _state = const SyncUiState(
          phase: SyncUiPhase.error,
          safeMessage: 'Backup could not start.',
          errorCode: 'sync_ui_action_failed',
        );
      });
    }
  }

  void _connect() => unawaited(_act(widget.controller.connect));
  void _start() => unawaited(_act(widget.controller.startBackup));
  void _cancel() => unawaited(_act(widget.controller.cancel));

  @override
  Widget build(BuildContext context) {
    final effective = NebulaPerfConfig.fromContext(
      context,
      override: widget.config,
    );
    final textTheme = Theme.of(context).textTheme;
    final progress = _state.clampedProgress;
    final success = _state.phase == SyncUiPhase.synced;

    return NebulaPage(
      title: 'Backup & Sync',
      subtitle: 'NEBULA · Liquid Cyber Glass',
      onBack: widget.onBack,
      config: effective,
      actions: <Widget>[_statusChip()],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          NebulaGlassCard(
            config: effective,
            accent: success
                ? NebulaColors.emerald
                : _state.phase == SyncUiPhase.error
                ? NebulaColors.amber
                : NebulaColors.violet,
            child: Column(
              children: <Widget>[
                NebulaOrb(
                  progress: progress,
                  active: _state.isBusy,
                  success: success,
                  config: effective,
                  label: _state.isBusy
                      ? '${(progress * 100).round()}%'
                      : success
                      ? 'SYNCED'
                      : null,
                ),
                const SizedBox(height: NebulaSpacing.md),
                NebulaLiquidProgress(progress: progress, config: effective),
                const SizedBox(height: NebulaSpacing.sm),
                Text(
                  _phaseLabel(_state.phase),
                  style: textTheme.titleMedium?.copyWith(
                    color: NebulaColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (_state.safeMessage != null)
                  Padding(
                    padding: const EdgeInsets.only(top: NebulaSpacing.xs),
                    child: Text(
                      _state.safeMessage!,
                      textAlign: TextAlign.center,
                      style: textTheme.bodySmall?.copyWith(
                        color: NebulaColors.textSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: NebulaSpacing.lg),
          Row(
            children: <Widget>[
              Expanded(
                child: _statCard(
                  label: 'Module',
                  value: _state.moduleLabel ?? 'idle',
                  config: effective,
                ),
              ),
              const SizedBox(width: NebulaSpacing.sm),
              Expanded(
                child: _statCard(
                  label: 'Generation',
                  value: _state.generation == null
                      ? '—'
                      : '#${_state.generation}',
                  config: effective,
                ),
              ),
            ],
          ),
          const SizedBox(height: NebulaSpacing.sm),
          _statCard(
            label: 'Last verified',
            value: _state.lastSyncAt == null
                ? 'never'
                : _formatTime(_state.lastSyncAt!),
            config: effective,
          ),
          if (_state.errorCode != null) ...<Widget>[
            const SizedBox(height: NebulaSpacing.sm),
            NebulaGlassCard(
              config: effective,
              accent: NebulaColors.danger,
              child: Row(
                children: <Widget>[
                  const Icon(
                    Icons.shield_outlined,
                    color: NebulaColors.danger,
                    size: 18,
                  ),
                  const SizedBox(width: NebulaSpacing.xs),
                  Expanded(
                    child: Text(
                      _state.errorCode!,
                      style: textTheme.bodySmall?.copyWith(
                        color: NebulaColors.textPrimary,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: NebulaSpacing.xl),
          Wrap(
            spacing: NebulaSpacing.sm,
            runSpacing: NebulaSpacing.sm,
            alignment: WrapAlignment.center,
            children: <Widget>[
              if (_state.canConnect)
                NebulaMagneticButton(
                  label: 'Connect',
                  icon: Icons.link_rounded,
                  config: effective,
                  onPressed: _connect,
                ),
              if (_state.canStart)
                NebulaMagneticButton(
                  label: 'Start backup',
                  icon: Icons.backup_rounded,
                  config: effective,
                  onPressed: _start,
                ),
              if (_state.canCancel)
                NebulaMagneticButton(
                  label: 'Cancel',
                  icon: Icons.stop_circle_outlined,
                  config: effective,
                  gradient: const LinearGradient(
                    colors: <Color>[Color(0x667C3AED), Color(0x662F6BFF)],
                  ),
                  onPressed: _cancel,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statusChip() {
    final color = switch (_state.phase) {
      SyncUiPhase.synced => NebulaColors.emerald,
      SyncUiPhase.error || SyncUiPhase.blocked => NebulaColors.amber,
      SyncUiPhase.idle => NebulaColors.textMuted,
      _ => NebulaColors.cyan,
    };
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: NebulaSpacing.sm,
        vertical: NebulaSpacing.xxs + 2,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(NebulaSpacing.pillRadius),
        border: Border.all(color: NebulaColors.alpha(color, 0.45)),
        color: NebulaColors.alpha(color, 0.10),
      ),
      child: Text(
        _state.phase.wire.toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: color,
          letterSpacing: 0.8,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _statCard({
    required String label,
    required String value,
    required NebulaPerfConfig config,
  }) => NebulaGlassCard(
    config: config,
    padding: const EdgeInsets.symmetric(
      horizontal: NebulaSpacing.md,
      vertical: NebulaSpacing.sm,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label.toUpperCase(),
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: NebulaColors.textMuted, letterSpacing: 0.8),
        ),
        const SizedBox(height: NebulaSpacing.xxs),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: NebulaColors.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );

  static String _phaseLabel(SyncUiPhase phase) => switch (phase) {
    SyncUiPhase.idle => 'Ready when you are',
    SyncUiPhase.connecting => 'Opening secure channel',
    SyncUiPhase.preparing => 'Preparing backup plan',
    SyncUiPhase.encrypting => 'Encrypting locally',
    SyncUiPhase.uploading => 'Streaming encrypted shards',
    SyncUiPhase.verifying => 'Verifying remote manifest',
    SyncUiPhase.synced => 'Backup verified',
    SyncUiPhase.blocked => 'Backup paused',
    SyncUiPhase.error => 'Backup needs attention',
  };

  static String _formatTime(DateTime value) {
    final local = value.toLocal().toString();
    return local.length >= 16 ? local.substring(0, 16) : local;
  }
}
