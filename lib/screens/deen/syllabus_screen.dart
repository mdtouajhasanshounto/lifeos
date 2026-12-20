import 'dart:io';

import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/material.dart';
import 'package:pdfx/pdfx.dart';
import 'package:share_plus/share_plus.dart';

import '../../features/collection_studio/models/collection_item.dart';
import '../../features/collection_studio/providers/collection_store.dart';
import '../../features/collection_studio/screens/collection_studio_screen.dart';
import '../../services/deen_seed.dart';
import '../../services/syllabus_library.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_background.dart';
import '../../widgets/entrance_item.dart';
import '../../widgets/multi_box_listenable.dart';
import 'surah_reader_screen.dart';

/// ডিজিটাল সিলেবাস — স্তর/বিষয়/বই, মুখস্থ সূরা, বই পড়া।
/// সব theme pack-এর রঙ AppColors থেকে, তাই প্রতিটা pack-এ মেলে।
class SyllabusScreen extends StatefulWidget {
  const SyllabusScreen({super.key});
  @override
  State<SyllabusScreen> createState() => _SyllabusScreenState();
}

class _SyllabusScreenState extends State<SyllabusScreen> {
  String _level = SyllabusStore.level;
  List<SurahItem> _surahs = const [];

  @override
  void initState() {
    super.initState();
    // শুধু নামের তালিকা (metadata) — পুরো কুরআন (১১৪ সূরা,
    // ৬২৩৬ আয়াত) load করলে পেজ খুলতেই lag করত। আয়াত reader
    // নিজে একটা সূরা ধরে আনে।
    DeenSeed.surahIndex().then((s) {
      if (mounted) setState(() => _surahs = s);
    });
  }

  // স্তর ধরে একবারই ভাগ করা — আগে প্রতি build-এ বিষয়প্রতি
  // পুরো ২৮২ বই আবার scan হতো।
  String? _groupedLevel;
  List<SyllabusBook> _groupedBooks = const [];
  Map<String, List<SyllabusBook>> _bySubject = const {};

  List<SyllabusBook> get _books {
    if (_groupedLevel != _level) {
      _groupedLevel = _level;
      _groupedBooks = SyllabusData.books
          .where((b) => b.level == _level)
          .toList();
      _bySubject = {
        for (final subject in SyllabusData.subjects)
          subject: [
            for (final b in _groupedBooks)
              if (b.subject == subject) b,
          ],
      }..removeWhere((_, v) => v.isEmpty);
    }
    return _groupedBooks;
  }

  double get _progress {
    final books = _books;
    if (books.isEmpty) return 0;
    var sum = 0.0;
    for (final b in books) {
      sum += SyllabusStore.bookDone(b.id)
          ? 1
          : (b.totalPages == 0
                ? 0
                : SyllabusStore.pagesRead(b.id) / b.totalPages);
    }
    return (sum / books.length).clamp(0, 1);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    // Lazy তালিকা: শুধু দৃশ্যমান কার্ড তৈরি হয়, scroll-এ ভারী কাজ নয়।
    final items = <Widget Function()>[
      () => _header(c),
      for (final entry in () {
        _books;
        return _bySubject;
      }().entries) ...[
        () => Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 4),
          child: Text(
            entry.key,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: c.textPrimary,
            ),
          ),
        ),
        for (final book in entry.value)
          () => _BookCard(book: book, onChanged: () => setState(() {})),
      ],
      () => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 4),
        child: Text(
          'মুখস্থ সূরা',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: c.textPrimary,
          ),
        ),
      ),
      for (final n in SyllabusData.memorizeSurahs)
        () => _MemorizeRow(
          surahNumber: n,
          surah: _surahs.where((s) => s.index == n).firstOrNull,
          onChanged: () => setState(() {}),
        ),
    ];
    return AppBackground(
      child: SafeArea(
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
          cacheExtent: 300,
          itemCount: items.length,
          itemBuilder: (_, i) => items[i](),
        ),
      ),
    );
  }

  Widget _header(AppColors c) {
    final progress = _progress;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            IconButton(
              onPressed: () => Navigator.of(context).pop(),
              icon: Icon(Icons.arrow_back_rounded, color: c.textSecondary),
            ),
            Expanded(
              child: Text(
                'ডিজিটাল সিলেবাস',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
            ),
            Text(
              '${(progress * 100).round()}%',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: c.primary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final (id, label) in SyllabusData.levels)
              ChoiceChip(
                label: Text(label),
                selected: _level == id,
                onSelected: (_) {
                  setState(() => _level = id);
                  SyllabusStore.setLevel(id);
                },
              ),
          ],
        ),
        const SizedBox(height: 10),
        LinearProgressIndicator(
          value: progress,
          minHeight: 8,
          borderRadius: BorderRadius.circular(8),
          color: c.primary,
          backgroundColor: c.surfaceColor,
        ),
        const SizedBox(height: 6),
        Text(
          'তালিকা শিবির অনলাইন লাইব্রেরির সিলেবাস পেজ থেকে। যেসব বইয়ে ‘PDF নেই’ লেখা, সেগুলোর PDF এখনো repo-তে ওঠেনি।',
          style: TextStyle(fontSize: 11.5, color: c.textSecondary),
        ),
      ],
    );
  }
}

