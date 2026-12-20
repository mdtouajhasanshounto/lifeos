import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/services/arabic_tts.dart';
import 'package:lifeos/services/deen_seed.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/memorize_plan.dart';
import 'package:lifeos/services/quran_studio_service.dart';
import 'package:lifeos/services/voice_recorder.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/glass_card.dart';
import 'package:lifeos/widgets/moon_background.dart';

const _levelNames = {
  1: 'ধাপ ১ · পুরোটা দেখে পড়া',
  2: 'ধাপ ২ · অর্থ লুকানো',
  3: 'ধাপ ৩ · শব্দ লুকানো',
  4: 'ধাপ ৪ · সব লুকানো',
  5: 'ধাপ ৫ · দ্রুত recall',
};

String _bn(Object v) {
  const digits = '০১২৩৪৫৬৭৮৯';
  return v.toString().split('').map((ch) {
    final i = ch.codeUnitAt(0);
    return i >= 0x30 && i <= 0x39 ? digits[i - 0x30] : ch;
  }).join();
}

String _whenLabel(DateTime d) {
  final now = DateTime.now();
  final day = DateTime(now.year, now.month, now.day);
  final that = DateTime(d.year, d.month, d.day);
  final diff = that.difference(day).inDays;
  if (diff < 0) return '${_bn(-diff)} দিন আগে';
  if (diff == 0) return 'আজ';
  if (diff == 1) return 'আগামীকাল';
  return '${_bn(diff)} দিন পরে';
}

/// 🧠 মুখস্থ বিদ্যা — আজকের মুখস্থ, আয়াত ধরে মুখস্থ, ভুলের খাতা, লক্ষ্য।
/// পুরোনো ধাপ ১→৫ ও ক্যাটালগ অপরিবর্তিতভাবে আছে।
class MemorizeScreen extends StatefulWidget {
  const MemorizeScreen({super.key});

  @override
  State<MemorizeScreen> createState() => _MemorizeScreenState();
}

