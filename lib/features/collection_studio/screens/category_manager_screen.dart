import 'package:flutter/material.dart';

import '../models/collection_category.dart';
import '../providers/collection_store.dart';
import '../utils/collection_icons.dart';
import '../utils/collection_palette.dart';
import '../widgets/empty_state.dart';
import 'category_editor_screen.dart';

/// Category management: reorder, archive, delete and edit.
///
/// Built-in categories can never be deleted (their items would be orphaned);
/// they are archived instead. Custom categories can be deleted, optionally
/// together with their items.
class CategoryManagerScreen extends StatelessWidget {
  const CategoryManagerScreen({super.key, required this.store});

  final CollectionStore store;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final visible = store.visibleCategories;
        final archived = store.archivedCategories;
        return Scaffold(
          backgroundColor: CollectionPalette.background,
          appBar: AppBar(
            backgroundColor: CollectionPalette.surface,
            title: const Text(
              'ক্যাটাগরি ম্যানেজার',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            actions: [
              IconButton(
                tooltip: 'নতুন ক্যাটাগরি',
                onPressed: () => _openEditor(context, null),
                icon: const Icon(Icons.add_rounded),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _openEditor(context, null),
            backgroundColor: CollectionPalette.primary,
            foregroundColor: Colors.white,
            icon: const Icon(Icons.add_rounded),
            label: const Text(
              'নতুন ক্যাটাগরি',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
          body: visible.isEmpty && archived.isEmpty
              ? CollectionEmptyState(
                  icon: Icons.category_outlined,
                  title: 'কোনো ক্যাটাগরি নেই',
                  message: 'একটি নতুন ক্যাটাগরি তৈরি করে কালেকশন শুরু করুন।',
                  actionLabel: 'ক্যাটাগরি তৈরি',
                  onAction: () => _openEditor(context, null),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 96),
                  children: [
                    const _Hint(),
                    const SizedBox(height: 12),
                    if (visible.isNotEmpty) ...[
                      const _Header(
                        title: 'সক্রিয় ক্যাটাগরি',
                        subtitle: 'টেনে ক্রম বদলান',
                      ),
                      ReorderableListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        buildDefaultDragHandles: false,
                        itemCount: visible.length,
                        onReorderItem: (oldIndex, newIndex) {
                          final ordered = visible.map((c) => c.id).toList();
                          final moved = ordered.removeAt(oldIndex);
                          ordered.insert(newIndex, moved);
                          store.reorderCategories(ordered);
                        },
                        itemBuilder: (context, index) {
                          final category = visible[index];
                          return _CategoryTile(
                            key: ValueKey(category.id),
                            store: store,
                            category: category,
                            index: index,
                            onEdit: () => _openEditor(context, category),
                          );
                        },
                      ),
                    ],
                    if (archived.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      const _Header(
                        title: 'আর্কাইভ করা',
                        subtitle: 'আইটেম সংরক্ষিত আছে, তালিকা থেকে লুকানো',
                      ),
                      for (final category in archived)
                        _CategoryTile(
                          key: ValueKey('archived_${category.id}'),
                          store: store,
                          category: category,
                          index: null,
                          onEdit: () => _openEditor(context, category),
                        ),
                    ],
                  ],
                ),
        );
      },
    );
  }

