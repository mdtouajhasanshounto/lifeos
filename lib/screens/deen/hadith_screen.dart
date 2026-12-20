import 'package:flutter/material.dart';
import 'package:lifeos/services/deen_seed.dart';
import 'package:lifeos/services/arabic_bangla_transliteration.dart';
import 'package:lifeos/services/arabic_tts.dart';
import 'package:lifeos/services/hadith_library.dart';
import 'package:lifeos/services/deen_notifications.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/syllabus_library.dart';
import 'package:share_plus/share_plus.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/multi_box_listenable.dart';
import 'package:lifeos/widgets/deen_library_card.dart';
import 'package:lifeos/widgets/dot_matrix.dart';
import 'package:lifeos/widgets/moon_background.dart';

/// 📜 হাদিস লাইব্রেরি — topic grid home, custom card, search, bookmark।
class HadithScreen extends StatefulWidget {
  const HadithScreen({super.key});

  @override
  State<HadithScreen> createState() => _HadithScreenState();
}

class _HadithScreenState extends State<HadithScreen> {
  List<HadithItem> _hadiths = const [];
  List<String> _topics = const [];
  bool _loaded = false;
  String _query = '';
  String? _topic; // null = home grid
  String _grade = 'সব';
  bool _onlySaved = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final hadiths = await DeenSeed.hadiths();
    if (!mounted) return;
    setState(() {
      _hadiths = hadiths;
      _topics = hadiths.map((h) => h.topic).toSet().toList();
      _loaded = true;
    });
  }

  bool get _browsing =>
      _topic != null || _query.isNotEmpty || _grade != 'সব' || _onlySaved;

  List<HadithItem> get _filtered {
    return _hadiths.where((h) {
      if (!h.matches(_query)) return false;
      if (_topic != null && h.topic != _topic) return false;
      if (_grade != 'সব' && h.grade != _grade) return false;
      if (_onlySaved && !DeenStore.isBookmarked('hadith:${h.id}')) return false;
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    // অন্য পর্দা/sheet-এ বদলালে সঙ্গে সঙ্গে refresh।
    return MultiBoxListenable.boxes(
      names: const ['deen_meta', 'hadith_cache'],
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
                              _topic = null;
                              _query = '';
                              _grade = 'সব';
                              _onlySaved = false;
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
                              _topic ?? '📜 হাদিস লাইব্রেরি',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                color: c.textPrimary,
                              ),
                            ),
                            Text(
                              'কিতাব-নম্বরসহ — অজানা কোনোটি Sahih নয়',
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
                      hintText: 'হাদিসের নাম, বাংলা/আরবি/কিতাব খুঁজুন…',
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
                // grade + bookmark এক সারিতে
                SizedBox(
                  height: 36,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      for (final g in ['সব', 'সহিহ', 'হাসান'])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: _chip(
                            c,
                            g,
                            _grade == g,
                            () => setState(() => _grade = g),
                          ),
                        ),
                      _chip(
                        c,
                        '🔖 বুকমার্ক',
                        _onlySaved,
                        () => setState(() => _onlySaved = !_onlySaved),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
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

  Widget _chip(AppColors c, String label, bool selected, VoidCallback onTap) {
    return Material(
      color: selected ? c.glow : c.cardColor,
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        borderRadius: BorderRadius.circular(11),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: selected ? Colors.black : c.textPrimary,
            ),
          ),
        ),
      ),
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

  Widget _home(AppColors c) {
    final recentIds = DeenStore.recentLibrary('hadith');
    final recent = [
      for (final id in recentIds) ..._hadiths.where((h) => h.id == id),
    ];
    final saved = _hadiths
        .where((h) => DeenStore.isBookmarked('hadith:${h.id}'))
        .toList();
    // আজকের হাদিস — দিন অনুযায়ী ঘূর্ণায়মান, স্থির।
    final today = _hadiths.isEmpty
        ? null
        : _hadiths[DateTime.now().difference(DateTime(2026)).inDays.abs() %
              _hadiths.length];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        FutureBuilder<HadithResume?>(
          future: HadithLibrary.lastResume(),
          builder: (context, snap) {
            final resume = snap.data;
            if (resume == null) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: HadithResumeCard(
                resume: resume,
                onReturned: () {
                  if (mounted) setState(() {});
                },
              ),
            );
          },
        ),
        if (today != null) ...[
          _sectionTitle(c, '✨ আজকের হাদিস'),
          today.card(compact: true, onTap: () => _detail(context, today)),
          const SizedBox(height: 16),
        ],
        if (recent.isNotEmpty) ...[
          _sectionTitle(c, '🕐 সম্প্রতি পড়া'),
          for (final h in recent.take(3))
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: h.card(compact: true, onTap: () => _detail(context, h)),
            ),
          const SizedBox(height: 4),
        ],
        if (saved.isNotEmpty) ...[
          _sectionTitle(c, '🔖 বুকমার্ক করা'),
          for (final h in saved.take(3))
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: h.card(compact: true, onTap: () => _detail(context, h)),
            ),
          const SizedBox(height: 4),
        ],
        _sectionTitle(c, '⭐ পছন্দের হাদিস (পরে পড়ব)'),
        FutureBuilder<List<LibraryHadith>>(
          future: HadithLibrary.favourites(),
          builder: (context, snap) {
            final favs = snap.data ?? const <LibraryHadith>[];
            if (favs.isEmpty) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  'কোনো হাদিসে ⭐ চাপ দিলে এখানে জমা থাকবে, পরে পড়া যাবে।',
                  style: TextStyle(fontSize: 12.5, color: c.textSecondary),
                ),
              );
            }
            return Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Card(
                color: c.cardColor,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                child: ListTile(
                  leading: Icon(Icons.star_rounded, color: c.primary),
                  title: Text(
                    'পছন্দের তালিকা',
                    style: TextStyle(color: c.textPrimary),
                  ),
                  subtitle: Text(
                    '${favs.length}টি হাদিস save করা',
                    style: TextStyle(color: c.textSecondary),
                  ),
                  trailing: Icon(
                    Icons.chevron_right_rounded,
                    color: c.textSecondary,
                  ),
                  onTap: () => Navigator.of(context)
                      .push(
                        MaterialPageRoute(
                          builder: (_) => const FavouriteHadithScreen(),
                        ),
                      )
                      .then((_) {
                        if (mounted) setState(() {});
                      }),
                ),
              ),
            );
          },
        ),
        _sectionTitle(c, '📖 হাদিসের কিতাবসমূহ'),
        for (final b in kHadithBooks)
          Card(
            color: c.cardColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            child: ListTile(
              leading: Icon(Icons.auto_stories_rounded, color: c.primary),
              title: Text(b.nameBn, style: TextStyle(color: c.textPrimary)),
              subtitle: Text(
                'প্রায় ${b.approxCount}টি হাদিস · অধ্যায় ধরে পড়ুন',
                style: TextStyle(color: c.textSecondary),
              ),
              trailing: Icon(
                Icons.chevron_right_rounded,
                color: c.textSecondary,
              ),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => HadithBookScreen(book: b)),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            'উৎস: fawazahmed0/hadith-api (open dataset)। অনুবাদকের নাম '
            'dataset-এ নেই — গুরুত্বপূর্ণ হাদিস sunnah.com-এ যাচাই করে নিন। '
            'অধ্যায় খুললে নামে, পরে offline পড়া যায়।',
            style: TextStyle(fontSize: 11.5, color: c.textSecondary),
          ),
        ),
        const SizedBox(height: 8),
        _sectionTitle(c, '📚 সংরক্ষিত হাদিস (কিতাব অনুযায়ী)'),
        Builder(
          builder: (context) {
            final books = <String, int>{};
            for (final h in _hadiths) {
              final b = h.book.trim().isEmpty ? 'উৎস নেই' : h.book.trim();
              books[b] = (books[b] ?? 0) + 1;
            }
            final read = ReportAutoAdd.hadithReadAll();
            return Column(
              children: [
                for (final e in books.entries)
                  Card(
                    color: c.cardColor,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ListTile(
                      leading: Icon(Icons.menu_book_rounded, color: c.primary),
                      title: Text(
                        e.key,
                        style: TextStyle(color: c.textPrimary),
                      ),
                      subtitle: Text(
                        '${e.value}টি হাদিস · পড়া ${_hadiths.where((h) => (h.book.trim().isEmpty ? 'উৎস নেই' : h.book.trim()) == e.key && read.contains(h.id)).length}টি',
                        style: TextStyle(color: c.textSecondary),
                      ),
                      onTap: () => setState(
                        () => _query = e.key == 'উৎস নেই' ? '' : e.key,
                      ),
                    ),
                  ),
                Card(
                  color: c.cardColor,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: SwitchListTile(
                    title: Text(
                      'প্রতিদিনের হাদিস notification',
                      style: TextStyle(color: c.textPrimary),
                    ),
                    subtitle: Text(
                      'সকাল ৭টায় আজকের হাদিস · আজ পড়া ${ReportAutoAdd.hadithReadToday()}টি',
                      style: TextStyle(color: c.textSecondary),
                    ),
                    value: DeenNotifications.hadithDailyEnabled,
                    onChanged: (v) async {
                      await DeenNotifications.setHadithDaily(v);
                      if (mounted) setState(() {});
                    },
                  ),
                ),
                const SizedBox(height: 16),
              ],
            );
          },
        ),
        _sectionTitle(c, '📂 বিষয় অনুযায়ী'),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 1.25,
          children: [
            for (final t in _topics)
              LibraryCategoryCard(
                style: hadithStyle(t),
                name: t,
                count: _hadiths.where((h) => h.topic == t).length,
                onTap: () => setState(() => _topic = t),
              ),
          ],
        ),
      ],
    );
  }

  Widget _list(AppColors c) {
    final items = _filtered;
    if (items.isEmpty) {
      return Center(
        child: Text(
          'কিছু পাওয়া যায়নি — অন্য ফিল্টার বা শব্দে খুঁজুন',
          style: TextStyle(fontSize: 13, color: c.textSecondary),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: items.length,
      itemBuilder: (context, i) {
        final h = items[i];
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: h.card(compact: true, onTap: () => _detail(context, h)),
        );
      },
    );
  }

  void _detail(BuildContext context, HadithItem h) {
    DeenStore.markRecentLibrary('hadith', h.id);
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
                h.card(),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () async {
                          final isNew = await ReportAutoAdd.hadithRead(h.id);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  isNew
                                      ? 'পড়া হয়েছে — রিপোর্টে যোগ হয়েছে'
                                      : 'আজ আগেই পড়া হয়েছে',
                                ),
                              ),
                            );
                            setState(() {});
                          }
                        },
                        icon: const Icon(Icons.check_rounded),
                        label: const Text('পড়া হয়েছে'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: 'শেয়ার',
                      onPressed: () => SharePlus.instance.share(
                        ShareParams(text: '${h.bangla}\n— ${h.sourceLabel}'),
                      ),
                      icon: Icon(Icons.share_rounded, color: c.primary),
                    ),
                  ],
                ),
                if (h.rules.isNotEmpty || h.conditions.isNotEmpty) ...[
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
                        if (h.rules.isNotEmpty) ...[
                          _label(c, 'নিয়ম'),
                          for (final r in h.rules) _bullet(c, r),
                        ],
                        if (h.conditions.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          _label(c, 'শর্ত'),
                          for (final cnd in h.conditions) _bullet(c, cnd),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _bullet(AppColors c, String s) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('• ', style: TextStyle(height: 1.6)),
        Expanded(
          child: Text(
            s,
            style: TextStyle(fontSize: 13.5, height: 1.6, color: c.textPrimary),
          ),
        ),
      ],
    ),
  );

  Widget _label(AppColors c, String s) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Text(
      s,
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w800,
        color: c.textSecondary,
      ),
    ),
  );
}

