import 'package:flutter/material.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/slim_glass_card.dart' show CardDecor;

import '../models/collection_item.dart';
import '../providers/collection_store.dart';
import '../repositories/collection_migrations.dart';
import '../repositories/item_repository.dart';
import '../services/collection_stats.dart';
import '../utils/collection_icons.dart';
import '../widgets/collection_decor.dart';
import '../widgets/empty_state.dart';
import '../widgets/item_card.dart';
import '../widgets/item_tile.dart';
import 'backup_sheet.dart';
import 'category_manager_screen.dart';
import 'item_detail_screen.dart';
import 'item_editor_screen.dart';
import 'quick_add_sheet.dart';

/// `grid | list | shelf` presentation for the collection items.
enum CollectionLayout { grid, list, shelf }

/// Collection — সহজ, professional তালিকা পর্দা।
///
/// উপরে খোঁজা ও category chip, ছবিসহ কার্ড দুই কলামে (বা list/shelf),
/// "নতুন যোগ করুন" কার্ড থেকেই লিংক/QR/ছবি/AI দিয়ে যোগ। আগের সব
/// feature (stats, insight, backup, category manager, repair, filter,
/// sort) আছে — শুধু সাজানো সহজ, glass ও খাতা pack দুটোতেই মানায়।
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
    future.then((store) {
      if (!mounted) {
        store.dispose();
        return;
      }
      setState(() => _store = store);
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _search.dispose();
    _store?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AppBackground(
        child: SafeArea(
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
                return Center(
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: c.primary,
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
      ),
      floatingActionButton: _store == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _addItem(context, _store!),
              backgroundColor: c.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              icon: const Icon(Icons.add_rounded),
              label: const Text(
                'যোগ করুন',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
            ),
    );
  }

  Widget _content(BuildContext context, CollectionStore store) {
    final stats = store.stats;
    final items = store.query(_query);
    return LayoutBuilder(
      builder: (context, constraints) => CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: _header(context, store, stats)),
          SliverToBoxAdapter(child: _searchRow(context, store)),
          SliverToBoxAdapter(child: _categoryRail(context, store)),
          SliverToBoxAdapter(child: _summaryRow(store, stats)),
          if (stats.continueList.isNotEmpty && !_query.isActive)
            SliverToBoxAdapter(child: _continueSection(context, store, stats)),
          SliverToBoxAdapter(child: _itemsHeader(items)),
          _itemsSliver(context, store, items, constraints.maxWidth),
          const SliverToBoxAdapter(child: SizedBox(height: 96)),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Header + search + category
  // ---------------------------------------------------------------------------

  Widget _header(
    BuildContext context,
    CollectionStore store,
    CollectionStats stats,
  ) {
    final c = AppTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 2),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: c.primary.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: c.primary.withValues(alpha: 0.4)),
            ),
            child: Icon(
              Icons.collections_bookmark_rounded,
              color: c.primary,
              size: 20,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Collection',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                    color: c.textPrimary,
                  ),
                ),
                Text(
                  '${stats.totalItems}টি আইটেম · '
                  '${store.visibleCategories.length}টি ক্যাটাগরি'
                  '${stats.averageRating > 0 ? ' · গড় রেটিং ${stats.averageRating.toStringAsFixed(1)}' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10.5, color: c.textSecondary),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'ব্যাকআপ ও রিস্টোর',
            onPressed: () => showCollectionBackupSheet(context, store: store),
            icon: Icon(
              Icons.cloud_upload_outlined,
              size: 20,
              color: c.textSecondary,
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'আরও',
            icon: Icon(Icons.more_vert_rounded, color: c.textSecondary),
            onSelected: (value) => _onMenu(context, store, value),
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'categories',
                child: Text(
                  'ক্যাটাগরি ম্যানেজার',
                  style: TextStyle(fontSize: 12),
                ),
              ),
              PopupMenuItem(
                value: 'newCategory',
                child: Text('নতুন ক্যাটাগরি', style: TextStyle(fontSize: 12)),
              ),
              PopupMenuItem(
                value: 'backup',
                child: Text(
                  'ব্যাকআপ ও রিস্টোর',
                  style: TextStyle(fontSize: 12),
                ),
              ),
              PopupMenuItem(
                value: 'insight',
                child: Text('ইনসাইট', style: TextStyle(fontSize: 12)),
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
      case 'newCategory':
        await showCollectionCategorySheet(context, store: store);
      case 'backup':
        await showCollectionBackupSheet(context, store: store);
      case 'insight':
        _showInsight(context, store);
      case 'repair':
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (_) => AlertDialog(
            title: const Text(
              'লাইব্রেরি মেরামত?',
              style: TextStyle(fontSize: 14),
            ),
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
                child: const Text('মেরামত'),
              ),
            ],
          ),
        );
        if (confirmed != true) return;
        final repaired = await CollectionSchema.repair();
        await store.refresh();
        if (context.mounted) _toast('$repairedটি রেকর্ড যাচাই করা হয়েছে');
    }
  }

  void _showInsight(BuildContext context, CollectionStore store) {
    final stats = store.stats;
    final c = AppTheme.of(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => Container(
        decoration: BoxDecoration(
          color: c.notebook ? c.paperColor ?? c.background : c.surfaceColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome_rounded, size: 17, color: c.primary),
                const SizedBox(width: 7),
                Text(
                  'ইনসাইট',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            Text(
              stats.summaryText(store.allCategories),
              style: TextStyle(
                fontSize: 12,
                height: 1.6,
                color: c.textSecondary,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'সিনেমা দেখা ${stats.moviesWatched}টি · বই শেষ '
              '${stats.booksCompleted}টি · এ মাসে সেশন '
              '${stats.sessionsThisMonth}টি',
              style: TextStyle(fontSize: 11.5, color: c.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _searchRow(BuildContext context, CollectionStore store) {
    final c = AppTheme.of(context);
    final activeFilters = _query.statuses.length + (_query.tag == null ? 0 : 1);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _search,
              style: TextStyle(fontSize: 12.5, color: c.textPrimary),
              decoration: InputDecoration(
                hintText: 'নাম, ট্যাগ, লেখক খুঁজুন…',
                hintStyle: TextStyle(fontSize: 11.5, color: c.textSecondary),
                prefixIcon: Icon(
                  Icons.search_rounded,
                  size: 18,
                  color: c.textSecondary,
                ),
                suffixIcon: _query.search.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close_rounded, size: 16),
                        color: c.textSecondary,
                        onPressed: () {
                          _search.clear();
                          _setQuery(_query.copyWith(search: ''));
                        },
                      ),
                filled: true,
                fillColor: Colors.white.withValues(
                  alpha: c.isLight ? 0.5 : 0.05,
                ),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 11),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(
                    color: c.textSecondary.withValues(alpha: 0.3),
                  ),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(
                    color: c.textSecondary.withValues(alpha: 0.3),
                  ),
                ),
              ),
              onChanged: (value) => _setQuery(_query.copyWith(search: value)),
            ),
          ),
          const SizedBox(width: 7),
          _iconButton(
            c,
            icon: Icons.sort_rounded,
            tooltip: ItemSort.label(_query.sort),
            onTap: () => _pickSort(context),
          ),
          const SizedBox(width: 6),
          Badge(
            isLabelVisible: activeFilters > 0,
            label: Text('$activeFilters'),
            backgroundColor: c.primary,
            child: _iconButton(
              c,
              icon: Icons.tune_rounded,
              tooltip: 'ফিল্টার',
              onTap: () => _pickFilters(context, store),
            ),
          ),
          const SizedBox(width: 6),
          _layoutButton(c),
        ],
      ),
    );
  }

  Widget _iconButton(
    AppColors c, {
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: c.isLight ? 0.45 : 0.05),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: c.notebook
                    ? (c.inkColor ?? c.textPrimary).withValues(alpha: 0.3)
                    : Colors.white.withValues(alpha: 0.12),
              ),
            ),
            child: Icon(icon, size: 18, color: c.textSecondary),
          ),
        ),
      ),
    );
  }

  Widget _layoutButton(AppColors c) {
    return PopupMenuButton<CollectionLayout>(
      tooltip: 'Grid / List / Shelf',
      initialValue: _layout,
      onSelected: (value) => setState(() => _layout = value),
      itemBuilder: (_) => const [
        PopupMenuItem(
          value: CollectionLayout.grid,
          child: Text('Grid', style: TextStyle(fontSize: 12)),
        ),
        PopupMenuItem(
          value: CollectionLayout.list,
          child: Text('List', style: TextStyle(fontSize: 12)),
        ),
        PopupMenuItem(
          value: CollectionLayout.shelf,
          child: Text('Shelf', style: TextStyle(fontSize: 12)),
        ),
      ],
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: c.primary.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: c.primary.withValues(alpha: 0.4)),
        ),
        child: Icon(
          switch (_layout) {
            CollectionLayout.grid => Icons.grid_view_rounded,
            CollectionLayout.list => Icons.view_list_rounded,
            CollectionLayout.shelf => Icons.view_carousel_rounded,
          },
          size: 18,
          color: c.primary,
        ),
      ),
    );
  }

  Widget _categoryRail(BuildContext context, CollectionStore store) {
    final c = AppTheme.of(context);
    final categories = store.visibleCategories;
    final selected = _query.categoryId;
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        children: [
          _chip(
            c,
            label: 'সব',
            icon: Icons.grid_view_rounded,
            color: c.primary,
            count: store.stats.totalItems,
            selected:
                (selected == null || selected.isEmpty) && !_query.favoritesOnly,
            onTap: () => _setQuery(
              _query.copyWith(clearCategory: true, favoritesOnly: false),
            ),
          ),
          _chip(
            c,
            label: 'প্রিয়',
            icon: Icons.favorite_rounded,
            color: const Color(0xFFFF5470),
            count: store.stats.favorites,
            selected: _query.favoritesOnly,
            onTap: () => _setQuery(
              _query.copyWith(
                clearCategory: true,
                favoritesOnly: !_query.favoritesOnly,
              ),
            ),
          ),
          for (final category in categories)
            _chip(
              c,
              label: category.name,
              icon: CollectionIcons.of(category.iconKey),
              color: category.color,
              count: store.stats.countFor(category.id),
              selected: selected == category.id,
              onTap: () => _setQuery(
                selected == category.id
                    ? _query.copyWith(clearCategory: true)
                    : _query.copyWith(
                        categoryId: category.id,
                        favoritesOnly: false,
                      ),
              ),
              onLongPress: () => showCollectionCategorySheet(
                context,
                store: store,
                existing: category,
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => showCollectionCategorySheet(context, store: store),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: c.primary.withValues(alpha: 0.55),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add_rounded, size: 15, color: c.primary),
                      const SizedBox(width: 4),
                      Text(
                        'ক্যাটাগরি',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: c.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(
    AppColors c, {
    required String label,
    required IconData icon,
    required Color color,
    required int count,
    required bool selected,
    required VoidCallback onTap,
    VoidCallback? onLongPress,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 7),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          onLongPress: onLongPress,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            decoration: BoxDecoration(
              color: selected
                  ? color.withValues(alpha: 0.2)
                  : Colors.white.withValues(alpha: c.isLight ? 0.45 : 0.045),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: selected
                    ? color.withValues(alpha: 0.65)
                    : (c.notebook
                          ? (c.inkColor ?? c.textPrimary).withValues(alpha: 0.3)
                          : Colors.white.withValues(alpha: 0.12)),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: selected ? color : c.textSecondary),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    color: selected ? c.textPrimary : c.textSecondary,
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: selected ? color : c.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _summaryRow(CollectionStore store, CollectionStats stats) {
    final c = AppTheme.of(context);
    Widget stat(String label, int value, Color color, VoidCallback onTap) {
      return Expanded(
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: c.isLight ? 0.45 : 0.05),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: c.notebook
                      ? (c.inkColor ?? c.textPrimary).withValues(alpha: 0.3)
                      : Colors.white.withValues(alpha: 0.11),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$value',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      color: color,
                    ),
                  ),
                  Text(
                    label,
                    style: TextStyle(fontSize: 10, color: c.textSecondary),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Row(
        children: [
          stat(
            'মোট',
            stats.totalItems,
            c.primary,
            () => _setQuery(const CollectionQuery()),
          ),
          const SizedBox(width: 8),
          stat(
            'চলছে',
            stats.inProgress,
            const Color(0xFFFFC400),
            () => _setQuery(
              _query.copyWith(statuses: {CollectionStatus.inProgress}),
            ),
          ),
          const SizedBox(width: 8),
          stat(
            'সম্পন্ন',
            stats.completed,
            const Color(0xFF4CAF50),
            () => _setQuery(
              _query.copyWith(statuses: {CollectionStatus.completed}),
            ),
          ),
          const SizedBox(width: 8),
          stat(
            'প্রিয়',
            stats.favorites,
            const Color(0xFFFF5470),
            () => _setQuery(_query.copyWith(favoritesOnly: true)),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Continue + items
  // ---------------------------------------------------------------------------

  Widget _sectionTitle(
    AppColors c,
    String title,
    IconData icon, {
    Widget? trailing,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 9),
      child: Row(
        children: [
          Icon(icon, size: 16, color: c.primary),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: c.textPrimary,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }

  Widget _continueSection(
    BuildContext context,
    CollectionStore store,
    CollectionStats stats,
  ) {
    final c = AppTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle(c, 'চালিয়ে যান', Icons.play_circle_rounded),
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
                    order: index,
                    onTap: () => _openItem(context, store, item),
                    onLongPress: () => _quickActions(context, store, item),
                    onFavorite: () => store.toggleFavorite(item.id),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _itemsHeader(List<CollectionItem> items) {
    final c = AppTheme.of(context);
    return _sectionTitle(
      c,
      _query.isActive ? 'ফলাফল' : 'সব আইটেম',
      Icons.auto_awesome_motion_rounded,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_query.isActive)
            TextButton(
              onPressed: _clearFilters,
              style: TextButton.styleFrom(
                foregroundColor: c.primary,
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
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: c.textSecondary,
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

  void _setQuery(CollectionQuery query) {
    setState(() => _query = query);
    if (_search.text != query.search) {
      _search.text = query.search;
      _search.selection = TextSelection.collapsed(offset: _search.text.length);
    }
  }

  Widget _addCard(BuildContext context, CollectionStore store) {
    final c = AppTheme.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _addItem(context, store),
        child: Container(
          decoration: BoxDecoration(
            color: c.primary.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.primary.withValues(alpha: 0.5)),
          ),
          child: Stack(
            children: [
              Positioned(
                right: -8,
                top: -10,
                child: CollectionDecor(
                  decor: CardDecor.flower,
                  color: c.notebook ? (c.inkColor ?? c.primary) : c.primary,
                ),
              ),
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add_rounded, size: 30, color: c.primary),
                    const SizedBox(height: 6),
                    Text(
                      'নতুন যোগ করুন',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'লিংক, QR, ছবি বা লেখা',
                      style: TextStyle(fontSize: 10.5, color: c.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _itemsSliver(
    BuildContext context,
    CollectionStore store,
    List<CollectionItem> items,
    double width,
  ) {
    if (items.isEmpty && store.allItems.isNotEmpty) {
      return SliverToBoxAdapter(
        child: CollectionEmptyState(
          icon: Icons.search_off_rounded,
          title: 'কিছু পাওয়া যায়নি',
          message: 'সার্চ বা ফিল্টার বদলে আবার চেষ্টা করুন।',
          actionLabel: 'ফিল্টার মুছুন',
          onAction: _clearFilters,
        ),
      );
    }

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
              childAspectRatio: 0.68,
            ),
            delegate: SliverChildBuilderDelegate((context, index) {
              if (index == 0) return _addCard(context, store);
              final item = items[index - 1];
              return CollectionItemCard(
                item: item,
                category: store.categoryById(item.categoryId),
                order: index,
                onTap: () => _openItem(context, store, item),
                onLongPress: () => _quickActions(context, store, item),
                onFavorite: () => store.toggleFavorite(item.id),
              );
            }, childCount: items.length + 1),
          ),
        );
      case CollectionLayout.list:
        return SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverList.builder(
            itemCount: items.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: SizedBox(height: 76, child: _addCard(context, store)),
                );
              }
              final item = items[index - 1];
              return CollectionItemTile(
                item: item,
                category: store.categoryById(item.categoryId),
                order: index,
                onTap: () => _openItem(context, store, item),
                onLongPress: () => _quickActions(context, store, item),
                onFavorite: () => store.toggleFavorite(item.id),
              );
            },
          ),
        );
      case CollectionLayout.shelf:
        return SliverToBoxAdapter(
          child: SizedBox(
            height: 238,
            child: Stack(
              children: [
                ListView.builder(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                  itemCount: items.length + 1,
                  itemBuilder: (context, index) {
                    return Padding(
                      padding: const EdgeInsets.only(right: 11),
                      child: SizedBox(
                        width: 148,
                        child: index == 0
                            ? _addCard(context, store)
                            : CollectionItemCard(
                                item: items[index - 1],
                                category: store.categoryById(
                                  items[index - 1].categoryId,
                                ),
                                order: index,
                                onTap: () =>
                                    _openItem(context, store, items[index - 1]),
                                onLongPress: () => _quickActions(
                                  context,
                                  store,
                                  items[index - 1],
                                ),
                                onFavorite: () =>
                                    store.toggleFavorite(items[index - 1].id),
                              ),
                      ),
                    );
                  },
                ),
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 8,
                  child: Container(
                    height: 7,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(6),
                      gradient: LinearGradient(
                        colors: [
                          AppTheme.of(context).primary.withValues(alpha: 0.05),
                          AppTheme.of(context).primary.withValues(alpha: 0.45),
                          AppTheme.of(context).primary.withValues(alpha: 0.05),
                        ],
                      ),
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
    final deleted = await Navigator.of(context).push<CollectionItem>(
      MaterialPageRoute(
        builder: (_) => ItemDetailScreen(store: store, itemId: item.id),
      ),
    );
    if (deleted != null && context.mounted) {
      _deletedToast(store, deleted);
    }
  }

  Future<void> _addItem(BuildContext context, CollectionStore store) async {
    if (store.visibleCategories.isEmpty) {
      await showCollectionCategorySheet(context, store: store);
      if (!context.mounted || store.visibleCategories.isEmpty) return;
    }
    final created = await showCollectionQuickAdd(
      context,
      store: store,
      initialCategoryId: _query.categoryId,
    );
    if (created != null && context.mounted) {
      _toast('“${created.title}” যোগ হয়েছে');
    }
  }

  void _deletedToast(CollectionStore store, CollectionItem item) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            '“${item.title}” মুছে ফেলা হয়েছে',
            style: const TextStyle(fontSize: 12),
          ),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: 'ফেরত আনুন',
            onPressed: () => store.restoreItem(item),
          ),
        ),
      );
  }

  Future<void> _quickActions(
    BuildContext context,
    CollectionStore store,
    CollectionItem item,
  ) async {
    final c = AppTheme.of(context);
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => Container(
        decoration: BoxDecoration(
          color: c.notebook ? c.paperColor ?? c.background : c.surfaceColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
        ),
        padding: const EdgeInsets.fromLTRB(8, 12, 8, 14),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                    Text(
                      CollectionStatus.label(item.status),
                      style: TextStyle(fontSize: 10.5, color: c.primary),
                    ),
                  ],
                ),
              ),
              _actionTile(
                c,
                icon: item.favorite
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                label: item.favorite
                    ? 'প্রিয় থেকে সরান'
                    : 'প্রিয় তালিকায় যোগ করুন',
                value: 'favorite',
              ),
              _actionTile(
                c,
                icon: Icons.edit_outlined,
                label: 'তথ্য সম্পাদনা',
                value: 'edit',
              ),
              _actionTile(
                c,
                icon: Icons.share_outlined,
                label: 'কার্ড বানিয়ে share',
                value: 'share',
              ),
              _actionTile(
                c,
                icon: Icons.copy_rounded,
                label: 'কপি করুন',
                value: 'duplicate',
              ),
              _actionTile(
                c,
                icon: Icons.delete_outline_rounded,
                label: 'মুছে ফেলুন',
                value: 'delete',
                danger: true,
              ),
            ],
          ),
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
      case 'share':
        await _openItem(context, store, item);
      case 'duplicate':
        final clone = await store.duplicateItem(item.id);
        if (clone != null && context.mounted) {
          _toast('কপি তৈরি হয়েছে: ${clone.title}');
        }
      case 'delete':
        await store.deleteItem(item.id);
        if (context.mounted) _deletedToast(store, item);
    }
  }

  Widget _actionTile(
    AppColors c, {
    required IconData icon,
    required String label,
    required String value,
    bool danger = false,
  }) {
    return ListTile(
      dense: true,
      leading: Icon(
        icon,
        size: 18,
        color: danger ? const Color(0xFFFF5470) : c.textSecondary,
      ),
      title: Text(
        label,
        style: TextStyle(
          fontSize: 12.5,
          color: danger ? const Color(0xFFFF5470) : c.textPrimary,
        ),
      ),
      onTap: () => Navigator.pop(context, value),
    );
  }

  Future<void> _pickSort(BuildContext context) async {
    final c = AppTheme.of(context);
    final picked = await showModalBottomSheet<ItemSort>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => Container(
        decoration: BoxDecoration(
          color: c.notebook ? c.paperColor ?? c.background : c.surfaceColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
        ),
        padding: const EdgeInsets.fromLTRB(8, 12, 8, 14),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'সাজান',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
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
                    color: _query.sort == sort ? c.primary : c.textSecondary,
                  ),
                  title: Text(
                    ItemSort.label(sort),
                    style: TextStyle(fontSize: 12.5, color: c.textPrimary),
                  ),
                  onTap: () => Navigator.pop(context, sort),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked == null) return;
    _setQuery(_query.copyWith(sort: picked));
  }

  Future<void> _pickFilters(BuildContext context, CollectionStore store) async {
    final result = await showModalBottomSheet<_FilterSelection>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _FilterSheet(query: _query, tags: store.items.allTags()),
    );
    if (result == null) return;
    _setQuery(
      _query.copyWith(
        statuses: result.statuses,
        tag: result.tag,
        clearTag: result.tag == null,
      ),
    );
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message, style: const TextStyle(fontSize: 12)),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }
}

// -----------------------------------------------------------------------------
// Filter sheet
// -----------------------------------------------------------------------------

class _FilterSelection {
  const _FilterSelection({required this.statuses, required this.tag});

  final Set<String> statuses;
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
  late String? _tag = widget.query.tag;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: c.notebook ? c.paperColor ?? c.background : c.surfaceColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(Icons.tune_rounded, size: 18, color: c.primary),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      'ফিল্টার',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      _statuses = <String>{};
                      _tag = null;
                    }),
                    child: const Text('রিসেট', style: TextStyle(fontSize: 11)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'অবস্থা',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: c.textSecondary,
                ),
              ),
              const SizedBox(height: 7),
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
                      selectedColor: c.primary.withValues(alpha: 0.22),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                    ),
                ],
              ),
              if (widget.tags.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  'ট্যাগ',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: c.textSecondary,
                  ),
                ),
                const SizedBox(height: 7),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final tag in widget.tags.take(18))
                      ChoiceChip(
                        label: Text(tag, style: const TextStyle(fontSize: 10)),
                        selected: _tag == tag,
                        onSelected: (value) =>
                            setState(() => _tag = value ? tag : null),
                        selectedColor: c.primary.withValues(alpha: 0.2),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(9),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 18),
              FilledButton(
                onPressed: () => Navigator.pop(
                  context,
                  _FilterSelection(statuses: _statuses, tag: _tag),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: c.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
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
