import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/dot_matrix.dart';

/// ঢেউ-বাঁক nav bar (audit ধাপ ৭): ভাসমান গোল-প্রান্তের bar, বাঁয়ে
/// গোল logo বোতামে Workspace খোলে, বেছে নেওয়া tab-এর ওপরে ঢেউয়ের
/// বাঁকসহ রঙিন রেখা আর label-এর নিচে বিন্দু। Tab বদলালে বাঁক মসৃণ
/// সরে যায়। রং theme অনুযায়ী: Glass কালো, খাতা কাগজ, Friday
/// সবুজ-সোনালি, রমজান নীল-সোনালি, কালো বিন্দু কালো-লাল — Friday/
/// রমজানের আলাদা গম্বুজ nav নেই, এই bar-ই রং বদলে চলে।
class WaveNavBar extends StatelessWidget {
  final AppColors c;
  final int currentIndex;
  final bool workspaceOpen;
  final ValueChanged<int> onTab;
  final VoidCallback onWorkspace;

  const WaveNavBar({
    super.key,
    required this.c,
    required this.currentIndex,
    required this.workspaceOpen,
    required this.onTab,
    required this.onWorkspace,
  });

  static const _tabs = <(IconData, String)>[
    (Icons.home_rounded, 'হোম'),
    (Icons.fact_check_rounded, 'কাজ'),
    (Icons.sticky_note_2_rounded, 'নোট'),
    (Icons.account_balance_wallet_rounded, 'অর্থ'),
  ];

  /// Bar-এর মোট উচ্চতা (ঢেউয়ের জায়গাসহ) — Command বোতাম এর ওপরে
  /// ভাসে, ধাক্কা লাগে না।
  static const height = 80.0;
  static const _waveHeight = 16.0;
  static const _logoSlot = 58.0;

  Color get _barColor {
    if (c.notebook) return c.cardColor;
    if (c.friday || c.ramadan) return c.surfaceColor;
    // কালো বিন্দু: নরম ধূসর bar, Glass: কালো bar।
    if (c.dot) return const Color(0xFF24252B);
    return const Color(0xFF101014);
  }

  Color get _accent {
    if (c.friday || c.ramadan) return c.secondary; // সোনালি
    if (c.notebook) {
      // মার্জিনের লাল, কাগজে স্পষ্ট দেখাতে কালির দিকে একটু গাঢ়।
      return Color.lerp(
        c.marginColor ?? c.secondary,
        c.inkColor ?? c.textPrimary,
        0.25,
      )!;
    }
    return c.glow; // Glass: theme glow, বিন্দু: লাল
  }

  Color get _selectedFg =>
      c.notebook ? (c.inkColor ?? c.textPrimary) : Colors.white;

  Color get _unselectedFg => c.notebook
      ? (c.inkColor ?? c.textPrimary).withValues(alpha: 0.55)
      : Colors.white.withValues(alpha: 0.55);

