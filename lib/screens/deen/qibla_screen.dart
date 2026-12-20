import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import 'package:lifeos/services/deen_notifications.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/prayer_day_service.dart';
import 'package:lifeos/services/qibla_service.dart';
import 'package:lifeos/services/quran_studio_service.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/glass_card.dart';
import 'package:lifeos/widgets/moon_background.dart';

/// 🧭 কিবলা কম্পাস — ফোন ঘোরালে dial মসৃণভাবে ঘোরে, কাবার চিহ্ন
/// ওপরে এলে সবুজ হয়ে জানায়। Sensor না থাকলে স্থির দিক দেখায়।
class QiblaScreen extends StatefulWidget {
  /// Test/preview-তে sensor ছাড়া নির্দিষ্ট heading দেখানোর জন্য।
  final double? debugHeading;
  final bool debugNoSensor;

  const QiblaScreen({super.key, this.debugHeading, this.debugNoSensor = false});

  @override
  State<QiblaScreen> createState() => _QiblaScreenState();
}

class _QiblaScreenState extends State<QiblaScreen>
    with SingleTickerProviderStateMixin {
  StreamSubscription<Map<String, dynamic>>? _sub;
  Ticker? _ticker;

  double _targetHeading = 0;
  double _shownHeading = 0;
  bool _hasHeading = false;
  bool _noSensor = false;
  int _accuracy = 3;
  bool _wasAligned = false;
  bool _locating = false;
  String? _locationNote;

  double get _bearing =>
      QiblaService.bearingToKaaba(DeenStore.lat, DeenStore.lng);
  double get _distanceKm =>
      QiblaService.distanceToKaabaKm(DeenStore.lat, DeenStore.lng);

  @override
  void initState() {
    super.initState();
    if (widget.debugNoSensor) {
      _noSensor = true;
    } else if (widget.debugHeading != null) {
      _targetHeading = widget.debugHeading!;
      _shownHeading = widget.debugHeading!;
      _hasHeading = true;
    } else {
      _sub = QiblaService.headingStream().listen(
        (e) {
          if (!mounted) return;
          final heading = (e['heading'] as num?)?.toDouble();
          setState(() {
            _noSensor = e['sensor'] != true;
            _accuracy = (e['accuracy'] as num?)?.toInt() ?? 3;
            if (heading != null) {
              if (!_hasHeading) _shownHeading = heading;
              _targetHeading = heading;
              _hasHeading = true;
            }
          });
        },
        onError: (_) {
          if (mounted) setState(() => _noSensor = true);
        },
      );
    }
    // প্রতি frame-এ লক্ষ্যের দিকে অল্প অল্প এগোনো — ঝাঁকুনি ছাড়া ঘূর্ণন।
    _ticker = createTicker((_) {
      if (!_hasHeading) return;
      final diff = QiblaService.angleDiff(_shownHeading, _targetHeading);
      if (diff.abs() < 0.05) return;
      setState(() {
        _shownHeading =
            QiblaService.smoothHeading(_shownHeading, _targetHeading, 0.14);
      });
    })..start();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _ticker?.dispose();
    super.dispose();
  }

  Future<void> _refreshLocation() async {
    setState(() {
      _locating = true;
      _locationNote = null;
    });
    final status = await Permission.locationWhenInUse.request();
    final location =
        status.isGranted ? await PrayerDayService.deviceLocation() : null;
    if (!mounted) return;
    if (location == null) {
      setState(() {
        _locating = false;
        _locationNote =
            'অবস্থান পাওয়া যায়নি। ফোনের Location চালু করে আবার চেষ্টা করো।';
      });
      return;
    }
    final place =
        await PrayerDayService.placeName(location.lat, location.lng);
    if (!mounted) return;
    DeenStore.savePlaceName(place);
    DeenStore.saveSettings(
      method: DeenStore.methodKey,
      asr: DeenStore.asrKey,
      highLat: DeenStore.highLatKey,
      lat: location.lat,
      lng: location.lng,
      tzMinutes: DateTime.now().timeZoneOffset.inMinutes.toDouble(),
      offsets: DeenStore.offsets,
    );
    await DeenNotifications.rescheduleAll();
    if (!mounted) return;
    setState(() {
      _locating = false;
      _locationNote = 'অবস্থান হালনাগাদ হয়েছে';
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final bearing = _bearing;
    final diff = _hasHeading
        ? QiblaService.angleDiff(_shownHeading, bearing)
        : null;
    final aligned = diff != null && diff.abs() <= 5;
    if (aligned && !_wasAligned) {
      HapticFeedback.mediumImpact();
    }
    _wasAligned = aligned;

    return AppBackground(
      child: Stack(
        children: [
          const MoonBackground(),
          SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
              children: [
                Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: Icon(Icons.arrow_back_rounded,
                          color: c.textSecondary),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '🧭 কিবলা কম্পাস',
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w900,
                              color: c.textPrimary,
                            ),
                          ),
                          Text(
                            'ফোনটা সমতল ধরে ধীরে ঘোরান',
                            style: TextStyle(
                                fontSize: 11.5, color: c.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Center(
                  child: _CompassDial(
                    heading: _hasHeading ? _shownHeading : 0,
                    bearing: bearing,
                    aligned: aligned,
                    dimmed: !_hasHeading,
                  ),
                ),
                const SizedBox(height: 14),
                _statusCard(c, diff, aligned),
                if (_accuracy <= 1 && !_noSensor) ...[
                  const SizedBox(height: 10),
                  _noteCard(
                    c,
                    Icons.screen_rotation_rounded,
                    'কম্পাসের হিসাব এখন ঠিকমতো মিলছে না। ফোনটা হাতে নিয়ে '
                    'বাতাসে ৮ আকারে কয়েকবার ঘোরালে ঠিক হয়ে যাবে। '
                    'ধাতব জিনিস/চুম্বক থেকে দূরে রাখুন।',
                  ),
                ],
                if (_noSensor) ...[
                  const SizedBox(height: 10),
                  _noteCard(
                    c,
                    Icons.explore_off_rounded,
                    'এই ফোনে কম্পাস sensor পাওয়া যায়নি, তাই dial ঘুরবে না। '
                    'নিচের ডিগ্রি দেখে দিক ঠিক করুন — উত্তর থেকে ঘড়ির '
                    'কাঁটার দিকে ${QuranStudio.bnNum(bearing.round())}° '
                    'ঘুরলেই কিবলা।',
                  ),
                ],
                const SizedBox(height: 10),
                _infoCard(c, bearing),
                if (_locationNote != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _locationNote!,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusCard(AppColors c, double? diff, bool aligned) {
    final String text;
    final IconData icon;
    if (!_hasHeading) {
      text = _noSensor
          ? 'স্থির দিক দেখানো হচ্ছে'
          : 'কম্পাস চালু হচ্ছে…';
      icon = Icons.explore_rounded;
    } else if (aligned) {
      text = '✓ ঠিক কিবলার দিকে আছেন';
      icon = Icons.check_circle_rounded;
    } else {
      final deg = QuranStudio.bnNum(diff!.abs().round());
      text = diff > 0
          ? 'আরও $deg° ডানদিকে ঘুরুন'
          : 'আরও $deg° বামদিকে ঘুরুন';
      icon = diff > 0 ? Icons.turn_right_rounded : Icons.turn_left_rounded;
    }
    final color = aligned ? c.lowPriority : c.glow;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: aligned ? 0.22 : 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.55)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 19, color: color),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w900,
                color: aligned ? c.lowPriority : c.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _noteCard(AppColors c, IconData icon, String text) {
    return GlassCard(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: c.mediumPriority),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12,
                height: 1.55,
                color: c.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoCard(AppColors c, double bearing) {
    final place = DeenStore.placeName;
    Widget row(IconData icon, String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            children: [
              Icon(icon, size: 17, color: c.glow),
              const SizedBox(width: 9),
              Expanded(
                child: Text(label,
                    style:
                        TextStyle(fontSize: 12.5, color: c.textSecondary)),
              ),
              Text(
                value,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
            ],
          ),
        );
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: Column(
        children: [
          row(
            Icons.place_rounded,
            'অবস্থান',
            place ??
                '${DeenStore.lat.toStringAsFixed(3)}, '
                    '${DeenStore.lng.toStringAsFixed(3)}',
          ),
          row(Icons.explore_rounded, 'কিবলার দিক (উত্তর থেকে)',
              '${QuranStudio.bnNum(bearing.round())}°'),
          row(Icons.straighten_rounded, 'কাবা পর্যন্ত দূরত্ব',
              '${QuranStudio.bnNum(_distanceKm.round())} কিমি'),
          const SizedBox(height: 4),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _locating ? null : _refreshLocation,
              icon: _locating
                  ? const SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.my_location_rounded, size: 16),
              label: const Text('GPS দিয়ে অবস্থান হালনাগাদ'),
            ),
          ),
          const SizedBox(height: 4),
        ],
      ),
    );
  }
}

/// Professional কম্পাস dial — dial ঘোরে heading অনুযায়ী, কাবার চিহ্ন
/// bearing-এর জায়গায় বসানো, ওপরে স্থির তীর।
class _CompassDial extends StatelessWidget {
  final double heading;
  final double bearing;
  final bool aligned;
  final bool dimmed;

  const _CompassDial({
    required this.heading,
    required this.bearing,
    required this.aligned,
    required this.dimmed,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final size = math.min(MediaQuery.sizeOf(context).width - 56, 330.0);
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _DialPainter(
          heading: heading,
          bearing: bearing,
          aligned: aligned,
          dimmed: dimmed,
          face: c.cardColor,
          ring: c.glow,
          ink: c.textPrimary,
          muted: c.textSecondary,
          green: c.lowPriority,
        ),
      ),
    );
  }
}

class _DialPainter extends CustomPainter {
  final double heading;
  final double bearing;
  final bool aligned;
  final bool dimmed;
  final Color face;
  final Color ring;
  final Color ink;
  final Color muted;
  final Color green;

  const _DialPainter({
    required this.heading,
    required this.bearing,
    required this.aligned,
    required this.dimmed,
    required this.face,
    required this.ring,
    required this.ink,
    required this.muted,
    required this.green,
  });

  static const _cardinals = <int, String>{
    0: 'উত্তর',
    90: 'পূর্ব',
    180: 'দক্ষিণ',
    270: 'পশ্চিম',
  };

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;
    final accent = aligned ? green : ring;
    final alpha = dimmed ? 0.45 : 1.0;

    // বাইরের ছায়া ও ring
    canvas.drawCircle(
      center + const Offset(0, 5),
      radius - 2,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.18 * alpha)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );
    canvas.drawCircle(
      center,
      radius - 2,
      Paint()
        ..shader = RadialGradient(
          colors: [
            face.withValues(alpha: alpha),
            face.withValues(alpha: alpha * 0.82),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
    canvas.drawCircle(
      center,
      radius - 3,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = aligned ? 3.5 : 2.2
        ..color = accent.withValues(alpha: 0.85 * alpha),
    );
    canvas.drawCircle(
      center,
      radius * 0.80,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = muted.withValues(alpha: 0.25 * alpha),
    );
    canvas.drawCircle(
      center,
      radius * 0.52,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = muted.withValues(alpha: 0.16 * alpha),
    );

    // ঘূর্ণায়মান dial অংশ
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-heading * math.pi / 180);

    for (var deg = 0; deg < 360; deg += 5) {
      final major = deg % 30 == 0;
      final mid = deg % 10 == 0;
      final len = major ? 15.0 : (mid ? 10.0 : 6.0);
      final a = deg * math.pi / 180;
      final outer = radius - 9;
      final p1 = Offset(math.sin(a) * outer, -math.cos(a) * outer);
      final p2 =
          Offset(math.sin(a) * (outer - len), -math.cos(a) * (outer - len));
      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..strokeWidth = major ? 2.2 : 1.1
          ..strokeCap = StrokeCap.round
          ..color = (deg == 0 ? accent : muted)
              .withValues(alpha: (major ? 0.9 : 0.5) * alpha),
      );
    }

    // দিকের নাম ও ডিগ্রি সংখ্যা
    for (var deg = 0; deg < 360; deg += 30) {
      final a = deg * math.pi / 180;
      final name = _cardinals[deg];
      final label = name ?? QuranStudio.bnNum(deg);
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            fontFamily: 'HindSiliguri',
            fontSize: name != null ? 14 : 10.5,
            fontWeight: name != null ? FontWeight.w900 : FontWeight.w700,
            color: (deg == 0 ? accent : ink)
                .withValues(alpha: (name != null ? 1 : 0.72) * alpha),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final r = radius * 0.685;
      final pos = Offset(math.sin(a) * r, -math.cos(a) * r);
      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(heading * math.pi / 180);
      tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
      canvas.restore();
    }

    // কাবার চিহ্ন bearing-এর জায়গায়
    final ba = bearing * math.pi / 180;
    final kaabaR = radius * 0.865;
    final kp = Offset(math.sin(ba) * kaabaR, -math.cos(ba) * kaabaR);
    canvas.save();
    canvas.translate(kp.dx, kp.dy);
    canvas.rotate(heading * math.pi / 180);
    _drawKaaba(canvas, 30, accent, alpha);
    canvas.restore();

    // কাবার দিকে হালকা রেখা কেন্দ্র থেকে
    canvas.drawLine(
      Offset(math.sin(ba) * radius * 0.16, -math.cos(ba) * radius * 0.16),
      Offset(math.sin(ba) * radius * 0.78, -math.cos(ba) * radius * 0.78),
      Paint()
        ..strokeWidth = aligned ? 3 : 2
        ..strokeCap = StrokeCap.round
        ..color = accent.withValues(alpha: (aligned ? 0.95 : 0.55) * alpha),
    );
    canvas.restore();

    // ওপরে স্থির তীর (ফোন যেদিকে মুখ করে আছে)
    final tip = Offset(center.dx, center.dy - radius + 1);
    final arrow = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(tip.dx - 10, tip.dy + 18)
      ..lineTo(tip.dx + 10, tip.dy + 18)
      ..close();
    canvas.drawPath(
        arrow, Paint()..color = accent.withValues(alpha: alpha));

    // কেন্দ্রের hub ও heading সংখ্যা
    canvas.drawCircle(
      center,
      radius * 0.30,
      Paint()..color = face.withValues(alpha: 0.92 * alpha),
    );
    canvas.drawCircle(
      center,
      radius * 0.30,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = accent.withValues(alpha: 0.6 * alpha),
    );
    final headingText = dimmed
        ? '—'
        : '${QuranStudio.bnNum(heading.round() % 360)}°';
    final tp = TextPainter(
      text: TextSpan(
        text: headingText,
        style: TextStyle(
          fontFamily: 'HindSiliguri',
          fontSize: 30,
          fontWeight: FontWeight.w900,
          color: ink.withValues(alpha: alpha),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2 + 9));
    final sub = TextPainter(
      text: TextSpan(
        text: aligned ? 'কিবলা ✓' : 'কিবলা ${QuranStudio.bnNum(bearing.round())}°',
        style: TextStyle(
          fontFamily: 'HindSiliguri',
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          color: accent.withValues(alpha: alpha),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    sub.paint(canvas, center - Offset(sub.width / 2, -tp.height / 2 + 4));
  }

  /// ছোট কাবা: কালো ঘনক, সোনালি ব্যান্ড, দরজা।
  void _drawKaaba(Canvas canvas, double s, Color accent, double alpha) {
    final w = s;
    final h = s * 0.92;
    final rect = Rect.fromCenter(center: Offset.zero, width: w, height: h);
    // আভা
    canvas.drawCircle(
      Offset.zero,
      s * 0.85,
      Paint()
        ..color = accent.withValues(alpha: 0.22 * alpha)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(3)),
      Paint()..color = const Color(0xFF151515).withValues(alpha: alpha),
    );
    // সোনালি ব্যান্ড (কিসওয়ার পাড়)
    canvas.drawRect(
      Rect.fromLTWH(-w / 2, -h / 2 + h * 0.16, w, h * 0.20),
      Paint()..color = const Color(0xFFD4AF37).withValues(alpha: alpha),
    );
    // দরজা
    canvas.drawRect(
      Rect.fromLTWH(w * 0.08, -h * 0.02, w * 0.24, h * 0.48),
      Paint()..color = const Color(0xFFD4AF37).withValues(alpha: 0.9 * alpha),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(3)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = accent.withValues(alpha: alpha),
    );
  }

  @override
  bool shouldRepaint(_DialPainter old) =>
      old.heading != heading ||
      old.bearing != bearing ||
      old.aligned != aligned ||
      old.dimmed != dimmed ||
      old.face != face ||
      old.ring != ring ||
      old.ink != ink;
}
