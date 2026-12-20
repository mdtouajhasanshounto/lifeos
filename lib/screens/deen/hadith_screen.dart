import 'package:flutter/material.dart';
import 'package:lifeos/services/deen_seed.dart';
import 'package:lifeos/services/hadith_library.dart';
import 'package:lifeos/services/deen_notifications.dart';
import 'package:lifeos/services/deen_store.dart';
import 'package:lifeos/services/syllabus_library.dart';
import 'package:share_plus/share_plus.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/deen_library_card.dart';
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
                        icon: Icon(Icons.arrow_back_rounded, color: c.textSecondary),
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
                              style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                            ),
                          ],
                        ),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'আরবি font',
                        icon: Icon(Icons.font_download_rounded, color: c.textSecondary),
                        onSelected: (v) => setState(() => DeenStore.saveArabicFont(v)),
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
                      prefixIcon: Icon(Icons.search_rounded, size: 18, color: c.textSecondary),
                      filled: true,
                      fillColor: c.cardColor,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
                          child: _chip(c, g, _grade == g,
                              () => setState(() => _grade = g)),
                        ),
                      _chip(c, '🔖 বুকমার্ক', _onlySaved,
                          () => setState(() => _onlySaved = !_onlySaved)),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: !_loaded
                      ? Center(
                          child: CircularProgressIndicator(color: c.glow, strokeWidth: 2.5),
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
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: c.textPrimary),
        ),
      );

  Widget _home(AppColors c) {
    final recentIds = DeenStore.recentLibrary('hadith');
    final recent = [
      for (final id in recentIds) ..._hadiths.where((h) => h.id == id),
    ];
    final saved =
        _hadiths.where((h) => DeenStore.isBookmarked('hadith:${h.id}')).toList();
    // আজকের হাদিস — দিন অনুযায়ী ঘূর্ণায়মান, স্থির।
    final today = _hadiths.isEmpty
        ? null
        : _hadiths[DateTime.now().difference(DateTime(2026)).inDays.abs() %
            _hadiths.length];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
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
        _sectionTitle(c, '📖 হাদিসের কিতাবসমূহ'),
        for (final b in kHadithBooks)
          Card(
            color: c.cardColor,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12)),
            child: ListTile(
              leading: Icon(Icons.auto_stories_rounded, color: c.primary),
              title: Text(b.nameBn, style: TextStyle(color: c.textPrimary)),
              subtitle: Text('প্রায় ${b.approxCount}টি হাদিস · অধ্যায় ধরে পড়ুন',
                  style: TextStyle(color: c.textSecondary)),
              trailing: Icon(Icons.chevron_right_rounded,
                  color: c.textSecondary),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => HadithBookScreen(book: b))),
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
        Builder(builder: (context) {
          final books = <String, int>{};
          for (final h in _hadiths) {
            final b = h.book.trim().isEmpty ? 'উৎস নেই' : h.book.trim();
            books[b] = (books[b] ?? 0) + 1;
          }
          final read = ReportAutoAdd.hadithReadAll();
          return Column(children: [
            for (final e in books.entries)
              Card(
                color: c.cardColor,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                child: ListTile(
                  leading: Icon(Icons.menu_book_rounded, color: c.primary),
                  title: Text(e.key, style: TextStyle(color: c.textPrimary)),
                  subtitle: Text(
                      '${e.value}টি হাদিস · পড়া ${_hadiths.where((h) => (h.book.trim().isEmpty ? 'উৎস নেই' : h.book.trim()) == e.key && read.contains(h.id)).length}টি',
                      style: TextStyle(color: c.textSecondary)),
                  onTap: () => setState(() => _query = e.key == 'উৎস নেই' ? '' : e.key),
                ),
              ),
            Card(
              color: c.cardColor,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
              child: SwitchListTile(
                title: Text('প্রতিদিনের হাদিস notification',
                    style: TextStyle(color: c.textPrimary)),
                subtitle: Text(
                    'সকাল ৭টায় আজকের হাদিস · আজ পড়া ${ReportAutoAdd.hadithReadToday()}টি',
                    style: TextStyle(color: c.textSecondary)),
                value: DeenNotifications.hadithDailyEnabled,
                onChanged: (v) async {
                  await DeenNotifications.setHadithDaily(v);
                  if (mounted) setState(() {});
                },
              ),
            ),
            const SizedBox(height: 16),
          ]);
        }),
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
                Row(children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () async {
                        final isNew = await ReportAutoAdd.hadithRead(h.id);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                                content: Text(isNew
                                    ? 'পড়া হয়েছে — রিপোর্টে যোগ হয়েছে'
                                    : 'আজ আগেই পড়া হয়েছে')),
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
                    onPressed: () => SharePlus.instance.share(ShareParams(
                        text: '${h.bangla}\n— ${h.sourceLabel}')),
                    icon: Icon(Icons.share_rounded, color: c.primary),
                  ),
                ]),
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
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: c.textSecondary),
        ),
      );
}

