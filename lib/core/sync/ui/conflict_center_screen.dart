/// দ্বন্দ্ব কেন্দ্র — Backup setup/settings-এর theme ধাঁচে
/// (Glass/খাতা/Friday/রমজান সব pack, slim কার্ড, বাংলা লেখা)।
///
/// এই পর্দা শুধু typed, secret-free [ConflictCenterItem] সারি দেখায়।
/// Hive, transport, crypto বা repository code import করে না; intent শুধু
/// injected [ConflictActionPort] দিয়ে জানায়।
library;

import 'package:flutter/material.dart';
import 'package:lifeos/theme/app_theme.dart';

import '../conflict/conflict_resolver.dart';
import 'sync_theme_ui.dart';

class ConflictCenterScreen extends StatelessWidget {
  const ConflictCenterScreen({
    super.key,
    required this.items,
    required this.port,
    this.onBack,
  });

  final List<ConflictCenterItem> items;
  final ConflictActionPort port;
  final VoidCallback? onBack;

  static const Map<ConflictAction, String> actionLabels =
      <ConflictAction, String>{
        ConflictAction.keepLocal: 'এই ফোনেরটা রাখুন',
        ConflictAction.keepRemote: 'ব্যাকআপেরটা রাখুন',
        ConflictAction.keepBoth: 'দুটোই রাখুন',
        ConflictAction.editAndSave: 'সম্পাদনা করে সংরক্ষণ',
        ConflictAction.detach: 'আলাদা করুন',
      };

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final pending = items.where((item) => item.requiresDetach).length;

    return SyncPage(
      title: 'দ্বন্দ্ব কেন্দ্র',
      subtitle: pending > 0
          ? '${_bn(pending)}টি আলাদা করা দরকার'
          : 'রেকর্ডের ভেতরের লেখা এখানে দেখানো হয় না',
      onBack: onBack,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SyncCard(
            icon: Icons.shield_outlined,
            child: Text(
              'এখানে রেকর্ডের কোনো লেখা দেখানো হয় না। স্পষ্ট action '
              'দিয়েই মেলান; প্রতিটি action journal-এ থাকে এবং '
              '১৪ দিন পর্যন্ত ফিরিয়ে নেওয়া যায়।',
              style: syncBodyStyle(context),
            ),
          ),
          const SizedBox(height: 12),
          if (items.isEmpty)
            SyncCard(
              icon: Icons.check_circle_outline_rounded,
              accent: c.income,
              child: Text(
                'কোনো খোলা দ্বন্দ্ব নেই।',
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            )
          else
            for (final item in items) ...<Widget>[
              _ConflictRow(item: item, port: port),
              const SizedBox(height: 12),
            ],
        ],
      ),
    );
  }
}

class _ConflictRow extends StatelessWidget {
  const _ConflictRow({required this.item, required this.port});

  final ConflictCenterItem item;
  final ConflictActionPort port;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final accent = item.requiresDetach ? c.expense : c.mediumPriority;
    return SyncCard(
      accent: accent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                item.requiresDetach
                    ? Icons.link_off_outlined
                    : Icons.merge_type_outlined,
                color: accent,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  item.safeHeadline,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _metaLine(context, 'অবস্থা', item.state),
          _metaLine(context, 'কারণ', item.reason),
          _metaLine(
            context,
            'ডিভাইস',
            '${item.localDeviceTag} ↔ ${item.remoteDeviceTag}',
          ),
          _metaLine(context, 'ভিত্তি', item.baseHash ?? 'নেই'),
          _metaLine(context, 'কপি', item.copyId ?? 'নেই'),
          if (item.changedFields.isNotEmpty)
            _metaLine(context, 'বদলানো ক্ষেত্র', item.changedFields.join(', ')),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final action in _actionsFor(item))
                _ActionChip(
                  label: ConflictCenterScreen.actionLabels[action]!,
                  icon: _actionIcon(action),
                  danger: action == ConflictAction.detach,
                  onPressed: () => port.submit(item.conflictId, action),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _metaLine(BuildContext context, String label, String value) {
    final c = AppTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 96,
            child: Text(
              label,
              style: TextStyle(color: c.textSecondary, fontSize: 11.5),
            ),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: c.textPrimary,
                fontFamily: 'monospace',
                fontSize: 11.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<ConflictAction> _actionsFor(ConflictCenterItem item) {
    if (item.requiresDetach) {
      return const <ConflictAction>[ConflictAction.detach];
    }
    return const <ConflictAction>[
      ConflictAction.keepLocal,
      ConflictAction.keepRemote,
      ConflictAction.keepBoth,
      ConflictAction.editAndSave,
    ];
  }

  IconData _actionIcon(ConflictAction action) => switch (action) {
    ConflictAction.keepLocal => Icons.smartphone_outlined,
    ConflictAction.keepRemote => Icons.cloud_download_outlined,
    ConflictAction.keepBoth => Icons.copy_all_outlined,
    ConflictAction.editAndSave => Icons.edit_outlined,
    ConflictAction.detach => Icons.link_off_outlined,
  };
}

class _ActionChip extends StatelessWidget {
  const _ActionChip({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.danger = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final c = AppTheme.of(context);
    final color = danger ? c.expense : c.primary;
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 16),
      label: Text(label, style: const TextStyle(fontSize: 12.5)),
      style: OutlinedButton.styleFrom(
        foregroundColor: danger ? c.expense : c.textPrimary,
        side: BorderSide(color: color.withValues(alpha: 0.55)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        visualDensity: VisualDensity.compact,
      ),
    );
  }
}

/// সংখ্যা বাংলা অঙ্কে।
String _bn(int value) {
  const digits = <String>['০', '১', '২', '৩', '৪', '৫', '৬', '৭', '৮', '৯'];
  return '$value'.split('').map((ch) => digits[int.parse(ch)]).join();
}
