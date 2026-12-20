import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/features/life_tools/life_tools_store.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/dot_matrix.dart';

/// পুরো অ্যাপের lock: PIN (hash করে রাখা) + fingerprint (Android
/// BiometricPrompt, native channel `lifeos/biometric`)।
/// Settings থেকে চালু/বন্ধ; ভুল চেষ্টায় অপেক্ষা বাড়ে।
/// PIN hash sync-এ যায় না (allowlist-এর বাইরে)।
abstract final class AppLockConfig {
  static Map<String, dynamic> get _cfg => LifeTools.mapOf('app_lock');

  static bool get enabled => _cfg['enabled'] == true;
  static bool get useBiometric => _cfg['biometric'] != false;
  static bool get hasPin => (_cfg['hash'] as String? ?? '').isNotEmpty;

  /// PIN কত অঙ্কের — বসানোর সময় লিখে রাখা হয়, যাতে entry-তে
  /// ঠিক তত অঙ্ক পুরো হলেই মেলানো হয় (আগে ৪ অঙ্কেই মেলাত,
  /// ৬ অঙ্কের PIN-এ ভুল দেখাত)। পুরোনো PIN-এ এটা নেই (null) —
  /// প্রথম সফল unlock-এ দৈর্ঘ্য লিখে migration হয়।
  static int? get pinLength {
    final v = (_cfg['pinLength'] as num?)?.toInt();
    return (v != null && v >= 4 && v <= 6) ? v : null;
  }

  static Future<void> setPin(String pin, {bool biometric = true}) async {
    final salt = PinHash.makeSalt();
    await LifeTools.saveMap('app_lock', {
      'enabled': true,
      'biometric': biometric,
      'salt': salt,
      'hash': PinHash.hash(pin, salt),
      'pinLength': pin.length,
      'failed': 0,
      'lockedUntil': 0,
    });
  }

  static Future<void> disable() async {
    await LifeTools.saveMap('app_lock', {'enabled': false});
  }

  static Future<void> setBiometric(bool on) async {
    final cfg = _cfg;
    cfg['biometric'] = on;
    await LifeTools.saveMap('app_lock', cfg);
  }

  static int get failed => (_cfg['failed'] as num?)?.toInt() ?? 0;

  static DateTime? get lockedUntil {
    final ms = (_cfg['lockedUntil'] as num?)?.toInt() ?? 0;
    return ms <= 0 ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  static bool verifyPin(String pin) {
    final cfg = _cfg;
    final salt = cfg['salt'] as String? ?? '';
    final hash = cfg['hash'] as String? ?? '';
    if (salt.isEmpty || hash.isEmpty) return false;
    return PinHash.verify(pin, salt, hash);
  }

  static Future<void> recordFailure() async {
    final cfg = _cfg;
    final failed = ((_cfg['failed'] as num?)?.toInt() ?? 0) + 1;
    cfg['failed'] = failed;
    final wait = PinHash.lockoutSeconds(failed);
    cfg['lockedUntil'] = wait == 0
        ? 0
        : DateTime.now().add(Duration(seconds: wait)).millisecondsSinceEpoch;
    await LifeTools.saveMap('app_lock', cfg);
  }

  static Future<void> recordSuccess({int? pinLength}) async {
    final cfg = _cfg;
    // পুরোনো PIN-এর দৈর্ঘ্য প্রথম সফল unlock-এ লিখে রাখা।
    if (pinLength != null) cfg['pinLength'] = pinLength;
    cfg['failed'] = 0;
    cfg['lockedUntil'] = 0;
    await LifeTools.saveMap('app_lock', cfg);
  }
}

abstract final class Biometric {
  static const _channel = MethodChannel('lifeos/biometric');

