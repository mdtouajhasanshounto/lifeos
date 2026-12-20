/// মূল পর্দার ছোট্ট sync অবস্থা chip — শেষ sync কখন, বাকি/ব্যর্থ হলে
/// সতর্কতা রঙ। Setup করা না থাকলে কিছুই দেখায় না (বিরক্তি নয়)।
/// চাপ দিলে Backup & Sync পর্দা খোলে।
library;

import 'dart:async' show unawaited;

import 'package:flutter/material.dart';

import '../wiring/auto_sync_service.dart';
import 'sync_route.dart' show openBackupSync;

class SyncStatusChip extends StatelessWidget {
  const SyncStatusChip({super.key, this.service});

  /// টেস্টে fake service দেওয়া যায়; production-এ singleton।
  final AutoSyncService? service;

  @override
  Widget build(BuildContext context) {
    final svc = service ?? AutoSyncService.instance;
    return ValueListenableBuilder<AutoSyncStatus>(
      valueListenable: svc.status,
      builder: (context, status, _) {
        if (!status.configured) return const SizedBox.shrink();
        final (icon, color) = switch (status.phase) {
          AutoSyncPhase.syncing => (
            Icons.sync_rounded,
            const Color(0xFF38BDF8),
          ),
          AutoSyncPhase.offlinePending => (
            Icons.cloud_off_rounded,
            const Color(0xFFF59E0B),
          ),
          AutoSyncPhase.needsPassphrase => (
            Icons.lock_rounded,
            const Color(0xFFF59E0B),
          ),
          AutoSyncPhase.failed => (
            Icons.cloud_off_rounded,
            const Color(0xFFEF4444),
          ),
          _ => (Icons.cloud_done_rounded, const Color(0xFF34D399)),
        };
        return Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => unawaited(openBackupSync(context)),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.38),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: color.withValues(alpha: 0.55)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (status.phase == AutoSyncPhase.syncing)
                    SizedBox(
                      width: 13,
                      height: 13,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: color,
                      ),
                    )
                  else
                    Icon(icon, size: 14, color: color),
                  const SizedBox(width: 5),
                  Text(
                    status.labelBn,
                    style: TextStyle(
                      color: color,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
