import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:lifeos/phonex/app_lock_screen.dart';
import 'package:lifeos/phonex/device_api.dart';
import 'package:lifeos/phonex/phonex_engine.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/slim_glass_card.dart';

/// PhoneX — ফোন ব্যবহারের dashboard, সীমা/Focus, সাপ্তাহিক রিপোর্ট,
/// permission ঝুঁকি, ব্যাটারি/স্টোরেজ/ডেটা। সব আসল data; অনুমতি না থাকলে
/// সৎভাবে বলা হয়, ভুয়া সংখ্যা নয়।
class PhonexScreen extends StatefulWidget {
  const PhonexScreen({super.key});

  @override
  State<PhonexScreen> createState() => _PhonexScreenState();
}

class _PhonexScreenState extends State<PhonexScreen>
    with WidgetsBindingObserver {
  int _tab = 0;
  bool _loading = true;
  String? _error;

  bool _usageAccess = false;
  bool _notifAccess = false;
  bool _accessibility = false;
  bool _serviceOn = false;

  Map<String, dynamic> _battery = {};
  Map<String, dynamic> _storage = {};
  Map<String, dynamic> _settings = {};
  List<AppUsage> _usageToday = [];
  List<AppUsage> _usageWeek = [];
  List<AppUsage> _usageLastWeek = [];
  List<InstalledApp> _apps = [];
  List<AppLimit> _limits = [];
  List<FocusRule> _focusRules = [];
  List<PxEvent> _eventsWeek = [];
  List<Map<String, dynamic>> _risks = [];
  List<Map<String, dynamic>> _largeFiles = [];
  List<Map<String, dynamic>> _dataMonth = [];
  List<Map<String, dynamic>> _intruder = [];

  // প্রতি build-এ map আবার বানানো নয় — data এলেই একবার তৈরি।
  Map<String, InstalledApp> _appByPkg = {};
  Map<String, AppLimit> _limitByPkg = {};
  bool _restLoaded = false;
  int _unlocksToday = 0;
  final Map<String, Uint8List?> _iconCache = {};

  Uint8List? _iconFor(Map<String, dynamic> m) {
    final pkg = m['pkg'] as String? ?? '';
    return _iconCache.putIfAbsent(pkg, () => decodeIconPng(m['iconPng']));
  }

  int get _todayStart {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day).millisecondsSinceEpoch;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Settings থেকে অনুমতি দিয়ে ফিরলে অবস্থা নিজে হালনাগাদ হবে —
    // বারবার permission চাওয়ার ঝামেলা নয়।
    if (state == AppLifecycleState.resumed && !_loading) _refresh(silent: true);
  }

  Future<void> _refresh({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final weekAgo = now - 7 * 86400000;
      final twoWeeksAgo = now - 14 * 86400000;
      final monthStart = () {
        final n = DateTime.now();
        return DateTime(n.year, n.month).millisecondsSinceEpoch;
      }();
      List<AppUsage> usage(dynamic v) =>
          (v as List<Map<String, dynamic>>)
              .map(AppUsage.fromMap)
              .where((u) => u.pkg != 'com.lifeos.lifeos' && u.totalTimeSec > 0)
              .toList()
            ..sort((a, b) => b.totalTimeSec.compareTo(a.totalTimeSec));

      // সব অ্যাপের icon বানানোই প্রথমবারের সবচেয়ে ভারী কাজ — পেজ
      // তার জন্য আটকে থাকবে না; নাম/icon পেছনে এসে বসে যাবে।
      final appsFuture = DeviceApi.installedApps();
      // প্রথম ধাপ: আজকের পর্দায় যা লাগে শুধু তাই — পেজ তাড়াতাড়ি খোলে।
      final results = await Future.wait<dynamic>([
        DeviceApi.usageAccessGranted(),
        DeviceApi.notifListenerEnabled(),
        DeviceApi.accessibilityEnabled(),
        DeviceApi.serviceRunning(),
        DeviceApi.batteryNow(),
        DeviceApi.phonexSettings(),
        DeviceApi.usageStats(_todayStart),
        DeviceApi.appLimits(),
        DeviceApi.focusRules(),
        DeviceApi.storageInfo(),
        DeviceApi.events(_todayStart, now),
      ]);
      if (!mounted) return;
      setState(() {
        _usageAccess = results[0] as bool;
        _notifAccess = results[1] as bool;
        _accessibility = results[2] as bool;
        _serviceOn = results[3] as bool;
        _battery = results[4] as Map<String, dynamic>;
        _settings = results[5] as Map<String, dynamic>;
        _usageToday = usage(results[6]);
        _limits = (results[7] as List<Map<String, dynamic>>)
            .map(AppLimit.fromMap)
            .toList();
        _limitByPkg = {for (final l in _limits) l.pkg: l};
        _focusRules = (results[8] as List<Map<String, dynamic>>)
            .map(FocusRule.fromMap)
            .toList();
        _storage = results[9] as Map<String, dynamic>;
        _unlocksToday = (results[10] as List<Map<String, dynamic>>)
            .where((e) => e['type'] == 'unlock')
            .length;
        _error = null;
        _loading = false;
      });
      appsFuture.then((raw) {
        if (!mounted) return;
        setState(() {
          _apps =
              raw
                  .map(InstalledApp.fromMap)
                  .where((a) => a.pkg != 'com.lifeos.lifeos')
                  .toList()
                ..sort((a, b) => a.label.compareTo(b.label));
          _appByPkg = {for (final a in _apps) a.pkg: a};
        });
      }).catchError((_) {});

      // দ্বিতীয় ধাপ পেজ খোলার পর পেছনে: রিপোর্ট/নিরাপত্তা/ডিভাইস
      // tab-এর ভারী হিসাব প্রথম frame-এর সঙ্গে লড়বে না।
      await Future<void>.delayed(const Duration(milliseconds: 400));
      if (!mounted) return;
      final rest = await Future.wait<dynamic>([
        DeviceApi.usageStats(weekAgo, now),
        DeviceApi.usageStats(twoWeeksAgo, weekAgo),
        DeviceApi.events(weekAgo, now),
        DeviceApi.permissionRisks(),
        DeviceApi.largeDownloads(),
        DeviceApi.dataUsage(monthStart, now),
        DeviceApi.intruderPhotos(),
      ]);
      if (!mounted) return;
      setState(() {
        _usageWeek = usage(rest[0]);
        _usageLastWeek = usage(rest[1]);
        _eventsWeek =
            (rest[2] as List<Map<String, dynamic>>)
                .map(PxEvent.fromMap)
                .toList()
              ..sort((a, b) => a.ts.compareTo(b.ts));
        _risks = rest[3] as List<Map<String, dynamic>>;
        _largeFiles = rest[4] as List<Map<String, dynamic>>;
        _dataMonth = rest[5] as List<Map<String, dynamic>>;
        _intruder = rest[6] as List<Map<String, dynamic>>;
        _restLoaded = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'তথ্য পড়া যায়নি। আবার চেষ্টা করুন।';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          title: const Text(
            'PhoneX',
            style: TextStyle(
              fontFamily: 'HindSiliguri',
              fontWeight: FontWeight.w800,
            ),
          ),
          actions: [
            IconButton(
              onPressed: _refresh,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: _loading
            ? _skeleton(c)
            : RefreshIndicator(
                color: c.primary,
                onRefresh: _refresh,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 28),
                  children: [
                    _chips(c),
                    const SizedBox(height: 12),
                    if (_error != null)
                      _notice(c, Icons.error_outline, _error!),
                    if (!_usageAccess) _usageNotice(c),
                    if (_tab >= 2 && !_restLoaded)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _notice(
                          c,
                          Icons.hourglass_top_rounded,
                          'হিসাব আসছে… একটু অপেক্ষা করুন।',
                        ),
                      ),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 280),
                      switchInCurve: Curves.easeOutCubic,
                      child: KeyedSubtree(
                        key: ValueKey(_tab),
                        child: switch (_tab) {
                          0 => _todayTab(c),
                          1 => _focusTab(c),
                          2 => _reportTab(c),
                          3 => _securityTab(c),
                          _ => _deviceTab(c),
                        },
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  /// পেজ সঙ্গে সঙ্গে খোলে, হিসাব আসার আগে হালকা কাঠামো।
  Widget _skeleton(AppColors c) {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 28),
      itemCount: 7,
      itemBuilder: (context, i) => Container(
        height: i == 0 ? 40 : 72,
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: c.cardColor.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(11),
        ),
      ),
    );
  }

  Widget _chips(AppColors c) {
    const items = ['আজ', 'সীমা ও Focus', 'রিপোর্ট', 'নিরাপত্তা', 'ডিভাইস'];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            ChoiceChip(
              label: Text(items[i]),
              selected: _tab == i,
              onSelected: (_) => setState(() => _tab = i),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(9),
              ),
              selectedColor: c.primary.withValues(alpha: 0.32),
              backgroundColor: c.cardColor.withValues(alpha: 0.65),
              labelStyle: TextStyle(
                fontSize: 12,
                fontWeight: _tab == i ? FontWeight.w800 : FontWeight.w600,
                color: c.textPrimary,
              ),
              visualDensity: VisualDensity.compact,
            ),
            const SizedBox(width: 7),
          ],
        ],
      ),
    );
  }

  // ─── আজ ────────────────────────────────────────────────────────────────
  Widget _todayTab(AppColors c) {
    final totalSec = _usageToday.fold<int>(0, (a, u) => a + u.totalTimeSec);
    final unlocks = _unlocksToday;
    final batteryPct = (_battery['percent'] as num?)?.toInt() ?? -1;
    final freeBytes = (_storage['freeBytes'] as num?)?.toInt() ?? -1;
    final dataToday = _dataMonth.fold<int>(
      0,
      (a, d) =>
          a +
          ((d['rxBytes'] as num?)?.toInt() ?? 0) +
          ((d['txBytes'] as num?)?.toInt() ?? 0),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PxCard(
          c: c,
          decor: CardDecor.flower,
          child: Row(
            children: [
              _Ring(
                c: c,
                fraction: (totalSec / (8 * 3600)).clamp(0, 1),
                center: fmtDur(totalSec),
                label: 'স্ক্রিন টাইম',
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  children: [
                    _kv(c, Icons.lock_open_rounded, 'আনলক', '$unlocks বার'),
                    _kv(
                      c,
                      Icons.battery_std_rounded,
                      'ব্যাটারি',
                      batteryPct >= 0 ? '$batteryPct%' : '—',
                    ),
                    _kv(
                      c,
                      Icons.storage_rounded,
                      'ফাঁকা জায়গা',
                      freeBytes >= 0 ? fmtBytes(freeBytes) : '—',
                    ),
                    _kv(
                      c,
                      Icons.data_usage_rounded,
                      'এই মাসের ডেটা',
                      !_usageAccess
                          ? 'অনুমতি লাগবে'
                          : _restLoaded
                          ? fmtBytes(dataToday)
                          : 'হিসাব হচ্ছে…',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: SlimGlassCard(
                icon: Icons.lock_rounded,
                title: 'App Lock',
                subtitle: _accessibility ? 'চালু আছে' : 'অনুমতি বাকি',
                accent: c.primary,
                decor: CardDecor.butterfly,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AppLockScreen()),
                ).then((_) => _refresh(silent: true)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SlimGlassCard(
                icon: Icons.monitor_heart_rounded,
                title: 'Monitor',
                subtitle: _serviceOn ? 'চলছে' : 'বন্ধ — চাপলে চালু',
                accent: c.lowPriority,
                decor: CardDecor.leaf,
                order: 1,
                onTap: () async {
                  if (_serviceOn) {
                    await DeviceApi.stopMonitor();
                  } else {
                    await DeviceApi.startMonitor();
                  }
                  _refresh(silent: true);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        _sectionTitle(c, 'সবচেয়ে বেশি ব্যবহার'),
        if (_usageToday.isEmpty)
          _notice(
            c,
            Icons.hourglass_empty_rounded,
            _usageAccess
                ? 'আজকের ব্যবহারের তথ্য এখনো জমেনি।'
                : 'Usage access দিলে অ্যাপপ্রতি সময় দেখা যাবে।',
          )
        else
          for (final u in _usageToday.take(10)) _usageRow(c, u),
      ],
    );
  }

  Widget _usageRow(AppColors c, AppUsage u) {
    final app = _appByPkg[u.pkg];
    final limit = _limitByPkg[u.pkg];
    final state = limitStateFor(u, limit);
    final maxSec = _usageToday.first.totalTimeSec;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _PxCard(
        c: c,
        decor: CardDecor.leaf,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          children: [
            Row(
              children: [
                _AppIcon(app: app, label: app?.label ?? medianLabel(u.pkg)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    app?.label ?? medianLabel(u.pkg),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                    ),
                  ),
                ),
                Text(
                  fmtDur(u.totalTimeSec),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: state.exceeded ? c.highPriority : c.textPrimary,
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'দৈনিক সীমা',
                  onPressed: () => _limitDialog(u),
                  icon: Icon(
                    limit == null ? Icons.timer_outlined : Icons.timer_rounded,
                    size: 19,
                    color: limit == null ? c.textSecondary : c.mediumPriority,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: limit != null
                    ? state.fraction
                    : (maxSec == 0 ? 0 : u.totalTimeSec / maxSec),
                minHeight: 5,
                backgroundColor: c.textSecondary.withValues(alpha: 0.16),
                color: state.exceeded
                    ? c.highPriority
                    : state.nearLimit
                    ? c.mediumPriority
                    : c.primary,
              ),
            ),
            if (limit != null)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Text(
                    state.exceeded
                        ? 'সীমা শেষ (${limit.minutes} মিনিট) — ${limit.action == 'lock' ? 'লক হবে' : 'সতর্কতা'}'
                        : 'সীমা ${limit.minutes} মিনিট · আর ${fmtDur(state.remainingSec)}',
                    style: TextStyle(
                      fontSize: 11,
                      color: state.exceeded ? c.highPriority : c.textSecondary,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _limitDialog(AppUsage u) async {
    final c = AppTheme.of(context);
    final current = _limitByPkg[u.pkg];
    var minutes = current?.minutes ?? 60;
    var action = current?.action ?? 'warn';
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, setD) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          title: Text(
            '${_appByPkg[u.pkg]?.label ?? medianLabel(u.pkg)} — দৈনিক সীমা',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 7,
                children: [
                  for (final m in [15, 30, 60, 120, 180])
                    ChoiceChip(
                      label: Text('$m মিনিট'),
                      selected: minutes == m,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                      onSelected: (_) => setD(() => minutes = m),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 7,
                children: [
                  ChoiceChip(
                    label: const Text('শুধু সতর্কতা'),
                    selected: action == 'warn',
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9),
                    ),
                    onSelected: (_) => setD(() => action = 'warn'),
                  ),
                  ChoiceChip(
                    label: const Text('সীমা শেষে লক'),
                    selected: action == 'lock',
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9),
                    ),
                    onSelected: (_) => setD(() => action = 'lock'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'লক কাজ করতে App Lock-এর accessibility অনুমতি লাগবে।',
                style: TextStyle(fontSize: 11, color: c.textSecondary),
              ),
            ],
          ),
          actions: [
            if (current != null)
              TextButton(
                onPressed: () async {
                  await DeviceApi.setAppLimit(u.pkg, 0, 'warn');
                  if (d.mounted) Navigator.pop(d, true);
                },
                child: const Text('সীমা তুলে দাও'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: const Text('বাতিল'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(d, true),
              child: const Text('সংরক্ষণ'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      await DeviceApi.setAppLimit(u.pkg, minutes, action);
      _refresh(silent: true);
    }
  }

  // ─── সীমা ও Focus ──────────────────────────────────────────────────────
  Widget _focusTab(AppColors c) {
    final prayerPkgs = ((_settings['prayer_focus_pkgs'] as String?) ?? '')
        .split(',')
        .where((e) => e.trim().isNotEmpty)
        .toSet();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(c, 'Focus সময়'),
        _notice(
          c,
          Icons.self_improvement_rounded,
          'নির্দিষ্ট সময়ে বেছে নেওয়া অ্যাপ খুললেই lock পর্দা আসবে। '
          'Accessibility অনুমতি লাগবে।',
        ),
        const SizedBox(height: 10),
        if (_focusRules.isEmpty)
          _notice(c, Icons.schedule_rounded, 'এখনো কোনো Focus নিয়ম নেই।')
        else
          for (final r in _focusRules)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _PxCard(
                c: c,
                decor: CardDecor.butterfly,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    _AppIcon(
                      app: _appByPkg[r.pkg],
                      label: _appByPkg[r.pkg]?.label ?? medianLabel(r.pkg),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _appByPkg[r.pkg]?.label ?? medianLabel(r.pkg),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: c.textPrimary,
                            ),
                          ),
                          Text(
                            '${fmtClockMin(r.startMin)} – ${fmtClockMin(r.endMin)}'
                            '${r.activeAt(DateTime.now()) ? ' · এখন চলছে' : ''}',
                            style: TextStyle(
                              fontSize: 11,
                              color: r.activeAt(DateTime.now())
                                  ? c.mediumPriority
                                  : c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: r.enabled,
                      onChanged: (v) async {
                        await DeviceApi.setFocusRuleEnabled(r.id, v);
                        _refresh(silent: true);
                      },
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () async {
                        await DeviceApi.removeFocusRule(r.id);
                        _refresh(silent: true);
                      },
                      icon: Icon(
                        Icons.delete_outline_rounded,
                        size: 19,
                        color: c.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        FilledButton.icon(
          onPressed: _addFocusRule,
          icon: const Icon(Icons.add_rounded),
          label: const Text('Focus নিয়ম যোগ করুন'),
          style: FilledButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        ),
        const SizedBox(height: 18),
        _sectionTitle(c, 'নামাজের সময় Focus'),
        _notice(
          c,
          Icons.mosque_rounded,
          'নামাজের auto-silent চললে নিচের অ্যাপগুলো লক থাকবে। '
          'Auto-silent চালু থাকতে হবে (নামাজ settings থেকে)।',
        ),
        const SizedBox(height: 10),
        for (final u in _usageToday.take(8))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _PxCard(
              c: c,
              decor: CardDecor.flower,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  _AppIcon(
                    app: _appByPkg[u.pkg],
                    label: _appByPkg[u.pkg]?.label ?? medianLabel(u.pkg),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _appByPkg[u.pkg]?.label ?? medianLabel(u.pkg),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                  Switch(
                    value: prayerPkgs.contains(u.pkg),
                    onChanged: (v) async {
                      final next = {...prayerPkgs};
                      if (v) {
                        next.add(u.pkg);
                      } else {
                        next.remove(u.pkg);
                      }
                      await DeviceApi.setPhonexSetting(
                        'prayer_focus_pkgs',
                        next.isEmpty ? null : next.join(','),
                      );
                      _refresh(silent: true);
                    },
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _addFocusRule() async {
    if (_apps.isEmpty) {
      // তালিকা পেছনে আসছিল — এখানে এসে অপেক্ষা করে নিই।
      final raw = await DeviceApi.installedApps();
      if (!mounted) return;
      setState(() {
        _apps =
            raw
                .map(InstalledApp.fromMap)
                .where((a) => a.pkg != 'com.lifeos.lifeos')
                .toList()
              ..sort((a, b) => a.label.compareTo(b.label));
        _appByPkg = {for (final a in _apps) a.pkg: a};
      });
      if (_apps.isEmpty) return;
    }
    final picked = await showModalBottomSheet<InstalledApp>(
      context: context,
      showDragHandle: true,
      builder: (d) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
        children: [
          const Text(
            'কোন অ্যাপ Focus-এ থাকবে?',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          for (final a in _apps.take(60))
            ListTile(
              dense: true,
              leading: _AppIcon(app: a, label: a.label),
              title: Text(a.label),
              onTap: () => Navigator.pop(d, a),
            ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    final start = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 21, minute: 0),
      helpText: 'Focus শুরু',
    );
    if (start == null || !mounted) return;
    final end = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 22, minute: 0),
      helpText: 'Focus শেষ',
    );
    if (end == null) return;
    await DeviceApi.addFocusRule(
      picked.pkg,
      start.hour * 60 + start.minute,
      end.hour * 60 + end.minute,
      127,
      null,
    );
    _refresh(silent: true);
  }

  // ─── রিপোর্ট ───────────────────────────────────────────────────────────
  Widget _reportTab(AppColors c) {
    final report = weeklyReport(
      thisWeek: _usageWeek,
      lastWeek: _usageLastWeek,
      events: _eventsWeek,
    );
    final increased = report.topIncreasedPkg;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PxCard(
          c: c,
          decor: CardDecor.bird,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'এই সপ্তাহে স্ক্রিন টাইম',
                style: TextStyle(fontSize: 12, color: c.textSecondary),
              ),
              Text(
                fmtDur(report.thisWeekSec),
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w900,
                  color: c.textPrimary,
                ),
              ),
              Text(
                report.lastWeekSec == 0
                    ? 'আগের সপ্তাহের তথ্য নেই'
                    : 'আগের সপ্তাহের চেয়ে ${report.changeSec >= 0 ? '+' : '−'}${fmtDur(report.changeSec.abs())}',
                style: TextStyle(
                  fontSize: 12,
                  color: report.changeSec > 0 ? c.highPriority : c.lowPriority,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: SlimGlassCard(
                icon: Icons.trending_up_rounded,
                title: increased == null
                    ? 'বাড়েনি'
                    : (_appByPkg[increased]?.label ?? medianLabel(increased)),
                subtitle: increased == null
                    ? 'কোনো অ্যাপে বাড়েনি'
                    : '+${fmtDur(report.topIncreaseSec)} এই সপ্তাহে',
                accent: c.highPriority,
                decor: CardDecor.flower,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SlimGlassCard(
                icon: Icons.nightlight_round,
                title: fmtDur(report.nightSec),
                subtitle: 'রাতে ব্যবহার (১০টা–৫টা)',
                accent: c.secondary,
                decor: CardDecor.butterfly,
                order: 1,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SlimGlassCard(
          icon: Icons.lock_open_rounded,
          title: '${report.unlocks} বার আনলক',
          subtitle: 'গত ৭ দিনে (Monitor চালু থাকলে হিসাব পূর্ণ হয়)',
          accent: c.primary,
          decor: CardDecor.leaf,
          order: 2,
        ),
        const SizedBox(height: 14),
        _sectionTitle(c, 'Notification ইতিহাস'),
        if (!_notifAccess)
          _notice(
            c,
            Icons.notifications_off_rounded,
            'Notification listener অনুমতি দিলে মুছে ফেলা notification-ও এখানে থাকবে।',
            actionLabel: 'অনুমতি দিন',
            onAction: DeviceApi.openNotifSettings,
          )
        else ...[
          Builder(
            builder: (_) {
              final notifs = _eventsWeek
                  .where((e) => e.type == 'notif')
                  .toList()
                  .reversed
                  .take(20)
                  .toList();
              if (notifs.isEmpty) {
                return _notice(
                  c,
                  Icons.notifications_none_rounded,
                  'গত ৭ দিনে কোনো notification জমেনি।',
                );
              }
              return Column(
                children: [
                  for (final e in notifs)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _PxCard(
                        c: c,
                        decor: CardDecor.leaf,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        child: Row(
                          children: [
                            _AppIcon(
                              app: e.pkg == null ? null : _appByPkg[e.pkg],
                              label: e.pkg == null
                                  ? '?'
                                  : (_appByPkg[e.pkg]?.label ??
                                        medianLabel(e.pkg!)),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    (e.extra == null || e.extra!.isEmpty)
                                        ? (_appByPkg[e.pkg]?.label ??
                                              'Notification')
                                        : e.extra!,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: c.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    fmtShortTime(e.ts),
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: c.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }

  // ─── নিরাপত্তা ──────────────────────────────────────────────────────────
  Widget _securityTab(AppColors c) {
    final intruderOn = _settings['intruder_photo'] == '1';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SlimGlassCard(
          icon: Icons.lock_rounded,
          title: 'App Lock',
          subtitle: _accessibility
              ? 'Accessibility চালু — লক কাজ করবে'
              : 'Accessibility অনুমতি বাকি',
          accent: c.primary,
          decor: CardDecor.flower,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const AppLockScreen()),
          ).then((_) => _refresh(silent: true)),
        ),
        const SizedBox(height: 14),
        _sectionTitle(c, 'Permission ঝুঁকি'),
        _notice(
          c,
          Icons.shield_rounded,
          'যেসব অ্যাপ ক্যামেরা/মাইক/অবস্থান/যোগাযোগের অনুমতি পেয়েছে। '
          'অকারণে থাকলে settings থেকে বন্ধ করুন।',
        ),
        const SizedBox(height: 10),
        if (_risks.isEmpty)
          _notice(
            c,
            Icons.verified_user_rounded,
            'ঝুঁকিপূর্ণ অনুমতি পাওয়া যায়নি।',
          )
        else
          for (final r in _risks.take(15))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _PxCard(
                c: c,
                decor: CardDecor.bird,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                child: Row(
                  children: [
                    _AppIcon(
                      app: InstalledApp(
                        pkg: r['pkg'] as String? ?? '',
                        label: r['label'] as String? ?? '',
                        iconPng: _iconFor(r),
                      ),
                      label: r['label'] as String? ?? '?',
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            r['label'] as String? ?? '',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: c.textPrimary,
                            ),
                          ),
                          Text(
                            ((r['permissions'] as List?) ?? []).join(' · '),
                            style: TextStyle(
                              fontSize: 11,
                              color: c.mediumPriority,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: () =>
                          DeviceApi.openAppSettings(r['pkg'] as String),
                      child: const Text('Settings'),
                    ),
                  ],
                ),
              ),
            ),
        const SizedBox(height: 14),
        _sectionTitle(c, 'ভুল PIN ছবি'),
        _PxCard(
          c: c,
          decor: CardDecor.butterfly,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.camera_front_rounded, color: c.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'ভুল PIN দিলে সামনের ক্যামেরায় ছবি',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                  Switch(
                    value: intruderOn,
                    onChanged: (v) async {
                      if (v && !await DeviceApi.requestCamera()) {
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('ক্যামেরা অনুমতি ছাড়া ছবি হবে না'),
                            ),
                          );
                        }
                        return;
                      }
                      await DeviceApi.setPhonexSetting(
                        'intruder_photo',
                        v ? '1' : null,
                      );
                      _refresh(silent: true);
                    },
                  ),
                ],
              ),
              Text(
                'Default বন্ধ। ছবি শুধু এই ফোনেই থাকে, কোথাও পাঠানো হয় না। '
                'এখন ${_intruder.length}টি ছবি আছে।',
                style: TextStyle(fontSize: 11, color: c.textSecondary),
              ),
              if (_intruder.isNotEmpty)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () async {
                      await DeviceApi.clearIntruderPhotos();
                      _refresh(silent: true);
                    },
                    child: const Text('ছবি মুছে ফেলুন'),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  // ─── ডিভাইস ────────────────────────────────────────────────────────────
  Widget _deviceTab(AppColors c) {
    final pct = (_battery['percent'] as num?)?.toInt() ?? -1;
    final charging = _battery['charging'] == true;
    final temp = (_battery['tempC'] as num?)?.toDouble() ?? 0;
    final total = (_storage['totalBytes'] as num?)?.toInt() ?? -1;
    final free = (_storage['freeBytes'] as num?)?.toInt() ?? -1;
    final used = (_storage['usedBytes'] as num?)?.toInt() ?? -1;
    final series = batterySeries(_eventsWeek);
    final charges = chargeSessions(_eventsWeek, series);
    final monthLimitMb =
        int.tryParse((_settings['data_month_limit_mb'] as String?) ?? '') ?? 0;
    final monthBytes = _dataMonth.fold<int>(
      0,
      (a, d) =>
          a +
          ((d['rxBytes'] as num?)?.toInt() ?? 0) +
          ((d['txBytes'] as num?)?.toInt() ?? 0),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PxCard(
          c: c,
          decor: CardDecor.flower,
          child: Row(
            children: [
              _Ring(
                c: c,
                fraction: pct < 0 ? 0 : pct / 100,
                center: pct < 0 ? '—' : '$pct%',
                label: charging ? 'চার্জ হচ্ছে' : 'ব্যাটারি',
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  children: [
                    _kv(
                      c,
                      Icons.thermostat_rounded,
                      'তাপমাত্রা',
                      '${temp.toStringAsFixed(1)}°C',
                    ),
                    _kv(
                      c,
                      Icons.battery_charging_full_rounded,
                      'চার্জ session (৭ দিন)',
                      '${charges.length}টি',
                    ),
                    _kv(
                      c,
                      Icons.science_rounded,
                      'ব্যাটারি ধরন',
                      (_battery['technology'] as String?)?.isNotEmpty == true
                          ? _battery['technology'] as String
                          : '—',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        _notice(
          c,
          Icons.info_outline_rounded,
          'কোন অ্যাপ ব্যাটারি বেশি খাচ্ছে Android সরাসরি দেয় না — '
          'নিচের ব্যবহারের সময় থেকে অনুমান করা যায়, সেটা অনুমানই।',
        ),
        const SizedBox(height: 14),
        _sectionTitle(c, 'স্টোরেজ'),
        _PxCard(
          c: c,
          decor: CardDecor.leaf,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                free >= 0
                    ? '${fmtBytes(free)} ফাঁকা · ${fmtBytes(used)} ব্যবহৃত · মোট ${fmtBytes(total)}'
                    : 'স্টোরেজ তথ্য পাওয়া যায়নি',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: total > 0 ? (used / total).clamp(0, 1) : 0,
                  minHeight: 6,
                  backgroundColor: c.textSecondary.withValues(alpha: 0.16),
                  color: c.primary,
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: DeviceApi.openStorageSettings,
                  child: const Text('Storage settings'),
                ),
              ),
            ],
          ),
        ),
        if (_largeFiles.isNotEmpty) ...[
          const SizedBox(height: 10),
          _sectionTitle(c, 'বড় ফাইল (Downloads, ৫০ MB+)'),
          for (final f in _largeFiles.take(10))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SlimGlassCard(
                icon: Icons.folder_zip_rounded,
                title: f['name'] as String? ?? 'ফাইল',
                subtitle: fmtBytes((f['sizeBytes'] as num?)?.toInt() ?? 0),
                accent: c.mediumPriority,
                decor: CardDecor.bird,
              ),
            ),
        ] else
          _notice(
            c,
            Icons.folder_open_rounded,
            'Downloads-এ ৫০ MB-এর বড় ফাইল পাওয়া যায়নি (অনুমতির কারণে কিছু ফাইল দেখা নাও যেতে পারে)।',
          ),
        const SizedBox(height: 14),
        _sectionTitle(c, 'ডেটা ব্যবহার (এই মাস)'),
        if (!_usageAccess)
          _notice(
            c,
            Icons.data_usage_rounded,
            'অ্যাপপ্রতি ডেটা দেখতে usage access লাগবে।',
            actionLabel: 'অনুমতি দিন',
            onAction: DeviceApi.openUsageSettings,
          )
        else ...[
          _PxCard(
            c: c,
            decor: CardDecor.butterfly,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'মোট ${fmtBytes(monthBytes)}'
                  '${monthLimitMb > 0 ? ' · সীমা $monthLimitMb MB' : ''}',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color:
                        monthLimitMb > 0 &&
                            monthBytes > monthLimitMb * 1024 * 1024
                        ? c.highPriority
                        : c.textPrimary,
                  ),
                ),
                if (monthLimitMb > 0 && monthBytes > monthLimitMb * 1024 * 1024)
                  Text(
                    'মাসের ডেটা সীমা পেরিয়েছে!',
                    style: TextStyle(fontSize: 12, color: c.highPriority),
                  ),
                Wrap(
                  spacing: 7,
                  children: [
                    for (final mb in [0, 500, 1000, 2000, 5000])
                      ChoiceChip(
                        label: Text(mb == 0 ? 'সীমা নেই' : '$mb MB'),
                        selected: monthLimitMb == mb,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(9),
                        ),
                        onSelected: (_) async {
                          await DeviceApi.setPhonexSetting(
                            'data_month_limit_mb',
                            mb == 0 ? null : '$mb',
                          );
                          _refresh(silent: true);
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          for (final d in _dataMonth.take(10))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _PxCard(
                c: c,
                decor: CardDecor.leaf,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                child: Row(
                  children: [
                    _AppIcon(
                      app: InstalledApp(
                        pkg: d['pkg'] as String? ?? '',
                        label: d['label'] as String? ?? '',
                        iconPng: _iconFor(d),
                      ),
                      label: d['label'] as String? ?? '?',
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        d['label'] as String? ?? '',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                    Text(
                      fmtBytes(
                        ((d['rxBytes'] as num?)?.toInt() ?? 0) +
                            ((d['txBytes'] as num?)?.toInt() ?? 0),
                      ),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: c.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }

  // ─── ছোট অংশ ───────────────────────────────────────────────────────────
  Widget _usageNotice(AppColors c) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: _notice(
      c,
      Icons.bar_chart_rounded,
      'স্ক্রিন টাইম ও ডেটা হিসাবের জন্য usage access দিন — একবার দিলেই হবে।',
      actionLabel: 'অনুমতি দিন',
      onAction: DeviceApi.openUsageSettings,
    ),
  );

  Widget _sectionTitle(AppColors c, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w900,
        color: c.textPrimary,
      ),
    ),
  );

  Widget _notice(
    AppColors c,
    IconData icon,
    String text, {
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return _PxCard(
      c: c,
      decor: CardDecor.leaf,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Icon(icon, size: 19, color: c.mediumPriority),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: c.textSecondary,
              ),
            ),
          ),
          if (actionLabel != null)
            TextButton(onPressed: onAction, child: Text(actionLabel)),
        ],
      ),
    );
  }

  Widget _kv(AppColors c, IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 17, color: c.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 12, color: c.textSecondary),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: c.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

/// আসল app icon; না পেলে নামের প্রথম অক্ষর।
class _AppIcon extends StatelessWidget {
  final InstalledApp? app;
  final String label;
  const _AppIcon({required this.app, required this.label});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final bytes = app?.iconPng;
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: c.primary.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(9),
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: bytes != null
          ? Image.memory(
              bytes,
              width: 36,
              height: 36,
              cacheWidth: 72,
              cacheHeight: 72,
              fit: BoxFit.cover,
            )
          : Text(
              label.isEmpty ? '?' : label.substring(0, 1).toUpperCase(),
              style: TextStyle(fontWeight: FontWeight.w900, color: c.primary),
            ),
    );
  }
}

/// চিকন custom কার্ড — glass ও খাতা pack দুটোতেই মানায়, নকশা ভেতরে clip।
class _PxCard extends StatelessWidget {
  final AppColors c;
  final Widget child;
  final CardDecor decor;
  final EdgeInsets padding;
  const _PxCard({
    required this.c,
    required this.child,
    this.decor = CardDecor.flower,
    this.padding = const EdgeInsets.all(14),
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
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
                    Colors.white.withValues(alpha: c.isLight ? 0.55 : 0.085),
                    Colors.white.withValues(alpha: c.isLight ? 0.35 : 0.03),
                  ],
                ),
          border: Border.all(
            color: c.notebook
                ? (c.inkColor ?? c.textPrimary).withValues(alpha: 0.35)
                : Colors.white.withValues(alpha: c.isLight ? 0.6 : 0.14),
            width: c.notebook ? 1.2 : 1,
          ),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Stack(
          children: [
            Positioned(
              right: 0,
              top: -10,
              child: IgnorePointer(
                child: Text(switch (decor) {
                  CardDecor.flower => '🌸',
                  CardDecor.butterfly => '🦋',
                  CardDecor.bird => '🕊️',
                  CardDecor.leaf => '🌿',
                }, style: const TextStyle(fontSize: 54)),
              ),
            ),
            Padding(padding: padding, child: child),
          ],
        ),
      ),
    );
  }
}

class _Ring extends StatelessWidget {
  final AppColors c;
  final double fraction;
  final String center;
  final String label;
  const _Ring({
    required this.c,
    required this.fraction,
    required this.center,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 104,
      height: 104,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: fraction.clamp(0, 1)),
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeOutCubic,
        builder: (_, t, _) => CustomPaint(
          painter: _RingPainter(
            fraction: t,
            color: c.primary,
            track: c.textSecondary.withValues(alpha: 0.18),
          ),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  center,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    color: c.textPrimary,
                  ),
                ),
                Text(
                  label,
                  style: TextStyle(fontSize: 10, color: c.textSecondary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double fraction;
  final Color color;
  final Color track;
  _RingPainter({
    required this.fraction,
    required this.color,
    required this.track,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 9
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect.deflate(6), 0, pi * 2, false, paint..color = track);
    canvas.drawArc(
      rect.deflate(6),
      -pi / 2,
      pi * 2 * fraction,
      false,
      paint..color = color,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.fraction != fraction || old.color != color;
}

// preview/test-এর জন্য icon bytes ধরন প্রকাশ
typedef PhonexIconBytes = Uint8List;
