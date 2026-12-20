/// ব্যাকআপ রিস্টোর wizard — Backup setup/settings-এর theme ধাঁচে
/// (Glass/খাতা/Friday/রমজান সব pack, slim কার্ড, বাংলা লেখা)।
///
/// Widget-টি standalone: কোনো app route table-এ নেই, global state পড়ে না।
/// Caller controller inject করে, তাই fixture দিয়েই পরীক্ষা করা যায়।
library;

import 'package:flutter/material.dart';
import 'package:lifeos/theme/app_theme.dart';

import '../restore/restore_manager.dart';
import '../restore/restore_plan.dart';
import '../sync_status.dart';
import 'sync_theme_ui.dart';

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

/// তিন ধাপের wizard: পরিধি ঠিক করা, metadata-only প্রিভিউ দেখা, তারপর
/// প্রয়োগ (mirror mode-এ টাইপ করা `RESTORE` gate সহ)।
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
  final TextEditingController _typedController = TextEditingController();
  RestorePlan? _plan;
  bool _busy = false;
  bool _previewAcknowledged = false;
  String _typed = '';
  String? _error;

  @override
  void dispose() {
    _typedController.dispose();
    super.dispose();
  }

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
        _typedController.clear();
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
    final c = AppTheme.of(context);
    return SyncPage(
      title: 'ব্যাকআপ রিস্টোর',
      subtitle: 'আগে প্রিভিউ — নিশ্চিত না করলে কিছু লেখা হয় না',
      onBack: widget.onBack ?? () => Navigator.of(context).maybePop(),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _stepIndicator(context),
          const SizedBox(height: 14),
          switch (_step) {
            RestoreWizardStep.setup => _setup(context),
            RestoreWizardStep.preview => _previewView(context),
            RestoreWizardStep.confirm => _confirmView(context),
          },
          if (_error != null) ...<Widget>[
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(Icons.error_outline_rounded, size: 17, color: c.expense),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    _error!,
                    style: TextStyle(color: c.expense, fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _stepIndicator(BuildContext context) {
    final c = AppTheme.of(context);
    const labels = <String>['পরিধি', 'প্রিভিউ', 'নিশ্চিতকরণ'];
    final current = _step.index;
    return Row(
      children: <Widget>[
        for (var i = 0; i < labels.length; i++) ...<Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Container(
                  height: 4,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(2),
                    color: i <= current
                        ? c.primary
                        : c.textSecondary.withValues(alpha: 0.25),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  labels[i],
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: i <= current ? c.textPrimary : c.textSecondary,
                    fontSize: 11.5,
                    fontWeight: i == current
                        ? FontWeight.w700
                        : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          if (i < labels.length - 1) const SizedBox(width: 8),
        ],
      ],
    );
  }

  Widget _setup(BuildContext context) {
    final c = AppTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SyncCard(
          title: 'রিস্টোরের ধরন',
          icon: Icons.tune_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final mode in RestoreMode.values)
                    ChoiceChip(
                      label: Text(_modeLabel(mode)),
                      selected: _mode == mode,
                      showCheckmark: false,
                      labelStyle: TextStyle(
                        color: _mode == mode ? c.primary : c.textSecondary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                      selectedColor: c.primary.withValues(alpha: 0.16),
                      backgroundColor: c.surfaceColor.withValues(
                        alpha: c.notebook ? 0.55 : 0.45,
                      ),
                      side: BorderSide(
                        color: _mode == mode
                            ? c.primary.withValues(alpha: 0.65)
                            : c.textSecondary.withValues(alpha: 0.35),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      onSelected: _busy
                          ? null
                          : (selected) {
                              if (selected) setState(() => _mode = mode);
                            },
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                switch (_mode) {
                  RestoreMode.merge =>
                    'ব্যাকআপের তথ্য এখনকার তথ্যের সঙ্গে মিলিয়ে বসবে; '
                        'এই ফোনের বাড়তি তথ্য মুছবে না।',
                  RestoreMode.selective =>
                    'শুধু নিচে বেছে নেওয়া অংশগুলোই রিস্টোর হবে।',
                  RestoreMode.replace =>
                    'ব্যাকআপের অবস্থাই হুবহু বসবে — এই ফোনের বাড়তি তথ্য '
                        'মুছে যাবে। নিশ্চিত করতে RESTORE লিখতে হবে।',
                },
                style: syncBodyStyle(context)
                    .copyWith(color: _mode.isMirror ? c.highPriority : null),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SyncCard(
          title: 'অংশসমূহ',
          icon: Icons.folder_outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (_mode != RestoreMode.selective)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    'সব অংশই রিস্টোর হবে। অংশ বেছে নিতে ওপরে '
                    '“বেছে বেছে” ধরন নিন।',
                    style: syncBodyStyle(context),
                  ),
                ),
              for (final parent
                  in RestoreDependencies.allParents.toList()..sort())
                _moduleTile(context, parent),
            ],
          ),
        ),
        const SizedBox(height: 14),
        SyncButton(
          label: 'প্রিভিউ বানান',
          icon: Icons.visibility_outlined,
          loading: _busy,
          onPressed: _busy ? null : _preview,
        ),
      ],
    );
  }

  Widget _moduleTile(BuildContext context, String module) {
    final expanded = RestoreDependencies.expand(<String>{module});
    final selected = expanded.every(_selection.contains);
    final disabled = _mode != RestoreMode.selective || _busy;
    final dependent = expanded.length - 1;
    return SyncCheckRow(
      value: selected,
      onChanged: disabled ? null : (value) => _toggle(module, value ?? false),
      label: dependent > 0
          ? '${_moduleLabel(module)} (সঙ্গে আরও ${_bn(dependent)}টি '
                'নির্ভরশীল অংশ)'
          : _moduleLabel(module),
    );
  }

  Widget _previewView(BuildContext context) {
    final c = AppTheme.of(context);
    final plan = _plan;
    if (plan == null) return const SizedBox.shrink();
    final safe = plan.toSafeMap();
    final rows = <(String, String)>[
      ('ধরন', _modeLabel(plan.mode)),
      ('নতুন যোগ হবে', _bn(safe['insert'])),
      ('হালনাগাদ হবে', _bn(safe['update'])),
      ('দ্বন্দ্ব (আলাদা কপি থাকবে)', _bn(safe['conflict'])),
      ('শুধু এই ফোনে আছে', _bn(safe['localOnly'])),
      ('মুছে যাবে (মিরর)', _bn(safe['mirrorDelete'])),
      ('মিডিয়া ফাইল', _bn(safe['mediaFiles'])),
      ('মিডিয়ার আকার', _bytes(safe['mediaBytes'])),
      ('নিরাপত্তা স্ন্যাপশট (আনুমানিক)', _bytes(safe['snapshotEstimate'])),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SyncCard(
          title: 'প্রিভিউ সারসংক্ষেপ',
          icon: Icons.fact_check_outlined,
          child: Column(
            children: <Widget>[
              for (final (label, value) in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          label,
                          style: TextStyle(
                            color: c.textSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        value,
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: <Widget>[
            Expanded(
              child: SyncButton(
                label: 'পেছনে',
                icon: Icons.arrow_back_rounded,
                primary: false,
                onPressed: _busy
                    ? null
                    : () => setState(() => _step = RestoreWizardStep.setup),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SyncButton(
                label: _mode.isMirror ? 'এগিয়ে যান' : 'রিস্টোর করুন',
                icon: _mode.isMirror
                    ? Icons.arrow_forward_rounded
                    : Icons.restore_rounded,
                loading: _busy,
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
            ),
          ],
        ),
      ],
    );
  }

  Widget _confirmView(BuildContext context) {
    final c = AppTheme.of(context);
    final ready =
        _typed == TypedRestoreKeyGate.requiredPhrase &&
        _previewAcknowledged &&
        !_busy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SyncCard(
          title: 'বিপজ্জনক: পুরোপুরি বদলে ফেলা',
          icon: Icons.warning_amber_rounded,
          accent: c.expense,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'ব্যাকআপের অবস্থা হুবহু বসাতে RESTORE লিখুন। কিছু লেখার '
                'আগে যাচাই করা নিরাপত্তা স্ন্যাপশট নেওয়া হবে।',
                style: syncBodyStyle(context),
              ),
              const SizedBox(height: 12),
              // SyncField-এর ধাঁচেই, তবে টাইপ করা লেখা state-এ ওঠে।
              TextField(
                controller: _typedController,
                enabled: !_busy,
                onChanged: (value) => setState(() => _typed = value.trim()),
                obscureText: false,
                autocorrect: false,
                enableSuggestions: false,
                style: TextStyle(color: c.textPrimary, fontSize: 14),
                decoration: InputDecoration(
                  labelText: 'নিশ্চিত করতে RESTORE লিখুন',
                  labelStyle: TextStyle(color: c.textSecondary, fontSize: 13),
                  prefixIcon: Icon(
                    Icons.keyboard_outlined,
                    size: 19,
                    color: c.expense,
                  ),
                  filled: true,
                  fillColor: c.surfaceColor.withValues(
                    alpha: c.notebook ? 0.55 : 0.45,
                  ),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(
                      color: c.textSecondary.withValues(alpha: 0.35),
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(
                      color: c.textSecondary.withValues(alpha: 0.35),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: c.expense, width: 1.4),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              SyncCheckRow(
                value: _previewAcknowledged,
                onChanged: _busy
                    ? null
                    : (value) =>
                          setState(() => _previewAcknowledged = value ?? false),
                label: 'আমি প্রিভিউ ও স্ন্যাপশটের আকার দেখেছি।',
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: <Widget>[
            Expanded(
              child: SyncButton(
                label: 'পেছনে',
                icon: Icons.arrow_back_rounded,
                primary: false,
                onPressed: _busy
                    ? null
                    : () => setState(() => _step = RestoreWizardStep.preview),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SyncButton(
                label: 'বদলে ফেলুন',
                icon: Icons.warning_amber_rounded,
                loading: _busy,
                color: c.expense,
                onPressed: ready ? _apply : null,
              ),
            ),
          ],
        ),
      ],
    );
  }

  String _modeLabel(RestoreMode mode) => switch (mode) {
    RestoreMode.merge => 'মেলানো (সাধারণ)',
    RestoreMode.selective => 'বেছে বেছে',
    RestoreMode.replace => 'পুরোপুরি বদলানো',
  };

  String _moduleLabel(String module) => switch (module) {
    'tasks' => 'কাজ',
    'notes' => 'নোট',
    'collections' => 'কালেকশন',
    'habits' => 'অভ্যাস',
    'inbox' => 'ইনবক্স',
    'deen_personal' => 'দ্বীন (ব্যক্তিগত)',
    'settings' => 'সেটিংস',
    'money' => 'অর্থ',
    'history' => 'ইতিহাস',
    _ => module,
  };

  String _safeError(Object error) => error is SyncException
      ? error.message
      : 'রিস্টোর সম্পন্ন হয়নি। কোনো বদল প্রকাশ করা হয়নি।';
}

/// সংখ্যা বাংলা অঙ্কে।
String _bn(Object? value) {
  const digits = <String>['০', '১', '২', '৩', '৪', '৫', '৬', '৭', '৮', '৯'];
  return '$value'.split('').map((ch) {
    final i = int.tryParse(ch);
    return i == null ? ch : digits[i];
  }).join();
}

String _bytes(Object? value) {
  final bytes = value is num ? value.toDouble() : 0.0;
  if (bytes < 1024) return '${_bn(bytes.round())} বাইট';
  if (bytes < 1024 * 1024) {
    return '${_bn((bytes / 1024).toStringAsFixed(1))} KB';
  }
  return '${_bn((bytes / (1024 * 1024)).toStringAsFixed(1))} MB';
}