  /// ফোনে fingerprint/face বসানো আছে কিনা।
  static Future<bool> available() async {
    try {
      return await _channel.invokeMethod<bool>('available') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> authenticate(String reason) async {
    try {
      return await _channel.invokeMethod<bool>('authenticate', {
            'reason': reason,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }
}

/// অ্যাপ খুললে (lock চালু থাকলে) আগে এই পর্দা; ঠিক হলে ভেতরে।
/// পেছনে গিয়ে ফিরলেও আবার lock হয় (২ মিনিটের বেশি বাইরে থাকলে)।
class AppLockGate extends StatefulWidget {
  final Widget child;
  const AppLockGate({super.key, required this.child});

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  bool _unlocked = false;
  DateTime? _leftAt;
  String _pin = '';
  String? _error;
  Timer? _tick;

  bool get _lockOn =>
      Hive.isBoxOpen(LifeTools.boxName) &&
      AppLockConfig.enabled &&
      AppLockConfig.hasPin;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!_lockOn) _unlocked = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _tryBiometric());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _leftAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final left = _leftAt;
      _leftAt = null;
      if (_lockOn &&
          left != null &&
          DateTime.now().difference(left) > const Duration(minutes: 2)) {
        setState(() {
          _unlocked = false;
          _pin = '';
        });
        _tryBiometric();
      }
    }
  }

  Future<void> _tryBiometric() async {
    if (_unlocked || !_lockOn || !AppLockConfig.useBiometric) return;
    if (await Biometric.available()) {
      final ok = await Biometric.authenticate('LifeOS খুলতে যাচাই করো');
      if (ok && mounted) {
        await AppLockConfig.recordSuccess();
        setState(() => _unlocked = true);
      }
    }
  }

  int get _waitSeconds {
    final until = AppLockConfig.lockedUntil;
    if (until == null) return 0;
    final diff = until.difference(DateTime.now()).inSeconds;
    return diff > 0 ? diff : 0;
  }

  Future<void> _succeed() async {
    await AppLockConfig.recordSuccess(pinLength: _pin.length);
    if (mounted) {
      setState(() {
        _unlocked = true;
        _pin = '';
        _error = null;
      });
    }
  }

  void _onDigit(String key) {
    if (_waitSeconds > 0) return;
    final known = AppLockConfig.pinLength;
    final maxLength = known ?? 6;
    if (_pin.length >= maxLength) return;
    setState(() {
      _pin += key;
      _error = null;
    });
    if (known != null) {
      // ঠিক তত অঙ্ক পুরো হলেই মেলানো — মাঝপথে নয়।
      if (_pin.length == known) _submit();
    } else if (_pin.length >= 4) {
      // পুরোনো PIN (দৈর্ঘ্য লেখা নেই): ৪/৫ অঙ্কে মিললে সঙ্গে সঙ্গে
      // খুলে দৈর্ঘ্য লিখে রাখা হয়, না মিললে ৬ অঙ্ক পর্যন্ত অপেক্ষা —
      // মাঝপথে ভুল দেখানো বা ব্যর্থ চেষ্টা গোনা হয় না।
      if (AppLockConfig.verifyPin(_pin)) {
        _succeed();
      } else if (_pin.length == 6) {
        _submit();
      }
    }
  }

  Future<void> _submit() async {
    if (_waitSeconds > 0) return;
    if (AppLockConfig.verifyPin(_pin)) {
      await _succeed();
    } else {
      await AppLockConfig.recordFailure();
      if (!mounted) return;
      setState(() {
        _pin = '';
        _error = _waitSeconds > 0
            ? 'অনেকবার ভুল হয়েছে — ${LifeTools.bnNum(_waitSeconds)} সেকেন্ড অপেক্ষা করো'
            : 'PIN মেলেনি, আবার চেষ্টা করো';
      });
      _tick?.cancel();
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() {});
        if (_waitSeconds == 0) _tick?.cancel();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_unlocked || !_lockOn) return widget.child;
    final c = AppTheme.of(context);
    return Scaffold(
      body: AppBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (c.dot) ...[
                    DotMatrixText(
                      'LIFEOS',
                      height: 30,
                      color: Colors.white,
                      accentColor: c.glow,
                      accentFrom: 4,
                    ),
                    const SizedBox(height: 18),
                    Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFF24252B),
                        border: Border.all(color: const Color(0xFF34353D)),
                      ),
                      child: Icon(Icons.lock_rounded, size: 34, color: c.glow),
                    ),
                  ] else
                    Icon(Icons.lock_rounded, size: 44, color: c.glow),
                  const SizedBox(height: 12),
                  Text(
                    'LifeOS তালাবদ্ধ',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'PIN দাও অথবা fingerprint ব্যবহার করো',
                    style: TextStyle(fontSize: 12.5, color: c.textSecondary),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < (AppLockConfig.pinLength ?? 6); i++)
                        Container(
                          width: c.dot ? 16 : 13,
                          height: c.dot ? 16 : 13,
                          margin: const EdgeInsets.symmetric(horizontal: 6),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i < _pin.length
                                ? c.glow
                                : (c.dot
                                      ? const Color(0xFF24252B)
                                      : c.textSecondary.withValues(alpha: 0.3)),
                            border: c.dot && i >= _pin.length
                                ? Border.all(
                                    color: const Color(0xFF45464E),
                                    width: 1.6,
                                  )
                                : null,
                          ),
                        ),
                    ],
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12.5, color: c.expense),
                    ),
                  ],
                  const SizedBox(height: 20),
                  for (final row in const [
                    ['1', '2', '3'],
                    ['4', '5', '6'],
                    ['7', '8', '9'],
                    ['bio', '0', 'del'],
                  ])
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (final key in row)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              child: _PinKey(
                                label: key,
                                color: c,
                                onTap: () {
                                  if (key == 'bio') {
                                    _tryBiometric();
                                  } else if (key == 'del') {
                                    if (_pin.isNotEmpty) {
                                      setState(
                                        () => _pin = _pin.substring(
                                          0,
                                          _pin.length - 1,
                                        ),
                                      );
                                    }
                                  } else {
                                    _onDigit(key);
                                  }
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PinKey extends StatelessWidget {
  final String label;
  final AppColors color;
  final VoidCallback onTap;
  const _PinKey({
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final dot = color.dot;
    return Material(
      color: dot
          ? const Color(0xFF24252B)
          : color.cardColor.withValues(alpha: 0.7),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          width: dot ? 76 : 68,
          height: dot ? 62 : 54,
          decoration: dot
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFF34353D)),
                )
              : null,
          child: Center(
            child: switch (label) {
              'bio' => Icon(
                Icons.fingerprint_rounded,
                color: color.glow,
                size: 26,
              ),
              'del' => Icon(
                Icons.backspace_outlined,
                color: color.textSecondary,
                size: 22,
              ),
              _ =>
                dot
                    ? DotMatrixText(label, height: 26, color: Colors.white)
                    : Text(
                        LifeTools.bnNum(label),
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: color.textPrimary,
                        ),
                      ),
            },
          ),
        ),
      ),
    );
  }
}

