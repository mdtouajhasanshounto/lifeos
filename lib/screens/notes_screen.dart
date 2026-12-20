import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:lifeos/models/note.dart';
import 'package:lifeos/models/expense.dart';
import 'package:lifeos/services/note_markup.dart';
import 'package:lifeos/services/note_meta.dart';
import 'package:lifeos/services/notes_media.dart';
import 'package:lifeos/services/ai_enhancer.dart';
import 'package:lifeos/services/note_ai.dart';
import 'package:lifeos/widgets/ai_key_gate.dart';
import 'package:lifeos/services/ai_tree_store.dart';
import 'package:lifeos/services/text_normalizer.dart';
import 'package:lifeos/services/market_parser.dart';
import 'package:lifeos/services/tree_text_parser.dart';
import 'package:lifeos/services/bazar_note.dart';
import 'package:lifeos/screens/ai_view_screen.dart';
import 'package:lifeos/screens/bazar_screen.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/beautified_tree_card.dart';
import 'package:lifeos/widgets/command_sheet.dart';
import 'package:lifeos/widgets/markup_text.dart';
import 'package:lifeos/widgets/multi_box_listenable.dart';
import 'package:lifeos/widgets/private_note_lock.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';
import 'package:lifeos/services/clipboard_capture.dart';

TreeBlueprint marketSectionsBlueprint(List<MarketSection> sections) {
  final nodes = <TreeNode>[];
  for (final sec in sections) {
    if (sec.items.isEmpty) continue;
    nodes.add(
      TreeNode(
        text: sec.hasTitle ? sec.title! : 'বাজার',
        emoji: sec.hasTitle ? '📅' : '🛒',
        children: sec.items
            .map(
              (it) => TreeNode(
                text:
                    '${stripMarkup(it.label)}'
                    '${it.hasQty ? ' — ${it.qtyText} × ${it.priceText}' : ''}',
                emoji: it.emoji,
                children: [],
              ),
            )
            .toList(),
      ),
    );
  }
  return TreeBlueprint(
    title: 'বাজার',
    titleEmoji: '🛒',
    nodes: nodes,
    fixCount: 0,
    wasEmpty: false,
  );
}

String marketDayChipsText(MarketSection sec) =>
    '${sec.emoji} ${sec.hasTitle ? sec.title : 'বাজার'} → ${sec.subtotalText}';

/// Editor sheet খোলার একটাই পথ — তালিকা ও preview দুই জায়গা থেকেই।
Future<void> openNoteEditorSheet(
  BuildContext context,
  Note? note, {
  String? folder,
}) {
  final c = AppTheme.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => _NoteEditorSheet(c: c, note: note, initialFolder: folder),
  );
}

Future<void> copyWholeNote(BuildContext context, Note note) async {
  await Clipboard.setData(
    ClipboardData(text: plainNoteText(note.title, note.content)),
  );
  if (context.mounted) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('পুরো নোট copy হয়েছে'),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }
}

Future<void> shareWholeNote(Note note) async {
  try {
    await SharePlus.instance.share(
      ShareParams(
        text: plainNoteText(note.title, note.content),
        subject: note.title,
      ),
    );
  } catch (_) {
    await ClipboardCapture.shareText(plainNoteText(note.title, note.content));
  }
}

class NotesScreen extends StatefulWidget {
  const NotesScreen({super.key});

  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

enum _NoteFilter { all, pinned, folder, tag, market }

class _NotesScreenState extends State<NotesScreen> {
  final _searchController = TextEditingController();
  final _quickController = TextEditingController();
  String _searchQuery = '';
  _NoteFilter _filter = _NoteFilter.all;
  String? _folder;
  String? _tag;

  /// বাজার হিসাব প্রতি build-এ আবার parse নয় — note বদলালেই নতুন হিসাব।
  final _marketCache = <String, List<MarketSection>>{};

  static const _accents = [
    Color(0xFFFFD782),
    Color(0xFF7EE2B8),
    Color(0xFF93C5FD),
    Color(0xFFF9A8D4),
    Color(0xFFC4B5FD),
    Color(0xFFFDBA74),
  ];
  static const _decors = [
    Icons.local_florist_rounded,
    Icons.flutter_dash_rounded,
    Icons.eco_rounded,
    Icons.spa_rounded,
  ];

  @override
  void dispose() {
    _searchController.dispose();
    _quickController.dispose();
    super.dispose();
  }

  Color _accentFor(Note n) {
    final saved = NoteMeta.getColor(n.id);
    if (saved != null) return Color(saved);
    return _accents[n.id.hashCode.abs() % _accents.length];
  }

  List<MarketSection> _sectionsCached(Note n) {
    final key = '${n.id}:${n.updatedAt.millisecondsSinceEpoch}';
    return _marketCache.putIfAbsent(key, () => _marketSections(n));
  }

  void _openEditor(Note? note, {String? folder}) =>
      openNoteEditorSheet(context, note, folder: folder);