String _bnDigits(Object value) => value.toString().replaceAllMapped(
  RegExp(r'[0-9]'),
  (m) => '০১২৩৪৫৬৭৮৯'[int.parse(m.group(0)!)],
);

/// কিতাবের অধ্যায় তালিকা — theme অনুযায়ী হালকা কার্ড,
/// বাংলা অধ্যায়ের নাম বড়, ইংরেজি ছোট, বিন্দু pack-এ
/// বিন্দু-নম্বর।
/// "যেখানে থেমেছিলেন" কার্ড — এক চাপে শেষ পড়া হাদিসে।
class HadithResumeCard extends StatelessWidget {
  final HadithResume resume;
  final VoidCallback? onReturned;
  const HadithResumeCard({super.key, required this.resume, this.onReturned});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final sectionBn = HadithLibrary.sectionNameBn(resume.sectionName);
    return Card(
      color: c.dot ? DotPalette.card : c.cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: (c.dot ? DotPalette.accent : c.primary).withValues(
            alpha: 0.55,
          ),
        ),
      ),
      child: ListTile(
        leading: Icon(
          Icons.bookmark_rounded,
          color: c.dot ? DotPalette.accent : c.primary,
        ),
        title: Text(
          'যেখানে থেমেছিলেন',
          style: TextStyle(fontWeight: FontWeight.w800, color: c.textPrimary),
        ),
        subtitle: Text(
          '${resume.book.nameBn} · $sectionBn অধ্যায় · '
          'হাদিস ${_bnDigits(resume.hadithNumber)} থেকে আবার শুরু',
          style: TextStyle(color: c.textSecondary),
        ),
        trailing: Icon(
          Icons.play_arrow_rounded,
          color: c.dot ? DotPalette.accent : c.primary,
        ),
        onTap: () => Navigator.of(context)
            .push(
              MaterialPageRoute(
                builder: (_) => HadithSectionScreen(
                  book: resume.book,
                  section: HadithSection(
                    resume.sectionNumber,
                    resume.sectionName,
                  ),
                  resumeHadithNumber: resume.hadithNumber,
                ),
              ),
            )
            .then((_) => onReturned?.call()),
      ),
    );
  }
}

