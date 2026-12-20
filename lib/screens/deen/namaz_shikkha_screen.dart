import 'package:flutter/material.dart';

import 'package:lifeos/services/arabic_tts.dart';
import 'package:lifeos/services/namaz_shikkha.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/glass_card.dart';
import 'package:lifeos/widgets/moon_background.dart';

String _bn(int n) {
  const d = '০১২৩৪৫৬৭৮৯';
  return n.toString().split('').map((c) {
    final i = int.tryParse(c);
    return i == null ? c : d[i];
  }).join();
}

Color _tagColor(AppColors c, String tag) => switch (tag) {
      'ফরজ' => c.lowPriority,
      'ওয়াজিব' => c.mediumPriority,
      _ => c.glow,
    };

/// 🕌 নামাজ শিক্ষা — অজু থেকে সালাম, ধাপে ধাপে।
class NamazShikkhaScreen extends StatefulWidget {
  const NamazShikkhaScreen({super.key});

  @override
  State<NamazShikkhaScreen> createState() => _NamazShikkhaScreenState();
}

class _NamazShikkhaScreenState extends State<NamazShikkhaScreen> {
  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final done = NamazShikkhaProgress.doneIds();
    final next = NamazShikkhaProgress.nextUndoneIndex();
    return AppBackground(
      child: Stack(
        children: [
          const MoonBackground(),
          SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
              children: [
                Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.arrow_back_rounded,
                          color: c.textSecondary),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '🕌 নামাজ শিক্ষা',
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w900,
                              color: c.textPrimary,
                            ),
                          ),
                          Text(
                            'অজু থেকে সালাম — ধাপে ধাপে শিখুন',
                            style: TextStyle(
                                fontSize: 11.5, color: c.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                GlassCard(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.school_rounded,
                              size: 19, color: c.lowPriority),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              next < 0
                                  ? 'সব ধাপ শেখা শেষ ✓'
                                  : 'পরের ধাপ: ${kNamazSteps[next].title}',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w900,
                                color: c.textPrimary,
                              ),
                            ),
                          ),
                          Text(
                            '${_bn(done.length)}/${_bn(kNamazSteps.length)}',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: done.length / kNamazSteps.length,
                          minHeight: 7,
                          backgroundColor:
                              c.textSecondary.withValues(alpha: 0.15),
                          valueColor:
                              AlwaysStoppedAnimation(c.lowPriority),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: () => _open(next < 0 ? 0 : next),
                          icon: const Icon(Icons.play_arrow_rounded, size: 18),
                          label: Text(next < 0
                              ? 'আবার শুরু থেকে দেখুন'
                              : done.isEmpty
                                  ? 'শেখা শুরু করুন'
                                  : 'চালিয়ে যান'),
                          style: FilledButton.styleFrom(
                            backgroundColor: c.lowPriority,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                for (var i = 0; i < kNamazSteps.length; i++) ...[
                  _stepCard(c, i, done.contains(kNamazSteps[i].id),
                      i == next),
                  const SizedBox(height: 9),
                ],
                const SizedBox(height: 4),
                Text(
                  'ফরজ/ওয়াজিব/সুন্নত চিহ্ন হানাফি মাযহাবের প্রচলিত মত অনুযায়ী; '
                  'মাযহাবভেদে কিছু বিষয়ে ভিন্নতা আছে। সন্দেহ হলে আলেমের কাছে জেনে নিন।',
                  style: TextStyle(
                      fontSize: 10.5, height: 1.5, color: c.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _open(int index) async {
    NamazShikkhaProgress.setLastIndex(index);
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NamazStepScreen(initialIndex: index),
      ),
    );
    if (mounted) setState(() {});
  }

  Widget _stepCard(AppColors c, int i, bool isDone, bool isNext) {
    final step = kNamazSteps[i];
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      accent: isNext ? c.mediumPriority : null,
      onTap: () => _open(i),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isDone
                  ? c.lowPriority
                  : isNext
                      ? c.mediumPriority.withValues(alpha: 0.2)
                      : c.textSecondary.withValues(alpha: 0.12),
              border: Border.all(
                color: isDone
                    ? c.lowPriority
                    : isNext
                        ? c.mediumPriority
                        : c.textSecondary.withValues(alpha: 0.35),
                width: 1.5,
              ),
            ),
            child: Center(
              child: isDone
                  ? const Icon(Icons.check_rounded,
                      size: 18, color: Colors.white)
                  : Text(
                      _bn(i + 1),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                        color: isNext ? c.mediumPriority : c.textSecondary,
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  step.title,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
                Text(
                  isDone
                      ? 'শেখা শেষ'
                      : isNext
                          ? 'এখন এই ধাপ'
                          : '${_bn(step.duas.length)}টি দুআ',
                  style:
                      TextStyle(fontSize: 11, color: c.textSecondary),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: _tagColor(c, step.tag).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              step.tag,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: _tagColor(c, step.tag),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Icon(Icons.chevron_right_rounded,
              size: 18, color: c.textSecondary),
        ],
      ),
    );
  }
}

/// একটা ধাপের পর্দা — আগের/পরের ধাপে যাওয়া যায়।
class NamazStepScreen extends StatefulWidget {
  final int initialIndex;
  const NamazStepScreen({super.key, required this.initialIndex});