  /// তালিকা থেকে চাপ দিলে আগে preview (পড়ার পেজ), Edit সেখান থেকে।
  void _openPreview(Note note) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => NotePreviewPage(noteId: note.id)),
    );
  }

  void _quickAdd() {
    final raw = _quickController.text.trim();
    if (raw.isEmpty) return;
    final lines = raw.split('\n');
    final now = DateTime.now();
    Hive.box<Note>('notes').add(
      Note(
        id: now.millisecondsSinceEpoch.toString(),
        title: lines.first.trim(),
        content: lines.length > 1 ? lines.skip(1).join('\n').trim() : '',
        createdAt: now,
        updatedAt: now,
      ),
    );
    _quickController.clear();
    setState(() => _filter = _NoteFilter.all);
  }

  void _deleteWithUndo(Note note) {
    final copy = Note(
      id: note.id,
      title: note.title,
      content: note.content,
      category: note.category,
      createdAt: note.createdAt,
      updatedAt: note.updatedAt,
      isPinned: note.isPinned,
      isArchived: note.isArchived,
      tags: List.of(note.tags),
    );
    note.delete();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('নোট মুছে ফেলা হয়েছে'),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: 'ফেরত আনুন',
            onPressed: () => Hive.box<Note>('notes').add(copy),
          ),
        ),
      );
  }

  Future<void> _longPressMenu(Note note) async {
    final c = AppTheme.of(context);
    final folders = <String>{
      YoutubeScriptNotes.folderName,
      for (final n in Hive.box<Note>('notes').values)
        if (n.category != null && n.category!.isNotEmpty) n.category!,
    }.toList()..sort();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
        decoration: BoxDecoration(
          color: c.surfaceColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: c.textSecondary.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              note.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            _menuRow(
              c,
              note.isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
              note.isPinned ? 'পিন খুলুন' : 'পিন করুন',
              () {
                note.isPinned = !note.isPinned;
                note.save();
                Navigator.pop(ctx);
              },
            ),
            _menuRow(c, Icons.content_copy_rounded, 'সব copy', () {
              Navigator.pop(ctx);
              copyWholeNote(context, note);
            }),
            _menuRow(c, Icons.share_rounded, 'Share', () {
              Navigator.pop(ctx);
              shareWholeNote(note);
            }),
            _menuRow(c, Icons.folder_rounded, 'ফোল্ডারে রাখুন', () async {
              Navigator.pop(ctx);
              final picked = await _pickFolder(note, folders);
              if (picked != null) {
                note.category = picked.isEmpty ? null : picked;
                note.save();
              }
            }),
            const SizedBox(height: 6),
            Text(
              'কার্ডের রং',
              style: TextStyle(fontSize: 12, color: c.textSecondary),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (final col in _accents)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: GestureDetector(
                      onTap: () {
                        NoteMeta.setColor(note.id, col.toARGB32());
                        Navigator.pop(ctx);
                        setState(() {});
                      },
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: col,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.35),
                          ),
                        ),
                      ),
                    ),
                  ),
                GestureDetector(
                  onTap: () {
                    NoteMeta.setColor(note.id, null);
                    Navigator.pop(ctx);
                    setState(() {});
                  },
                  child: Icon(
                    Icons.restart_alt_rounded,
                    size: 22,
                    color: c.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _menuRow(c, Icons.delete_outline_rounded, 'মুছে ফেলুন', () {
              Navigator.pop(ctx);
              _deleteWithUndo(note);
            }, danger: true),
          ],
        ),
      ),
    );
  }

  Widget _menuRow(
    AppColors c,
    IconData icon,
    String label,
    VoidCallback onTap, {
    bool danger = false,
  }) {
    final color = danger ? c.expense : c.textPrimary;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(
          children: [
            Icon(icon, size: 19, color: danger ? c.expense : c.primary),
            const SizedBox(width: 12),
            Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<String?> _pickFolder(Note note, List<String> folders) async {
    final c = AppTheme.of(context);
    final ctrl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surfaceColor,
        title: Text(
          'ফোল্ডার',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: c.textPrimary,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('কোনোটাই নয়'),
                  selected: note.category == null,
                  onSelected: (_) => Navigator.pop(ctx, ''),
                ),
                for (final f in folders)
                  ChoiceChip(
                    label: Text(f),
                    selected: note.category == f,
                    onSelected: (_) => Navigator.pop(ctx, f),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              style: TextStyle(color: c.textPrimary),
              decoration: InputDecoration(
                hintText: 'নতুন ফোল্ডারের নাম',
                hintStyle: TextStyle(color: c.textSecondary),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('বাতিল', style: TextStyle(color: c.textSecondary)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            style: ElevatedButton.styleFrom(backgroundColor: c.primary),
            child: const Text('রাখুন', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return AppBackground(
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Row(
                children: [
                  Text(
                    'নোট',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  _roundBtn(
                    c,
                    Icons.bolt_rounded,
                    c.glow,
                    () => showModalBottomSheet(
                      context: context,
                      isScrollControlled: true,
                      backgroundColor: Colors.transparent,
                      builder: (ctx) => const CommandSheet(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _roundBtn(
                    c,
                    Icons.add_rounded,
                    Colors.white,
                    () => _openEditor(null),
                    filled: true,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: _glassField(
                c,
                controller: _searchController,
                hint: 'নোট খুঁজুন…',
                icon: Icons.search_rounded,
                onChanged: (v) => setState(() => _searchQuery = v),
              ),
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  _chip(
                    c,
                    'সব',
                    Icons.notes_rounded,
                    _filter == _NoteFilter.all,
                    () => setState(() => _filter = _NoteFilter.all),
                  ),
                  _chip(
                    c,
                    'পিন করা',
                    Icons.push_pin_rounded,
                    _filter == _NoteFilter.pinned,
                    () => setState(() => _filter = _NoteFilter.pinned),
                  ),
                  _chip(
                    c,
                    'ফোল্ডার',
                    Icons.folder_rounded,
                    _filter == _NoteFilter.folder,
                    () => setState(() => _filter = _NoteFilter.folder),
                  ),
                  _chip(
                    c,
                    'ট্যাগ',
                    Icons.label_rounded,
                    _filter == _NoteFilter.tag,
                    () => setState(() => _filter = _NoteFilter.tag),
                  ),
                  _chip(
                    c,
                    'বাজার',
                    Icons.shopping_cart_rounded,
                    false,
                    () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const BazarHomeScreen(),
                      ),
                    ),
                  ),
                  _chip(
                    c,
                    'বাজার নোট',
                    Icons.receipt_long_rounded,
                    _filter == _NoteFilter.market,
                    () => setState(() => _filter = _NoteFilter.market),
                  ),
                ],
              ),
            ),
            Expanded(child: _list(c)),
            _quickBar(c),
          ],
        ),
      ),
    );
  }

  Widget _roundBtn(
    AppColors c,
    IconData icon,
    Color iconColor,
    VoidCallback onTap, {
    bool filled = false,
  }) {
    return Material(
      color: filled
          ? c.primary
          : Colors.white.withValues(alpha: c.isLight ? 0.55 : 0.08),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 38,
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: filled
                ? null
                : Border.all(
                    color: Colors.white.withValues(
                      alpha: c.isLight ? 0.6 : 0.14,
                    ),
                  ),
          ),
          child: Icon(icon, size: 20, color: iconColor),
        ),
      ),
    );
  }

  Widget _glassField(
    AppColors c, {
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    ValueChanged<String>? onChanged,
    VoidCallback? onSubmitted,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: c.isLight ? 0.55 : 0.07),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: Colors.white.withValues(alpha: c.isLight ? 0.6 : 0.13),
        ),
      ),
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        onSubmitted: (_) => onSubmitted?.call(),
        style: TextStyle(color: c.textPrimary, fontSize: 14),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(color: c.textSecondary, fontSize: 13),
          prefixIcon: Icon(icon, size: 19, color: c.textSecondary),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
        ),
      ),
    );
  }

  Widget _chip(
    AppColors c,
    String label,
    IconData icon,
    bool selected,
    VoidCallback onTap,
  ) {
    return Padding(
      padding: const EdgeInsets.only(right: 7),
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: selected
                ? c.primary.withValues(alpha: 0.22)
                : Colors.white.withValues(alpha: c.isLight ? 0.5 : 0.06),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected
                  ? c.primary.withValues(alpha: 0.65)
                  : Colors.white.withValues(alpha: c.isLight ? 0.55 : 0.12),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 14,
                color: selected ? c.primary : c.textSecondary,
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: selected ? c.textPrimary : c.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _quickBar(AppColors c) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
      child: Row(
        children: [
          Expanded(
            child: _glassField(
              c,
              controller: _quickController,
              hint: 'ঝটপট নোট লিখুন…',
              icon: Icons.edit_note_rounded,
              onSubmitted: _quickAdd,
            ),
          ),
          const SizedBox(width: 8),
          Material(
            color: const Color(0xFFFFD782),
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              onTap: _quickAdd,
              borderRadius: BorderRadius.circular(12),
              child: const SizedBox(
                width: 44,
                height: 44,
                child: Icon(Icons.add_rounded, color: Color(0xFF3A2E00)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _list(AppColors c) {
    // private/tag/serial/done থাকে note_meta box-এ — শুধু notes
    // শুনলে ব্যক্তিগত নোট চালু করলে তালিকায় সঙ্গে সঙ্গে দেখায় না।
    return MultiBoxListenable(
      listenables: [
        Hive.box<Note>('notes').listenable(),
        Hive.box('note_meta').listenable(),
      ],
      builder: (context) {
        final box = Hive.box<Note>('notes');
        final all = box.values.where((n) => !n.isArchived).toList();
        final folders = <String>{
          YoutubeScriptNotes.folderName,
          for (final n in all)
            if (n.category != null && n.category!.isNotEmpty) n.category!,
        }.toList()..sort();
        final tags = <String>{
          for (final n in all) ...NoteMeta.getTags(n.id),
        }.toList()..sort();

        bool matches(Note n) {
          switch (_filter) {
            case _NoteFilter.all:
              break;
            case _NoteFilter.pinned:
              if (!n.isPinned) return false;
            case _NoteFilter.folder:
              if (_folder != null && n.category != _folder) return false;
              if (_folder == null &&
                  (n.category == null || n.category!.isEmpty)) {
                return false;
              }
            case _NoteFilter.tag:
              final t = NoteMeta.getTags(n.id);
              if (_tag != null ? !t.contains(_tag) : t.isEmpty) return false;
            case _NoteFilter.market:
              if (!_isMarketNote(n)) return false;
          }
          return noteMatchesQuery(
            title: n.title,
            plainContent: stripMarkup(n.content),
            tags: NoteMeta.getTags(n.id),
            folder: n.category,
            query: _searchQuery,
          );
        }

        final notes = all.where(matches).toList()
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

        if (_filter == _NoteFilter.folder &&
            _folder == YoutubeScriptNotes.folderName) {
          return _youtubeScriptList(c, all, folders);
        }

        final subChips = <Widget>[];
        if (_filter == _NoteFilter.folder && folders.isNotEmpty) {
          subChips.add(
            _chip(
              c,
              'সব ফোল্ডার',
              Icons.folder_open_rounded,
              _folder == null,
              () => setState(() => _folder = null),
            ),
          );
          for (final f in folders) {
            subChips.add(
              _chip(
                c,
                f,
                Icons.folder_rounded,
                _folder == f,
                () => setState(() => _folder = f),
              ),
            );
          }
        }
        if (_filter == _NoteFilter.tag && tags.isNotEmpty) {
          subChips.add(
            _chip(
              c,
              'সব ট্যাগ',
              Icons.label_outline_rounded,
              _tag == null,
              () => setState(() => _tag = null),
            ),
          );
          for (final t in tags) {
            subChips.add(
              _chip(
                c,
                '#$t',
                Icons.label_rounded,
                _tag == t,
                () => setState(() => _tag = t),
              ),
            );
          }
        }

        if (notes.isEmpty) {
          return Column(
            children: [
              if (subChips.isNotEmpty) _subChipRow(subChips),
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.sticky_note_2_outlined,
                        size: 52,
                        color: c.textSecondary.withValues(alpha: 0.35),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _searchQuery.isNotEmpty
                            ? 'খুঁজে পাওয়া যায়নি'
                            : 'কোনো নোট নেই — নিচে ঝটপট লিখুন',
                        style: TextStyle(fontSize: 14, color: c.textSecondary),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        }

        final now = DateTime.now();
        final pinned = _filter == _NoteFilter.all
            ? notes.where((n) => n.isPinned).toList()
            : <Note>[];
        final rest = notes.where((n) => !pinned.contains(n)).toList();
        final groups = <String, List<Note>>{};
        for (final n in rest) {
          groups.putIfAbsent(noteDayGroup(n.updatedAt, now), () => []).add(n);
        }

        var order = 0;
        Widget section(String title, IconData icon, List<Note> items) {
          if (items.isEmpty)
            return const SliverToBoxAdapter(child: SizedBox.shrink());
          return SliverMainAxisGroup(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
                  child: Row(
                    children: [
                      Icon(icon, size: 14, color: c.textSecondary),
                      const SizedBox(width: 6),
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: c.textSecondary,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${items.length}টি',
                        style: TextStyle(
                          fontSize: 11,
                          color: c.textSecondary.withValues(alpha: 0.7),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 9,
                    crossAxisSpacing: 9,
                    mainAxisExtent: 122,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, i) => _noteCard(c, items[i], order++),
                    childCount: items.length,
                  ),
                ),
              ),
            ],
          );
        }

        return CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            if (subChips.isNotEmpty)
              SliverToBoxAdapter(child: _subChipRow(subChips)),
            section('পিন করা', Icons.push_pin_rounded, pinned),
            section('আজ', Icons.today_rounded, groups['আজ'] ?? const []),
            section(
              'গতকাল',
              Icons.history_rounded,
              groups['গতকাল'] ?? const [],
            ),
            section(
              'আগের',
              Icons.calendar_month_rounded,
              groups['আগের'] ?? const [],
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 16)),
          ],
        );
      },
    );
  }

  String _bnNum(int v) {
    const digits = ['০', '১', '২', '৩', '৪', '৫', '৬', '৭', '৮', '৯'];
    return v.toString().split('').map((ch) {
      final i = int.tryParse(ch);
      return i == null ? ch : digits[i];
    }).join();
  }

  /// YouTube Script folder: serial অনুযায়ী সাজানো তালিকা, tick দিয়ে
  /// শেষ চিহ্ন (মুছে না, হালকা দেখায়), ওপরে মোট/শেষ/বাকি হিসাব।
  Widget _youtubeScriptList(AppColors c, List<Note> all, List<String> folders) {
    var scripts = YoutubeScriptNotes.sorted(all);
    if (_searchQuery.isNotEmpty) {
      scripts = scripts
          .where(
            (n) => noteMatchesQuery(
              title: n.title,
              plainContent: stripMarkup(n.content),
              tags: NoteMeta.getTags(n.id),
              folder: n.category,
              query: _searchQuery,
            ),
          )
          .toList();
    }
    final total = YoutubeScriptNotes.sorted(all).length;
    final doneCount = YoutubeScriptNotes.sorted(all)
        .where((n) => YoutubeScriptNotes.isDone(n.id))
        .length;
    final accent = const Color(0xFFE11D48);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
      children: [
        _subChipRow([
          _chip(
            c,
            'সব ফোল্ডার',
            Icons.folder_open_rounded,
            false,
            () => setState(() => _folder = null),
          ),
          for (final f in folders)
            _chip(
              c,
              f,
              f == YoutubeScriptNotes.folderName
                  ? Icons.smart_display_rounded
                  : Icons.folder_rounded,
              _folder == f,
              () => setState(() => _folder = f),
            ),
        ]),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: c.cardColor,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.textSecondary.withValues(alpha: 0.25)),
          ),
          child: Row(
            children: [
              Icon(Icons.smart_display_rounded, size: 20, color: accent),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'মোট ${_bnNum(total)}টা · শেষ ${_bnNum(doneCount)}টা · '
                  'বাকি ${_bnNum(total - doneCount)}টা',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (scripts.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Text(
              'এখনো কোনো script নেই — Creator Studio থেকে save করলে '
              'এখানে serial অনুযায়ী যোগ হবে, বা নিচে হাতে লিখে যোগ করো।',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: c.textSecondary),
            ),
          ),
        for (final note in scripts) _scriptTile(c, note, accent),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: () =>
              _openEditor(null, folder: YoutubeScriptNotes.folderName),
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('নতুন script লিখুন'),
        ),
      ],
    );
  }

  Widget _scriptTile(AppColors c, Note note, Color accent) {
    final done = YoutubeScriptNotes.isDone(note.id);
    final serial = YoutubeScriptNotes.serialOf(note.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Opacity(
        opacity: done ? 0.55 : 1,
        child: Container(
          decoration: BoxDecoration(
            color: c.cardColor,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: done
                  ? accent.withValues(alpha: 0.5)
                  : c.textSecondary.withValues(alpha: 0.22),
            ),
          ),
          child: Row(
            children: [
              const SizedBox(width: 10),
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  serial == null ? '—' : _bnNum(serial),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    color: accent,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: InkWell(
                  onTap: () => _openPreview(note),
                  onLongPress: () => _longPressMenu(note),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          note.title.isEmpty ? 'শিরোনামহীন script' : note.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: c.textPrimary,
                            decoration: done
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          done ? 'শেষ ✓' : stripMarkup(note.content),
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
                ),
              ),
              IconButton(
                tooltip: done ? 'Tick তোলো' : 'শেষ — tick দাও',
                icon: Icon(
                  done
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: done ? accent : c.textSecondary,
                ),
                onPressed: () {
                  YoutubeScriptNotes.setDone(note.id, !done);
                  setState(() {});
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _subChipRow(List<Widget> chips) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Row(children: chips),
    );
  }

  Widget _noteCard(AppColors c, Note note, int order) {
    final accent = _accentFor(note);
    final isPrivate = NoteMeta.isPrivate(note.id);
    final tags = NoteMeta.getTags(note.id);
    final progress = checklistProgress(note.content);
    final marketItems = _sectionsCached(note).expand((s) => s.items).toList();
    final saved = AiTreeStore.get(note.id, task: false);
    final hasTree = saved != null && saved.blueprint.hasNodes;
    final decor = _decors[note.id.hashCode.abs() % _decors.length];

    final card = ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.white.withValues(alpha: c.isLight ? 0.6 : 0.085),
              accent.withValues(alpha: c.isLight ? 0.14 : 0.07),
            ],
          ),
          border: Border.all(
            color: note.isPinned
                ? accent.withValues(alpha: 0.55)
                : Colors.white.withValues(alpha: c.isLight ? 0.6 : 0.13),
          ),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Stack(
          children: [
            Positioned(
              right: -8,
              top: -10,
              child: RepaintBoundary(
                child: _SwayingNoteDecor(icon: decor, color: accent),
              ),
            ),
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: Container(width: 3.5, color: accent),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 10, 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          note.title.isEmpty ? 'শিরোনামহীন' : note.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: c.textPrimary,
                          ),
                        ),
                      ),
                      if (note.isPinned)
                        Icon(Icons.push_pin_rounded, size: 14, color: accent),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Expanded(
                    child: Text(
                      isPrivate
                          ? 'ব্যক্তিগত নোট — PIN দিয়ে খুলুন'
                          : stripMarkup(note.content),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.45,
                        color: c.textSecondary,
                      ),
                    ),
                  ),
                  if (progress.total > 0) ...[
                    Row(
                      children: [
                        Icon(Icons.checklist_rounded, size: 12, color: accent),
                        const SizedBox(width: 4),
                        Text(
                          '${progress.done}/${progress.total}',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: c.textSecondary,
                          ),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: LinearProgressIndicator(
                              value: progress.done / progress.total,
                              minHeight: 4,
                              backgroundColor: Colors.white.withValues(
                                alpha: 0.14,
                              ),
                              valueColor: AlwaysStoppedAnimation(accent),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                  ],
                  Row(
                    children: [
                      Text(
                        _timeLabel(note.updatedAt),
                        style: TextStyle(
                          fontSize: 10,
                          color: c.textSecondary.withValues(alpha: 0.8),
                        ),
                      ),
                      if (tags.isNotEmpty)
                        Expanded(
                          child: Text(
                            '  #${tags.first}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 10, color: accent),
                          ),
                        )
                      else
                        const Spacer(),
                      if (marketItems.isNotEmpty)
                        GestureDetector(
                          onTap: () => _showMarketTree(note),
                          child: Icon(
                            Icons.shopping_cart_rounded,
                            size: 14,
                            color: c.income,
                          ),
                        ),
                      if (hasTree) ...[
                        const SizedBox(width: 7),
                        GestureDetector(
                          onTap: () => _openAiView(note),
                          child: Icon(
                            Icons.auto_awesome_rounded,
                            size: 14,
                            color: c.glow,
                          ),
                        ),
                      ],
                      if (_mediaCount(note.id) > 0) ...[
                        const SizedBox(width: 7),
                        Icon(
                          Icons.attach_file_rounded,
                          size: 13,
                          color: c.textSecondary,
                        ),
                      ],
                      if (isPrivate) ...[
                        const SizedBox(width: 7),
                        Icon(Icons.lock_rounded, size: 13, color: accent),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    final dismissible = Dismissible(
      key: ValueKey('note-${note.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 18),
        decoration: BoxDecoration(
          color: c.expense.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Icon(Icons.delete_rounded, color: Colors.white),
      ),
      onDismissed: (_) => _deleteWithUndo(note),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _openPreview(note),
          onLongPress: () => _longPressMenu(note),
          child: card,
        ),
      ),
    );

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 380 + (order % 8) * 60),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 12 * (1 - t)),
          child: child,
        ),
      ),
      child: dismissible,
    );
  }

  String _timeLabel(DateTime d) {
    final now = DateTime.now();
    final group = noteDayGroup(d, now);
    if (group == 'আজ') return DateFormat('h:mm a').format(d);
    if (group == 'গতকাল') return 'গতকাল';
    return DateFormat('d MMM').format(d);
  }

  bool _isMarketNote(Note n) {
    if (!RegExp(r'[০-৯0-9]').hasMatch(n.content)) return false;
    return _sectionsCached(n).any((s) => s.items.isNotEmpty);
  }

  static String _visibleText(String raw) {
    final moved = raw.replaceAll(RegExp(r'\*\*(.+?)\*\*'), r'$1');
    return moved.replaceAll(RegExp(r'[#>*_~`]'), '');
  }

  List<MarketSection> _marketSections(Note n) =>
      parseMarketSections(_visibleText(n.content));

  void _showMarketTree(Note note) {
    final c = AppTheme.of(context);
    final sections = _marketSections(note);
    final items = sections.expand((s) => s.items).toList();
    if (items.isEmpty) return;
    final bp = marketSectionsBlueprint(sections);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => Container(
        height: MediaQuery.of(context).size.height * 0.62,
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        decoration: BoxDecoration(
          color: c.surfaceColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text('🛒', style: TextStyle(fontSize: 18)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    note.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  marketTotalText(items),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: c.income,
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: Icon(Icons.close_rounded, color: c.textSecondary),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${DateFormat('dd MMM yyyy').format(note.updatedAt)} • ${sections.length}টি কলাম • ${items.length}টি আইটেম',
              style: TextStyle(fontSize: 11, color: c.textSecondary),
            ),
            const SizedBox(height: 10),
            if (sections.length > 1)
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final sec in sections)
                    if (sec.items.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: c.income.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          marketDayChipsText(sec),
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: c.textPrimary,
                          ),
                        ),
                      ),
                ],
              ),
            const SizedBox(height: 10),
            Expanded(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                child: bp.hasNodes
                    ? BeautifiedTreeCard(
                        raw: note.content,
                        blueprint: bp,
                        animate: true,
                      )
                    : const SizedBox.shrink(),
              ),
            ),
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    c.income.withValues(alpha: 0.16),
                    c.glow.withValues(alpha: 0.07),
                  ],
                ),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: c.income.withValues(alpha: 0.35)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    '🧮 মোট খরচ',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    marketTotalText(items),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: c.income,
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

  int _mediaCount(String id) {
    final box = Hive.box('notes_media');
    final v = box.get(id);
    if (v is List && v.isNotEmpty) return v.length;
    return 0;
  }

  void _openAiView(Note note) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AiViewScreen(noteId: note.id, content: note.content),
      ),
    );
  }
}

/// কার্ডের ভেতরে ফুল/প্রজাপতি নকশা — clip করা, বাইরে যায় না।
/// স্থির (আগে প্রতিটা কার্ডে অনন্ত দোলা চলত, scroll lag হতো)।

/// নোট preview পেজ — তালিকা থেকে চাপ দিলে আগে এটা খোলে (পড়ার মতো),
/// Edit এখান থেকে। Checklist tick এখান থেকেই দেওয়া যায়; tick দিলে item
/// নিচে "শেষ হয়েছে" অংশে যায়, uncheck দিলে আগের জায়গায় ফিরে আসে।
/// লেখা select করে অংশ copy, "সব copy" পুরো নোট, লিংক/ফোন নম্বরে চাপ
/// দিলে খোলে।
class NotePreviewPage extends StatefulWidget {
  final String noteId;
  const NotePreviewPage({super.key, required this.noteId});

  @override
  State<NotePreviewPage> createState() => _NotePreviewPageState();
}

class _NotePreviewPageState extends State<NotePreviewPage> {
  bool _doneExpanded = true;
  bool _unlocked = true;
  final _recognizers = <TapGestureRecognizer>[];

  Note? get _note {
    for (final n in Hive.box<Note>('notes').values) {
      if (n.id == widget.noteId) return n;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    if (NoteMeta.isPrivate(widget.noteId)) {
      _unlocked = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _promptPin());
    }
  }