class HadithBookScreen extends StatefulWidget {
  final HadithBook book;
  const HadithBookScreen({super.key, required this.book});

  @override
  State<HadithBookScreen> createState() => _HadithBookScreenState();
}

class _HadithBookScreenState extends State<HadithBookScreen> {
  List<HadithSection>? _sections;
  String _query = '';

  @override
  void initState() {
    super.initState();
    HadithLibrary.sections(widget.book.id).then((s) {
      if (mounted) setState(() => _sections = s);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final sections = (_sections ?? const <HadithSection>[])
        .where(
          (s) =>
              _query.isEmpty ||
              s.name.toLowerCase().contains(_query.toLowerCase()) ||
              HadithLibrary.sectionNameBn(s.name).contains(_query) ||
              s.number.toString() == _query,
        )
        .toList();
    return AppBackground(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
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
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.book.nameBn,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                            color: c.textPrimary,
                          ),
                        ),
                        Text(
                          _sections == null
                              ? widget.book.nameEn
                              : '${widget.book.nameEn} · '
                                    '${_bnDigits(_sections!.length)}টি অধ্যায়',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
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
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
              child: TextField(
                onChanged: (v) => setState(() => _query = v),
                style: TextStyle(fontSize: 14, color: c.textPrimary),
                decoration: InputDecoration(
                  hintText: 'অধ্যায় খুঁজুন…',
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
                  fillColor: c.dot ? DotPalette.surface : c.cardColor,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(
                      color: c.dot
                          ? DotPalette.border
                          : c.textSecondary.withValues(alpha: 0.18),
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(
                      color: c.dot
                          ? DotPalette.border
                          : c.textSecondary.withValues(alpha: 0.18),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(
                      color: c.dot ? DotPalette.accent : c.primary,
                    ),
                  ),
                ),
              ),
            ),
            FutureBuilder<HadithResume?>(
              future: HadithLibrary.resumeFor(widget.book.id),
              builder: (context, snap) {
                final resume = snap.data;
                if (resume == null) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: HadithResumeCard(
                    resume: resume,
                    onReturned: () {
                      if (mounted) setState(() {});
                    },
                  ),
                );
              },
            ),
            Expanded(
              child: _sections == null
                  ? Center(
                      child: CircularProgressIndicator(
                        color: c.glow,
                        strokeWidth: 2.5,
                      ),
                    )
                  : sections.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'অধ্যায় আনা যায়নি — internet চালু করে আবার চেষ্টা করুন। '
                          'একবার এলে offline-ও থাকবে।',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: c.textSecondary),
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                      cacheExtent: 600,
                      itemCount: sections.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, i) {
                        final s = sections[i];
                        return HadithSectionCard(
                          section: s,
                          onTap: () => Navigator.of(context)
                              .push(
                                MaterialPageRoute(
                                  builder: (_) => HadithSectionScreen(
                                    book: widget.book,
                                    section: s,
                                  ),
                                ),
                              )
                              .then((_) {
                                if (mounted) setState(() {});
                              }),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// অধ্যায় তালিকার হালকা কার্ড: বাংলা নাম বড় (১৭),
/// ইংরেজি নাম ছোট, বাঁয়ে নম্বর — কালো বিন্দু pack-এ
/// বিন্দু-নম্বর, অন্য pack-এ পরিষ্কার সংখ্যার chip।
/// কার্ডের রং/কিনারা সক্রিয় theme থেকেই আসে।
class HadithSectionCard extends StatelessWidget {
  final HadithSection section;
  final VoidCallback onTap;

  const HadithSectionCard({
    super.key,
    required this.section,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final nameBn = HadithLibrary.sectionNameBn(section.name);
    final accent = c.dot
        ? DotPalette.accent
        : (c.friday || c.ramadan ? c.secondary : c.primary);
    final cardColor = c.dot ? DotPalette.card : c.cardColor;
    final borderColor = c.dot
        ? DotPalette.border
        : c.notebook
        ? (c.inkColor ?? c.textPrimary).withValues(alpha: 0.3)
        : accent.withValues(alpha: 0.22);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Ink(
          decoration: BoxDecoration(
            color: cardColor,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: borderColor),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Stack(
              children: [
                // বাঁয়ের সরু accent রেখা — খাতা pack-এ
                // মার্জিনের রেখার মতো।
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  child: Container(
                    width: 3,
                    color: c.notebook
                        ? (c.marginColor ?? accent)
                        : accent.withValues(alpha: c.dot ? 0.9 : 0.55),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 52,
                        child: c.dot
                            ? Align(
                                alignment: Alignment.centerLeft,
                                child: DotMatrixText(
                                  '${section.number}',
                                  height: 21,
                                  color: DotPalette.textPrimary,
                                  accentColor: DotPalette.accent,
                                  accentFrom: '${section.number}'.length - 1,
                                ),
                              )
                            : Align(
                                alignment: Alignment.centerLeft,
                                child: Container(
                                  constraints: const BoxConstraints(
                                    minWidth: 34,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: accent.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    _bnDigits(section.number),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: c.notebook
                                          ? c.textPrimary
                                          : accent,
                                    ),
                                  ),
                                ),
                              ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              nameBn,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 17,
                                height: 1.25,
                                fontWeight: FontWeight.w800,
                                color: c.textPrimary,
                              ),
                            ),
                            if (nameBn != section.name)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  section.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: c.textSecondary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: c.textSecondary,
                      ),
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
}

/// এক অধ্যায়ের হাদিস — lazy list, পড়া টিকে রিপোর্টে যোগ।
class HadithSectionScreen extends StatefulWidget {
  final HadithBook book;
  final HadithSection section;

  /// Resume কার্ড থেকে এলে এই হাদিসে scroll করে যাবে।
  final int? resumeHadithNumber;
  const HadithSectionScreen({
    super.key,
    required this.book,
    required this.section,
    this.resumeHadithNumber,
  });

  @override
  State<HadithSectionScreen> createState() => _HadithSectionScreenState();
}

class _HadithSectionScreenState extends State<HadithSectionScreen> {
  List<LibraryHadith>? _hadiths;
  Set<String> _favIds = const {};
  String _query = '';
  final _scroll = ScrollController();
  final _listKey = GlobalKey();
  final Map<int, GlobalKey> _itemKeys = {};
  int? _highlightNumber;
  bool _jumped = false;

  @override
  void initState() {
    super.initState();
    _highlightNumber = widget.resumeHadithNumber;
    HadithLibrary.sectionHadiths(widget.book.id, widget.section.number).then((
      h,
    ) {
      if (!mounted) return;
      setState(() => _hadiths = h);
      WidgetsBinding.instance.addPostFrameCallback((_) => _jumpToResume());
    });
    HadithLibrary.favouriteIds().then((ids) {
      if (mounted) setState(() => _favIds = ids);
    });
  }

  @override
  void dispose() {
    _savePosition();
    stopSpeaking();
    _scroll.dispose();
    super.dispose();
  }

  /// Resume হাদিসে যাওয়া: কার্ডের উচ্চতা আলাদা আলাদা, তাই
  /// লেখার দৈর্ঘ্য ধরে কাছাকাছি jump, তারপর ensureVisible।
  void _jumpToResume() {
    if (_jumped || !mounted) return;
    final target = widget.resumeHadithNumber;
    final hadiths = _hadiths;
    if (target == null || hadiths == null || hadiths.isEmpty) return;
    _jumped = true;
    final idx = hadiths.indexWhere((h) => h.number == target);
    if (idx <= 0) return;
    if (!_scroll.hasClients) return;
    var estimate = 90.0; // ওপরের নোট
    for (var i = 0; i < idx; i++) {
      final h = hadiths[i];
      estimate += 190 + (h.arabic.length + h.bangla.length) * 0.42;
    }
    final max = _scroll.position.maxScrollExtent;
    _scroll.jumpTo(estimate.clamp(0, max));
    WidgetsBinding.instance.addPostFrameCallback((_) => _jumpStep(target, 0));
  }

  /// কাছাকাছি jump-এর পর target build না হলে viewport ধরে
  /// এগিয়ে/পিছিয়ে খোঁজা — কার্ডের আসল উচ্চতা যাই হোক,
  /// শেষে ensureVisible-এ ঠিক জায়গায় থামে।
  void _jumpStep(int target, int attempt) {
    if (!mounted || attempt > 14 || !_scroll.hasClients) return;
    final ctx = _itemKeys[target]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(ctx, alignment: 0.02);
      return;
    }
    final built = [
      for (final e in _itemKeys.entries)
        if (e.value.currentContext != null) e.key,
    ];
    if (built.isEmpty) return;
    final pos = _scroll.position;
    final step = pos.viewportDimension * 0.9;
    final next = built.reduce((a, b) => a > b ? a : b) < target
        ? pos.pixels + step
        : pos.pixels - step;
    _scroll.jumpTo(next.clamp(0, pos.maxScrollExtent));
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _jumpStep(target, attempt + 1),
    );
  }

  /// পর্দার ওপরে থাকা প্রথম হাদিসটাই শেষ পড়ার জায়গা।
  void _savePosition() {
    final hadiths = _hadiths;
    if (hadiths == null || hadiths.isEmpty || _query.isNotEmpty) return;
    final listCtx = _listKey.currentContext;
    if (listCtx == null) return;
    final listBox = listCtx.findRenderObject() as RenderBox?;
    if (listBox == null || !listBox.hasSize) return;
    final top = listBox.localToGlobal(Offset.zero).dy;
    for (final h in hadiths) {
      final ctx = _itemKeys[h.number]?.currentContext;
      if (ctx == null) continue;
      final box = ctx.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) continue;
      final dy = box.localToGlobal(Offset.zero).dy;
      if (dy + box.size.height > top + 48) {
        HadithLibrary.saveResume(
          HadithResume(
            bookId: widget.book.id,
            sectionNumber: widget.section.number,
            sectionName: widget.section.name,
            hadithNumber: h.number,
            updatedAt: DateTime.now(),
          ),
        );
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final items = (_hadiths ?? const <LibraryHadith>[])
        .where(
          (h) =>
              _query.isEmpty ||
              h.bangla.contains(_query) ||
              h.arabic.contains(_query) ||
              ArabicBanglaTransliteration.of(h.arabic).contains(_query) ||
              h.number.toString() == _query,
        )
        .toList();
    final read = ReportAutoAdd.hadithReadAll();
    return AppBackground(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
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
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          HadithLibrary.sectionNameBn(widget.section.name),
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: c.textPrimary,
                          ),
                        ),
                        Text(
                          widget.book.nameBn,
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
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
              child: TextField(
                onChanged: (v) => setState(() => _query = v),
                style: TextStyle(fontSize: 14, color: c.textPrimary),
                decoration: InputDecoration(
                  hintText: 'এই অধ্যায়ে খুঁজুন…',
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
            Expanded(
              child: _hadiths == null
                  ? Center(
                      child: CircularProgressIndicator(
                        color: c.glow,
                        strokeWidth: 2.5,
                      ),
                    )
                  : items.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'হাদিস আনা যায়নি — internet চালু করে আবার চেষ্টা করুন। '
                          'একবার এলে offline-ও পড়া যাবে।',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: c.textSecondary),
                        ),
                      ),
                    )
                  : NotificationListener<ScrollEndNotification>(
                      onNotification: (_) {
                        _savePosition();
                        return false;
                      },
                      child: ListView.builder(
                        key: _listKey,
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        cacheExtent: 800,
                        itemCount: items.length + 1,
                        itemBuilder: (context, i) {
                          if (i == 0) {
                            // সৎ নোট: উচ্চারণ dataset-এ নেই, হারাকাত
                            // থেকে অক্ষরভিত্তিক আনুমানিক বানানো —
                            // মূল আরবিই আসল।
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Text(
                                'বাংলায় উচ্চারণ হারাকাত থেকে অক্ষরভিত্তিক '
                                'আনুমানিক — মূল আরবিই আসল। প্রতিটা '
                                'হাদিসে 🔊 শুনুন বোতামে আরবি শোনা যাবে, '
                                '⭐ দিলে পরে পড়ার তালিকায় থাকবে।',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: c.textSecondary,
                                ),
                              ),
                            );
                          }
                          final h = items[i - 1];
                          return KeyedSubtree(
                            key: _itemKeys.putIfAbsent(
                              h.number,
                              () => GlobalKey(),
                            ),
                            child: LibraryHadithCard(
                              hadith: h,
                              isRead: read.contains(h.id),
                              isFav: _favIds.contains(h.id),
                              highlight: h.number == _highlightNumber,
                              onFavChanged: (fav) => setState(() {
                                _favIds = {..._favIds};
                                fav ? _favIds.add(h.id) : _favIds.remove(h.id);
                              }),
                              onRead: () => setState(() {}),
                            ),
                          );
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// একটা হাদিসের কার্ড — আরবি বড় (24), বাংলায় উচ্চারণ,
/// বাংলা অর্থ বড় (17), ⭐ পছন্দে রাখা, 🔊 আরবি শোনা,
/// শেয়ার, পড়া টিক।
class LibraryHadithCard extends StatelessWidget {
  final LibraryHadith hadith;
  final bool isRead;
  final bool isFav;
  final ValueChanged<bool> onFavChanged;
  final VoidCallback onRead;

  /// Resume করে ফিরলে এই হাদিসটা কিছুক্ষণ চিহ্নিত থাকে।
  final bool highlight;

  const LibraryHadithCard({
    super.key,
    required this.hadith,
    required this.isRead,
    required this.isFav,
    required this.onFavChanged,
    required this.onRead,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final h = hadith;
    final pronunciation = ArabicBanglaTransliteration.of(h.arabic);
    return Card(
      color: c.cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: highlight
            ? BorderSide(
                color: c.dot ? DotPalette.accent : c.primary,
                width: 1.6,
              )
            : BorderSide.none,
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${h.bookNameBn} ${h.number}',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: c.primary,
                    ),
                  ),
                ),
                if (h.grade.isNotEmpty)
                  Text(
                    h.grade,
                    style: TextStyle(fontSize: 11, color: c.textSecondary),
                  ),
                IconButton(
                  tooltip: isFav ? 'পছন্দ থেকে বাদ' : 'পরে পড়ব (পছন্দে রাখুন)',
                  onPressed: () async {
                    final fav = await HadithLibrary.toggleFavourite(h);
                    onFavChanged(fav);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            fav
                                ? '⭐ পছন্দের তালিকায় রাখা হলো'
                                : 'পছন্দ থেকে বাদ দেওয়া হলো',
                          ),
                        ),
                      );
                    }
                  },
                  icon: Icon(
                    isFav ? Icons.star_rounded : Icons.star_border_rounded,
                    size: 22,
                    color: isFav ? const Color(0xFFF5B43C) : c.textSecondary,
                  ),
                ),
                if (h.arabic.isNotEmpty)
                  ValueListenableBuilder<String?>(
                    valueListenable: ArabicTts.speakingId,
                    builder: (context, speaking, _) {
                      final playing = speaking == 'hadith:${h.id}';
                      return IconButton(
                        tooltip: playing ? 'বন্ধ করুন' : 'আরবি শুনুন',
                        onPressed: () =>
                            ArabicTts.toggle('hadith:${h.id}', h.arabic),
                        icon: Icon(
                          playing
                              ? Icons.stop_circle_rounded
                              : Icons.volume_up_rounded,
                          size: playing ? 24 : 20,
                          color: playing
                              ? (c.dot ? DotPalette.accent : c.primary)
                              : c.primary,
                        ),
                      );
                    },
                  ),
                IconButton(
                  tooltip: 'শেয়ার',
                  onPressed: () => SharePlus.instance.share(
                    ShareParams(
                      text:
                          '${h.arabic}\n'
                          '${pronunciation.isEmpty ? '' : 'উচ্চারণ: $pronunciation\n'}'
                          '${h.bangla}\n— ${h.bookNameBn} ${h.number}',
                    ),
                  ),
                  icon: Icon(Icons.share_rounded, size: 18, color: c.primary),
                ),
              ],
            ),
            if (h.arabic.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'আরবি',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: c.textSecondary,
                ),
              ),
              const SizedBox(height: 4),
              SelectableText(
                h.arabic,
                textDirection: TextDirection.rtl,
                style: TextStyle(
                  fontSize: 24,
                  height: 2.0,
                  fontFamily: DeenStore.arabicFont,
                  color: c.textPrimary,
                ),
              ),
            ],
            if (pronunciation.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(
                'বাংলায় উচ্চারণ (আনুমানিক)',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: c.dot ? DotPalette.accent : c.primary,
                ),
              ),
              const SizedBox(height: 4),
              SelectableText(
                pronunciation,
                style: TextStyle(
                  fontSize: 17,
                  height: 1.8,
                  color: c.textPrimary,
                ),
              ),
            ],
            if (h.bangla.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(
                'বাংলা অর্থ',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: c.textSecondary,
                ),
              ),
              const SizedBox(height: 4),
              SelectableText(
                h.bangla,
                style: TextStyle(
                  fontSize: 17,
                  height: 1.8,
                  color: c.textPrimary,
                ),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: isRead
                  ? null
                  : () async {
                      final isNew = await ReportAutoAdd.hadithRead(h.id);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              isNew
                                  ? 'পড়া হয়েছে — রিপোর্টে যোগ হয়েছে'
                                  : 'আজ আগেই পড়া হয়েছে',
                            ),
                          ),
                        );
                        onRead();
                      }
                    },
              icon: Icon(
                isRead ? Icons.check_circle_rounded : Icons.check_rounded,
              ),
              label: Text(isRead ? 'পড়া হয়েছে' : 'পড়া হয়েছে টিক দিন'),
            ),
          ],
        ),
      ),
    );
  }
}

