import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lifeos/features/life_tools/app_lock_gate.dart' show Biometric;
import 'package:lifeos/services/note_meta.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/dot_matrix.dart';

/// ব্যক্তিগত নোটের lock পর্দা — Apple ধাঁচের গোল PIN pad, keyboard নেই।
/// Theme pack অনুযায়ী রং বদলায় (কালো বিন্দু / খাতা / glass / জুমুআ /
/// রমজান — সবই [AppColors] থেকে, [AppBackground] পটভূমি আঁকে)।
///
/// - পুরো PIN দিলেই নিজে মেলায়, আলাদা বোতাম লাগে না।
/// - ভুল হলে PIN বিন্দু কেঁপে (shake) লাল হয়ে মুছে যায়।
/// - পরপর ৫ বার ভুল হলে cooldown (NoteMeta-তে লেখা থাকে, অ্যাপ
///   বন্ধ করে খুললেও থাকে)।
/// - Fingerprint থাকলে পর্দা খুললেই নিজে চেষ্টা করে, pad-এর
///   fingerprint বোতামেও আবার চেষ্টা করা যায়।
///
/// ফেরত: true = খুলেছে / নতুন PIN বসেছে, false/null = বাতিল।
Future<bool?> showPrivateNoteLock(
  BuildContext context, {
  required bool createPin,
}) {
  return Navigator.of(context).push<bool>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => PrivateNoteLockScreen(createPin: createPin),
    ),
  );
}

class PrivateNoteLockScreen extends StatefulWidget {
  /// true হলে নতুন PIN বসানো (৬ অঙ্ক, দুবার মিলিয়ে), false হলে
  /// আগের PIN দিয়ে খোলা।
  final bool createPin;
  const PrivateNoteLockScreen({super.key, required this.createPin});

  @override
  State<PrivateNoteLockScreen> createState() => _PrivateNoteLockScreenState();
}

