/// Backup & Sync settings — theme অনুযায়ী (Glass/খাতা/Friday/রমজান),
/// slim কার্ড, বাংলা লেখা। Repository দেখানো হয়, "বদলান" দিয়ে setup
/// পর্দা আগের মান বসানো অবস্থায় খোলে।
library;

import 'dart:async' show StreamSubscription, unawaited;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:lifeos/theme/app_theme.dart';

import '../sync_diagnostics.dart' show SyncDiagnostic, SyncDiagnostics;
import '../sync_status.dart' show SyncException;
import '../wiring/auto_sync_service.dart' show AutoSyncService;
import '../wiring/production_sync.dart' show ProductionSyncBundle;
import '../wiring/restore_wizard_adapter.dart'
    show ProductionRestoreWizardController;
import '../wiring/sync_config_store.dart' show SyncSetupConfig;
import '../wiring/sync_messages_bn.dart' show banglaSyncError;
import 'restore_wizard.dart' show RestoreWizard;
import 'sync_theme_ui.dart';
import 'sync_ui_contract.dart';

class SyncSettingsScreen extends StatefulWidget {
  const SyncSettingsScreen({
    super.key,
    required this.controller,
    this.bundle,
    this.repoConfig,
    this.onChangeRepo,
    this.onBack,
  });

  final SyncUiController controller;

  /// Production bundle (null in preview): unlock, remembered-unlock
  /// toggle, full two-way sync and the restore wizard live here.
  final ProductionSyncBundle? bundle;

  /// বর্তমান owner/repo/branch (গোপন কিছু নয়)।
  final SyncSetupConfig? repoConfig;

  /// Repository বদলানোর পর্দা খোলে; বদল হলে caller নতুন bundle বসায়।
  final Future<void> Function()? onChangeRepo;
  final VoidCallback? onBack;

  @override
  State<SyncSettingsScreen> createState() => _SyncSettingsScreenState();
}

class _SyncSettingsScreenState extends State<SyncSettingsScreen> {
  StreamSubscription<SyncUiState>? _subscription;
  late SyncUiState _state;
  bool? _remembered;
  bool _working = false;
  String? _noteBn;
  SyncDiagnostic? _diagnostic;

  @override
  void initState() {
    super.initState();
    _state = widget.controller.current;
    _subscribe();
    _initBundle();
  }

  void _subscribe() {
    _subscription?.cancel();
    _subscription = widget.controller.states.listen((state) {
      if (!mounted) return;
      setState(() => _state = state);
    });
  }

  void _initBundle() {
    final bundle = widget.bundle;
    if (bundle == null) return;
    unawaited(() async {
      // Remembered opt-in থাকলে পর্দা খুললেই unlock হয়ে থাকে।
      await bundle.keyGate.unlockRemembered();
      final remembered = await bundle.keyGate.isRemembered;
      if (mounted) {
        setState(() {
          _remembered = remembered;
          _diagnostic = bundle.repository.lastDiagnostic();
        });
      }
    }());
  }

