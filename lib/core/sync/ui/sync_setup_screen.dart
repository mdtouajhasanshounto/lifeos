/// Setup — NEBULA onboarding shell for first-time real sync opt-in.
///
/// This widget only collects text. It has no GitHub, Hive, transport or crypto
/// import and performs no I/O: every action is routed through [onSubmit] or
/// [onPreview]. Secret text fields are obscured, cleared after submit and on
/// dispose, and never echoed into a label, route argument or error message.
library;

import 'package:flutter/material.dart';

import '../auth/auth_session.dart' show AuthMode;
import '../security/kdf_profiles.dart' show KdfProfile;
import '../sync_status.dart' show SyncException;
import '../wiring/sync_setup_controller.dart' show SyncSetupInput;
import 'nebula/nebula_button.dart';
import 'nebula/nebula_glass_card.dart';
import 'nebula/nebula_page.dart';
import 'nebula/nebula_tokens.dart';

class SyncSetupScreen extends StatefulWidget {
  const SyncSetupScreen({
    super.key,
    required this.onSubmit,
    required this.onPreview,
    this.onBack,
    this.config,
  });

  /// Receives transient [SyncSetupInput]. The caller owns persistence.
  final Future<void> Function(SyncSetupInput input) onSubmit;

  /// Opens the local-only preview without any setup.
  final VoidCallback onPreview;
  final VoidCallback? onBack;
  final NebulaPerfConfig? config;

  @override
  State<SyncSetupScreen> createState() => _SyncSetupScreenState();
}

class _SyncSetupScreenState extends State<SyncSetupScreen> {
  final TextEditingController _owner = TextEditingController();
  final TextEditingController _repo = TextEditingController();
  final TextEditingController _branch = TextEditingController(text: 'main');
  final TextEditingController _passphrase = TextEditingController();
  final TextEditingController _confirmation = TextEditingController();
  final TextEditingController _pat = TextEditingController();

  bool _privateRepo = true;
  bool _understood = false;
  bool _busy = false;
  String? _errorCode;
  KdfProfile _profile = KdfProfile.defaultProfile;

  @override
  void dispose() {
    // Best-effort clearing of transient secret buffers. No value is logged.
    _passphrase.clear();
    _confirmation.clear();
    _pat.clear();
    _owner.dispose();
    _repo.dispose();
    _branch.dispose();
    _passphrase.dispose();
    _confirmation.dispose();
    _pat.dispose();
    super.dispose();
  }

  void _submit() {
    if (_busy) return;
    final owner = _owner.text.trim();
    final repo = _repo.text.trim();
    final branch = _branch.text.trim();
    if (owner.isEmpty || repo.isEmpty || branch.isEmpty) {
      _fail('setup_repo_required');
      return;
    }
    if (!_understood) {
      _fail('setup_confirmation_required');
      return;
    }
    setState(() {
      _busy = true;
      _errorCode = null;
    });
    final input = SyncSetupInput(
      owner: owner,
      repo: repo,
      branch: branch,
      passphrase: _passphrase.text,
      confirmation: _confirmation.text,
      pat: _pat.text.trim(),
      privateRepo: _privateRepo,
      kdfProfile: _profile,
      connectMode: AuthMode.pat,
    );
    // Secret buffers are cleared as soon as the transient input is built.
    _passphrase.clear();
    _confirmation.clear();
    _pat.clear();
    widget
        .onSubmit(input)
        .then((_) {
          if (!mounted) return;
          setState(() => _busy = false);
        })
        .catchError((Object error) {
          if (!mounted) return;
          final code = error is SyncException ? error.code : 'setup_failed';
          setState(() {
            _busy = false;
            _errorCode = code;
          });
        });
  }

  void _fail(String code) => setState(() => _errorCode = code);

  @override
  Widget build(BuildContext context) {
    final effective = NebulaPerfConfig.fromContext(
      context,
      override: widget.config,
    );
    final textTheme = Theme.of(context).textTheme;
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(NebulaSpacing.sm),
      borderSide: BorderSide(
        color: NebulaColors.alpha(NebulaColors.cyan, 0.35),
      ),
    );

