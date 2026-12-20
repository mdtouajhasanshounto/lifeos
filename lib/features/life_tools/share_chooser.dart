import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/features/life_tools/life_tools_store.dart';
import 'package:lifeos/models/expense.dart';
import 'package:lifeos/models/note.dart';
import 'package:lifeos/models/task.dart';
import 'package:lifeos/services/detect_text.dart';
import 'package:lifeos/services/money_quick_parse.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/widgets/slim_glass_card.dart';

/// অন্য অ্যাপ থেকে share করা লেখা কোথায় রাখবে — নোট / কাজ / খরচ /
/// Smart Clipboard। খরচ বুঝতে পারলে টাকাসহ দেখায়।
Future<void> showShareChooser(BuildContext context, String text) async {
  final c = AppTheme.of(context);
  final parsed = MoneyQuickParse.parse(text);
  final firstLine = text.trim().split('\n').first;

  Future<void> saveNote() async {
    final now = DateTime.now();
    await Hive.box<Note>('notes').add(
      Note(
        id: LifeTools.newId(),
        title: firstLine.length > 60
            ? '${firstLine.substring(0, 60)}…'
            : firstLine,
        content: text,
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  Future<void> saveTask() async {
    final now = DateTime.now();
    await Hive.box<Task>('tasks').add(
      Task(
        id: LifeTools.newId(),
        title: firstLine.length > 80
            ? '${firstLine.substring(0, 80)}…'
            : firstLine,
        description: text == firstLine ? null : text,
        createdAt: now,
        status: 'todo',
      ),
    );
  }

  Future<void> saveExpense() async {
    if (parsed == null) return;
    await Hive.box<Expense>('expenses').add(
      Expense(
        id: LifeTools.newId(),
        title: parsed.title,
        amount: parsed.amount,
        category: parsed.category,
        date: DateTime.now(),
        note: 'Share থেকে',
      ),
    );
  }

  Future<void> saveClipboard() async {
    await Hive.box('clipboard').add({
      'id': LifeTools.newId(),
      'text': text,
      'type': TextInsight.typeOf(text),
      'at': DateTime.now().toIso8601String(),
      'sensitive': TextInsight.isSensitive(text),
      'starred': false,
    });
  }

  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      Future<void> choose(Future<void> Function() save, String message) async {
        await save();
        if (ctx.mounted) {
          Navigator.pop(ctx);
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(message)));
        }
      }

      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Share করা লেখা কোথায় রাখবে?',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: c.cardColor.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                text.length > 220 ? '${text.substring(0, 220)}…' : text,
                style: TextStyle(fontSize: 12.5, color: c.textSecondary),
              ),
            ),
            const SizedBox(height: 14),
            SlimGlassCard(
              icon: Icons.sticky_note_2_rounded,
              title: 'নোটে রাখো',
              subtitle: 'নোট তালিকায় যোগ হবে',
              accent: c.glow,
              decor: CardDecor.flower,
              order: 0,
              onTap: () => choose(saveNote, 'নোটে রাখা হয়েছে'),
            ),
            const SizedBox(height: 8),
            SlimGlassCard(
              icon: Icons.fact_check_rounded,
              title: 'কাজ বানাও',
              subtitle: 'কাজের তালিকায় যোগ হবে',
              accent: c.income,
              decor: CardDecor.leaf,
              order: 1,
              onTap: () => choose(saveTask, 'কাজ বানানো হয়েছে'),
            ),
            if (parsed != null) ...[
              const SizedBox(height: 8),
              SlimGlassCard(
                icon: Icons.account_balance_wallet_rounded,
                title:
                    'খরচ লেখো — ${parsed.title} ${LifeTools.bnNum(parsed.amount.toStringAsFixed(0))} টাকা',
                subtitle: 'হিসাবে যোগ হবে',
                accent: c.mediumPriority,
                decor: CardDecor.butterfly,
                order: 2,
                onTap: () => choose(saveExpense, 'খরচ লেখা হয়েছে'),
              ),
            ],
            const SizedBox(height: 8),
            SlimGlassCard(
              icon: Icons.content_paste_rounded,
              title: 'Smart Clipboard-এ রাখো',
              subtitle: 'পরে ব্যবহারের জন্য জমা থাকবে',
              accent: c.secondary,
              decor: CardDecor.bird,
              order: 3,
              onTap: () => choose(saveClipboard, 'Clipboard-এ রাখা হয়েছে'),
            ),
          ],
        ),
      );
    },
  );
}
