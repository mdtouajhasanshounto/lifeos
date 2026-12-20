import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lifeos/phonex/cooldown_settings_screen.dart';
import 'package:lifeos/phonex/device_api.dart';
import 'package:lifeos/phonex/phonex_engine.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/slim_glass_card.dart';

/// App Lock তালিকা — আসল app icon, অনুমতি অবস্থা ঠিকমতো যাচাই,
/// Settings থেকে ফিরলেই নিজে হালনাগাদ।
class AppLockScreen extends StatefulWidget {
  const AppLockScreen({super.key});

  @override
  State<AppLockScreen> createState() => _AppLockScreenState();
}

class _AppLockScreenState extends State<AppLockScreen>
    with WidgetsBindingObserver {
  bool _loading = true;
  bool _access = false;
  List<InstalledApp> _apps = [];
  List<String> _locked = [];
  Map<String, int> _attempts = {};
  final _query = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _query.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_loading) _load(silent: true);
  }

  Future<void> _load({bool silent = false, bool force = false}) async {
    if (!silent) setState(() => _loading = true);
    final results = await Future.wait<dynamic>([
      DeviceApi.installedApps(force: force),
      DeviceApi.lockedApps(),
      DeviceApi.accessibilityEnabled(),
    ]);
    final locked = results[1] as List<String>;
    // ভুল চেষ্টার হিসাব একসঙ্গে (আগে একটার পর একটা অপেক্ষা হতো)।
    final counts = await Future.wait([
      for (final p in locked) DeviceApi.failedAttempts(p),
    ]);
    final attempts = <String, int>{
      for (var i = 0; i < locked.length; i++) locked[i]: counts[i],
    };
    if (!mounted) return;
    setState(() {
      _apps =
          (results[0] as List<Map<String, dynamic>>)
              .map(InstalledApp.fromMap)
              .where(
                (a) =>
                    a.pkg != 'com.lifeos.lifeos' &&
                    !a.pkg.contains('.launcher'),
              )
              .toList()
            ..sort((a, b) {
              final al = locked.contains(a.pkg) ? 0 : 1;
              final bl = locked.contains(b.pkg) ? 0 : 1;
              if (al != bl) return al - bl;
              return a.label.compareTo(b.label);
            });
      _locked = locked;
      _attempts = attempts;
      _access = results[2] as bool;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final q = _query.text.toLowerCase();
    final filtered = _apps
        .where(
          (a) =>
              q.isEmpty ||
              a.label.toLowerCase().contains(q) ||
              a.pkg.toLowerCase().contains(q),
        )
        .toList();
    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          title: const Text(
            'App Lock',
            style: TextStyle(
              fontFamily: 'HindSiliguri',
              fontWeight: FontWeight.w800,
            ),
          ),
          actions: [
            IconButton(
              onPressed: () => _load(force: true),
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: _loading
            ? _skeleton(c)
            : RefreshIndicator(
                color: c.primary,
                onRefresh: () => _load(force: true),
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 28),
                  // শুধু চোখে পড়া সারি বানাবে — আগে সব অ্যাপ একসঙ্গে
                  // বানানো হতো, খুলতেই আটকে যেত।
                  itemCount: filtered.length + 2,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _accessCard(c),
                          const SizedBox(height: 8),
                          SlimGlassCard(
                            icon: Icons.self_improvement_rounded,
                            title: 'সচেতন প্রবেশ',
                            subtitle: 'অ্যাপ খোলার আগে ছোট অপেক্ষা — সেটিংস',
                            accent: c.lowPriority,
                            decor: CardDecor.flower,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const CooldownSettingsScreen(),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _query,
                            onChanged: (_) => setState(() {}),
                            style: TextStyle(
                              color: c.textPrimary,
                              fontSize: 14,
                            ),
                            decoration: InputDecoration(
                              hintText: 'অ্যাপ খুঁজুন… (যেমন bKash, Gallery)',
                              hintStyle: TextStyle(
                                color: c.textSecondary,
                                fontSize: 13,
                              ),
                              prefixIcon: Icon(
                                Icons.search_rounded,
                                color: c.textSecondary,
                                size: 20,
                              ),
                              filled: true,
                              fillColor: c.cardColor.withValues(alpha: 0.65),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                                borderSide: BorderSide.none,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 12,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (_locked.isNotEmpty) ...[
                            Text(
                              'লক করা আছে — ${_locked.length}টি',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                                color: c.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 8),
                          ],
                        ],
                      );
                    }
                    if (index == filtered.length + 1) {
                      return Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: SlimGlassCard(
                          icon: Icons.privacy_tip_rounded,
                          title: 'PIN ফোনেই থাকে',
                          subtitle: 'SHA-256 হ্যাশ হিসেবে, কোথাও পাঠানো হয় না',
                          accent: c.mediumPriority,
                          decor: CardDecor.leaf,
                        ),
                      );
                    }
                    final i = index - 1;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: RepaintBoundary(child: _appRow(c, filtered[i], i)),
                    );
                  },
                ),
              ),
      ),
    );
  }

  /// পেজ সঙ্গে সঙ্গে খোলে, তালিকা আসার আগে হালকা কাঠামো দেখায়।
  Widget _skeleton(AppColors c) {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 28),
      itemCount: 9,
      itemBuilder: (context, i) => Container(
        height: i == 0 ? 64 : 58,
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: c.cardColor.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(11),
        ),
      ),
    );
  }

  Widget _accessCard(AppColors c) {
    if (_access) {
      return SlimGlassCard(
        icon: Icons.check_circle_rounded,
        title: 'App Lock চালু আছে',
        subtitle: 'লক করা অ্যাপ খুললেই PIN পর্দা আসবে',
        accent: c.lowPriority,
        decor: CardDecor.flower,
      );
    }
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: c.cardColor.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: c.mediumPriority.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: c.mediumPriority),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  'Accessibility অনুমতি বাকি',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            'লক কাজ করতে একবার অনুমতি দিন। Settings-এ LifeOS App Lock '
            'চালু করলেই হবে — ফিরে এলে এই পর্দা নিজে হালনাগাদ হবে, '
            'বারবার চাইবে না। শুধু কোন অ্যাপ সামনে আছে তা দেখা হয়।',
            style: TextStyle(fontSize: 12, height: 1.4, color: c.textSecondary),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: DeviceApi.openAccessibilitySettings,
              icon: const Icon(Icons.settings_rounded, size: 18),
              label: const Text('Accessibility অনুমতি দিন'),
              style: FilledButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _appRow(AppColors c, InstalledApp app, int order) {
    final isLocked = _locked.contains(app.pkg);
    final attempts = _attempts[app.pkg] ?? 0;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(11),
        onTap: () => isLocked ? _confirmRemove(c, app) : _setupLock(c, app),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(11),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: c.notebook ? c.cardColor : null,
              gradient: c.notebook
                  ? null
                  : LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Colors.white.withValues(
                          alpha: c.isLight ? 0.55 : 0.085,
                        ),
                        Colors.white.withValues(alpha: c.isLight ? 0.35 : 0.03),
                      ],
                    ),
              border: Border.all(
                color: isLocked
                    ? c.primary.withValues(alpha: 0.55)
                    : (c.notebook
                          ? (c.inkColor ?? c.textPrimary).withValues(
                              alpha: 0.35,
                            )
                          : Colors.white.withValues(
                              alpha: c.isLight ? 0.6 : 0.14,
                            )),
                width: c.notebook ? 1.2 : 1,
              ),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Stack(
              children: [
                Positioned(
                  right: 0,
                  top: -8,
                  child: IgnorePointer(
                    child: Icon(
                      order.isEven ? Icons.spa_rounded : Icons.eco_rounded,
                      size: 46,
                      color: c.primary.withValues(alpha: 0.10),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  child: Row(
                    children: [
                      _icon(c, app),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              app.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: c.textPrimary,
                              ),
                            ),
                            Text(
                              attempts > 0
                                  ? '$attemptsটি ভুল চেষ্টা হয়েছে'
                                  : isLocked
                                  ? 'PIN দিয়ে লক করা'
                                  : app.pkg,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: attempts > 0
                                    ? c.highPriority
                                    : c.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (isLocked)
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: 'কিছুক্ষণ খুলে রাখুন',
                          onPressed: () => _unlockFor(c, app),
                          icon: Icon(
                            Icons.lock_clock_rounded,
                            size: 19,
                            color: c.primary,
                          ),
                        ),
                      Icon(
                        isLocked ? Icons.lock_rounded : Icons.lock_open_rounded,
                        size: 19,
                        color: isLocked ? c.primary : c.textSecondary,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _icon(AppColors c, InstalledApp app) {
    final bytes = app.iconPng;
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: c.primary.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(9),
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: bytes != null
          ? Image.memory(
              bytes,
              width: 40,
              height: 40,
              cacheWidth: 80,
              cacheHeight: 80,
              fit: BoxFit.cover,
            )
          : Text(
              app.label.isEmpty ? '?' : app.label.substring(0, 1).toUpperCase(),
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w900,
                color: c.primary,
              ),
            ),
    );
  }

  Future<void> _setupLock(AppColors c, InstalledApp app) async {
    final pinCtrl = TextEditingController();
    var smart = 0;
    final pin = await showDialog<String>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, setD) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          title: Text('${app.label} — লক করুন'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '৪ সংখ্যার PIN দিন। প্রতিটা অ্যাপে আলাদা PIN দেওয়া যায়।',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: pinCtrl,
                keyboardType: TextInputType.number,
                maxLength: 4,
                obscureText: true,
                autofocus: true,
                style: const TextStyle(fontSize: 20, letterSpacing: 10),
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  hintText: '••••',
                  filled: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'PIN দেওয়ার পর কতক্ষণ খোলা থাকবে?',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 7),
              Wrap(
                spacing: 7,
                children: [
                  for (final (v, label) in [
                    (0, 'প্রতিবার PIN'),
                    (5, '৫ মিনিট'),
                    (15, '১৫ মিনিট'),
                    (30, '৩০ মিনিট'),
                  ])
                    ChoiceChip(
                      label: Text(label),
                      selected: smart == v,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                      onSelected: (_) => setD(() => smart = v),
                    ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(d),
              child: const Text('বাতিল'),
            ),
            FilledButton(
              onPressed: () {
                final p = pinCtrl.text.trim();
                if (p.length != 4) {
                  ScaffoldMessenger.of(d).showSnackBar(
                    const SnackBar(content: Text('৪ সংখ্যার PIN দিন')),
                  );
                  return;
                }
                Navigator.pop(d, p);
              },
              child: const Text('লক করুন'),
            ),
          ],
        ),
      ),
    );
    if (pin == null) return;
    // PIN সংখ্যা হিসেবে গেলে 0123-এর 0 হারায় — native hash-ও একইভাবে
    // সংখ্যা থেকে বানায়, তাই দুই দিক মিলে যায়।
    await DeviceApi.setLock(app.pkg, int.parse(pin), smart);
    _load(silent: true);
  }

  Future<void> _confirmRemove(AppColors c, InstalledApp app) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: const Text('লক খুলবেন?'),
        content: Text('${app.label} আর লক করা থাকবে না।'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('না'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            style: FilledButton.styleFrom(backgroundColor: c.highPriority),
            child: const Text('হ্যাঁ, খুলে দাও'),
          ),
        ],
      ),
    );
    if (yes == true) {
      await DeviceApi.removeLock(app.pkg);
      _load(silent: true);
    }
  }

  Future<void> _unlockFor(AppColors c, InstalledApp app) async {
    var minutes = 5;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, setD) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          title: Text('${app.label} কতক্ষণ খোলা থাকবে?'),
          content: Wrap(
            spacing: 7,
            children: [
              for (final m in [1, 5, 15, 60])
                ChoiceChip(
                  label: Text(m == 60 ? '১ ঘণ্টা' : '$m মিনিট'),
                  selected: minutes == m,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9),
                  ),
                  onSelected: (_) => setD(() => minutes = m),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: const Text('বাতিল'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(d, true),
              child: const Text('খুলে রাখুন'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      await DeviceApi.unlockNow(app.pkg, minutes);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${app.label} $minutes মিনিট খোলা থাকবে')),
        );
      }
    }
  }
}
