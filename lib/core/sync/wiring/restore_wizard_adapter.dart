/// বিদ্যমান RestoreWizard-এর production adapter.
///
/// Preview আসে remote manifest থেকে (module অনুযায়ী record সংখ্যা);
/// apply চালায় download engine (merge) + media restore। Selective/replace
/// mode download engine সমর্থন করে না বলে বাংলায় কারণ দিয়ে আটকায় —
/// ভুল করে পুরো data মুছে ফেলার ঝুঁকি নেওয়া হয় না।
library;

import '../integrity/integrity_validator.dart' show IntegrityValidator;
import '../restore/restore_manager.dart'
    show RestoreMissingMedia, RestoreResult;
import '../restore/restore_plan.dart';
import '../restore/safety_snapshot.dart' show SafetySnapshotSummary;
import '../sync_status.dart' show SyncErrorCodes, SyncException;
import '../transport/remote_transport.dart' show RemoteRequestPriority;
import '../ui/restore_wizard.dart' show RestoreWizardController;
import 'production_sync.dart' show ProductionSyncBundle;

class ProductionRestoreWizardController implements RestoreWizardController {
  ProductionRestoreWizardController(this._bundle);

  final ProductionSyncBundle _bundle;

  @override
  Future<RestorePlan> preview({
    required String restoreId,
    required RestoreMode mode,
    required Set<String> selection,
  }) async {
    if (mode != RestoreMode.merge) {
      throw const SyncException(
        SyncErrorCodes.invalidState,
        'শুধু Merge restore চালু আছে — Selective/Replace এখনো নয়। '
        'Merge-এ এই ফোনের data থাকে, backup-এর data মিশে যায়।',
      );
    }
    final remote = await _bundle.transport.readManifest(
      priority: RemoteRequestPriority.metadata,
    );
    final bytes = remote.bytes;
    if (remote.notModified || bytes == null) {
      throw const SyncException(
        SyncErrorCodes.transportNotFound,
        'এই repository-তে এখনো কোনো backup নেই। আগে অন্য ফোন থেকে '
        'প্রথম backup শেষ করুন।',
      );
    }
    final manifest = const IntegrityValidator().parse(bytes);
    final modules = <RestoreModulePlan>[
      for (final module in manifest.modules.values)
        RestoreModulePlan(
          module: module.name,
          // Preview সংখ্যা: manifest-এর recordCount। আসল insert/update
          // ভাগ download-এর সময় hash মিলিয়ে ঠিক হয়।
          actions: <String, RestoreAction>{
            for (var i = 0; i < module.recordCount; i++)
              'preview-$i': RestoreAction.insert,
          },
          remoteCount: module.recordCount,
          localOnlyCount: 0,
          mediaBytes: 0,
          mediaFiles: 0,
        ),
    ]..sort((a, b) => a.module.compareTo(b.module));
    final dataBytes = manifest.modules.values.fold<int>(
      0,
      (sum, module) =>
          sum +
          module.indexBytes +
          module.shards.fold<int>(0, (s, shard) => s + shard.bytes),
    );
    return RestorePlan(
      restoreId: restoreId,
      mode: mode,
      selection: selection,
      manifest: RestoreManifest(
        formatVersion: 1,
        minReaderVersion: 1,
        generation: manifest.generation,
        createdAt: manifest.createdAt,
        modules: manifest.modules.keys.toSet(),
        dataBytes: dataBytes,
        mediaBytes: 0,
        mediaCount: 0,
      ),
      modules: modules,
      media: const <RestoreMediaRef>[],
      createdAt: DateTime.now().toUtc().toIso8601String(),
      expectedSnapshotBytes: dataBytes,
    );
  }

  @override
  Future<RestoreResult> apply({
    required RestorePlan plan,
    required String typedConfirmation,
    required bool previewAcknowledged,
  }) async {
    if (!previewAcknowledged) {
      throw const SyncException(
        SyncErrorCodes.confirmationRequired,
        'আগে preview দেখে সম্মতি দিন।',
      );
    }
    final media = await _bundle.mediaService();
    final report = await _bundle
        .downloadEngine(mediaPathForItem: media.pathForItem)
        .run();
    if (!report.ok) {
      throw SyncException(
        report.errorCode ?? SyncErrorCodes.partialWrite,
        'Restore শেষ হয়নি — ইন্টারনেট মিলিয়ে আবার চেষ্টা করুন। '
        'আংশিক data নিরাপদে মিশে গেছে, আবার চালালে বাকিটা আসবে।',
      );
    }
    final mediaReport = await media.restoreReferenced();
    return RestoreResult(
      restoreId: plan.restoreId,
      mode: plan.mode,
      planHash: plan.planHash,
      snapshot: const SafetySnapshotSummary(
        snapshotId: 'download-journal',
        entryCount: 0,
        sha256: '',
      ),
      appliedModules: plan.expandedModules.toList()..sort(),
      rolledBackModules: const <String>[],
      missingMedia: const <RestoreMissingMedia>[],
      mediaApplied: mediaReport.downloaded,
      committed: true,
    );
  }
}