  @override
  void didUpdateWidget(SyncSettingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _state = widget.controller.current;
      _subscribe();
    }
    if (oldWidget.bundle != widget.bundle) {
      _remembered = null;
      _initBundle();
    }
  }

  Future<void> _unlockDialog() async {
    final bundle = widget.bundle;
    if (bundle == null) return;
    final c = AppTheme.of(context);
    final controller = TextEditingController();
    final passphrase = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: c.surfaceColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text(
          'Passphrase দিন',
          style: TextStyle(color: c.textPrimary, fontSize: 17),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Backup খুলতে আপনার passphrase লাগবে। '
              'এটা কোথাও সংরক্ষণ হয় না।',
              style: syncBodyStyle(context),
            ),
            const SizedBox(height: 12),
            SyncField(
              label: 'Passphrase',
              controller: controller,
              icon: Icons.key_rounded,
              obscure: true,
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('বাতিল'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Unlock করুন'),
          ),
        ],
      ),
    );
    controller.clear();
    controller.dispose();
    if (passphrase == null || passphrase.isEmpty || !mounted) return;
    setState(() {
      _working = true;
      _noteBn = null;
    });
    try {
      await bundle.keyGate.unlock(passphrase);
      if (!mounted) return;
      setState(() => _noteBn = 'Unlock হয়েছে ✓ এখন sync করতে পারবেন।');
    } on SyncException catch (error) {
      if (!mounted) return;
      setState(() => _noteBn = banglaSyncError(error.code));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _toggleRemembered(bool value) async {
    final bundle = widget.bundle;
    if (bundle == null) return;
    setState(() {
      _working = true;
      _noteBn = null;
    });
    try {
      if (value) {
        if (!bundle.keyGate.isUnlocked) {
          await _unlockDialog();
        }
        if (bundle.keyGate.isUnlocked) {
          await bundle.keyGate.rememberCurrentUnlock();
          _noteBn =
              'মনে রাখা চালু ✓ এখন নিজে নিজে sync হবে। সতর্কতা: ফোন '
              'আনলক অবস্থায় কেউ হাতে পেলে backup-এর চাবিও ঝুঁকিতে থাকবে।';
        }
      } else {
        await bundle.keyGate.forgetRememberedUnlock();
        _noteBn = 'মনে রাখা বন্ধ ✓ Auto sync-এর জন্য আবার passphrase লাগবে।';
      }
      final remembered = await bundle.keyGate.isRemembered;
      if (mounted) {
        setState(() {
          _remembered = remembered;
          _diagnostic = bundle.repository.lastDiagnostic();
        });
      }
    } on SyncException catch (error) {
      if (mounted) setState(() => _noteBn = banglaSyncError(error.code));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _fullSync() async {
    final bundle = widget.bundle;
    if (bundle == null || _working) return;
    if (!bundle.keyGate.isUnlocked &&
        !await bundle.keyGate.unlockRemembered()) {
      await _unlockDialog();
      if (!bundle.keyGate.isUnlocked) return;
    }
    setState(() {
      _working = true;
      _noteBn = 'Sync চলছে — media, download, upload…';
    });
    try {
      final result = await bundle.runFullCycle();
      if (!mounted) return;
      setState(() {
        _diagnostic = result.diagnostic;
        _noteBn = result.ok
            ? 'Sync শেষ ✓ সব data মিলে গেছে।'
            : banglaSyncError(result.code, diagnostic: result.diagnostic);
      });
      if (result.ok) unawaited(AutoSyncService.instance.syncNow());
    } on SyncException catch (error) {
      if (mounted) {
        setState(() {
          _diagnostic = SyncDiagnostics.last;
          _noteBn = banglaSyncError(error.code, diagnostic: _diagnostic);
        });
      }
    } catch (error) {
      if (mounted) {
        final diagnostic = SyncDiagnostics.record(
          stage: 'unknown',
          code: 'sync_unexpected',
          error: error,
        );
        setState(() {
          _diagnostic = diagnostic;
          _noteBn = banglaSyncError('sync_unexpected', diagnostic: diagnostic);
        });
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _copyDiagnostic() async {
    final diagnostic = _diagnostic ?? SyncDiagnostics.last;
    if (diagnostic == null) return;
    await Clipboard.setData(ClipboardData(text: diagnostic.copyText));
    if (mounted) {
      setState(() => _noteBn = 'Diagnostic copy হয়েছে ✓ পাঠিয়ে দিন।');
    }
  }

  void _openRestoreWizard() {
    final bundle = widget.bundle;
    if (bundle == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RestoreWizard(
          controller: ProductionRestoreWizardController(bundle),
          restoreId: 'restore-${DateTime.now().millisecondsSinceEpoch}',
          onCompleted: (_) {
            if (mounted) {
              setState(() => _noteBn = 'Restore শেষ ✓');
            }
          },
        ),
      ),
    );
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  Future<void> _act(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _state = const SyncUiState(
          phase: SyncUiPhase.error,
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
    final c = AppTheme.of(context);
    final body = syncBodyStyle(context);
    final progress = _state.clampedProgress;
    final success = _state.phase == SyncUiPhase.synced;
    final config = widget.repoConfig;

    return SyncPage(
      title: 'Backup & Sync',
      subtitle: 'এনক্রিপ্ট করা backup আপনার GitHub repo-তে',
      onBack: widget.onBack,
      actions: <Widget>[_statusChip()],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SyncCard(
            accent: success
                ? c.income
                : _state.phase == SyncUiPhase.error
                ? c.mediumPriority
                : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(
                      success
                          ? Icons.cloud_done_rounded
                          : _state.phase == SyncUiPhase.error
                          ? Icons.cloud_off_rounded
                          : Icons.cloud_sync_rounded,
                      size: 26,
                      color: success ? c.income : c.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _phaseLabel(_state.phase),
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: c.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (_state.isBusy || success)
                      Text(
                        success ? 'সম্পূর্ণ' : '${(progress * 100).round()}%',
                        style: body.copyWith(
                          color: c.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                SyncProgressBar(fraction: success ? 1 : progress),
                if (_state.safeMessage != null) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(_state.safeMessage!, style: body),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: _statCard(
                  label: 'অংশ',
                  value: _state.moduleLabel ?? 'অপেক্ষায়',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _statCard(
                  label: 'প্রজন্ম',
                  value: _state.generation == null
                      ? '—'
                      : '#${_state.generation}',
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _statCard(
            label: 'শেষ যাচাই',
            value: _state.lastSyncAt == null
                ? 'এখনো হয়নি'
                : _formatTime(_state.lastSyncAt!),
          ),
          if (_state.errorCode != null) ...<Widget>[
            const SizedBox(height: 10),
            SyncCard(
              accent: c.expense,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Icon(Icons.shield_outlined, color: c.expense, size: 19),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          banglaSyncError(
                            _state.errorCode,
                            diagnostic: _diagnostic,
                          ),
                          style: body.copyWith(color: c.textPrimary),
                        ),
                      ),
                    ],
                  ),
                  if (_diagnostic != null || _state.diagnosticBn != null) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: SyncButton(
                        label: 'Diagnostic copy করুন',
                        icon: Icons.copy_rounded,
                        primary: false,
                        onPressed: () => unawaited(_copyDiagnostic()),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (config != null) ...<Widget>[
            const SizedBox(height: 10),
            SyncCard(
              eyebrow: 'REPOSITORY',
              title: '${config.owner}/${config.repo}',
              icon: Icons.folder_rounded,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    'Branch: ${config.branch} · '
                    '${config.privateRepo ? 'Private' : 'Public'} repository',
                    style: body,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'ভুল repo বসানো থাকলে এখান থেকে বদলান — token আর '
                    'passphrase আবার দিতে হবে না।',
                    style: body,
                  ),
                  if (widget.onChangeRepo != null) ...<Widget>[
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: SyncButton(
                        label: 'Repository বদলান',
                        icon: Icons.swap_horiz_rounded,
                        primary: false,
                        onPressed: _working
                            ? null
                            : () => unawaited(widget.onChangeRepo!()),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (widget.bundle != null) ...<Widget>[
            const SizedBox(height: 10),
            SyncCard(
              eyebrow: 'চাবি ও SYNC',
              title: widget.bundle!.keyGate.isUnlocked
                  ? 'Unlock করা আছে ✓'
                  : 'Lock করা আছে',
              icon: widget.bundle!.keyGate.isUnlocked
                  ? Icons.lock_open_rounded
                  : Icons.lock_rounded,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (!widget.bundle!.keyGate.isUnlocked)
                    Text(
                      'Sync-এর জন্য passphrase দিয়ে unlock করুন।',
                      style: body,
                    ),
                  SyncSwitchRow(
                    value: _remembered ?? false,
                    onChanged: _working ? null : _toggleRemembered,
                    title: 'এই ফোনে unlock মনে রাখো',
                    subtitle:
                        'চালু থাকলে নিজে নিজে sync হবে। চাবি ফোনের '
                        'সুরক্ষিত জায়গায় (OS keystore) থাকে; বন্ধ '
                        'করলেই মুছে যায়।',
                  ),
                  if (_noteBn != null) ...<Widget>[
                    const SizedBox(height: 6),
                    Text(_noteBn!, style: body.copyWith(color: c.textPrimary)),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: <Widget>[
                      SyncButton(
                        label: 'এখন sync করুন',
                        icon: Icons.sync_rounded,
                        loading: _working,
                        onPressed: _working
                            ? null
                            : () => unawaited(_fullSync()),
                      ),
                      if (!widget.bundle!.keyGate.isUnlocked)
                        SyncButton(
                          label: 'Passphrase দিয়ে unlock',
                          icon: Icons.lock_open_rounded,
                          primary: false,
                          onPressed: _working
                              ? null
                              : () => unawaited(_unlockDialog()),
                        ),
                      SyncButton(
                        label: 'Restore wizard',
                        icon: Icons.restore_rounded,
                        primary: false,
                        onPressed: _working ? null : _openRestoreWizard,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.center,
            children: <Widget>[
              if (_state.canConnect)
                SyncButton(
                  label: 'সংযোগ করুন',
                  icon: Icons.link_rounded,
                  onPressed: _connect,
                ),
              if (_state.canStart)
                SyncButton(
                  label: 'Backup শুরু করুন',
                  icon: Icons.backup_rounded,
                  onPressed: _start,
                ),
              if (_state.canCancel)
                SyncButton(
                  label: 'বাতিল করুন',
                  icon: Icons.stop_circle_outlined,
                  primary: false,
                  onPressed: _cancel,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statusChip() {
    final c = AppTheme.of(context);
    final color = switch (_state.phase) {
      SyncUiPhase.synced => c.income,
      SyncUiPhase.error || SyncUiPhase.blocked => c.mediumPriority,
      SyncUiPhase.idle => c.textSecondary,
      _ => c.primary,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.5)),
        color: color.withValues(alpha: 0.12),
      ),
      child: Text(
        _phaseChipLabel(_state.phase),
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _statCard({required String label, required String value}) {
    final c = AppTheme.of(context);
    return SyncCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: c.textSecondary, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: c.textPrimary, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  static String _phaseLabel(SyncUiPhase phase) => switch (phase) {
    SyncUiPhase.idle => 'প্রস্তুত',
    SyncUiPhase.connecting => 'সংযোগ হচ্ছে…',
    SyncUiPhase.preparing => 'Backup তৈরি হচ্ছে…',
    SyncUiPhase.encrypting => 'এনক্রিপ্ট হচ্ছে…',
    SyncUiPhase.uploading => 'Repo-তে উঠছে…',
    SyncUiPhase.verifying => 'যাচাই হচ্ছে…',
    SyncUiPhase.synced => 'Backup যাচাই হয়েছে ✓',
    SyncUiPhase.blocked => 'Backup থামিয়ে রাখা হয়েছে',
    SyncUiPhase.error => 'Backup-এ মনোযোগ দরকার',
  };

  static String _phaseChipLabel(SyncUiPhase phase) => switch (phase) {
    SyncUiPhase.idle => 'প্রস্তুত',
    SyncUiPhase.synced => 'সম্পূর্ণ ✓',
    SyncUiPhase.error => 'সমস্যা',
    SyncUiPhase.blocked => 'থামানো',
    _ => 'চলছে…',
  };

  static String _formatTime(DateTime value) {
    final local = value.toLocal().toString();
    return local.length >= 16 ? local.substring(0, 16) : local;
  }
}
