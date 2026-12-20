import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';
import 'package:lifeos/models/task.dart';
import 'package:lifeos/services/ai_enhancer.dart';
import 'package:lifeos/services/ai_tree_store.dart';
import 'package:lifeos/services/clipboard_capture.dart';
import 'package:lifeos/services/clipboard_store.dart';
import 'package:lifeos/services/command_parser.dart' show CommandParser;
import 'package:lifeos/services/detect_text.dart';
import 'package:lifeos/services/task_brain.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/app_background.dart';
import 'package:lifeos/widgets/beautified_tree_card.dart';
import 'package:lifeos/widgets/entrance_item.dart';
import 'package:lifeos/widgets/note_chooser_sheet.dart';

/// Smart Clipboard — ধরন অনুযায়ী রঙের চিকন glass কার্ড, কার্ডেই কাজের
/// বোতাম, চাপলে details (পুরো লেখা, select করে copy)।
class ClipboardInboxScreen extends StatefulWidget {
  const ClipboardInboxScreen({super.key});

  @override
  State<ClipboardInboxScreen> createState() => _ClipboardInboxScreenState();
}

class _ClipboardInboxScreenState extends State<ClipboardInboxScreen>
    with WidgetsBindingObserver {
  final _searchController = TextEditingController();
  String _query = '';
  String _filter = 'all';
  bool? _accessibilityOn;

  static const _filters = <(String, String)>[
    ('all', 'সব'),
    ('pinned', '📌 পিন'),
    ('link', '🔗 লিংক'),
    ('phone', '📱 নম্বর'),
    ('code', '🔑 কোড'),
    ('email', '✉️ ইমেইল'),
    ('wifi', '📶 Wi-Fi'),
    ('text', '📝 লেখা'),
    ('sensitive', '🔐 গোপন'),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _collect());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _collect();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchController.dispose();
    super.dispose();
  }

  /// বাইরে জমা হওয়া + system clipboard — দুটোই সংগ্রহ।
  Future<void> _collect() async {
    final outside = await ClipboardCapture.pollCaptured();
    var added = outside > 0;
    try {
      final data = await Clipboard.getData('text/plain');
      final t = data?.text?.trim();
      if (t != null && t.isNotEmpty && ClipboardStore.add(t)) added = true;
    } catch (_) {}
    final on = await ClipboardCapture.accessibilityEnabled();
    if (!mounted) return;
    setState(() => _accessibilityOn = on);
    if (added) showCopyAnimation(context, 'কপি করা লেখা জমা হলো');
  }

  Future<void> _grabClipboard() async {
    final data = await Clipboard.getData('text/plain');
    final t = data?.text?.trim();
    if (!mounted) return;
    if (t == null || t.isEmpty) {
      showCopyAnimation(context, 'ক্লিপবোর্ড খালি', ok: false);
      return;
    }
    ClipboardStore.add(t);
    showCopyAnimation(context, 'ক্লিপবোর্ড থেকে জমা হয়েছে');
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return AppBackground(
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Smart Clipboard',
                          style: TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                            color: c.textPrimary,
                          ),
                        ),
                        Text(
                          'copy করলেই এখানে জমা হবে',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: _grabClipboard,
                    style: IconButton.styleFrom(
                      backgroundColor: c.primary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                    ),
                    icon: const Icon(
                      Icons.content_paste_go_rounded,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
            if (_accessibilityOn == false) _permissionBanner(c),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: TextField(
                controller: _searchController,
                onChanged: (v) => setState(() => _query = v),
                style: TextStyle(color: c.textPrimary, fontSize: 14),
                decoration: InputDecoration(
                  hintText: 'খুঁজুন...',
                  hintStyle: TextStyle(color: c.textSecondary),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    color: c.textSecondary,
                  ),
                  filled: true,
                  fillColor: c.cardColor.withValues(alpha: 0.7),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 9),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  for (final (value, label) in _filters)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: _chip(c, value, label),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ValueListenableBuilder(
                valueListenable: Hive.box('clipboard').listenable(),
                builder: (context, box, _) {
                  final items = ClipboardStore.visible(
                    filter: _filter,
                    query: _query,
                  );
                  if (items.isEmpty) return _empty(c);
                  return ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    physics: const BouncingScrollPhysics(),
                    itemCount: items.length,
                    itemBuilder: (context, i) => EntranceItem(
                      order: i,
                      child: _ClipCard(
                        entry: items[i],
                        decorIndex: i,
                        onOpen: () => _openDetails(items[i]),
                        onDelete: () => _delete(items[i]),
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

  Widget _chip(AppColors c, String value, String label) {
    final selected = _filter == value;
    return InkWell(
      onTap: () => setState(() => _filter = value),
      borderRadius: BorderRadius.circular(8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? c.primary.withValues(alpha: 0.22)
              : Colors.white.withValues(alpha: c.isLight ? 0.4 : 0.07),
          border: Border.all(
            color: selected
                ? c.primary.withValues(alpha: 0.6)
                : Colors.white.withValues(alpha: 0.14),
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            color: selected ? c.primary : c.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _permissionBanner(AppColors c) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: c.glow.withValues(alpha: 0.1),
        border: Border.all(color: c.glow.withValues(alpha: 0.4)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 19, color: c.glow),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              'অ্যাপের বাইরে copy করলেও জমা হতে Accessibility অনুমতি লাগবে। '
              'অনুমতি না দিলে অ্যাপে ঢুকলেই জমা হবে।',
              style: TextStyle(
                fontSize: 11.5,
                color: c.textPrimary,
                height: 1.45,
              ),
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: ClipboardCapture.openAccessibilitySettings,
            child: const Text(
              'অনুমতি দিন',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }

  Widget _empty(AppColors c) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.content_paste_search_rounded,
            size: 56,
            color: c.textSecondary.withValues(alpha: 0.35),
          ),
          const SizedBox(height: 14),
          Text(
            'কিছু copy/share করুন — এখানে জমা হবে',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: c.textSecondary),
          ),
          const SizedBox(height: 6),
          Text(
            'কার্ড চেপে ধরলে পিন · swipe-এ মুছা (undo সহ)',
            style: TextStyle(fontSize: 11.5, color: c.textSecondary),
          ),
        ],
      ),
    );
  }

  void _delete(Map<String, dynamic> e) {
    final removed = ClipboardStore.remove(e['id'] as String);
    if (removed == null || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('মুছে ফেলা হয়েছে'),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: 'ফেরত আনো',
            onPressed: () => ClipboardStore.restore(removed),
          ),
        ),
      );
  }

  void _openDetails(Map<String, dynamic> e) {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => ClipDetailsScreen(entry: e)));
  }
}