class _PrivateNoteLockScreenState extends State<PrivateNoteLockScreen>
    with SingleTickerProviderStateMixin {
  String _pin = '';

  /// নতুন PIN বসানোর প্রথমবারের লেখা (দ্বিতীয়বার মেলানোর জন্য)।
  String? _firstPin;
  String? _error;
  bool _wrongFlash = false;
  bool _busy = false;
  Timer? _tick;

  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  /// কত অঙ্কের PIN আশা করা হচ্ছে। নতুন PIN সবসময় ৬ অঙ্কের;
  /// আগের PIN-এর দৈর্ঘ্য জানা থাকলে ঠিক তত, না জানা থাকলে
  /// (পুরোনো PIN) ৬টা বিন্দু দেখিয়ে ৪ অঙ্ক থেকে মেলানো শুরু হয়।
  int get _dots => widget.createPin ? 6 : (NoteMeta.pinLength ?? 6);

  int get _waitSeconds {
    if (widget.createPin) return 0;
    final until = NoteMeta.vaultLockedUntil;
    if (until == null) return 0;
    final diff = until.difference(DateTime.now()).inSeconds;
    return diff > 0 ? diff : 0;
  }

  @override
  void initState() {
    super.initState();
    if (!widget.createPin) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _tryBiometric());
      if (_waitSeconds > 0) _startTick();
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    _shake.dispose();
    super.dispose();
  }

  void _startTick() {
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {});
      if (_waitSeconds == 0) _tick?.cancel();
    });
  }

  Future<void> _tryBiometric() async {
    if (_busy || _waitSeconds > 0) return;
    if (!await Biometric.available()) return;
    final ok = await Biometric.authenticate('ব্যক্তিগত নোট খুলতে যাচাই করুন');
    if (!mounted || !ok) return;
    NoteMeta.recordVaultSuccess();
    Navigator.pop(context, true);
  }

  void _onDigit(String digit) {
    if (_busy || _waitSeconds > 0) return;
    if (_pin.length >= _dots) return;
    HapticFeedback.selectionClick();
    setState(() {
      _pin += digit;
      _error = null;
      _wrongFlash = false;
    });
    if (widget.createPin) {
      if (_pin.length == 6) _submitCreate();
      return;
    }
    final known = NoteMeta.pinLength;
    if (known != null) {
      if (_pin.length == known) _submitUnlock();
    } else if (_pin.length >= 4) {
      // পুরোনো PIN (দৈর্ঘ্য লেখা নেই): মিললেই খুলে দৈর্ঘ্য লিখে
      // রাখা হয়, না মিললে ৬ অঙ্ক পর্যন্ত অপেক্ষা — মাঝপথে ভুল
      // দেখানো বা ব্যর্থ চেষ্টা গোনা হয় না।
      if (NoteMeta.verifyPin(_pin)) {
        _unlockSuccess();
      } else if (_pin.length == 6) {
        _submitUnlock();
      }
    }
  }

  void _onDelete() {
    if (_busy || _pin.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  void _unlockSuccess() {
    NoteMeta.recordVaultSuccess(pinLength: _pin.length);
    HapticFeedback.mediumImpact();
    Navigator.pop(context, true);
  }

  Future<void> _submitUnlock() async {
    if (NoteMeta.verifyPin(_pin)) {
      _unlockSuccess();
      return;
    }
    NoteMeta.recordVaultFailure();
    await _wrong('PIN মেলেনি, আবার চেষ্টা করুন');
    if (_waitSeconds > 0) _startTick();
  }

  Future<void> _submitCreate() async {
    if (_firstPin == null) {
      setState(() {
        _firstPin = _pin;
        _pin = '';
      });
      return;
    }
    if (_pin == _firstPin) {
      NoteMeta.setPin(_pin);
      HapticFeedback.mediumImpact();
      Navigator.pop(context, true);
      return;
    }
    setState(() => _firstPin = null);
    await _wrong('দুবার PIN মেলেনি, আবার বসান');
  }

  /// ভুল হলে বিন্দু কেঁপে লাল হয়ে মুছে যায় (Apple-এর মতো)।
  Future<void> _wrong(String message) async {
    HapticFeedback.heavyImpact();
    setState(() {
      _wrongFlash = true;
      _error = _waitSeconds > 0
          ? 'অনেকবার ভুল হয়েছে — ${_bn(_waitSeconds)} সেকেন্ড অপেক্ষা করুন'
          : message;
    });
    await _shake.forward(from: 0);
    if (!mounted) return;
    setState(() {
      _pin = '';
      _wrongFlash = false;
    });
  }

  String get _subtitle {
    if (_waitSeconds > 0) {
      return '${_bn(_waitSeconds)} সেকেন্ড পরে আবার চেষ্টা করুন';
    }
    if (widget.createPin) {
      return _firstPin == null ? 'নতুন ৬ সংখ্যার PIN বসান' : 'আবার একই PIN দিন';
    }
    return 'PIN দিন';
  }

  String _bn(int v) {
    const digits = ['০', '১', '২', '৩', '৪', '৫', '৬', '৭', '৮', '৯'];
    return v
        .toString()
        .split('')
        .map((ch) => int.tryParse(ch) == null ? ch : digits[int.parse(ch)])
        .join();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final accent = c.dot ? DotPalette.accent : c.glow;
    final waiting = _waitSeconds > 0;
    return Scaffold(
      body: AppBackground(
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) {
              // ছোট পর্দায় pad ছোট হয়, scroll লাগে না; বড় পর্দায়
              // preview-র মতো বড় গোল key।
              final screen = MediaQuery.sizeOf(context);
              final keySize = math
                  .min(
                    84.0,
                    math.min(
                      (screen.width - 96) / 3,
                      (screen.height - 430) / 4,
                    ),
                  )
                  .clamp(52.0, 84.0);
              return SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: box.maxHeight),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (c.dot) ...[
                        _HeartbeatDots(width: math.min(320, screen.width - 40)),
                        const SizedBox(height: 26),
                      ],
                      _LockBadge(colors: c, accent: accent),
                      const SizedBox(height: 20),
                      Text(
                        widget.createPin ? 'নতুন ভল্ট PIN' : 'ব্যক্তিগত নোট',
                        style: TextStyle(
                          fontSize: 27,
                          fontWeight: FontWeight.w800,
                          color: c.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _subtitle,
                        style: TextStyle(
                          fontSize: 15,
                          color: waiting ? c.expense : c.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 22),
                      AnimatedBuilder(
                        animation: _shake,
                        builder: (context, child) {
                          final t = _shake.value;
                          final dx = math.sin(t * math.pi * 4) * 10 * (1 - t);
                          return Transform.translate(
                            offset: Offset(dx, 0),
                            child: child,
                          );
                        },
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            for (var i = 0; i < _dots; i++)
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                width: 17,
                                height: 17,
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                ),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: i < _pin.length
                                      ? (_wrongFlash ? c.expense : accent)
                                      : Colors.transparent,
                                  border: Border.all(
                                    color: i < _pin.length
                                        ? (_wrongFlash ? c.expense : accent)
                                        : c.textSecondary.withValues(
                                            alpha: 0.75,
                                          ),
                                    width: 1.7,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      SizedBox(
                        height: 30,
                        child: _error == null
                            ? null
                            : Center(
                                child: Text(
                                  _error!,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: c.expense,
                                  ),
                                ),
                              ),
                      ),
                      for (final row in const [
                        ['1', '2', '3'],
                        ['4', '5', '6'],
                        ['7', '8', '9'],
                        ['bio', '0', 'del'],
                      ])
                        Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              for (final key in row)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 13,
                                  ),
                                  child: _PadKey(
                                    label: key,
                                    size: keySize,
                                    colors: c,
                                    accent: accent,
                                    showBiometric: !widget.createPin,
                                    enabled: !waiting,
                                    onTap: () {
                                      if (key == 'bio') {
                                        if (!widget.createPin) {
                                          _tryBiometric();
                                        }
                                      } else if (key == 'del') {
                                        _onDelete();
                                      } else {
                                        _onDigit(key);
                                      }
                                    },
                                  ),
                                ),
                            ],
                          ),
                        ),
                      TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: Text(
                          'বাতিল',
                          style: TextStyle(fontSize: 16, color: accent),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// তালার চারপাশে বিন্দু-আংটি (বিন্দু pack) বা সরু বৃত্ত (অন্য pack)।
class _LockBadge extends StatelessWidget {
  final AppColors colors;
  final Color accent;
  const _LockBadge({required this.colors, required this.accent});

  @override
  Widget build(BuildContext context) {
    final c = colors;
    return SizedBox(
      width: 128,
      height: 128,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (c.dot)
            const Positioned.fill(child: CustomPaint(painter: _DotRing()))
          else
            Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: c.textPrimary.withValues(alpha: 0.75),
                  width: 1.8,
                ),
              ),
            ),
          Icon(
            Icons.lock_rounded,
            size: 58,
            color: c.dot ? Colors.white : c.textPrimary,
          ),
        ],
      ),
    );
  }
}

