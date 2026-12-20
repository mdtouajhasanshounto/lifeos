import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/arabic_path_screen.dart';
import 'package:lifeos/screens/deen/memorize_screen.dart';
import 'package:lifeos/services/arabic_path.dart';
import 'package:lifeos/services/deen_seed.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/prayer_day_service.dart';
import 'package:lifeos/services/today_learn.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/glass_card.dart';
import 'package:lifeos/widgets/moon_background.dart';

/// 📚 "আজকের শিক্ষা" — প্রতিদিনের প্যাকেজ: আয়াত, দুআ, হাদিস, আরবি শব্দ।
/// প্রতিটা item ধাপে ধাপে: পড়ো → মনে করো → quiz।
/// ⏰ Quick Recall — পর্যালোচনার সময় হওয়া মুখস্থ ও দুর্বল item।
class LearnScreen extends StatefulWidget {
  /// test/preview-এর জন্য সরাসরি item দেওয়া যায়; না দিলে data থেকে আসে।
  final List<LearnItem>? itemsOverride;
  const LearnScreen({super.key, this.itemsOverride});

  @override
  State<LearnScreen> createState() => _LearnScreenState();
}

class _LearnScreenState extends State<LearnScreen> {
  List<LearnItem> _items = const [];
  List<MemItem> _mems = const [];
  bool _loaded = false;
  final _today = DateTime.now();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = widget.itemsOverride ?? await TodayLearn.packageFor(_today);
    final mems = await DeenSeed.memPool();
    if (!mounted) return;
    setState(() {
      _items = items;
      _mems = mems;
      _loaded = true;
    });
  }

  MemItem? _byKey(String key) => _mems.where((m) => m.key == key).firstOrNull;

  String _labelFor(String id) {
    final item = _items.where((i) => i.id == id).firstOrNull;
    if (item != null) return '${item.kind.label} · ${item.title}';
    return _byKey(id)?.label ?? id;
  }

  static const _weekdays = [
    'সোমবার', 'মঙ্গলবার', 'বুধবার', 'বৃহস্পতিবার', 'শুক্রবার', 'শনিবার', 'রবিবার',
  ];
  static const _months = [
    'জানুয়ারি', 'ফেব্রুয়ারি', 'মার্চ', 'এপ্রিল', 'মে', 'জুন',
    'জুলাই', 'আগস্ট', 'সেপ্টেম্বর', 'অক্টোবর', 'নভেম্বর', 'ডিসেম্বর',
  ];

  String get _dateLine {
    final hijri = PrayerDayService.hijriOf(_today);
    return '${_weekdays[_today.weekday - 1]} · ${_bn(_today.day)} '
        '${_months[_today.month - 1]} · ${_bn(hijri.day)} '
        '${PrayerDayService.hijriMonthNames[hijri.month - 1]}';
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return AppBackground(
      child: Stack(
        children: [
          const MoonBackground(),
          SafeArea(
            child: ListenableBuilder(
              listenable: Listenable.merge([
                Hive.box('deen_meta').listenable(),
                Hive.box('memorization').listenable(),
                Hive.box('deen_arabic').listenable(),
              ]),
              builder: (context, _) {
                final doneCount =
                    _items.where((i) => TodayLearn.isDone(i, _today)).length;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
                      child: Row(
                        children: [
                          IconButton(
                            onPressed: () => Navigator.of(context).pop(),
                            icon: Icon(Icons.arrow_back_rounded,
                                color: c.textSecondary),
                          ),
                          const SizedBox(width: 2),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('📚 আজকের শিক্ষা',
                                    style: TextStyle(
                                        fontSize: 19,
                                        fontWeight: FontWeight.w800,
                                        color: c.textPrimary)),
                                Text(_dateLine,
                                    style: TextStyle(
                                        fontSize: 11.5,
                                        color: c.textSecondary)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Expanded(
                      child: !_loaded
                          ? const Center(
                              child:
                                  CircularProgressIndicator(strokeWidth: 2.5))
                          : ListView(
                              padding:
                                  const EdgeInsets.fromLTRB(16, 4, 16, 24),
                              children: [
                                _progressCard(c, doneCount),
                                const SizedBox(height: 14),
                                Text('আজকের প্যাকেজ',
                                    style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 1.2,
                                        color: c.textSecondary)),
                                const SizedBox(height: 8),
                                if (_items.isEmpty)
                                  GlassCard(
                                    padding: const EdgeInsets.all(14),
                                    borderRadius: BorderRadius.circular(10),
                                    child: Text(
                                      'কনটেন্ট এখনো download হয়নি — নেট চালু করে '
                                      'দ্বীন পর্দা থেকে কনটেন্ট নিলে আজকের প্যাকেজ আসবে।',
                                      style: TextStyle(
                                          fontSize: 12.5,
                                          height: 1.6,
                                          color: c.textSecondary),
                                    ),
                                  ),
                                for (final item in _items) ...[
                                  _itemCard(c, item),
                                  const SizedBox(height: 10),
                                ],
                                _recallSection(c),
                                _weekCard(c),
                              ],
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

  Widget _progressCard(AppColors c, int doneCount) {
    final total = _items.length;
    final streak = TodayLearn.streakDays(today: _today);
    return GlassCard(
      padding: const EdgeInsets.all(14),
      borderRadius: BorderRadius.circular(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.local_fire_department_rounded,
                  size: 19, color: c.glow),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  total == 0
                      ? 'আজকের প্যাকেজ তৈরি হচ্ছে'
                      : '${_bn(total)}টির মধ্যে ${_bn(doneCount)}টি শেষ',
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary),
                ),
              ),
              Text('টানা ${_bn(streak)} দিন',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: c.textSecondary)),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: total == 0 ? 0 : doneCount / total,
              minHeight: 8,
              backgroundColor: c.textSecondary.withValues(alpha: 0.18),
              valueColor: AlwaysStoppedAnimation(c.lowPriority),
            ),
          ),
          if (total > 0 && doneCount == total) ...[
            const SizedBox(height: 8),
            Text('✓ আজকের শিক্ষা সম্পূর্ণ — আলহামদুলিল্লাহ',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: c.lowPriority)),
          ],
        ],
      ),
    );
  }

  IconData _kindIcon(LearnKind k) => switch (k) {
        LearnKind.ayah => Icons.menu_book_rounded,
        LearnKind.dua => Icons.volunteer_activism_rounded,
        LearnKind.hadith => Icons.format_quote_rounded,
        LearnKind.word => Icons.translate_rounded,
      };

  Widget _itemCard(AppColors c, LearnItem item) {
    final done = TodayLearn.isDone(item, _today);
    return GlassCard(
      padding: const EdgeInsets.all(12),
      borderRadius: BorderRadius.circular(10),
      child: Row(
        children: [
          Icon(_kindIcon(item.kind),
              size: 20, color: done ? c.lowPriority : c.glow),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${item.kind.label} · ${item.title}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: c.textPrimary)),
                const SizedBox(height: 2),
                Text(
                  done ? 'শেষ ✓' : 'বাকি — পড়ো → মনে করো → quiz',
                  style: TextStyle(
                      fontSize: 11.5,
                      color: done ? c.lowPriority : c.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: () async {
              await Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => LearnItemScreen(
                  items: _items,
                  startIndex: _items.indexOf(item),
                ),
              ));
              if (mounted) setState(() {});
            },
            style: FilledButton.styleFrom(
              backgroundColor: done
                  ? c.textSecondary.withValues(alpha: 0.3)
                  : c.lowPriority,
              foregroundColor: done ? Colors.white : Colors.black,
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9)),
            ),
            child: Text(done ? 'আবার' : 'শুরু',
                style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }

  Widget _recallSection(AppColors c) {
    final due = DeenStore.dueMemorizationIds(DateTime.now());
    final todayKey = TodayLearn.dayKey(_today);
    final weakDue = [
      for (final e in ArabicPath.weakItems().entries)
        if (!due.contains(e.key) &&
            (e.value['due']?.toString() ?? '').compareTo(todayKey) <= 0)
          e.key,
    ];
    if (due.isEmpty && weakDue.isEmpty) return const SizedBox.shrink();
    final map = DeenStore.memorizationAll();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 6),
        Text('⏰ পর্যালোচনার সময় (Quick Recall)',
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
                color: c.glow)),
        const SizedBox(height: 8),
        for (final id in due)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: GlassCard(
              padding: const EdgeInsets.all(12),
              borderRadius: BorderRadius.circular(10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_labelFor(id),
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: c.textPrimary)),
                        const SizedBox(height: 3),
                        Text('ধাপ ${_bn(map[id]?.level ?? 1)}/৫',
                            style: TextStyle(
                                fontSize: 11, color: c.textSecondary)),
                      ],
                    ),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                          builder: (_) => MemorizePracticeScreen(itemKey: id)),
                    ),
                    style: FilledButton.styleFrom(
                        backgroundColor: c.glow, foregroundColor: Colors.black),
                    child: const Text('এখনি যাই',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
            ),
          ),
        for (final id in weakDue)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: GlassCard(
              padding: const EdgeInsets.all(12),
              borderRadius: BorderRadius.circular(10),
              child: Row(
                children: [
                  Icon(Icons.replay_rounded, size: 18, color: c.glow),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(_labelFor(id),
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: c.textPrimary)),
                  ),
                  Text('আবার দেখো',
                      style:
                          TextStyle(fontSize: 11.5, color: c.textSecondary)),
                ],
              ),
            ),
          ),
        const SizedBox(height: 6),
      ],
    );
  }

  Widget _weekCard(AppColors c) {
    final counts = TodayLearn.weekCounts(today: _today);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 6),
        Text('এই সপ্তাহে শেখা',
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
                color: c.textSecondary)),
        const SizedBox(height: 8),
        Row(
          children: [
            for (final k in LearnKind.values) ...[
              Expanded(
                child: GlassCard(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  borderRadius: BorderRadius.circular(10),
                  child: Column(
                    children: [
                      Icon(_kindIcon(k), size: 17, color: c.glow),
                      const SizedBox(height: 4),
                      Text(_bn(counts[k] ?? 0),
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: c.textPrimary)),
                      Text(k.label,
                          style: TextStyle(
                              fontSize: 10.5, color: c.textSecondary)),
                    ],
                  ),
                ),
              ),
              if (k != LearnKind.values.last) const SizedBox(width: 8),
            ],
          ],
        ),
      ],
    );
  }
}

