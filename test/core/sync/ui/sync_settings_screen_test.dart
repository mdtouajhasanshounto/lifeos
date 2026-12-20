import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/theme/app_theme.dart';
import 'package:lifeos/core/sync/ui/sync_settings_screen.dart';
import 'package:lifeos/core/sync/ui/sync_ui_contract.dart';

class FakeSyncUiController implements SyncUiController {
  final StreamController<SyncUiState> _states = StreamController.broadcast();

  @override
  Stream<SyncUiState> get states => _states.stream;

  @override
  SyncUiState current = const SyncUiState();

  int connectCalls = 0;
  int startCalls = 0;
  int cancelCalls = 0;

  void emit(SyncUiState state) {
    current = state;
    _states.add(state);
  }

  @override
  Future<void> connect() async => connectCalls++;

  @override
  Future<void> startBackup() async => startCalls++;

  @override
  Future<void> cancel() async => cancelCalls++;

  @override
  void dispose() => _states.close();
}

void main() {
  testWidgets(
    'sync screen renders state only and routes actions to the controller',
    (tester) async {
      final controller = FakeSyncUiController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(AppColors.glass),
          home: SyncSettingsScreen(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Backup & Sync'), findsOneWidget);
      expect(find.text('প্রস্তুত'), findsWidgets);
      expect(find.text('সংযোগ করুন'), findsOneWidget);
      expect(find.text('Backup শুরু করুন'), findsOneWidget);

      await tester.ensureVisible(find.text('Backup শুরু করুন'));
      await tester.tap(find.text('Backup শুরু করুন'));
      await tester.pumpAndSettle();
      expect(controller.startCalls, 1);

      controller.emit(
        const SyncUiState(
          phase: SyncUiPhase.uploading,
          progress: 0.5,
          moduleLabel: 'notes',
          generation: 7,
          safeMessage: 'Streaming encrypted shards',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Streaming encrypted shards'), findsOneWidget);
      expect(find.text('notes'), findsOneWidget);
      expect(find.text('বাতিল করুন'), findsOneWidget);
      expect(find.text('50%'), findsOneWidget);

      await tester.ensureVisible(find.text('বাতিল করুন'));
      await tester.tap(find.text('বাতিল করুন'));
      await tester.pumpAndSettle();
      expect(controller.cancelCalls, 1);

      controller.emit(
        SyncUiState(
          phase: SyncUiPhase.synced,
          progress: 1,
          generation: 7,
          lastSyncAt: DateTime.utc(2026, 11, 30, 12, 34),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Backup যাচাই হয়েছে ✓'), findsOneWidget);
      expect(find.text('সম্পূর্ণ ✓'), findsOneWidget);
      expect(find.text('বাতিল করুন'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('error code is shown without a raw exception', (tester) async {
    final controller = FakeSyncUiController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(AppColors.glass),
        home: SyncSettingsScreen(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    controller.emit(
      const SyncUiState(
        phase: SyncUiPhase.error,
        safeMessage: 'Backup could not start.',
        errorCode: 'transport_timeout',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Backup-এ মনোযোগ দরকার'), findsOneWidget);
    expect(find.text('transport_timeout'), findsNothing);
    expect(find.textContaining('দেরি হচ্ছে'), findsOneWidget);
    expect(find.textContaining('Exception'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
