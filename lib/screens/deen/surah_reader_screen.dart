import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/creator_studio_screen.dart';
import 'package:lifeos/screens/deen/dua_word_sheet.dart';
import 'package:lifeos/services/arabic_quran_text.dart';
import 'package:lifeos/services/deen_seed.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/quran_studio_service.dart';
import 'package:lifeos/services/review_scheduler.dart';
import 'package:lifeos/services/syllabus_library.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/moon_background.dart';
import 'package:lifeos/widgets/note_chooser_sheet.dart';
import 'package:lifeos/widgets/quran_cards.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

const _basmalaAr = 'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ';
const _basmalaBn = 'পরম করুণাময় অসীম দয়ালু আল্লাহর নামে';

/// 📖 সূরা পড়ার পর্দা — আয়াত কার্ড, তিলাওয়াত, মুখস্থ মোড, AI বিস্তারিত।
class SurahReaderScreen extends StatefulWidget {
  final SurahItem surah;
  final int? initialAyah;
  const SurahReaderScreen({super.key, required this.surah, this.initialAyah});

  @override
  State<SurahReaderScreen> createState() => _SurahReaderScreenState();
}

class _SurahReaderScreenState extends State<SurahReaderScreen> {
  final _scroll = ScrollController();
  List<SurahItem>? _all;
  late int _index;
  double _arabicSize = 25;
  bool _showMeaning = true;
  bool _showTranslit = true;
  bool _wordByWord = false;
  bool _memorizeMode = false;
  final Set<int> _revealed = {};
  int? _playingAyah;
  bool _playingAll = false;
  bool _searchOpen = false;
  final _searchCtrl = TextEditingController();
  String _query = '';
  int? _highlightAyah;
  Timer? _highlightTimer;
  final Map<int, GlobalKey> _ayahKeys = {};
  int _builtMin = 1 << 30;
  int _builtMax = -1;

  SurahItem get _surah =>
      (_all != null && _index < _all!.length) ? _all![_index] : widget.surah;

  @override
  void initState() {
    super.initState();
    _index = (widget.surah.index - 1).clamp(0, 113);
    TilawatPlayer.onCompleted(_onAudioCompleted);
    _load();
  }