/// PIN বসানোর sheet (settings থেকে) — দুবার মিলিয়ে নিশ্চিত।
Future<bool> showSetPinSheet(BuildContext context) async {
  final first = TextEditingController();
  final second = TextEditingController();
  var biometric = true;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      final c = AppTheme.of(ctx);
      return Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          20 + MediaQuery.of(ctx).viewInsets.bottom,
        ),
        child: StatefulBuilder(
          builder: (ctx, setSheet) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'অ্যাপ lock-এর PIN বসাও',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '৬ সংখ্যার PIN। ভুলে গেলে অ্যাপের data মুছে আবার শুরু করতে হতে পারে, মনে রাখো।',
                style: TextStyle(fontSize: 12, color: c.textSecondary),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: first,
                keyboardType: TextInputType.number,
                obscureText: true,
                maxLength: 6,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'নতুন PIN',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(10)),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: second,
                keyboardType: TextInputType.number,
                obscureText: true,
                maxLength: 6,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'আবার PIN',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(10)),
                  ),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Fingerprint দিয়েও খোলা যাবে'),
                value: biometric,
                onChanged: (v) => setSheet(() => biometric = v),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: () {
                  final pin = first.text.trim();
                  if (pin.length != 6 || pin != second.text.trim()) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'PIN ৬ সংখ্যার হতে হবে আর দুবার মিলতে হবে',
                        ),
                      ),
                    );
                    return;
                  }
                  Navigator.pop(ctx, true);
                },
                child: const Text('PIN বসিয়ে lock চালু করো'),
              ),
            ],
          ),
        ),
      );
    },
  );
  if (ok == true) {
    await AppLockConfig.setPin(first.text.trim(), biometric: biometric);
    return true;
  }
  return false;
}
