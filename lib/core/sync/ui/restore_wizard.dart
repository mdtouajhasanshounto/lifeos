library;

/// Phase 14 — NEBULA-scoped restore wizard.
///
/// This widget is intentionally standalone: it is not registered in any app
/// route table and does not read global app state. Callers inject a controller
/// so the wizard can be exercised with fixtures only.

import 'package:flutter/material.dart';

import '../restore/restore_manager.dart';
import '../restore/restore_plan.dart';
import '../sync_status.dart';
import 'nebula/nebula_button.dart';
import 'nebula/nebula_glass_card.dart';
import 'nebula/nebula_page.dart';
import 'nebula/nebula_tokens.dart';

/// UI-facing port implemented by the sync module, never by the global app.
abstract interface class RestoreWizardController {
  Future<RestorePlan> preview({
    required String restoreId,
    required RestoreMode mode,
    required Set<String> selection,
  });

  Future<RestoreResult> apply({
    required RestorePlan plan,
    required String typedConfirmation,
    required bool previewAcknowledged,
  });
}

enum RestoreWizardStep { setup, preview, confirm }

/// A three-step wizard: configure scope, inspect a metadata-only preview, then
/// apply (with a typed `RESTORE` gate for mirror mode).
class RestoreWizard extends StatefulWidget {
  const RestoreWizard({
    super.key,
    required this.controller,
    required this.restoreId,
    this.onBack,
    this.onCompleted,
  });

  final RestoreWizardController controller;
  final String restoreId;
  final VoidCallback? onBack;
  final ValueChanged<RestoreResult>? onCompleted;

  @override
  State<RestoreWizard> createState() => _RestoreWizardState();
}

class _RestoreWizardState extends State<RestoreWizard> {
  RestoreWizardStep _step = RestoreWizardStep.setup;
  RestoreMode _mode = RestoreMode.merge;
  final Set<String> _selection = <String>{};
  RestorePlan? _plan;
  bool _busy = false;
  bool _previewAcknowledged = false;
  String _typed = '';
  String? _error;