  @override
  void dispose() {
    _playingAll = false;
    TilawatPlayer.stop();
    _highlightTimer?.cancel();
    _searchCtrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final all = await DeenSeed.surahs();
    if (!mounted) return;
    setState(() {
      _all = all;
      final i = all.indexWhere((s) => s.index == widget.surah.index);
      _index = i < 0 ? 0 : i;
    });
    final target = widget.initialAyah;
    if (target != null && target > 1) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scrollToAyah(target, highlight: true);
      });
    }
  }

  void _jumpSurah(int i) {
    final all = _all;
    if (all == null || i < 0 || i >= all.length) return;
    _stopAudio();
    setState(() {
      _index = i;
      _revealed.clear();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  // ─── তিলাওয়াত ────────────────────────────────────────────────────────
  Future<void> _playAyah(SurahAyah a, {bool all = false}) async {
    final allSurahs = _all;
    if (allSurahs == null) return;
    setState(() {
      _playingAyah = a.n;
      _playingAll = all;
    });
    QuranStudio.saveLastRead(_surah.index, a.n);
    final global = QuranStudio.globalAyahNumber(allSurahs, _surah.index, a.n);
    final ok = await TilawatPlayer.play(QuranStudio.ayahAudioUrl(global));
    if (!ok && mounted) {
      setState(() {
        _playingAyah = null;
        _playingAll = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'তিলাওয়াত চালানো যায়নি — ইন্টারনেট আছে কিনা দেখুন (প্রথমবার download হয়, পরে cache থেকে চলবে)',
          ),
        ),
      );
    }
  }

  void _onAudioCompleted() {
    if (!mounted) return;
    final current = _playingAyah;
    if (_playingAll && current != null) {
      final next = _surah.ayahs.where((a) => a.n == current + 1).firstOrNull;
      if (next != null) {
        _playAyah(next, all: true);
        return;
      }
    }
    setState(() {
      _playingAyah = null;
      _playingAll = false;
    });
  }

  void _stopAudio() {
    _playingAll = false;
    TilawatPlayer.stop();
    if (mounted) setState(() => _playingAyah = null);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final s = _surah;
    return AppBackground(
      child: Stack(
        children: [
          const MoonBackground(),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 6, 8, 0),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(
                          Icons.arrow_back_rounded,
                          color: c.textSecondary,
                        ),
                      ),
                      Expanded(
                        child: Column(
                          children: [
                            Text(
                              'সূরা ${s.name}',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                                color: c.textPrimary,
                              ),
                            ),
                            Text(
                              '${s.revelation} · ${QuranStudio.bnNum(s.ayahCount)} আয়াত · ${QuranStudio.juzLabel(s)}',
                              style: TextStyle(
                                fontSize: 11,
                                color: c.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'আয়াত খোঁজা',
                        onPressed: () => setState(() {
                          _searchOpen = !_searchOpen;
                          if (!_searchOpen) {
                            _searchCtrl.clear();
                            _query = '';
                          }
                        }),
                        icon: Icon(
                          _searchOpen
                              ? Icons.search_off_rounded
                              : Icons.search_rounded,
                          color: _searchOpen ? c.glow : c.textSecondary,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Creator Studio',
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => CreatorStudioScreen(surah: s),
                          ),
                        ),
                        icon: Icon(Icons.video_library_rounded, color: c.glow),
                      ),
                    ],
                  ),
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: _searchOpen
                      ? _searchBar(c, s)
                      : const SizedBox(width: double.infinity),
                ),
                _controls(c, s),
                Expanded(child: _ayahList(c, s)),
                _bottomBar(c, s),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _controls(AppColors c, SurahItem s) {
    Widget chip(String label, bool on, VoidCallback tap) => Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(label, style: const TextStyle(fontSize: 11)),
        selected: on,
        onSelected: (_) => tap(),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        visualDensity: VisualDensity.compact,
      ),
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Row(
        children: [
          chip(_playingAll ? '⏹ থামান' : '▶ তিলাওয়াত', _playingAll, () {
            if (_playingAll) {
              _stopAudio();
            } else if (s.ayahs.isNotEmpty) {
              _playAyah(s.ayahs.first, all: true);
            }
          }),
          chip(
            'মুখস্থ মোড',
            _memorizeMode,
            () => setState(() {
              _memorizeMode = !_memorizeMode;
              _revealed.clear();
            }),
          ),
          chip(
            'অর্থ',
            _showMeaning,
            () => setState(() => _showMeaning = !_showMeaning),
          ),
          chip(
            'উচ্চারণ',
            _showTranslit,
            () => setState(() => _showTranslit = !_showTranslit),
          ),
          chip(
            'শব্দে শব্দে',
            _wordByWord,
            () => setState(() => _wordByWord = !_wordByWord),
          ),
          IconButton(
            tooltip: 'আরবি ছোট',
            visualDensity: VisualDensity.compact,
            onPressed: () =>
                setState(() => _arabicSize = (_arabicSize - 2).clamp(17, 40)),
            icon: Icon(
              Icons.text_decrease_rounded,
              size: 19,
              color: c.textSecondary,
            ),
          ),
          IconButton(
            tooltip: 'আরবি বড়',
            visualDensity: VisualDensity.compact,
            onPressed: () =>
                setState(() => _arabicSize = (_arabicSize + 2).clamp(17, 40)),
            icon: Icon(
              Icons.text_increase_rounded,
              size: 19,
              color: c.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _bottomBar(AppColors c, SurahItem s) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => _jumpSurah(_index - 1),
              icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 15),
              label: const Text('আগের সূরা'),
              style: OutlinedButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              '${QuranStudio.bnNum(s.index)} / ১১৪',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: c.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => _jumpSurah(_index + 1),
              icon: const Icon(Icons.arrow_forward_ios_rounded, size: 15),
              label: const Text('পরের সূরা'),
              style: OutlinedButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _ayahList(AppColors c, SurahItem s) {
    if (s.ayahs.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          QuranCard(
            child: Text(
              s.arabic.isNotEmpty ? s.arabic : 'এই সূরার পাঠ এখনো যোগ হয়নি।',
              textDirection: TextDirection.rtl,
              style: TextStyle(
                fontFamily: DeenStore.arabicFont,
                fontSize: _arabicSize,
                height: 1.9,
                color: c.textPrimary,
              ),
            ),
          ),
        ],
      );
    }
    return ListenableBuilder(
      listenable: Hive.box('deen_arabic').listenable(),
      builder: (context, _) {
        final reads = DeenStore.quranReads();
        final mems = DeenStore.quranMems();
        final bookmarks = QuranStudio.ayahBookmarks();
        return ListView.separated(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          itemCount: s.ayahs.length + 1,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, i) {
            if (i == 0) {
              if (s.index == 1 || s.index == 9) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Column(
                  children: [
                    Text(
                      _basmalaAr,
                      textDirection: TextDirection.rtl,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: DeenStore.arabicFont,
                        fontSize: 23,
                        height: 1.9,
                        color: c.glow,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      _basmalaBn,
                      style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                    ),
                  ],
                ),
              );
            }
            final a = s.ayahs[i - 1];
            // শিবির রিপোর্টে পড়া আয়াত নিজে যোগ (দিনে একবারই গোনা)।
            unawaited(ReportAutoAdd.quranAyahSeen(s.index, a.n));
            if (a.n < _builtMin) _builtMin = a.n;
            if (a.n > _builtMax) _builtMax = a.n;
            return KeyedSubtree(
              key: _ayahKeys.putIfAbsent(a.n, () => GlobalKey()),
              child: _ayahCard(c, s, a, reads, mems, bookmarks),
            );
          },
        );
      },
    );
  }

  Widget _ayahCard(
    AppColors c,
    SurahItem s,
    SurahAyah a,
    Set<String> reads,
    Set<String> mems,
    Set<String> bookmarks,
  ) {
    final read = reads.contains('read:${s.index}:${a.n}');
    final mem = mems.contains('mem:${s.index}:${a.n}');
    final marked = bookmarks.contains('${s.index}:${a.n}');
    final playing = _playingAyah == a.n;
    final hidden = _memorizeMode && !_revealed.contains(a.n);
    final decors = ['🌸', '🦋', '🌿', '🕊️'];
    return QuranCard(
      decor: decors[a.n % decors.length],
      borderColor: (playing || _highlightAyah == a.n) ? c.glow : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              DiamondNumber(number: a.n, color: c.glow, size: 32),
              const Spacer(),
              IconButton(
                tooltip: 'বুকমার্ক',
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(
                  () => QuranStudio.toggleAyahBookmark(s.index, a.n),
                ),
                icon: Icon(
                  marked
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                  size: 19,
                  color: marked ? c.glow : c.textSecondary,
                ),
              ),
              IconButton(
                tooltip: playing ? 'থামান' : 'তিলাওয়াত শুনুন',
                visualDensity: VisualDensity.compact,
                onPressed: () => playing ? _stopAudio() : _playAyah(a),
                icon: Icon(
                  playing
                      ? Icons.stop_circle_rounded
                      : Icons.play_circle_outline_rounded,
                  size: 20,
                  color: playing ? c.glow : c.textSecondary,
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'আরও',
                icon: Icon(
                  Icons.more_horiz_rounded,
                  size: 19,
                  color: c.textSecondary,
                ),
                onSelected: (v) => _ayahAction(v, s, a),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'copy', child: Text('Copy')),
                  PopupMenuItem(value: 'share', child: Text('Share')),
                  PopupMenuItem(
                    value: 'image',
                    child: Text('আয়াতের ছবি বানান'),
                  ),
                  PopupMenuItem(value: 'memorize', child: Text('মুখস্থে যোগ')),
                  PopupMenuItem(
                    value: 'creator',
                    child: Text('Creator Studio-তে নিন'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (hidden)
            InkWell(
              onTap: () => setState(() => _revealed.add(a.n)),
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 22),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.textSecondary.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  children: [
                    Icon(Icons.visibility_off_rounded, color: c.textSecondary),
                    const SizedBox(height: 6),
                    Text(
                      'মনে করে বলুন, তারপর চাপ দিয়ে দেখুন',
                      style: TextStyle(fontSize: 12, color: c.textSecondary),
                    ),
                    if (a.tl.isNotEmpty)
                      Text(
                        'ইঙ্গিত: ${a.tl.split(' ').take(2).join(' ')}…',
                        style: TextStyle(fontSize: 11, color: c.glow),
                      ),
                  ],
                ),
              ),
            )
          else ...[
            if (_wordByWord)
              DuaTappableArabic(text: a.ar, fontSize: _arabicSize - 2)
            else
              Text(
                a.ar,
                textDirection: TextDirection.rtl,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontFamily: DeenStore.arabicFont,
                  fontSize: _arabicSize,
                  height: 1.95,
                  fontWeight: FontWeight.w700,
                  color: c.textPrimary,
                ),
              ),
            if (_showTranslit && a.tl.isNotEmpty) ...[
              const SizedBox(height: 7),
              Text(
                a.tl,
                style: TextStyle(fontSize: 12.5, height: 1.65, color: c.glow),
              ),
            ],
            if (_showMeaning && a.bn.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: c.textSecondary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  a.bn,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.65,
                    color: c.textPrimary,
                  ),
                ),
              ),
            ],
          ],
          const SizedBox(height: 9),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _miniChip(c, read ? 'পড়া শেষ ✓' : 'পড়া শেষ', read, () {
                if (read) {
                  DeenStore.arabicUnmark('read:${s.index}:${a.n}');
                } else {
                  DeenStore.arabicMark('read:${s.index}:${a.n}');
                  QuranStudio.saveLastRead(s.index, a.n);
                }
                setState(() {});
              }),
              _miniChip(c, mem ? 'মুখস্থ ✓' : 'মুখস্থ', mem, () {
                if (mem) {
                  DeenStore.quranMemUnmark('mem:${s.index}:${a.n}');
                } else {
                  DeenStore.quranMemMark('mem:${s.index}:${a.n}');
                  ReviewScheduler.seed('quran:${s.index}:${a.n}');
                }
                setState(() {});
              }),
              _miniChip(c, '✨ AI বিস্তারিত', false, () => _aiDetailSheet(s, a)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _miniChip(AppColors c, String label, bool on, VoidCallback tap) {
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 11)),
      selected: on,
      onSelected: (_) => tap(),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      visualDensity: VisualDensity.compact,
    );
  }

  Future<void> _ayahAction(String v, SurahItem s, SurahAyah a) async {
    final text = '${a.ar}\n${a.bn}\n— সূরা ${s.name} ${s.index}:${a.n}';
    switch (v) {
      case 'copy':
        await Clipboard.setData(ClipboardData(text: text));
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('Copy হয়েছে')));
        }
      case 'share':
        await SharePlus.instance.share(ShareParams(text: text));
      case 'memorize':
        DeenStore.quranMemMark('mem:${s.index}:${a.n}');
        ReviewScheduler.seed('quran:${s.index}:${a.n}');
        setState(() {});
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('মুখস্থ তালিকায় যোগ হয়েছে, review-তেও আসবে'),
            ),
          );
        }
      case 'image':
        await _imageSheet(s, a);
      case 'creator':
        if (mounted) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => CreatorStudioScreen(surah: s, ayah: a),
            ),
          );
        }
    }
  }

  Future<void> _imageSheet(SurahItem s, SurahAyah a) async {
    final key = GlobalKey();
    var palette = 0;
    const palettes = [
      (Color(0xFF14532D), Color(0xFF0A2E22)),
      (Color(0xFF1E2A5A), Color(0xFF141D42)),
      (Color(0xFF5B2A86), Color(0xFF3B1D5E)),
      (Color(0xFF86392A), Color(0xFF5E2A1D)),
    ];
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RepaintBoundary(
                key: key,
                child: AyahImageCard(
                  arabic: a.ar,
                  meaning: a.bn,
                  reference:
                      'সূরা ${s.name} ${QuranStudio.bnNum(s.index)}:${QuranStudio.bnNum(a.n)}',
                  channel: QuranStudio.channelName,
                  bgA: palettes[palette].$1,
                  bgB: palettes[palette].$2,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < palettes.length; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: InkWell(
                        onTap: () => setSheet(() => palette = i),
                        child: CircleAvatar(
                          radius: 15,
                          backgroundColor: palettes[i].$1,
                          child: palette == i
                              ? const Icon(
                                  Icons.check,
                                  size: 15,
                                  color: Colors.white,
                                )
                              : null,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final bytes = await capturePng(key);
                        if (bytes == null) return;
                        final dir = await getApplicationDocumentsDirectory();
                        final file = File(
                          '${dir.path}/ayah-${s.index}-${a.n}.png',
                        );
                        await file.writeAsBytes(bytes);
                        if (ctx.mounted) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            SnackBar(
                              content: Text('ছবি save হয়েছে: ${file.path}'),
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.save_alt_rounded, size: 17),
                      label: const Text('Save'),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () async {
                        final bytes = await capturePng(key);
                        if (bytes == null) return;
                        final dir = await getTemporaryDirectory();
                        final file = File(
                          '${dir.path}/ayah-${s.index}-${a.n}.png',
                        );
                        await file.writeAsBytes(bytes);
                        await SharePlus.instance.share(
                          ShareParams(files: [XFile(file.path)]),
                        );
                      },
                      icon: const Icon(Icons.share_rounded, size: 17),
                      label: const Text('Share'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _aiDetailSheet(SurahItem s, SurahAyah a) async {
    final c = AppTheme.of(context);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        maxChildSize: 0.94,
        builder: (ctx, scroll) => FutureBuilder<Map<String, dynamic>?>(
          future: QuranStudio.aiDetail(surah: s, ayah: a),
          builder: (ctx, snap) {
            final d = snap.data;
            return ListView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
              children: [
                Text(
                  '✨ AI বিস্তারিত — সূরা ${s.name} ${QuranStudio.bnNum(s.index)}:${QuranStudio.bnNum(a.n)}',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  a.ar,
                  textDirection: TextDirection.rtl,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontFamily: DeenStore.arabicFont,
                    fontSize: 22,
                    height: 1.9,
                    color: c.textPrimary,
                  ),
                ),
                Text(
                  a.bn,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.65,
                    color: c.textSecondary,
                  ),
                ),
                const SizedBox(height: 14),
                if (snap.connectionState != ConnectionState.done)
                  const Center(
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  )
                else if (d == null)
                  Text(
                    'AI বিস্তারিত আনা যায়নি — AI চালু আছে কিনা ও ইন্টারনেট দেখুন। আগে save করা থাকলে offline-এও দেখা যেত।',
                    style: TextStyle(fontSize: 12.5, color: c.textSecondary),
                  )
                else ...[
                  _detailSection(c, 'প্রসঙ্গ ও পটভূমি', d['context']),
                  _detailSection(c, 'কাহিনি', d['story']),
                  _detailSection(c, 'সহজ ব্যাখ্যা', d['explanation']),
                  if (d['relatedAyahs'] is List &&
                      (d['relatedAyahs'] as List).isNotEmpty) ...[
                    Text(
                      'সম্পর্কিত আয়াত',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                        color: c.glow,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final r
                            in (d['relatedAyahs'] as List).whereType<Map>())
                          ActionChip(
                            label: Text(
                              '${QuranStudio.bnNum(r['surah'] ?? '')}:${QuranStudio.bnNum(r['ayah'] ?? '')}',
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                            onPressed: () {
                              final rs = (r['surah'] as num?)?.toInt();
                              final ra = (r['ayah'] as num?)?.toInt();
                              final target = _all
                                  ?.where((x) => x.index == rs)
                                  .firstOrNull;
                              if (target != null && ctx.mounted) {
                                Navigator.of(ctx).pop();
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => SurahReaderScreen(
                                      surah: target,
                                      initialAyah: ra,
                                    ),
                                  ),
                                );
                              }
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],
                  _detailSection(c, 'সম্পর্কিত হাদিস', d['relatedHadith']),
                  _detailSection(c, 'আজকের আমল', d['amal']),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            QuranStudio.saveDetail({
                              'surah': s.index,
                              'ayah': a.n,
                              'surahName': s.name,
                              'arabic': a.ar,
                              'meaning': a.bn,
                              'detail': d,
                              'at': DateTime.now().toIso8601String(),
                            });
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Save হয়েছে — offline-এও দেখা যাবে',
                                ),
                              ),
                            );
                          },
                          icon: const Icon(
                            Icons.bookmark_add_rounded,
                            size: 17,
                          ),
                          label: const Text('Save করে রাখুন'),
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final dest = await NoteChooser.pick(ctx);
                            if (dest == null) return;
                            NoteChooser.appendTo(
                              noteId: dest['id'] as String?,
                              title: dest['title'] as String?,
                              block:
                                  '# ✨ সূরা ${s.name} ${s.index}:${a.n}\n${a.ar}\n${a.bn}\n\n${d['explanation'] ?? ''}\n\nআমল: ${d['amal'] ?? ''}',
                            );
                            if (ctx.mounted) {
                              ScaffoldMessenger.of(ctx).showSnackBar(
                                const SnackBar(
                                  content: Text('নোটে save হয়েছে'),
                                ),
                              );
                            }
                          },
                          icon: const Icon(Icons.note_add_rounded, size: 17),
                          label: const Text('নোটে রাখুন'),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 14),
                Text(
                  '⚠️ AI তৈরি ব্যাখ্যা — যাচাই করে নিন। মূল আরবি ও অর্থ অ্যাপের যাচাই করা data থেকে।',
                  style: TextStyle(fontSize: 11, color: c.mediumPriority),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _detailSection(AppColors c, String title, Object? body) {
    final text = body?.toString().trim() ?? '';
    if (text.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w900,
              color: c.glow,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            text,
            style: TextStyle(fontSize: 13, height: 1.7, color: c.textPrimary),
          ),
        ],
      ),
    );
  }

  // ─── আয়াত খোঁজা (ক+গ): নম্বর বা শব্দ, একই পর্দায় ─────────────────────
  static String _toEnDigits(String v) {
    const bn = '০১২৩৪৫৬৭৮৯';
    return v.split('').map((ch) {
      final i = bn.indexOf(ch);
      return i < 0 ? ch : '$i';
    }).join();
  }

  int? get _queryAyahNumber {
    final q = _toEnDigits(_query.trim());
    if (q.isEmpty || !RegExp(r'^\d+$').hasMatch(q)) return null;
    final n = int.parse(q);
    return (n >= 1 && n <= _surah.ayahs.length) ? n : null;
  }

  List<SurahAyah> _searchResults(SurahItem s) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty || _queryAyahNumber != null) return const [];
    final qAr = q.replaceAll(arMarks, '');
    return [
      for (final a in s.ayahs)
        if (a.bn.toLowerCase().contains(q) ||
            a.tl.toLowerCase().contains(q) ||
            a.ar.contains(q) ||
            (qAr.isNotEmpty && a.ar.replaceAll(arMarks, '').contains(qAr)))
          a,
    ].take(30).toList();
  }

  String _snippet(SurahAyah a) {
    final q = _query.trim().toLowerCase();
    for (final text in [a.bn, a.tl]) {
      final i = text.toLowerCase().indexOf(q);
      if (i >= 0) {
        final start = (i - 28).clamp(0, text.length);
        final end = (i + q.length + 42).clamp(0, text.length);
        return '${start > 0 ? '…' : ''}${text.substring(start, end)}${end < text.length ? '…' : ''}';
      }
    }
    return a.bn;
  }

  Future<void> _scrollToAyah(int n, {bool highlight = true}) async {
    if (!_scroll.hasClients) return;
    // বড় সূরায় কার্ডের উচ্চতা একেকটা একেক রকম, তাই অনুমানে লাফ দিয়ে
    // তারপর তৈরি হওয়া আয়াতের পরিসর দেখে ধাপে ধাপে এগিয়ে যাই — শেষে
    // আসল কার্ডটাই ensureVisible হয়, ভুল আয়াতে থামে না।
    _builtMin = 1 << 30;
    _builtMax = -1;
    final pos = _scroll.position;
    pos.jumpTo(((n - 1) * 260.0).clamp(0.0, pos.maxScrollExtent));
    for (var step = 0; step < 60; step++) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || !_scroll.hasClients) return;
      final ctx = _ayahKeys[n]?.currentContext;
      if (ctx != null && ctx.mounted) {
        await Scrollable.ensureVisible(
          ctx,
          alignment: 0.08,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
        );
        break;
      }
      final p = _scroll.position;
      final viewport = p.viewportDimension;
      if (_builtMax >= 0 && n > _builtMax) {
        if (p.pixels >= p.maxScrollExtent - 1) break;
        p.jumpTo((p.pixels + viewport * 1.6).clamp(0.0, p.maxScrollExtent));
      } else if (_builtMin < (1 << 30) && n < _builtMin) {
        if (p.pixels <= 0) break;
        p.jumpTo((p.pixels - viewport * 1.6).clamp(0.0, p.maxScrollExtent));
      } else {
        // এখনো কিছু তৈরি হয়নি — এক frame অপেক্ষা।
        _builtMin = 1 << 30;
        _builtMax = -1;
        continue;
      }
      _builtMin = 1 << 30;
      _builtMax = -1;
    }
    if (!mounted || !highlight) return;
    _highlightTimer?.cancel();
    setState(() => _highlightAyah = n);
    _highlightTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _highlightAyah = null);
    });
  }

  void _goToAyah(int n) {
    FocusScope.of(context).unfocus();
    setState(() {
      _searchOpen = false;
      _searchCtrl.clear();
      _query = '';
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToAyah(n));
  }

  Widget _searchBar(AppColors c, SurahItem s) {
    final number = _queryAyahNumber;
    final results = _searchResults(s);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _searchCtrl,
            autofocus: true,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              isDense: true,
              hintText: 'আয়াত নম্বর (২৫৫) বা শব্দ লিখুন…',
              prefixIcon: const Icon(Icons.search_rounded, size: 19),
              suffixIcon: IconButton(
                tooltip: 'বন্ধ',
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() {
                  _searchOpen = false;
                  _searchCtrl.clear();
                  _query = '';
                }),
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(9),
              ),
            ),
            onChanged: (v) => setState(() => _query = v),
            onSubmitted: (_) {
              if (number != null) {
                _goToAyah(number);
              } else if (results.isNotEmpty) {
                _goToAyah(results.first.n);
              }
            },
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: ActionChip(
              avatar: const Icon(Icons.travel_explore_rounded, size: 15),
              label: const Text(
                'সব সূরায় খুঁজুন',
                style: TextStyle(fontSize: 11),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              visualDensity: VisualDensity.compact,
              onPressed: _topicSearch,
            ),
          ),
          if (number != null)
            _searchTile(
              c,
              Icons.arrow_forward_rounded,
              'আয়াত ${QuranStudio.bnNum(number)}-তে যান',
              s.ayahs[number - 1].bn,
              () => _goToAyah(number),
            )
          else if (_query.trim().isNotEmpty && results.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'এই সূরায় মেলেনি — সব সূরায় খুঁজতে ওপরের বোতাম চাপুন',
                style: TextStyle(fontSize: 11.5, color: c.textSecondary),
              ),
            )
          else if (results.isNotEmpty)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 248),
              child: ListView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.only(top: 4),
                itemCount: results.length,
                itemBuilder: (_, i) {
                  final a = results[i];
                  return _searchTile(
                    c,
                    Icons.menu_book_rounded,
                    'আয়াত ${QuranStudio.bnNum(a.n)}',
                    _snippet(a),
                    () => _goToAyah(a.n),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _searchTile(
    AppColors c,
    IconData icon,
    String title,
    String subtitle,
    VoidCallback onTap,
  ) {
    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: QuranCard(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        onTap: onTap,
        child: Row(
          children: [
            Icon(icon, size: 17, color: c.glow),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w900,
                      color: c.textPrimary,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.5,
                      color: c.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _topicSearch() async {
    final c = AppTheme.of(context);
    final ctrl = TextEditingController();
    var results = <({SurahItem surah, SurahAyah ayah})>[];
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom,
          ),
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.78,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
                  child: TextField(
                    controller: ctrl,
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: 'বিষয় লিখুন — ধৈর্য, রিজিক, ক্ষমা…',
                      prefixIcon: const Icon(Icons.search_rounded),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                    ),
                    onSubmitted: (v) => setSheet(
                      () => results = QuranStudio.searchTopic(_all ?? [], v),
                    ),
                  ),
                ),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final t in QuranStudio.topicSynonyms.keys.take(8))
                      ActionChip(
                        label: Text(t),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        onPressed: () {
                          ctrl.text = t;
                          setSheet(
                            () => results = QuranStudio.searchTopic(
                              _all ?? [],
                              t,
                            ),
                          );
                        },
                      ),
                  ],
                ),
                Expanded(
                  child: results.isEmpty
                      ? Center(
                          child: Text(
                            'বিষয় লিখে খুঁজুন',
                            style: TextStyle(color: c.textSecondary),
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.all(16),
                          itemCount: results.length,
                          itemBuilder: (ctx, i) {
                            final r = results[i];
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: QuranCard(
                                decor: '🌿',
                                onTap: () {
                                  Navigator.of(ctx).pop();
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => SurahReaderScreen(
                                        surah: r.surah,
                                        initialAyah: r.ayah.n,
                                      ),
                                    ),
                                  );
                                },
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'সূরা ${r.surah.name} ${QuranStudio.bnNum(r.surah.index)}:${QuranStudio.bnNum(r.ayah.n)}',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w900,
                                        color: c.glow,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      r.ayah.bn,
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        height: 1.6,
                                        color: c.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    ctrl.dispose();
  }
}