class _BookCard extends StatelessWidget {
  final SyllabusBook book;
  final VoidCallback onChanged;
  const _BookCard({required this.book, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final read = SyllabusStore.pagesRead(book.id);
    final done = SyllabusStore.bookDone(book.id);
    final frac = book.totalPages == 0 ? 0.0 : read / book.totalPages;
    return Card(
      color: c.cardColor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  done ? Icons.check_circle_rounded : Icons.menu_book_rounded,
                  color: done ? c.income : c.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    book.title,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                    ),
                  ),
                ),
                if (!book.available)
                  Chip(
                    label: const Text(
                      'PDF নেই',
                      style: TextStyle(fontSize: 10),
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
            if (book.author.isNotEmpty)
              Text(
                book.author,
                style: TextStyle(fontSize: 12, color: c.textSecondary),
              ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: done ? 1 : frac.clamp(0, 1),
              minHeight: 6,
              borderRadius: BorderRadius.circular(6),
              color: done ? c.income : c.primary,
              backgroundColor: c.surfaceColor,
            ),
            const SizedBox(height: 8),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                IconButton(
                  onPressed: () async {
                    await SyllabusStore.setPagesRead(book, read - 1);
                    onChanged();
                  },
                  icon: const Icon(Icons.remove_circle_outline_rounded),
                ),
                Text(
                  book.totalPages == 0
                      ? '$read পৃষ্ঠা'
                      : '$read / ${book.totalPages} পৃষ্ঠা',
                  style: TextStyle(color: c.textPrimary),
                ),
                IconButton(
                  onPressed: () async {
                    await SyllabusStore.setPagesRead(book, read + 1);
                    onChanged();
                  },
                  icon: const Icon(Icons.add_circle_outline_rounded),
                ),
              ],
            ),
            Wrap(
              alignment: WrapAlignment.end,
              children: [
                TextButton.icon(
                  onPressed: () async {
                    await SyllabusStore.setBookDone(book.id, !done);
                    onChanged();
                  },
                  icon: Icon(done ? Icons.undo_rounded : Icons.check_rounded),
                  label: Text(done ? 'ফেরত' : 'শেষ টিক'),
                ),
                if (!book.available)
                  TextButton.icon(
                    onPressed: () => AndroidIntent(
                      action: 'android.intent.action.VIEW',
                      data: switch (book.level) {
                        'karmi' => 'https://www.icsbook.info/kormi-syllabus',
                        'member' => 'https://www.icsbook.info/member-syllabus',
                        _ => 'https://www.icsbook.info/sathi-syllabus',
                      },
                    ).launch(),
                    icon: const Icon(Icons.open_in_new_rounded),
                    label: const Text('সাইটে পড়ুন'),
                  ),
                FilledButton.icon(
                  onPressed: () =>
                      Navigator.of(context)
                          .push(FadeRoute(BookReaderScreen(book: book)))
                          .then((_) => onChanged()),
                  icon: const Icon(Icons.chrome_reader_mode_rounded),
                  label: const Text('বই পড়ুন'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MemorizeRow extends StatelessWidget {
  final int surahNumber;
  final SurahItem? surah;
  final VoidCallback onChanged;
  const _MemorizeRow({
    required this.surahNumber,
    required this.surah,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final done = SyllabusStore.surahMemorized(surahNumber);
    return Card(
      color: c.cardColor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ListTile(
        leading: Icon(
          done ? Icons.check_circle_rounded : Icons.circle_outlined,
          color: done ? c.income : c.textSecondary,
        ),
        title: Text(
          surah == null
              ? 'সূরা $surahNumber'
              : '${surah!.index}. ${surah!.name}',
          style: TextStyle(color: c.textPrimary),
        ),
        trailing: Wrap(
          spacing: 4,
          children: [
            TextButton(
              onPressed: surah == null
                  ? null
                  : () =>
                        Navigator.of(context)
                            .push(FadeRoute(SurahReaderScreen(surah: surah!))),
              child: const Text('কুরআনে খুলুন'),
            ),
            IconButton(
              tooltip: done ? 'মুখস্থ হয়নি' : 'মুখস্থ হয়েছে',
              onPressed: () async {
                await SyllabusStore.setSurahMemorized(surahNumber, !done);
                onChanged();
              },
              icon: Icon(
                done ? Icons.undo_rounded : Icons.check_rounded,
                color: c.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// বই পড়ার পেজ — islamic_data repo-র PDF, offline cache, bookmark,
/// রাত mode, zoom (pinch), পৃষ্ঠা মনে থাকে, পড়া রিপোর্টে যোগ হয়।
class BookReaderScreen extends StatefulWidget {
  final SyllabusBook book;
  const BookReaderScreen({super.key, required this.book});
  @override
  State<BookReaderScreen> createState() => _BookReaderScreenState();
}

class _BookReaderScreenState extends State<BookReaderScreen> {
  PdfControllerPinch? _controller;
  File? _file;
  bool _loading = true;
  bool _night = false;
  int _page = 1;
  int _pages = 0;

  @override
  void initState() {
    super.initState();
    _page = SyllabusStore.lastPage(widget.book.id);
    _load();
  }

  Future<void> _load() async {
    final file = await SyllabusStore.pdfFile(widget.book);
    if (!mounted) return;
    setState(() {
      _file = file;
      _loading = false;
      if (file != null) {
        _controller = PdfControllerPinch(
          document: PdfDocument.openFile(file.path),
          initialPage: _page,
        );
      }
    });
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _onPage(int page) async {
    setState(() => _page = page);
    await SyllabusStore.setLastPage(widget.book.id, page);
    if (page > SyllabusStore.pagesRead(widget.book.id)) {
      await SyllabusStore.setPagesRead(widget.book, page);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final marks = SyllabusStore.bookmarks(widget.book.id);
    return Scaffold(
      backgroundColor: _night ? Colors.black : c.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          widget.book.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: c.textPrimary, fontSize: 16),
        ),
        actions: [
          IconButton(
            tooltip: 'বুকমার্ক',
            onPressed: () async {
              await SyllabusStore.toggleBookmark(widget.book.id, _page);
              if (mounted) setState(() {});
            },
            icon: Icon(
              marks.contains(_page)
                  ? Icons.bookmark_rounded
                  : Icons.bookmark_border_rounded,
              color: c.primary,
            ),
          ),
          IconButton(
            tooltip: 'রাত মোড',
            onPressed: () => setState(() => _night = !_night),
            icon: Icon(
              _night ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
              color: c.primary,
            ),
          ),
          IconButton(
            tooltip: 'পৃষ্ঠা নোটে পাঠান',
            onPressed: () => SharePlus.instance.share(
              ShareParams(text: '${widget.book.title} — পৃষ্ঠা $_page'),
            ),
            icon: Icon(Icons.note_add_rounded, color: c.primary),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _file == null || _controller == null
          ? Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.cloud_off_rounded, size: 48, color: c.primary),
                  const SizedBox(height: 12),
                  Text(
                    'এই বইয়ের PDF এখনো islamic_data repo-তে নেই।\n'
                    'repo-র books/ ফোল্ডারে ${widget.book.id}.pdf রাখলেই '
                    'এখানে পড়া যাবে, একবার নামালে offline-ও চলবে।',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: c.textPrimary),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () {
                      setState(() => _loading = true);
                      _load();
                    },
                    child: const Text('আবার চেষ্টা'),
                  ),
                ],
              ),
            )
          : Column(
              children: [
                LinearProgressIndicator(
                  value: _pages == 0 ? 0 : _page / _pages,
                  minHeight: 5,
                  color: c.primary,
                  backgroundColor: c.surfaceColor,
                ),
                Expanded(
                  child: ColorFiltered(
                    colorFilter: _night
                        ? const ColorFilter.matrix([
                            -1,
                            0,
                            0,
                            0,
                            255,
                            0,
                            -1,
                            0,
                            0,
                            255,
                            0,
                            0,
                            -1,
                            0,
                            255,
                            0,
                            0,
                            0,
                            1,
                            0,
                          ])
                        : const ColorFilter.mode(
                            Colors.transparent,
                            BlendMode.dst,
                          ),
                    child: PdfViewPinch(
                      controller: _controller!,
                      onPageChanged: _onPage,
                      onDocumentLoaded: (doc) =>
                          setState(() => _pages = doc.pagesCount),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
                  child: Row(
                    children: [
                      Text(
                        'পৃষ্ঠা $_page${_pages > 0 ? ' / $_pages' : ''}',
                        style: TextStyle(color: c.textPrimary),
                      ),
                      const Spacer(),
                      if (marks.isNotEmpty)
                        Text(
                          'বুকমার্ক: ${marks.join(', ')}',
                          style: TextStyle(color: c.textSecondary),
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

/// Collection নতুন তাক — পড়ছি/শেষ/সিলেবাস, খোঁজা, পুরোনো data একই।
class CollectionShelfScreen extends StatefulWidget {
  const CollectionShelfScreen({super.key});
  @override
  State<CollectionShelfScreen> createState() => _CollectionShelfScreenState();
}

class _CollectionShelfScreenState extends State<CollectionShelfScreen> {
  CollectionStore? _store;
  String _filter = 'সব';
  String _query = '';

  void _onStoreChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    CollectionStore.open().then((s) {
      if (!mounted) return;
      _store = s;
      s.addListener(_onStoreChanged);
      setState(() {});
    });
  }

  @override
  void dispose() {
    _store?.removeListener(_onStoreChanged);
    super.dispose();
  }

  bool _isDone(CollectionItem i) =>
      i.status.toLowerCase().contains('done') ||
      i.status.contains('শেষ') ||
      i.completionDate != null;

  @override
  Widget build(BuildContext context) {
    return MultiBoxListenable.boxes(
      names: const ['deen_meta'],
      builder: (context) => _buildShelf(context),
    );
  }

  Widget _buildShelf(BuildContext context) {
    final c = AppTheme.of(context);
    final items = (_store?.allItems ?? const <CollectionItem>[]).where((i) {
      if (_query.isNotEmpty &&
          !i.title.toLowerCase().contains(_query.toLowerCase())) {
        return false;
      }
      return switch (_filter) {
        'পড়ছি' => !_isDone(i),
        'শেষ' => _isDone(i),
        'সিলেবাস' =>
          i.tags.contains('সিলেবাস') ||
              SyllabusData.books.any((b) => b.title == i.title),
        _ => true,
      };
    }).toList();
    final syllabusDone = SyllabusData.books
        .where((b) => SyllabusStore.bookDone(b.id))
        .toList();
    return AppBackground(
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
          children: [
            Row(
              children: [
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.arrow_back_rounded, color: c.textSecondary),
                ),
                Expanded(
                  child: Text(
                    'কালেকশন',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: () =>
                      Navigator.of(context)
                          .push(FadeRoute(const CollectionStudioScreen())),
                  icon: const Icon(Icons.edit_rounded),
                  label: const Text('Studio'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: 'খুঁজুন',
                prefixIcon: const Icon(Icons.search_rounded),
                filled: true,
                fillColor: c.cardColor,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                for (final f in const ['সব', 'পড়ছি', 'শেষ', 'সিলেবাস'])
                  ChoiceChip(
                    label: Text(f),
                    selected: _filter == f,
                    onSelected: (_) => setState(() => _filter = f),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            if (_store == null)
              const Center(child: CircularProgressIndicator())
            else if (items.isEmpty && syllabusDone.isEmpty)
              Text(
                'এখানে কিছু নেই — Collection Studio থেকে যোগ করুন।',
                style: TextStyle(color: c.textSecondary),
              )
            else
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 0.68,
                ),
                itemCount: items.length,
                itemBuilder: (_, i) {
                  final item = items[i];
                  return Card(
                    color: c.cardColor,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child:
                              item.coverImagePath != null &&
                                  File(item.coverImagePath!).existsSync()
                              ? Image.file(
                                  File(item.coverImagePath!),
                                  fit: BoxFit.cover,
                                  width: double.infinity,
                                )
                              : Container(
                                  color: c.surfaceColor,
                                  alignment: Alignment.center,
                                  child: Icon(
                                    Icons.menu_book_rounded,
                                    size: 36,
                                    color: c.primary,
                                  ),
                                ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: c.textPrimary,
                                ),
                              ),
                              if (_isDone(item))
                                Text(
                                  'পড়া শেষ ✓',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: c.income,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            if (syllabusDone.isNotEmpty) ...[
              const SizedBox(height: 18),
              Text(
                'সিলেবাসে পড়া শেষ',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
              for (final b in syllabusDone)
                ListTile(
                  leading: Icon(Icons.check_circle_rounded, color: c.income),
                  title: Text(b.title, style: TextStyle(color: c.textPrimary)),
                  subtitle: Text(b.subject),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