  @override
  State<NamazStepScreen> createState() => _NamazStepScreenState();
}

class _NamazStepScreenState extends State<NamazStepScreen> {
  late int _i = widget.initialIndex;

  NamazStep get _step => kNamazSteps[_i];
  bool get _isDone => NamazShikkhaProgress.isDone(_step.id);

  void _go(int i) {
    setState(() => _i = i);
    NamazShikkhaProgress.setLastIndex(i);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final step = _step;
    return AppBackground(
      child: Stack(
        children: [
          const MoonBackground(),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 10, 16, 0),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(Icons.arrow_back_rounded,
                            color: c.textSecondary),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'ধাপ ${_bn(_i + 1)}/${_bn(kNamazSteps.length)} · ${step.title}',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                                color: c.textPrimary,
                              ),
                            ),
                            Text(
                              step.tag,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: _tagColor(c, step.tag),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_isDone)
                        Icon(Icons.check_circle_rounded,
                            color: c.lowPriority, size: 22),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: (_i + 1) / kNamazSteps.length,
                      minHeight: 6,
                      backgroundColor:
                          c.textSecondary.withValues(alpha: 0.15),
                      valueColor: AlwaysStoppedAnimation(c.lowPriority),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                    children: [
                      GlassCard(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.touch_app_rounded,
                                    size: 18, color: c.glow),
                                const SizedBox(width: 8),
                                Text(
                                  'কী করতে হয়',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w900,
                                    color: c.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            for (var j = 0; j < step.how.length; j++)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 7),
                                child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${_bn(j + 1)}.',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w800,
                                        color: c.lowPriority,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        step.how[j],
                                        style: TextStyle(
                                          fontSize: 13,
                                          height: 1.55,
                                          color: c.textPrimary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            if (step.note != null) ...[
                              const SizedBox(height: 4),
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: c.mediumPriority
                                      .withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  step.note!,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    height: 1.5,
                                    color: c.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      for (final dua in step.duas) ...[
                        const SizedBox(height: 11),
                        _duaCard(c, dua),
                      ],
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  child: Column(
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: () {
                            NamazShikkhaProgress.setDone(step.id, !_isDone);
                            setState(() {});
                          },
                          icon: Icon(
                            _isDone
                                ? Icons.undo_rounded
                                : Icons.check_rounded,
                            size: 18,
                          ),
                          label: Text(
                              _isDone ? 'শেখা শেষ নয়' : 'এই ধাপ শেখা শেষ'),
                          style: FilledButton.styleFrom(
                            backgroundColor:
                                _isDone ? c.textSecondary : c.lowPriority,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 9),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _i > 0 ? () => _go(_i - 1) : null,
                              icon: const Icon(Icons.arrow_back_rounded,
                                  size: 16),
                              label: const Text('আগের ধাপ'),
                              style: OutlinedButton.styleFrom(
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: _i < kNamazSteps.length - 1
                                  ? () {
                                      NamazShikkhaProgress.setDone(
                                          step.id, true);
                                      _go(_i + 1);
                                    }
                                  : () {
                                      NamazShikkhaProgress.setDone(
                                          step.id, true);
                                      Navigator.of(context).pop();
                                    },
                              icon: Icon(
                                _i < kNamazSteps.length - 1
                                    ? Icons.arrow_forward_rounded
                                    : Icons.check_rounded,
                                size: 16,
                              ),
                              label: Text(_i < kNamazSteps.length - 1
                                  ? 'পরের ধাপ'
                                  : 'শেষ করুন'),
                              style: FilledButton.styleFrom(
                                backgroundColor: c.primary,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _duaCard(AppColors c, NamazDua dua) {
    return GlassCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  dua.title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                    color: c.textPrimary,
                  ),
                ),
              ),
              if (dua.repeat > 1)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: c.glow.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${_bn(dua.repeat)} বার',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: c.glow,
                    ),
                  ),
                ),
              const SizedBox(width: 6),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () =>
                    speakArabic(dua.arabic, fallback: dua.transliteration),
                icon: Icon(Icons.volume_up_rounded,
                    size: 20, color: c.lowPriority),
                tooltip: 'শুনুন',
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            dua.arabic,
            textAlign: TextAlign.right,
            textDirection: TextDirection.rtl,
            style: TextStyle(
              fontFamily: kArabicFont,
              fontSize: 21,
              height: 1.9,
              color: c.textPrimary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            dua.transliteration,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.6,
              color: c.glow,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            dua.meaning,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.6,
              color: c.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '📚 ${dua.source}',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: c.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
