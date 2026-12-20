/// Setup — সহজ বাংলায় ধাপে ধাপে Backup & Sync চালু করা, নতুন ফোনে
/// আগের backup ফেরত আনা (restore), অথবা চালু থাকা অবস্থায় শুধু
/// repository বদলানো (token/passphrase আবার লাগে না)।
///
/// চালু/restore/বদল — সব ক্ষেত্রেই আগে সংযোগ পরীক্ষা বাধ্যতামূলক:
/// পরীক্ষা পাস না করলে কিছুই save হয় না। Secrets obscured, submit-এর
/// পর মুছে ফেলা হয়, কোনো label/error-এ দেখানো হয় না।
library;

import 'package:flutter/material.dart';
import 'package:lifeos/theme/app_theme.dart';

import '../auth/auth_session.dart' show AuthMode;
import '../security/kdf_profiles.dart' show KdfProfile;
import '../sync_status.dart' show SyncException;
import '../wiring/restore_controller.dart'
    show RestoreProgress, SyncRestoreInput;
import '../wiring/sync_messages_bn.dart'
    show
        ConnectionTestResult,
        banglaSyncError,
        testGitHubConnection,
        validateSetupInputBn;
import '../wiring/sync_setup_controller.dart' show SyncSetupInput;
import 'sync_theme_ui.dart';

typedef SyncConnectionTester = Future<ConnectionTestResult> Function({
  required String owner,
  required String repo,
  required String branch,
  required String pat,
});

typedef SyncStoredConnectionTester = Future<ConnectionTestResult> Function({
  required String owner,
  required String repo,
  required String branch,
});

typedef SyncRepoChangeSubmit = Future<ConnectionTestResult> Function({
  required String owner,
  required String repo,
  required String branch,
  required bool privateRepo,
});

typedef SyncRestoreSubmit = Future<void> Function(
  SyncRestoreInput input,
  void Function(RestoreProgress progress) onProgress,
);

class SyncSetupScreen extends StatefulWidget {
  const SyncSetupScreen({
    super.key,
    required this.onSubmit,
    required this.onPreview,
    this.onRestore,
    this.onTestConnection,
    this.onBack,
    this.initialRestoreMode = false,
    this.initialOwner = '',
    this.initialRepo = '',
    this.initialBranch = 'main',
    this.initialPrivateRepo = true,
    this.repoEditMode = false,
    this.onSubmitRepoChange,
    this.onTestStoredConnection,
  });

  /// প্রথম backup setup. Caller owns persistence.
  final Future<void> Function(SyncSetupInput input) onSubmit;

  /// নতুন ফোনে restore. Null হলে restore অপশন দেখায় না।
  final SyncRestoreSubmit? onRestore;

  /// সংযোগ পরীক্ষা; default আসল GitHub read-only পরীক্ষা।
  final SyncConnectionTester? onTestConnection;

  /// Opens the local-only preview without any setup.
  final VoidCallback onPreview;
  final VoidCallback? onBack;
  final bool initialRestoreMode;

  /// আগের মান (repo বদলানোর সময় বসানো থাকে)।
  final String initialOwner;
  final String initialRepo;
  final String initialBranch;
  final bool initialPrivateRepo;

  /// শুধু repository বদলানো — token/passphrase ঘর থাকে না।
  final bool repoEditMode;
  final SyncRepoChangeSubmit? onSubmitRepoChange;
  final SyncStoredConnectionTester? onTestStoredConnection;

  @override
  State<SyncSetupScreen> createState() => _SyncSetupScreenState();
}

class _SyncSetupScreenState extends State<SyncSetupScreen> {
  late final TextEditingController _owner = TextEditingController(
    text: widget.initialOwner,
  );
  late final TextEditingController _repo = TextEditingController(
    text: widget.initialRepo,
  );
  late final TextEditingController _branch = TextEditingController(
    text: widget.initialBranch,
  );
  final TextEditingController _passphrase = TextEditingController();
  final TextEditingController _confirmation = TextEditingController();
  final TextEditingController _pat = TextEditingController();

  late bool _privateRepo = widget.initialPrivateRepo;
  bool _understood = false;
  bool _rememberUnlock = false;
  bool _busy = false;
  bool _testing = false;
  late bool _restoreMode = widget.initialRestoreMode;
  String? _errorBn;
  String? _testResultBn;
  bool _testOk = false;
  String? _testedSignature;
  String? _progressBn;
  double? _progressFraction;
  KdfProfile _profile = KdfProfile.defaultProfile;