  Future<void> _openEditor(
    BuildContext context,
    CollectionCategory? category,
  ) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CategoryEditorScreen(store: store, category: category),
      ),
    );
  }

  static void archiveToggle(CollectionStore store, CollectionCategory category) {
    store.archiveCategory(category.id, archived: !category.archived);
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    super.key,
    required this.store,
    required this.category,
    required this.index,
    required this.onEdit,
  });

  final CollectionStore store;
  final CollectionCategory category;

  /// `null` for archived categories (drag handles hidden).
  final int? index;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final count = store.stats.countFor(category.id);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: CollectionPalette.surface.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: category.archived
              ? CollectionPalette.border
              : category.color.withValues(alpha: 0.2),
        ),
      ),
      child: ListTile(
        onTap: onEdit,
        contentPadding: const EdgeInsets.fromLTRB(10, 2, 4, 2),
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: category.color.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            CollectionIcons.of(category.iconKey),
            size: 19,
            color: category.archived ? Colors.white38 : category.color,
          ),
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                category.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: category.archived ? Colors.white54 : Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (category.isBuiltin)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Text(
                  'বিল্ট-ইন',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.3),
                    fontSize: 8.5,
                  ),
                ),
              ),
          ],
        ),
        subtitle: Text(
          '$countটি আইটেম • ${category.fields.length}টি ফিল্ড',
          style: const TextStyle(fontSize: 10, color: Colors.white38),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (index != null)
              ReorderableDragStartListener(
                index: index!,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4),
                  child: Icon(
                    Icons.drag_handle_rounded,
                    size: 18,
                    color: Colors.white30,
                  ),
                ),
              ),
            PopupMenuButton<String>(
              color: CollectionPalette.surfaceHigh,
              icon: const Icon(
                Icons.more_vert_rounded,
                size: 18,
                color: Colors.white54,
              ),
              onSelected: (value) => _onAction(context, value),
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'edit',
                  child: Text('সম্পাদনা', style: TextStyle(fontSize: 12)),
                ),
                PopupMenuItem(
                  value: 'archive',
                  child: Text(
                    category.archived ? 'ফিরিয়ে আনুন' : 'আর্কাইভ করুন',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                if (!category.isBuiltin)
                  const PopupMenuItem(
                    value: 'delete',
                    child: Text(
                      'মুছে ফেলুন',
                      style: TextStyle(
                        fontSize: 12,
                        color: CollectionPalette.accent,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _onAction(BuildContext context, String action) async {
    switch (action) {
      case 'edit':
        onEdit();
      case 'archive':
        CategoryManagerScreen.archiveToggle(store, category);
      case 'delete':
        await _confirmDelete(context);
    }
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final count = store.stats.countFor(category.id);
    var deleteItems = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          backgroundColor: CollectionPalette.surfaceHigh,
          title: const Text('ক্যাটাগরি মুছবেন?', style: TextStyle(fontSize: 14)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '“${category.name}” স্থায়ীভাবে মুছে যাবে।',
                style: const TextStyle(fontSize: 12, height: 1.5),
              ),
              if (count > 0) ...[
                const SizedBox(height: 10),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: deleteItems,
                  activeColor: CollectionPalette.accent,
                  title: Text(
                    'এর $countটি আইটেমও মুছে ফেলুন',
                    style: const TextStyle(fontSize: 12),
                  ),
                  onChanged: (value) =>
                      setLocal(() => deleteItems = value ?? false),
                ),
                if (!deleteItems)
                  Text(
                    'আইটেমগুলো থেকে যাবে কিন্তু কোনো ক্যাটাগরিতে দেখা যাবে না '
                    'যতক্ষণ না আবার ক্যাটাগরি তৈরি হয়।',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.45),
                      fontSize: 10.5,
                      height: 1.45,
                    ),
                  ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('বাতিল'),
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
      ),
    );
    if (confirmed != true) return;
    await store.deleteCategory(category.id, deleteItems: deleteItems);
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, top: 4),
      child: Row(
        children: [
          Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.35),
                fontSize: 9.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: CollectionPalette.primary.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: CollectionPalette.borderStrong),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.lightbulb_outline_rounded,
            size: 16,
            color: CollectionPalette.gold,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'একটি ক্যাটাগরিতে যত ইচ্ছা কাস্টম ফিল্ড যোগ করতে পারেন। '
              'বিল্ট-ইন ক্যাটাগরি মুছলে তা আর্কাইভ হয়, তাই পুরোনো আইটেম নষ্ট হয় না।',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.6),
                fontSize: 10.5,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