String _bn(int n) {
  const bn = '০১২৩৪৫৬৭৮৯';
  return n.toString().split('').map((ch) {
    final i = ch.codeUnitAt(0);
    return i >= 0x30 && i <= 0x39 ? bn[i - 0x30] : ch;
  }).join();
}

/// একটা item শেখার ধাপ: ১ পড়ো → ২ মনে করো → ৩ quiz।
class LearnItemScreen extends StatefulWidget {
  final List<LearnItem> items;
  final int startIndex;
  const LearnItemScreen(
      {super.key, required this.items, required this.startIndex});

  @override
  State<LearnItemScreen> createState() => _LearnItemScreenState();
}

class _LearnItemScreenState extends State<LearnItemScreen> {
  late int _index = widget.startIndex;
  int _step = 1; // 1 পড়ো, 2 মনে করো, 3 quiz
  bool _meaningShown = false;
  List<String> _options = const [];
  String? _picked;
  bool _optionsLoaded = false;

  LearnItem get _item => widget.items[_index];
  final _today = DateTime.now();

  @override
  void initState() {
    super.initState();
    _loadOptions();
  }

  Future<void> _loadOptions() async {
    final item = _item;
    final wrong = await TodayLearn.distractors(item, _today);
    if (!mounted || item != _item) return;
    final opts = [item.bangla, ...wrong.take(3)];
    // স্থির ক্রম — একই দিনে একই সাজানো।
    opts.sort((a, b) =>
        (a.hashCode ^ TodayLearn.dayNumber(_today))
            .compareTo(b.hashCode ^ TodayLearn.dayNumber(_today)));
    setState(() {
      _options = opts;
      _optionsLoaded = true;
    });
  }