    return NebulaPage(
      title: 'Set up Backup & Sync',
      subtitle: 'NEBULA · one-time opt-in',
      onBack: widget.onBack,
      config: effective,
      actions: <Widget>[
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: NebulaSpacing.sm,
            vertical: NebulaSpacing.xxs + 2,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(NebulaSpacing.pillRadius),
            border: Border.all(
              color: NebulaColors.alpha(NebulaColors.amber, 0.45),
            ),
            color: NebulaColors.alpha(NebulaColors.amber, 0.10),
          ),
          child: Text(
            'SETUP',
            style: textTheme.labelSmall?.copyWith(
              color: NebulaColors.amber,
              letterSpacing: 0.8,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          NebulaGlassCard(
            config: effective,
            accent: NebulaColors.violet,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  'GitHub repository',
                  style: textTheme.titleMedium?.copyWith(
                    color: NebulaColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: NebulaSpacing.sm),
                _field(
                  label: 'Owner',
                  controller: _owner,
                  icon: Icons.person_outline,
                  border: inputBorder,
                ),
                const SizedBox(height: NebulaSpacing.xs),
                _field(
                  label: 'Repository',
                  controller: _repo,
                  icon: Icons.folder_outlined,
                  border: inputBorder,
                ),
                const SizedBox(height: NebulaSpacing.xs),
                _field(
                  label: 'Branch',
                  controller: _branch,
                  icon: Icons.account_tree_outlined,
                  border: inputBorder,
                ),
                const SizedBox(height: NebulaSpacing.xs),
                SwitchListTile.adaptive(
                  value: _privateRepo,
                  onChanged: _busy
                      ? null
                      : (value) => setState(() => _privateRepo = value),
                  title: const Text(
                    'Private repository',
                    style: TextStyle(color: NebulaColors.textPrimary),
                  ),
                  subtitle: const Text(
                    'Off = public repo (public_repo scope only)',
                    style: TextStyle(color: NebulaColors.textSecondary),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: NebulaSpacing.md),
          NebulaGlassCard(
            config: effective,
            accent: NebulaColors.cyan,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  'Encryption',
                  style: textTheme.titleMedium?.copyWith(
                    color: NebulaColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: NebulaSpacing.xs),
                Text(
                  'Passphrase: at least 12 UTF-8 bytes, confirmed, and identical '
                  'on every device. There is no server-side recovery.',
                  style: textTheme.bodySmall?.copyWith(
                    color: NebulaColors.textSecondary,
                  ),
                ),
                const SizedBox(height: NebulaSpacing.sm),
                _field(
                  label: 'Passphrase',
                  controller: _passphrase,
                  icon: Icons.key_outlined,
                  obscure: true,
                  border: inputBorder,
                ),
                const SizedBox(height: NebulaSpacing.xs),
                _field(
                  label: 'Confirm passphrase',
                  controller: _confirmation,
                  icon: Icons.key_outlined,
                  obscure: true,
                  border: inputBorder,
                ),
                const SizedBox(height: NebulaSpacing.xs),
                DropdownButtonFormField<KdfProfile>(
                  initialValue: _profile,
                  decoration: InputDecoration(
                    labelText: 'KDF profile',
                    border: inputBorder,
                  ),
                  dropdownColor: NebulaColors.deepSpace,
                  items: <DropdownMenuItem<KdfProfile>>[
                    for (final profile in KdfProfile.supported)
                      DropdownMenuItem<KdfProfile>(
                        value: profile,
                        child: Text(
                          profile.id,
                          style: const TextStyle(
                            color: NebulaColors.textPrimary,
                          ),
                        ),
                      ),
                  ],
                  onChanged: _busy
                      ? null
                      : (value) {
                          if (value != null) {
                            setState(() => _profile = value);
                          }
                        },
                ),
                if (_profile == KdfProfile.lowRam)
                  Padding(
                    padding: const EdgeInsets.only(top: NebulaSpacing.xs),
                    child: Text(
                      'Low-RAM profile: only choose this on a 2 GB class device.',
                      style: textTheme.bodySmall?.copyWith(
                        color: NebulaColors.amber,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: NebulaSpacing.md),
          NebulaGlassCard(
            config: effective,
            accent: NebulaColors.electricBlue,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  'GitHub credential',
                  style: textTheme.titleMedium?.copyWith(
                    color: NebulaColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: NebulaSpacing.xs),
                Text(
                  'A PAT is stored only in the OS keystore. Scope: '
                  '${_privateRepo ? 'repo + read:user' : 'public_repo + read:user'}. '
                  'It is never written to Hive, a file or a log.',
                  style: textTheme.bodySmall?.copyWith(
                    color: NebulaColors.textSecondary,
                  ),
                ),
                const SizedBox(height: NebulaSpacing.sm),
                _field(
                  label: 'Personal access token',
                  controller: _pat,
                  icon: Icons.lock_outline,
                  obscure: true,
                  border: inputBorder,
                ),
              ],
            ),
          ),
          const SizedBox(height: NebulaSpacing.md),
          CheckboxListTile.adaptive(
            value: _understood,
            onChanged: _busy
                ? null
                : (value) => setState(() => _understood = value ?? false),
            title: const Text(
              'I understand enabling will upload encrypted data to this repo',
              style: TextStyle(color: NebulaColors.textPrimary),
            ),
          ),
          if (_errorCode != null) ...<Widget>[
            const SizedBox(height: NebulaSpacing.xs),
            NebulaGlassCard(
              config: effective,
              accent: NebulaColors.danger,
              child: Text(
                _errorCode!,
                style: textTheme.bodySmall?.copyWith(
                  color: NebulaColors.textPrimary,
                  fontFamily: 'monospace',
                ),
              ),
            ),
          ],
          const SizedBox(height: NebulaSpacing.lg),
          Wrap(
            spacing: NebulaSpacing.sm,
            runSpacing: NebulaSpacing.sm,
            alignment: WrapAlignment.center,
            children: <Widget>[
              NebulaMagneticButton(
                label: 'Set up & enable',
                icon: Icons.shield_outlined,
                config: effective,
                loading: _busy,
                onPressed: _busy ? null : _submit,
              ),
              NebulaMagneticButton(
                label: 'Preview instead',
                icon: Icons.visibility_outlined,
                config: effective,
                onPressed: _busy ? null : widget.onPreview,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _field({
    required String label,
    required TextEditingController controller,
    required IconData icon,
    required OutlineInputBorder border,
    bool obscure = false,
  }) => TextField(
    controller: controller,
    obscureText: obscure,
    autocorrect: false,
    enableSuggestions: false,
    style: const TextStyle(color: NebulaColors.textPrimary),
    decoration: InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon, color: NebulaColors.textMuted, size: 18),
      border: border,
      enabledBorder: border,
      focusedBorder: border,
    ),
  );
}