class _MemorizeScreenState extends State<MemorizeScreen> {
  List<MemItem> _pool = const [];
  List<SurahItem> _surahs = const [];
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await DeenSeed.memPool();
    List<SurahItem> surahs = const [];
    try {
      surahs = await DeenSeed.surahs();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _pool = items.where((m) => m.arabic.trim().isNotEmpty).toList();
      _surahs = surahs;
      _loaded = true;
    });
  }

  MemItem? _itemOf(String key) =>
      _pool.where((m) => m.key == key).firstOrNull;

  String _labelOf(String key) {
    final saved = MemorizePlan.mistakeLabel(key);
    if (saved != null && saved.contains('আয়াত')) return saved;
    final item = _itemOf(key);
    if (item != null) return item.label;
    if (saved != null) return saved;
    if (key.startsWith('ayah:')) {
      final parts = key.split(':');
      if (parts.length == 3) {
        final surah =
            _surahs.where((s) => s.index.toString() == parts[1]).firstOrNull;
        return 'সূরা ${surah?.name ?? parts[1]} · আয়াত ${_bn(parts[2])}';
      }
    }
    return key;
  }

  Future<void> _startSession(List<String> queue) async {
    for (var i = 0; i < queue.length; i++) {
      if (!mounted) return;
      final key = queue[i];
      if (DeenStore.memorizationGet(key) == null) {
        DeenStore.memorizationStart(key);
      }
      final done = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => MemorizePracticeScreen(
            itemKey: key,
            sessionLabel: 'আজকের মুখস্থ · ${_bn(i + 1)}/${_bn(queue.length)}',
          ),
        ),
      );
      if (done != true) break;
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return AppBackground(
      child: Stack(
        children: [
          const MoonBackground(),
          SafeArea(
            child: Column(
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
                            Text('🧠 মুখস্থ বিদ্যা',
                                style: TextStyle(
                                    fontSize: 19,
                                    fontWeight: FontWeight.w800,
                                    color: c.textPrimary)),
                            Text('আজকের মুখস্থ · আয়াত ধরে · ভুলের খাতা',
                                style: TextStyle(
                                    fontSize: 11.5, color: c.textSecondary)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListenableBuilder(
                    listenable: Listenable.merge([
                      Hive.box('memorization').listenable(),
                      Hive.box('deen_meta').listenable(),
                    ]),
                    builder: (context, _) {
                      if (!_loaded) {
                        return const Center(
                            child:
                                CircularProgressIndicator(strokeWidth: 2.5));
                      }
                      return _list(c);
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _list(AppColors c) {
    final all = DeenStore.memorizationAll();
    final rows = [...all.entries]
      ..sort((a, b) => a.value.nextReview.compareTo(b.value.nextReview));
    final started = rows.map((e) => e.key).toSet();
    final catalog = _pool.where((m) => !started.contains(m.key)).toList()
      ..sort((a, b) => a.isSurah == b.isSurah
          ? a.label.compareTo(b.label)
          : (a.isSurah ? 0 : 1));
    final due = MemorizePlan.dueKeys();
    final fresh = MemorizePlan.newSuggestion(_pool);
    final queue = MemorizePlan.todayQueue(_pool);
    final mistakes = MemorizePlan.mistakeList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        _todayCard(c, due.length, fresh, queue),
        const SizedBox(height: 14),
        if (rows.isNotEmpty) ...[
          _sectionTitle(c, 'মুখস্থ চলছে'),
          const SizedBox(height: 8),
          for (final e in rows) _itemCard(c, e.key, e.value),
          const SizedBox(height: 6),
        ],
        if (mistakes.isNotEmpty) ...[
          _mistakeCard(c, mistakes),
          const SizedBox(height: 14),
        ],
        _goalCard(c),
        const SizedBox(height: 14),
        if (catalog.isNotEmpty) ...[
          _sectionTitle(c, 'ক্যাটালগ — মুখস্থ শুরু করুন'),
          const SizedBox(height: 8),
          for (final m in catalog) _catalogTile(c, m),
        ],
      ],
    );
  }

  Widget _sectionTitle(AppColors c, String text) => Text(text,
      style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2,
          color: c.textSecondary));

  Widget _todayCard(
      AppColors c, int dueCount, MemItem? fresh, List<String> queue) {
    final minutes =
        MemorizePlan.estimateMinutes(dueCount, hasNew: fresh != null);
    return GlassCard(
      padding: const EdgeInsets.all(14),
      borderRadius: BorderRadius.circular(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.today_rounded, size: 20, color: c.lowPriority),
              const SizedBox(width: 9),
              Expanded(
                child: Text('আজকের মুখস্থ',
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                        color: c.textPrimary)),
              ),
              if (queue.isNotEmpty)
                Text('প্রায় ${_bn(minutes)} মিনিট',
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: c.textSecondary)),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            queue.isEmpty
                ? 'আজ পর্যালোচনা বাকি নেই। ক্যাটালগ থেকে নতুন কিছু শুরু করুন।'
                : 'পর্যালোচনা বাকি ${_bn(dueCount)}টি'
                    '${fresh != null ? ' · নতুন শেখা: ${fresh.label}' : ''}',
            style:
                TextStyle(fontSize: 12.5, height: 1.5, color: c.textSecondary),
          ),
          if (queue.isNotEmpty) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => _startSession(queue),
              icon: const Icon(Icons.play_arrow_rounded, size: 19),
              label: const Text('শুরু করুন',
                  style: TextStyle(fontWeight: FontWeight.w900)),
              style: FilledButton.styleFrom(
                backgroundColor: c.lowPriority,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _mistakeCard(AppColors c, List<MapEntry<String, int>> mistakes) {
    return GlassCard(
      padding: const EdgeInsets.all(14),
      borderRadius: BorderRadius.circular(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.menu_book_rounded, size: 19, color: c.highPriority),
              const SizedBox(width: 9),
              Expanded(
                child: Text('ভুলের খাতা',
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                        color: c.textPrimary)),
              ),
              Text('${_bn(mistakes.length)}টি',
                  style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: c.textSecondary)),
            ],
          ),
          const SizedBox(height: 4),
          Text('যেখানে বারবার ভুল হয়, পর্যালোচনায় সেগুলো আগে আসবে।',
              style: TextStyle(fontSize: 11.5, color: c.textSecondary)),
          const SizedBox(height: 10),
          for (final m in mistakes.take(5))
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Row(
                children: [
                  Expanded(
                    child: Text(_labelOf(m.key),
                        style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: c.textPrimary)),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: c.highPriority.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text('ভুল ${_bn(m.value)} বার',
                        style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: c.highPriority)),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                          builder: (_) =>
                              MemorizePracticeScreen(itemKey: m.key)),
                    ),
                    icon: Icon(Icons.play_circle_outline_rounded,
                        size: 21, color: c.glow),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _goalCard(AppColors c) {
    final progress = MemorizePlan.goalProgress(_pool);
    final goal = MemorizePlan.goal();
    return GlassCard(
      padding: const EdgeInsets.all(14),
      borderRadius: BorderRadius.circular(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.flag_rounded, size: 19, color: c.glow),
              const SizedBox(width: 9),
              Expanded(
                child: Text('লক্ষ্য',
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                        color: c.textPrimary)),
              ),
              TextButton(
                onPressed: () => _editGoal(c),
                style: TextButton.styleFrom(
                    foregroundColor: c.glow,
                    visualDensity: VisualDensity.compact),
                child: Text(goal == null ? 'লক্ষ্য বসান' : 'বদলান',
                    style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (goal == null || progress == null)
            Text('যেমন: ৩০ দিনে ১০টা ছোট সূরা মুখস্থ। নিজের মতো বসিয়ে নিন।',
                style: TextStyle(fontSize: 12.5, color: c.textSecondary))
          else ...[
            Text(
                '${_bn(goal.days)} দিনে ${_bn(goal.count)}টা সূরা · '
                '${_bn(progress.done)}/${_bn(progress.target)} শেষ · '
                'বাকি ${_bn(progress.daysLeft)} দিন',
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: c.textPrimary)),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress.ratio,
                minHeight: 7,
                color: c.lowPriority,
                backgroundColor: c.textSecondary.withValues(alpha: 0.18),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _editGoal(AppColors c) async {
    final goal = MemorizePlan.goal();
    var count = goal?.count ?? 10;
    var days = goal?.days ?? 30;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          title: const Text('মুখস্থের লক্ষ্য',
              style: TextStyle(fontWeight: FontWeight.w900)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('কয়টা সূরা: ${_bn(count)}'),
              Slider(
                value: count.toDouble(),
                min: 1,
                max: 30,
                divisions: 29,
                onChanged: (v) => setLocal(() => count = v.round()),
              ),
              Text('কত দিনে: ${_bn(days)}'),
              Slider(
                value: days.toDouble(),
                min: 7,
                max: 180,
                divisions: 173,
                onChanged: (v) => setLocal(() => days = v.round()),
              ),
            ],
          ),
          actions: [
            if (goal != null)
              TextButton(
                onPressed: () {
                  MemorizePlan.clearGoal();
                  Navigator.of(ctx).pop(true);
                },
                child: const Text('লক্ষ্য মুছুন'),
              ),
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('বাতিল')),
            FilledButton(
              onPressed: () {
                MemorizePlan.setGoal(count: count, days: days);
                Navigator.of(ctx).pop(true);
              },
              child: const Text('বসান'),
            ),
          ],
        ),
      ),
    );
    if (saved == true && mounted) setState(() {});
  }

  static String _preview(MemItem m) {
    final t = m.transliteration.trim();
    final s = t.isNotEmpty ? t : m.bangla;
    return s.length > 60 ? '${s.substring(0, 60)}…' : s;
  }

  Widget _catalogTile(AppColors c, MemItem m) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: c.cardColor,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
                builder: (_) => MemorizePracticeScreen(itemKey: m.key)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: (m.isSurah ? c.secondary : c.primary)
                        .withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Center(
                      child: Text(m.isSurah ? '📖' : '🤲',
                          style: const TextStyle(fontSize: 18))),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(m.label,
                          style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: c.textPrimary)),
                      const SizedBox(height: 2),
                      Text(_preview(m),
                          style:
                              TextStyle(fontSize: 11, color: c.textSecondary)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () =>
                      setState(() => DeenStore.memorizationStart(m.key)),
                  style: FilledButton.styleFrom(
                    backgroundColor: c.glow,
                    foregroundColor: Colors.black,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9)),
                    textStyle: const TextStyle(
                        fontSize: 11.5, fontWeight: FontWeight.w800),
                  ),
                  child: const Text('► শুরু'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _itemCard(AppColors c, String key, MemorizationEntry e) {
    final item = _itemOf(key);
    final due = e.isDueNow;
    final surah = item != null && item.isSurah
        ? _surahs.where((s) => 'surah:${s.id}' == key).firstOrNull
        : null;
    final ayahTotal = surah?.ayahs.length ?? 0;
    final ayahDone =
        ayahTotal > 0 ? MemorizePlan.doneAyahs(key).length : 0;
    final ratio = ayahTotal > 0
        ? ayahDone / ayahTotal
        : (e.level - 1) / 4;
    final progressLabel = ayahTotal > 0
        ? 'আয়াত ${_bn(ayahDone)}/${_bn(ayahTotal)}'
        : _levelNames[e.level] ?? '';
    final lastLabel = e.lastReview.millisecondsSinceEpoch == 0
        ? 'শেষ পর্যালোচনা: —'
        : 'শেষ পর্যালোচনা: ${_whenLabel(e.lastReview)}';

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(
        padding: const EdgeInsets.all(14),
        borderRadius: BorderRadius.circular(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(item?.isSurah == true
                    ? Icons.menu_book_rounded
                    : Icons.volunteer_activism_rounded,
                    size: 18, color: c.glow),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(_labelOf(key),
                      style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w900,
                          color: c.textPrimary)),
                ),
                if (e.streak > 0)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                        color: c.mediumPriority.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(8)),
                    child: Text('🔥 ${_bn(e.streak)}',
                        style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: c.mediumPriority)),
                  ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => DeenStore.memorizationRemove(key),
                  icon: Icon(Icons.delete_outline_rounded,
                      size: 19, color: c.textSecondary),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: ratio.clamp(0.0, 1.0),
                minHeight: 6,
                color: c.glow,
                backgroundColor: c.textSecondary.withValues(alpha: 0.18),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text('$progressLabel · $lastLabel',
                      style:
                          TextStyle(fontSize: 10.5, color: c.textSecondary)),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: due
                        ? c.lowPriority.withValues(alpha: 0.22)
                        : c.glow.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    due ? '⏰ এখনি recall' : 'পরের: ${_whenLabel(e.nextReview)}',
                    style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: due ? c.lowPriority : c.glow),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            FilledButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                    builder: (_) => MemorizePracticeScreen(itemKey: key)),
              ),
              style: FilledButton.styleFrom(
                backgroundColor: c.glow,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(vertical: 10),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9)),
                textStyle: const TextStyle(
                    fontSize: 12.5, fontWeight: FontWeight.w800),
              ),
              child: Text(due ? '⏰ অনুশীলন করুন' : 'অনুশীলন'),
            ),
          ],
        ),
      ),
    );
  }
}

