import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lifeos/theme/app_theme.dart';

/// সচেতন প্রবেশ (cooldown) — বেছে নেওয়া অ্যাপ খোলার আগে ছোট অপেক্ষা।
///
/// আসল পর্দা native (CooldownActivity), কারণ অ্যাপ খোলার মুহূর্তে
/// Flutter engine জাগানো ধীর হতো। এই ফাইলে config-এর হিসাব (test
/// করা যায়) আর preview/test-এর জন্য একই ধাঁচের Dart পর্দা আছে।
/// Config native EventStore-এর phonex_settings-এ থাকে, যাতে
/// accessibility service সরাসরি পড়তে পারে।
class CooldownConfig {
  final bool enabled;
  final int seconds; // 3/5/10/15
  final bool allApps;
  final Map<String, int> apps; // pkg -> নিজের সেকেন্ড (0 = সাধারণ)
  final int graceMinutes; // 0 = ছাড় নেই
  final bool escalate;
  final int maxSeconds;

  const CooldownConfig({
    this.enabled = false,
    this.seconds = 5,
    this.allApps = false,
    this.apps = const {},
    this.graceMinutes = 5,
    this.escalate = false,
    this.maxSeconds = 30,
  });

  factory CooldownConfig.fromSettings(Map<String, dynamic> s) {
    int readInt(String key, int fallback) =>
        int.tryParse('${s[key] ?? ''}') ?? fallback;
    final apps = <String, int>{};
    for (final part in '${s['cooldown_apps'] ?? ''}'.split(',')) {
      final kv = part.split(':');
      if (kv.length == 2 && kv[0].isNotEmpty) {
        apps[kv[0]] = int.tryParse(kv[1]) ?? 0;
      }
    }
    return CooldownConfig(
      enabled: s['cooldown_enabled'] == '1',
      seconds: readInt('cooldown_seconds', 5),
      allApps: s['cooldown_scope'] == 'all',
      apps: apps,
      graceMinutes: readInt('cooldown_grace_min', 5),
      escalate: s['cooldown_escalate'] == '1',
      maxSeconds: readInt('cooldown_max_seconds', 30),
    );
  }

  Map<String, String> toSettings() => {
    'cooldown_enabled': enabled ? '1' : '0',
    'cooldown_seconds': '$seconds',
    'cooldown_scope': allApps ? 'all' : 'selected',
    'cooldown_apps': apps.entries.map((e) => '${e.key}:${e.value}').join(','),
    'cooldown_grace_min': '$graceMinutes',
    'cooldown_escalate': escalate ? '1' : '0',
    'cooldown_max_seconds': '$maxSeconds',
  };

  CooldownConfig copyWith({
    bool? enabled,
    int? seconds,
    bool? allApps,
    Map<String, int>? apps,
    int? graceMinutes,
    bool? escalate,
    int? maxSeconds,
  }) => CooldownConfig(
    enabled: enabled ?? this.enabled,
    seconds: seconds ?? this.seconds,
    allApps: allApps ?? this.allApps,
    apps: apps ?? this.apps,
    graceMinutes: graceMinutes ?? this.graceMinutes,
    escalate: escalate ?? this.escalate,
    maxSeconds: maxSeconds ?? this.maxSeconds,
  );

  /// ফোন/মেসেজ/জরুরি/system ও LifeOS নিজে — কখনোই cooldown নয়।
  static bool isExcluded(String pkg) {
    if (pkg == 'com.lifeos.lifeos' || pkg == 'android') return true;
    const exact = {
      'com.android.systemui',
      'com.android.settings',
      'com.android.dialer',
      'com.google.android.dialer',
      'com.android.mms',
      'com.google.android.apps.messaging',
      'com.android.emergency',
      'com.android.packageinstaller',
      'com.google.android.packageinstaller',
      'com.android.permissioncontroller',
      'com.google.android.permissioncontroller',
    };
    if (exact.contains(pkg)) return true;
    return pkg.contains('.launcher') ||
        pkg.endsWith('.dialer') ||
        pkg.contains('emergency');
  }

