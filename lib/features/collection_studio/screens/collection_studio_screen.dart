import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/collection_item.dart';
import '../providers/collection_store.dart';
import '../repositories/collection_migrations.dart';
import '../repositories/item_repository.dart';
import '../services/collection_stats.dart';
import '../utils/collection_icons.dart';
import '../utils/collection_palette.dart';
import '../widgets/empty_state.dart';
import '../widgets/item_card.dart';
import '../widgets/item_tile.dart';
import '../widgets/section_header.dart';
import '../widgets/stat_tile.dart';
import 'backup_sheet.dart';
import 'category_manager_screen.dart';
import 'item_detail_screen.dart';
import 'item_editor_screen.dart';

/// `grid | list | shelf` presentation for the collection items.
enum CollectionLayout { grid, list, shelf }

/// Collection Studio dashboard: stats, insight, category rail, search and the
/// premium grid/list/shelf views.
///
/// Opening this screen owns a [CollectionStore] built from the Hive boxes that
/// `main.dart` already opens. Nothing outside `collection_*` boxes is touched.
class CollectionStudioScreen extends StatefulWidget {
  const CollectionStudioScreen({super.key});

  @override
  State<CollectionStudioScreen> createState() => _CollectionStudioScreenState();
}

class _CollectionStudioScreenState extends State<CollectionStudioScreen> {
  Future<CollectionStore>? _future;
  CollectionStore? _store;
  CollectionLayout _layout = CollectionLayout.grid;
  CollectionQuery _query = const CollectionQuery();
  final TextEditingController _search = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _open();
  }

  void _open() {
    _store?.dispose();
    _store = null;
    final future = CollectionStore.open();
    setState(() {
      _future = future;
    });
    future.then(
      (store) {
        if (!mounted) {
          store.dispose();
          return;
        }
        setState(() {
          _store = store;
        });
      },
      onError: (_) {
        // The FutureBuilder renders the error state; keep the async chain clean.
      },
    );
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    _store?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CollectionPalette.background,
      body: SafeArea(
        child: FutureBuilder<CollectionStore>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return CollectionEmptyState(
                icon: Icons.error_outline_rounded,
                title: 'লাইব্রেরি খোলা যায়নি',
                message: '${snapshot.error}',
                actionLabel: 'আবার চেষ্টা করুন',
                onAction: _open,
              );
            }
            final store = snapshot.data;
            if (store == null) {
              return const Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: CollectionPalette.primary,
                ),
              );
            }
            return AnimatedBuilder(
              animation: store,
              builder: (context, _) => _content(context, store),
            );
          },
        ),
      ),
      floatingActionButton: _store == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _addItem(context, _store!),
              backgroundColor: CollectionPalette.primary,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_rounded),
              label: const Text(
                'নতুন আইটেম',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
    );
  }

  Widget _content(BuildContext context, CollectionStore store) {
    final stats = store.stats;
    final items = store.query(_query);
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(child: _header(context, store, stats)),
        SliverToBoxAdapter(child: _statsGrid(stats)),
        SliverToBoxAdapter(child: _insightCard(store, stats)),
        SliverToBoxAdapter(child: _categoryRail(store)),
        SliverToBoxAdapter(child: _searchRow(context, store)),
        if (stats.continueList.isNotEmpty && !_query.isActive)
          SliverToBoxAdapter(child: _continueSection(store, stats)),
        SliverToBoxAdapter(child: _itemsHeader(store, items)),
        _itemsSliver(context, store, items),
        const SliverToBoxAdapter(child: SizedBox(height: 100)),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Header
  // ---------------------------------------------------------------------------

  Widget _header(
    BuildContext context,
    CollectionStore store,
    CollectionStats stats,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              gradient: CollectionPalette.premiumGradient,
              borderRadius: BorderRadius.circular(14),
              boxShadow: [
                BoxShadow(
                  color: CollectionPalette.deepRed.withValues(alpha: 0.35),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: const Icon(
              Icons.collections_bookmark_rounded,
              color: Colors.white,
              size: 22,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        'কালেকশন স্টুডিও',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        gradient: CollectionPalette.premiumGradient,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: const Text(
                        'PREMIUM',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 7,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1,
                        ),
                      ),
                    ),
                  ],
                ),
                Text(
                  '${stats.totalItems}টি আইটেম • '
                  '${store.visibleCategories.length}টি ক্যাটাগরি • '
                  '${stats.sessionsThisMonth}টি সেশন এ মাসে',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.45),
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'ব্যাকআপ ও রিস্টোর',
            onPressed: () => showCollectionBackupSheet(context, store: store),
            icon: const Icon(
              Icons.cloud_upload_outlined,
              size: 20,
              color: Colors.white70,
            ),
          ),
          PopupMenuButton<String>(
            color: CollectionPalette.surfaceHigh,
            icon: const Icon(Icons.more_vert_rounded, color: Colors.white70),
            onSelected: (value) => _onMenu(context, store, value),
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'categories',
                child: Text('ক্যাটাগরি ম্যানেজার', style: TextStyle(fontSize: 12)),
              ),
              PopupMenuItem(
                value: 'backup',
                child: Text('ব্যাকআপ ও রিস্টোর', style: TextStyle(fontSize: 12)),
              ),
              PopupMenuItem(
                value: 'repair',
                child: Text('লাইব্রেরি মেরামত', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _onMenu(
    BuildContext context,
    CollectionStore store,
    String value,
  ) async {
    switch (value) {
      case 'categories':
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => CategoryManagerScreen(store: store),
          ),
        );
      case 'backup':
        await showCollectionBackupSheet(context, store: store);
      case 'repair':
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (_) => AlertDialog(
            backgroundColor: CollectionPalette.surfaceHigh,
            title: const Text('লাইব্রেরি মেরামত?', style: TextStyle(fontSize: 14)),
            content: const Text(
              'প্রতিটি রেকর্ড মডেলের মধ্য দিয়ে আবার লেখা হবে। ক্ষতিগ্রস্ত/অসম্পূর্ণ '
              'এন্ট্রি বাদ যেতে পারে, বৈধ ডেটা অপরিবর্তিত থাকবে।',
              style: TextStyle(fontSize: 12, height: 1.5),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('না'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text(
                  'মেরামত',
                  style: TextStyle(color: CollectionPalette.accent),
                ),
              ),
            ],
          ),
        );
        if (confirmed != true) return;
        final repaired = await CollectionSchema.repair();
        await store.refresh();
        if (context.mounted) {
          _toast('$repairedটি রেকর্ড যাচাই করা হয়েছে');
        }
    }
  }

  // ---------------------------------------------------------------------------
  // Stats + insight
  // ---------------------------------------------------------------------------

  Widget _statsGrid(CollectionStats stats) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: StatTile(
                  icon: Icons.collections_bookmark_rounded,
                  value: '${stats.totalItems}',
                  label: 'মোট আইটেম',
                  color: CollectionPalette.primary,
                  onTap: () => _setQuery(const CollectionQuery()),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: StatTile(
                  icon: Icons.check_circle_rounded,
                  value: '${stats.completed}',
                  label: 'সম্পন্ন',
                  color: const Color(0xFF4CAF50),
                  onTap: () => _setQuery(
                    _query.copyWith(statuses: {CollectionStatus.completed}),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: StatTile(
                  icon: Icons.play_circle_rounded,
                  value: '${stats.inProgress}',
                  label: 'চলছে',
                  color: CollectionPalette.gold,
                  onTap: () => _setQuery(
                    _query.copyWith(statuses: {CollectionStatus.inProgress}),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: StatTile(
                  icon: Icons.favorite_rounded,
                  value: '${stats.favorites}',
                  label: 'প্রিয়',
                  color: CollectionPalette.accent,
                  onTap: () => _setQuery(_query.copyWith(favoritesOnly: true)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _insightCard(CollectionStore store, CollectionStats stats) {
    final summary = stats.summaryText(store.allCategories);
    final months = stats.monthlyActivity;
    final maxAdded = months.fold<int>(1, (m, a) => a.added > m ? a.added : m);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            CollectionPalette.surfaceHigh.withValues(alpha: 0.9),
            CollectionPalette.deepRed.withValues(alpha: 0.16),
            CollectionPalette.background,
          ],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: CollectionPalette.borderStrong),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.auto_awesome_rounded,
                size: 15,
                color: CollectionPalette.gold,
              ),
              const SizedBox(width: 6),
              const Text(
                'আজকের ইনসাইট',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Spacer(),
              Text(
                months.isEmpty
                    ? ''
                    : '${DateFormat('MMM').format(months.last.month)} পর্যন্ত',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.35),
                  fontSize: 9.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            summary,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.78),
              fontSize: 11.5,
              height: 1.6,
            ),
          ),
          if (months.isNotEmpty) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 34,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final month in months)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Tooltip(
                          message:
                              '${DateFormat('MMM yyyy').format(month.month)}: '
                              '${month.added} যোগ, ${month.sessions} সেশন',
                          child: Container(
                            height: 6 + 26 * (month.added / maxAdded),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(4),
                              gradient: const LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  CollectionPalette.accent,
                                  CollectionPalette.deepRed,
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Category rail + search
  // ---------------------------------------------------------------------------

  Widget _categoryRail(CollectionStore store) {
    final categories = store.visibleCategories;
    final selected = _query.categoryId;
    return SizedBox(
      height: 74,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
        children: [
          _categoryChip(
            label: 'সব',
            icon: Icons.grid_view_rounded,
            color: CollectionPalette.primary,
            count: store.stats.totalItems,
            selected: selected == null || selected.isEmpty,
            onTap: () => _setQuery(_query.copyWith(clearCategory: true)),
          ),
          for (final category in categories)
            _categoryChip(
              label: category.name,
              icon: CollectionIcons.of(category.iconKey),
              color: category.color,
              count: store.stats.countFor(category.id),
              selected: selected == category.id,
              onTap: () => _setQuery(
                selected == category.id
                    ? _query.copyWith(clearCategory: true)
                    : _query.copyWith(categoryId: category.id),
              ),
            ),
        ],
      ),
    );
  }

  Widget _categoryChip({
    required String label,
    required IconData icon,
    required Color color,
    required int count,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: selected
                ? color.withValues(alpha: 0.18)
                : Colors.white.withValues(alpha: 0.035),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: selected ? color.withValues(alpha: 0.55) : CollectionPalette.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 15,
                color: selected ? color : Colors.white54,
              ),
              const SizedBox(width: 6),
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      color: selected ? Colors.white : Colors.white60,
                      fontSize: 10.5,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                    ),
                  ),
                  Text(
                    '$count',
                    style: TextStyle(
                      color: selected
                          ? color.withValues(alpha: 0.9)
                          : Colors.white30,
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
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

  Widget _searchRow(BuildContext context, CollectionStore store) {
    final activeFilters = _query.statuses.length +
        (_query.favoritesOnly ? 1 : 0) +
        (_query.tag == null ? 0 : 1);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _search,
              focusNode: _searchFocus,
              style: const TextStyle(color: Colors.white, fontSize: 12.5),
              decoration: InputDecoration(
                hintText: 'শিরোনাম, ট্যাগ, লেখক... খুঁজুন',
                hintStyle: const TextStyle(
                  color: Colors.white30,
                  fontSize: 11.5,
                ),
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  size: 18,
                  color: Colors.white38,
                ),
                suffixIcon: _query.search.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close_rounded, size: 16),
                        color: Colors.white38,
                        onPressed: () {
                          _search.clear();
                          _setQuery(_query.copyWith(search: ''));
                        },
                      ),
                filled: true,
                fillColor: Colors.white.withValues(alpha: 0.04),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 11),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: CollectionPalette.border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: CollectionPalette.border),
                ),
              ),
              onChanged: (value) =>
                  _setQuery(_query.copyWith(search: value)),
            ),
          ),
          const SizedBox(width: 8),
          _iconButton(
            icon: Icons.sort_rounded,
            tooltip: ItemSort.label(_query.sort),
            onTap: () => _pickSort(context),
          ),
          const SizedBox(width: 6),
          Badge(
            isLabelVisible: activeFilters > 0,
            label: Text('$activeFilters'),
            backgroundColor: CollectionPalette.primary,
            child: _iconButton(
              icon: Icons.tune_rounded,
              tooltip: 'ফিল্টার',
              onTap: () => _pickFilters(context, store),
            ),
          ),
          const SizedBox(width: 6),
          _layoutButton(),
        ],
      ),
    );
  }

  Widget _iconButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 40,
          height: 38,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: CollectionPalette.border),
          ),
          child: Icon(icon, size: 18, color: Colors.white70),
        ),
      ),
    );
  }

  Widget _layoutButton() {
    return PopupMenuButton<CollectionLayout>(
      color: CollectionPalette.surfaceHigh,
      tooltip: 'লেআউট',
      initialValue: _layout,
      onSelected: (value) => setState(() => _layout = value),
      itemBuilder: (_) => const [
        PopupMenuItem(
          value: CollectionLayout.grid,
          child: Text('গ্রিড', style: TextStyle(fontSize: 12)),
        ),
        PopupMenuItem(
          value: CollectionLayout.list,
          child: Text('লিস্ট', style: TextStyle(fontSize: 12)),
        ),
        PopupMenuItem(
          value: CollectionLayout.shelf,
          child: Text('শেলফ', style: TextStyle(fontSize: 12)),
        ),
      ],
      child: Container(
        width: 40,
        height: 38,
        decoration: BoxDecoration(
          color: CollectionPalette.primary.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: CollectionPalette.borderStrong),
        ),
        child: Icon(
          switch (_layout) {
            CollectionLayout.grid => Icons.grid_view_rounded,
            CollectionLayout.list => Icons.view_list_rounded,
            CollectionLayout.shelf => Icons.view_carousel_rounded,
          },
          size: 18,
          color: CollectionPalette.accent,
        ),
      ),
    );
  }

  void _setQuery(CollectionQuery query) {
    setState(() => _query = query);
    if (_search.text != query.search) {
      _search.text = query.search;
      _search.selection =
          TextSelection.collapsed(offset: _search.text.length);
    }
  }

  Future<void> _pickSort(BuildContext context) async {
    final picked = await showModalBottomSheet<ItemSort>(
      context: context,
      backgroundColor: CollectionPalette.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'সাজান',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            for (final sort in ItemSort.values)
              ListTile(
                dense: true,
                leading: Icon(
                  _query.sort == sort
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  size: 18,
                  color: _query.sort == sort
                      ? CollectionPalette.accent
                      : Colors.white38,
                ),
                title: Text(
                  ItemSort.label(sort),
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
                onTap: () => Navigator.pop(context, sort),
              ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
    if (picked == null) return;
    _setQuery(_query.copyWith(sort: picked));
  }

  Future<void> _pickFilters(
    BuildContext context,
    CollectionStore store,
  ) async {
    final result = await showModalBottomSheet<_FilterSelection>(
      context: context,
      isScrollControlled: true,
      backgroundColor: CollectionPalette.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _FilterSheet(
        query: _query,
        tags: store.items.allTags(),
      ),
    );
    if (result == null) return;
    _setQuery(
      _query.copyWith(
        statuses: result.statuses,
        favoritesOnly: result.favoritesOnly,
        tag: result.tag,
        clearTag: result.tag == null,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Continue + item views
  // ---------------------------------------------------------------------------

  Widget _continueSection(CollectionStore store, CollectionStats stats) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const CollectionSectionHeader(
          title: 'চালিয়ে যান',
          icon: Icons.play_circle_rounded,
        ),
        SizedBox(
          height: 196,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: stats.continueList.length,
            itemBuilder: (context, index) {
              final item = stats.continueList[index];
              return Padding(
                padding: const EdgeInsets.only(right: 10),
                child: SizedBox(
                  width: 132,
                  child: CollectionItemCard(
                    item: item,
                    category: store.categoryById(item.categoryId),
                    onTap: () => _openItem(context, store, item),
                    onLongPress: () =>
                        _quickActions(context, store, item),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _itemsHeader(CollectionStore store, List<CollectionItem> items) {
    final active = _query.isActive;
    return CollectionSectionHeader(
      title: active ? 'ফলাফল' : 'সব আইটেম',
      icon: Icons.auto_awesome_motion_rounded,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (active)
            TextButton(
              onPressed: () => _clearFilters(),
              style: TextButton.styleFrom(
                foregroundColor: CollectionPalette.accent,
                minimumSize: const Size(0, 30),
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
              child: const Text(
                'ফিল্টার মুছুন',
                style: TextStyle(fontSize: 10.5),
              ),
            ),
          Text(
            '${items.length}টি',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.4),
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  void _clearFilters() {
    _search.clear();
    _setQuery(const CollectionQuery());
  }

  Widget _itemsSliver(
    BuildContext context,
    CollectionStore store,
    List<CollectionItem> items,
  ) {
    if (items.isEmpty) {
      final noItems = store.allItems.isEmpty;
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: CollectionEmptyState(
            icon: noItems
                ? Icons.collections_bookmark_outlined
                : Icons.search_off_rounded,
            title: noItems ? 'কালেকশন এখনো খালি' : 'কিছু পাওয়া যায়নি',
            message: noItems
                ? 'প্রথম আইটেম যোগ করে আপনার প্রিয় সিনেমা, বই, গেম বা '
                    'অন্য কিছু সংরক্ষণ করুন।'
                : 'সার্চ বা ফিল্টার বদলে আবার চেষ্টা করুন।',
            actionLabel: noItems ? 'আইটেম যোগ করুন' : 'ফিল্টার মুছুন',
            onAction: noItems
                ? () => _addItem(context, store)
                : _clearFilters,
          ),
        ),
      );
    }

    final width = MediaQuery.sizeOf(context).width;
    switch (_layout) {
      case CollectionLayout.grid:
        final columns = width >= 900
            ? 5
            : width >= 700
                ? 4
                : width >= 480
                    ? 3
                    : 2;
        return SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 0.65,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final item = items[index];
                return CollectionItemCard(
                  item: item,
                  category: store.categoryById(item.categoryId),
                  onTap: () => _openItem(context, store, item),
                  onLongPress: () => _quickActions(context, store, item),
                );
              },
              childCount: items.length,
            ),
          ),
        );
      case CollectionLayout.list:
        return SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverList.builder(
            itemCount: items.length,
            itemBuilder: (context, index) {
              final item = items[index];
              return CollectionItemTile(
                item: item,
                category: store.categoryById(item.categoryId),
                onTap: () => _openItem(context, store, item),
                onLongPress: () => _quickActions(context, store, item),
              );
            },
          ),
        );
      case CollectionLayout.shelf:
        return SliverToBoxAdapter(
          child: SizedBox(
            height: 252,
            child: Stack(
              children: [
                ListView.builder(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 22),
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final item = items[index];
                    return Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: SizedBox(
                        width: 152,
                        child: CollectionItemCard(
                          item: item,
                          category: store.categoryById(item.categoryId),
                          onTap: () => _openItem(context, store, item),
                          onLongPress: () =>
                              _quickActions(context, store, item),
                        ),
                      ),
                    );
                  },
                ),
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 10,
                  child: Container(
                    height: 8,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(99),
                      gradient: LinearGradient(
                        colors: [
                          CollectionPalette.primary.withValues(alpha: 0.05),
                          CollectionPalette.accent.withValues(alpha: 0.45),
                          CollectionPalette.primary.withValues(alpha: 0.05),
                        ],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: CollectionPalette.deepRed.withValues(alpha: 0.25),
                          blurRadius: 12,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
    }
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  Future<void> _openItem(
    BuildContext context,
    CollectionStore store,
    CollectionItem item,
  ) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ItemDetailScreen(store: store, itemId: item.id),
      ),
    );
  }

  Future<void> _addItem(BuildContext context, CollectionStore store) async {
    final categories = store.visibleCategories;
    if (categories.isEmpty) {
      _toast('আগে ক্যাটাগরি তৈরি করুন');
      return;
    }
    String? categoryId;
    if (categories.length == 1) {
      categoryId = categories.first.id;
    } else {
      categoryId = await showModalBottomSheet<String>(
        context: context,
        backgroundColor: CollectionPalette.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (_) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 14, 16, 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'কোন ক্যাটাগরিতে যোগ করবেন?',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final category in categories)
                      ListTile(
                        dense: true,
                        leading: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: category.color.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            CollectionIcons.of(category.iconKey),
                            size: 17,
                            color: category.color,
                          ),
                        ),
                        title: Text(
                          category.name,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                          ),
                        ),
                        subtitle: Text(
                          '${store.stats.countFor(category.id)}টি আইটেম',
                          style: const TextStyle(
                            fontSize: 9.5,
                            color: Colors.white38,
                          ),
                        ),
                        onTap: () => Navigator.pop(context, category.id),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      );
    }
    if (categoryId == null || !context.mounted) return;
    final created = await Navigator.of(context).push<CollectionItem>(
      MaterialPageRoute(
        builder: (_) => ItemEditorScreen(
          store: store,
          initialCategoryId: categoryId,
        ),
      ),
    );
    if (created != null && context.mounted) {
      _toast('“${created.title}” যোগ হয়েছে');
    }
  }

  Future<void> _quickActions(
    BuildContext context,
    CollectionStore store,
    CollectionItem item,
  ) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: CollectionPalette.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    CollectionStatus.label(item.status),
                    style: const TextStyle(
                      color: CollectionPalette.accent,
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ),
            ListTile(
              dense: true,
              leading: Icon(
                item.favorite
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                size: 18,
                color: CollectionPalette.accent,
              ),
              title: Text(
                item.favorite ? 'প্রিয় থেকে সরান' : 'প্রিয় তালিকায় যোগ করুন',
                style: const TextStyle(color: Colors.white, fontSize: 12),
              ),
              onTap: () => Navigator.pop(context, 'favorite'),
            ),
            ListTile(
              dense: true,
              leading: const Icon(
                Icons.edit_outlined,
                size: 18,
                color: Colors.white70,
              ),
              title: const Text(
                'তথ্য সম্পাদনা',
                style: TextStyle(color: Colors.white, fontSize: 12),
              ),
              onTap: () => Navigator.pop(context, 'edit'),
            ),
            ListTile(
              dense: true,
              leading: const Icon(
                Icons.copy_rounded,
                size: 18,
                color: Colors.white70,
              ),
              title: const Text(
                'কপি করুন',
                style: TextStyle(color: Colors.white, fontSize: 12),
              ),
              onTap: () => Navigator.pop(context, 'duplicate'),
            ),
            ListTile(
              dense: true,
              leading: const Icon(
                Icons.delete_outline_rounded,
                size: 18,
                color: CollectionPalette.accent,
              ),
              title: const Text(
                'মুছে ফেলুন',
                style: TextStyle(color: CollectionPalette.accent, fontSize: 12),
              ),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case 'favorite':
        await store.toggleFavorite(item.id);
      case 'edit':
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ItemEditorScreen(store: store, item: item),
          ),
        );
      case 'duplicate':
        final clone = await store.duplicateItem(item.id);
        if (clone != null && context.mounted) {
          _toast('কপি তৈরি হয়েছে: ${clone.title}');
        }
      case 'delete':
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (_) => AlertDialog(
            backgroundColor: CollectionPalette.surfaceHigh,
            title: const Text('মুছে ফেলবেন?', style: TextStyle(fontSize: 14)),
            content: Text(
              '“${item.title}” স্থায়ীভাবে মুছে যাবে।',
              style: const TextStyle(fontSize: 12),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('না'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text(
                  'মুছুন',
                  style: TextStyle(color: CollectionPalette.accent),
                ),
              ),
            ],
          ),
        );
        if (confirmed == true) {
          await store.deleteItem(item.id);
          if (context.mounted) _toast('মুছে ফেলা হয়েছে');
        }
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(fontSize: 12)),
        backgroundColor: CollectionPalette.surfaceHigh,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Filter sheet
// -----------------------------------------------------------------------------

class _FilterSelection {
  const _FilterSelection({
    required this.statuses,
    required this.favoritesOnly,
    required this.tag,
  });

  final Set<String> statuses;
  final bool favoritesOnly;
  final String? tag;
}

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.query, required this.tags});

  final CollectionQuery query;
  final List<String> tags;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late Set<String> _statuses = Set<String>.from(widget.query.statuses);
  late bool _favoritesOnly = widget.query.favoritesOnly;
  late String? _tag = widget.query.tag;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.tune_rounded,
                    size: 18,
                    color: CollectionPalette.accent,
                  ),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      'ফিল্টার',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      _statuses = <String>{};
                      _favoritesOnly = false;
                      _tag = null;
                    }),
                    child: const Text(
                      'রিসেট',
                      style: TextStyle(
                        fontSize: 11,
                        color: CollectionPalette.accent,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const _FilterLabel('অবস্থা'),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: [
                  for (final status in CollectionStatus.all)
                    FilterChip(
                      label: Text(
                        CollectionStatus.label(status),
                        style: const TextStyle(fontSize: 10.5),
                      ),
                      selected: _statuses.contains(status),
                      onSelected: (value) => setState(() {
                        if (value) {
                          _statuses.add(status);
                        } else {
                          _statuses.remove(status);
                        }
                      }),
                      selectedColor:
                          CollectionPalette.primary.withValues(alpha: 0.22),
                      backgroundColor: Colors.white.withValues(alpha: 0.04),
                      side: const BorderSide(color: CollectionPalette.border),
                      labelStyle: TextStyle(
                        color: _statuses.contains(status)
                            ? Colors.white
                            : Colors.white54,
                      ),
                      checkmarkColor: Colors.white,
                    ),
                ],
              ),
              const SizedBox(height: 14),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text(
                  'শুধু প্রিয়',
                  style: TextStyle(fontSize: 12, color: Colors.white70),
                ),
                value: _favoritesOnly,
                activeThumbColor: CollectionPalette.accent,
                onChanged: (value) => setState(() => _favoritesOnly = value),
              ),
              if (widget.tags.isNotEmpty) ...[
                const SizedBox(height: 6),
                const _FilterLabel('ট্যাগ'),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final tag in widget.tags.take(18))
                      ChoiceChip(
                        label: Text(
                          tag,
                          style: const TextStyle(fontSize: 10),
                        ),
                        selected: _tag == tag,
                        onSelected: (value) =>
                            setState(() => _tag = value ? tag : null),
                        selectedColor:
                            CollectionPalette.primary.withValues(alpha: 0.2),
                        backgroundColor: Colors.white.withValues(alpha: 0.035),
                        side: const BorderSide(color: CollectionPalette.border),
                        labelStyle: TextStyle(
                          color: _tag == tag ? Colors.white : Colors.white54,
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 18),
              FilledButton(
                onPressed: () => Navigator.pop(
                  context,
                  _FilterSelection(
                    statuses: _statuses,
                    favoritesOnly: _favoritesOnly,
                    tag: _tag,
                  ),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: CollectionPalette.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                child: const Text('ফলাফল দেখান'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilterLabel extends StatelessWidget {
  const _FilterLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.55),
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
