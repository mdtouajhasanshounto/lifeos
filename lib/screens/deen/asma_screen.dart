import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/services/arabic_tts.dart';
import 'package:lifeos/services/asma_ul_husna.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/text_normalizer.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/glass_card.dart';
import 'package:lifeos/widgets/moon_background.dart';

/// ✨ আল্লাহর ৯৯ নাম — আজকের নাম, গ্রিড, বিস্তারিত, শেখার অগ্রগতি।
class AsmaScreen extends StatefulWidget {
  /// Test/preview-তে নির্দিষ্ট দিন/শেখা দেখানোর জন্য।
  final DateTime? debugDay;
  final Set<int>? debugLearned;

  const AsmaScreen({super.key, this.debugDay, this.debugLearned});

  @override
  State<AsmaScreen> createState() => _AsmaScreenState();
}

class _AsmaScreenState extends State<AsmaScreen> {
  String _query = '';

  String _bn(Object v) => TextNormalizer.banglaDigits(v.toString());

  List<AsmaName> get _filtered {
    final q = _query.trim();
    if (q.isEmpty) return asmaUlHusna;
    return [
      for (final n in asmaUlHusna)
        if (n.transliteration.contains(q) ||
            n.meaning.contains(q) ||
            n.arabic.contains(q) ||
            n.number.toString() == q ||
            _bn(n.number) == q)
          n,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final today = asmaOfDay(widget.debugDay ?? DateTime.now());
    return AppBackground(
      child: Stack(
        children: [
          const MoonBackground(),
          SafeArea(
            child: ListenableBuilder(
              listenable: Hive.box('deen_meta').listenable(),
              builder: (context, _) {
                final learned = widget.debugLearned ?? AsmaProgress.learned();
                final names = _filtered;
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
                  children: [
                    Row(
                      children: [
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: Icon(
                            Icons.arrow_back_rounded,
                            color: c.textSecondary,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            'আল্লাহর ৯৯ নাম',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: c.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _todayCard(c, today, learned.contains(today.number)),
                    const SizedBox(height: 10),
                    _progressCard(c, learned.length),
                    const SizedBox(height: 10),
                    TextField(
                      onChanged: (v) => setState(() => _query = v),
                      style: TextStyle(color: c.textPrimary, fontSize: 14),
                      decoration: InputDecoration(
                        hintText: 'নাম বা অর্থ খুঁজুন…',
                        hintStyle: TextStyle(color: c.textSecondary),
                        prefixIcon: Icon(
                          Icons.search_rounded,
                          color: c.textSecondary,
                          size: 20,
                        ),
                        filled: true,
                        fillColor: c.cardColor,
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (names.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          'কোনো নাম মেলেনি',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: c.textSecondary),
                        ),
                      )
                    else
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              mainAxisSpacing: 8,
                              crossAxisSpacing: 8,
                              childAspectRatio: 0.92,
                            ),
                        itemCount: names.length,
                        itemBuilder: (context, i) =>
                            _nameCard(c, names[i], learned),
                      ),
                    const SizedBox(height: 14),
                    GlassCard(
                      padding: const EdgeInsets.all(12),
                      borderRadius: BorderRadius.circular(12),
                      child: Text(
                        'তালিকার ক্রম তিরমিজি ৩৫০৭-এর পরিচিত বর্ণনা অনুযায়ী। '
                        'ওই বর্ণনাটি তিরমিজি নিজে “গরীব” বলেছেন; নামগুলোর '
                        'বেশিরভাগই কুরআনে আছে। “যে এগুলো আয়ত্ত করবে, সে '
                        'জান্নাতে যাবে” — বুখারি ও মুসলিমে ৯৯ নামের কথা এসেছে।',
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.55,
                          color: c.textSecondary,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _todayCard(AppColors c, AsmaName n, bool learned) {
    return Material(
      color: c.lowPriority.withValues(alpha: 0.16),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _openDetail(n),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Text(
                'আজকের নাম · ${_bn(n.number)} / ${_bn(99)}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: c.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                n.arabic,
                textDirection: TextDirection.rtl,
                style: TextStyle(
                  fontFamily: DeenStore.arabicFont,
                  fontSize: 44,
                  height: 1.3,
                  color: c.textPrimary,
                ),
              ),
              Text(
                n.transliteration,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: c.lowPriority,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                n.meaning,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  color: c.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _smallButton(
                    c,
                    Icons.volume_up_rounded,
                    'শুনুন',
                    () => speakArabic(n.arabic, fallback: n.transliteration),
                  ),
                  const SizedBox(width: 8),
                  _smallButton(
                    c,
                    learned
                        ? Icons.check_circle_rounded
                        : Icons.check_circle_outline_rounded,
                    learned ? 'শিখেছি ✓' : 'শিখেছি',
                    () => _toggle(n),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _progressCard(AppColors c, int done) {
    return GlassCard(
      padding: const EdgeInsets.all(14),
      borderRadius: BorderRadius.circular(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('🌱', style: TextStyle(fontSize: 18)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'শেখার অগ্রগতি',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
              ),
              Text(
                '${_bn(done)} / ${_bn(99)}',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: c.lowPriority,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: done / 99,
              minHeight: 8,
              backgroundColor: c.surfaceColor,
              valueColor: AlwaysStoppedAnimation(c.lowPriority),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            done >= 99
                ? 'সবগুলো শেখা শেষ — আলহামদুলিল্লাহ!'
                : 'আর ${_bn(99 - done)}টা বাকি — প্রতিদিন একটা করে শিখলেই হবে',
            style: TextStyle(fontSize: 11.5, color: c.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _nameCard(AppColors c, AsmaName n, Set<int> learned) {
    final done = learned.contains(n.number);
    return Material(
      color: c.cardColor,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _openDetail(n),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _bn(n.number),
                    style: TextStyle(fontSize: 10, color: c.textSecondary),
                  ),
                  if (done)
                    Icon(
                      Icons.check_circle_rounded,
                      size: 14,
                      color: c.lowPriority,
                    ),
                ],
              ),
              Expanded(
                child: Center(
                  child: Text(
                    n.arabic,
                    textDirection: TextDirection.rtl,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: DeenStore.arabicFont,
                      fontSize: 21,
                      height: 1.35,
                      color: c.textPrimary,
                    ),
                  ),
                ),
              ),
              Text(
                n.transliteration,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: c.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _smallButton(
    AppColors c,
    IconData icon,
    String label,
    VoidCallback onTap,
  ) {
    return Material(
      color: c.cardColor,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 17, color: c.lowPriority),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: c.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _toggle(AsmaName n) {
    if (widget.debugLearned == null) AsmaProgress.toggle(n.number);
    setState(() {});
  }

  void _openDetail(AsmaName n) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AsmaDetailScreen(
          number: n.number,
          debugLearned: widget.debugLearned,
        ),
      ),
    );
  }
}

/// একটা নামের বিস্তারিত — অর্থ, এই নাম ধরে দুআ, আগের/পরের নাম।
class AsmaDetailScreen extends StatefulWidget {
  final int number;
  final Set<int>? debugLearned;

  const AsmaDetailScreen({super.key, required this.number, this.debugLearned});

  @override
  State<AsmaDetailScreen> createState() => _AsmaDetailScreenState();
}

class _AsmaDetailScreenState extends State<AsmaDetailScreen> {
  late int _number = widget.number;

  String _bn(Object v) => TextNormalizer.banglaDigits(v.toString());

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final n = asmaUlHusna[_number - 1];
    return AppBackground(
      child: Stack(
        children: [
          const MoonBackground(),
          SafeArea(
            child: ListenableBuilder(
              listenable: Hive.box('deen_meta').listenable(),
              builder: (context, _) {
                final learned =
                    (widget.debugLearned ?? AsmaProgress.learned()).contains(
                      n.number,
                    );
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 30),
                  children: [
                    Row(
                      children: [
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: Icon(
                            Icons.arrow_back_rounded,
                            color: c.textSecondary,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            '${_bn(n.number)} / ${_bn(99)}',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: c.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    GlassCard(
                      padding: const EdgeInsets.all(20),
                      borderRadius: BorderRadius.circular(12),
                      child: Column(
                        children: [
                          Text(
                            n.arabic,
                            textDirection: TextDirection.rtl,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: DeenStore.arabicFont,
                              fontSize: 52,
                              height: 1.35,
                              color: c.textPrimary,
                            ),
                          ),
                          Text(
                            n.transliteration,
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              color: c.lowPriority,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            n.meaning,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 14.5,
                              height: 1.6,
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    GlassCard(
                      padding: const EdgeInsets.all(14),
                      borderRadius: BorderRadius.circular(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Text('🤲', style: TextStyle(fontSize: 17)),
                              const SizedBox(width: 8),
                              Text(
                                'এই নাম ধরে দুআ',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: c.textPrimary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'আল্লাহ বলেছেন, তাঁকে তাঁর সুন্দর নামগুলো ধরে '
                            'ডাকতে (সূরা আরাফ ৭:১৮০)। যেমন: “হে আল্লাহ, '
                            'আপনি ${n.transliteration} — ${n.meaning}। '
                            'আমার প্রতি আপনার এই গুণের ছোঁয়া দিন, আমাকে '
                            'সাহায্য করুন।” নিজের প্রয়োজন অনুযায়ী নিজের '
                            'ভাষায় বললেই হবে।',
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.65,
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => speakArabic(
                              n.arabic,
                              fallback: n.transliteration,
                            ),
                            icon: const Icon(Icons.volume_up_rounded, size: 18),
                            label: const Text('শুনুন'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: c.textPrimary,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: () {
                              if (widget.debugLearned == null) {
                                AsmaProgress.toggle(n.number);
                              }
                              setState(() {});
                            },
                            icon: Icon(
                              learned
                                  ? Icons.check_circle_rounded
                                  : Icons.check_circle_outline_rounded,
                              size: 18,
                            ),
                            label: Text(learned ? 'শিখেছি ✓' : 'শিখেছি'),
                            style: FilledButton.styleFrom(
                              backgroundColor: c.lowPriority,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextButton.icon(
                            onPressed: _number > 1
                                ? () => setState(() => _number--)
                                : null,
                            icon: const Icon(
                              Icons.arrow_back_rounded,
                              size: 17,
                            ),
                            label: const Text('আগের নাম'),
                          ),
                        ),
                        Expanded(
                          child: TextButton.icon(
                            onPressed: _number < 99
                                ? () => setState(() => _number++)
                                : null,
                            icon: const Icon(
                              Icons.arrow_forward_rounded,
                              size: 17,
                            ),
                            label: const Text('পরের নাম'),
                          ),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