  bool appliesTo(String pkg) =>
      enabled && !isExcluded(pkg) && (allApps || apps.containsKey(pkg));

  /// আজ কতবার খোলা হয়েছে অনুযায়ী অপেক্ষা — escalate চালু থাকলে
  /// প্রতি ৫ বার খোলায় +২ সেকেন্ড, সর্বোচ্চ সীমা পর্যন্ত।
  int effectiveSeconds(String pkg, int opensToday) {
    final own = apps[pkg] ?? 0;
    var base = own > 0 ? own : seconds;
    if (escalate && opensToday >= 5) {
      base += (opensToday ~/ 5) * 2;
    }
    return base.clamp(1, maxSeconds);
  }

  /// এখন cooldown দেখাতে হবে কিনা। [lastPassAt] শেষবার ঢোকার সময়;
  /// ছাড়ের ভেতরে থাকলে দেখাবে না।
  bool shouldTrigger(String pkg, DateTime now, DateTime? lastPassAt) {
    if (!appliesTo(pkg)) return false;
    if (graceMinutes > 0 && lastPassAt != null) {
      if (now.difference(lastPassAt).inMinutes < graceMinutes) return false;
    }
    return true;
  }
}

/// অপেক্ষার পর্দা (native পর্দার Dart রূপ — preview/test-এর জন্য)।
class CooldownGate extends StatefulWidget {
  final String appName;
  final Widget? icon;
  final String usageLine;
  final int seconds;
  final VoidCallback onEnter;
  final VoidCallback onCancel;

  const CooldownGate({
    super.key,
    required this.appName,
    this.icon,
    this.usageLine = '',
    required this.seconds,
    required this.onEnter,
    required this.onCancel,
  });

  @override
  State<CooldownGate> createState() => _CooldownGateState();
}

class _CooldownGateState extends State<CooldownGate> {
  late int _left = widget.seconds;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _left = math.max(0, _left - 1));
      if (_left == 0) _timer?.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final done = _left == 0;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) widget.onCancel();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.icon != null) Center(child: widget.icon!),
            const SizedBox(height: 14),
            Text(
              widget.appName,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w900,
                color: c.textPrimary,
              ),
            ),
            if (widget.usageLine.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                widget.usageLine,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: c.textSecondary),
              ),
            ],
            const SizedBox(height: 34),
            Center(
              child: SizedBox(
                width: 168,
                height: 168,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox.expand(
                      child: CircularProgressIndicator(
                        value: widget.seconds == 0
                            ? 1
                            : 1 - _left / widget.seconds,
                        strokeWidth: 9,
                        strokeCap: StrokeCap.round,
                        color: const Color(0xFF12B76A),
                        backgroundColor: c.textSecondary.withValues(
                          alpha: 0.18,
                        ),
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '$_left',
                          style: TextStyle(
                            fontSize: 52,
                            fontWeight: FontWeight.w900,
                            color: c.textPrimary,
                          ),
                        ),
                        Text(
                          'সেকেন্ড অপেক্ষা করো',
                          style: TextStyle(
                            fontSize: 12,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 34),
            Text(
              'তুমি কি সত্যিই ঢুকতে চাও?',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w900,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 18),
            FilledButton(
              key: const Key('cooldown-enter'),
              onPressed: done ? widget.onEnter : null,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0E9F6E),
                disabledBackgroundColor: c.textSecondary.withValues(
                  alpha: 0.25,
                ),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(done ? 'ঢুকুন' : 'ঢুকুন ($_left)'),
            ),
            const SizedBox(height: 10),
            FilledButton(
              key: const Key('cooldown-cancel'),
              onPressed: widget.onCancel,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0E9F6E),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: const Text('না, ফিরে যাই'),
            ),
          ],
        ),
      ),
    );
  }
}
