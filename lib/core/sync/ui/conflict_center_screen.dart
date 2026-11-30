/// Phase 11 — NEBULA Conflict Center shell (no app route wiring).
///
/// This screen renders typed, secret-free [ConflictCenterItem] rows only. It
/// never imports Hive, transport, crypto or repository code and can only signal
/// intent through an injected [ConflictActionPort].
library;

import 'package:flutter/material.dart';

import '../conflict/conflict_resolver.dart';
import 'nebula/nebula_glass_card.dart';
import 'nebula/nebula_page.dart';
import 'nebula/nebula_tokens.dart';

class ConflictCenterScreen extends StatelessWidget {
  const ConflictCenterScreen({
    super.key,
    required this.items,
    required this.port,
    this.config,
    this.onBack,
  });

  final List<ConflictCenterItem> items;
  final ConflictActionPort port;
  final NebulaPerfConfig? config;
  final VoidCallback? onBack;

  static const Map<ConflictAction, String> actionLabels =
      <ConflictAction, String>{
        ConflictAction.keepLocal: 'Keep local',
        ConflictAction.keepRemote: 'Keep remote',
        ConflictAction.keepBoth: 'Keep both',
        ConflictAction.editAndSave: 'Edit & save',
        ConflictAction.detach: 'Detach',
      };

  @override
  Widget build(BuildContext context) {
    final effective = NebulaPerfConfig.fromContext(context, override: config);
    final pending = items.where((item) => item.requiresDetach).length;

    return NebulaPage(
      title: 'Conflict Center',
      subtitle: 'NEBULA · Typed evidence only · $pending detach required',
      onBack: onBack,
      config: effective,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          NebulaGlassCard(
            config: effective,
            accent: NebulaColors.violet,
            child: Text(
              'No record content is shown here. Resolve by explicit action; '
              'every action is journaled and reversible for 14 days.',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: NebulaColors.textSecondary),
            ),
          ),
          const SizedBox(height: NebulaSpacing.lg),
          if (items.isEmpty)
            NebulaGlassCard(
              config: effective,
              accent: NebulaColors.emerald,
              child: Text(
                'No open conflicts.',
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: NebulaColors.textPrimary),
              ),
            )
          else
            for (final item in items) ...<Widget>[
              _ConflictRow(item: item, port: port, config: effective),
              const SizedBox(height: NebulaSpacing.md),
            ],
        ],
      ),
    );
  }
}

class _ConflictRow extends StatelessWidget {
  const _ConflictRow({
    required this.item,
    required this.port,
    required this.config,
  });

  final ConflictCenterItem item;
  final ConflictActionPort port;
  final NebulaPerfConfig config;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return NebulaGlassCard(
      config: config,
      accent: item.requiresDetach ? NebulaColors.danger : NebulaColors.amber,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                item.requiresDetach
                    ? Icons.link_off_outlined
                    : Icons.merge_type_outlined,
                color: item.requiresDetach
                    ? NebulaColors.danger
                    : NebulaColors.cyan,
                size: 18,
              ),
              const SizedBox(width: NebulaSpacing.xs),
              Expanded(
                child: Text(
                  item.safeHeadline,
                  style: textTheme.titleSmall?.copyWith(
                    color: NebulaColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: NebulaSpacing.xs),
          _metaLine('state', item.state),
          _metaLine('reason', item.reason),
          _metaLine(
            'devices',
            '${item.localDeviceTag} ↔ ${item.remoteDeviceTag}',
          ),
          _metaLine('base', item.baseHash ?? 'missing'),
          _metaLine('copy', item.copyId ?? 'none'),
          if (item.changedFields.isNotEmpty)
            _metaLine('fields', item.changedFields.join(', ')),
          const SizedBox(height: NebulaSpacing.sm),
          Wrap(
            spacing: NebulaSpacing.xs,
            runSpacing: NebulaSpacing.xs,
            children: <Widget>[
              for (final action in _actionsFor(item))
                _ActionChip(
                  label: ConflictCenterScreen.actionLabels[action]!,
                  onPressed: () => port.submit(item.conflictId, action),
                  config: config,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _metaLine(String label, String value) => Padding(
    padding: const EdgeInsets.only(top: 2),
    child: Text(
      '$label: $value',
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        color: NebulaColors.textSecondary,
        fontFamily: 'monospace',
        fontSize: 11,
      ),
    ),
  );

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
}

class _ActionChip extends StatelessWidget {
  const _ActionChip({
    required this.label,
    required this.onPressed,
    required this.config,
  });

  final String label;
  final VoidCallback onPressed;
  final NebulaPerfConfig config;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          side: const BorderSide(color: NebulaColors.electricBlue),
          foregroundColor: NebulaColors.textPrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(NebulaSpacing.pillRadius),
          ),
        ),
        child: Text(label),
      ),
    );
  }
}