/// ধরন অনুযায়ী রং ও icon।
({Color color, IconData icon}) clipTypeStyle(
  AppColors c,
  String type,
  bool sensitive,
) {
  if (sensitive) {
    return (color: const Color(0xFFFFB4A2), icon: Icons.lock_rounded);
  }
  return switch (type) {
    'link' => (color: const Color(0xFF93C5FD), icon: Icons.link_rounded),
    'phone' => (color: const Color(0xFF7EE2B8), icon: Icons.phone_rounded),
    'email' => (
      color: const Color(0xFFC4B5FD),
      icon: Icons.alternate_email_rounded,
    ),
    'wifi' => (color: const Color(0xFF67E8F9), icon: Icons.wifi_rounded),
    'code' ||
    'json' => (color: const Color(0xFFFCD34D), icon: Icons.code_rounded),
    _ => (color: c.primary, icon: Icons.notes_rounded),
  };
}

const _decors = ['🌸', '🦋', '🌿', '🐦', '🌼', '🕊️'];

class _ClipCard extends StatefulWidget {
  final Map<String, dynamic> entry;
  final int decorIndex;
  final VoidCallback onOpen;
  final VoidCallback onDelete;
  const _ClipCard({
    required this.entry,
    required this.decorIndex,
    required this.onOpen,
    required this.onDelete,
  });

  @override
  State<_ClipCard> createState() => _ClipCardState();
}

class _ClipCardState extends State<_ClipCard> {
  bool _revealed = false;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final e = widget.entry;
    final text = e['text'] as String? ?? '';
    final type = e['type'] as String? ?? 'text';
    final sensitive = e['sensitive'] == true;
    final pinned = ClipboardStore.isPinned(e);
    final style = clipTypeStyle(c, type, sensitive);
    final masked = sensitive && !_revealed;
    final at = DateTime.tryParse(e['at'] as String? ?? '');

