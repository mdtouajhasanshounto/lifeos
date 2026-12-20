import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../services/deen_notifications.dart';
import '../../services/deen_store.dart';
import '../../services/prayer_day_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/glass_card.dart';

/// Smooth, professional prayer-day hero in the structure learned from
/// studying established prayer apps: Hijri date, a large arc countdown for
/// the current period, location + sunrise/sunset pills, waqt ranges with
/// the current one highlighted, forbidden times and the Ramadan card.
///
/// Performance: the one-second ticker only updates a [ValueNotifier]
/// listened to by the countdown text and arc painter (wrapped in a
/// [RepaintBoundary]); the rest of the card never rebuilds per second,
/// so it stays smooth on modest phones.
class PrayerDayCard extends StatefulWidget {
  const PrayerDayCard({super.key});

  @override
  State<PrayerDayCard> createState() => _PrayerDayCardState();
}

class _PrayerDayCardState extends State<PrayerDayCard> {
  final _now = ValueNotifier<DateTime>(DateTime.now());
  Timer? _ticker;
  bool _locating = false;
  String? _locationNote;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      _now.value = DateTime.now();
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _now.dispose();
    super.dispose();
  }

  static const _bnDigits = ['০', '১', '২', '৩', '৪', '৫', '৬', '৭', '৮', '৯'];

  String _bn(String value) =>
      value.split('').map((ch) {
        final digit = int.tryParse(ch);
        return digit == null ? ch : _bnDigits[digit];
      }).join();

  String _time(DateTime value) {
    final hour = value.hour % 12 == 0 ? 12 : value.hour % 12;
    final minute = value.minute.toString().padLeft(2, '0');
    return _bn('$hour:$minute');
  }

  String _countdown(Duration duration) {
    final safe = duration.isNegative ? Duration.zero : duration;
    final h = safe.inHours.toString().padLeft(2, '0');
    final m = (safe.inMinutes % 60).toString().padLeft(2, '0');
    final s = (safe.inSeconds % 60).toString().padLeft(2, '0');
    return _bn('$h:$m:$s');
  }

  Future<void> _useDeviceLocation() async {
    setState(() {
      _locating = true;
      _locationNote = null;
    });
    final status = await Permission.locationWhenInUse.request();
    final location = status.isGranted
        ? await PrayerDayService.deviceLocation()
        : null;
    if (!mounted) return;
    if (location == null) {
      setState(() {
        _locating = false;
        _locationNote =
            'অবস্থান পাওয়া যায়নি। ফোনের Location চালু করে আবার চেষ্টা করো।';
      });
      return;
    }
    final place = await PrayerDayService.placeName(
      location.lat,
      location.lng,
    );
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
    final now = DateTime.now();
    final times = PrayerDayService.timesFor(now);
    final windows = PrayerDayService.windowsFor(now);
    final current = PrayerDayService.currentWindow(now);
    final next = PrayerDayService.nextWindow(now);
    final forbidden = PrayerDayService.forbiddenFor(now);
    final hijri = PrayerDayService.hijriOf(now);
    final ramadan = PrayerDayService.ramadanSchedule(now: now);
    final inRamadan = hijri.month == 9;

    return Column(
      children: [
        GlassCard(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          borderRadius: BorderRadius.circular(12),
          child: Column(
            children: [
              Row(
                children: [
                  Icon(
                    Icons.calendar_month_rounded,
                    size: 17,
                    color: c.textSecondary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${_bn('${hijri.day}')} '
                      '${PrayerDayService.hijriMonthNames[hijri.month - 1]}, '
                      '${_bn('${hijri.year}')} হিজরি',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'আমার অবস্থান',
                    visualDensity: VisualDensity.compact,
                    onPressed: _locating ? null : _useDeviceLocation,
                    icon: _locating
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            Icons.my_location_rounded,
                            size: 18,
                            color: c.glow,
                          ),
                  ),
                ],
              ),
              if (_locationNote != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    _locationNote!,
                    style: TextStyle(fontSize: 11, color: c.textSecondary),
                  ),
                ),
              const SizedBox(height: 6),
              RepaintBoundary(
                child: ValueListenableBuilder<DateTime>(
                  valueListenable: _now,
                  builder: (context, tick, _) {
                    final liveCurrent =
                        PrayerDayService.currentWindow(tick) ?? current;
                    final end = liveCurrent?.end ?? next?.start;
                    final start = liveCurrent?.start;
                    final total = (start != null && end != null)
                        ? end.difference(start).inSeconds
                        : 0;
                    final elapsed = start == null
                        ? 0
                        : tick.difference(start).inSeconds;
                    final progress = total <= 0
                        ? 0.0
                        : (elapsed / total).clamp(0.0, 1.0);
                    return SizedBox(
                      height: 168,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          CustomPaint(
                            size: const Size(240, 168),
                            painter: _ArcPainter(
                              progress: progress,
                              color: c.glow,
                              track: c.textSecondary.withValues(alpha: 0.18),
                            ),
                          ),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const SizedBox(height: 26),
                              Text(
                                liveCurrent?.name ??
                                    next?.name ??
                                    'নামাজ',
                                style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w800,
                                  color: c.textPrimary,
                                ),
                              ),
                              Text(
                                liveCurrent != null
                                    ? 'শেষ হতে বাকি'
                                    : 'শুরু হতে বাকি',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: c.textSecondary,
                                ),
                              ),
                              Text(
                                end == null
                                    ? '--:--:--'
                                    : _countdown(end.difference(tick)),
                                style: TextStyle(
                                  fontSize: 30,
                                  fontWeight: FontWeight.w800,
                                  color: c.textPrimary,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  _pill(
                    c,
                    Icons.location_on_rounded,
                    DeenStore.placeName ??
                        '${DeenStore.lat.toStringAsFixed(3)}, '
                            '${DeenStore.lng.toStringAsFixed(3)}',
                  ),
                  _pill(
                    c,
                    Icons.wb_twilight_rounded,
                    'সূর্যোদয় ${_time(times.sunrise)}',
                  ),
                  _pill(
                    c,
                    Icons.nights_stay_rounded,
                    'সূর্যাস্ত ${_time(times.maghrib)}',
                  ),
                ],
              ),
              const SizedBox(height: 14),
              for (final window in windows)
                _waqtRow(c, window, current?.kind == window.kind),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'নিষিদ্ধ/মাকরুহ সময়',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              for (final window in forbidden)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Icon(
                        Icons.block_rounded,
                        size: 14,
                        color: window.contains(now)
                            ? c.expense
                            : c.textSecondary,
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          window.name,
                          style: TextStyle(
                            fontSize: 12,
                            color: window.contains(now)
                                ? c.expense
                                : c.textSecondary,
                            fontWeight: window.contains(now)
                                ? FontWeight.w700
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                      Text(
                        '${_time(window.start)} – ${_time(window.end)}',
                        style: TextStyle(
                          fontSize: 12,
                          color: c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        GlassCard(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
          borderRadius: BorderRadius.circular(12),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 12),
            title: Text(
              inRamadan
                  ? '🌙 রমজান চলছে — সেহরি ও ইফতার'
                  : '🌙 রমজান ${_bn('${ramadan.first.date.day}/${ramadan.first.date.month}/${ramadan.first.date.year}')} '
                        'থেকে ${_bn('${ramadan.last.date.day}/${ramadan.last.date.month}/${ramadan.last.date.year}')}',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: c.textPrimary,
              ),
            ),
            subtitle: Text(
              'চাঁদ দেখার ওপর নির্ভর করে তারিখ এক দিন এদিক-ওদিক হতে পারে।',
              style: TextStyle(fontSize: 11, color: c.textSecondary),
            ),
            children: [
              for (final day in ramadan)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 72,
                        child: Text(
                          '${_bn('${day.day}')} রমজান',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: inRamadan && day.day == hijri.day
                                ? FontWeight.w800
                                : FontWeight.w400,
                            color: inRamadan && day.day == hijri.day
                                ? c.glow
                                : c.textPrimary,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          _bn(
                            '${day.date.day}/${day.date.month}/${day.date.year}',
                          ),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: c.textSecondary,
                          ),
                        ),
                      ),
                      Text(
                        'সেহরি ${_time(day.sehriEnd)} · '
                        'ইফতার ${_time(day.iftar)}',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _pill(AppColors c, IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: c.glow.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: c.glow),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(fontSize: 11.5, color: c.textPrimary),
          ),
        ],
      ),
    );
  }

  Widget _waqtRow(AppColors c, WaqtWindow window, bool active) {
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: active
            ? c.glow.withValues(alpha: 0.14)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          if (active)
            Container(
              width: 8,
              height: 8,
              margin: const EdgeInsets.only(right: 8),
              decoration: BoxDecoration(
                color: c.glow,
                shape: BoxShape.circle,
              ),
            ),
          Expanded(
            child: Text(
              window.name,
              style: TextStyle(
                fontSize: 14,
                fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                color: active ? c.textPrimary : c.textSecondary,
              ),
            ),
          ),
          Text(
            '${_time(window.start)} – ${_time(window.end)}',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: active ? FontWeight.w800 : FontWeight.w500,
              color: active ? c.textPrimary : c.textSecondary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _ArcPainter extends CustomPainter {
  final double progress;
  final Color color;
  final Color track;

  const _ArcPainter({
    required this.progress,
    required this.color,
    required this.track,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(14, 20, size.width - 28, size.height * 1.5);
    const startAngle = math.pi * 0.97;
    const sweep = math.pi * 1.06;
    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round
      ..color = track;
    canvas.drawArc(rect, startAngle, sweep, false, trackPaint);
    if (progress <= 0) return;
    final valuePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        startAngle: startAngle,
        endAngle: startAngle + sweep,
        colors: [color.withValues(alpha: 0.45), color],
      ).createShader(rect);
    canvas.drawArc(rect, startAngle, sweep * progress, false, valuePaint);
    // Glowing tip so the eye lands on "now" instantly.
    final tipAngle = startAngle + sweep * progress;
    final tip = Offset(
      rect.center.dx + rect.width / 2 * math.cos(tipAngle),
      rect.center.dy + rect.height / 2 * math.sin(tipAngle),
    );
    canvas.drawCircle(
      tip,
      11,
      Paint()..color = color.withValues(alpha: 0.22),
    );
    canvas.drawCircle(tip, 5.5, Paint()..color = color);
    canvas.drawCircle(tip, 2.2, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_ArcPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.color != color ||
      oldDelegate.track != track;
}
