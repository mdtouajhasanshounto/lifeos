import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/screens/deen/dua_word_sheet.dart';
import 'package:lifeos/services/arabic_tts.dart';
import 'package:lifeos/services/deen_seed.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/dua_recommender.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/multi_box_listenable.dart';
import 'package:lifeos/widgets/deen_library_card.dart';
import 'package:lifeos/widgets/moon_background.dart';

/// 🤲 দুআ লাইব্রেরি — category grid home, custom card, search, bookmark।
class DuaScreen extends StatefulWidget {
  const DuaScreen({super.key});

  @override
  State<DuaScreen> createState() => _DuaScreenState();
}

class _DuaScreenState extends State<DuaScreen> {
  List<DuaItem> _duas = const [];
  List<String> _sections = const [];
  bool _loaded = false;
  String _query = '';
  String? _section; // null = home grid
  bool _onlySaved = false;
  bool _onlyLearned = false;
  DuaSuggestion? _suggest;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final duas = await DeenSeed.duas();
    final sections = await DeenSeed.duaSections();
    final suggest = await DuaRecommender.today();
    if (!mounted) return;
    setState(() {
      _duas = duas;
      _sections = sections.isNotEmpty
          ? sections
          : duas.map((d) => d.section).toSet().toList();
      _suggest = suggest;
      _loaded = true;
    });
  }

  bool get _browsing =>
      _section != null || _query.isNotEmpty || _onlySaved || _onlyLearned;

  List<DuaItem> get _filtered {
    return _duas.where((d) {
      if (!d.matches(_query)) return false;
      if (_section != null && d.section != _section) return false;
      if (_onlySaved && !DeenStore.isBookmarked('dua:${d.id}')) return false;
      if (_onlyLearned && !DeenStore.isArabicKnown('dua-learn:${d.id}')) {
        return false;
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    // অন্য পর্দা/sheet-এ বদলালে সঙ্গে সঙ্গে refresh।
    return MultiBoxListenable.boxes(
      names: const ['deen_meta', 'deen_arabic'],
      builder: (context) => _buildLive(context),
    );
  }

  Widget _buildLive(BuildContext context) {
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
                        onPressed: () {
                          if (_browsing) {
                            setState(() {
                              _section = null;
                              _query = '';
                              _onlySaved = false;
                              _onlyLearned = false;
                            });
                          } else {
                            Navigator.of(context).pop();
                          }
                        },
                        icon: Icon(
                          Icons.arrow_back_rounded,
                          color: c.textSecondary,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _section ?? '🤲 দুআ লাইব্রেরি',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                color: c.textPrimary,
                              ),
                            ),
                            Text(
                              'সোর্সসহ যাচাইকৃত সংগ্রহ — AI নয়',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: c.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'আরবি font',
                        icon: Icon(
                          Icons.font_download_rounded,
                          color: c.textSecondary,
                        ),
                        onSelected: (v) =>
                            setState(() => DeenStore.saveArabicFont(v)),
                        itemBuilder: (_) => [
                          CheckedPopupMenuItem(
                            value: 'Amiri',
                            checked: DeenStore.arabicFont == 'Amiri',
                            child: const Text('Amiri'),
                          ),
                          CheckedPopupMenuItem(
                            value: 'ScheherazadeNew',
                            checked: DeenStore.arabicFont == 'ScheherazadeNew',
                            child: const Text('Scheherazade New'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
                  child: TextField(
                    onChanged: (v) => setState(() => _query = v),
                    style: TextStyle(fontSize: 14, color: c.textPrimary),
                    decoration: InputDecoration(
                      hintText: 'দোয়ার নাম, বাংলা বা আরবিতে খুঁজুন…',
                      hintStyle: TextStyle(
                        fontSize: 13,
                        color: c.textSecondary.withValues(alpha: 0.7),
                      ),
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        size: 18,
                        color: c.textSecondary,
                      ),
                      filled: true,
                      fillColor: c.cardColor,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Row(
                    children: [
                      _toggleChip(
                        c,
                        '🔖 বুকমার্ক',
                        _onlySaved,
                        () => setState(() => _onlySaved = !_onlySaved),
                      ),
                      const SizedBox(width: 8),
                      _toggleChip(
                        c,
                        '✓ আমার পড়া',
                        _onlyLearned,
                        () => setState(() => _onlyLearned = !_onlyLearned),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: !_loaded
                      ? Center(
                          child: CircularProgressIndicator(
                            color: c.glow,
                            strokeWidth: 2.5,
                          ),
                        )
                      : _browsing
                      ? _list(c)
                      : _home(c),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _toggleChip(
    AppColors c,
    String label,
    bool active,
    VoidCallback onTap,
  ) {
    return Material(
      color: active ? c.glow.withValues(alpha: 0.16) : c.cardColor,
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        borderRadius: BorderRadius.circular(11),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: active ? c.glow : c.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _home(AppColors c) {
    final recentIds = DeenStore.recentLibrary('dua');
    final recent = [
      for (final id in recentIds) ..._duas.where((d) => d.id == id),
    ];
    final saved = _duas
        .where((d) => DeenStore.isBookmarked('dua:${d.id}'))
        .toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        if (_suggest != null) ...[
          _sectionTitle(c, '✨ আজকের সুপারিশ'),
          _suggest!.dua.card(
            compact: true,
            onTap: () => _detail(context, _suggest!.dua),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              _suggest!.reason,
              style: TextStyle(fontSize: 11.5, color: c.textSecondary),
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (recent.isNotEmpty) ...[
          _sectionTitle(c, '🕐 সম্প্রতি পড়া'),
          for (final d in recent.take(3))
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: d.card(compact: true, onTap: () => _detail(context, d)),
            ),
          const SizedBox(height: 4),
        ],
        if (saved.isNotEmpty) ...[
          _sectionTitle(c, '🔖 বুকমার্ক করা'),
          for (final d in saved.take(3))
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: d.card(compact: true, onTap: () => _detail(context, d)),
            ),
          const SizedBox(height: 4),
        ],
        _sectionTitle(c, '📂 বিষয় অনুযায়ী'),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 1.25,
          children: [
            for (final s in _sections)
              LibraryCategoryCard(
                style: duaStyle(s),
                name: s,
                count: _duas.where((d) => d.section == s).length,
                onTap: () => setState(() => _section = s),
              ),
          ],
        ),
      ],
    );
  }

  Widget _sectionTitle(AppColors c, String s) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      s,
      style: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w800,
        color: c.textPrimary,
      ),
    ),
  );

  Widget _list(AppColors c) {
    final items = _filtered;
    if (items.isEmpty) {
      return Center(
        child: Text(
          'কিছু পাওয়া যায়নি — অন্য বিষয় বা শব্দে খুঁজুন',
          style: TextStyle(fontSize: 13, color: c.textSecondary),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: items.length,
      itemBuilder: (context, i) {
        final d = items[i];
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: d.card(compact: true, onTap: () => _detail(context, d)),
        );
      },
    );
  }

  void _detail(BuildContext context, DuaItem d) {
    DeenStore.markRecentLibrary('dua', d.id);
    final c = AppTheme.of(context);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SafeArea(
        child: Container(
          margin: const EdgeInsets.all(12),
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.92,
          ),
          child: SingleChildScrollView(
            child: Column(
              children: [
                d.card(),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                  decoration: BoxDecoration(
                    color: c.surfaceColor,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'শব্দে শব্দে শিখুন',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: c.textPrimary,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'উচ্চারণ শুনুন',
                            visualDensity: VisualDensity.compact,
                            onPressed: () => speakPron(d.arabic),
                            icon: Icon(
                              Icons.volume_up_rounded,
                              size: 20,
                              color: c.glow,
                            ),
                          ),
                        ],
                      ),
                      if (d.arabic.isNotEmpty) ...[
                        DuaTappableArabic(text: d.arabic),
                        const SizedBox(height: 6),
                        Text(
                          '👆 যেকোনো শব্দে চাপ দিন — অক্ষর-হরকত ভাঙা ও পড়ার অনুশীলন',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: c.textSecondary.withValues(alpha: 0.8),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      _learnedRow(c, d),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _learnedRow(AppColors c, DuaItem d) {
    return ListenableBuilder(
      listenable: Hive.box('deen_arabic').listenable(),
      builder: (context, _) {
        final learned = DeenStore.isArabicKnown('dua-learn:${d.id}');
        return Material(
          color: learned ? c.glow.withValues(alpha: 0.16) : c.cardColor,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => learned
                ? DeenStore.arabicUnmark('dua-learn:${d.id}')
                : DeenStore.arabicMark('dua-learn:${d.id}'),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Icon(
                    learned
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 18,
                    color: learned ? c.glow : c.textSecondary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      learned
                          ? 'মুখস্থ করার চেষ্টা হচ্ছে… ট্যাপ করলে বাদ যাবে'
                          : 'আমি মুখস্থ করেছি ✓',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