    final card = ClipRRect(
      borderRadius: BorderRadius.circular(11),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              style.color.withValues(alpha: c.isLight ? 0.16 : 0.12),
              Colors.white.withValues(alpha: c.isLight ? 0.4 : 0.04),
            ],
          ),
          border: Border.all(color: style.color.withValues(alpha: 0.38)),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Stack(
          children: [
            Positioned(
              right: 2,
              top: -8,
              child: RepaintBoundary(
                child: _SwayingDecor(
                  _decors[widget.decorIndex % _decors.length],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(style.icon, size: 20, color: style.color),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              masked ? '••••••••' : text,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: c.textPrimary,
                                height: 1.45,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${clipTypeLabel(type, sensitive: sensitive)}'
                              '${at != null ? ' · ${DateFormat('d MMM, HH:mm').format(at)}' : ''}'
                              '${pinned ? ' · 📌' : ''}',
                              style: TextStyle(
                                fontSize: 11,
                                color: c.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (masked)
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: 'দেখুন',
                          onPressed: () => setState(() => _revealed = true),
                          icon: Icon(
                            Icons.visibility_rounded,
                            size: 19,
                            color: style.color,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 9),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (type == 'link' && !sensitive)
                        _action(
                          c,
                          style.color,
                          Icons.open_in_new_rounded,
                          'খুলুন',
                          () => _openLink(context, text),
                        ),
                      if (type == 'phone' && !sensitive)
                        _action(
                          c,
                          style.color,
                          Icons.call_rounded,
                          'কল করুন',
                          () => ClipboardCapture.dial(text),
                        ),
                      _action(
                        c,
                        style.color,
                        Icons.copy_rounded,
                        'Copy',
                        () => copyWithAnimation(context, text),
                      ),
                      _action(
                        c,
                        style.color,
                        Icons.note_add_rounded,
                        'নোটে রাখুন',
                        () => saveToNote(context, e),
                      ),
                      if (!sensitive)
                        _action(
                          c,
                          style.color,
                          Icons.task_alt_rounded,
                          'কাজ বানান',
                          () => makeTask(context, text),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Dismissible(
        key: ValueKey(e['id']),
        direction: DismissDirection.endToStart,
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 18),
          decoration: BoxDecoration(
            color: c.expense.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(Icons.delete_outline_rounded, color: c.expense),
        ),
        onDismissed: (_) => widget.onDelete(),
        child: InkWell(
          onTap: masked
              ? () => setState(() => _revealed = true)
              : widget.onOpen,
          onLongPress: () {
            ClipboardStore.togglePin(e['id'] as String);
            showCopyAnimation(
              context,
              pinned ? 'পিন খোলা হলো' : '📌 পিন করা হলো',
            );
          },
          borderRadius: BorderRadius.circular(11),
          child: card,
        ),
      ),
    );
  }

  Widget _action(
    AppColors c,
    Color color,
    IconData icon,
    String label,
    VoidCallback onTap,
  ) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(7),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: c.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openLink(BuildContext context, String text) async {
    final ok = await ClipboardCapture.openUrl(text.trim());
    if (!ok && context.mounted) {
      showCopyAnimation(context, 'লিংক খোলা যায়নি', ok: false);
    }
  }
}

/// কার্ডের ভেতরে হালকা দোলা নকশা — clip করা, বাইরে বেরোয় না।
/// স্থির নকশা — আগে প্রতিটা কার্ডে অনন্ত দোলা চলত।
class _SwayingDecor extends StatelessWidget {
  final String glyph;
  const _SwayingDecor(this.glyph);

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Transform.rotate(
        angle: -0.07,
        child: Text(
          glyph,
          style: const TextStyle(fontSize: 34, color: Colors.white10),
        ),
      ),
    );
  }
}

/// Copy হলে সুন্দর animation — মাঝখানে টিক বুদবুদ উঠে মিলিয়ে যায়।
void showCopyAnimation(BuildContext context, String message, {bool ok = true}) {
  final overlay = Overlay.of(context);
  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (context) =>
        _CopyBubble(message: message, ok: ok, onDone: () => entry.remove()),
  );
  overlay.insert(entry);
}

Future<void> copyWithAnimation(BuildContext context, String text) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) showCopyAnimation(context, 'কপি হয়েছে ✓');
}

class _CopyBubble extends StatefulWidget {
  final String message;
  final bool ok;
  final VoidCallback onDone;
  const _CopyBubble({
    required this.message,
    required this.ok,
    required this.onDone,
  });

  @override
  State<_CopyBubble> createState() => _CopyBubbleState();
}