/// একটি আইটেমের অনুশীলন — সূরা হলে আয়াত ধরে, দুআ/একক আয়াত হলে ধাপ ১→৫।
class MemorizePracticeScreen extends StatefulWidget {
  final String itemKey;
  final String? sessionLabel;
  const MemorizePracticeScreen(
      {super.key, required this.itemKey, this.sessionLabel});

  @override
  State<MemorizePracticeScreen> createState() => _MemorizePracticeScreenState();
}

class _MemorizePracticeScreenState extends State<MemorizePracticeScreen> {
  MemItem? _item;
  SurahItem? _surah;
  List<SurahItem> _surahs = const [];
  List<MemItem> _pool = const [];
  bool _loaded = false;
  bool _reveal = false;
  bool _finished = false;
  bool _recording = false;
  bool _hasRecording = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await DeenSeed.memPool();
    List<SurahItem> surahs = const [];
    try {
      surahs = await DeenSeed.surahs();
    } catch (_) {}
    if (!mounted) return;
    final pool = all.where((m) => m.arabic.trim().isNotEmpty).toList();
    var item = pool.where((m) => m.key == widget.itemKey).firstOrNull;
    SurahItem? surah;
    if (item != null && item.isSurah) {
      surah = surahs.where((s) => 'surah:${s.id}' == item!.key).firstOrNull;
    }
    // আজকের শিক্ষার আয়াত: 'ayah:<surahIndex>:<ayahNumber>'
    if (item == null && widget.itemKey.startsWith('ayah:')) {
      final parts = widget.itemKey.split(':');
      if (parts.length == 3) {
        final s =
            surahs.where((x) => x.index.toString() == parts[1]).firstOrNull;
        final a =
            s?.ayahs.where((x) => x.n.toString() == parts[2]).firstOrNull;
        if (s != null && a != null) {
          item = MemItem(
            key: widget.itemKey,
            label: 'সূরা ${s.name} · আয়াত ${_bn(a.n)}',
            arabic: a.ar,
            bangla: a.bn,
            transliteration: a.tl,
            source: 'সূরা ${s.name} ${s.index}:${a.n}',
            isSurah: false,
          );
        }
      }
    }
    setState(() {
      _pool = pool;
      _surahs = surahs;
      _item = item;
      _surah = (surah != null && surah.ayahs.isNotEmpty) ? surah : null;
      _loaded = true;
    });
  }

  MemorizationEntry? get _entry => DeenStore.memorizationGet(widget.itemKey);

  static String _cloze(String arabic) {
    final words = arabic.split(' ');
    if (words.length < 4) return arabic;
    final idx = (words.length ~/ 2).clamp(1, words.length - 2);
    final hidden = List<String>.from(words);
    hidden[idx] = '__________';
    return hidden.join(' ');
  }

  List<MemItem> _options() {
    final d = _item;
    if (d == null) return const [];
    final others = _pool.where((o) => o.key != d.key).toList()..shuffle();
    return ([d, ...others.take(3)]..shuffle()).toList();
  }

  void _success() {
    if (_finished) return;
    final e = _entry;
    if (e == null) return;
    DeenStore.memorizationSuccess(widget.itemKey, e);
    MemorizePlan.recordSuccess(widget.itemKey);
    setState(() {
      _reveal = true;
      _finished = true;
    });
  }

  void _mistake() {
    if (_finished) return;
    final e = _entry;
    if (e == null) return;
    DeenStore.memorizationMistake(widget.itemKey, e);
    MemorizePlan.recordMistake(widget.itemKey, label: _item?.label);
    setState(() {
      _reveal = true;
      _finished = true;
    });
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
                Hive.box('memorization').listenable(),
                Hive.box('deen_meta').listenable(),
              ]),
              builder: (context, _) {
                if (!_loaded) {
                  return const Center(
                      child: CircularProgressIndicator(strokeWidth: 2.5));
                }
                final item = _item;
                if (item == null) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                          'আইটেম পাওয়া যায়নি — কনটেন্ট download করা আছে কিনা দেখুন।',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: c.textSecondary)),
                    ),
                  );
                }
                final e = _entry;
                if (e == null) return _notStarted(c, item);
                if (_surah != null) return _ayahContent(c, item, _surah!);
                return _content(c, item, e.level);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(AppColors c, String title, String trailing) {
    return Row(
      children: [
        IconButton(
          onPressed: () => Navigator.of(context).pop(),
          icon: Icon(Icons.arrow_back_rounded, color: c.textSecondary),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.sessionLabel != null)
                Text(widget.sessionLabel!,
                    style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: c.textSecondary)),
              Text(title,
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: c.glow)),
            ],
          ),
        ),
        Text(trailing,
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: c.textSecondary)),
      ],
    );
  }

  Widget _notStarted(AppColors c, MemItem item) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(item.isSurah ? '📖' : '🗂️',
                style: const TextStyle(fontSize: 44)),
            const SizedBox(height: 12),
            Text('${item.label} — মুখস্থ শুরু করা হয়নি',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary)),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: () =>
                  setState(() => DeenStore.memorizationStart(widget.itemKey)),
              icon: const Icon(Icons.play_arrow_rounded, size: 18),
              label: const Text('মুখস্থ শুরু করি',
                  style: TextStyle(fontWeight: FontWeight.w800)),
              style: FilledButton.styleFrom(
                  backgroundColor: c.glow, foregroundColor: Colors.black),
            ),
          ],
        ),
      ),
    );
  }

  // ─── আয়াত ধরে মুখস্থ (সূরা) ───

  Future<void> _listenAyah(SurahItem surah, SurahAyah ayah) async {
    final global =
        QuranStudio.globalAyahNumber(_surahs, surah.index, ayah.n);
    final ok = await TilawatPlayer.play(QuranStudio.ayahAudioUrl(global));
    if (!ok) {
      await speakArabic(ayah.ar, fallback: ayah.tl);
    }
  }

  Future<void> _toggleRecord() async {
    if (_recording) {
      final ok = await VoiceRecorder.stop();
      if (!mounted) return;
      setState(() {
        _recording = false;
        _hasRecording = ok || _hasRecording;
      });
    } else {
      final ok = await VoiceRecorder.start();
      if (!mounted) return;
      setState(() => _recording = ok);
      if (!ok) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('মাইক্রোফোন অনুমতি পাওয়া যায়নি')));
      }
    }
  }

  Widget _ayahContent(AppColors c, MemItem item, SurahItem surah) {
    final numbers = [for (final a in surah.ayahs) a.n];
    final done = MemorizePlan.doneAyahs(widget.itemKey);
    final currentN = MemorizePlan.currentAyah(widget.itemKey, numbers);
    final current =
        surah.ayahs.where((a) => a.n == currentN).firstOrNull;
    final previous = [
      for (final a in surah.ayahs)
        if (currentN != null && a.n < currentN) a,
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(c, 'আয়াত ধরে মুখস্থ · ${item.label}',
              '${_bn(done.length)}/${_bn(numbers.length)}'),
          const SizedBox(height: 10),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final a in surah.ayahs)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                  decoration: BoxDecoration(
                    color: done.contains(a.n)
                        ? c.lowPriority.withValues(alpha: 0.2)
                        : a.n == currentN
                            ? c.mediumPriority.withValues(alpha: 0.25)
                            : c.textSecondary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: a.n == currentN
                          ? c.mediumPriority
                          : Colors.transparent,
                    ),
                  ),
                  child: Text(
                    done.contains(a.n)
                        ? '✓ ${_bn(a.n)}'
                        : a.n == currentN
                            ? '${_bn(a.n)} চলছে'
                            : _bn(a.n),
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: c.textPrimary),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (current == null) ...[
            GlassCard(
              padding: const EdgeInsets.all(18),
              borderRadius: BorderRadius.circular(12),
              child: Column(
                children: [
                  Text('🌿 পুরো সূরা মুখস্থ শেষ',
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: c.textPrimary)),
                  const SizedBox(height: 6),
                  Text(
                      'পর্যালোচনার তারিখ অনুযায়ী আবার recall আসবে, যাতে ভুলে না যান।',
                      textAlign: TextAlign.center,
                      style:
                          TextStyle(fontSize: 12.5, color: c.textSecondary)),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _doneButton(c),
          ] else ...[
            GlassCard(
              padding: const EdgeInsets.all(18),
              borderRadius: BorderRadius.circular(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('আয়াত ${_bn(current.n)}',
                      style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: c.glow)),
                  const SizedBox(height: 8),
                  Text(current.ar,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                          fontFamily: kArabicFont,
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                          color: c.textPrimary,
                          height: 1.8)),
                  if (current.tl.trim().isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(current.tl,
                        style: TextStyle(
                            fontSize: 13.5,
                            height: 1.6,
                            fontWeight: FontWeight.w600,
                            color: c.textSecondary)),
                  ],
                  const SizedBox(height: 10),
                  Text(current.bn,
                      style: TextStyle(
                          fontSize: 14,
                          height: 1.6,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary)),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _listenAyah(surah, current),
                    icon: const Icon(Icons.volume_up_rounded, size: 17),
                    label: const Text('শুনুন'),
                    style: _outlineStyle(c),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _toggleRecord,
                    icon: Icon(
                        _recording
                            ? Icons.stop_circle_rounded
                            : Icons.mic_rounded,
                        size: 17),
                    label: Text(_recording ? 'থামান' : 'নিজে বলুন'),
                    style: _outlineStyle(c),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _hasRecording
                        ? () async {
                            await _listenAyah(surah, current);
                            await Future<void>.delayed(
                                const Duration(seconds: 2));
                            await VoiceRecorder.play();
                          }
                        : null,
                    icon: const Icon(Icons.compare_arrows_rounded, size: 17),
                    label: const Text('মেলান'),
                    style: _outlineStyle(c),
                  ),
                ),
              ],
            ),
            if (previous.isNotEmpty) ...[
              const SizedBox(height: 12),
              GlassCard(
                padding: const EdgeInsets.all(14),
                borderRadius: BorderRadius.circular(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                        'জোড়া লাগানো — আয়াত ${_bn(previous.first.n)}–${_bn(current.n)} একসঙ্গে বলুন',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                            color: c.mediumPriority)),
                    const SizedBox(height: 8),
                    Text(
                      [...previous, current].map((a) => a.ar).join(' ۝ '),
                      textAlign: TextAlign.right,
                      style: TextStyle(
                          fontFamily: kArabicFont,
                          fontSize: 19,
                          height: 1.8,
                          color: c.textPrimary),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: () {
                      MemorizePlan.markAyahDone(widget.itemKey, current.n);
                      MemorizePlan.recordSuccess(widget.itemKey);
                      final remaining = MemorizePlan.currentAyah(
                          widget.itemKey, numbers);
                      if (remaining == null) {
                        DeenStore.memorizationComplete(widget.itemKey);
                      } else {
                        final e = _entry;
                        if (e != null) {
                          DeenStore.memorizationSuccess(widget.itemKey, e);
                        }
                      }
                      setState(() => _hasRecording = false);
                    },
                    style: FilledButton.styleFrom(
                        backgroundColor: c.lowPriority,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(9))),
                    child: const Text('✓ মনে ছিল',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: () {
                      MemorizePlan.recordMistake(widget.itemKey,
                          label: '${item.label} · আয়াত ${_bn(current.n)}');
                      final e = _entry;
                      if (e != null) {
                        DeenStore.memorizationMistake(widget.itemKey, e);
                      }
                      setState(() {});
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                          content: Text(
                              'ভুলের খাতায় জমা হলো — পর্যালোচনায় আগে আসবে')));
                    },
                    style: FilledButton.styleFrom(
                        backgroundColor: c.mediumPriority,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(9))),
                    child: const Text('✗ ভুল ছিল',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _doneButton(c, label: 'আজকের মতো শেষ'),
          ],
        ],
      ),
    );
  }

  ButtonStyle _outlineStyle(AppColors c) => OutlinedButton.styleFrom(
        foregroundColor: c.glow,
        side: BorderSide(color: c.glow.withValues(alpha: 0.5)),
        padding: const EdgeInsets.symmetric(vertical: 11),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
      );

  Widget _doneButton(AppColors c, {String label = 'শেষ · পরেরটা'}) {
    return FilledButton(
      onPressed: () => Navigator.of(context).pop(true),
      style: FilledButton.styleFrom(
        backgroundColor: c.glow,
        foregroundColor: Colors.black,
        padding: const EdgeInsets.symmetric(vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        textStyle: const TextStyle(fontWeight: FontWeight.w900),
      ),
      child: Text(label),
    );
  }

  // ─── ধাপ ১→৫ (দুআ / একক আয়াত) ───

  Widget _content(AppColors c, MemItem item, int level) {
    final reveal = _reveal;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(c, _levelNames[level] ?? '', '${_bn(level)}/৫'),
          const SizedBox(height: 4),
          Text(item.label,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary)),
          const SizedBox(height: 14),
          GlassCard(
            padding: const EdgeInsets.all(18),
            borderRadius: BorderRadius.circular(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (level == 1 || level == 2)
                  Text(item.arabic,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                          fontFamily: kArabicFont,
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                          color: c.textPrimary,
                          height: 1.7)),
                if (level == 3)
                  Text(reveal ? item.arabic : _cloze(item.arabic),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontFamily: kArabicFont,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary,
                          height: 1.7)),
                if (level == 4)
                  Text(reveal ? item.arabic : _maskAll(item.arabic),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontFamily: kArabicFont,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary,
                          height: 1.7)),
                const SizedBox(height: 12),
                if (item.transliteration.trim().isNotEmpty &&
                    (level == 1 || level == 2 || reveal))
                  Text(item.transliteration,
                      style: TextStyle(
                          fontSize: 13.5,
                          height: 1.6,
                          fontWeight: FontWeight.w600,
                          color: c.textSecondary)),
                if (level == 4 && !reveal)
                  Text('🔒 সংখ্যা অনুযায়ী নিজে বলুন…',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 11.5,
                          fontStyle: FontStyle.italic,
                          color: c.textSecondary)),
                if (level == 2 || level == 3)
                  Text(reveal ? item.bangla : '🔒 অর্থ — উত্তর দেখুন চাপুন',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 12.5,
                          height: 1.5,
                          color: c.textSecondary)),
                if (level == 1 || level == 4 || level == 5)
                  Text(item.bangla,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 14,
                          height: 1.6,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary)),
                const SizedBox(height: 14),
                if (item.hasSource)
                  Text('📚 ${item.source}',
                      style: TextStyle(
                          fontSize: 11.5,
                          color: c.glow.withValues(alpha: 0.9))),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () =>
                      speakArabic(item.arabic, fallback: item.transliteration),
                  icon: const Icon(Icons.volume_up_rounded, size: 17),
                  label: const Text('শুনুন'),
                  style: _outlineStyle(c),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _toggleRecord,
                  icon: Icon(
                      _recording
                          ? Icons.stop_circle_rounded
                          : Icons.mic_rounded,
                      size: 17),
                  label: Text(_recording ? 'থামান' : 'নিজে বলুন'),
                  style: _outlineStyle(c),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed:
                      _hasRecording ? () => VoiceRecorder.play() : null,
                  icon: const Icon(Icons.play_arrow_rounded, size: 17),
                  label: const Text('মেলান'),
                  style: _outlineStyle(c),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (level >= 2 && level <= 4 && !reveal)
            OutlinedButton.icon(
              onPressed: () => setState(() => _reveal = true),
              icon: const Icon(Icons.visibility_rounded, size: 17),
              label: Text(level == 4 ? 'আরবি দেখুন' : 'উত্তর দেখুন'),
              style: OutlinedButton.styleFrom(
                foregroundColor: c.glow,
                side: BorderSide(color: c.glow.withValues(alpha: 0.5)),
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9)),
              ),
            ),
          if (level >= 2 && level <= 4 && reveal && !_finished) ...[
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: _success,
                    style: FilledButton.styleFrom(
                        backgroundColor: c.lowPriority,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(9))),
                    child: const Text('✓ মনে ছিল',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: _mistake,
                    style: FilledButton.styleFrom(
                        backgroundColor: c.mediumPriority,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(9))),
                    child: const Text('✗ ভুল ছিল',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
          ],
          if (level == 1 && !_finished) ...[
            FilledButton(
              onPressed: _success,
              style: FilledButton.styleFrom(
                  backgroundColor: c.glow,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9))),
              child: const Text('✓ পুরোটা পড়েছি, পরের ধাপে যাই',
                  style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
          if (level == 5 && !_finished) ...[
            for (final d in _options())
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: OutlinedButton(
                  onPressed: () {
                    if (d.key == item.key) {
                      _success();
                    } else {
                      _mistake();
                    }
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: c.textPrimary,
                    side: BorderSide(
                        color: c.textSecondary.withValues(alpha: 0.35)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9)),
                    textStyle: const TextStyle(fontSize: 13),
                  ),
                  child: Text('${d.arabic.split(' ').take(4).join(' ')}…',
                      textAlign: TextAlign.center),
                ),
              ),
          ],
          if (_finished) ...[
            Text(
              'পরের পর্যালোচনা: ${_whenLabel(_entry?.nextReview ?? DateTime.now())}।\nভুলে গেলে লজ্জা নয় — এটাই স্বাভাবিক পদ্ধতি।',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 11.5, height: 1.5, color: c.textSecondary),
            ),
            const SizedBox(height: 12),
            _doneButton(c),
          ],
        ],
      ),
    );
  }

  static String _maskAll(String arabic) =>
      arabic.split(' ').map((w) => '·' * w.length).join(' ');
}
