/// Golden preview: audit ধাপ ৫ — Restore wizard, Conflict center ও
/// Collection ব্যাকআপ sheet theme ধাঁচে (Glass/খাতা/Friday/রমজান)।
/// চালান: flutter test --update-goldens test/audit_step5_preview_test.dart
/// তারপর goldens/audit_step5_*.png → ~/workspace/your_files/audit-step5-*.png
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/conflict/conflict_resolver.dart';
import 'package:lifeos/core/sync/restore/restore_manager.dart';
import 'package:lifeos/core/sync/restore/restore_plan.dart';
import 'package:lifeos/core/sync/restore/safety_snapshot.dart';
import 'package:lifeos/core/sync/ui/conflict_center_screen.dart';
import 'package:lifeos/core/sync/ui/restore_wizard.dart';
import 'package:lifeos/features/collection_studio/screens/backup_sheet.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/theme/friday_theme.dart';
import 'package:lifeos/theme/ramadan_theme.dart';
import 'package:lifeos/theme/theme_pack.dart';

import 'features/collection_studio/collection_test_harness.dart';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    final file = File(path);
    if (!file.existsSync()) continue;
    final bytes = await file.readAsBytes();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

Widget _app(AppColors colors, Widget home) {
  final base = AppTheme.build(colors);
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: base.copyWith(
      textTheme: base.textTheme.apply(
        fontFamily: 'HindSiliguri',
        fontFamilyFallback: const ['Roboto'],
      ),
    ),
    home: home,
  );
}

class _TolerantComparator extends LocalFileComparator {
  _TolerantComparator(super.testFile);

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final result = await GoldenFileComparator.compareLists(
      imageBytes,
      await getGoldenBytes(golden),
    );
    if (!result.passed && result.diffPercent <= 0.02) return true;
    if (!result.passed) {
      throw FlutterError(await generateFailureOutput(result, golden, basedir));
    }
    return result.passed;
  }
}

class _FakeRestoreController implements RestoreWizardController {
  RestoreMode? lastMode;
  String? lastTyped;
  bool? lastAcknowledged;

  @override
  Future<RestorePlan> preview({
    required String restoreId,
    required RestoreMode mode,
    required Set<String> selection,
  }) async {
    lastMode = mode;
    return RestorePlan(
      restoreId: restoreId,
      mode: mode,
      selection: selection,
      manifest: const RestoreManifest(
        formatVersion: 1,
        minReaderVersion: 1,
        generation: 7,
        createdAt: '2026-12-19T10:00:00.000Z',
        modules: <String>{'notes', 'tasks', 'money'},
        dataBytes: 204800,
        mediaBytes: 5242880,
        mediaCount: 12,
      ),
      modules: <RestoreModulePlan>[
        RestoreModulePlan(
          module: 'notes',
          actions: const <String, RestoreAction>{
            'a': RestoreAction.insert,
            'b': RestoreAction.update,
            'c': RestoreAction.conflict,
            'local|d': RestoreAction.keepLocalOnly,
          },
          remoteCount: 3,
          localOnlyCount: 1,
          mediaBytes: 5242880,
          mediaFiles: 12,
        ),
      ],
      media: const <RestoreMediaRef>[],
      createdAt: '2026-12-20T10:00:00.000Z',
      expectedSnapshotBytes: 1048576,
    );
  }

  @override
  Future<RestoreResult> apply({
    required RestorePlan plan,
    required String typedConfirmation,
    required bool previewAcknowledged,
  }) async {
    lastTyped = typedConfirmation;
    lastAcknowledged = previewAcknowledged;
    return RestoreResult(
      restoreId: plan.restoreId,
      mode: plan.mode,
      planHash: plan.planHash,
      snapshot: const SafetySnapshotSummary(
        snapshotId: 'snap-1',
        entryCount: 4,
        sha256: 'abc',
      ),
      appliedModules: const <String>['notes'],
      rolledBackModules: const <String>[],
      missingMedia: const <RestoreMissingMedia>[],
      mediaApplied: 0,
      committed: true,
    );
  }
}

ConflictCenterItem _item({required String id, bool requiresDetach = false}) =>
    ConflictCenterItem(
      conflictId: id,
      box: 'notes',
      module: 'notes',
      canonicalId: 'rec-1',
      reason: 'same-field',
      state: requiresDetach ? 'merge_pending' : 'open',
      localHash: 'sha-local',
      remoteHash: 'sha-remote',
      baseHash: 'sha-base',
      localDeviceTag: 'A',
      remoteDeviceTag: 'B',
      createdAt: '2026-12-19T09:40:00.000Z',
      changedFields: const <String>['title', 'tags'],
      copyId: 'copy-1',
      requiresDetach: requiresDetach,
    );