  Future<void> _preview() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final plan = await widget.controller.preview(
        restoreId: widget.restoreId,
        mode: _mode,
        selection: Set<String>.from(_selection),
      );
      if (!mounted) return;
      setState(() {
        _plan = plan;
        _step = RestoreWizardStep.preview;
        _previewAcknowledged = false;
        _typed = '';
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _error = _safeError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _apply() async {
    final plan = _plan;
    if (plan == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.controller.apply(
        plan: plan,
        typedConfirmation: _typed,
        previewAcknowledged: _previewAcknowledged,
      );
      if (!mounted) return;
      widget.onCompleted?.call(result);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _error = _safeError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toggle(String module, bool selected) {
    setState(() {
      if (selected) {
        _selection.addAll(RestoreDependencies.expand(<String>{module}));
      } else {
        _selection.removeAll(RestoreDependencies.expand(<String>{module}));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return NebulaPage(
      title: 'Restore backup',
      subtitle: 'Preview first — nothing is written until you confirm.',
      onBack: widget.onBack ?? () => Navigator.of(context).maybePop(),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _stepIndicator(),
          const SizedBox(height: NebulaSpacing.md),
          switch (_step) {
            RestoreWizardStep.setup => _setup(),
            RestoreWizardStep.preview => _previewView(),
            RestoreWizardStep.confirm => _confirmView(),
          },
          if (_error != null) ...<Widget>[
            const SizedBox(height: NebulaSpacing.sm),
            Text(
              _error!,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: NebulaColors.danger),
            ),
          ],
        ],
      ),
    );
  }

  Widget _stepIndicator() {
    final labels = <String>['Scope', 'Preview', 'Confirm'];
    final current = _step.index;
    return Row(
      children: <Widget>[
        for (var i = 0; i < labels.length; i++) ...<Widget>[
          Expanded(
            child: Container(
              height: 4,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(2),
                color: i <= current
                    ? NebulaColors.cyan
                    : NebulaColors.glassDark,
              ),
            ),
          ),
          if (i < labels.length - 1) const SizedBox(width: NebulaSpacing.xs),
        ],
      ],
    );
  }

  Widget _setup() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        NebulaGlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Restore mode',
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(color: NebulaColors.textPrimary),
              ),
              const SizedBox(height: NebulaSpacing.xs),
              Wrap(
                spacing: NebulaSpacing.xs,
                children: <Widget>[
                  for (final mode in RestoreMode.values)
                    ChoiceChip(
                      label: Text(_modeLabel(mode)),
                      selected: _mode == mode,
                      onSelected: _busy
                          ? null
                          : (selected) {
                              if (selected) setState(() => _mode = mode);
                            },
                    ),
                ],
              ),
              if (_mode.isMirror)
                Padding(
                  padding: const EdgeInsets.only(top: NebulaSpacing.xs),
                  child: Text(
                    'Replace mirrors remote state and needs a typed RESTORE confirmation.',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: NebulaColors.amber),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: NebulaSpacing.sm),
        NebulaGlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Modules',
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(color: NebulaColors.textPrimary),
              ),
              const SizedBox(height: NebulaSpacing.xxs),
              for (final parent
                  in RestoreDependencies.allParents.toList()..sort())
                _moduleTile(parent),
            ],
          ),
        ),
        const SizedBox(height: NebulaSpacing.md),
        Align(
          child: NebulaMagneticButton(
            label: 'Build preview',
            icon: Icons.visibility_outlined,
            loading: _busy,
            onPressed: _busy ? null : _preview,
          ),
        ),
      ],
    );
  }

  Widget _moduleTile(String module) {
    final expanded = RestoreDependencies.expand(<String>{module});
    final selected = expanded.every(_selection.contains);
    final disabled = _mode != RestoreMode.selective || _busy;
    return CheckboxListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      value: selected,
      onChanged: disabled || _busy
          ? null
          : (value) => _toggle(module, value ?? false),
      title: Text(
        module,
        style: Theme.of(context).textTheme.bodyMedium
            ?.copyWith(color: NebulaColors.textPrimary),
      ),
      subtitle: expanded.length > 1
          ? Text(
              'includes ${expanded.length - 1} dependent module(s)',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: NebulaColors.textSecondary),
            )
          : null,
      activeColor: NebulaColors.cyan,
    );
  }

  Widget _previewView() {
    final plan = _plan;
    if (plan == null) return const SizedBox.shrink();
    final safe = plan.toSafeMap();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        NebulaGlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Preview summary',
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(color: NebulaColors.textPrimary),
              ),
              const SizedBox(height: NebulaSpacing.xs),
              for (final key in <String>[
                'mode',
                'insert',
                'update',
                'conflict',
                'localOnly',
                'mirrorDelete',
                'mediaFiles',
                'mediaBytes',
                'snapshotEstimate',
              ])
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          key,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: NebulaColors.textSecondary),
                        ),
                      ),
                      Text(
                        '${safe[key]}',
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: NebulaColors.textPrimary),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: NebulaSpacing.md),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            NebulaMagneticButton(
              label: 'Back',
              minimumWidth: 120,
              onPressed: _busy
                  ? null
                  : () => setState(() => _step = RestoreWizardStep.setup),
            ),
            const SizedBox(width: NebulaSpacing.sm),
            NebulaMagneticButton(
              label: _mode.isMirror ? 'Continue' : 'Restore',
              icon: _mode.isMirror ? Icons.arrow_forward : Icons.restore,
              loading: _busy,
              minimumWidth: 140,
              onPressed: _busy
                  ? null
                  : () {
                      if (_mode.isMirror) {
                        setState(() => _step = RestoreWizardStep.confirm);
                      } else {
                        _apply();
                      }
                    },
            ),
          ],
        ),
      ],
    );
  }

  Widget _confirmView() {
    final ready =
        _typed == TypedRestoreKeyGate.requiredPhrase &&
        _previewAcknowledged &&
        !_busy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        NebulaGlassCard(
          accent: NebulaColors.danger,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Destructive replace',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: NebulaColors.danger,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: NebulaSpacing.xs),
              Text(
                'Type RESTORE to mirror the backup. A verified safety snapshot is captured before any write.',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: NebulaColors.textSecondary),
              ),
              const SizedBox(height: NebulaSpacing.sm),
              TextField(
                enabled: !_busy,
                onChanged: (value) => setState(() => _typed = value.trim()),
                obscureText: false,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  labelText: 'Confirmation phrase',
                  border: OutlineInputBorder(),
                ),
              ),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: _previewAcknowledged,
                onChanged: _busy
                    ? null
                    : (value) =>
                          setState(() => _previewAcknowledged = value ?? false),
                title: const Text('I reviewed the preview and snapshot size.'),
                activeColor: NebulaColors.cyan,
              ),
            ],
          ),
        ),
        const SizedBox(height: NebulaSpacing.md),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            NebulaMagneticButton(
              label: 'Back',
              minimumWidth: 120,
              onPressed: _busy
                  ? null
                  : () => setState(() => _step = RestoreWizardStep.preview),
            ),
            const SizedBox(width: NebulaSpacing.sm),
            NebulaMagneticButton(
              label: 'Replace',
              icon: Icons.warning_amber_rounded,
              loading: _busy,
              gradient: const LinearGradient(
                colors: <Color>[NebulaColors.danger, NebulaColors.violet],
              ),
              minimumWidth: 140,
              onPressed: ready ? _apply : null,
            ),
          ],
        ),
      ],
    );
  }

  String _modeLabel(RestoreMode mode) => switch (mode) {
    RestoreMode.merge => 'Merge (default)',
    RestoreMode.selective => 'Selective',
    RestoreMode.replace => 'Replace',
  };

  String _safeError(Object error) => error is SyncException
      ? error.message
      : 'Restore could not be completed. No changes were published.';
}