  Color get _borderColor {
    if (c.notebook) {
      return (c.inkColor ?? c.textPrimary).withValues(alpha: 0.35);
    }
    if (c.friday || c.ramadan) return c.secondary.withValues(alpha: 0.45);
    return Colors.white.withValues(alpha: c.dot ? 0.08 : 0.12);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      child: SizedBox(
        height: height,
        child: LayoutBuilder(
          builder: (context, cons) {
            final width = cons.maxWidth;
            final slot = (width - _logoSlot) / _tabs.length;
            final centerX = _logoSlot + slot * (currentIndex + 0.5);
            return Stack(
              clipBehavior: Clip.none,
              children: [
                // ঢেউ-বাঁকসহ bar-এর গায়ে রং + রেখা; tab বদলালে
                // বাঁকের কেন্দ্র মসৃণ সরে।
                Positioned.fill(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: centerX),
                    duration: const Duration(milliseconds: 420),
                    curve: Curves.easeOutCubic,
                    builder: (context, animatedCenter, _) => CustomPaint(
                      key: const Key('nav-wave'),
                      painter: _WaveBarPainter(
                        centerX: animatedCenter,
                        waveHeight: _waveHeight,
                        lineStart: _logoSlot + 4,
                        barColor: _barColor,
                        accent: _accent,
                        borderColor: _borderColor,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: _waveHeight,
                  bottom: 0,
                  child: Row(
                    children: [
                      SizedBox(
                        width: _logoSlot,
                        child: Center(child: _logoButton()),
                      ),
                      for (var i = 0; i < _tabs.length; i++)
                        Expanded(child: _tabItem(i)),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// বাঁয়ের গোল logo বোতাম — Workspace panel খোলে/বন্ধ করে।
  Widget _logoButton() {
    return Semantics(
      button: true,
      label: 'Workspace',
      child: GestureDetector(
        key: const Key('nav-logo'),
        behavior: HitTestBehavior.opaque,
        onTap: onWorkspace,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: workspaceOpen
                ? _accent.withValues(alpha: 0.18)
                : Colors.transparent,
            border: Border.all(
              color: _accent,
              width: workspaceOpen ? 2.4 : 1.6,
            ),
          ),
          child: CustomPaint(painter: _LogoMarkPainter(color: _accent)),
        ),
      ),
    );
  }

  Widget _tabItem(int i) {
    final (icon, label) = _tabs[i];
    final selected = !workspaceOpen && currentIndex == i;
    final color = selected ? _selectedFg : _unselectedFg;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        key: Key('nav-tab-$i'),
        behavior: HitTestBehavior.opaque,
        onTap: () => onTab(i),
        child: AnimatedSlide(
          // বেছে নেওয়া tab ঢেউয়ের বাঁকের ভেতরে একটু উঠে থাকে।
          offset: Offset(0, selected ? -0.13 : 0),
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedScale(
                scale: selected ? 1.12 : 1,
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOutBack,
                child: c.dot
                    ? DotIcon(
                        icon,
                        size: 22,
                        color: color,
                        accentColor: _accent,
                      )
                    : Icon(icon, size: 21, color: color),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                textScaler: TextScaler.noScaling,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                  color: color,
                ),
              ),
              const SizedBox(height: 3),
              AnimatedOpacity(
                opacity: selected ? 1 : 0,
                duration: const Duration(milliseconds: 300),
                child: Container(
                  key: Key('nav-dot-$i'),
                  width: 5,
                  height: 5,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _accent,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bar-এর আকার: গোল প্রান্ত, বেছে নেওয়া tab-এর ওপরে ঢেউয়ের বাঁক,
/// ওপরের কিনারা ধরে রঙিন রেখা।
class _WaveBarPainter extends CustomPainter {
  final double centerX;
  final double waveHeight;
  final double lineStart;
  final Color barColor;
  final Color accent;
  final Color borderColor;

  const _WaveBarPainter({
    required this.centerX,
    required this.waveHeight,
    required this.lineStart,
    required this.barColor,
    required this.accent,
    required this.borderColor,
  });

  Path _barPath(Size size) {
    final w = size.width;
    final top = waveHeight;
    final bottom = size.height;
    final r = (bottom - top) / 2;
    final hw = math.min(36.0, math.max(24.0, w * 0.11));
    final cx = centerX.clamp(hw + 2, w - hw - 2);
    final peak = 2.0;
    return Path()
      ..moveTo(r, top)
      ..lineTo(cx - hw, top)
      ..cubicTo(cx - hw * 0.45, top, cx - hw * 0.40, peak, cx, peak)
      ..cubicTo(cx + hw * 0.40, peak, cx + hw * 0.45, top, cx + hw, top)
      ..lineTo(w - r, top)
      ..arcToPoint(Offset(w, top + r), radius: Radius.circular(r))
      ..lineTo(w, bottom - r)
      ..arcToPoint(Offset(w - r, bottom), radius: Radius.circular(r))
      ..lineTo(r, bottom)
      ..arcToPoint(Offset(0, bottom - r), radius: Radius.circular(r))
      ..lineTo(0, top + r)
      ..arcToPoint(Offset(r, top), radius: Radius.circular(r))
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final path = _barPath(size);
    canvas.drawShadow(path, Colors.black.withValues(alpha: 0.45), 14, false);
    canvas.drawPath(path, Paint()..color = barColor);
    canvas.drawPath(
      path,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    // ওপরের রঙিন রেখা: logo-র পর থেকে ডান প্রান্তের কাছে পর্যন্ত,
    // বেছে নেওয়া tab-এর ওপরে ঢেউয়ের বাঁক ধরে ওঠে।
    final w = size.width;
    final top = waveHeight;
    final hw = math.min(36.0, math.max(24.0, w * 0.11));
    final cx = centerX.clamp(hw + 2, w - hw - 2);
    const peak = 2.0;
    final line = Path()
      ..moveTo(lineStart, top)
      ..lineTo(cx - hw, top)
      ..cubicTo(cx - hw * 0.45, top, cx - hw * 0.40, peak, cx, peak)
      ..cubicTo(cx + hw * 0.40, peak, cx + hw * 0.45, top, cx + hw, top)
      ..lineTo(w - 26, top);
    canvas.drawPath(
      line,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_WaveBarPainter old) =>
      old.centerX != centerX ||
      old.barColor != barColor ||
      old.accent != accent ||
      old.borderColor != borderColor;
}

/// Logo বোতামের চাকা-চিহ্ন: বৃত্ত, ছয়টা দণ্ড, মাঝে বিন্দু।
class _LogoMarkPainter extends CustomPainter {
  final Color color;
  const _LogoMarkPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = size.width * 0.26;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;
    canvas.drawCircle(center, r, stroke);
    for (var i = 0; i < 6; i++) {
      final a = i * math.pi / 3;
      canvas.drawLine(
        center,
        center + Offset(math.cos(a), math.sin(a)) * r,
        stroke,
      );
    }
    canvas.drawCircle(center, 3, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_LogoMarkPainter old) => old.color != color;
}