class _FakeConflictPort implements ConflictActionPort {
  @override
  Future<void> submit(String conflictId, ConflictAction action) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  goldenFileComparator = _TolerantComparator(
    Uri.parse('test/audit_step5_preview_test.dart'),
  );
  final harness = CollectionTestHarness();

  setUpAll(() async {
    await harness.setUp();
    await _loadFont('Roboto', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/Roboto-Bold.ttf',
    ]);
    await _loadFont('MaterialIcons', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
    await _loadFont('monospace', [
      '/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf',
    ]);
    await _loadFont('HindSiliguri', [
      'assets/fonts/HindSiliguri-Regular.ttf',
      'assets/fonts/HindSiliguri-Bold.ttf',
    ]);
  });

  tearDownAll(harness.tearDown);

  void size(WidgetTester tester, [double height = 1000]) {
    tester.view.physicalSize = Size(430, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
  }

  testWidgets('preview: Restore wizard Glass pack (setup)', (tester) async {
    size(tester);
    await tester.pumpWidget(
      _app(
        AppColors.glass,
        RestoreWizard(
          controller: _FakeRestoreController(),
          restoreId: 'restore-1',
          onBack: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('ব্যাকআপ রিস্টোর'), findsOneWidget);
    expect(find.text('মেলানো (সাধারণ)'), findsOneWidget);
    expect(find.textContaining('কাজ (সঙ্গে আরও'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(RestoreWizard),
      matchesGoldenFile('goldens/audit_step5_restore_glass.png'),
    );
  });

  testWidgets('preview: Restore wizard খাতা pack (confirm gate)', (
    tester,
  ) async {
    size(tester);
    final controller = _FakeRestoreController();
    final notebook = const DesignSettings(pack: DesignPack.notebook)
        .effectiveColors(AppColors.glass);
    await tester.pumpWidget(
      _app(
        notebook,
        RestoreWizard(
          controller: controller,
          restoreId: 'restore-1',
          onBack: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('পুরোপুরি বদলানো'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('প্রিভিউ বানান'));
    await tester.tap(find.text('প্রিভিউ বানান'));
    await tester.pumpAndSettle();
    expect(find.text('প্রিভিউ সারসংক্ষেপ'), findsOneWidget);
    expect(find.text('দ্বন্দ্ব (আলাদা কপি থাকবে)'), findsOneWidget);
    await tester.tap(find.text('এগিয়ে যান'));
    await tester.pumpAndSettle();
    expect(find.text('বিপজ্জনক: পুরোপুরি বদলে ফেলা'), findsOneWidget);
    // Gate বন্ধ: RESTORE না লিখলে বদলে ফেলা যায় না।
    final replaceButton = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('বদলে ফেলুন'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(replaceButton.onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'RESTORE');
    await tester.tap(find.text('আমি প্রিভিউ ও স্ন্যাপশটের আকার দেখেছি।'));
    await tester.pumpAndSettle();
    final readyButton = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('বদলে ফেলুন'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(readyButton.onPressed, isNotNull);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(RestoreWizard),
      matchesGoldenFile('goldens/audit_step5_restore_notebook.png'),
    );
  });

  testWidgets('preview: Conflict center Friday theme', (tester) async {
    size(tester);
    await tester.pumpWidget(
      _app(
        FridayTheme.colors(AppColors.glass, FridayTheme.pairs.first),
        ConflictCenterScreen(
          items: <ConflictCenterItem>[
            _item(id: 'conflict-1'),
            _item(id: 'conflict-2', requiresDetach: true),
          ],
          port: _FakeConflictPort(),
          onBack: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('দ্বন্দ্ব কেন্দ্র'), findsOneWidget);
    expect(find.text('১টি আলাদা করা দরকার'), findsOneWidget);
    expect(find.text('আলাদা করুন'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(ConflictCenterScreen),
      matchesGoldenFile('goldens/audit_step5_conflict_friday.png'),
    );
  });

  for (final (name, colors) in <(String, AppColors)>[
    (
      'notebook',
      const DesignSettings(pack: DesignPack.notebook)
          .effectiveColors(AppColors.glass),
    ),
    ('ramadan', RamadanTheme.colors(AppColors.glass, RamadanTheme.pairs.first)),
  ]) {
    testWidgets('preview: Collection ব্যাকআপ sheet ($name)', (tester) async {
      size(tester, 1150);
      await tester.pumpWidget(
        _app(
          colors,
          Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  onPressed: () =>
                      showCollectionBackupSheet(context, store: harness.store),
                  child: const Text('খুলুন'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('খুলুন'));
      await tester.pumpAndSettle();
      expect(find.text('ব্যাকআপ ও রিস্টোর'), findsOneWidget);
      expect(find.text('এক্সপোর্ট'), findsOneWidget);
      expect(
        find.text('রিস্টোর (মার্জ — পুরোনো ডেটা মোছে না)'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/audit_step5_collection_$name.png'),
      );
    });
  }
}
