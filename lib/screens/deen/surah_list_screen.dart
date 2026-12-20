import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/creator_studio_screen.dart';
import 'package:lifeos/screens/deen/surah_reader_screen.dart';
import 'package:lifeos/services/deen_seed.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/quran_studio_service.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/moon_background.dart';
import 'package:lifeos/widgets/quran_cards.dart';

/// 📖 কুরআন — সূরা/পারা/বুকমার্ক/প্রিয়, চালিয়ে যান, খতম ও streak।
class SurahListScreen extends StatefulWidget {
  const SurahListScreen({super.key});

  @override
  State<SurahListScreen> createState() => _SurahListScreenState();
}

class _SurahListScreenState extends State<SurahListScreen> {
  List<SurahItem>? _surahs;
  final _search = TextEditingController();
  String _query = '';
  int _tab = 0; // 0 সূরা, 1 পারা, 2 বুকমার্ক, 3 প্রিয়
  int _juz = 1;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    // শুধু metadata — তালিকা খুলতে পুরো কুরআন decode নয়।
    final list = await DeenSeed.surahIndex();
    if (!mounted) return;
    setState(() => _surahs = list);
  }

  List<SurahItem> get _filtered {
    final all = _surahs ?? const <SurahItem>[];
    var list = switch (_tab) {
      1 => all.where((s) => QuranStudio.surahInJuz(s, _juz)).toList(),
      3 =>
        all
            .where((s) => QuranStudio.favoriteSurahs().contains(s.index))
            .toList(),
      _ => all,
    };
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return list;
    final qNum = int.tryParse(
      q.replaceAll(RegExp(r'[^০-৯0-9]'), '').split('').map((ch) {
        const bn = '০১২৩৪৫৬৭৮৯';
        final i = bn.indexOf(ch);
        return i >= 0 ? '$i' : ch;
      }).join(),
    );
    return [
      for (final s in list)
        if (s.name.toLowerCase().contains(q) ||
            s.nameMeaning.toLowerCase().contains(q) ||
            s.arabicName.contains(q) ||
            s.revelation.toLowerCase().contains(q) ||
            s.index.toString() == q ||
            (q.contains('পারা') &&
                qNum != null &&
                QuranStudio.surahInJuz(s, qNum)))
          s,
    ];
  }

  void _open(SurahItem s, {int? ayah}) {
    // পাঠ reader নিজে একটা সূরা load করে (repo → fallback)।
    DeenSeed.prefetchSurah(s.index);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SurahReaderScreen(surah: s, initialAyah: ayah),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final surahs = _surahs;
    return AppBackground(
      child: Stack(
        children: [
          const MoonBackground(),
          SafeArea(
            child: surahs == null
                ? const Center(
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  )
                : ListenableBuilder(
                    listenable: Listenable.merge([
                      Hive.box('deen_arabic').listenable(),
                      Hive.box('deen_meta').listenable(),
                    ]),
                    builder: (context, _) => _body(c, surahs),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _body(AppColors c, List<SurahItem> surahs) {
    final reads = DeenStore.quranReads();
    final last = QuranStudio.lastRead;
    final lastAyah = (last?['ayah'] as num?)?.toInt() ?? 1;
    final lastSurah = last == null
        ? null
        : surahs.where((s) => s.index == last['surah']).firstOrNull;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'আল-কুরআন',
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w900,
                      color: c.textPrimary,
                    ),
                  ),
                  Text(
                    '১১৪ সূরা · ৩০ পারা · streak ${QuranStudio.bnNum(QuranStudio.streak())} দিন',
                    style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Creator Studio',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const CreatorStudioScreen()),
              ),
              icon: Icon(Icons.video_library_rounded, color: c.glow),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (lastSurah != null) ...[
          QuranCard(
            decor: '🌸',
            borderColor: c.glow.withValues(alpha: 0.55),
            onTap: () => _open(lastSurah, ayah: lastAyah),
            child: Row(
              children: [
                Icon(Icons.menu_book_rounded, color: c.glow, size: 22),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'চালিয়ে যান — সূরা ${lastSurah.name}',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: c.textPrimary,
                        ),
                      ),
                      Text(
                        'আয়াত ${QuranStudio.bnNum(lastAyah)} থেকে',
                        style: TextStyle(fontSize: 11, color: c.textSecondary),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: c.textSecondary),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        _khatmCard(c, reads.length),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            color: c.cardColor.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: c.textSecondary.withValues(alpha: 0.18)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: TextField(
            controller: _search,
            onChanged: (v) => setState(() => _query = v),
            style: TextStyle(fontSize: 13.5, color: c.textPrimary),
            decoration: InputDecoration(
              hintText: 'সূরা খুঁজুন — নাম, নম্বর বা পারা ১৫',
              hintStyle: TextStyle(fontSize: 12.5, color: c.textSecondary),
              border: InputBorder.none,
              isDense: true,
              prefixIcon: Icon(
                Icons.search_rounded,
                size: 20,
                color: c.textSecondary,
              ),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      icon: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: c.textSecondary,
                      ),
                      onPressed: () {
                        _search.clear();
                        setState(() => _query = '');
                      },
                    ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 7,
          children: [
            for (final (i, label) in const [
              (0, 'সূরা'),
              (1, 'পারা'),
              (2, '⭐ আয়াত'),
              (3, '⭐ প্রিয়'),
            ])
              ChoiceChip(
                label: Text(label),
                selected: _tab == i,
                onSelected: (_) => setState(() => _tab = i),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
        if (_tab == 1) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var j = 1; j <= 30; j++)
                ChoiceChip(
                  label: Text(QuranStudio.bnNum(j)),
                  selected: _juz == j,
                  onSelected: (_) => setState(() => _juz = j),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        if (_tab == 2)
          ..._bookmarkTiles(c, surahs)
        else if (_filtered.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 26),
            child: Center(
              child: Text(
                _tab == 3
                    ? 'প্রিয় সূরা নেই — কার্ড চেপে ধরে ⭐ দিন'
                    : 'কিছু পাওয়া যায়নি',
                style: TextStyle(fontSize: 12.5, color: c.textSecondary),
              ),
            ),
          )
        else
          for (final s in _filtered) _tile(c, s, reads),
      ],
    );
  }

  Widget _khatmCard(AppColors c, int readCount) {
    final days = QuranStudio.khatmDays;
    final plan = QuranStudio.khatmPlan(days: days, alreadyRead: readCount);
    final pct = (readCount * 100 / QuranStudio.totalAyahs).clamp(0, 100);
    return QuranCard(
      decor: '🦋',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.flag_rounded, color: c.glow, size: 19),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  'খতম পরিকল্পনা — ${QuranStudio.bnNum(days)} দিনে',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
              ),
              PopupMenuButton<int>(
                tooltip: 'দিন বেছে নিন',
                onSelected: (d) => setState(() => QuranStudio.saveKhatmDays(d)),
                itemBuilder: (_) => [
                  for (final d in [7, 15, 30, 60, 90, 180, 365])
                    PopupMenuItem(
                      value: d,
                      child: Text('${QuranStudio.bnNum(d)} দিন'),
                    ),
                ],
                child: Icon(
                  Icons.tune_rounded,
                  size: 18,
                  color: c.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'প্রতিদিন ${QuranStudio.bnNum(plan.perDay)} আয়াত · প্রায় ${QuranStudio.bnNum(plan.pagesPerDay)} পৃষ্ঠা · শেষ ${QuranStudio.bnNum(plan.endDate.day)}/${QuranStudio.bnNum(plan.endDate.month)}/${QuranStudio.bnNum(plan.endDate.year)}',
            style: TextStyle(fontSize: 11.5, color: c.textSecondary),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: pct / 100,
              minHeight: 6,
              backgroundColor: c.textSecondary.withValues(alpha: 0.15),
              valueColor: AlwaysStoppedAnimation(c.lowPriority),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'পড়া শেষ ${QuranStudio.bnNum(pct.toStringAsFixed(1))}% (${QuranStudio.bnNum(readCount)}/${QuranStudio.bnNum(QuranStudio.totalAyahs)})',
            style: TextStyle(fontSize: 10.5, color: c.textSecondary),
          ),
        ],
      ),
    );
  }

  List<Widget> _bookmarkTiles(AppColors c, List<SurahItem> surahs) {
    final marks = QuranStudio.ayahBookmarks().toList()..sort();
    if (marks.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.only(top: 26),
          child: Center(
            child: Text(
              '⭐ আয়াত নেই — আয়াত কার্ডে ⭐ চাপুন',
              style: TextStyle(fontSize: 12.5, color: c.textSecondary),
            ),
          ),
        ),
      ];
    }
    return [
      for (final m in marks)
        Builder(
          builder: (context) {
            final parts = m.split(':');
            final sIdx = int.tryParse(parts.first) ?? 0;
            final aIdx = parts.length > 1 ? int.tryParse(parts[1]) ?? 1 : 1;
            final s = surahs.where((x) => x.index == sIdx).firstOrNull;
            if (s == null) return const SizedBox.shrink();
            final ayah = s.ayahs.where((a) => a.n == aIdx).firstOrNull;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: QuranCard(
                decor: '🌿',
                onTap: () => _open(s, ayah: aIdx),
                child: Row(
                  children: [
                    DiamondNumber(number: aIdx, color: c.glow, size: 34),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'সূরা ${s.name} · আয়াত ${QuranStudio.bnNum(aIdx)}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: c.textPrimary,
                            ),
                          ),
                          Text(
                            ayah?.bn ?? 'চাপ দিলে এই আয়াতে খুলবে',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.star_rounded,
                        color: c.mediumPriority,
                        size: 19,
                      ),
                      onPressed: () => setState(
                        () => QuranStudio.toggleAyahBookmark(sIdx, aIdx),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
    ];
  }

  Widget _tile(AppColors c, SurahItem s, Set<String> reads) {
    final total = s.ayahCount;
    final done = reads.where((r) => r.startsWith('read:${s.index}:')).length;
    final fav = QuranStudio.favoriteSurahs().contains(s.index);
    final hint = QuranStudio.specialHint(s.index);
    final decors = ['🌸', '🦋', '🌿', '🕊️'];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GestureDetector(
        onLongPress: () =>
            setState(() => QuranStudio.toggleFavoriteSurah(s.index)),
        child: QuranCard(
          decor: decors[s.index % decors.length],
          onTap: () => _open(s),
          child: Row(
            children: [
              DiamondNumber(number: s.index, color: c.glow),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            s.name,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: c.textPrimary,
                            ),
                          ),
                        ),
                        if (fav) ...[
                          const SizedBox(width: 5),
                          Icon(
                            Icons.star_rounded,
                            size: 15,
                            color: c.mediumPriority,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${s.revelation} · ${QuranStudio.bnNum(s.ayahCount)} আয়াত · ${QuranStudio.juzLabel(s)}${hint != null ? ' · $hint' : ''}',
                      style: TextStyle(fontSize: 11, color: c.textSecondary),
                    ),
                    if (done > 0 && total > 0) ...[
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: done / total,
                          minHeight: 4,
                          backgroundColor: c.textSecondary.withValues(
                            alpha: 0.15,
                          ),
                          valueColor: AlwaysStoppedAnimation(c.lowPriority),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                s.arabicName,
                style: TextStyle(
                  fontFamily: DeenStore.arabicFont,
                  fontSize: 18,
                  color: c.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