/// ⭐ পছন্দের হাদিসের তালিকা — পরে পড়ার জন্য save করা।
class FavouriteHadithScreen extends StatefulWidget {
  const FavouriteHadithScreen({super.key});

  @override
  State<FavouriteHadithScreen> createState() => _FavouriteHadithScreenState();
}

class _FavouriteHadithScreenState extends State<FavouriteHadithScreen> {
  List<LibraryHadith>? _favs;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final favs = await HadithLibrary.favourites();
    if (mounted) setState(() => _favs = favs);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final favs = _favs;
    final read = ReportAutoAdd.hadithReadAll();
    return AppBackground(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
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
                    child: Text(
                      '⭐ পছন্দের হাদিস',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: favs == null
                  ? Center(
                      child: CircularProgressIndicator(
                        color: c.glow,
                        strokeWidth: 2.5,
                      ),
                    )
                  : favs.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'এখনো কিছু save করা হয়নি। হাদিসে ⭐ চাপ '
                          'দিলে এখানে থাকবে।',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: c.textSecondary),
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                      cacheExtent: 800,
                      itemCount: favs.length,
                      itemBuilder: (context, i) {
                        final h = favs[i];
                        return LibraryHadithCard(
                          hadith: h,
                          isRead: read.contains(h.id),
                          isFav: true,
                          onFavChanged: (_) => _load(),
                          onRead: () => setState(() {}),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