  @override
  void dispose() {
    for (final r in _recognizers) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> _promptPin() async {
    if (!mounted) return;
    // PIN সেট না থাকলে আগে নতুন PIN বসিয়ে তারপর খোলে, লেখা ফাঁস হয় না।
    final ok = await showPrivateNoteLock(context, createPin: !NoteMeta.hasPin);
    if (!mounted) return;
    if (ok == true) {
      setState(() => _unlocked = true);
    } else {
      Navigator.pop(context);
    }
  }

  String _bn(int v) {
    const digits = ['০', '১', '২', '৩', '৪', '৫', '৬', '৭', '৮', '৯'];
    return v
        .toString()
        .split('')
        .map((ch) => int.tryParse(ch) == null ? ch : digits[int.parse(ch)])
        .join();
  }

  void _toggleCheck(Note note, int line) {
    note.content = toggleCheckLine(note.content, line);
    note.updatedAt = DateTime.now();
    note.save();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    // আগের build-এর link recognizer গুলো ফ্রেম শেষে ছাড়া হয়।
    final old = List<TapGestureRecognizer>.of(_recognizers);
    _recognizers.clear();
    if (old.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final r in old) {
          r.dispose();
        }
      });
    }
    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: ValueListenableBuilder(
            valueListenable: Hive.box<Note>('notes').listenable(),
            builder: (context, Box<Note> box, _) {
              final note = _note;
              if (note == null) {
                return Center(
                  child: Text(
                    'নোটটা আর নেই',
                    style: TextStyle(color: c.textSecondary),
                  ),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _header(c, note),
                  Expanded(
                    child: _unlocked
                        ? _body(c, note)
                        : Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.lock_rounded,
                                  size: 44,
                                  color: c.textSecondary,
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'ব্যক্তিগত নোট — PIN দিয়ে খুলুন',
                                  style: TextStyle(color: c.textSecondary),
                                ),
                              ],
                            ),
                          ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _header(AppColors c, Note note) {
    final tags = NoteMeta.getTags(note.id);
    final isScript = YoutubeScriptNotes.isScript(note);
    final serial = isScript ? YoutubeScriptNotes.serialOf(note.id) : null;
    final scriptDone = isScript && YoutubeScriptNotes.isDone(note.id);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'ফিরে যান',
                icon: Icon(Icons.arrow_back_rounded, color: c.textPrimary),
                onPressed: () => Navigator.pop(context),
              ),
              Expanded(
                child: Text(
                  note.title.isEmpty ? 'শিরোনামহীন' : note.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
                  ),
                ),
              ),
              if (note.isPinned)
                Icon(Icons.push_pin_rounded, size: 18, color: c.glow),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (note.category != null && note.category!.isNotEmpty)
                  _chip(c, Icons.folder_rounded, note.category!),
                if (serial != null)
                  _chip(
                    c,
                    Icons.smart_display_rounded,
                    'Serial ${_bn(serial)}${scriptDone ? ' · শেষ ✓' : ''}',
                  ),
                _chip(
                  c,
                  Icons.schedule_rounded,
                  DateFormat('d MMM yyyy, h:mm a').format(note.updatedAt),
                ),
                for (final t in tags) _chip(c, Icons.label_rounded, '#$t'),
                if (NoteMeta.isPrivate(note.id))
                  _chip(c, Icons.lock_rounded, 'ব্যক্তিগত'),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: _unlocked
                      ? () async {
                          await openNoteEditorSheet(context, note);
                          if (mounted) setState(() {});
                        }
                      : null,
                  icon: const Icon(Icons.edit_rounded, size: 17),
                  label: const Text('Edit'),
                ),
                OutlinedButton.icon(
                  onPressed: _unlocked
                      ? () => copyWholeNote(context, note)
                      : null,
                  icon: const Icon(Icons.content_copy_rounded, size: 17),
                  label: const Text('সব copy'),
                ),
                OutlinedButton.icon(
                  onPressed: _unlocked ? () => shareWholeNote(note) : null,
                  icon: const Icon(Icons.share_rounded, size: 17),
                  label: const Text('Share'),
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    note.isPinned = !note.isPinned;
                    note.save();
                    setState(() {});
                  },
                  icon: Icon(
                    note.isPinned
                        ? Icons.push_pin_rounded
                        : Icons.push_pin_outlined,
                    size: 17,
                  ),
                  label: Text(note.isPinned ? 'পিন খুলুন' : 'Pin'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(AppColors c, IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: c.cardColor,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: c.textSecondary.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: c.textSecondary),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(fontSize: 11.5, color: c.textSecondary)),
        ],
      ),
    );
  }

  Widget _body(AppColors c, Note note) {
    final progress = checklistProgress(note.content);
    final lines = note.content.replaceAll('\r\n', '\n').split('\n');
    final doneLines = <int>[];
    final children = <Widget>[];

    if (progress.total > 0) {
      children.add(
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: c.cardColor,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.textSecondary.withValues(alpha: 0.25)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.checklist_rounded, size: 18, color: c.income),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${_bn(progress.done)} / ${_bn(progress.total)} শেষ '
                      'হয়েছে · বাকি ${_bn(progress.total - progress.done)}টা',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: LinearProgressIndicator(
                  value: progress.done / progress.total,
                  minHeight: 6,
                  backgroundColor: c.textSecondary.withValues(alpha: 0.18),
                  valueColor: AlwaysStoppedAnimation(c.income),
                ),
              ),
            ],
          ),
        ),
      );
      children.add(const SizedBox(height: 14));
    }

    if (note.content.trim().isEmpty) {
      children.add(
        Text(
          'এই নোটে এখনো কিছু লেখা নেই — Edit চেপে লিখুন।',
          style: TextStyle(fontSize: 14, color: c.textSecondary),
        ),
      );
    }

    for (var i = 0; i < lines.length; i++) {
      final parsed = _parseLine(lines[i]);
      if (parsed.checklist && parsed.checked) {
        doneLines.add(i);
        continue;
      }
      children.add(_lineWidget(c, note, i, parsed));
    }

    if (doneLines.isNotEmpty) {
      children.add(const SizedBox(height: 16));
      children.add(
        InkWell(
          onTap: () => setState(() => _doneExpanded = !_doneExpanded),
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: c.cardColor,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: c.textSecondary.withValues(alpha: 0.25),
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.done_all_rounded, size: 17, color: c.income),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'শেষ হয়েছে (${_bn(doneLines.length)}টা)',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                ),
                Icon(
                  _doneExpanded
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  color: c.textSecondary,
                ),
              ],
            ),
          ),
        ),
      );
      if (_doneExpanded) {
        children.add(const SizedBox(height: 8));
        for (final i in doneLines) {
          children.add(_lineWidget(c, note, i, _parseLine(lines[i])));
        }
      }
    }

    final media = Hive.box('notes_media').get(note.id);
    final mediaCount = media is List ? media.length : 0;
    if (mediaCount > 0) {
      children.add(const SizedBox(height: 16));
      children.add(
        _chip(
          c,
          Icons.attach_file_rounded,
          'সংযুক্তি ${_bn(mediaCount)}টা — Edit-এ দেখুন',
        ),
      );
    }

    children.add(const SizedBox(height: 12));
    children.add(
      Text(
        'লেখা চেপে ধরে select করে অংশ copy করা যায়।',
        style: TextStyle(
          fontSize: 11.5,
          color: c.textSecondary.withValues(alpha: 0.8),
        ),
      ),
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: children,
    );
  }

  ({bool checklist, bool checked, String text, String kind}) _parseLine(
    String raw,
  ) {
    final t = raw.trimLeft();
    final chk = RegExp(r'^(?:[-*+]\s+)?(☐|☑|\[\s?\]|\[x\])\s+(.*)$')
        .firstMatch(t);
    if (chk != null) {
      return (
        checklist: true,
        checked: chk.group(1) == '☑' || chk.group(1) == '[x]',
        text: chk.group(2)!,
        kind: 'check',
      );
    }
    if (t.startsWith('### ')) {
      return (
        checklist: false,
        checked: false,
        text: t.substring(4),
        kind: 'h3',
      );
    }
    if (t.startsWith('## ')) {
      return (
        checklist: false,
        checked: false,
        text: t.substring(3),
        kind: 'h2',
      );
    }
    if (t.startsWith('# ')) {
      return (
        checklist: false,
        checked: false,
        text: t.substring(2),
        kind: 'h1',
      );
    }
    if (t.startsWith('> ')) {
      return (
        checklist: false,
        checked: false,
        text: t.substring(2),
        kind: 'quote',
      );
    }
    if (RegExp(r'^[-*+]\s+').hasMatch(t)) {
      return (
        checklist: false,
        checked: false,
        text: t.replaceFirst(RegExp(r'^[-*+]\s+'), ''),
        kind: 'bullet',
      );
    }
    final num = RegExp(r'^(\d+)[.)]\s+(.*)$').firstMatch(t);
    if (num != null) {
      return (
        checklist: false,
        checked: false,
        text: '${num.group(1)}. ${num.group(2)}',
        kind: 'numbered',
      );
    }
    return (checklist: false, checked: false, text: raw, kind: 'plain');
  }

  Widget _lineWidget(
    AppColors c,
    Note note,
    int index,
    ({bool checklist, bool checked, String text, String kind}) parsed,
  ) {
    if (parsed.text.trim().isEmpty && !parsed.checklist) {
      return const SizedBox(height: 8);
    }
    if (parsed.text.trim() == '---' || parsed.text.trim() == '***') {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Container(
          height: 1.4,
          decoration: BoxDecoration(
            color: c.textSecondary.withValues(alpha: 0.25),
            borderRadius: BorderRadius.circular(1),
          ),
        ),
      );
    }
    final inherited = DefaultTextStyle.of(context).style;
    var base = TextStyle(
      fontSize: 15,
      height: 1.55,
      color: c.textPrimary,
      fontFamily: inherited.fontFamily,
      fontFamilyFallback: inherited.fontFamilyFallback,
    );
    switch (parsed.kind) {
      case 'h1':
        base = base.copyWith(fontSize: 22, fontWeight: FontWeight.w800);
      case 'h2':
        base = base.copyWith(fontSize: 19, fontWeight: FontWeight.w700);
      case 'h3':
        base = base.copyWith(fontSize: 16.5, fontWeight: FontWeight.w700);
      case 'quote':
        base = base.copyWith(
          fontStyle: FontStyle.italic,
          color: c.textSecondary,
        );
    }
    if (parsed.checklist && parsed.checked) {
      base = base.copyWith(
        color: c.textSecondary.withValues(alpha: 0.75),
        decoration: TextDecoration.lineThrough,
      );
    }
    final selectable = SelectableText.rich(
      TextSpan(style: base, children: _inlineSpans(c, parsed.text, base)),
      textScaler: MediaQuery.textScalerOf(context),
    );

    if (parsed.checklist) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: () => _toggleCheck(note, index),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(2, 2, 8, 6),
                child: Icon(
                  parsed.checked
                      ? Icons.check_box_rounded
                      : Icons.check_box_outline_blank_rounded,
                  size: 22,
                  color: parsed.checked ? c.income : c.textSecondary,
                ),
              ),
            ),
            Expanded(child: selectable),
          ],
        ),
      );
    }
    if (parsed.kind == 'bullet') {
      return Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1, right: 8),
              child: Text(
                '•',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: c.primary,
                ),
              ),
            ),
            Expanded(child: selectable),
          ],
        ),
      );
    }
    if (parsed.kind == 'quote') {
      return Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.only(left: 10),
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(color: c.primary.withValues(alpha: 0.6), width: 3),
          ),
        ),
        child: selectable,
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: selectable,
    );
  }

  static final _inlineRe = RegExp(
    r'(\*\*([^*]+)\*\*)|(\*([^*]+)\*)|(__([^_]+)__)|(<big>([^<]*)</big>)|(<small>([^<]*)</small>)|(<b>([^<]*)</b>)|(<i>([^<]*)</i>)|(<u>([^<]*)</u>)',
  );

  List<TextSpan> _inlineSpans(AppColors c, String s, TextStyle base) {
    final spans = <TextSpan>[];
    var pos = 0;
    for (final m in _inlineRe.allMatches(s)) {
      if (m.start > pos) {
        spans.addAll(_linkSpans(c, s.substring(pos, m.start), base));
      }
      pos = m.end;
      var style = base;
      String text = '';
      if (m.group(1) != null) {
        text = m.group(2)!;
        style = base.copyWith(fontWeight: FontWeight.w700);
      } else if (m.group(3) != null) {
        text = m.group(4)!;
        style = base.copyWith(fontStyle: FontStyle.italic);
      } else if (m.group(5) != null) {
        text = m.group(6)!;
        style = base.copyWith(decoration: TextDecoration.underline);
      } else if (m.group(7) != null) {
        text = m.group(8)!;
        style = base.copyWith(fontSize: (base.fontSize ?? 15) + 4);
      } else if (m.group(9) != null) {
        text = m.group(10)!;
        style = base.copyWith(
          fontSize: ((base.fontSize ?? 15) - 2).clamp(10.0, 30.0),
        );
      } else if (m.group(11) != null) {
        text = m.group(12)!;
        style = base.copyWith(fontWeight: FontWeight.w700);
      } else if (m.group(13) != null) {
        text = m.group(14)!;
        style = base.copyWith(fontStyle: FontStyle.italic);
      } else if (m.group(15) != null) {
        text = m.group(16)!;
        style = base.copyWith(decoration: TextDecoration.underline);
      }
      spans.addAll(_linkSpans(c, text, style));
    }
    if (pos < s.length) {
      spans.addAll(_linkSpans(c, s.substring(pos), base));
    }
    if (spans.isEmpty) spans.add(TextSpan(text: s, style: base));
    return spans;
  }

  static final _linkRe = RegExp(
    r'(https?://[^\s]+|www\.[^\s]+)|((?:\+?880|0)1[3-9](?:[-\s]?\d){8})',
  );

  List<TextSpan> _linkSpans(AppColors c, String s, TextStyle style) {
    final spans = <TextSpan>[];
    var pos = 0;
    for (final m in _linkRe.allMatches(s)) {
      if (m.start > pos) {
        spans.add(TextSpan(text: s.substring(pos, m.start), style: style));
      }
      pos = m.end;
      final raw = m.group(0)!;
      final isUrl = m.group(1) != null;
      // বাক্যের শেষের যতিচিহ্ন লিংকের অংশ নয়।
      var label = raw;
      var trail = '';
      while (label.isNotEmpty && '.,;:!?)]'.contains(label[label.length - 1])) {
        trail = label[label.length - 1] + trail;
        label = label.substring(0, label.length - 1);
      }
      final target = label;
      final recognizer = TapGestureRecognizer()
        ..onTap = () async {
          final ok = isUrl
              ? await ClipboardCapture.openUrl(
                  target.startsWith('www.') ? 'https://$target' : target,
                )
              : await ClipboardCapture.dial(
                  target.replaceAll(RegExp(r'[-\s]'), ''),
                );
          if (!ok && mounted) {
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(
                  content: Text('খোলা যায়নি: $target'),
                  behavior: SnackBarBehavior.floating,
                ),
              );
          }
        };
      _recognizers.add(recognizer);
      spans.add(
        TextSpan(
          text: label,
          style: style.copyWith(
            color: c.primary,
            decoration: TextDecoration.underline,
          ),
          recognizer: recognizer,
        ),
      );
      if (trail.isNotEmpty) {
        spans.add(TextSpan(text: trail, style: style));
      }
    }
    if (pos < s.length) {
      spans.add(TextSpan(text: s.substring(pos), style: style));
    }
    return spans;
  }
}

class _SwayingNoteDecor extends StatelessWidget {
  final IconData icon;
  final Color color;
  const _SwayingNoteDecor({required this.icon, required this.color});

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Transform.rotate(
        angle: -0.1,
        child: Icon(icon, size: 54, color: color.withValues(alpha: 0.13)),
      ),
    );
  }
}

class _MarkupController extends TextEditingController {
  final Color base;

  /// ভুলের জায়গা — লাল ঢেউ দাগ। নিজে বদলায় না, চাপ দিলে ঠিক হয়।
  List<NoteIssue> issues = const [];

  _MarkupController({required this.base, super.text});

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final baseStyle = (style ?? TextStyle(color: base)).copyWith(color: base);
    if (issues.isEmpty) {
      return MarkupText.renderInlineSpans(text, baseStyle);
    }
    final spans = <TextSpan>[];
    var pos = 0;
    for (final issue in issues) {
      if (issue.start < pos || issue.end > text.length) continue;
      if (issue.start > pos) {
        spans.add(TextSpan(text: text.substring(pos, issue.start)));
      }
      spans.add(
        TextSpan(
          text: text.substring(issue.start, issue.end),
          style: const TextStyle(
            decoration: TextDecoration.underline,
            decorationStyle: TextDecorationStyle.wavy,
            decorationColor: Color(0xFFFF5A4E),
            decorationThickness: 2,
          ),
        ),
      );
      pos = issue.end;
    }
    if (pos < text.length) spans.add(TextSpan(text: text.substring(pos)));
    return TextSpan(style: baseStyle, children: spans);
  }
}

