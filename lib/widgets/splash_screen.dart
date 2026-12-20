import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/theme/theme_pack.dart';
import 'package:lifeos/widgets/dot_matrix.dart';

/// অ্যাপ খুললে লোগো/splash পর্দা — Settings → Theme ও Design থেকে
/// style বদলানো যায় (গাঢ় / Glass হালকা / হাতে লেখা খাতা /
/// Theme অনুযায়ী)। ~১.৪ সেকেন্ড থাকে, tap করলে সঙ্গে সঙ্গে সরে যায়।
///
/// ভেতরের অ্যাপ splash-এর নিচেই তৈরি হতে থাকে, তাই অ্যাপ খোলা
/// ধীর হয় না — splash শুধু দেখানোর স্তর।
class SplashGate extends StatefulWidget {
  final Widget child;
  const SplashGate({super.key, required this.child});

  /// Splash কতক্ষণ দেখাবে।
  static const duration = Duration(milliseconds: 1900);

  /// main()-এ loading-এর সময়ই boot splash দেখানো হয়ে থাকলে
  /// ভেতরে আবার দেখাবে না।
  static bool bootShown = false;

  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  Timer? _timer;
  bool _gone = SplashGate.bootShown;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(vsync: this, duration: SplashGate.duration)
      ..forward();
    _timer = Timer(SplashGate.duration, _dismiss);
  }

  void _dismiss() {
    if (!mounted || _gone) return;
    setState(() => _gone = true);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        if (!_gone)
          Positioned.fill(
            child: GestureDetector(
              onTap: _dismiss,
              child: AnimatedBuilder(
                animation: _anim,
                builder: (context, _) {
                  final box = Hive.box('settings');
                  final design = DesignSettings.read(box);
                  final style = SplashSettings.resolve(
                    SplashSettings.read(box),
                    design.pack,
                  );
                  // শেষ ২৫০ms-এ fade হয়ে সরে যায়।
                  final fade = _anim.value > 0.82
                      ? 1 - ((_anim.value - 0.82) / 0.18)
                      : 1.0;
                  return Opacity(
                    opacity: fade.clamp(0.0, 1.0),
                    child: SplashView(
                      style: style,
                      design: design,
                      progress: _anim.value,
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
}

/// অ্যাপ খোলার সঙ্গে সঙ্গে (data load হওয়ার আগেই) দেখানো splash —
/// logo animation চলতে চলতেই ভেতরে data তৈরি হয়, তারপর অ্যাপ।
class BootSplashApp extends StatefulWidget {
  const BootSplashApp({super.key});

  @override
  State<BootSplashApp> createState() => _BootSplashAppState();
}

class _BootSplashAppState extends State<BootSplashApp>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(vsync: this, duration: SplashGate.duration)
      ..forward();
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final box = Hive.box('settings');
    final design = DesignSettings.read(box);
    final style = SplashSettings.resolve(SplashSettings.read(box), design.pack);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: AnimatedBuilder(
        animation: _anim,
        builder: (context, _) => SplashView(
          style: style,
          design: design,
          progress: _anim.value,
        ),
      ),
    );
  }
}

/// Splash-এর একটা style-এর চেহারা। [progress] 0–1: logo হালকা
/// scale/fade হয়ে আসে, নিচে চিকন loading bar ভরে।
class SplashView extends StatelessWidget {
  /// কার্যকর style (dark / glass / notebook — theme resolve করা)।
  final SplashStyle style;
  final DesignSettings design;
  final double progress;

  const SplashView({
    super.key,
    required this.style,
    this.design = const DesignSettings(),
    this.progress = 1,
  });

  static const logoAsset = 'assets/icon/lifeos_logo.png';
  static const tagline = 'তোমার জীবন, এক জায়গায়';

  @override
  Widget build(BuildContext context) {
    return switch (style) {
      SplashStyle.glass => _glass(),
      SplashStyle.notebook => _notebook(),
      SplashStyle.dot => _dot(),
      _ => _dark(),
    };
  }

  Widget _logo(double size) {
    final t = Curves.easeOutBack.transform(
      (progress / 0.55).clamp(0.0, 1.0),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Opacity(
          opacity: (0.15 + 0.85 * t).clamp(0.0, 1.0),
          child: Transform.scale(
            scale: 0.82 + 0.18 * t,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(size * 0.22),
              child: Image.asset(
                logoAsset,
                width: size,
                height: size,
                fit: BoxFit.cover,
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        // Logo-র হৃদস্পন্দন রেখা বাঁ থেকে ডানে আঁকা হয়।
        SizedBox(
          width: size * 1.15,
          height: 26,
          child: CustomPaint(
            painter: _HeartbeatPainter(
              progress: ((progress - 0.25) / 0.65).clamp(0.0, 1.0),
              color: style == SplashStyle.dot
                  ? const Color(0xFFFF7A6B)
                  : const Color(0xFF2DD4BF),
            ),
          ),
        ),
      ],
    );
  }

  Widget _bar(Color track, Color fill) {
    return Container(
      width: 120,
      height: 4,
      decoration: BoxDecoration(
        color: track,
        borderRadius: BorderRadius.circular(2),
      ),
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: progress.clamp(0.0, 1.0),
        child: Container(
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
    );
  }

  Widget _dark() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF060218), Color(0xFF0D1738)],
        ),
      ),
      child: Stack(
        children: [
          const Positioned(
            top: -60,
            left: -70,
            child: _Glow(Color(0xFF14B8A6), 260),
          ),
          const Positioned(
            top: 140,
            right: -90,
            child: _Glow(Color(0xFF22C55E), 280),
          ),
          const Positioned(
            bottom: -80,
            left: 40,
            child: _Glow(Color(0xFFFACC15), 300),
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _logo(150),
                const SizedBox(height: 26),
                const Text(
                  'LifeOS',
                  style: TextStyle(
                    fontSize: 38,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  tagline,
                  style: TextStyle(fontSize: 15, color: Color(0xFFBECDE6)),
                ),
                const SizedBox(height: 64),
                _bar(
                  Colors.white.withValues(alpha: 0.18),
                  const Color(0xFF2DD4BF),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _glass() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFCFF7EF),
            Color(0xFFDFF7E4),
            Color(0xFFFFF6D8),
            Color(0xFFDCEEFF),
          ],
        ),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(36, 30, 36, 26),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withValues(alpha: 0.75)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _logo(132),
                  const SizedBox(height: 20),
                  const Text(
                    'LifeOS',
                    style: TextStyle(
                      fontSize: 34,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F2832),
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    tagline,
                    style: TextStyle(fontSize: 14.5, color: Color(0xFF46646E)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 56),
            _bar(Colors.black.withValues(alpha: 0.10), const Color(0xFF14B8A6)),
          ],
        ),
      ),
    );
  }

  /// কালো বিন্দু splash: কালো পর্দা, হালকা উষ্ণ আভা, বিন্দু দিয়ে
  /// LIFEOS (OS লাল), নিচে বিন্দু-সারি loading।
  Widget _dot() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF2A1D20), Color(0xFF1B1C21)],
        ),
      ),
      child: Stack(
        children: [
          const Positioned.fill(
            child: CustomPaint(
              painter: DotGridPainter(
                color: Color(0x12FFFFFF),
                spacing: 28,
                radius: 1.1,
              ),
            ),
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _logo(118),
                const SizedBox(height: 22),
                Opacity(
                  opacity: (0.25 + 0.75 * progress.clamp(0.0, 1.0)).clamp(
                    0.0,
                    1.0,
                  ),
                  child: const DotMatrixText(
                    'LIFEOS',
                    height: 44,
                    accentColor: Color(0xFFFF7A6B),
                    accentFrom: 4,
                  ),
                ),
                const SizedBox(height: 18),
                const Text(
                  tagline,
                  style: TextStyle(fontSize: 15, color: Color(0xFFA9ABB5)),
                ),
                const SizedBox(height: 64),
                SizedBox(
                  width: 150,
                  child: DotProgress(fraction: progress, dots: 16),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _notebook() {
    final paper = design.paper;
    final ink = design.ink;
    final margin = design.margin;
    return Container(
      color: paper,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _RuledPaperPainter(
                line: const Color(0xFFAAC3DC).withValues(alpha: 0.55),
                margin: margin.withValues(alpha: 0.8),
              ),
            ),
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  margin: const EdgeInsets.only(left: 28),
                  padding: const EdgeInsets.fromLTRB(36, 28, 36, 24),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFDCD2BE)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _logo(128),
                      const SizedBox(height: 18),
                      Text(
                        'LifeOS',
                        style: TextStyle(
                          fontSize: 34,
                          fontWeight: FontWeight.w800,
                          color: ink,
                          fontFamily: design.titleFamily,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        tagline,
                        style: TextStyle(
                          fontSize: 15,
                          color: ink.withValues(alpha: 0.72),
                          fontFamily: design.bodyFamily,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 56),
                Padding(
                  padding: const EdgeInsets.only(left: 28),
                  child: _bar(
                    ink.withValues(alpha: 0.16),
                    const Color(0xFF14968C),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// হালকা আলোর গোলক (গাঢ় splash-এর পেছনে)।
class _Glow extends StatelessWidget {
  final Color color;
  final double size;
  const _Glow(this.color, this.size);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [color.withValues(alpha: 0.22), color.withValues(alpha: 0)],
        ),
      ),
    );
  }
}

/// খাতার টানা লাইন ও লাল মার্জিন।
class _RuledPaperPainter extends CustomPainter {
  final Color line;
  final Color margin;
  const _RuledPaperPainter({required this.line, required this.margin});

  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = line
      ..strokeWidth = 1.2;
    for (var y = 56.0; y < size.height; y += 34) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), linePaint);
    }
    final marginPaint = Paint()
      ..color = margin
      ..strokeWidth = 1.8;
    canvas.drawLine(const Offset(44, 0), Offset(44, size.height), marginPaint);
  }

  @override
  bool shouldRepaint(_RuledPaperPainter old) =>
      old.line != line || old.margin != margin;
}

/// হৃদস্পন্দন রেখা — progress অনুযায়ী আঁকা হয়, মাথায় উজ্জ্বল বিন্দু।
class _HeartbeatPainter extends CustomPainter {
  final double progress;
  final Color color;
  const _HeartbeatPainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.height / 2;
    final pts = <Offset>[
      Offset(0, mid),
      Offset(size.width * 0.28, mid),
      Offset(size.width * 0.38, mid - size.height * 0.42),
      Offset(size.width * 0.48, mid + size.height * 0.42),
      Offset(size.width * 0.56, mid - size.height * 0.18),
      Offset(size.width * 0.64, mid),
      Offset(size.width, mid),
    ];
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final p in pts.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    final metric = path.computeMetrics().first;
    final drawn = metric.extractPath(0, metric.length * progress);
    canvas.drawPath(
      drawn,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    if (progress > 0 && progress < 1) {
      final pos = metric.getTangentForOffset(metric.length * progress)?.position;
      if (pos != null) {
        canvas.drawCircle(pos, 4, Paint()..color = color);
        canvas.drawCircle(
          pos,
          8,
          Paint()..color = color.withValues(alpha: 0.25),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_HeartbeatPainter old) =>
      old.progress != progress || old.color != color;
}