/// কিতাবের অধ্যায় তালিকা।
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
        .where((s) =>
            _query.isEmpty ||
            s.name.toLowerCase().contains(_query.toLowerCase()) ||
            s.number.toString() == _query)
        .toList();
    return AppBackground(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
              child: Row(children: [
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.arrow_back_rounded,
                      color: c.textSecondary),
                ),
                Expanded(
                  child: Text(widget.book.nameBn,
                      style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: c.textPrimary)),
                ),
              ]),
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
                      color: c.textSecondary.withValues(alpha: 0.7)),
                  prefixIcon: Icon(Icons.search_rounded,
                      size: 18, color: c.textSecondary),
                  filled: true,
                  fillColor: c.cardColor,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Expanded(
              child: _sections == null
                  ? Center(
                      child: CircularProgressIndicator(
                          color: c.glow, strokeWidth: 2.5))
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
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                          cacheExtent: 600,
                          itemCount: sections.length,
                          itemBuilder: (context, i) {
                            final s = sections[i];
                            return Card(
                              color: c.cardColor,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12)),
                              child: ListTile(
                                leading: CircleAvatar(
                                  radius: 16,
                                  backgroundColor: c.surfaceColor,
                                  child: Text('${s.number}',
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: c.textPrimary)),
                                ),
                                title: Text(s.name,
                                    style: TextStyle(color: c.textPrimary)),
                                trailing: Icon(Icons.chevron_right_rounded,
                                    color: c.textSecondary),
                                onTap: () =>
                                    Navigator.of(context).push(
                                        MaterialPageRoute(
                                            builder: (_) =>
                                                HadithSectionScreen(
                                                    book: widget.book,
                                                    section: s))),
                              ),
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

/// এক অধ্যায়ের হাদিস — lazy list, পড়া টিকে রিপোর্টে যোগ।
class HadithSectionScreen extends StatefulWidget {
  final HadithBook book;
  final HadithSection section;
  const HadithSectionScreen(
      {super.key, required this.book, required this.section});

  @override
  State<HadithSectionScreen> createState() => _HadithSectionScreenState();
}

class _HadithSectionScreenState extends State<HadithSectionScreen> {
  List<LibraryHadith>? _hadiths;
  String _query = '';

  @override
  void initState() {
    super.initState();
    HadithLibrary.sectionHadiths(widget.book.id, widget.section.number)
        .then((h) {
      if (mounted) setState(() => _hadiths = h);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final items = (_hadiths ?? const <LibraryHadith>[])
        .where((h) =>
            _query.isEmpty ||
            h.bangla.contains(_query) ||
            h.arabic.contains(_query) ||
            h.number.toString() == _query)
        .toList();
    final read = ReportAutoAdd.hadithReadAll();
    return AppBackground(
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
              child: Row(children: [
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.arrow_back_rounded,
                      color: c.textSecondary),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.section.name,
                          style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: c.textPrimary)),
                      Text(widget.book.nameBn,
                          style: TextStyle(
                              fontSize: 11.5, color: c.textSecondary)),
                    ],
                  ),
                ),
              ]),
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
                      color: c.textSecondary.withValues(alpha: 0.7)),
                  prefixIcon: Icon(Icons.search_rounded,
                      size: 18, color: c.textSecondary),
                  filled: true,
                  fillColor: c.cardColor,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
                          color: c.glow, strokeWidth: 2.5))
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
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                          cacheExtent: 800,
                          itemCount: items.length,
                          itemBuilder: (context, i) {
                            final h = items[i];
                            final isRead = read.contains(h.id);
                            return Card(
                              color: c.cardColor,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12)),
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Row(children: [
                                      Text(
                                          '${widget.book.nameBn} ${h.number}',
                                          style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w800,
                                              color: c.primary)),
                                      if (h.grade.isNotEmpty) ...[
                                        const SizedBox(width: 8),
                                        Text(h.grade,
                                            style: TextStyle(
                                                fontSize: 11,
                                                color: c.textSecondary)),
                                      ],
                                      const Spacer(),
                                      IconButton(
                                        tooltip: 'শেয়ার',
                                        onPressed: () =>
                                            SharePlus.instance.share(
                                                ShareParams(
                                                    text:
                                                        '${h.bangla}\n— ${widget.book.nameBn} ${h.number}')),
                                        icon: Icon(Icons.share_rounded,
                                            size: 18, color: c.primary),
                                      ),
                                    ]),
                                    if (h.arabic.isNotEmpty) ...[
                                      const SizedBox(height: 6),
                                      Text(h.arabic,
                                          textDirection: TextDirection.rtl,
                                          style: TextStyle(
                                              fontSize: 17,
                                              height: 1.9,
                                              fontFamily:
                                                  DeenStore.arabicFont,
                                              color: c.textPrimary)),
                                    ],
                                    if (h.bangla.isNotEmpty) ...[
                                      const SizedBox(height: 8),
                                      Text(h.bangla,
                                          style: TextStyle(
                                              fontSize: 14,
                                              height: 1.65,
                                              color: c.textPrimary)),
                                    ],
                                    const SizedBox(height: 10),
                                    FilledButton.icon(
                                      onPressed: isRead
                                          ? null
                                          : () async {
                                              final isNew =
                                                  await ReportAutoAdd
                                                      .hadithRead(h.id);
                                              if (context.mounted) {
                                                ScaffoldMessenger.of(context)
                                                    .showSnackBar(SnackBar(
                                                        content: Text(isNew
                                                            ? 'পড়া হয়েছে — রিপোর্টে যোগ হয়েছে'
                                                            : 'আজ আগেই পড়া হয়েছে')));
                                                setState(() {});
                                              }
                                            },
                                      icon: Icon(isRead
                                          ? Icons.check_circle_rounded
                                          : Icons.check_rounded),
                                      label: Text(
                                          isRead ? 'পড়া হয়েছে' : 'পড়া হয়েছে টিক দিন'),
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
  }
}