class _DotRing extends CustomPainter {
  const _DotRing();

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 4;
    final dim = <Offset>[];
    final lit = <Offset>[];
    const count = 36;
    for (var i = 0; i < count; i++) {
      final angle = -math.pi / 2 + i * 2 * math.pi / count;
      final p = center + Offset(math.cos(angle), math.sin(angle)) * radius;
      // ডান-নিচের অংশ coral, বাকিটা নিভু — preview-র মতো।
      (i >= 7 && i <= 19 ? lit : dim).add(p);
    }
    drawDots(canvas, dim, 2.6, DotPalette.dim);
    drawDots(canvas, lit, 3.2, DotPalette.accent);
  }

  @override
  bool shouldRepaint(_DotRing old) => false;
}

/// ওপরে হৃদস্পন্দনের বিন্দু-রেখা (শুধু বিন্দু pack)।
class _HeartbeatDots extends StatelessWidget {
  final double width;
  const _HeartbeatDots({this.width = 320});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: 44,
      child: const CustomPaint(painter: _HeartbeatPainter()),
    );
  }
}

class _HeartbeatPainter extends CustomPainter {
  const _HeartbeatPainter();

  @override
  void paint(Canvas canvas, Size size) {
    // logo-র হৃদস্পন্দন আকৃতি: সমতল — উঠে — নেমে — সমতল।
    const shape = [
      Offset(0, .62),
      Offset(.34, .62),
      Offset(.42, .34),
      Offset(.48, .12),
      Offset(.55, .86),
      Offset(.62, .62),
      Offset(1, .62),
    ];
    final points = <Offset>[];
    for (var s = 0; s < shape.length - 1; s++) {
      final a = Offset(shape[s].dx * size.width, shape[s].dy * size.height);
      final b = Offset(
        shape[s + 1].dx * size.width,
        shape[s + 1].dy * size.height,
      );
      final steps = ((b - a).distance / 13).ceil();
      for (var i = 0; i < steps; i++) {
        points.add(Offset.lerp(a, b, i / steps)!);
      }
    }
    points.add(Offset(size.width, shape.last.dy * size.height));
    drawDots(canvas, points, 2.8, DotPalette.accent);
  }

