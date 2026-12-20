import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

  /// শুধু metadata তালিকা (আগের/পরের সূরা) — পাঠ একটা একটা।
  List<SurahItem>? _indexList;
  late SurahItem _current;
  late int _index;
  bool _loadingAyahs = false;

  double _arabicSize = 25;
  bool _showArabic = true;
  bool _showMeaning = true;
  bool _showTranslit = true;
  bool _wordByWord = false;
  bool _memorizeMode = false;
  final Set<int> _revealed = {};

  int? _playingAyah;
  bool _playingAll = false;
  bool _paused = false;

  int _currentAyah = 1;
  int _resumeAyah = 1;
  bool _resumeDismissed = false;

  /// Offline audio cache: -1 = এখনো জানা হয়নি।
  int _cachedAudio = -1;
  bool _downloading = false;
  int _dlDone = 0;
  int _dlTotal = 0;

  bool _searchOpen = false;
  final _searchCtrl = TextEditingController();
  String _query = '';
  int? _highlightAyah;
  Timer? _highlightTimer;
  Timer? _seenTimer;
  final Set<int> _seenPending = {};
  final Map<int, GlobalKey> _ayahKeys = {};
  int _builtMin = 1 << 30;
  int _builtMax = -1;

  Set<String> _reads = {};
  Set<String> _mems = {};
  Set<String> _bookmarks = {};

  SurahItem get _surah => _current;

  @override
  void initState() {
    super.initState();
    _current = widget.surah;
    _index = (widget.surah.index - 1).clamp(0, 113);
    _currentAyah = widget.initialAyah ?? 1;
    try {
      _arabicSize = QuranStudio.readerArabicSize;
      _showArabic = QuranStudio.readerShowArabic;
      _showMeaning = QuranStudio.readerShowMeaning;
      _showTranslit = QuranStudio.readerShowTranslit;
      _wordByWord = QuranStudio.readerWordByWord;
      _resumeAyah = QuranStudio.surahPosition(widget.surah.index);
      _refreshMarks();
    } catch (_) {
      // Box খোলা না থাকলে default-ই চলবে।
    }
    TilawatPlayer.onCompleted(_onAudioCompleted);
    TilawatPlayer.onError(_onAudioError);
    _load();
  }

  @override
  void didUpdateWidget(covariant SurahReaderScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.surah.index != widget.surah.index) {
      _stopAudio();
      _current = widget.surah;
      _index = (widget.surah.index - 1).clamp(0, 113);
      _currentAyah = widget.initialAyah ?? 1;
      _revealed.clear();
      _ayahKeys.clear();
      _resumeDismissed = false;
      _cachedAudio = -1;
      try {
        _resumeAyah = QuranStudio.surahPosition(widget.surah.index);
      } catch (_) {
        _resumeAyah = 1;
      }
      _load();
    }
  }

  void _refreshMarks() {
    _reads = DeenStore.quranReads();
    _mems = DeenStore.quranMems();
    _bookmarks = QuranStudio.ayahBookmarks();
  }

  @override
  void dispose() {
    _playingAll = false;
    TilawatPlayer.stop();
    _highlightTimer?.cancel();
    _seenTimer?.cancel();
    _flushSeen();
    try {
      QuranStudio.saveSurahPosition(_surah.index, _currentAyah);
    } catch (_) {}
    _searchCtrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _savePrefs() {
    try {
      QuranStudio.saveReaderPrefs(
        arabicSize: _arabicSize,
        showArabic: _showArabic,
        showMeaning: _showMeaning,
        showTranslit: _showTranslit,
        wordByWord: _wordByWord,
      );
    } catch (_) {}
  }

  /// শুধু এই সূরার পাঠ আনা (repo file → fallback)। আগে
  /// ১১৪ সূরার সব ফাইল load হতো বলে প্রথমবার lag করত।
  Future<void> _ensureAyahs() async {
    final s = _surah;
    if (s.ayahs.isNotEmpty) {
      _checkCachedAudio(s);
      return;
    }
    if (_loadingAyahs) return;
    setState(() => _loadingAyahs = true);
    final filled = await DeenSeed.ensureSurahAyahs(s);
    if (!mounted) return;
    setState(() {
      _loadingAyahs = false;
      if (_surah.index == filled.index) _current = filled;
    });
    _checkCachedAudio(filled);
    DeenSeed.prefetchSurah(filled.index + 1);
  }

  Future<void> _load() async {
    // Metadata পেছনে, পাঠ সঙ্গে সঙ্গে — পর্দা আটকে থাকে না।
    DeenSeed.surahIndex().then((list) {
      if (mounted) setState(() => _indexList = list);
    }, onError: (_) {});
    await _ensureAyahs();
    if (!mounted) return;
    DeenSeed.prefetchSurah(_surah.index + 1);
    final target = widget.initialAyah;
    if (target != null && target > 1) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scrollToAyah(target, highlight: true);
      });
    }
  }

  Future<void> _jumpSurah(int i) async {
    if (i < 0 || i > 113) return;
    _flushSeen();
    _stopAudio();
    final list = _indexList ?? await DeenSeed.surahIndex();
    if (!mounted) return;
    setState(() {
      _indexList = list;
      _index = i;
      _current = list[i];
      _revealed.clear();
      _ayahKeys.clear();
      _currentAyah = 1;
      _resumeDismissed = false;
      _cachedAudio = -1;
      try {
        _resumeAyah = QuranStudio.surahPosition(_current.index);
      } catch (_) {
        _resumeAyah = 1;
      }
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    await _ensureAyahs();
  }

  // ─── পড়ার জায়গা / রিপোর্ট ────────────────────────────────────────────
  void _noteSeen(int ayah) {
    _seenPending.add(ayah);
    if (_seenTimer?.isActive ?? false) return;
    final surah = _surah.index;
    _seenTimer = Timer(const Duration(milliseconds: 900), () {
      final pending = _seenPending.toList();
      _seenPending.clear();
      unawaited(ReportAutoAdd.quranAyahsSeen(surah, pending));
    });
  }

  void _flushSeen() {
    if (_seenPending.isEmpty) return;
    final pending = _seenPending.toList();
    _seenPending.clear();
    unawaited(ReportAutoAdd.quranAyahsSeen(_surah.index, pending));
  }

  int _visibleAyah() {
    var best = _currentAyah;
    var bestDy = double.infinity;
    for (final entry in _ayahKeys.entries) {
      final ctx = entry.value.currentContext;
      if (ctx == null || !ctx.mounted) continue;
      final box = ctx.findRenderObject();
      if (box is! RenderBox || !box.hasSize) continue;
      final dy = box.localToGlobal(Offset.zero).dy;
      // পর্দার ওপরের দিকের প্রথম কার্ডটাই চলতি আয়াত।
      if (dy > -60 && dy < bestDy) {
        bestDy = dy;
        best = entry.key;
      }
    }
    return best;
  }

  void _onScrollEnd() {
    if (_surah.ayahs.isEmpty) return;
    final ayah = _visibleAyah();
    if (ayah != _currentAyah) setState(() => _currentAyah = ayah);
    try {
      QuranStudio.saveSurahPosition(_surah.index, ayah);
      QuranStudio.saveLastRead(_surah.index, ayah);
    } catch (_) {}
    _flushSeen();
  }

  // ─── তিলাওয়াত ────────────────────────────────────────────────────────
  Future<void> _playAyah(SurahAyah a, {bool all = false}) async {
    setState(() {
      _playingAyah = a.n;
      _playingAll = all;
      _paused = false;
      _currentAyah = a.n;
    });
    try {
      QuranStudio.saveLastRead(_surah.index, a.n);
      QuranStudio.saveSurahPosition(_surah.index, a.n);
    } catch (_) {}
    if (all) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrollToAyah(a.n, highlight: false);
      });
      // পরের আয়াত আগেই cache — মাঝে ফাঁক কম, offline-ও হয়।
      final next = _surah.ayahs.where((x) => x.n == a.n + 1).firstOrNull;
      if (next != null && !_downloading) {
        unawaited(
          TilawatPlayer.downloadAll([
            QuranStudio.ayahAudioUrlFor(_surah.index, next.n),
          ]),
        );
      }
    }
    final ok = await TilawatPlayer.play(
      QuranStudio.ayahAudioUrlFor(_surah.index, a.n),
    );
    if (!ok && mounted && _playingAyah == a.n) {
      setState(() {
        _playingAyah = null;
        _playingAll = false;
        _paused = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'তিলাওয়াত চালানো যায়নি — internet আছে কিনা দেখুন, '
            'অথবা আগে সূরাটা download করে offline রাখুন',
          ),
        ),
      );
    }
  }

  void _playWholeSurah({int fromAyah = 1}) {
    final start =
        _surah.ayahs.where((a) => a.n == fromAyah).firstOrNull ??
        _surah.ayahs.firstOrNull;
    if (start != null) _playAyah(start, all: true);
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('সূরা ${_surah.name} তিলাওয়াত শেষ')),
      );
    }
    setState(() {
      _playingAyah = null;
      _playingAll = false;
      _paused = false;
    });
  }

  void _onAudioError() {
    if (!mounted || _playingAyah == null) return;
    setState(() {
      _playingAyah = null;
      _playingAll = false;
      _paused = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'তিলাওয়াত থেমে গেছে — internet/download দেখে আবার চালান',
        ),
      ),
    );
  }

  Future<void> _togglePause() async {
    if (_paused) {
      final ok = await TilawatPlayer.resume();
      if (mounted) setState(() => _paused = !ok);
    } else {
      await TilawatPlayer.pause();
      if (mounted) setState(() => _paused = true);
    }
  }

  void _stepAyah(int delta) {
    final current = _playingAyah;
    if (current == null) return;
    final target = _surah.ayahs
        .where((a) => a.n == current + delta)
        .firstOrNull;
    if (target != null) _playAyah(target, all: _playingAll);
  }

  void _stopAudio() {
    _playingAll = false;
    TilawatPlayer.stop();
    if (mounted) {
      setState(() {
        _playingAyah = null;
        _paused = false;
      });
    }
  }

  // ─── Offline download ─────────────────────────────────────────────────
  Future<void> _checkCachedAudio(SurahItem s) async {
    if (s.ayahCount <= 0) return;
    final count = await TilawatPlayer.cachedCount(
      QuranStudio.surahAudioUrls(s.index, s.ayahCount),
    );
    if (mounted && _surah.index == s.index) {
      setState(() => _cachedAudio = count);
    }
  }

  Future<void> _downloadSurah() async {
    final s = _surah;
    if (_downloading || s.ayahCount <= 0) return;
    setState(() {
      _downloading = true;
      _dlDone = _cachedAudio < 0 ? 0 : _cachedAudio;
      _dlTotal = s.ayahCount;
    });
    final done = await TilawatPlayer.downloadAll(
      QuranStudio.surahAudioUrls(s.index, s.ayahCount),
      onProgress: (d, t) {
        if (mounted) {
          setState(() {
            _dlDone = d;
            _dlTotal = t;
          });
        }
      },
    );
    if (!mounted) return;
    setState(() {
      _downloading = false;
      _cachedAudio = done;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          done >= s.ayahCount
              ? 'সূরা ${s.name} download শেষ — এখন offline শোনা যাবে ✓'
              : 'Download আংশিক হয়েছে (${QuranStudio.bnNum(done)}/${QuranStudio.bnNum(s.ayahCount)}) — internet দেখে আবার চাপুন',
        ),
      ),
    );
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
                Expanded(
                  child: NotificationListener<ScrollEndNotification>(
                    onNotification: (_) {
                      _onScrollEnd();
                      return false;
                    },
                    child: _ayahList(c, s),
                  ),
                ),
                if (_playingAyah != null) _playingBar(c, s),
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
    final total = s.ayahCount;
    final offlineReady = total > 0 && _cachedAudio >= total;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Row(
        children: [
          // এক click-এ পুরো সূরা — আয়াত ধরে এগোয়, চলতি আয়াত highlight।
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: FilledButton.icon(
              onPressed: s.ayahs.isEmpty
                  ? null
                  : _playingAll
                  ? _togglePause
                  : () => _playWholeSurah(),
              icon: Icon(
                _playingAll && !_paused
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
                size: 17,
              ),
              label: Text(
                _playingAll
                    ? (_paused ? 'চালিয়ে যান' : 'বিরতি')
                    : '▶ পুরো সূরা শুনুন',
                style: const TextStyle(fontSize: 11.5),
              ),
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
          ),
          if (_playingAll) chip('⏹ থামান', false, _stopAudio),
          chip(
            _downloading
                ? '⬇ ${QuranStudio.bnNum(_dlDone)}/${QuranStudio.bnNum(_dlTotal)} · বাতিল'
                : offlineReady
                ? '✓ Offline আছে'
                : _cachedAudio > 0
                ? '⬇ বাকিটা download (${QuranStudio.bnNum(_cachedAudio)}/${QuranStudio.bnNum(total)})'
                : '⬇ Offline download',
            offlineReady,
            () {
              if (_downloading) {
                TilawatPlayer.cancelDownload();
              } else if (!offlineReady) {
                _downloadSurah();
              }
            },
          ),
          chip('আরবি', _showArabic, () {
            setState(() => _showArabic = !_showArabic);
            _savePrefs();
          }),
          chip('অর্থ', _showMeaning, () {
            setState(() => _showMeaning = !_showMeaning);
            _savePrefs();
          }),
          chip('উচ্চারণ', _showTranslit, () {
            setState(() => _showTranslit = !_showTranslit);
            _savePrefs();
          }),
          chip('শব্দে শব্দে', _wordByWord, () {
            setState(() => _wordByWord = !_wordByWord);
            _savePrefs();
          }),
          chip(
            'মুখস্থ মোড',
            _memorizeMode,
            () => setState(() {
              _memorizeMode = !_memorizeMode;
              _revealed.clear();
            }),
          ),
          IconButton(
            tooltip: 'আরবি ছোট',
            visualDensity: VisualDensity.compact,
            onPressed: () {
              setState(() => _arabicSize = (_arabicSize - 2).clamp(17, 40));
              _savePrefs();
            },
            icon: Icon(
              Icons.text_decrease_rounded,
              size: 19,
              color: c.textSecondary,
            ),
          ),
          Text(
            QuranStudio.bnNum(_arabicSize.toInt()),
            style: TextStyle(fontSize: 11, color: c.textSecondary),
          ),
          IconButton(
            tooltip: 'আরবি বড়',
            visualDensity: VisualDensity.compact,
            onPressed: () {
              setState(() => _arabicSize = (_arabicSize + 2).clamp(17, 40));
              _savePrefs();
            },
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

  Widget _playingBar(AppColors c, SurahItem s) {
    final ayah = _playingAyah ?? 1;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
      child: QuranCard(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        borderColor: c.glow,
        child: Row(
          children: [
            IconButton(
              tooltip: 'আগের আয়াত',
              visualDensity: VisualDensity.compact,
              onPressed: ayah > 1 ? () => _stepAyah(-1) : null,
              icon: Icon(Icons.skip_previous_rounded, color: c.textSecondary),
            ),
            IconButton(
              tooltip: _paused ? 'চালান' : 'বিরতি',
              visualDensity: VisualDensity.compact,
              onPressed: _togglePause,
              icon: Icon(
                _paused
                    ? Icons.play_circle_filled_rounded
                    : Icons.pause_circle_filled_rounded,
                color: c.glow,
                size: 30,
              ),
            ),
            IconButton(
              tooltip: 'পরের আয়াত',
              visualDensity: VisualDensity.compact,
              onPressed: ayah < s.ayahs.length ? () => _stepAyah(1) : null,
              icon: Icon(Icons.skip_next_rounded, color: c.textSecondary),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_playingAll ? 'পুরো সূরা' : 'এক আয়াত'} · আয়াত ${QuranStudio.bnNum(ayah)}/${QuranStudio.bnNum(s.ayahCount)}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: s.ayahCount == 0 ? 0 : ayah / s.ayahCount,
                      minHeight: 4,
                      backgroundColor: c.textSecondary.withValues(alpha: 0.18),
                      valueColor: AlwaysStoppedAnimation(c.glow),
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'থামান',
              visualDensity: VisualDensity.compact,
              onPressed: _stopAudio,
              icon: Icon(Icons.stop_rounded, color: c.textSecondary),
            ),
          ],
        ),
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
              onPressed: _index > 0 ? () => _jumpSurah(_index - 1) : null,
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
              onPressed: _index < 113 ? () => _jumpSurah(_index + 1) : null,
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_loadingAyahs) ...[
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    ),
                  ),
                  Text(
                    'সূরাটা আনা হচ্ছে…',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12.5, color: c.textSecondary),
                  ),
                ] else if (s.arabic.isNotEmpty)
                  Text(
                    s.arabic,
                    textDirection: TextDirection.rtl,
                    style: TextStyle(
                      fontFamily: DeenStore.arabicFont,
                      fontSize: _arabicSize,
                      height: 1.9,
                      color: c.textPrimary,
                    ),
                  )
                else ...[
                  Text(
                    'এই সূরার পাঠ মূল repo থেকে আসেনি, দ্বিতীয় '
                    'উৎস থেকেও আনা যায়নি। internet চালু করে '
                    'আবার চেষ্টা করুন — একবার এলে offline-ও চলবে।',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.6,
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _ensureAyahs,
                    icon: const Icon(Icons.refresh_rounded, size: 17),
                    label: const Text('আবার চেষ্টা করুন'),
                    style: OutlinedButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    }
    // সব আয়াত একসঙ্গে scroll করে পড়া — lazy ListView, শুধু
    // পর্দার কাছের কার্ড build হয়। আগে পুরো box বদলালেই
    // ListenableBuilder সব আবার বানাত, সেটাও lag-এর কারণ ছিল।
    return ListView.separated(
      controller: _scroll,
      cacheExtent: 700,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      itemCount: s.ayahs.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        if (i == 0) return _listHeader(c, s);
        final a = s.ayahs[i - 1];
        // শিবির রিপোর্টে পড়া আয়াত নিজে যোগ (দিনে একবারই,
        // batch-এ — প্রতি কার্ডে আলাদা লেখা নয়)।
        _noteSeen(a.n);
        if (a.n < _builtMin) _builtMin = a.n;
        if (a.n > _builtMax) _builtMax = a.n;
        return KeyedSubtree(
          key: _ayahKeys.putIfAbsent(a.n, () => GlobalKey()),
          child: RepaintBoundary(
            child: _ayahCard(c, s, a, _reads, _mems, _bookmarks),
          ),
        );
      },
    );
  }

  Widget _listHeader(AppColors c, SurahItem s) {
    final showResume =
        !_resumeDismissed &&
        widget.initialAyah == null &&
        _resumeAyah > 1 &&
        _resumeAyah <= s.ayahs.length;
    if (!showResume && !s.fromFallback && (s.index == 1 || s.index == 9)) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        children: [
          if (showResume)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: QuranCard(
                borderColor: c.glow.withValues(alpha: 0.6),
                onTap: () => _scrollToAyah(_resumeAyah, highlight: true),
                child: Row(
                  children: [
                    Icon(Icons.history_rounded, color: c.glow, size: 21),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'যেখানে থেমেছিলেন — আয়াত ${QuranStudio.bnNum(_resumeAyah)}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: c.textPrimary,
                            ),
                          ),
                          Text(
                            'চাপ দিলে সেখান থেকে পড়া শুরু',
                            style: TextStyle(
                              fontSize: 11,
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'শুরু থেকে পড়ব',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(() => _resumeDismissed = true),
                      icon: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: c.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (s.fromFallback)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'মূল repo থেকে পাঠ আসেনি বলে দ্বিতীয় উৎস '
                '(alquran.cloud) থেকে আনা হয়েছে, cache-এ '
                'save আছে — পরে offline-ও চলবে। উচ্চারণ '
                'অক্ষরভিত্তিক আনুমানিক।',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.5,
                  color: c.textSecondary,
                ),
              ),
            ),
          if (s.index != 1 && s.index != 9) ...[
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
        ],
      ),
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
              if (playing) ...[
                const SizedBox(width: 8),
                Text(
                  _paused ? '⏸ বিরতি' : '▶ চলছে',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    color: c.glow,
                  ),
                ),
              ],
              const Spacer(),
              IconButton(
                tooltip: marked ? '⭐ প্রিয় থেকে বাদ' : '⭐ প্রিয় আয়াত',
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() {
                  QuranStudio.toggleAyahBookmark(s.index, a.n);
                  _refreshMarks();
                }),
                icon: Icon(
                  marked ? Icons.star_rounded : Icons.star_border_rounded,
                  size: 20,
                  color: marked ? c.mediumPriority : c.textSecondary,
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
                  PopupMenuItem(
                    value: 'playFrom',
                    child: Text('▶ এখান থেকে পুরো সূরা শুনুন'),
                  ),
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
            if (_showArabic && _wordByWord)
              DuaTappableArabic(text: a.ar, fontSize: _arabicSize - 2)
            else if (_showArabic)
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
            if (!_showArabic && !_showTranslit && !_showMeaning)
              Text(
                'ওপরের আরবি / অর্থ / উচ্চারণ chip চাপলে লেখা দেখা যাবে',
                style: TextStyle(fontSize: 11.5, color: c.textSecondary),
              ),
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
                setState(_refreshMarks);
              }),
              _miniChip(c, mem ? 'মুখস্থ ✓' : 'মুখস্থ', mem, () {
                if (mem) {
                  DeenStore.quranMemUnmark('mem:${s.index}:${a.n}');
                } else {
                  DeenStore.quranMemMark('mem:${s.index}:${a.n}');
                  ReviewScheduler.seed('quran:${s.index}:${a.n}');
                }
                setState(_refreshMarks);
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
      case 'playFrom':
        _playAyah(a, all: true);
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
        setState(_refreshMarks);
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
                            onPressed: () async {
                              final rs = (r['surah'] as num?)?.toInt();
                              final ra = (r['ayah'] as num?)?.toInt();
                              if (rs == null) return;
                              final target = await DeenSeed.surahByIndex(rs);
                              if (ctx.mounted) {
                                Navigator.of(ctx).pop();
                                await Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => SurahReaderScreen(
                                      surah: target,
                                      initialAyah: ra,
                                    ),
                                  ),
                                );
                                if (mounted) setState(_refreshMarks);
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
    // বিষয় খোঁজায় পুরো কুরআন লাগে — শুধু তখনই load হয়,
    // reader খোলার সময় নয়।
    List<SurahItem>? all;
    var loadingAll = true;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          if (loadingAll && all == null) {
            DeenSeed.surahs().then(
              (list) {
                all = list;
                loadingAll = false;
                if (ctx.mounted) setSheet(() {});
              },
              onError: (_) {
                loadingAll = false;
                if (ctx.mounted) setSheet(() {});
              },
            );
            // একবারের বেশি ডাক ঠেকাতে চিহ্ন।
            all = const [];
          }
          return Padding(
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
                        () => results = QuranStudio.searchTopic(all ?? [], v),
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
                                all ?? [],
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
                              loadingAll
                                  ? 'সব সূরা তৈরি হচ্ছে… একটু অপেক্ষা করুন'
                                  : 'বিষয় লিখে খুঁজুন',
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
                                  onTap: () async {
                                    Navigator.of(ctx).pop();
                                    await Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => SurahReaderScreen(
                                          surah: r.surah,
                                          initialAyah: r.ayah.n,
                                        ),
                                      ),
                                    );
                                    if (mounted) setState(_refreshMarks);
                                  },
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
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
          );
        },
      ),
    );
    ctrl.dispose();
  }
}
