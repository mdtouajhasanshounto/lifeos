import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/deen_notifications.dart';
import '../../services/deen_store.dart';
import '../../services/post_prayer_series.dart';
import '../../services/tasbih_store.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_background.dart';
import '../../widgets/dot_matrix.dart';
import 'tasbih_dashboard_screen.dart';

class _TasbihTheme {
  final String name;
  final Color bg;
  final Color accent;
  final Color surface;
  const _TasbihTheme(this.name, this.bg, this.accent, this.surface);
}

/// Pack অনুযায়ী কার্যকর রং: Glass pack-এ তাসবিহর নিজের গাঢ় theme,
/// খাতা pack-এ কাগজ/কালি — কার্ড আর লেখা সবসময় একসঙ্গে বদলায়,
/// তাই হালকা কার্ডে সাদা লেখা হারিয়ে যাওয়ার পথ নেই।
class _Pal {
  final Color bg;
  final Color surface;
  final Color text;
  final Color sub;
  final Color accent;
  final Color onAccent;
  final Color border;
  final bool notebook;
  final bool dot;
  const _Pal({
    required this.bg,
    required this.surface,
    required this.text,
    required this.sub,
    required this.accent,
    required this.onAccent,
    required this.border,
    required this.notebook,
    this.dot = false,
  });

  static _Pal resolve(AppColors c, _TasbihTheme theme) {
    if (c.dot) {
      // কালো বিন্দু pack: ঘড়ি-কাঁটা বিন্দু design (শুধু এই pack-এ)।
      return _Pal(
        bg: const Color(0xFF1B1C21),
        surface: const Color(0xFF24252B),
        text: Colors.white,
        sub: const Color(0xFFA9ABB5),
        accent: const Color(0xFFFF7A6B),
        onAccent: Colors.white,
        border: const Color(0xFF34353D),
        notebook: false,
        dot: true,
      );
    }
    if (c.notebook) {
      final ink = c.inkColor ?? c.textPrimary;
      final accent = Color.lerp(theme.accent, ink, 0.45)!;
      return _Pal(
        bg: Colors.transparent,
        surface: c.cardColor,
        text: ink,
        sub: ink.withValues(alpha: 0.62),
        accent: accent,
        onAccent: Colors.white,
        border: ink.withValues(alpha: 0.30),
        notebook: true,
      );
    }
    return _Pal(
      bg: theme.bg,
      surface: theme.surface,
      text: Colors.white,
      sub: Colors.white70,
      accent: theme.accent,
      onAccent: Colors.black,
      border: Colors.white.withValues(alpha: 0.14),
      notebook: false,
    );
  }
}

const _themes = <_TasbihTheme>[
  _TasbihTheme(
    'সবুজ নকশা',
    Color(0xFF07130C),
    Color(0xFF39D98A),
    Color(0xFF0E2417),
  ),
  _TasbihTheme(
    'গভীর নীল',
    Color(0xFF0A1F33),
    Color(0xFF29B6F6),
    Color(0xFF10293F),
  ),
  _TasbihTheme(
    'সোনালি কালো',
    Color(0xFF141210),
    Color(0xFFFFC94D),
    Color(0xFF211D18),
  ),
  _TasbihTheme(
    'মেরুন',
    Color(0xFF2A0E14),
    Color(0xFFFF7A90),
    Color(0xFF3A1620),
  ),
  _TasbihTheme(
    'বেগুনি',
    Color(0xFF1B1030),
    Color(0xFFB388FF),
    Color(0xFF281845),
  ),
  _TasbihTheme('টিল', Color(0xFF062A2A), Color(0xFF2DD4BF), Color(0xFF0B3A3A)),
  _TasbihTheme(
    'বাদামি',
    Color(0xFF241610),
    Color(0xFFE0A458),
    Color(0xFF332016),
  ),
  _TasbihTheme(
    'গোলাপি',
    Color(0xFF2E1220),
    Color(0xFFF48FB1),
    Color(0xFF3F1B2E),
  ),
];

const _fonts = <(String, String)>[
  ('TasbihRoboto', 'Roboto'),
  ('TasbihRobotoMono', 'Roboto Mono'),
  ('TasbihLato', 'Lato'),
  ('TasbihGaramond', 'EB Garamond'),
  ('TasbihSourceCode', 'Source Code Pro'),
];

/// 📿 Smart Tasbih v2 — একাধিক counter, category, ৩ layout, auto/timer,
/// theme/font, dashboard। নামাজের পরের সিরিজের জন্য [seriesWaqt] দিলে
/// সুবহানাল্লাহ ৩৩ → আলহামদুলিল্লাহ ৩৩ → আল্লাহু আকবার ৩৪ →
/// আস্তাগফিরুল্লাহ ৩৩ পরপর চলবে, ধাপ শেষ হলে নিজে থেকে পরের ধাপ,
/// সব শেষ হলে সম্পন্ন বার্তা দেখিয়ে নিজে থেকে আগের পর্দায় ফিরবে।
/// মাঝপথে বেরিয়ে গেলে অগ্রগতি সংরক্ষিত থাকে — আবার ঢুকলে
/// যেখান থেকে ছিল সেখান থেকেই শুরু (resume)।
class TasbihScreen extends StatefulWidget {
  final String? seriesWaqt;
  final String? seriesWaqtName;

  const TasbihScreen({super.key, this.seriesWaqt, this.seriesWaqtName});

  @override
  State<TasbihScreen> createState() => _TasbihScreenState();
}

class _TasbihScreenState extends State<TasbihScreen> {
  static const _channel = MethodChannel('lifeos/tasbih');

  late List<TasbihCounter> _counters;
  late TasbihCounter _current;
  int _seriesStep = 0;

  /// Series-এর প্রতি ধাপের গণনা (resume/persist-এর জন্য)।
  List<int> _seriesCounts = List<int>.filled(postPrayerSeriesSteps.length, 0);

  /// সব ধাপ শেষ — সম্পন্ন বার্তা দেখিয়ে auto back-এর অপেক্ষা।
  bool _seriesComplete = false;
  Timer? _finishTimer;
  bool _showList = false;
  String _search = '';
  String _sort = 'custom';

  Timer? _autoTimer;
  bool _autoRunning = false;
  Duration _autoInterval = const Duration(seconds: 1);
  final List<DateTime> _tempoTaps = [];

  Timer? _sessionTimer;
  final ValueNotifier<int> _sessionSeconds = ValueNotifier<int>(0);
  bool _timerRunning = false;

  /// বিন্দু design-এর "আজকের মোট / ধারা" — প্রতিটা tap-এ পুরো
  /// history না ঘেঁটে এখানে হিসাব রাখা হয়।
  int _todayTotal = 0;
  int _streak = 0;

  _TasbihTheme get _theme =>
      _themes[TasbihStore.themeIndex.clamp(0, _themes.length - 1)];

  /// Build-এ pack অনুযায়ী ঠিক হয়; সব রং এখান থেকে।
  late _Pal _pal;

