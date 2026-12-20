/// Golden preview: খাতা setup ধাপ + sync অবস্থা chip।
/// চালান: flutter test --update-goldens test/core/sync/backup_sync_preview_test.dart
/// তারপর goldens/backup_sync_preview.png → ~/workspace/your_files/
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/scheduling/connectivity_monitor.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/core/sync/ui/sync_setup_screen.dart';
import 'package:lifeos/core/sync/ui/sync_status_chip.dart';
import 'package:lifeos/core/sync/wiring/auto_sync_service.dart';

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

void main() {
  setUpAll(() async {
    await _loadFont('Roboto', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/Roboto-Bold.ttf',
    ]);
    await _loadFont('NotoSansBengali', [
      '/usr/share/fonts/truetype/noto/NotoSansBengali-Regular.ttf',
      '/usr/share/fonts/truetype/noto/NotoSansBengali-Bold.ttf',
    ]);
    await _loadFont('MaterialIcons', [
      '/home/hatch/workspace/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
  });

  testWidgets('preview: setup ধাপ + sync chip', (tester) async {
    tester.view.physicalSize = const Size(440, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final service = AutoSyncService(
      connectivity: FakeConnectivityProvider(
        ConnectivitySnapshot(
          kind: ConnectivityKind.wifi,
          isOnline: true,
          isMetered: false,
          sampledAt: DateTime.now(),
        ),
      ),
      bundleResolver: () async => null,
    );
    service.status.value = AutoSyncStatus(
      phase: AutoSyncPhase.idle,
      lastSyncAt: DateTime(2026, 1, 2, 9, 30), // golden স্থির রাখতে
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(AppColors.glass).copyWith(
          textTheme: AppTheme.build(AppColors.glass).textTheme.apply(
            fontFamily: 'NotoSansBengali',
            fontFamilyFallback: const ['Roboto'],
          ),
        ),
        home: Scaffold(
          body: Stack(
            children: <Widget>[
              SyncSetupScreen(
                onSubmit: (_) async {},
                onRestore: (_, _) async {},
                onPreview: () {},
              ),
              Positioned(
                top: 0,
                right: 12,
                child: SafeArea(child: SyncStatusChip(service: service)),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(Scaffold).first,
      matchesGoldenFile('goldens/backup_sync_preview.png'),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