class _CopyBubbleState extends State<_CopyBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ac = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  )..forward().whenComplete(widget.onDone);

  @override
  void dispose() {
    _ac.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    return IgnorePointer(
      child: Center(
        child: AnimatedBuilder(
          animation: _ac,
          builder: (context, child) {
            final t = _ac.value;
            final scale = t < 0.25
                ? Curves.elasticOut.transform(t / 0.25)
                : 1.0;
            final opacity = t > 0.75 ? 1 - (t - 0.75) / 0.25 : 1.0;
            return Opacity(
              opacity: opacity.clamp(0.0, 1.0),
              child: Transform.scale(scale: scale, child: child),
            );
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
            decoration: BoxDecoration(
              color: c.cardColor.withValues(alpha: 0.94),
              border: Border.all(
                color: (widget.ok ? const Color(0xFF7EE2B8) : c.expense)
                    .withValues(alpha: 0.6),
              ),
              borderRadius: BorderRadius.circular(11),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black38,
                  blurRadius: 18,
                  offset: Offset(0, 6),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  widget.ok
                      ? Icons.check_circle_rounded
                      : Icons.info_outline_rounded,
                  color: widget.ok ? const Color(0xFF7EE2B8) : c.expense,
                  size: 21,
                ),
                const SizedBox(width: 9),
                Text(
                  widget.message,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: c.textPrimary,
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

Future<void> saveToNote(BuildContext context, Map<String, dynamic> e) async {
  final dest = await NoteChooser.pick(context);
  if (dest == null || !context.mounted) return;
  NoteChooser.appendTo(
    noteId: dest['id'] as String?,
    title: dest['title'] as String?,
    block:
        '# 📋 ${clipTypeLabel(e['type'] as String? ?? 'text')}\n>${e['text']}',
  );
  if (context.mounted) {
    showCopyAnimation(context, 'নোটে যোগ হয়েছে: ${dest['title']}');
  }
}

void makeTask(BuildContext context, String text) {
  final b =
      TaskBrain.analyze(text) ??
      TaskBrain(title: text.trim().replaceAll(RegExp(r'\s+'), ' '));
  final now = DateTime.now();
  Hive.box<Task>('tasks').add(
    Task(
      id: now.millisecondsSinceEpoch.toString(),
      title: b.title.isEmpty ? text.trim() : b.title,
      priority: CommandParser.exportPriority(b.priority),
      createdAt: now,
      deadline: b.deadline,
      category: b.category,
      expectedCost: b.expectedCost,
      recurrence: b.recurrence?.toMap(),
    )..setItemList(b.items),
  );
  showCopyAnimation(context, '📌 কাজ বানানো হলো');
}

/// Details পর্দা — পুরো লেখা, select করে অংশ copy, share, নোট/কাজ।
class ClipDetailsScreen extends StatefulWidget {
  final Map<String, dynamic> entry;
  const ClipDetailsScreen({super.key, required this.entry});

  @override
  State<ClipDetailsScreen> createState() => _ClipDetailsScreenState();
}

class _ClipDetailsScreenState extends State<ClipDetailsScreen> {
  bool _revealed = false;
  bool _treeLoading = false;
  TextSelection _selection = const TextSelection.collapsed(offset: 0);

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final e = widget.entry;
    final text = e['text'] as String? ?? '';
    final type = e['type'] as String? ?? 'text';
    final sensitive = e['sensitive'] == true;
    final style = clipTypeStyle(c, type, sensitive);
    final at = DateTime.tryParse(e['at'] as String? ?? '');
    final masked = sensitive && !_revealed;
    final clipTree = AiTreeStore.getClip(e['id'] as String);
    final selected = ClipboardStore.selectedPart(
      text,
      _selection.start,
      _selection.end,
    );

    return AppBackground(
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 10, 16, 4),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.arrow_back_rounded, color: c.textPrimary),
                  ),
                  Icon(style.icon, size: 20, color: style.color),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          clipTypeLabel(type, sensitive: sensitive),
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: c.textPrimary,
                          ),
                        ),
                        Text(
                          '${at != null ? DateFormat('d MMM yyyy, HH:mm').format(at) : ''}'
                          ' · ${text.length} অক্ষর'
                          '${e['source'] == 'outside' ? ' · বাইরে থেকে copy' : ''}',
                          style: TextStyle(
                            fontSize: 11,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'পিন',
                    onPressed: () {
                      ClipboardStore.togglePin(e['id'] as String);
                      setState(() {});
                    },
                    icon: Icon(
                      ClipboardStore.isPinned(e)
                          ? Icons.push_pin_rounded
                          : Icons.push_pin_outlined,
                      color: style.color,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                physics: const BouncingScrollPhysics(),
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(11),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            style.color.withValues(alpha: 0.12),
                            Colors.white.withValues(alpha: 0.04),
                          ],
                        ),
                        border: Border.all(
                          color: style.color.withValues(alpha: 0.38),
                        ),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Stack(
                        children: [
                          const Positioned(
                            right: 2,
                            top: -8,
                            child: RepaintBoundary(child: _SwayingDecor('🌸')),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(15),
                            child: masked
                                ? Column(
                                    children: [
                                      Icon(
                                        Icons.lock_rounded,
                                        size: 34,
                                        color: style.color,
                                      ),
                                      const SizedBox(height: 10),
                                      Text(
                                        'গোপন লেখা লুকানো আছে',
                                        style: TextStyle(
                                          color: c.textPrimary,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      FilledButton.icon(
                                        onPressed: () =>
                                            setState(() => _revealed = true),
                                        icon: const Icon(
                                          Icons.visibility_rounded,
                                          size: 17,
                                        ),
                                        label: const Text('দেখুন'),
                                      ),
                                    ],
                                  )
                                : SelectableText(
                                    text,
                                    onSelectionChanged: (selection, _) =>
                                        setState(() => _selection = selection),
                                    style: TextStyle(
                                      fontSize: 15,
                                      color: c.textPrimary,
                                      height: 1.65,
                                    ),
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (!masked && selected.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: () => copyWithAnimation(context, selected),
                      icon: const Icon(Icons.content_copy_rounded, size: 17),
                      label: Text(
                        'বেছে নেওয়া অংশ copy (${selected.length} অক্ষর)',
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 7,
                    runSpacing: 7,
                    children: [
                      _detailAction(
                        c,
                        style.color,
                        Icons.copy_rounded,
                        'পুরো copy',
                        () => copyWithAnimation(context, text),
                      ),
                      _detailAction(
                        c,
                        style.color,
                        Icons.share_rounded,
                        'Share',
                        () => ClipboardCapture.shareText(text),
                      ),
                      if (type == 'link' && !sensitive)
                        _detailAction(
                          c,
                          style.color,
                          Icons.open_in_new_rounded,
                          'খুলুন',
                          () => ClipboardCapture.openUrl(text.trim()),
                        ),
                      if (type == 'phone' && !sensitive)
                        _detailAction(
                          c,
                          style.color,
                          Icons.call_rounded,
                          'কল করুন',
                          () => ClipboardCapture.dial(text),
                        ),
                      _detailAction(
                        c,
                        style.color,
                        Icons.note_add_rounded,
                        'নোটে রাখুন',
                        () => saveToNote(context, e),
                      ),
                      if (!sensitive)
                        _detailAction(
                          c,
                          style.color,
                          Icons.task_alt_rounded,
                          'কাজ বানান',
                          () => makeTask(context, text),
                        ),
                      _detailAction(
                        c,
                        style.color,
                        Icons.auto_awesome_rounded,
                        _treeLoading ? 'AI ভাবছে…' : 'AI সাজানো',
                        _treeLoading ? null : () => _genTree(e, text),
                      ),
                    ],
                  ),
                  if (!masked && text.length > 60) ...[
                    const SizedBox(height: 14),
                    Text(
                      '✨ মূল কথাসমূহ',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: c.glow,
                      ),
                    ),
                    const SizedBox(height: 5),
                    for (final p in TextInsight.keyPoints(text).take(4))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Text(
                          '• $p',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: c.textSecondary,
                            height: 1.5,
                          ),
                        ),
                      ),
                  ],
                  if (clipTree != null) ...[
                    const SizedBox(height: 14),
                    BeautifiedTreeCard(
                      raw: text,
                      blueprint: clipTree.blueprint,
                      aiSource: clipTree.source,
                      animate: false,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _detailAction(
    AppColors c,
    Color color,
    IconData icon,
    String label,
    VoidCallback? onTap,
  ) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.16),
          border: Border.all(color: color.withValues(alpha: 0.35)),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: c.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _genTree(Map<String, dynamic> e, String text) async {
    final id = e['id'] as String;
    if (AiTreeStore.getClip(id) != null) {
      AiTreeStore.removeClip(id);
      setState(() {});
      return;
    }
    setState(() => _treeLoading = true);
    try {
      final r = await AiEnhancer.enhance(
        text,
        allowOnline: true,
      ).timeout(const Duration(seconds: 20));
      AiTreeStore.saveClip(id, r.tree, source: r.source);
    } catch (_) {}
    if (mounted) setState(() => _treeLoading = false);
  }
}