  @override
  void initState() {
    super.initState();
    _counters = TasbihStore.counters();
    if (widget.seriesWaqt != null) {
      // আগের অসম্পূর্ণ অগ্রগতি থাকলে সেখান থেকে resume।
      final save = DeenStore.postPrayerSave(
        DeenStore.dayKey(DateTime.now()),
        widget.seriesWaqt!,
      );
      final resume = normalizeSeriesResume(
        step: save?.step,
        counts: save?.counts,
        done: save?.done ?? false,
      );
      _seriesStep = resume.step;
      _seriesCounts = resume.counts;
      _current = _seriesCounter(_seriesStep);
    } else {
      _current = _counters.isNotEmpty
          ? _counters.first
          : TasbihCounter(
              id: 'c-1',
              name: 'সুবহানাল্লাহ',
              arabic: 'سُبْحَانَ اللَّهِ',
            );
    }
    try {
      final now = DateTime.now();
      _todayTotal = TasbihStore.totalBetween(now, now);
      _streak = TasbihStore.streaks().current;
    } catch (_) {
      // History পড়া না গেলে গণনা তবু চলবে।
    }
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'volumeKey' && mounted) {
        if (call.arguments == 'up') {
          _tap();
        } else {
          _minus();
        }
      }
    });
    _syncVolumeKeys();
  }

  TasbihCounter _seriesCounter(int step) {
    final s = postPrayerSeriesSteps[step];
    return TasbihCounter(
      id: 'series-${widget.seriesWaqt}-$step',
      name: s.name,
      arabic: s.arabic,
      lapLimit: s.target,
      count: _seriesCounts[step].clamp(0, s.target),
      waqtTag: widget.seriesWaqtName ?? widget.seriesWaqt,
    );
  }

  /// Series অগ্রগতি DeenStore-এ সংরক্ষণ — "চালিয়ে যান" resume-এর জন্য।
  void _persistSeries({bool done = false}) {
    final waqt = widget.seriesWaqt;
    if (waqt == null) return;
    _seriesCounts[_seriesStep] = _current.count.clamp(
      0,
      postPrayerSeriesSteps[_seriesStep].target,
    );
    DeenStore.savePostPrayer(
      DeenStore.dayKey(DateTime.now()),
      waqt,
      step: _seriesStep,
      counts: List<int>.from(_seriesCounts),
      done: done,
    );
  }

  @override
  void dispose() {
    _autoTimer?.cancel();
    _sessionTimer?.cancel();
    _finishTimer?.cancel();
    _sessionSeconds.dispose();
    // মাঝপথে বেরিয়ে গেলে অগ্রগতি রেখে যাও (কিছু গণনা হয়ে থাকলে)।
    if (widget.seriesWaqt != null &&
        !_seriesComplete &&
        (_seriesStep > 0 || _current.count > 0)) {
      _persistSeries();
    }
    _channel.invokeMethod('volumeKeys', {'enabled': false});
    super.dispose();
  }

  Future<void> _syncVolumeKeys() async {
    try {
      await _channel.invokeMethod('volumeKeys', {
        'enabled': TasbihStore.volumeKeysOn,
      });
    } on PlatformException {
      // ignore
    } on MissingPluginException {
      // ignore
    }
  }

  Future<void> _tone(String kind) async {
    if (!TasbihStore.soundOn) return;
    try {
      await _channel.invokeMethod('tone', {'kind': kind});
    } on PlatformException {
      // ignore
    } on MissingPluginException {
      // ignore
    }
  }

  void _persist() {
    if (widget.seriesWaqt == null) {
      TasbihStore.saveCounter(_current);
    } else if (!_seriesComplete) {
      _persistSeries();
    }
  }

  void _tap() {
    if (_seriesComplete) return;
    final inSeries = widget.seriesWaqt != null;
    var lapDone = false;
    setState(() {
      _current.count++;
      if (_current.lapLimit > 0 && _current.count >= _current.lapLimit) {
        lapDone = true;
        // Series-এ শেষ সংখ্যাটা (৩৩/৩৪) দেখা যাক — count মুছে ফেলি না;
        // সাধারণ counter-এ আগের মতোই নতুন round শুরু।
        if (!inSeries) {
          _current.rounds++;
          _current.count = 0;
        }
      }
    });
    TasbihStore.recordCount(_current, 1);
    if (_todayTotal == 0) _streak++;
    _todayTotal++;
    if (TasbihStore.vibrateOn) {
      lapDone ? HapticFeedback.heavyImpact() : HapticFeedback.lightImpact();
    }
    _tone(lapDone ? 'lap' : 'tick');
    if (!inSeries) {
      _persist();
      return;
    }
    if (!lapDone) {
      _persistSeries();
      return;
    }
    // ধাপ পূর্ণ — count সংরক্ষণ করে পরের ধাপে / সম্পন্ন অবস্থায় যাও।
    _seriesCounts[_seriesStep] = postPrayerSeriesSteps[_seriesStep].target;
    if (_seriesStep < postPrayerSeriesSteps.length - 1) {
      _persistSeries();
      setState(() {
        _seriesStep++;
        _current = _seriesCounter(_seriesStep);
      });
      _persistSeries();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('পরের জিকির: ${_current.name}'),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(milliseconds: 1400),
        ),
      );
    } else {
      _stopAuto();
      setState(() => _seriesComplete = true);
      _persistSeries(done: true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('✓ নামাজ-পরবর্তী তাসবিহ সম্পন্ন — আলহামদুলিল্লাহ'),
          behavior: SnackBarBehavior.floating,
          duration: Duration(milliseconds: 2200),
        ),
      );
      // শেষ গণনা (৩৩) একটু দেখিয়ে নিজে থেকে আগের পর্দায় ফেরো।
      _finishTimer?.cancel();
      _finishTimer = Timer(const Duration(milliseconds: 1600), () {
        if (mounted && Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      });
    }
  }

  void _minus() {
    if (_seriesComplete) return;
    if (widget.seriesWaqt != null && _current.count <= 0) return;
    if (_current.count <= 0 && _current.rounds <= 0) return;
    setState(() {
      if (_current.count > 0) {
        _current.count--;
      } else {
        _current.rounds--;
        _current.count = _current.lapLimit - 1;
      }
    });
    TasbihStore.recordCount(_current, -1);
    if (_todayTotal > 0) {
      _todayTotal--;
      if (_todayTotal == 0 && _streak > 0) _streak--;
    }
    _persist();
    if (TasbihStore.vibrateOn) HapticFeedback.selectionClick();
  }

  void _reset() {
    if (widget.seriesWaqt != null) {
      _finishTimer?.cancel();
      setState(() {
        _seriesComplete = false;
        _seriesStep = 0;
        _seriesCounts = List<int>.filled(postPrayerSeriesSteps.length, 0);
        _current = _seriesCounter(0);
      });
      _persistSeries();
      return;
    }
    setState(() {
      _current.count = 0;
      _current.rounds = 0;
    });
    _persist();
  }

  void _select(TasbihCounter counter) {
    _stopAuto();
    setState(() {
      _current = counter;
      _showList = false;
    });
  }

  // ─── Auto counter ────────────────────────────────────────────────────
  void _tempoTap() {
    final now = DateTime.now();
    _tempoTaps.add(now);
    if (_tempoTaps.length > 3) _tempoTaps.removeAt(0);
    if (_tempoTaps.length == 3) {
      final gaps = [
        _tempoTaps[1].difference(_tempoTaps[0]),
        _tempoTaps[2].difference(_tempoTaps[1]),
      ];
      final avg = (gaps[0].inMilliseconds + gaps[1].inMilliseconds) ~/ 2;
      _autoInterval = Duration(milliseconds: avg.clamp(250, 10000));
      _tempoTaps.clear();
      _startAuto();
    }
    setState(() {});
  }

  void _startAuto() {
    _autoTimer?.cancel();
    setState(() => _autoRunning = true);
    _autoTimer = Timer.periodic(_autoInterval, (_) {
      if (mounted) _tap();
    });
  }

  void _stopAuto() {
    _autoTimer?.cancel();
    if (mounted) setState(() => _autoRunning = false);
  }

  void _toggleSessionTimer() {
    if (_timerRunning) {
      _sessionTimer?.cancel();
      setState(() => _timerRunning = false);
    } else {
      setState(() => _timerRunning = true);
      _sessionTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        _sessionSeconds.value++;
      });
    }
  }

  String _sessionLabelOf(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String _bn(Object v) {
    const digits = '০১২৩৪৫৬৭৮৯';
    return v.toString().split('').map((c) {
      final i = c.codeUnitAt(0);
      return i >= 0x30 && i <= 0x39 ? digits[i - 0x30] : c;
    }).join();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final theme = _theme;
    _pal = _Pal.resolve(c, theme);
    return AppBackground(
      child: Stack(
        children: [
          if (!_pal.notebook)
            Positioned.fill(child: ColoredBox(color: _pal.bg)),
          if (!_pal.dot)
            Positioned.fill(
              child: Opacity(
                opacity: _pal.notebook ? 0.05 : 0.16,
                child: Image.asset(
                  'assets/tasbih/bg_pattern.png',
                  fit: BoxFit.cover,
                  // পটভূমির ছবি পর্দার মাপে decode — বড় ছবির পুরো bitmap
                  // memory-তে না রেখে scroll/tap মসৃণ থাকে।
                  cacheWidth: 720,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
          SafeArea(
            child: Column(
              children: [
                _header(c, theme),
                Expanded(
                  child: _showList ? _listView(c, theme) : _countView(c, theme),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(AppColors c, _TasbihTheme theme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 12, 0),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: Icon(Icons.arrow_back_rounded, color: _pal.sub),
          ),
          Expanded(
            child: Text(
              widget.seriesWaqt != null
                  ? '${_pal.dot ? '' : '📿 '}${widget.seriesWaqtName ?? ''} নামাজের পরের তাসবিহ'
                  : '${_pal.dot ? '' : '📿 '}স্মার্ট তাসবিহ',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: _pal.text,
              ),
            ),
          ),
          IconButton(
            tooltip: 'ড্যাশবোর্ড',
            icon: Icon(Icons.bar_chart_rounded, color: _pal.accent),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const TasbihDashboardScreen()),
            ),
          ),
          IconButton(
            tooltip: _showList ? 'গণনা' : 'Counter তালিকা',
            icon: Icon(
              _showList ? Icons.touch_app_rounded : Icons.list_rounded,
              color: _pal.accent,
            ),
            onPressed: () => setState(() => _showList = !_showList),
          ),
          IconButton(
            tooltip: 'সেটিংস',
            icon: Icon(Icons.settings_rounded, color: _pal.accent),
            onPressed: () => _openSettings(c),
          ),
        ],
      ),
    );
  }

  // ─── Count view ──────────────────────────────────────────────────────
  Widget _countView(AppColors c, _TasbihTheme theme) {
    if (_pal.dot) return _dotCountView(c, theme);
    final layout = TasbihStore.layout;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              icon: Icon(
                _timerRunning
                    ? Icons.pause_circle_filled_rounded
                    : Icons.play_circle_fill_rounded,
                color: _pal.accent,
              ),
              onPressed: _toggleSessionTimer,
            ),
            ValueListenableBuilder<int>(
              valueListenable: _sessionSeconds,
              builder: (_, seconds, _) => Text(
                _sessionLabelOf(seconds),
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: _pal.text,
                ),
              ),
            ),
            IconButton(
              icon: Icon(Icons.restart_alt_rounded, color: _pal.sub),
              onPressed: () => _sessionSeconds.value = 0,
            ),
          ],
        ),
        if (TasbihStore.showName)
          Text(
            _current.name +
                (_current.waqtTag != null ? ' · ${_current.waqtTag}' : ''),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: _pal.sub,
            ),
          ),
        if (widget.seriesWaqt != null) ...[
          const SizedBox(height: 10),
          _seriesProgress(theme),
        ],
        const SizedBox(height: 6),
        Text(
          _current.arabic,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 30,
            fontWeight: FontWeight.w700,
            color: _pal.text,
            height: 1.4,
            fontFamily: DeenStore.arabicFont,
            fontFamilyFallback: const ['Amiri', 'ScheherazadeNew'],
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: _pal.surface.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'রাউন্ড: ${_bn(_current.rounds)}',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _pal.text,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  'গণনা: ${_bn(_current.count)} / ${_bn(_current.lapLimit)}',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _pal.accent,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (TasbihStore.showPercent)
                Expanded(
                  child: Text(
                    '${_bn((_current.percent * 100).round())}%',
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: _pal.sub),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        RepaintBoundary(
          child: GestureDetector(
            onTap: _tap,
            child: switch (layout) {
              'beads' => _beadsLayout(theme),
              'tally' => _tallyLayout(theme),
              _ => _classicLayout(theme),
            },
          ),
        ),
        if (_seriesComplete) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: _pal.accent.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _pal.accent.withValues(alpha: 0.55)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.check_circle_rounded, color: _pal.accent),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'তাসবিহ সম্পন্ন — আলহামদুলিল্লাহ। আগের পর্দায় ফিরছি…',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: _pal.text,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _roundButton(theme, Icons.restart_alt_rounded, _reset, 'রিসেট'),
            _roundButton(theme, Icons.remove_rounded, _minus, 'এক কমাও'),
            _roundButton(theme, Icons.add_rounded, _tap, 'গণনা', big: true),
            _roundButton(
              theme,
              _autoRunning ? Icons.pause_rounded : Icons.play_arrow_rounded,
              () => _autoRunning ? _stopAuto() : _startAuto(),
              'অটো',
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextButton(
          onPressed: _tempoTap,
          child: Text(
            _tempoTaps.isEmpty
                ? 'অটো গতি শেখাতে নিজের গতিতে ৩ বার tap করো'
                : 'আরও ${_bn(3 - _tempoTaps.length)} বার tap করো',
            style: TextStyle(color: _pal.accent),
          ),
        ),
      ],
    );
  }

  // ─── কালো বিন্দু pack: ঘড়ি-কাঁটা design ─────────────────────────────
  // শুধু _pal.dot হলে; অন্য pack-এ আগের তাসবিহ হুবহু।
  Widget _dotCountView(AppColors c, _TasbihTheme theme) {
    final limit = _current.lapLimit <= 0 ? 1 : _current.lapLimit;
    final remaining = (limit - _current.count).clamp(0, limit);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        // যিকির কার্ড: আরবি + নাম + বদলান
        Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
          decoration: BoxDecoration(
            color: _pal.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _pal.border),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 56,
                    child: DotProgress(
                      fraction: _current.percent.clamp(0, 1),
                      dots: 7,
                    ),
                  ),
                  const Spacer(),
                  if (widget.seriesWaqt == null)
                    OutlinedButton(
                      onPressed: () => setState(() => _showList = true),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _pal.text,
                        side: BorderSide(color: _pal.border),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(9),
                        ),
                      ),
                      child: const Text('বদলান'),
                    ),
                ],
              ),
              if (_current.arabic.isNotEmpty)
                Text(
                  _current.arabic,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    color: _pal.text,
                    height: 1.35,
                    fontFamily: DeenStore.arabicFont,
                    fontFamilyFallback: const ['Amiri', 'ScheherazadeNew'],
                  ),
                ),
              if (TasbihStore.showName)
                Text(
                  _current.name +
                      (_current.waqtTag != null
                          ? ' · ${_current.waqtTag}'
                          : ''),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: _pal.sub,
                  ),
                ),
            ],
          ),
        ),
        if (widget.seriesWaqt != null) ...[
          const SizedBox(height: 10),
          _seriesProgress(theme),
        ],
        const SizedBox(height: 12),
        // Chip সারি উপরে গোছানো: লক্ষ্য / রাউন্ড / বাকি
        Row(
          children: [
            Expanded(
              child: _dotInfoChip('লক্ষ্য ${_bn(limit)}', selected: true),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _dotInfoChip('${_bn(_current.rounds + 1)} নম্বর রাউন্ড'),
            ),
            const SizedBox(width: 8),
            Expanded(child: _dotInfoChip('আর ${_bn(remaining)} বাকি')),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'শুরু',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: _pal.accent,
          ),
        ),
        // ঘড়ি: বিন্দু আংটি + লাল কাঁটা, চাপ দিলে গণনা
        LayoutBuilder(
          builder: (context, cons) {
            final size = math.min(
              cons.maxWidth,
              (MediaQuery.sizeOf(context).height * 0.34).clamp(230.0, 320.0),
            );
            final digits = '${_current.count}'.length;
            final numHeight = math.min(
              digits <= 2 ? 66.0 : (digits == 3 ? 54.0 : 42.0),
              size * 0.52 / (digits * 6 - 1) * 7,
            );
            return Center(
              child: Semantics(
                button: true,
                label: 'গণনা, এখন ${_bn(_current.count)}',
                child: GestureDetector(
                  onTap: _tap,
                  child: SizedBox(
                    width: size,
                    height: size,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        TweenAnimationBuilder<double>(
                          // Round/ধাপ বদলালে নতুন key — কাঁটা পেছনে
                          // না ঘুরে শুরু থেকে আসে।
                          key: ValueKey(
                            'dot-clock-${_current.id}-${_current.rounds}'
                            '-$_seriesStep-$limit',
                          ),
                          tween: Tween<double>(
                            begin: 0,
                            end: _current.percent.clamp(0, 1),
                          ),
                          duration: const Duration(milliseconds: 320),
                          curve: Curves.easeOutCubic,
                          builder: (_, fraction, _) => CustomPaint(
                            size: Size.square(size),
                            painter: _DotClockPainter(
                              fraction: fraction,
                              dots: limit <= 120 ? limit : 100,
                              lit: Colors.white,
                              dim: const Color(0xFF45464E),
                              accent: _pal.accent,
                              hand: true,
                            ),
                          ),
                        ),
                        Align(
                          alignment: const Alignment(0, -0.34),
                          child: DotMatrixText(
                            '${_current.count}',
                            height: numHeight,
                            color: Colors.white,
                          ),
                        ),
                        Align(
                          alignment: const Alignment(0, 0.42),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'লক্ষ্য ${_bn(limit)}',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: _pal.text,
                                ),
                              ),
                              Text(
                                'আর ${_bn(remaining)} বাকি',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  color: _pal.accent,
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
            );
          },
        ),
        if (_seriesComplete) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: _pal.accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _pal.accent),
            ),
            child: Text(
              'তাসবিহ সম্পন্ন — আলহামদুলিল্লাহ। আগের পর্দায় ফিরছি…',
              textAlign: TextAlign.center,
              style: TextStyle(color: _pal.text, fontWeight: FontWeight.w800),
            ),
          ),
        ],
        const SizedBox(height: 14),
        // লক্ষ্য / আজকের মোট / ধারা
        Row(
          children: [
            Expanded(child: _dotStatCard('লক্ষ্য', limit, 'বার')),
            const SizedBox(width: 10),
            Expanded(child: _dotStatCard('আজকের মোট', _todayTotal, 'বার')),
            const SizedBox(width: 10),
            Expanded(child: _dotStatCard('ধারা', _streak, 'দিন')),
          ],
        ),
        const SizedBox(height: 18),
        // আবার শুরু | বড় চাপ বোতাম | কম্পন
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _dotSideButton(
                icon: Icons.restart_alt_rounded,
                label: 'আবার শুরু',
                onTap: _reset,
              ),
            ),
            _dotTapButton(),
            Expanded(
              child: _dotSideButton(
                icon: TasbihStore.vibrateOn
                    ? Icons.vibration_rounded
                    : Icons.phone_android_rounded,
                label: TasbihStore.vibrateOn ? 'কম্পন চালু' : 'কম্পন বন্ধ',
                active: TasbihStore.vibrateOn,
                onTap: () {
                  TasbihStore.saveSettings({'vibrate': !TasbihStore.vibrateOn});
                  setState(() {});
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        // আগের সব সুবিধা: এক কমাও / অটো / session timer
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _dotSmallButton(Icons.remove_rounded, 'এক কমাও', _minus),
            const SizedBox(width: 10),
            _dotSmallButton(
              _autoRunning ? Icons.pause_rounded : Icons.play_arrow_rounded,
              _autoRunning ? 'অটো থামাও' : 'অটো',
              () => _autoRunning ? _stopAuto() : _startAuto(),
            ),
            const SizedBox(width: 10),
            _dotSmallButton(
              _timerRunning
                  ? Icons.pause_circle_filled_rounded
                  : Icons.play_circle_fill_rounded,
              'সময়',
              _toggleSessionTimer,
            ),
            const SizedBox(width: 10),
            ValueListenableBuilder<int>(
              valueListenable: _sessionSeconds,
              builder: (_, seconds, _) => Text(
                _sessionLabelOf(seconds),
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: _pal.text,
                ),
              ),
            ),
            IconButton(
              icon: Icon(Icons.restart_alt_rounded, color: _pal.sub),
              tooltip: 'সময় রিসেট',
              onPressed: () => _sessionSeconds.value = 0,
            ),
          ],
        ),
        TextButton(
          onPressed: _tempoTap,
          child: Text(
            _tempoTaps.isEmpty
                ? 'অটো গতি শেখাতে নিজের গতিতে ৩ বার tap করো'
                : 'আরও ${_bn(3 - _tempoTaps.length)} বার tap করো',
            style: TextStyle(color: _pal.accent),
          ),
        ),
      ],
    );
  }

  Widget _dotInfoChip(String label, {bool selected = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: selected ? _pal.accent.withValues(alpha: 0.14) : _pal.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: selected ? _pal.accent : _pal.border),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: _pal.accent,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: _pal.text,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _dotStatCard(String label, int value, String unit) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 9),
      decoration: BoxDecoration(
        color: _pal.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _pal.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 44, child: DotProgress(fraction: 0.25, dots: 4)),
          const SizedBox(height: 8),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: _pal.sub),
          ),
          const SizedBox(height: 2),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Flexible(
                child: Text(
                  _bn(value),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                    color: _pal.text,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  unit,
                  style: TextStyle(fontSize: 11.5, color: _pal.sub),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _dotTapButton() {
    return Semantics(
      button: true,
      label: 'চাপ দিন, গণনা',
      child: GestureDetector(
        onTap: _tap,
        child: SizedBox(
          width: 128,
          height: 128,
          child: Stack(
            alignment: Alignment.center,
            children: [
              TweenAnimationBuilder<double>(
                key: ValueKey(
                  'dot-tap-${_current.id}-${_current.rounds}-$_seriesStep',
                ),
                tween: Tween<double>(
                  begin: 0,
                  end: _current.percent.clamp(0, 1),
                ),
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutCubic,
                builder: (_, fraction, _) => CustomPaint(
                  size: const Size.square(128),
                  painter: _DotClockPainter(
                    fraction: fraction,
                    dots: 60,
                    lit: Colors.white,
                    dim: const Color(0xFF45464E),
                    accent: _pal.accent,
                    hand: false,
                  ),
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DotMatrixText('+', height: 24, color: Colors.white),
                  const SizedBox(height: 6),
                  Text(
                    'চাপ দিন',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: _pal.text,
                    ),
                  ),
                  Text(
                    'বৃত্তেও চাপ দেওয়া যাবে',
                    style: TextStyle(fontSize: 10, color: _pal.sub),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dotSideButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool active = false,
  }) {
    return Column(
      children: [
        const SizedBox(height: 26),
        Semantics(
          button: true,
          label: label,
          child: GestureDetector(
            onTap: onTap,
            child: Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _pal.surface,
                border: Border.all(
                  color: active ? _pal.accent : _pal.border,
                  width: active ? 1.6 : 1,
                ),
              ),
              child: Icon(
                icon,
                size: 30,
                color: active ? _pal.accent : _pal.text,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12.5, color: _pal.sub),
        ),
      ],
    );
  }

  Widget _dotSmallButton(IconData icon, String label, VoidCallback onTap) {
    return OutlinedButton.icon(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: _pal.text,
        side: BorderSide(color: _pal.border),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      ),
      icon: Icon(icon, size: 17),
      label: Text(label, style: const TextStyle(fontSize: 12.5)),
    );
  }

  Widget _dotTargetChip(int target) {
    return _dotChipShell(
      label: _bn(target),
      selected: _current.lapLimit == target,
      onTap: () {
        setState(() => _current.lapLimit = target);
        _persist();
        setState(() => _counters = TasbihStore.counters());
      },
    );
  }

  Widget _dotChipShell({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
        decoration: BoxDecoration(
          color: selected ? _pal.accent.withValues(alpha: 0.14) : _pal.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: selected ? _pal.accent : _pal.border),
        ),
        child: Column(
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: selected ? _pal.accent : Colors.transparent,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: selected ? _pal.text : _pal.sub,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dotCounterTile(TasbihCounter counter) {
    final active = counter.id == _current.id;
    final limit = counter.lapLimit <= 0 ? 1 : counter.lapLimit;
    final done =
        counter.count >= limit || (counter.rounds > 0 && counter.count == 0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        decoration: BoxDecoration(
          color: active ? _pal.accent.withValues(alpha: 0.10) : _pal.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: active ? _pal.accent : _pal.border),
        ),
        child: Row(
          children: [
            // ছোট বিন্দু আংটিতে অগ্রগতি, মাঝে সংখ্যা / টিক
            SizedBox(
              width: 58,
              height: 58,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CustomPaint(
                    size: const Size.square(58),
                    painter: _DotClockPainter(
                      fraction: done ? 1 : (counter.count / limit).clamp(0, 1),
                      dots: 36,
                      lit: Colors.white,
                      dim: const Color(0xFF45464E),
                      accent: _pal.accent,
                      hand: false,
                    ),
                  ),
                  if (done)
                    Icon(Icons.check_rounded, size: 24, color: _pal.accent)
                  else
                    Text(
                      _bn(counter.count),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: _pal.text,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: InkWell(
                onTap: () => _select(counter),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            counter.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: _pal.text,
                            ),
                          ),
                        ),
                        Text(
                          '${_bn(counter.count)}/${_bn(limit)}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: active ? _pal.accent : _pal.sub,
                          ),
                        ),
                        if (active) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: _pal.accent,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Text(
                              'চলছে',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: DotProgress(
                            fraction: done
                                ? 1
                                : (counter.count / limit).clamp(0, 1),
                            dots: 22,
                          ),
                        ),
                        if (counter.arabic.isNotEmpty) ...[
                          const SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              counter.arabic,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                color: _pal.sub,
                                fontFamily: DeenStore.arabicFont,
                                fontFamilyFallback: const [
                                  'Amiri',
                                  'ScheherazadeNew',
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    Text(
                      'রাউন্ড ${_bn(counter.rounds)}',
                      style: TextStyle(fontSize: 11, color: _pal.sub),
                    ),
                  ],
                ),
              ),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: Icon(Icons.edit_rounded, size: 17, color: _pal.sub),
                  tooltip: 'সম্পাদনা',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _editCounter(counter),
                ),
                IconButton(
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 17,
                    color: _pal.sub,
                  ),
                  tooltip: 'মুছুন',
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    TasbihStore.deleteCounter(counter.id);
                    setState(() => _counters = TasbihStore.counters());
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Series-এর ৪ ধাপের অগ্রগতি — কোন ধাপ চলছে/শেষ, লক্ষ্যসহ।
  Widget _seriesProgress(_TasbihTheme theme) {
    return Row(
      children: [
        for (var i = 0; i < postPrayerSeriesSteps.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              decoration: BoxDecoration(
                color: i == _seriesStep && !_seriesComplete
                    ? _pal.accent.withValues(alpha: 0.22)
                    : _pal.surface.withValues(alpha: 0.75),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: i == _seriesStep && !_seriesComplete
                      ? _pal.accent
                      : _pal.border,
                  width: i == _seriesStep && !_seriesComplete ? 1.6 : 1,
                ),
              ),
              child: Column(
                children: [
                  Icon(
                    _seriesComplete ||
                            _seriesCounts[i] >= postPrayerSeriesSteps[i].target
                        ? Icons.check_circle_rounded
                        : Icons.circle_outlined,
                    size: 16,
                    color: _pal.accent,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    postPrayerSeriesSteps[i].name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: _pal.text,
                    ),
                  ),
                  Text(
                    _bn(postPrayerSeriesSteps[i].target),
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: _pal.accent,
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

  Widget _roundButton(
    _TasbihTheme theme,
    IconData icon,
    VoidCallback onTap,
    String tooltip, {
    bool big = false,
  }) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      iconSize: big ? 34 : 24,
      style: IconButton.styleFrom(
        backgroundColor: big ? _pal.accent : _pal.surface,
        foregroundColor: big ? _pal.onAccent : _pal.text,
        padding: EdgeInsets.all(big ? 18 : 14),
      ),
      icon: Icon(icon),
    );
  }

  Widget _classicLayout(_TasbihTheme theme) {
    return Center(
      child: SizedBox(
        width: 280,
        height: 280,
        child: CustomPaint(
          painter: _RingPainter(
            progress: _current.percent.clamp(0, 1),
            color: _pal.accent,
            track: _pal.border,
          ),
          child: Center(
            child: Text(
              _bn(_current.count),
              style: TextStyle(
                fontSize: 96,
                fontWeight: FontWeight.w800,
                color: _pal.accent,
                fontFamily: TasbihStore.fontFamily,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _beadsLayout(_TasbihTheme theme) {
    final total = _current.lapLimit.clamp(1, 100);
    return SizedBox(
      height: 300,
      child: CustomPaint(
        painter: _BeadsPainter(
          total: total,
          done: _current.count.clamp(0, total),
          color: _pal.accent,
          empty: _pal.sub,
        ),
        child: Center(
          child: Text(
            _bn(_current.count),
            style: TextStyle(
              fontSize: 72,
              fontWeight: FontWeight.w800,
              color: _pal.text,
              fontFamily: TasbihStore.fontFamily,
            ),
          ),
        ),
      ),
    );
  }

  Widget _tallyLayout(_TasbihTheme theme) {
    return Center(
      child: Container(
        width: 300,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: _pal.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _pal.accent, width: 2),
        ),
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: const Color(0xFFE8EDE6),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    _bn(_current.count),
                    style: TextStyle(
                      fontSize: 56,
                      fontWeight: FontWeight.w800,
                      color: Colors.black87,
                      fontFamily: TasbihStore.fontFamily,
                    ),
                  ),
                  const Divider(color: Colors.black38),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Lap: ${_bn(_current.rounds)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: Colors.black87,
                        ),
                      ),
                      Text(
                        '${_bn(_current.count)}/${_bn(_current.lapLimit)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: Colors.black87,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Container(
              width: 130,
              height: 130,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [_pal.accent, _pal.accent.withValues(alpha: 0.55)],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── List view ───────────────────────────────────────────────────────
  Widget _listView(AppColors c, _TasbihTheme theme) {
    var list = _counters
        .where(
          (counter) =>
              _search.isEmpty ||
              counter.name.toLowerCase().contains(_search.toLowerCase()),
        )
        .toList();
    switch (_sort) {
      case 'name':
        list.sort((a, b) => a.name.compareTo(b.name));
      case 'count':
        list.sort((a, b) => b.total.compareTo(a.total));
      case 'created':
        list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      case 'updated':
        list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    }
    final categories = TasbihStore.categories();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        TextField(
          style: TextStyle(color: _pal.text),
          decoration: InputDecoration(
            hintText: 'Counter খুঁজো',
            hintStyle: TextStyle(color: _pal.sub),
            prefixIcon: Icon(Icons.search_rounded, color: _pal.sub),
            filled: true,
            fillColor: _pal.surface.withValues(alpha: 0.85),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
          ),
          onChanged: (v) => setState(() => _search = v),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          children: [
            for (final (value, label) in const [
              ('custom', 'নিজের সাজানো'),
              ('name', 'নাম'),
              ('count', 'গণনা'),
              ('created', 'সর্বশেষ তৈরি'),
              ('updated', 'সর্বশেষ হালনাগাদ'),
            ])
              ChoiceChip(
                label: Text(label),
                selected: _sort == value,
                onSelected: (_) => setState(() => _sort = value),
              ),
          ],
        ),
        if (_pal.dot && widget.seriesWaqt == null) ...[
          const SizedBox(height: 14),
          Text(
            'লক্ষ্য বাছাই',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: _pal.text,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final target in const [33, 100, 500, 1000]) ...[
                Expanded(child: _dotTargetChip(target)),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: _dotChipShell(
                  label: 'নিজের',
                  selected: !const [
                    33,
                    100,
                    500,
                    1000,
                  ].contains(_current.lapLimit),
                  onTap: () => _editCounter(_current),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        for (final category in categories) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  category.name,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                    color: _pal.accent,
                  ),
                ),
              ),
              IconButton(
                icon: Icon(Icons.edit_rounded, size: 17, color: _pal.sub),
                onPressed: () => _editCategory(category),
              ),
              IconButton(
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: 17,
                  color: _pal.sub,
                ),
                onPressed: () => _deleteCategory(category),
              ),
            ],
          ),
          for (final counter in list.where((x) => x.categoryId == category.id))
            _counterTile(c, theme, counter),
        ],
        const SizedBox(height: 6),
        Text(
          'বিভাগ ছাড়া',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.1,
            color: _pal.accent,
          ),
        ),
        for (final counter in list.where((x) => x.categoryId == null))
          _counterTile(c, theme, counter),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: _pal.accent,
                  foregroundColor: _pal.onAccent,
                ),
                onPressed: () => _editCounter(null),
                icon: const Icon(Icons.add_rounded),
                label: Text(_pal.dot ? 'নিজের যিকির যোগ করুন' : 'নতুন counter'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: _pal.text,
                  side: BorderSide(color: _pal.border),
                ),
                onPressed: () => _editCategory(null),
                icon: const Icon(Icons.folder_rounded),
                label: const Text('নতুন বিভাগ'),
              ),
            ),
          ],
        ),
        TextButton(
          onPressed: _resetAll,
          child: const Text(
            'সব counter রিসেট',
            style: TextStyle(color: Colors.redAccent),
          ),
        ),
      ],
    );
  }

  Widget _counterTile(AppColors c, _TasbihTheme theme, TasbihCounter counter) {
    if (_pal.dot) return _dotCounterTile(counter);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: _pal.surface.withValues(alpha: _pal.notebook ? 1 : 0.88),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: _pal.border),
          ),
          child: Stack(
            children: [
              Positioned(
                right: 36,
                top: -12,
                child: Icon(
                  Icons.local_florist_rounded,
                  size: 44,
                  color: _pal.accent.withValues(alpha: 0.10),
                ),
              ),
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _pal.accent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(
                      Icons.fingerprint_rounded,
                      size: 18,
                      color: _pal.accent,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: InkWell(
                      onTap: () => _select(counter),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            counter.name,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: _pal.text,
                            ),
                          ),
                          Text(
                            '${_bn(counter.count)}/${_bn(counter.lapLimit)} · রাউন্ড ${_bn(counter.rounds)}',
                            style: TextStyle(fontSize: 11.5, color: _pal.sub),
                          ),
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.edit_rounded, size: 18, color: _pal.sub),
                    onPressed: () => _editCounter(counter),
                  ),
                  IconButton(
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      size: 18,
                      color: _pal.sub,
                    ),
                    onPressed: () {
                      TasbihStore.deleteCounter(counter.id);
                      setState(() => _counters = TasbihStore.counters());
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _editCounter(TasbihCounter? existing) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final arabicCtrl = TextEditingController(text: existing?.arabic ?? '');
    final limitCtrl = TextEditingController(
      text: (existing?.lapLimit ?? 33).toString(),
    );
    String? categoryId = existing?.categoryId;
    final categories = TasbihStore.categories();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: Text(existing == null ? 'নতুন counter' : 'Counter সম্পাদনা'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'নাম'),
              ),
              TextField(
                controller: arabicCtrl,
                decoration: const InputDecoration(labelText: 'আরবি লেখা'),
              ),
              TextField(
                controller: limitCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Lap সীমা'),
              ),
              DropdownButtonFormField<String?>(
                initialValue: categoryId,
                decoration: const InputDecoration(labelText: 'বিভাগ'),
                items: [
                  const DropdownMenuItem(
                    value: null,
                    child: Text('বিভাগ ছাড়া'),
                  ),
                  for (final category in categories)
                    DropdownMenuItem(
                      value: category.id,
                      child: Text(category.name),
                    ),
                ],
                onChanged: (v) => setLocal(() => categoryId = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('বাতিল'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('সংরক্ষণ'),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;
    final name = nameCtrl.text.trim();
    final limit = int.tryParse(limitCtrl.text.trim()) ?? 33;
    if (name.isEmpty || limit < 1) return;
    final counter =
        existing ??
        TasbihCounter(
          id: 'c-${DateTime.now().microsecondsSinceEpoch}',
          name: name,
        );
    counter
      ..name = name
      ..arabic = arabicCtrl.text.trim()
      ..lapLimit = limit
      ..categoryId = categoryId;
    TasbihStore.saveCounter(counter);
    setState(() => _counters = TasbihStore.counters());
  }

  Future<void> _editCategory(TasbihCategory? existing) async {
    final ctrl = TextEditingController(text: existing?.name ?? '');
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(existing == null ? 'নতুন বিভাগ' : 'বিভাগের নাম'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(labelText: 'বিভাগের নাম'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('বাতিল'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('সংরক্ষণ'),
          ),
        ],
      ),
    );
    if (saved != true || ctrl.text.trim().isEmpty) return;
    final categories = TasbihStore.categories();
    if (existing == null) {
      categories.add(
        TasbihCategory(
          id: 'cat-${DateTime.now().microsecondsSinceEpoch}',
          name: ctrl.text.trim(),
        ),
      );
    } else {
      existing.name = ctrl.text.trim();
    }
    TasbihStore.saveCategories(categories);
    setState(() {});
  }

  void _deleteCategory(TasbihCategory category) {
    final categories = TasbihStore.categories()
        .where((c) => c.id != category.id)
        .toList();
    TasbihStore.saveCategories(categories);
    final counters = TasbihStore.counters();
    for (final counter in counters) {
      if (counter.categoryId == category.id) counter.categoryId = null;
    }
    TasbihStore.saveCounters(counters);
    setState(() => _counters = TasbihStore.counters());
  }

  Future<void> _resetAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('সব counter রিসেট করবে?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('বাতিল'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('রিসেট'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final counters = TasbihStore.counters();
    for (final counter in counters) {
      counter.count = 0;
      counter.rounds = 0;
    }
    TasbihStore.saveCounters(counters);
    setState(() => _counters = TasbihStore.counters());
  }

  // ─── Settings ────────────────────────────────────────────────────────
  void _openSettings(AppColors c) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => StatefulBuilder(
        builder: (context, setLocal) {
          void save(Map<String, dynamic> values) {
            TasbihStore.saveSettings(values);
            setLocal(() {});
            setState(() {});
            _syncVolumeKeys();
          }

          return SafeArea(
            child: Container(
              margin: const EdgeInsets.all(12),
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
              decoration: BoxDecoration(
                color: c.surfaceColor,
                borderRadius: BorderRadius.circular(12),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'তাসবিহ সেটিংস',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    _settingsLabel(c, 'Layout'),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final (value, label) in const [
                          ('classic', 'ক্লাসিক'),
                          ('beads', 'পুঁতি'),
                          ('tally', 'হাতের counter'),
                        ])
                          ChoiceChip(
                            label: Text(label),
                            selected: TasbihStore.layout == value,
                            onSelected: (_) => save({'layout': value}),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    _settingsLabel(c, 'Theme (সব খোলা)'),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (var i = 0; i < _themes.length; i++)
                          InkWell(
                            onTap: () => save({'theme': i}),
                            child: Container(
                              width: 74,
                              height: 74,
                              decoration: BoxDecoration(
                                color: _themes[i].bg,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: TasbihStore.themeIndex == i
                                      ? _themes[i].accent
                                      : Colors.white24,
                                  width: TasbihStore.themeIndex == i ? 3 : 1,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                '৩০',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: _themes[i].accent,
                                  fontFamily: TasbihStore.fontFamily,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    _settingsLabel(c, 'সংখ্যার font'),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final (value, label) in _fonts)
                          ChoiceChip(
                            label: Text(
                              '$label 123',
                              style: TextStyle(fontFamily: value),
                            ),
                            selected: TasbihStore.fontFamily == value,
                            onSelected: (_) => save({'font': value}),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      title: const Text('গণনার শব্দ'),
                      value: TasbihStore.soundOn,
                      onChanged: (v) => save({'sound': v}),
                    ),
                    SwitchListTile(
                      title: const Text('কম্পন'),
                      value: TasbihStore.vibrateOn,
                      onChanged: (v) => save({'vibrate': v}),
                    ),
                    SwitchListTile(
                      title: const Text('Volume বোতামে গণনা'),
                      subtitle: const Text('উপরে +১, নিচে −১'),
                      value: TasbihStore.volumeKeysOn,
                      onChanged: (v) => save({'volumeKeys': v}),
                    ),
                    SwitchListTile(
                      title: const Text('শতাংশ দেখাও'),
                      value: TasbihStore.showPercent,
                      onChanged: (v) => save({'showPercent': v}),
                    ),
                    ListTile(
                      title: const Text('প্রতিদিনের reminder'),
                      subtitle: Text(TasbihStore.reminderTime ?? 'বন্ধ'),
                      trailing: const Icon(Icons.alarm_rounded),
                      onTap: () async {
                        final picked = await showTimePicker(
                          context: context,
                          initialTime: TimeOfDay.now(),
                        );
                        if (picked == null) return;
                        final label =
                            '${picked.hour.toString().padLeft(2, '0')}:'
                            '${picked.minute.toString().padLeft(2, '0')}';
                        save({'reminder': label});
                        await DeenNotifications.scheduleTasbihReminder(
                          picked.hour,
                          picked.minute,
                        );
                      },
                    ),
                    if (TasbihStore.reminderTime != null)
                      TextButton(
                        onPressed: () async {
                          save({'reminder': null});
                          await DeenNotifications.scheduleTasbihReminder(
                            null,
                            null,
                          );
                        },
                        child: const Text('Reminder বন্ধ করো'),
                      ),
                    SwitchListTile(
                      title: const Text('নাম দেখাও'),
                      value: TasbihStore.showName,
                      onChanged: (v) => save({'showName': v}),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _settingsLabel(AppColors c, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w800,
        color: c.textSecondary,
      ),
    ),
  );
}

class _RingPainter extends CustomPainter {
  final double progress;
  final Color color;
  final Color track;
  const _RingPainter({
    required this.progress,
    required this.color,
    required this.track,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(12, 12, size.width - 24, size.height - 24);
    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round
      ..color = track;
    final valuePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(rect, 0, math.pi * 2, false, trackPaint);
    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2 * progress,
      false,
      valuePaint,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress || old.color != color;
}

class _BeadsPainter extends CustomPainter {
  final int total;
  final int done;
  final Color color;
  final Color empty;
  const _BeadsPainter({
    required this.total,
    required this.done,
    required this.color,
    required this.empty,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 34;
    final stringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = empty.withValues(alpha: 0.5);
    canvas.drawCircle(center, radius, stringPaint);
    for (var i = 0; i < total; i++) {
      final angle = -math.pi / 2 + (i / total) * math.pi * 2;
      final pos = Offset(
        center.dx + radius * math.cos(angle),
        center.dy + radius * math.sin(angle),
      );
      final beadRadius = total > 50 ? 9.0 : 15.0;
      final paint = Paint()
        ..shader = RadialGradient(
          colors: i < done
              ? [Color.lerp(color, Colors.white, 0.55)!, color]
              : [empty.withValues(alpha: 0.35), empty.withValues(alpha: 0.15)],
        ).createShader(Rect.fromCircle(center: pos, radius: beadRadius));
      canvas.drawCircle(pos, beadRadius, paint);
    }
  }

  @override
  bool shouldRepaint(_BeadsPainter old) =>
      old.done != done ||
      old.total != total ||
      old.color != color ||
      old.empty != empty;
}

/// কালো বিন্দু তাসবিহর ঘড়ি: ১২টার জায়গা থেকে ঘড়ির দিকে বিন্দু
/// জ্বলে, প্রতি দশ ভাগে বড় বিন্দু ও ভেতরের দাগ (ঘণ্টার দাগ),
/// মাঝ থেকে লাল বিন্দু-কাঁটা সর্বশেষ জ্বলা বিন্দুর দিকে।
class _DotClockPainter extends CustomPainter {
  final double fraction;
  final int dots;
  final Color lit;
  final Color dim;
  final Color accent;
  final bool hand;

  const _DotClockPainter({
    required this.fraction,
    required this.dots,
    required this.lit,
    required this.dim,
    required this.accent,
    required this.hand,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (dots <= 0 || size.isEmpty) return;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 10;
    final f = fraction.clamp(0.0, 1.0);
    final litCount = (f * dots).round();
    // বিন্দুর মাপ: আংটির পরিধি অনুযায়ী, যাতে ৩৩-এ বড়, ১০০-এ ছোট।
    final pitch = 2 * math.pi * radius / dots;
    final dotR = (pitch * 0.30).clamp(1.4, 4.4);
    final paint = Paint()..style = PaintingStyle.fill;
    final tickPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(1.6, dotR * 0.55);

    Offset at(double frac, double r) {
      final angle = -math.pi / 2 + frac * math.pi * 2;
      return Offset(
        center.dx + r * math.cos(angle),
        center.dy + r * math.sin(angle),
      );
    }

    // ঘণ্টার দাগ: আংটিকে দশ ভাগ করে প্রতি ভাগের শুরুর বিন্দু বড়।
    final majors = dots >= 20
        ? {for (var k = 0; k < 10; k++) (k * dots / 10).round() % dots}
        : const <int>{};
    for (var i = 0; i < dots; i++) {
      final frac = i / dots;
      final major = majors.contains(i);
      final isLit = i < litCount;
      final isLast = hand && litCount > 0 && i == litCount - 1;
      final pos = at(frac, radius);
      if (major) {
        tickPaint.color = isLit ? lit : dim;
        canvas.drawLine(at(frac, radius - dotR * 3.2), pos, tickPaint);
      }
      if (isLast) {
        paint.color = accent.withValues(alpha: 0.28);
        canvas.drawCircle(pos, dotR * 2.6, paint);
      }
      paint.color = isLast ? accent : (isLit ? lit : dim);
      canvas.drawCircle(pos, major ? dotR * 1.45 : dotR, paint);
      if (isLast) {
        paint.color = Colors.white;
        canvas.drawCircle(pos, dotR * 0.45, paint);
      }
    }

    if (!hand) return;
    // লাল বিন্দু-কাঁটা: কেন্দ্র থেকে সর্বশেষ বিন্দুর দিকে।
    final tipFrac = litCount == 0 ? 0.0 : (litCount - 1) / dots;
    // Animation-এর মাঝে কাঁটা fraction ধরে মসৃণ ঘোরে।
    final handFrac = f <= 0 ? 0.0 : math.min(f, tipFrac + 1 / dots);
    final start = at(handFrac, radius * 0.16);
    final end = at(handFrac, radius - dotR * 3.4);
    final steps = math.max(6, (radius / 7).round());
    paint.color = accent;
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      canvas.drawCircle(
        Offset.lerp(start, end, t)!,
        dotR * (0.85 - 0.35 * t),
        paint,
      );
    }
    canvas.drawCircle(center, dotR * 1.15, paint);
    paint.color = Colors.white;
    canvas.drawCircle(center, dotR * 0.42, paint);
  }

  @override
  bool shouldRepaint(_DotClockPainter old) =>
      old.fraction != fraction ||
      old.dots != dots ||
      old.lit != lit ||
      old.dim != dim ||
      old.accent != accent ||
      old.hand != hand;
}