/// Preview/test-এর জন্য editor খোলার পথ।
Widget noteEditorForPreview(AppColors c, Note? note) =>
    _NoteEditorSheet(c: c, note: note);

class _NoteEditorSheet extends StatefulWidget {
  final AppColors c;
  final Note? note;
  final String? initialFolder;

  const _NoteEditorSheet({
    required this.c,
    required this.note,
    this.initialFolder,
  });

  @override
  State<_NoteEditorSheet> createState() => _NoteEditorSheetState();
}

class _NoteEditorSheetState extends State<_NoteEditorSheet> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _contentCtrl;
  late String _id;
  bool _isNew = false;
  bool _preview = false;
  bool _recording = false;
  String _playingPath = '';
  String _lastContent = '';
  List<Map<String, String>> _media = [];
  List<String> _tags = [];
  List<(String, String)> _suggestions = [];
  final ScrollController _editorScroll = ScrollController();
  bool _private = false;
  bool _unlocked = true;
  EnhanceResult? _aiResult;
  String _aiForContent = '';
  bool _aiLoading = false;
  bool _pinned = false;
  String? _folder;
  int? _color;
  bool _dirty = false;
  bool _created = false;
  Timer? _autosaveTimer;
  Timer? _issueTimer;
  List<NoteIssue> _issues = const [];
  final Set<String> _dismissedIssues = {};
  final List<String> _undoStack = [];
  int _checkSeq = 0;
  String _lastCheckedText = '';
  bool _checkingIssues = false;
  String _initialTitle = '';
  String _initialContent = '';

  @override
  void initState() {
    super.initState();
    _isNew = widget.note == null;
    _id = widget.note?.id ?? DateTime.now().millisecondsSinceEpoch.toString();
    _titleCtrl = TextEditingController(text: widget.note?.title ?? '');
    _lastContent = widget.note?.content ?? '';
    _contentCtrl = _MarkupController(
      base: widget.c.textPrimary,
      text: _lastContent,
    );
    _contentCtrl.addListener(_onContentChanged);
    _titleCtrl.addListener(_markDirty);
    _initialTitle = _titleCtrl.text;
    _initialContent = _lastContent;
    _pinned = widget.note?.isPinned ?? false;
    _folder = widget.note?.category ?? widget.initialFolder;
    _created = widget.note != null;
    _color = NoteMeta.getColor(_id);
    _tags = NoteMeta.getTags(_id);
    _private = NoteMeta.isPrivate(_id);
    if (_private && widget.note != null) {
      _unlocked = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _promptPin());
    }
    _loadMedia();
    _loadSavedTree();
  }

  @override
  void dispose() {
    _autosaveTimer?.cancel();
    _issueTimer?.cancel();
    // Sheet যেভাবেই বন্ধ হোক, লেখা হারাবে না।
    if (_dirty) _persist();
    _titleCtrl.dispose();
    _contentCtrl.dispose();
    _editorScroll.dispose();
    super.dispose();
  }

  void _markDirty() {
    if (!_dirty && mounted) setState(() => _dirty = true);
    _scheduleAutosave();
  }

  void _scheduleAutosave() {
    _autosaveTimer?.cancel();
    _autosaveTimer = Timer(const Duration(milliseconds: 800), () {
      if (mounted && _dirty) _persist();
    });
  }

  /// আগের AI-সাজেশন থাকলে editor-এ আগে থেকেই দেখানো হয় (লেখা বদলানো হয় না)।
  void _loadSavedTree() {
    final saved = AiTreeStore.get(_id, task: false);
    if (saved == null) return;
    _aiResult = EnhanceResult(
      normalized: const NormalizedText(text: '', sentences: [], fixes: []),
      tree: saved.blueprint,
      usedOnline: saved.source != null && saved.source != 'offline',
      source: saved.source,
    );
    _aiForContent = _lastContent;
  }

  void _loadMedia() {
    final box = Hive.box('notes_media');
    final v = box.get(_id);
    if (v is List) {
      _media = v
          .whereType<Map>()
          .map((m) => {for (final e in m.entries) '${e.key}': '${e.value}'})
          .toList();
    }
  }

  /// P3+: ✨ AI বাটন — অফলাইন AI / ইন্টারনেট থাকলে Gemini, শেখা জমা হয়।
  Future<void> _runAi() async {
    final text = _contentCtrl.text.trim();
    if (text.isEmpty || _aiLoading) return;
    setState(() => _aiLoading = true);
    try {
      final r = await AiEnhancer.enhance(_contentCtrl.text, allowOnline: true);
      if (!mounted) return;
      setState(() {
        _aiResult = r;
        _aiForContent = _contentCtrl.text;
        _preview = true;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            r.usedOnline
                ? '🌐 AI দিয়ে সাজানো হলো'
                : '🤖 অফলাইন AI দিয়ে সাজানো হলো',
          ),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
          backgroundColor: r.usedOnline ? widget.c.secondary : widget.c.primary,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _aiResult = null;
        _preview = true;
      });
    } finally {
      if (mounted) setState(() => _aiLoading = false);
    }
  }

  void _snack(String msg, {Color? bg}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
          backgroundColor: bg ?? widget.c.primary,
        ),
      );
  }

  /// 🤖 AI ডিজাইন — আগে-পরে দেখিয়ে অনুমোদন, সরাসরি বদলায় না।
  Future<void> _aiDesign() async {
    if (_contentCtrl.text.trim().isEmpty) {
      if (mounted) _snack('আগে কিছু লিখুন — তারপর AI ডিজাইন কাজ করবে');
      return;
    }
    await _arrangeWithPreview(NoteArrangeStyle.beautiful);
  }

  // ── নোট AI: লাল দাগ, সাজাও, Banglish, আগেরটা ফেরত ──────────────

  void _scheduleIssueCheck() {
    _issueTimer?.cancel();
    // লেখা থামলে যাচাই — লিখতে লিখতে বিরক্ত করে না।
    _issueTimer = Timer(const Duration(milliseconds: 900), _checkIssues);
  }

  Future<void> _checkIssues() async {
    if (!mounted || !_unlocked) return;
    final text = _contentCtrl.text;
    if (text == _lastCheckedText) return;
    _lastCheckedText = text;
    final seq = ++_checkSeq;
    // Offline সঙ্গে সঙ্গে, AI থাকলে পরে মিলিয়ে।
    _setIssues(NoteAi.checkOffline(text));
    if (text.trim().length < 20) return;
    final readiness = await AiEnhancer.readiness();
    if (readiness != AiReadiness.ready || !mounted || seq != _checkSeq) {
      return;
    }
    setState(() => _checkingIssues = true);
    final found = await NoteAi.check(text);
    if (!mounted || seq != _checkSeq || _contentCtrl.text != text) {
      if (mounted) setState(() => _checkingIssues = false);
      return;
    }
    setState(() => _checkingIssues = false);
    _setIssues(found);
  }

  void _setIssues(List<NoteIssue> found) {
    final kept = found
        .where((i) => !_dismissedIssues.contains(i.original))
        .toList();
    _issues = kept;
    final ctrl = _contentCtrl;
    if (ctrl is _MarkupController) ctrl.issues = kept;
    if (mounted) setState(() {});
  }

  NoteIssue? get _selectedIssue {
    if (_issues.isEmpty) return null;
    final sel = _contentCtrl.selection;
    if (sel.isValid) {
      for (final issue in _issues) {
        if (sel.baseOffset >= issue.start && sel.baseOffset <= issue.end) {
          return issue;
        }
      }
    }
    return _issues.first;
  }

  void _pushUndo() {
    _undoStack.add(_contentCtrl.text);
    if (_undoStack.length > 20) _undoStack.removeAt(0);
  }

  void _undoAi() {
    if (_undoStack.isEmpty) return;
    final prev = _undoStack.removeLast();
    _contentCtrl.value = TextEditingValue(
      text: prev,
      selection: TextSelection.collapsed(offset: prev.length),
    );
    _lastCheckedText = '';
    _scheduleIssueCheck();
    _snack('আগের লেখা ফিরিয়ে আনা হয়েছে');
  }

  void _applyIssue(NoteIssue issue, String suggestion) {
    _pushUndo();
    final next = NoteAi.applyIssue(_contentCtrl.text, issue, suggestion);
    _contentCtrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(
        offset: (issue.start + suggestion.length).clamp(0, next.length),
      ),
    );
    _lastCheckedText = '';
    _setIssues(NoteAi.checkOffline(next));
    _scheduleIssueCheck();
  }

  void _dismissIssue(NoteIssue issue) {
    _dismissedIssues.add(issue.original);
    _setIssues(_issues.where((i) => i != issue).toList());
  }

  /// সব ভুল + বড় হাতের একবারে — আগে-পরে দেখিয়ে অনুমোদনে।
  Future<void> _fixAllWithPreview() async {
    final before = _contentCtrl.text;
    var issues = _issues;
    if (issues.isEmpty) issues = NoteAi.checkOffline(before);
    final (after, count) = NoteAi.applyAllIssues(before, issues);
    if (count == 0 || after == before) {
      _snack('ঠিক করার মতো ভুল পাওয়া যায়নি');
      return;
    }
    await _showBeforeAfter(
      title: 'সব একবারে ঠিক করুন ($countটি)',
      before: before,
      after: after,
      usedOnline: false,
      applyLabel: 'সব ঠিক বসান',
      onAgain: _fixAllWithPreview,
    );
    if (mounted) {
      _lastCheckedText = '';
      _setIssues(NoteAi.checkOffline(_contentCtrl.text));
      _scheduleIssueCheck();
    }
  }

  /// ✨ AI বোতাম — সাজাও ধরন, Banglish, ভুল যাচাই।
  Future<void> _openNoteAi() async {
    final text = _contentCtrl.text.trim();
    if (text.isEmpty) {
      _snack('আগে কিছু লিখুন — তারপর AI কাজ করবে');
      return;
    }
    final readiness = await AiEnhancer.readiness();
    if (!mounted) return;
    final c = widget.c;
    final banglish = NoteAi.looksBanglish(_contentCtrl.text);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        decoration: BoxDecoration(
          color: c.surfaceColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'সাজাও',
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w900,
                color: c.textPrimary,
              ),
            ),
            Text(
              'ধরন বেছে নিন, আগে-পরে দেখুন — অনুমোদন ছাড়া বদলাবে না',
              style: TextStyle(fontSize: 12.5, color: c.textSecondary),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final style in NoteArrangeStyle.values)
                  ChoiceChip(
                    label: Text(style.label),
                    selected: style == NoteArrangeStyle.beautiful,
                    onSelected: (_) {
                      Navigator.pop(ctx);
                      _arrangeWithPreview(style);
                    },
                    selectedColor: c.highPriority,
                    backgroundColor: c.cardColor,
                    labelStyle: TextStyle(
                      color: style == NoteArrangeStyle.beautiful
                          ? Colors.black
                          : c.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    side: BorderSide(
                      color: c.textSecondary.withValues(alpha: 0.3),
                    ),
                  ),
                if (banglish)
                  ChoiceChip(
                    label: const Text('Banglish > বাংলা'),
                    selected: false,
                    onSelected: (_) {
                      Navigator.pop(ctx);
                      _banglishWithPreview();
                    },
                    backgroundColor: c.cardColor,
                    labelStyle: TextStyle(
                      color: c.highPriority,
                      fontWeight: FontWeight.w800,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    side: BorderSide(color: c.highPriority),
                  ),
                ChoiceChip(
                  label: const Text('ভুল যাচাই'),
                  selected: false,
                  onSelected: (_) {
                    Navigator.pop(ctx);
                    _lastCheckedText = '';
                    _checkIssues();
                  },
                  backgroundColor: c.cardColor,
                  labelStyle: TextStyle(
                    color: c.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  side: BorderSide(
                    color: c.textSecondary.withValues(alpha: 0.3),
                  ),
                ),
                ChoiceChip(
                  label: const Text('AI সাজেশন কার্ড'),
                  selected: false,
                  onSelected: (_) {
                    Navigator.pop(ctx);
                    _runAi();
                  },
                  backgroundColor: c.cardColor,
                  labelStyle: TextStyle(
                    color: c.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  side: BorderSide(
                    color: c.textSecondary.withValues(alpha: 0.3),
                  ),
                ),
              ],
            ),
            if (readiness != AiReadiness.ready) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.cardColor,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: c.highPriority),
                ),
                child: Row(
                  children: [
                    Icon(Icons.key_rounded, color: c.highPriority, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        readiness == AiReadiness.onlineOff
                            ? 'Online AI বন্ধ — এখন offline গোছানো হবে। '
                                  'ভালো ফলের জন্য AI পেজে key বসান।'
                            : 'AI key বসানো হয়নি — এখন offline গোছানো '
                                  'হবে। ভালো ফলের জন্য নিজের key বসান।',
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.45,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        showAiKeyGate(
                          context,
                          readiness,
                          feature: 'নোট সাজাতে',
                        );
                      },
                      child: Text(
                        'AI পেজে যান',
                        style: TextStyle(
                          color: c.highPriority,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (_undoStack.isNotEmpty) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _undoAi();
                },
                icon: const Icon(Icons.undo_rounded, size: 17),
                label: const Text('আগেরটা ফেরত আনুন'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: c.textPrimary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _arrangeWithPreview(NoteArrangeStyle style) async {
    final before = _contentCtrl.text;
    setState(() => _aiLoading = true);
    try {
      final result = await NoteAi.arrange(
        before,
        style,
      ).timeout(const Duration(seconds: 35));
      if (!mounted) return;
      await _showBeforeAfter(
        title: style.label,
        before: before,
        after: result.text,
        usedOnline: result.usedOnline,
        onAgain: () => _arrangeWithPreview(style),
      );
    } catch (_) {
      if (mounted) _snack('সাজানো যায়নি — লেখা বদলায়নি');
    } finally {
      if (mounted) setState(() => _aiLoading = false);
    }
  }

  Future<void> _banglishWithPreview() async {
    final before = _contentCtrl.text;
    setState(() => _aiLoading = true);
    try {
      final result = await NoteAi.banglishToBangla(before)
          .timeout(const Duration(seconds: 35));
      if (!mounted) return;
      await _showBeforeAfter(
        title: 'বাংলায় করুন',
        before: before,
        after: result.text,
        usedOnline: result.usedOnline,
        applyLabel: 'বাংলা বসান',
        keepLabel: 'যেমন আছে থাক',
        onAgain: _banglishWithPreview,
      );
    } catch (_) {
      if (mounted) _snack('বাংলা করা যায়নি — লেখা বদলায়নি');
    } finally {
      if (mounted) setState(() => _aiLoading = false);
    }
  }

  /// আগে-পরে দেখিয়ে অনুমোদন — বসান / আবার / বাতিল।
  Future<void> _showBeforeAfter({
    required String title,
    required String before,
    required String after,
    required bool usedOnline,
    required VoidCallback onAgain,
    String applyLabel = 'বসান',
    String keepLabel = 'বাতিল',
  }) async {
    final c = widget.c;
    if (after.trim() == before.trim()) {
      _snack('বদলানোর মতো কিছু পাওয়া যায়নি — লেখা আগের মতোই');
      return;
    }
    final apply = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.82,
        minChildSize: 0.5,
        maxChildSize: 0.94,
        expand: false,
        builder: (_, scroll) => Container(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          decoration: BoxDecoration(
            color: c.surfaceColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                  color: c.textPrimary,
                ),
              ),
              Text(
                usedOnline
                    ? 'AI দিয়ে করা — বসানোর আগে দেখে নিন'
                    : 'offline গোছানো — বসানোর আগে দেখে নিন',
                style: TextStyle(fontSize: 12.5, color: c.textSecondary),
              ),
              const SizedBox(height: 14),
              Expanded(
                child: ListView(
                  controller: scroll,
                  children: [
                    Text(
                      'আগে',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        color: c.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    _previewBox(c, before, c.textSecondary),
                    const SizedBox(height: 10),
                    Center(
                      child: Icon(
                        Icons.arrow_downward_rounded,
                        color: c.highPriority,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'পরে',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        color: c.income,
                      ),
                    ),
                    const SizedBox(height: 6),
                    _previewBox(c, after, c.income),
                    const SizedBox(height: 10),
                    Text(
                      'আগের লেখা হারাবে না, ফিরিয়ে আনা যাবে।',
                      style: TextStyle(fontSize: 12.5, color: c.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      style: FilledButton.styleFrom(
                        backgroundColor: c.highPriority,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        applyLabel,
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        Navigator.pop(ctx, false);
                        onAgain();
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: c.textPrimary,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text('আবার সাজাও'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(
                    keepLabel,
                    style: TextStyle(color: c.textSecondary),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (apply == true && mounted) {
      _pushUndo();
      _contentCtrl.value = TextEditingValue(
        text: after,
        selection: TextSelection.collapsed(offset: after.length),
      );
      _lastCheckedText = '';
      _scheduleIssueCheck();
      _snack('বসানো হয়েছে — আগেরটা ফেরত আনা যাবে');
    }
  }

  Widget _previewBox(AppColors c, String text, Color border) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border.withValues(alpha: 0.55)),
      ),
      child: SelectableText(
        text,
        style: TextStyle(fontSize: 14.5, height: 1.6, color: c.textPrimary),
      ),
    );
  }

  /// ভুলের কার্ড + Banglish প্রস্তাব + undo — editor-এর নিচে।
  Widget _noteAiBar(AppColors c, {bool compact = false}) {
    final issue = _selectedIssue;
    final banglish = NoteAi.looksBanglish(_contentCtrl.text);
    if (issue == null && !banglish && _undoStack.isEmpty && !_checkingIssues) {
      return const SizedBox.shrink();
    }
    // Keyboard খোলা থাকলে এক লাইনের compact বার — লেখার জায়গা বড় থাকে।
    if (compact) {
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Column(
          children: [
            if (issue != null)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: c.cardColor,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: c.highPriority),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${_issues.length}টি ভুল পাওয়া গেছে',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: c.highPriority,
                        ),
                      ),
                    ),
                    if (_undoStack.isNotEmpty)
                      TextButton(
                        onPressed: _undoAi,
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          foregroundColor: c.textPrimary,
                        ),
                        child: const Text('আগেরটা ফেরত'),
                      ),
                    FilledButton.icon(
                      onPressed: _fixAllWithPreview,
                      icon: const Icon(Icons.done_all_rounded, size: 17),
                      label: const Text(
                        'সব একবারে ঠিক',
                        style: TextStyle(fontWeight: FontWeight.w900),
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: c.income,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 6,
                        ),
                        minimumSize: const Size(0, 32),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (banglish)
              Container(
                margin: const EdgeInsets.only(top: 6),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: c.cardColor,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: c.textSecondary.withValues(alpha: 0.25),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Banglish লেখা — বাংলায় করবেন?',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _banglishWithPreview,
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      child: Text(
                        'বাংলায় করুন',
                        style: TextStyle(
                          color: c.highPriority,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_checkingIssues)
            Text(
              'ভুল যাচাই হচ্ছে…',
              style: TextStyle(fontSize: 12, color: c.textSecondary),
            ),
          if (issue != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: c.cardColor,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: c.highPriority),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${_issues.length}টি ভুল পাওয়া গেছে',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: c.highPriority,
                          ),
                        ),
                      ),
                      if (_undoStack.isNotEmpty)
                        TextButton.icon(
                          onPressed: _undoAi,
                          icon: const Icon(Icons.undo_rounded, size: 15),
                          label: const Text('আগেরটা ফেরত'),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            foregroundColor: c.textPrimary,
                          ),
                        ),
                    ],
                  ),
                  Text(
                    issue.original,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                      decoration: TextDecoration.underline,
                      decorationStyle: TextDecorationStyle.wavy,
                      decorationColor: c.highPriority,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'ঠিক হবে:',
                    style: TextStyle(fontSize: 12.5, color: c.textSecondary),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final suggestion in issue.suggestions)
                        ChoiceChip(
                          label: Text(suggestion),
                          selected: suggestion == issue.suggestions.first,
                          onSelected: (_) => _applyIssue(issue, suggestion),
                          selectedColor: c.highPriority.withValues(alpha: 0.22),
                          backgroundColor: c.surfaceColor,
                          labelStyle: TextStyle(
                            color: suggestion == issue.suggestions.first
                                ? c.highPriority
                                : c.textPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          side: BorderSide(
                            color: suggestion == issue.suggestions.first
                                ? c.highPriority
                                : c.textSecondary.withValues(alpha: 0.3),
                          ),
                        ),
                    ],
                  ),
                  if (_issues.length > 1) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _fixAllWithPreview,
                        icon: const Icon(Icons.done_all_rounded, size: 18),
                        label: Text(
                          'সব একবারে ঠিক করুন (${_issues.length}টি)',
                          style: const TextStyle(fontWeight: FontWeight.w900),
                        ),
                        style: FilledButton.styleFrom(
                          backgroundColor: c.income,
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton(
                          onPressed: () =>
                              _applyIssue(issue, issue.suggestions.first),
                          style: FilledButton.styleFrom(
                            backgroundColor: c.highPriority,
                            foregroundColor: Colors.black,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text(
                            'ঠিক করুন',
                            style: TextStyle(fontWeight: FontWeight.w900),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => _dismissIssue(issue),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: c.textPrimary,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text('বাদ দিন'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'নিজে বদলাবে না। আপনি চাপ দিলেই ঠিক হবে, '
                    'আগেরটা ফিরিয়ে আনাও যাবে।',
                    style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                  ),
                ],
              ),
            ),
          if (banglish) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: c.cardColor,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: c.textSecondary.withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Banglish লেখা — বাংলায় করবেন?',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _banglishWithPreview,
                    child: Text(
                      'বাংলায় করুন',
                      style: TextStyle(
                        color: c.highPriority,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (issue == null && _undoStack.isNotEmpty)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: _undoAi,
                icon: const Icon(Icons.undo_rounded, size: 15),
                label: const Text('আগেরটা ফেরত'),
                style: TextButton.styleFrom(foregroundColor: c.textPrimary),
              ),
            ),
        ],
      ),
    );
  }

  void _onContentChanged() {
    final c = _contentCtrl;
    final old = _lastContent;
    _lastContent = c.text;
    if (_aiResult != null && c.text != _aiForContent) {
      _aiResult = null;
      _aiForContent = '';
    }
    _suggestions = _computeSuggestions();
    _scheduleIssueCheck();
    _dirty = true;
    _scheduleAutosave();
    setState(() {});
    if (!c.text.contains('\n')) return;
    if (c.text.length != old.length + 1) return;
    final sel = c.selection;
    final idx = sel.isValid && sel.isCollapsed
        ? sel.baseOffset
        : c.text.lastIndexOf('\n');
    if (idx <= 0 || idx > c.text.length || c.text[idx - 1] != '\n') return;

    final nlBefore = c.text.lastIndexOf('\n', idx - 2);
    final lineStart = nlBefore + 1;
    final prevLine = c.text.substring(lineStart, idx - 1);

    final m = RegExp(
      r'^(?<indent>\s*)(?:(?<bullet>[-*+])\s+|(?<num>\d+)(?<delim>[.)])\s+|(?<chk>☐|☑|\[\s?\]|\[x\])\s+|(?<quote>>)[^\S\n]*)',
    ).firstMatch(prevLine);
    if (m == null) return;
    final markerLen = m.group(0)!.length;
    final rest = prevLine.substring(markerLen);
    if (rest.isEmpty) return; // empty list item → Enter ends the list

    final indent = m.namedGroup('indent') ?? '';
    String marker;
    if (m.namedGroup('bullet') != null) {
      marker = '$indent${m.namedGroup('bullet')} ';
    } else if (m.namedGroup('num') != null) {
      final num = int.tryParse(m.namedGroup('num')!) ?? 0;
      marker = '$indent${num + 1}${m.namedGroup('delim')} ';
    } else if (m.namedGroup('chk') != null) {
      final chk = m.namedGroup('chk')!;
      marker = indent + (chk == '☐' || chk == '☑' ? '☐ ' : '[ ] ');
    } else {
      marker = '$indent> ';
    }

    final next = c.text.substring(0, idx) + marker + c.text.substring(idx);
    c.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: idx + marker.length),
    );
  }

  /// Detects shopping-list style lines (দুধ 50, আলু 20, ৳120, 5 টাকা) and
  /// returns (label, price) pairs so the app can total them automatically.
  void _insertMarketTemplate() {
    const tmpl =
        '# বাজার\n- মাছ ১ কেজি ৩৫০\n- আলু ২ কেজি ৯০\n- ডিম ১ হালি ৫০\n';
    final base = _contentCtrl.selection.isValid
        ? _contentCtrl.selection.start
        : _contentCtrl.text.length;
    final end = _contentCtrl.selection.isValid
        ? _contentCtrl.selection.end
        : base;
    _contentCtrl.value = TextEditingValue(
      text: _contentCtrl.text.replaceRange(base, end, tmpl),
      selection: TextSelection.collapsed(offset: base + tmpl.length),
    );
    _onContentChanged();
  }

  void _toggleCheck(int line) {
    final next = toggleCheckLine(_contentCtrl.text, line);
    if (next == _contentCtrl.text) return;
    _contentCtrl.text = next;
    _markDirty();
  }

  Widget _modeChip(
    AppColors c, {
    required bool active,
    required String icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: active
              ? c.primary.withValues(alpha: 0.14)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: active ? c.primary : c.textSecondary.withValues(alpha: 0.25),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(icon, style: const TextStyle(fontSize: 13)),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: active ? c.primary : c.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _marketTable(
    AppColors c,
    List<MarketSection> sections, {
    required void Function(MarketItem) onEdit,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              const SizedBox(width: 22),
              Expanded(
                child: Text(
                  'আইটেম',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: c.textSecondary,
                  ),
                ),
              ),
              SizedBox(
                width: 46,
                child: Text(
                  'পরিমাণ',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: c.textSecondary,
                  ),
                ),
              ),
              SizedBox(
                width: 46,
                child: Text(
                  'দর',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: c.textSecondary,
                  ),
                ),
              ),
              SizedBox(
                width: 52,
                child: Text(
                  'মোট',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: c.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
        Divider(height: 16, color: c.textSecondary.withValues(alpha: 0.2)),
        for (final sec in sections) ...[
          if (sec.hasTitle)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Text(sec.emoji, style: const TextStyle(fontSize: 13)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      sec.title!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: c.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    sec.subtotalText,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: c.income,
                    ),
                  ),
                ],
              ),
            ),
          for (final it in sec.items)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => onEdit(it),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
                child: Row(
                  children: [
                    SizedBox(
                      width: 22,
                      child: Text(
                        it.emoji,
                        style: const TextStyle(fontSize: 14),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        stripMarkup(it.label),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: c.textPrimary),
                      ),
                    ),
                    SizedBox(
                      width: 46,
                      child: Text(
                        it.hasQty ? it.qtyText : '—',
                        textAlign: TextAlign.right,
                        style: TextStyle(fontSize: 12, color: c.textSecondary),
                      ),
                    ),
                    SizedBox(
                      width: 46,
                      child: Text(
                        it.priceText,
                        textAlign: TextAlign.right,
                        style: TextStyle(fontSize: 12, color: c.textSecondary),
                      ),
                    ),
                    SizedBox(
                      width: 52,
                      child: Text(
                        it.totalText,
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: c.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    GestureDetector(
                      onTap: () => _jumpToEditor(it.line),
                      child: Icon(
                        Icons.north_east_rounded,
                        size: 14,
                        color: c.textSecondary.withValues(alpha: 0.5),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }

  List<(String, String)> _computeSuggestions() {
    final c = _contentCtrl;
    final sel = c.selection;
    final idx = (sel.isValid && sel.isCollapsed)
        ? sel.baseOffset.clamp(0, c.text.length)
        : c.text.length;
    final prefix = c.text.substring(0, idx);
    final line = prefix.split('\n').last;
    final stripped = line.replaceFirst(kMarketMarkerRe, '').trim();
    if (stripped.isEmpty) return const [];
    final mt = RegExp(r'([^\s.,]+)\s*$').firstMatch(stripped);
    if (mt == null) return const [];
    final frag = mt.group(1)!.toLowerCase();
    if (frag.isEmpty || parseNumber(frag) != null) return const [];
    final seen = <String>{};
    final out = <(String, String)>[];
    for (final e in kMarketIconEntries) {
      for (final k in e.keys) {
        final key = k.trim();
        if (key.length < 2) continue;
        final kl = key.toLowerCase();
        if (kl == frag) continue;
        if (!(kl.startsWith(frag) || (frag.length >= 2 && kl.contains(frag)))) {
          continue;
        }
        if (!seen.add(kl)) continue;
        out.add((key, e.emoji));
        if (out.length >= 6) return out;
      }
    }
    out.sort((a, b) {
      final sa = a.$1.toLowerCase().startsWith(frag) ? 0 : 1;
      final sb = b.$1.toLowerCase().startsWith(frag) ? 0 : 1;
      return sa - sb;
    });
    return out;
  }

  void _applySuggestion(String word) {
    final c = _contentCtrl;
    final sel = c.selection;
    final idx = (sel.isValid && sel.isCollapsed)
        ? sel.baseOffset.clamp(0, c.text.length)
        : c.text.length;
    final prefix = c.text.substring(0, idx);
    final lineStart = prefix.lastIndexOf('\n') + 1;
    final line = c.text.substring(lineStart, idx);
    final m = kMarketMarkerRe.firstMatch(line);
    final markerLen = m?.group(0)?.length ?? 0;
    final content = line.substring(markerLen);
    final mt = RegExp(r'([^\s.,]+)\s*$').firstMatch(content);
    final fragStart = mt == null
        ? lineStart + content.length
        : lineStart + markerLen + mt.start;
    const rep = ' ';
    final newText =
        c.text.substring(0, fragStart) + word + rep + c.text.substring(idx);
    c.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: fragStart + word.length + 1),
    );
  }

  Widget _suggestionBar(AppColors c) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SizedBox(
        height: 34,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: _suggestions.length,
          separatorBuilder: (_, _) => const SizedBox(width: 6),
          itemBuilder: (_, i) {
            final (w, e) = _suggestions[i];
            return GestureDetector(
              onTap: () => _applySuggestion(w),
              child: Container(
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: c.cardColor,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: c.glow.withValues(alpha: 0.25)),
                ),
                child: Text(
                  '$e $w',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  void _marketAiTree(AppColors c, List<MarketSection> sections) {
    final items = sections.expand((s) => s.items).toList();
    if (items.isEmpty) return;
    final prompt = _contentCtrl.text.trim().isEmpty
        ? sections
              .map(
                (s) =>
                    '${s.emoji} ${s.hasTitle ? s.title! : 'বাজার'}:\n${s.items.map((i) => '${i.label} ${i.qtyText} ${i.priceText}').join('\n')}',
              )
              .join('\n')
        : _contentCtrl.text;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) =>
          _MarketAiTreeSheet(c: c, prompt: prompt, raw: _contentCtrl.text),
    );
  }

  void _showShoppingBreakdown(AppColors c, List<MarketSection> sections) {
    final items = sections.expand((s) => s.items).toList();
    var isTable = false;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (setCtx, setSheet) => Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.72,
          ),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          decoration: BoxDecoration(
            color: c.surfaceColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: c.textSecondary.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Text(
                    '🧮 বাজার হিসাব',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                  Spacer(),
                  Text(
                    '${items.length}টি আইটেম',
                    style: TextStyle(fontSize: 12, color: c.textSecondary),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () => _marketAiTree(c, sections),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: c.glow.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.auto_awesome_rounded,
                            size: 13,
                            color: c.glow,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'AI সাজেশন',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: c.glow,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _modeChip(
                      c,
                      active: !isTable,
                      icon: '🌳',
                      label: 'ট্রি',
                      onTap: () => setSheet(() => isTable = false),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _modeChip(
                      c,
                      active: isTable,
                      icon: '📋',
                      label: 'টেবিল',
                      onTap: () => setSheet(() => isTable = true),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Flexible(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: isTable
                      ? _marketTable(
                          c,
                          sections,
                          onEdit: (it) {
                            _editMarketItem(c, it);
                          },
                        )
                      : Column(
                          children: [
                            if (sections.length > 1) ...[
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  for (final sec in sections)
                                    if (sec.items.isNotEmpty)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: c.income.withValues(
                                            alpha: 0.12,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                        child: Text(
                                          marketDayChipsText(sec),
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            color: c.textPrimary,
                                          ),
                                        ),
                                      ),
                                ],
                              ),
                              const SizedBox(height: 10),
                            ],
                            BeautifiedTreeCard(
                              raw: _contentCtrl.text,
                              blueprint: marketSectionsBlueprint(sections),
                              animate: false,
                            ),
                            const SizedBox(height: 12),
                            for (final sec in sections) ...[
                              if (sec.hasTitle)
                                Padding(
                                  padding: const EdgeInsets.only(
                                    top: 8,
                                    bottom: 2,
                                  ),
                                  child: Row(
                                    children: [
                                      Text(
                                        sec.emoji,
                                        style: const TextStyle(fontSize: 13),
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          sec.title!,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w800,
                                            color: c.primary,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        sec.subtotalText,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: c.income,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              for (final it in sec.items)
                                InkWell(
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: () => _editMarketItem(c, it),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 6,
                                      horizontal: 4,
                                    ),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          it.emoji,
                                          style: const TextStyle(fontSize: 15),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                stripMarkup(it.label),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                  color: c.textPrimary,
                                                ),
                                              ),
                                              if (it.hasQty)
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                        top: 2,
                                                      ),
                                                  child: Text(
                                                    '${it.qtyText} × ${it.priceText}',
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      color: c.textSecondary,
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                        Text(
                                          it.totalText,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: c.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        GestureDetector(
                                          onTap: () => _jumpToEditor(it.line),
                                          child: Icon(
                                            Icons.north_east_rounded,
                                            size: 14,
                                            color: c.textSecondary.withValues(
                                              alpha: 0.5,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Icon(
                                          Icons.edit_rounded,
                                          size: 14,
                                          color: c.textSecondary.withValues(
                                            alpha: 0.6,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ],
                        ),
                ),
              ),
              const Divider(height: 20),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'GRAND TOTAL',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                  Text(
                    marketTotalText(items),
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: c.income,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () {
                    Hive.box<Expense>('expenses').add(
                      Expense(
                        id: '${DateTime.now().millisecondsSinceEpoch}_${items.length}',
                        title: widget.note?.title.isNotEmpty == true
                            ? widget.note!.title
                            : 'বাজার',
                        amount: marketTotal(items),
                        category: 'shopping',
                        date: DateTime.now(),
                        note: '🧮 বাজার হিসাব থেকে',
                      ),
                    );
                    Navigator.of(context).maybePop();
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        behavior: SnackBarBehavior.floating,
                        content: Text(
                          '💰 ${marketTotalText(items)} খরচ Money-তে যোগ হয়েছে',
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.add_card_rounded, size: 18),
                  label: const Text(
                    'Money-তে খরচ যোগ করুন',
                    style: TextStyle(color: Colors.white),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: c.primary,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _jumpToEditor(int line) {
    Navigator.of(context).maybePop();
    if (mounted) setState(() => _preview = false);
    final lines = _contentCtrl.text.split('\n');
    var offset = 0;
    var target = _contentCtrl.text.length;
    for (var i = 0; i <= line && i < lines.length; i++) {
      target = offset + lines[i].length;
      offset += lines[i].length + 1;
    }
    _contentCtrl.selection = TextSelection.collapsed(offset: target);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_editorScroll.hasClients) return;
      final dy = (line * 22.0).clamp(
        0.0,
        _editorScroll.position.maxScrollExtent,
      );
      _editorScroll.animateTo(
        dy,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    });
  }

  Future<void> _editMarketItem(AppColors c, MarketItem it) async {
    final nameCtrl = TextEditingController(text: it.label);
    final qtyCtrl = TextEditingController(text: it.qty?.toString() ?? '');
    final unitCtrl = TextEditingController(text: it.unit ?? '');
    final priceCtrl = TextEditingController(
      text: it.unitPrice?.toString() ?? '',
    );
    final unit = it.unit;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          decoration: BoxDecoration(
            color: c.surfaceColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: c.textSecondary.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Text(
                    '${it.emoji} আইটেম এডিট',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: c.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    'টোটাল: ${it.totalText}',
                    style: TextStyle(fontSize: 12, color: c.income),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                style: TextStyle(fontSize: 15, color: c.textPrimary),
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: 'আইটেম নাম',
                  labelStyle: TextStyle(color: c.textSecondary),
                  filled: true,
                  fillColor: c.cardColor.withValues(alpha: 0.6),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: qtyCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      style: TextStyle(fontSize: 15, color: c.textPrimary),
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: 'পরিমাণ',
                        hintText: '১০',
                        labelStyle: TextStyle(color: c.textSecondary),
                        hintStyle: TextStyle(color: c.textSecondary),
                        filled: true,
                        fillColor: c.cardColor.withValues(alpha: 0.6),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: unitCtrl,
                      style: TextStyle(fontSize: 15, color: c.textPrimary),
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: 'ইউনিট',
                        hintText: 'kg / কেজি',
                        labelStyle: TextStyle(color: c.textSecondary),
                        hintStyle: TextStyle(color: c.textSecondary),
                        filled: true,
                        fillColor: c.cardColor.withValues(alpha: 0.6),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: priceCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                style: TextStyle(fontSize: 15, color: c.textPrimary),
                decoration: InputDecoration(
                  labelText: it.hasQty
                      ? 'দর (৳ প্রতি ${unit ?? 'ইউনিট'})'
                      : 'দাম (৳)',
                  labelStyle: TextStyle(color: c.textSecondary),
                  filled: true,
                  fillColor: c.cardColor.withValues(alpha: 0.6),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(ctx).pop(false),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text('বাতিল'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.of(ctx).pop(true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: c.primary,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        'হালনাগাদ',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    final name = nameCtrl.text.trim();
    final qty = parseNumber(qtyCtrl.text);
    final price = parseNumber(priceCtrl.text);
    final rawUnit = unitCtrl.text.trim();
    nameCtrl.dispose();
    qtyCtrl.dispose();
    unitCtrl.dispose();
    priceCtrl.dispose();

    if (ok != true) return;
    if (price == null || price <= 0) return;

    var newLine = name.isEmpty ? it.label : name;
    final u = rawUnit.isEmpty ? null : matchUnit(rawUnit);
    if (qty != null && qty > 0) {
      newLine += ' ${marketNumText(qty)}';
      if (u != null) newLine += ' $u';
      newLine += ' ${marketNumText(price)}';
    } else {
      newLine += ' ${marketNumText(price)}';
    }

    final lines = _contentCtrl.text.split('\n');
    if (it.line < lines.length) {
      lines[it.line] = newLine;
      _contentCtrl.text = lines.join('\n');
      if (mounted) setState(() {});
    }
  }

  void _showOutline() {
    final c = widget.c;
    final lines = _contentCtrl.text.split('\n');
    final sections = <({String title, int level, int from, int to})>[];
    var from = 0;
    for (var i = 0; i < lines.length; i++) {
      final m = RegExp(r'^(#{1,3})\s+(.*)$').firstMatch(lines[i]);
      if (m != null) {
        sections.add((
          title: m.group(2)!.trim(),
          level: m.group(1)!.length,
          from: from,
          to: i,
        ));
        from = i + 1;
      }
    }
    if (from < lines.length) {
      sections.add((title: '… শেষ', level: 4, from: from, to: lines.length));
    }
    final lc = [c.primary, c.secondary, c.mediumPriority, c.glow];
    Color levelColor(int lvl) => lc[((lvl - 1).clamp(0, 3)).toInt()];

    String? headingDate(String title) {
      final now = DateTime.now();
      if (title.contains('আজ')) {
        return 'আজ • ${DateFormat('d MMM').format(now)}';
      }
      if (title.contains('আগামীকাল')) {
        return 'আগামীকাল • ${DateFormat('d MMM').format(now.add(const Duration(days: 1)))}';
      }
      if (title.contains('কাল')) {
        return 'কাল • ${DateFormat('d MMM').format(now.add(const Duration(days: 1)))}';
      }
      return null;
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        height: MediaQuery.of(ctx).size.height * 0.78,
        padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
        decoration: BoxDecoration(
          color: c.surfaceColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: c.textSecondary.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Text(
                  '🌳 নোটের সাজেশন',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    color: c.textPrimary,
                  ),
                ),
                const Spacer(),
                Text(
                  '${sections.length}টি অংশ',
                  style: TextStyle(fontSize: 12, color: c.textSecondary),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'প্রতি # অংশ আলাদা রঙে • ভেতরে লিখলে সাজেশনের ডালের মতো',
              style: TextStyle(fontSize: 11, color: c.textSecondary),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: sections.length <= 1
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.account_tree_rounded,
                            size: 46,
                            color: c.textSecondary.withValues(alpha: 0.35),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'অংশ যোগ করতে # শিরোনাম লিখো',
                            style: TextStyle(
                              fontSize: 13,
                              color: c.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'যেমন: # আজকের বাজার',
                            style: TextStyle(fontSize: 12, color: c.glow),
                          ),
                        ],
                      ),
                    )
                  : ListView(
                      physics: const BouncingScrollPhysics(),
                      children: [
                        for (var i = 0; i < sections.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: _OutlineBranch(
                              c: c,
                              title: sections[i].title,
                              level: sections[i].level,
                              color: levelColor(sections[i].level),
                              dateLabel: headingDate(sections[i].title),
                              content: lines
                                  .sublist(sections[i].from, sections[i].to)
                                  .join('\n'),
                              onToggleCheck: _toggleCheck,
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

  void _saveMedia() {
    Hive.box('notes_media')
        .put(_id, _media.map((m) => Map<String, String>.from(m)).toList());
  }

  Future<void> _promptPin() async {
    if (!mounted) return;
    // PIN সেট না থাকলে আগে নতুন PIN বসিয়ে তারপর খোলে, লেখা ফাঁস হয় না।
    final ok = await showPrivateNoteLock(context, createPin: !NoteMeta.hasPin);
    if (!mounted) return;
    if (ok == true) {
      setState(() => _unlocked = true);
    } else {
      Navigator.pop(context);
    }
  }

  Future<void> _openOptions() async {
    final c = widget.c;
    final tagsCtrl = TextEditingController();
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        decoration: BoxDecoration(
          color: c.surfaceColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: c.textSecondary.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'নোট অপশন',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            InkWell(
              onTap: () {
                Navigator.pop(ctx);
                _aiDesign();
              },
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  vertical: 12,
                  horizontal: 12,
                ),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      c.primary.withValues(alpha: 0.18),
                      c.glow.withValues(alpha: 0.12),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: c.primary.withValues(alpha: 0.4)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.auto_fix_high_rounded, color: c.glow),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '🤖 AI ডিজাইন',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: c.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'আগে-পরে দেখে অনুমোদন দিলে বসবে — আগেরটা ফেরত আনা যাবে',
                            style: TextStyle(
                              fontSize: 11,
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: c.textSecondary),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'ট্যাগ',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: c.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in _tags)
                  InputChip(
                    label: Text('#$t', style: const TextStyle(fontSize: 12)),
                    onDeleted: () {
                      setState(() => _tags.remove(t));
                      _markDirty();
                    },
                    backgroundColor: c.primary.withValues(alpha: 0.12),
                    deleteIconColor: c.primary,
                  ),
                InputChip(
                  avatar: Icon(Icons.add_rounded, size: 16, color: c.primary),
                  label: const Text('নতুন', style: TextStyle(fontSize: 12)),
                  backgroundColor: c.cardColor,
                  onPressed: () async {
                    final tag = await _askTag(ctx, tagsCtrl);
                    if (tag != null && tag.isNotEmpty && !_tags.contains(tag)) {
                      setState(() => _tags.add(tag));
                      _markDirty();
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 16),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _private,
              onChanged: (v) {
                if (v && !NoteMeta.hasPin) {
                  setState(() => _private = true);
                  _markDirty();
                  return;
                }
                setState(() => _private = v);
                _markDirty();
              },
              title: Text(
                '🔒 ব্যক্তিগত নোট',
                style: TextStyle(fontSize: 13, color: c.textPrimary),
              ),
              subtitle: Text(
                'PIN ছাড়া দেখার জন্য বন্ধ',
                style: TextStyle(fontSize: 11, color: c.textSecondary),
              ),
              activeTrackColor: c.primary,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _pickFolder();
                  },
                  icon: Icon(Icons.folder_rounded, size: 16, color: c.primary),
                  label: Text(
                    'ফোল্ডার: ${_folder ?? 'কোনোটাই নয়'}',
                    style: TextStyle(fontSize: 13, color: c.primary),
                  ),
                ),
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _pickColor();
                  },
                  icon: Icon(Icons.palette_rounded, size: 16, color: c.glow),
                  label: Text(
                    'কার্ডের রং',
                    style: TextStyle(fontSize: 13, color: c.glow),
                  ),
                ),
              ],
            ),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _showVersions();
                  },
                  icon: Icon(Icons.history_rounded, size: 16, color: c.primary),
                  label: Text(
                    'সংস্করণ ইতিহাস (${NoteMeta.getVersions(_id).length})',
                    style: TextStyle(fontSize: 13, color: c.primary),
                  ),
                ),
              ],
            ),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _showConnections();
                  },
                  icon: Icon(Icons.link_rounded, size: 16, color: c.glow),
                  label: Text(
                    'সংযোগ (${NoteMeta.getLinks(_id).length})',
                    style: TextStyle(fontSize: 13, color: c.glow),
                  ),
                ),
              ],
            ),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _showOutline();
                  },
                  icon: Icon(
                    Icons.account_tree_rounded,
                    size: 16,
                    color: c.mediumPriority,
                  ),
                  label: Text(
                    '🌳 সাজেশন / আউটলাইন',
                    style: TextStyle(fontSize: 13, color: c.mediumPriority),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (changed == true) setState(() {});
  }

  Future<String?> _askTag(BuildContext ctx, TextEditingController ctrl) {
    return showDialog<String>(
      context: ctx,
      builder: (dctx) => AlertDialog(
        backgroundColor: widget.c.surfaceColor,
        title: const Text(
          'নতুন ট্যাগ',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: Colors.black,
          ),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'যেমন: ফ্লাটার'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dctx),
            child: Text(
              'বাতিল',
              style: TextStyle(color: widget.c.textSecondary),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dctx, ctrl.text.trim()),
            style: ElevatedButton.styleFrom(backgroundColor: widget.c.primary),
            child: const Text('যোগ', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _showVersions() {
    final c = widget.c;
    final versions = NoteMeta.getVersions(_id);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        height: MediaQuery.of(ctx).size.height * 0.7,
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        decoration: BoxDecoration(
          color: c.surfaceColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: versions.isEmpty
            ? Center(
                child: Text(
                  'কোনো সংস্করণ নেই',
                  style: TextStyle(color: c.textSecondary),
                ),
              )
            : ListView(
                children: [
                  for (final v in versions)
                    Card(
                      color: c.cardColor,
                      child: ListTile(
                        title: Text(
                          DateFormat('MMM d, yyyy HH:mm')
                              .format(DateTime.parse(v['at'] as String)),
                          style: const TextStyle(fontSize: 13),
                        ),
                        subtitle: Text(
                          stripMarkup(
                            '${v['title'] ?? ''}\n${v['content'] ?? ''}',
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: c.textSecondary,
                          ),
                        ),
                        onTap: () {
                          _titleCtrl.text = v['title'] as String? ?? '';
                          _contentCtrl.text = v['content'] as String? ?? '';
                          Navigator.pop(ctx);
                        },
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  void _showConnections() {
    final c = widget.c;
    final links = NoteMeta.getLinks(_id);
    final notes = Hive.box<Note>('notes');
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        decoration: BoxDecoration(
          color: c.surfaceColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: links.isEmpty
            ? SizedBox(
                height: 160,
                child: Center(
                  child: Text(
                    'কোনো সংযোগ নেই\nনোটের ভেতরে @নোটের-শিরোনাম লিখলে স্বয়ংক্রিয় লিংক হবে',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: c.textSecondary),
                  ),
                ),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'সংযুক্ত নোট',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (final id in links)
                    Builder(
                      builder: (sb) {
                        final n = notes.values
                            .where((note) => note.id == id)
                            .firstOrNull;
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.link_rounded, color: c.glow),
                          title: Text(
                            n?.title ?? 'মুছে ফেলা হয়েছে',
                            style: TextStyle(
                              fontSize: 14,
                              color: c.textPrimary,
                            ),
                          ),
                          onTap: () async {
                            final note = n;
                            if (note != null) {
                              Navigator.pop(ctx);
                              showModalBottomSheet(
                                context: context,
                                isScrollControlled: true,
                                backgroundColor: Colors.transparent,
                                builder: (_) =>
                                    _NoteEditorSheet(c: c, note: note),
                              );
                            }
                          },
                        );
                      },
                    ),
                ],
              ),
      ),
    );
  }

  Future<void> _toggleRecord() async {
    final c = widget.c;
    if (_recording) {
      final path = await NotesMedia.stopRecording();
      if (path != null && path.isNotEmpty) {
        setState(() => _media.add({'type': 'voice', 'path': path}));
        _saveMedia();
      }
      setState(() => _recording = false);
      return;
    }
    final perm = await Permission.microphone.request();
    if (perm.isDenied || perm.isPermanentlyDenied) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'মাইক্রোফোন অনুমতি প্রয়োজন',
            style: TextStyle(color: c.surfaceColor),
          ),
        ),
      );
      return;
    }
    final ok = await NotesMedia.startRecording();
    if (!ok) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'রেকর্ডিং শুরু করা যায়নি',
            style: TextStyle(color: c.surfaceColor),
          ),
        ),
      );
      return;
    }
    setState(() => _recording = true);
  }

  Future<void> _pickImage() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null) return;
    final path = picked.path;
    if (path.isNotEmpty) {
      setState(() => _media.add({'type': 'image', 'path': path}));
      _saveMedia();
    }
  }

  Future<void> _pickVideo() async {
    final picked = await ImagePicker().pickVideo(source: ImageSource.gallery);
    if (picked == null) return;
    final path = picked.path;
    if (path.isNotEmpty) {
      setState(() => _media.add({'type': 'video', 'path': path}));
      _saveMedia();
    }
  }

  Future<void> _tapMedia(Map<String, String> m) async {
    final type = m['type'];
    final path = m['path'];
    if (path == null) return;
    if (type == 'voice') {
      if (_playingPath == path) {
        await NotesMedia.stopAudio();
        setState(() => _playingPath = '');
      } else {
        final ok = await NotesMedia.playAudio(path);
        setState(() => _playingPath = ok ? path : '');
      }
    } else if (type == 'image') {
      showDialog(
        context: context,
        builder: (ctx) => Dialog(
          backgroundColor: Colors.black,
          child: GestureDetector(
            onTap: () => Navigator.pop(ctx),
            child: Image.file(File(path), fit: BoxFit.contain),
          ),
        ),
      );
    } else if (type == 'video') {
      await NotesMedia.openMedia(path);
    }
  }

  Widget _mediaStrip() {
    final c = widget.c;
    if (_media.isEmpty && !_recording) return const SizedBox.shrink();
    return SizedBox(
      height: 74,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(vertical: 6),
        children: [
          if (_recording)
            Container(
              margin: const EdgeInsets.only(right: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: c.expense.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.red,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'রেকর্ডিং...',
                    style: TextStyle(color: c.expense, fontSize: 12),
                  ),
                ],
              ),
            ),
          for (final m in _media) _mediaCard(c, m),
        ],
      ),
    );
  }

  Widget _mediaCard(AppColors c, Map<String, String> m) {
    final type = m['type'];
    final path = m['path'];
    final active = _playingPath == path;
    IconData icon = Icons.mic_rounded;
    Color color = c.primary;
    if (type == 'image') {
      icon = Icons.image_rounded;
      color = Colors.orange.shade300;
    } else if (type == 'video') {
      icon = Icons.movie_rounded;
      color = Colors.teal.shade300;
    }
    return GestureDetector(
      onTap: () => _tapMedia(m),
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        width: 110,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: c.cardColor,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            if (active)
              Icon(Icons.stop_circle_rounded, size: 20, color: c.expense)
            else
              Icon(icon, size: 20, color: color),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                type ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: c.textSecondary),
              ),
            ),
            InkWell(
              onTap: () {
                setState(() => _media.remove(m));
                _saveMedia();
              },
              child: Icon(
                Icons.close_rounded,
                size: 16,
                color: c.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _toolbar() {
    final c = widget.c;
    final sel = _contentCtrl.selection;
    final text = _contentCtrl.text;
    bool wrapped(String m) => isWrapped(text, sel.start, sel.end, m);

    Widget btn({
      String? label,
      IconData? icon,
      required String tip,
      required VoidCallback fn,
      bool active = false,
      bool danger = false,
    }) {
      final fg = danger
          ? Colors.red
          : active
          ? c.primary
          : c.textPrimary;
      return Tooltip(
        message: tip,
        child: Material(
          color: active
              ? c.primary.withValues(alpha: 0.2)
              : Colors.white.withValues(alpha: c.isLight ? 0.55 : 0.07),
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            onTap: fn,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: 38,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: active
                      ? c.primary.withValues(alpha: 0.6)
                      : Colors.white.withValues(alpha: c.isLight ? 0.55 : 0.1),
                ),
              ),
              child: icon != null
                  ? Icon(icon, size: 18, color: fg)
                  : Text(
                      label!,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        fontStyle: label == 'I'
                            ? FontStyle.italic
                            : FontStyle.normal,
                        decoration: label == 'U'
                            ? TextDecoration.underline
                            : null,
                        color: fg,
                      ),
                    ),
            ),
          ),
        ),
      );
    }

    void wrap(String before, String after) =>
        wrapSelection(_contentCtrl, _contentCtrl.selection, before, after);
    void block(String token) =>
        insertToken(_contentCtrl, _contentCtrl.selection, token, block: true);

    final items = <Widget>[
      btn(
        label: 'B',
        tip: 'Bold (মোটা)',
        active: wrapped('**'),
        fn: () => wrap('**', '**'),
      ),
      btn(
        label: 'I',
        tip: 'Italic (বাঁকা)',
        active: wrapped('*') && !wrapped('**'),
        fn: () => wrap('*', '*'),
      ),
      btn(
        label: 'U',
        tip: 'Underline',
        active: wrapped('__'),
        fn: () => wrap('__', '__'),
      ),
      btn(
        icon: Icons.title_rounded,
        tip: 'Heading (বড় শিরোনাম)',
        fn: () => block('# '),
      ),
      btn(
        icon: Icons.format_list_bulleted_rounded,
        tip: 'Bullet list',
        fn: () => block('- '),
      ),
      btn(
        icon: Icons.format_list_numbered_rounded,
        tip: 'Numbered list',
        fn: () => block('1. '),
      ),
      btn(
        icon: Icons.checklist_rounded,
        tip: 'Checklist (টিক দেওয়া)',
        fn: () => block('☐ '),
      ),
      btn(
        icon: Icons.format_quote_rounded,
        tip: 'Quote',
        fn: () => block('> '),
      ),
      btn(
        icon: Icons.horizontal_rule_rounded,
        tip: 'বিভাজক রেখা',
        fn: () {
          final sel2 = _contentCtrl.selection;
          final at = sel2.isValid ? sel2.start : _contentCtrl.text.length;
          final insert = at == 0 || _contentCtrl.text[at - 1] == '\n'
              ? '---\n'
              : '\n---\n';
          _contentCtrl.value = TextEditingValue(
            text: _contentCtrl.text.replaceRange(at, at, insert),
            selection: TextSelection.collapsed(offset: at + insert.length),
          );
        },
      ),
      btn(label: 'A+', tip: 'বড় লেখা', fn: () => wrap('<big>', '</big>')),
      btn(label: 'A-', tip: 'ছোট লেখা', fn: () => wrap('<small>', '</small>')),
      btn(icon: Icons.image_rounded, tip: 'ছবি যোগ', fn: _pickImage),
      btn(icon: Icons.movie_rounded, tip: 'ভিডিও যোগ', fn: _pickVideo),
      btn(
        icon: _recording ? Icons.stop_circle_rounded : Icons.mic_rounded,
        tip: 'ভয়েস রেকর্ড',
        danger: _recording,
        fn: _toggleRecord,
      ),
      btn(
        icon: Icons.shopping_cart_rounded,
        tip: 'বাজার template',
        fn: _insertMarketTemplate,
      ),
      btn(
        icon: Icons.calculate_rounded,
        tip: 'বাজার হিসাব',
        fn: () {
          final secs = parseMarketSections(_contentCtrl.text);
          if (secs.expand((s) => s.items).length >= 2) {
            _showShoppingBreakdown(c, secs);
          } else {
            _snack('বাজার আইটেম পাওয়া যায়নি — যেমন: দুধ ৫০, আলু ২০');
          }
        },
      ),
      btn(icon: Icons.label_rounded, tip: 'ট্যাগ', fn: _openOptions),
      btn(icon: Icons.palette_rounded, tip: 'কার্ডের রং', fn: _pickColor),
    ];

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: c.isLight ? 0.45 : 0.05),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: Colors.white.withValues(alpha: c.isLight ? 0.55 : 0.1),
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 7),
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              items[i],
            ],
          ],
        ),
      ),
    );
  }

  bool get _isEmptyNote =>
      _titleCtrl.text.trim().isEmpty && _contentCtrl.text.trim().isEmpty;

  /// Auto-save: লিখলেই সংরক্ষিত হয়, আলাদা বোতাম চাপতে হয় না।
  /// খালি নতুন নোট তৈরি হয় না। Version শুধু বন্ধ করার সময় জমা হয়।
  void _persist({bool closing = false}) {
    if (_private && !_unlocked) return;
    if (_isEmptyNote && !_created) {
      _dirty = false;
      return;
    }
    final now = DateTime.now();
    final title = _titleCtrl.text.trim().isEmpty
        ? 'নতুন নোট'
        : _titleCtrl.text.trim();
    final box = Hive.box<Note>('notes');
    Note? existing;
    for (final n in box.values) {
      if (n.id == _id) {
        existing = n;
        break;
      }
    }
    if (existing != null) {
      if (closing &&
          (existing.title != _initialTitle ||
              existing.content != _initialContent) &&
          _initialContent.isNotEmpty) {
        NoteMeta.pushVersion(
          Note(
            id: _id,
            title: _initialTitle,
            content: _initialContent,
            createdAt: existing.createdAt,
            updatedAt: existing.updatedAt,
          ),
        );
      }
      existing
        ..title = title
        ..content = _contentCtrl.text
        ..category = _folder
        ..isPinned = _pinned
        ..tags = List.of(_tags)
        ..updatedAt = now
        ..save();
    } else {
      box.add(
        Note(
          id: _id,
          title: title,
          content: _contentCtrl.text,
          category: _folder,
          createdAt: now,
          updatedAt: now,
          isPinned: _pinned,
          tags: List.of(_tags),
        ),
      );
      _created = true;
    }
    NoteMeta.setTags(_id, _tags);
    NoteMeta.setPrivate(_id, _private);
    NoteMeta.setColor(_id, _color);
    if (_folder == YoutubeScriptNotes.folderName) {
      final saved = box.values.where((n) => n.id == _id).firstOrNull;
      if (saved != null) YoutubeScriptNotes.ensureSerial(saved);
    }
    _saveMedia();
    if (closing) {
      NoteMeta.scanMentions(_id, _contentCtrl.text);
      understandNote(_contentCtrl.text, save: true, noteId: _id);
      final ai = _aiResult;
      if (ai != null) {
        AiTreeStore.save(_id, ai.tree, task: false, source: ai.source);
      }
    }
    _dirty = false;
    if (mounted) setState(() {});
  }

  void _close() {
    _autosaveTimer?.cancel();
    _persist(closing: true);
    Navigator.pop(context);
  }

  void _deleteNote() {
    final box = Hive.box<Note>('notes');
    Note? existing;
    for (final n in box.values) {
      if (n.id == _id) existing = n;
    }
    final messenger = ScaffoldMessenger.of(context);
    _autosaveTimer?.cancel();
    _dirty = false;
    if (existing != null) {
      final copy = Note(
        id: existing.id,
        title: existing.title,
        content: existing.content,
        category: existing.category,
        createdAt: existing.createdAt,
        updatedAt: existing.updatedAt,
        isPinned: existing.isPinned,
        isArchived: existing.isArchived,
        tags: List.of(existing.tags),
      );
      NotesMedia.stopAudio();
      existing.delete();
      Navigator.pop(context);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: const Text('নোট মুছে ফেলা হয়েছে'),
            behavior: SnackBarBehavior.floating,
            action: SnackBarAction(
              label: 'ফেরত আনুন',
              onPressed: () => Hive.box<Note>('notes').add(copy),
            ),
          ),
        );
    } else {
      Navigator.pop(context);
    }
  }

  Future<void> _pickColor() async {
    final c = widget.c;
    const colors = [
      Color(0xFFFFD782),
      Color(0xFF7EE2B8),
      Color(0xFF93C5FD),
      Color(0xFFF9A8D4),
      Color(0xFFC4B5FD),
      Color(0xFFFDBA74),
      Color(0xFFFCA5A5),
      Color(0xFF6EE7B7),
    ];
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        decoration: BoxDecoration(
          color: c.surfaceColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'কার্ডের রং',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final col in colors)
                  GestureDetector(
                    onTap: () {
                      setState(() => _color = col.toARGB32());
                      _markDirty();
                      Navigator.pop(ctx);
                    },
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: col,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _color == col.toARGB32()
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.3),
                          width: _color == col.toARGB32() ? 2.5 : 1,
                        ),
                      ),
                      child: _color == col.toARGB32()
                          ? const Icon(Icons.check_rounded, size: 18)
                          : null,
                    ),
                  ),
                GestureDetector(
                  onTap: () {
                    setState(() => _color = null);
                    _markDirty();
                    Navigator.pop(ctx);
                  },
                  child: Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: c.textSecondary.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Icon(
                      Icons.restart_alt_rounded,
                      size: 19,
                      color: c.textSecondary,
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

  Future<void> _pickFolder() async {
    final c = widget.c;
    final folders = <String>{
      YoutubeScriptNotes.folderName,
      for (final n in Hive.box<Note>('notes').values)
        if (n.category != null && n.category!.isNotEmpty) n.category!,
    }.toList()..sort();
    final ctrl = TextEditingController();
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surfaceColor,
        title: Text(
          'ফোল্ডার',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: c.textPrimary,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('কোনোটাই নয়'),
                  selected: _folder == null,
                  onSelected: (_) => Navigator.pop(ctx, ''),
                ),
                for (final f in folders)
                  ChoiceChip(
                    label: Text(f),
                    selected: _folder == f,
                    onSelected: (_) => Navigator.pop(ctx, f),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              style: TextStyle(color: c.textPrimary),
              decoration: InputDecoration(
                hintText: 'নতুন ফোল্ডারের নাম',
                hintStyle: TextStyle(color: c.textSecondary),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('বাতিল', style: TextStyle(color: c.textSecondary)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            style: ElevatedButton.styleFrom(backgroundColor: c.primary),
            child: const Text('রাখুন', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (picked != null) {
      setState(() => _folder = picked.isEmpty ? null : picked);
      _markDirty();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final accent = _color != null ? Color(_color!) : c.primary;
    final words = stripMarkup(_contentCtrl.text)
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .length;
    final progress = checklistProgress(_contentCtrl.text);

    final screenH = MediaQuery.sizeOf(context).height;
    final kb = MediaQuery.viewInsetsOf(context).bottom;
    final keyboardOpen = kb > 0;

    Widget headerBtn(
      IconData icon,
      String tip,
      VoidCallback? fn, {
      Color? color,
      bool active = false,
    }) {
      return Tooltip(
        message: tip,
        child: Material(
          color: active
              ? accent.withValues(alpha: 0.2)
              : Colors.white.withValues(alpha: c.isLight ? 0.5 : 0.06),
          borderRadius: BorderRadius.circular(11),
          child: InkWell(
            onTap: fn,
            borderRadius: BorderRadius.circular(11),
            child: Container(
              width: keyboardOpen ? 34 : 37,
              height: keyboardOpen ? 34 : 37,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(11),
                border: Border.all(
                  color: active
                      ? accent.withValues(alpha: 0.6)
                      : Colors.white.withValues(alpha: c.isLight ? 0.55 : 0.1),
                ),
              ),
              child: Icon(
                icon,
                size: keyboardOpen ? 18 : 19,
                color: color ?? c.textPrimary,
              ),
            ),
          ),
        ),
      );
    }

    // Modal sheet নিজে keyboard-এর ওপরে ওঠে না; শুধু height কমালে
    // নিচের অংশ keyboard-এর পেছনে ঢাকা পড়ে দৃশ্যমান অংশ ছোট হতো।
    // তাই keyboard-এর সমান bottom padding দিয়ে sheet-কে ঠিক ওপরে
    // তুলে, ওপরে মাত্র ৮px ফাঁক রেখে প্রায় পুরো জায়গা দেওয়া হয়।
    final sheetH = keyboardOpen ? screenH - kb - 8 : screenH * 0.94;
    return Padding(
      padding: EdgeInsets.only(bottom: kb),
      child: Container(
        height: sheetH,
        decoration: BoxDecoration(
          color: c.surfaceColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        ),
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          child: Stack(
            children: [
              Positioned(
                right: -14,
                top: -16,
                child: RepaintBoundary(
                  child: _SwayingNoteDecor(
                    icon: Icons.local_florist_rounded,
                    color: accent,
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  18,
                  keyboardOpen ? 6 : 10,
                  18,
                  keyboardOpen ? 8 : 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 42,
                        height: 4,
                        decoration: BoxDecoration(
                          color: c.textSecondary.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    SizedBox(height: keyboardOpen ? 6 : 12),
                    Row(
                      children: [
                        headerBtn(
                          Icons.keyboard_arrow_down_rounded,
                          'বন্ধ করুন (auto-save হয়)',
                          _close,
                        ),
                        const SizedBox(width: 8),
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 250),
                          child: Row(
                            key: ValueKey(_dirty),
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _dirty
                                    ? Icons.sync_rounded
                                    : Icons.check_circle_rounded,
                                size: 14,
                                color: _dirty ? c.textSecondary : c.income,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                _dirty ? 'সংরক্ষণ হচ্ছে…' : 'সংরক্ষিত',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: c.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Spacer(),
                        headerBtn(
                          _pinned
                              ? Icons.push_pin_rounded
                              : Icons.push_pin_outlined,
                          _pinned ? 'পিন খুলুন' : 'পিন করুন',
                          () {
                            setState(() => _pinned = !_pinned);
                            _markDirty();
                          },
                          color: _pinned ? accent : null,
                          active: _pinned,
                        ),
                        const SizedBox(width: 7),
                        headerBtn(
                          _preview
                              ? Icons.edit_rounded
                              : Icons.visibility_rounded,
                          _preview ? 'লিখুন' : 'প্রিভিউ (টিক দেওয়া যায়)',
                          () => setState(() => _preview = !_preview),
                          active: _preview,
                        ),
                        const SizedBox(width: 7),
                        if (_aiLoading)
                          SizedBox(
                            width: 37,
                            height: 37,
                            child: Center(
                              child: SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: c.glow,
                                ),
                              ),
                            ),
                          )
                        else
                          headerBtn(
                            Icons.auto_awesome_rounded,
                            'AI সাজাও / ভুল ঠিক',
                            _openNoteAi,
                            color: c.glow,
                          ),
                        const SizedBox(width: 7),
                        headerBtn(
                          Icons.more_horiz_rounded,
                          'অপশন (ট্যাগ, ফোল্ডার, রং…)',
                          _openOptions,
                        ),
                      ],
                    ),
                    SizedBox(height: keyboardOpen ? 4 : 10),
                    TextField(
                      controller: _titleCtrl,
                      autofocus: _isNew,
                      maxLines: kb > 0 ? 1 : 2,
                      scrollPadding: const EdgeInsets.only(bottom: 120),
                      style: TextStyle(
                        fontSize: keyboardOpen ? 20 : 23,
                        height: 1.25,
                        fontWeight: FontWeight.w800,
                        color: c.textPrimary,
                      ),
                      decoration: InputDecoration(
                        hintText: 'শিরোনাম',
                        hintStyle: TextStyle(
                          color: c.textSecondary.withValues(alpha: 0.6),
                        ),
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    if (kb == 0) const SizedBox(height: 5),
                    if (kb == 0)
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '${DateFormat('d MMM yyyy').format(widget.note?.updatedAt ?? DateTime.now())} · $words শব্দ',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: c.textSecondary,
                            ),
                          ),
                          if (progress.total > 0)
                            Text(
                              '☑ ${progress.done}/${progress.total}',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: accent,
                              ),
                            ),
                          GestureDetector(
                            onTap: _pickFolder,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.folder_rounded,
                                  size: 13,
                                  color: c.textSecondary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  _folder ?? 'ফোল্ডার',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: c.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          for (final t in _tags)
                            Text(
                              '#$t',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: accent,
                              ),
                            ),
                        ],
                      ),
                    SizedBox(height: keyboardOpen ? 4 : 8),
                    Divider(
                      height: 1,
                      color: Colors.white.withValues(
                        alpha: c.isLight ? 0.5 : 0.09,
                      ),
                    ),
                    _mediaStrip(),
                    if (!_preview && _suggestions.isNotEmpty) _suggestionBar(c),
                    Expanded(child: _editorBody(c)),
                    if (!_preview)
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: keyboardOpen ? 118 : 320,
                        ),
                        child: SingleChildScrollView(
                          child: _noteAiBar(c, compact: keyboardOpen),
                        ),
                      ),
                    if (keyboardOpen && !_preview) ...[
                      const SizedBox(height: 6),
                      // Keyboard-এর সময় toolbar ও "হয়ে গেছে" এক সারিতে —
                      // আলাদা সারির জায়গাটা লেখার ঘর পায়।
                      Row(
                        children: [
                          if (_created) ...[
                            headerBtn(
                              Icons.delete_outline_rounded,
                              'মুছে ফেলুন',
                              _deleteNote,
                              color: c.expense,
                            ),
                            const SizedBox(width: 6),
                          ],
                          Expanded(child: _toolbar()),
                          const SizedBox(width: 8),
                          FilledButton.icon(
                            onPressed: _close,
                            style: FilledButton.styleFrom(
                              backgroundColor: c.primary,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                            ),
                            icon: const Icon(
                              Icons.check_rounded,
                              size: 16,
                              color: Colors.white,
                            ),
                            label: const Text(
                              'হয়ে গেছে',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ] else ...[
                      if (!_preview) ...[const SizedBox(height: 8), _toolbar()],
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          if (_created)
                            headerBtn(
                              Icons.delete_outline_rounded,
                              'মুছে ফেলুন',
                              _deleteNote,
                              color: c.expense,
                            ),
                          const Spacer(),
                          FilledButton.icon(
                            onPressed: _close,
                            style: FilledButton.styleFrom(
                              backgroundColor: c.primary,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 11,
                              ),
                            ),
                            icon: const Icon(
                              Icons.check_rounded,
                              size: 17,
                              color: Colors.white,
                            ),
                            label: const Text(
                              'হয়ে গেছে',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _editorBody(AppColors c) {
    if (!_unlocked) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.lock_rounded,
              size: 52,
              color: c.glow.withValues(alpha: 0.7),
            ),
            const SizedBox(height: 14),
            Text(
              'ব্যক্তিগত নোট',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'PIN দিয়ে আনলক করুন',
              style: TextStyle(fontSize: 13, color: c.textSecondary),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: _promptPin,
              style: FilledButton.styleFrom(backgroundColor: c.primary),
              icon: const Icon(Icons.lock_open_rounded, size: 18),
              label: const Text('আনলক', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      );
    }
    if (_preview) {
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: c.isLight ? 0.45 : 0.04),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: Colors.white.withValues(alpha: c.isLight ? 0.55 : 0.09),
          ),
        ),
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_aiResult != null && _contentCtrl.text.trim().isNotEmpty) ...[
                Row(
                  children: [
                    Icon(Icons.auto_awesome_rounded, size: 13, color: c.glow),
                    const SizedBox(width: 4),
                    Text(
                      'AI সাজেশন',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                        color: c.glow,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                BeautifiedTreeCard(
                  raw: _contentCtrl.text,
                  blueprint: _aiResult?.tree,
                  aiSource: _aiResult?.source,
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Divider(
                        color: c.textSecondary.withValues(alpha: 0.25),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        'মূল লেখা',
                        style: TextStyle(fontSize: 11, color: c.textSecondary),
                      ),
                    ),
                    Expanded(
                      child: Divider(
                        color: c.textSecondary.withValues(alpha: 0.25),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
              ],
              SelectionArea(
                child: MarkupText(
                  _contentCtrl.text.isEmpty ? '_খালি নোট_' : _contentCtrl.text,
                  baseColor: c.textPrimary,
                  interactiveChecks: true,
                  onToggleCheck: _toggleCheck,
                ),
              ),
            ],
          ),
        ),
      );
    }
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return TextField(
      controller: _contentCtrl,
      scrollController: _editorScroll,
      maxLines: null,
      expands: true,
      // Cursor যেন toolbar/keyboard-এর কাছে ঢাকা না পড়ে —
      // লিখতে লিখতে নিজে scroll করে cursor দৃশ্যমান রাখে।
      // Keyboard খোলা থাকলে বাড়তি ফাঁক কম, লেখার জায়গা বেশি।
      scrollPadding: EdgeInsets.only(
        top: keyboardOpen ? 36 : 60,
        bottom: keyboardOpen ? 36 : 160,
      ),
      textAlignVertical: TextAlignVertical.top,
      style: TextStyle(fontSize: 15, height: 1.6, color: c.textPrimary),
      decoration: InputDecoration(
        hintText: 'লিখুন… নিচের toolbar দিয়ে bold, list, checklist করুন',
        hintStyle: TextStyle(
          color: c.textSecondary.withValues(alpha: 0.65),
          fontSize: 14,
        ),
        border: InputBorder.none,
        contentPadding: EdgeInsets.only(
          top: 10,
          bottom: keyboardOpen ? 24 : 90,
        ),
      ),
    );
  }
}

class _OutlineBranch extends StatefulWidget {
  final AppColors c;
  final String title;
  final int level;
  final Color color;
  final String? dateLabel;
  final String content;
  final ValueChanged<int> onToggleCheck;

  const _OutlineBranch({
    required this.c,
    required this.title,
    required this.level,
    required this.color,
    required this.dateLabel,
    required this.content,
    required this.onToggleCheck,
  });

  @override
  State<_OutlineBranch> createState() => _OutlineBranchState();
}

class _OutlineBranchState extends State<_OutlineBranch> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final lv = widget.level;
    final fontSize = lv == 1
        ? 17.0
        : lv == 2
        ? 15.0
        : lv == 3
        ? 13.0
        : 12.0;
    return Container(
      decoration: BoxDecoration(
        color: c.cardColor.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: widget.color.withValues(alpha: 0.45)),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: widget.color.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(
                      Icons.account_tree_rounded,
                      size: 17,
                      color: widget.color,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                widget.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: fontSize,
                                  fontWeight: lv == 1
                                      ? FontWeight.w900
                                      : FontWeight.w700,
                                  color: c.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (widget.dateLabel != null) ...[
                          const SizedBox(height: 3),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: widget.color.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.calendar_today_rounded,
                                    size: 10,
                                    color: widget.color,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    widget.dateLabel!,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: widget.color,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  AnimatedRotation(
                    turns: _open ? 0.5 : 0,
                    duration: const Duration(milliseconds: 260),
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 20,
                      color: c.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeInOut,
            alignment: Alignment.topCenter,
            child: _open
                ? Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(color: widget.color, width: 3),
                        top: BorderSide(
                          color: widget.color.withValues(alpha: 0.2),
                        ),
                      ),
                    ),
                    child: widget.content.trim().isNotEmpty
                        ? MarkupText(
                            widget.content,
                            baseColor: c.textPrimary,
                            interactiveChecks: true,
                            onToggleCheck: widget.onToggleCheck,
                          )
                        : Text(
                            'এই অংশের বিষয়বস্তু খালি',
                            style: TextStyle(
                              fontSize: 11,
                              color: c.textSecondary,
                            ),
                          ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

class _MarketAiTreeSheet extends StatefulWidget {
  final AppColors c;
  final String prompt;
  final String raw;
  const _MarketAiTreeSheet({
    required this.c,
    required this.prompt,
    required this.raw,
  });

  @override
  State<_MarketAiTreeSheet> createState() => _MarketAiTreeSheetState();
}

class _MarketAiTreeSheetState extends State<_MarketAiTreeSheet> {
  TreeBlueprint? _tree;
  String? _source;
  String? _error;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    setState(() => _error = null);
    try {
      final r = await AiEnhancer.enhance(
        widget.prompt,
        allowOnline: true,
      ).timeout(const Duration(seconds: 25));
      if (!mounted) return;
      setState(() {
        _tree = r.tree;
        _source = r.source;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    return Container(
      height: MediaQuery.of(context).size.height * 0.66,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
      decoration: BoxDecoration(
        color: c.surfaceColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome_rounded, size: 18, color: c.glow),
              const SizedBox(width: 8),
              Text(
                'AI বাজার সাজেশন',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: c.textPrimary,
                ),
              ),
              const Spacer(),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: Icon(Icons.close_rounded, color: c.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'প্রতিদিনের বাজার → আইকন + ট্রি',
            style: TextStyle(fontSize: 11, color: c.textSecondary),
          ),
          const SizedBox(height: 10),
          Expanded(child: _body(c)),
        ],
      ),
    );
  }

  Widget _body(AppColors c) {
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.cloud_off_rounded, size: 32, color: c.textSecondary),
            const SizedBox(height: 10),
            Text(
              'AI সাজেশন বানানো গেল না',
              style: TextStyle(fontSize: 14, color: c.textSecondary),
            ),
            const SizedBox(height: 4),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: c.expense),
            ),
            const SizedBox(height: 10),
            FilledButton.tonalIcon(
              onPressed: _run,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('আবার চেষ্টা'),
            ),
          ],
        ),
      );
    }
    if (_tree == null) {
      return const Center(
        child: SizedBox(
          width: 26,
          height: 26,
          child: CircularProgressIndicator(strokeWidth: 2.5),
        ),
      );
    }
    if (!_tree!.hasNodes) {
      return Center(
        child: Text(
          'কোনো সাজেশন মেলেনি',
          style: TextStyle(color: c.textSecondary),
        ),
      );
    }
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      child: BeautifiedTreeCard(
        raw: widget.raw,
        blueprint: _tree,
        aiSource: _source,
        animate: true,
      ),
    );
  }
}