  bool get _editMode => widget.repoEditMode;

  /// কোন মানগুলোর ওপর সংযোগ পরীক্ষা পাস করেছে — মান বদলালেই আবার
  /// পরীক্ষা লাগবে। Token নিজে রাখা হয় না, শুধু দৈর্ঘ্য+hash।
  String get _signature =>
      '${_owner.text.trim()}|${_repo.text.trim()}|${_branch.text.trim()}|'
      '${_pat.text.trim().length}:${_pat.text.trim().hashCode}';

  @override
  void dispose() {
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

  String? _validate() {
    if (_editMode) {
      return validateSetupInputBn(
        owner: _owner.text,
        repo: _repo.text,
        branch: _branch.text,
        pat: 'stored-token',
        passphrase: 'stored-passphrase',
        confirmation: 'stored-passphrase',
        understood: true,
      );
    }
    return validateSetupInputBn(
      owner: _owner.text,
      repo: _repo.text,
      branch: _branch.text,
      pat: _pat.text,
      passphrase: _passphrase.text,
      confirmation: _confirmation.text,
      understood: _understood,
      restoreMode: _restoreMode,
    );
  }

  Future<bool> _runConnectionTest() async {
    final validation = validateSetupInputBn(
      owner: _owner.text,
      repo: _repo.text,
      branch: _branch.text,
      pat: _editMode ? 'stored-token' : _pat.text,
      passphrase: 'connection-test-only',
      confirmation: 'connection-test-only',
      understood: true,
    );
    if (validation != null) {
      setState(() {
        _testOk = false;
        _testResultBn = validation;
        _testedSignature = null;
      });
      return false;
    }
    setState(() {
      _testing = true;
      _testResultBn = null;
    });
    try {
      final ConnectionTestResult result;
      if (_editMode) {
        final tester = widget.onTestStoredConnection;
        result = tester == null
            ? const ConnectionTestResult(
                ok: false,
                messageBn: 'সংযোগ পরীক্ষা করা যাচ্ছে না। আবার চেষ্টা করুন।',
              )
            : await tester(
                owner: _owner.text.trim(),
                repo: _repo.text.trim(),
                branch: _branch.text.trim(),
              );
      } else {
        final tester =
            widget.onTestConnection ??
            ({
              required String owner,
              required String repo,
              required String branch,
              required String pat,
            }) => testGitHubConnection(
              owner: owner,
              repo: repo,
              branch: branch,
              pat: pat,
            );
        result = await tester(
          owner: _owner.text.trim(),
          repo: _repo.text.trim(),
          branch: _branch.text.trim(),
          pat: _pat.text.trim(),
        );
      }
      if (!mounted) return false;
      setState(() {
        _testing = false;
        _testOk = result.ok;
        _testResultBn = result.messageBn;
        _testedSignature = result.ok ? _signature : null;
      });
      return result.ok;
    } catch (_) {
      if (!mounted) return false;
      setState(() {
        _testing = false;
        _testOk = false;
        _testResultBn = banglaSyncError('transport_network');
        _testedSignature = null;
      });
      return false;
    }
  }

  Future<void> _testConnection() async {
    if (_busy || _testing) return;
    await _runConnectionTest();
  }

  Future<void> _submit() async {
    if (_busy || _testing) return;
    final validation = _validate();
    if (validation != null) {
      setState(() => _errorBn = validation);
      return;
    }
    // সংযোগ পরীক্ষা বাধ্যতামূলক — এই মানগুলোর ওপর পাস না থাকলে
    // আগে পরীক্ষা চলবে, ব্যর্থ হলে কিছুই save হবে না।
    if (_testedSignature != _signature) {
      final ok = await _runConnectionTest();
      if (!mounted) return;
      if (!ok) {
        setState(
          () => _errorBn =
              'সংযোগ পরীক্ষা পাস করেনি, তাই কিছুই save হয়নি। '
              'ওপরের কারণটা ঠিক করে আবার চেষ্টা করুন।',
        );
        return;
      }
    }
    setState(() {
      _busy = true;
      _errorBn = null;
      _progressBn = _editMode
          ? 'Repository বদলানো হচ্ছে…'
          : _restoreMode
          ? 'Restore শুরু হচ্ছে…'
          : 'প্রথম backup তৈরি হচ্ছে…';
      _progressFraction = null;
    });

    if (_editMode) {
      try {
        final submit = widget.onSubmitRepoChange;
        final result = submit == null
            ? const ConnectionTestResult(
                ok: false,
                messageBn: 'Repository বদলানো যাচ্ছে না। আবার চেষ্টা করুন।',
              )
            : await submit(
                owner: _owner.text.trim(),
                repo: _repo.text.trim(),
                branch: _branch.text.trim(),
                privateRepo: _privateRepo,
              );
        if (!mounted) return;
        setState(() {
          _busy = false;
          if (result.ok) {
            _progressBn = result.messageBn;
            _progressFraction = 1;
          } else {
            _progressBn = null;
            _errorBn = result.messageBn;
          }
        });
        if (result.ok) {
          await Future<void>.delayed(const Duration(milliseconds: 650));
          if (mounted) widget.onBack?.call();
        }
      } catch (error) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _progressBn = null;
          _errorBn = banglaSyncError(
            error is SyncException ? error.code : null,
          );
        });
      }
      return;
    }

    final Future<void> future;
    if (_restoreMode && widget.onRestore != null) {
      final input = SyncRestoreInput(
        owner: _owner.text.trim(),
        repo: _repo.text.trim(),
        branch: _branch.text.trim(),
        passphrase: _passphrase.text,
        pat: _pat.text.trim(),
        privateRepo: _privateRepo,
        rememberUnlock: _rememberUnlock,
      );
      _passphrase.clear();
      _confirmation.clear();
      _pat.clear();
      future = widget.onRestore!(input, (progress) {
        if (!mounted) return;
        setState(() {
          _progressBn = progress.labelBn;
          _progressFraction = progress.fraction;
        });
      });
    } else {
      final input = SyncSetupInput(
        owner: _owner.text.trim(),
        repo: _repo.text.trim(),
        branch: _branch.text.trim(),
        passphrase: _passphrase.text,
        confirmation: _confirmation.text,
        pat: _pat.text.trim(),
        privateRepo: _privateRepo,
        kdfProfile: _profile,
        connectMode: AuthMode.pat,
        rememberUnlock: _rememberUnlock,
      );
      _passphrase.clear();
      _confirmation.clear();
      _pat.clear();
      future = widget.onSubmit(input);
    }

    future
        .then((_) {
          if (!mounted) return;
          setState(() {
            _busy = false;
            _progressBn = _restoreMode
                ? 'Restore শেষ ✓'
                : 'Setup শেষ ✓ প্রথম backup চলছে।';
            _progressFraction = 1;
          });
        })
        .catchError((Object error) {
          if (!mounted) return;
          final code = error is SyncException ? error.code : null;
          setState(() {
            _busy = false;
            _progressBn = null;
            _errorBn = banglaSyncError(code);
          });
        });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final body = syncBodyStyle(context);
    final warn = body.copyWith(
      color: c.mediumPriority,
      fontWeight: FontWeight.w600,
    );

    return SyncPage(
      title: _editMode
          ? 'Repository বদলান'
          : _restoreMode
          ? 'আগের backup ফেরত আনুন'
          : 'Backup & Sync চালু করুন',
      subtitle: _editMode
          ? 'Token আর passphrase আগেরটাই থাকবে'
          : 'এনক্রিপ্ট করা backup আপনার GitHub repo-তে',
      onBack: widget.onBack,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (!_editMode && widget.onRestore != null) ...<Widget>[
            SyncCard(
              child: SyncSwitchRow(
                value: _restoreMode,
                onChanged: _busy
                    ? null
                    : (value) => setState(() {
                        _restoreMode = value;
                        _errorBn = null;
                        _testResultBn = null;
                        _testedSignature = null;
                      }),
                title: 'নতুন ফোন — আগের backup ফেরত আনব',
                subtitle:
                    'আগে অন্য ফোনে backup চালু থাকলে এটা চালু করুন; '
                    'একই repo, token আর passphrase লাগবে।',
              ),
            ),
            const SizedBox(height: 10),
          ],
          SyncCard(
            eyebrow: _editMode ? 'REPOSITORY' : 'ধাপ ১ · GITHUB REPO',
            title: 'Private repository',
            icon: Icons.folder_rounded,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  _editMode
                      ? 'নতুন repository-র তথ্য দিন। সংযোগ পরীক্ষা পাস '
                            'করলেই বদলে যাবে — token আর passphrase '
                            'আবার দিতে হবে না, backup-এর চাবিও আগেরটাই '
                            'থাকবে।'
                      : 'GitHub-এ একটা private repository বানান '
                            '(নাম যেমন Lifeos-backup)। খালি থাকলেও '
                            'সমস্যা নেই — চালু করলে অ্যাপ নিজেই প্রথম '
                            'ফাইল বসিয়ে নেবে। আপনার data এনক্রিপ্ট হয়ে '
                            'এই repo-তেই থাকবে, GitHub-ও পড়তে পারবে না।',
                  style: body,
                ),
                const SizedBox(height: 10),
                SyncField(
                  label: 'GitHub username (owner)',
                  hint: 'যেমন: mdtouajhasanshounto',
                  controller: _owner,
                  icon: Icons.person_rounded,
                  enabled: !_busy,
                ),
                const SizedBox(height: 8),
                SyncField(
                  label: 'Repository-র নাম',
                  hint: 'যেমন: Lifeos-backup',
                  controller: _repo,
                  icon: Icons.folder_rounded,
                  enabled: !_busy,
                ),
                const SizedBox(height: 8),
                SyncField(
                  label: 'Branch',
                  hint: 'সাধারণত: main',
                  controller: _branch,
                  icon: Icons.account_tree_rounded,
                  enabled: !_busy,
                ),
                const SizedBox(height: 4),
                SyncSwitchRow(
                  value: _privateRepo,
                  onChanged: _busy
                      ? null
                      : (value) => setState(() => _privateRepo = value),
                  title: 'Private repository',
                  subtitle: 'বন্ধ = public repo',
                ),
              ],
            ),
          ),
          if (!_editMode) ...<Widget>[
            const SizedBox(height: 10),
            SyncCard(
              eyebrow: 'ধাপ ২ · TOKEN (PAT)',
              title: 'GitHub token',
              icon: Icons.vpn_key_rounded,
              accent: c.mediumPriority,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    'Browser-এ github.com → Settings → Developer '
                    'settings → Personal access tokens → Fine-grained '
                    'tokens → Generate new token। Repository access-এ '
                    '"Only select repositories" বেছে আপনার backup '
                    'repo-টা দিন, Permissions-এ Contents: Read and '
                    'write দিন। তারপর token কপি করে নিচে বসান। '
                    'Token শুধু এই ফোনের সুরক্ষিত জায়গায় থাকে।',
                    style: body,
                  ),
                  const SizedBox(height: 10),
                  SyncField(
                    label: 'GitHub token (PAT)',
                    hint: 'কপি করা token বসান',
                    controller: _pat,
                    icon: Icons.lock_rounded,
                    obscure: true,
                    enabled: !_busy,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            SyncCard(
              eyebrow: 'ধাপ ৩ · PASSPHRASE',
              title: _restoreMode ? 'আগের passphrase' : 'Backup-এর চাবি',
              icon: Icons.key_rounded,
              accent: c.expense,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    _restoreMode
                        ? 'আগের ফোনে যে passphrase দিয়েছিলেন ঠিক '
                              'সেটাই দিন। ভুল হলে backup খুলবে না — '
                              'অন্য কোনো উপায় নেই।'
                        : 'অন্তত ১২ অক্ষরের একটা passphrase বেছে নিন — '
                              'লম্বা বাক্যের মতো হলে মনে রাখা সহজ।',
                    style: body,
                  ),
                  if (!_restoreMode) ...<Widget>[
                    const SizedBox(height: 6),
                    Text(
                      '⚠ সতর্কতা: passphrase হারিয়ে গেলে backup আর '
                      'কখনো খোলা যাবে না। আমাদের কাছেও কোনো কপি '
                      'থাকে না — কাগজে লিখে নিরাপদ জায়গায় রাখুন।',
                      style: warn,
                    ),
                  ],
                  const SizedBox(height: 10),
                  SyncField(
                    label: 'Passphrase',
                    hint: 'অন্তত ১২ অক্ষর',
                    controller: _passphrase,
                    icon: Icons.key_rounded,
                    obscure: true,
                    enabled: !_busy,
                  ),
                  if (!_restoreMode) ...<Widget>[
                    const SizedBox(height: 8),
                    SyncField(
                      label: 'Passphrase আবার লিখুন',
                      hint: 'একই passphrase আবার',
                      controller: _confirmation,
                      icon: Icons.key_rounded,
                      obscure: true,
                      enabled: !_busy,
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<KdfProfile>(
                      initialValue: _profile,
                      isExpanded: true,
                      style: TextStyle(color: c.textPrimary, fontSize: 13),
                      dropdownColor: c.surfaceColor,
                      decoration: InputDecoration(
                        labelText: 'চাবি বানানোর শক্তি (KDF)',
                        labelStyle: TextStyle(
                          color: c.textSecondary,
                          fontSize: 13,
                        ),
                        prefixIcon: Icon(
                          Icons.shield_rounded,
                          size: 19,
                          color: c.primary,
                        ),
                        filled: true,
                        fillColor: c.surfaceColor.withValues(alpha: 0.45),
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      items: <DropdownMenuItem<KdfProfile>>[
                        for (final profile in KdfProfile.supported)
                          DropdownMenuItem<KdfProfile>(
                            value: profile,
                            child: Text(profile.id),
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
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          'Low-RAM: শুধু ২ GB RAM-এর ফোনে বেছে নিন।',
                          style: warn,
                        ),
                      ),
                  ],
                  const SizedBox(height: 4),
                  SyncSwitchRow(
                    value: _rememberUnlock,
                    onChanged: _busy
                        ? null
                        : (value) => setState(() => _rememberUnlock = value),
                    title: 'এই ফোনে unlock মনে রাখো',
                    subtitle:
                        'চালু থাকলে নিজে নিজে sync হবে (passphrase '
                        'চাইবে না)। চাবি ফোনের সুরক্ষিত জায়গায় থাকে — '
                        'তবে ফোন আনলক অবস্থায় কেউ হাতে পেলে ঝুঁকি '
                        'থাকে। পরে যেকোনো সময় বন্ধ করা যায়।',
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          SyncCard(
            eyebrow: _editMode ? 'সংযোগ পরীক্ষা' : 'ধাপ ৪ · সংযোগ পরীক্ষা',
            title: 'ঠিক আছে কিনা দেখুন',
            icon: Icons.wifi_tethering_rounded,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  'চালু করার আগে সংযোগ পরীক্ষা বাধ্যতামূলক — '
                  'repository আর token ঠিক আছে কিনা শুধু পড়ে '
                  'যাচাই হবে, কিছু লেখা হবে না। পরীক্ষা পাস না '
                  'করলে কিছুই save হবে না।',
                  style: body,
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: SyncButton(
                    label: _testing ? 'পরীক্ষা চলছে…' : 'সংযোগ পরীক্ষা করুন',
                    icon: Icons.visibility_rounded,
                    primary: false,
                    loading: _testing,
                    onPressed: (_busy || _testing) ? null : _testConnection,
                  ),
                ),
                if (_testResultBn != null) ...<Widget>[
                  const SizedBox(height: 8),
                  Text(
                    _testResultBn!,
                    style: body.copyWith(
                      color: _testOk ? c.income : c.mediumPriority,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (!_editMode) ...<Widget>[
            const SizedBox(height: 6),
            SyncCheckRow(
              value: _understood,
              onChanged: _busy
                  ? null
                  : (value) => setState(() => _understood = value ?? false),
              label: _restoreMode
                  ? 'বুঝেছি — restore করলে এই ফোনে backup-এর data নামবে'
                  : 'বুঝেছি — চালু করলে এনক্রিপ্ট করা data আমার repo-তে উঠবে',
            ),
          ],
          if (_errorBn != null) ...<Widget>[
            const SizedBox(height: 8),
            SyncCard(
              eyebrow: 'আটকে গেছে',
              icon: Icons.error_outline_rounded,
              accent: c.expense,
              child: Text(
                _errorBn!,
                style: body.copyWith(color: c.textPrimary),
              ),
            ),
          ],
          if (_progressBn != null) ...<Widget>[
            const SizedBox(height: 10),
            SyncCard(
              eyebrow: _editMode ? 'অগ্রগতি' : 'ধাপ ৫ · অগ্রগতি',
              title: _editMode
                  ? 'Repository বদলানো'
                  : _restoreMode
                  ? 'Restore চলছে'
                  : 'প্রথম backup',
              icon: Icons.sync_rounded,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(_progressBn!, style: body),
                  const SizedBox(height: 8),
                  SyncProgressBar(fraction: _progressFraction ?? 0.15),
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
              SyncButton(
                label: _editMode
                    ? 'Repository বদলান'
                    : _restoreMode
                    ? 'Restore শুরু করুন'
                    : 'চালু করুন',
                icon: Icons.shield_rounded,
                loading: _busy,
                onPressed: _busy ? null : _submit,
              ),
              if (!_editMode)
                SyncButton(
                  label: 'Preview দেখুন',
                  icon: Icons.visibility_rounded,
                  primary: false,
                  onPressed: _busy ? null : widget.onPreview,
                ),
            ],
          ),
        ],
      ),
    );
  }
}