  @override
  bool shouldRepaint(_HeartbeatPainter old) => false;
}

class _PadKey extends StatefulWidget {
  final String label;
  final double size;
  final AppColors colors;
  final Color accent;
  final bool showBiometric;
  final bool enabled;
  final VoidCallback onTap;
  const _PadKey({
    required this.label,
    required this.size,
    required this.colors,
    required this.accent,
    required this.showBiometric,
    required this.enabled,
    required this.onTap,
  });

  @override
  State<_PadKey> createState() => _PadKeyState();
}

class _PadKeyState extends State<_PadKey> {
  bool _pressed = false;

  static const _letters = {
    '2': 'ABC',
    '3': 'DEF',
    '4': 'GHI',
    '5': 'JKL',
    '6': 'MNO',
    '7': 'PQRS',
    '8': 'TUV',
    '9': 'WXYZ',
  };

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final label = widget.label;
    final isDigit = label.length == 1;
    if (label == 'bio' && !widget.showBiometric) {
      return SizedBox(width: widget.size, height: widget.size);
    }
    final fill = c.dot
        ? DotPalette.card
        : c.cardColor.withValues(alpha: c.isLight ? 0.65 : 0.55);
    return GestureDetector(
      onTapDown: widget.enabled ? (_) => setState(() => _pressed = true) : null,
      onTapUp: widget.enabled
          ? (_) {
              setState(() => _pressed = false);
              widget.onTap();
            }
          : null,
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? 1.07 : 1,
        duration: const Duration(milliseconds: 110),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isDigit
                ? (_pressed ? widget.accent.withValues(alpha: 0.35) : fill)
                : Colors.transparent,
            border: isDigit
                ? Border.all(
                    color: c.dot
                        ? DotPalette.border
                        : c.textSecondary.withValues(alpha: 0.45),
                  )
                : null,
          ),
          child: Center(
            child: switch (label) {
              'bio' => Icon(
                Icons.fingerprint_rounded,
                size: 40,
                color: widget.enabled
                    ? widget.accent
                    : c.textSecondary.withValues(alpha: 0.4),
              ),
              'del' => Icon(
                Icons.backspace_outlined,
                size: 30,
                color: c.textPrimary.withValues(
                  alpha: widget.enabled ? 1 : 0.4,
                ),
              ),
              _ => Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 32,
                      height: 1.05,
                      fontWeight: FontWeight.w400,
                      color: c.textPrimary.withValues(
                        alpha: widget.enabled ? 1 : 0.4,
                      ),
                    ),
                  ),
                  if (_letters[label] != null)
                    Text(
                      _letters[label]!,
                      style: TextStyle(
                        fontSize: 10,
                        letterSpacing: 1.6,
                        color: c.textSecondary,
                      ),
                    ),
                ],
              ),
            },
          ),
        ),
      ),
    );
  }
}