  void _nextItem() {
    if (_index + 1 < widget.items.length) {
      setState(() {
        _index++;
        _step = 1;
        _meaningShown = false;
        _picked = null;
        _optionsLoaded = false;
        _options = const [];
      });
      _loadOptions();
    } else {
      Navigator.of(context).pop();
    }
  }

  void _finishItem() {
    TodayLearn.markDone(_item, _today);
    _nextItem();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final item = _item;
    return AppBackground(
      child: Stack(
        children: [
          const MoonBackground(),
          SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 30),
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
                          Text('${item.kind.label} · ${item.title}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: c.textPrimary)),
                          Text(
                              'item ${_bn(_index + 1)}/${_bn(widget.items.length)}',
                              style: TextStyle(
                                  fontSize: 11.5, color: c.textSecondary)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _stepBar(c),
                const SizedBox(height: 14),
                if (_step == 1) _readStep(c, item),
                if (_step == 2) _recallStep(c, item),
                if (_step == 3) _quizStep(c, item),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _stepBar(AppColors c) {
    const labels = ['১ পড়ো', '২ মনে করো', '৩ quiz'];
    return Row(
      children: [
        for (var i = 1; i <= 3; i++) ...[
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 7),
              decoration: BoxDecoration(
                color: _step == i
                    ? c.lowPriority.withValues(alpha: 0.25)
                    : _step > i
                        ? c.lowPriority.withValues(alpha: 0.12)
                        : c.textSecondary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Text(
                _step > i ? '✓ ${labels[i - 1]}' : labels[i - 1],
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: _step >= i ? c.lowPriority : c.textSecondary),
              ),
            ),
          ),
          if (i < 3) const SizedBox(width: 8),
        ],
      ],
    );
  }

  Widget _arabicCard(AppColors c, LearnItem item,
      {required bool showMeaning}) {
    return GlassCard(
      padding: const EdgeInsets.all(16),
      borderRadius: BorderRadius.circular(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (item.arabic.trim().isNotEmpty)
            Text(item.arabic,
                textAlign: TextAlign.right,
                style: TextStyle(
                    fontSize: 21,
                    fontFamily: DeenStore.arabicFont,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary,
                    height: 1.8)),
          if (item.reading.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(item.reading,
                style: TextStyle(
                    fontSize: 13, height: 1.6, color: c.textSecondary)),
          ],
          const SizedBox(height: 10),
          if (showMeaning)
            Text(item.bangla,
                style: TextStyle(
                    fontSize: 14, height: 1.65, color: c.textPrimary))
          else
            InkWell(
              onTap: () => setState(() => _meaningShown = true),
              borderRadius: BorderRadius.circular(9),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: BoxDecoration(
                  color: c.textSecondary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  _meaningShown ? item.bangla : 'অর্থ মনে করে বলো — দেখতে চাপ দাও',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      height: 1.6,
                      color: _meaningShown
                          ? c.textPrimary
                          : c.textSecondary),
                ),
              ),
            ),
          if (item.source.trim().isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('📚 ${item.source}',
                style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: c.glow)),
          ],
        ],
      ),
    );
  }

  Widget _primaryButton(AppColors c, String label, VoidCallback? onTap) {
    return FilledButton(
      onPressed: onTap,
      style: FilledButton.styleFrom(
        backgroundColor: c.lowPriority,
        foregroundColor: Colors.black,
        padding: const EdgeInsets.symmetric(vertical: 13),
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        textStyle: const TextStyle(fontWeight: FontWeight.w800),
      ),
      child: Text(label),
    );
  }

  Widget _readStep(AppColors c, LearnItem item) {
    final inProgress = DeenStore.memorizationGet(item.id) != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _arabicCard(c, item, showMeaning: true),
        const SizedBox(height: 14),
        _primaryButton(
            c, 'পড়া হয়েছে — মনে করার ধাপে যাই', () => setState(() => _step = 2)),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: inProgress
                    ? null
                    : () {
                        DeenStore.memorizationStart(item.id);
                        setState(() {});
                      },
                icon: const Icon(Icons.psychology_rounded, size: 17),
                label: Text(inProgress
                    ? 'মুখস্থ চলছে…'
                    : item.kind == LearnKind.ayah
                        ? 'মুখস্থ তালিকায় যোগ'
                        : 'মুখস্থ শুরু'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: c.glow,
                  side: BorderSide(color: c.glow.withValues(alpha: 0.5)),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9)),
                ),
              ),
            ),
            if (item.lessonId != null) ...[
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                          builder: (_) => const ArabicPathScreen())),
                  icon: const Icon(Icons.route_rounded, size: 17),
                  label: const Text('আরবি পথে যাই'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: c.glow,
                    side: BorderSide(color: c.glow.withValues(alpha: 0.5)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9)),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _recallStep(AppColors c, LearnItem item) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _arabicCard(c, item, showMeaning: false),
        const SizedBox(height: 14),
        _primaryButton(
            c,
            _meaningShown ? 'quiz-এ যাই' : 'আগে অর্থ দেখে নাও',
            _meaningShown ? () => setState(() => _step = 3) : null),
      ],
    );
  }

  Widget _quizStep(AppColors c, LearnItem item) {
    if (!_optionsLoaded) {
      return const Center(
          child: Padding(
        padding: EdgeInsets.all(24),
        child: CircularProgressIndicator(strokeWidth: 2.5),
      ));
    }
    if (_options.length < 2) {
      // option বানানোর মতো data নেই — quiz ছাড়াই শেষ করা যাবে।
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _arabicCard(c, item, showMeaning: true),
          const SizedBox(height: 14),
          _primaryButton(c, 'শেষ · পরের item', _finishItem),
        ],
      );
    }
    final answered = _picked != null;
    final correct = _picked == item.bangla;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GlassCard(
          padding: const EdgeInsets.all(16),
          borderRadius: BorderRadius.circular(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('অর্থ কোনটা?',
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: c.textSecondary)),
              const SizedBox(height: 8),
              if (item.arabic.trim().isNotEmpty)
                Text(item.arabic,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                        fontSize: 20,
                        fontFamily: DeenStore.arabicFont,
                        fontWeight: FontWeight.w700,
                        color: c.textPrimary,
                        height: 1.8)),
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (final opt in _options) ...[
          InkWell(
            onTap: answered
                ? null
                : () {
                    setState(() => _picked = opt);
                    if (opt == item.bangla) {
                      TodayLearn.markQuizRight(item);
                    } else {
                      TodayLearn.markQuizWrong(item);
                    }
                  },
            borderRadius: BorderRadius.circular(9),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: answered && opt == item.bangla
                    ? c.lowPriority.withValues(alpha: 0.22)
                    : answered && opt == _picked
                        ? c.highPriority.withValues(alpha: 0.18)
                        : c.textSecondary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: answered && opt == item.bangla
                      ? c.lowPriority
                      : answered && opt == _picked
                          ? c.highPriority
                          : c.textSecondary.withValues(alpha: 0.2),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(opt,
                        style: TextStyle(
                            fontSize: 13,
                            height: 1.55,
                            color: c.textPrimary)),
                  ),
                  if (answered && opt == item.bangla)
                    Icon(Icons.check_circle_rounded,
                        size: 19, color: c.lowPriority),
                  if (answered && opt == _picked && opt != item.bangla)
                    Icon(Icons.cancel_rounded,
                        size: 19, color: c.highPriority),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
        if (answered) ...[
          const SizedBox(height: 4),
          Text(
            correct
                ? '✓ ঠিক হয়েছে'
                : 'ভুল হয়েছে — দুর্বল তালিকায় জমা হলো, Quick Recall-এ আবার আসবে',
            style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: correct ? c.lowPriority : c.highPriority),
          ),
          const SizedBox(height: 12),
          _primaryButton(
              c,
              _index + 1 < widget.items.length
                  ? 'শেষ · পরের item'
                  : 'শেষ · ফিরে যাই',
              _finishItem),
        ],
      ],
    );
  }
}
