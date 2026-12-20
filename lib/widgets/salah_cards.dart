import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// নামাজ পর্দার custom card ধাঁচ — deen_library_card-এর মতো
/// gradient + accent + হালকা ফুলের নকশা, কিন্তু ওয়াক্তভিত্তিক রং।
class SalahCardStyle {
  final List<Color> gradient;
  final Color accent;
  final String icon;
  const SalahCardStyle(this.gradient, this.accent, this.icon);
}

/// প্রতি ওয়াক্তের নিজস্ব রং + icon — কার্ড দেখলেই ওয়াক্ত বোঝা যায়।
const salahWaqtStyles = <String, SalahCardStyle>{
  'fajr': SalahCardStyle(
    [Color(0xFF0B3B4D), Color(0xFF146B7A)],
    Color(0xFFA5F3FC),
    '🌅',
  ),
  'dhuhr': SalahCardStyle(
    [Color(0xFF5E3A0D), Color(0xFF92600E)],
    Color(0xFFFDE68A),
    '☀️',
  ),
  'asr': SalahCardStyle(
    [Color(0xFF5E2A1D), Color(0xFF9A4A24)],
    Color(0xFFFED7AA),
    '🌇',
  ),
  'maghrib': SalahCardStyle(
    [Color(0xFF4D0D2E), Color(0xFF881337)],
    Color(0xFFFECDD3),
    '🌆',
  ),
  'isha': SalahCardStyle(
    [Color(0xFF1D2B5E), Color(0xFF372A86)],
    Color(0xFFC7D2FE),
    '🌙',
  ),
};

SalahCardStyle salahWaqtStyle(String prayer) =>
    salahWaqtStyles[prayer] ??
    const SalahCardStyle(
      [Color(0xFF0D3B2E), Color(0xFF14532D)],
      Color(0xFFFFD782),
      '🕌',
    );

/// চালিয়ে যান / তাসবিহ কার্ডের সবুজ-সোনালি ধাঁচ।
const salahTasbihStyle = SalahCardStyle(
  [Color(0xFF0D3B2E), Color(0xFF1A6B4A)],
  Color(0xFFFFD782),
  '📿',
);

/// ইতিহাস সারাংশের ধাঁচ।
const salahHistoryStyle = SalahCardStyle(
  [Color(0xFF123A5E), Color(0xFF1D5E86)],
  Color(0xFFBAE6FD),
  '📅',
);

/// Gradient কার্ডের ভিত্তি: নির্দিষ্ট [height] দিলে সব কার্ড হুবহু
/// একই উচ্চতার থাকে, কোণায় হালকা ফুলের নকশা, RepaintBoundary দিয়ে
/// আলাদা layer — scroll/rebuild মসৃণ থাকে।
class SalahGradientCard extends StatelessWidget {
  final SalahCardStyle style;
  final double? height;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final bool highlighted;
  final Widget child;

  const SalahGradientCard({
    super.key,
    required this.style,
    this.height,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    this.onTap,
    this.highlighted = false,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            // নির্দিষ্ট height এখন সর্বনিম্ন উচ্চতা — বড় font/text scale-এ
            // কার্ড একটু বাড়বে, কিন্তু overflow হবে না।
            constraints: height == null
                ? null
                : BoxConstraints(minHeight: height!),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: style.gradient,
              ),
              border: Border.all(
                color: highlighted
                    ? style.accent
                    : Colors.white.withValues(alpha: 0.14),
                width: highlighted ? 1.8 : 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: style.gradient.last.withValues(alpha: 0.35),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Stack(
                children: [
                  Positioned(
                    right: -14,
                    top: -16,
                    child: Transform.rotate(
                      angle: 0.3,
                      child: Icon(
                        Icons.local_florist_rounded,
                        size: 84,
                        color: Colors.white.withValues(alpha: 0.12),
                      ),
                    ),
                  ),
                  Positioned(
                    left: -16,
                    bottom: -20,
                    child: Transform.rotate(
                      angle: -0.25,
                      child: Icon(
                        Icons.eco_rounded,
                        size: 72,
                        color: Colors.white.withValues(alpha: 0.09),
                      ),
                    ),
                  ),
                  Padding(padding: padding, child: child),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// কার্ডের ভেতরের গোল icon badge।
class SalahIconBadge extends StatelessWidget {
  final SalahCardStyle style;
  final double size;
  final String? emoji;
  final IconData? icon;

  const SalahIconBadge({
    super.key,
    required this.style,
    this.size = 46,
    this.emoji,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: style.accent.withValues(alpha: 0.18),
        border: Border.all(color: style.accent.withValues(alpha: 0.45)),
      ),
      alignment: Alignment.center,
      child: icon != null
          ? Icon(icon, size: size * 0.52, color: style.accent)
          : Text(emoji ?? style.icon, style: TextStyle(fontSize: size * 0.5)),
    );
  }
}

/// Settings-এর section কার্ড: আলাদা রঙের header icon + শিরোনাম,
/// ভেতরে option গুলো। হালকা gradient পটভূমিতে professional ধাঁচ।
class SalahSectionCard extends StatelessWidget {
  final IconData icon;
  final Color accent;
  final String title;
  final String? subtitle;
  final Widget child;

  const SalahSectionCard({
    super.key,
    required this.icon,
    required this.accent,
    required this.title,
    this.subtitle,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return RepaintBoundary(
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              accent.withValues(alpha: 0.16),
              accent.withValues(alpha: 0.05),
            ],
          ),
          border: Border.all(color: accent.withValues(alpha: 0.28)),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Stack(
            children: [
              Positioned(
                right: -12,
                top: -14,
                child: Transform.rotate(
                  angle: 0.3,
                  child: Icon(
                    Icons.local_florist_rounded,
                    size: 72,
                    color: accent.withValues(alpha: 0.10),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: accent.withValues(alpha: 0.20),
                            border: Border.all(
                              color: accent.withValues(alpha: 0.5),
                            ),
                          ),
                          child: Icon(icon, size: 20, color: accent),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: c.textPrimary,
                                ),
                              ),
                              if (subtitle != null)
                                Text(
                                  subtitle!,
                                  style: TextStyle(
                                    fontSize: 11,
                                    height: 1.35,
                                    color: c.textSecondary,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    child,
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
