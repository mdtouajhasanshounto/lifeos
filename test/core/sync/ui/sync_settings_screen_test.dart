import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/ui/nebula/nebula_tokens.dart';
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
      final config = const NebulaPerfConfig.lowEnd().copyWith(
        enableHaptics: false,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SyncSettingsScreen(controller: controller, config: config),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Backup & Sync'), findsOneWidget);
      expect(find.text('Ready when you are'), findsOneWidget);
      expect(find.text('Connect'), findsOneWidget);
      expect(find.text('Start backup'), findsOneWidget);

      await tester.ensureVisible(find.text('Start backup'));
      await tester.tap(find.text('Start backup'));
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

      expect(find.text('Streaming encrypted shards'), findsNWidgets(2));
      expect(find.text('notes'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('50%'), findsOneWidget);

      await tester.ensureVisible(find.text('Cancel'));
      await tester.tap(find.text('Cancel'));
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

      expect(find.text('Backup verified'), findsOneWidget);
      expect(find.text('SYNCED'), findsNWidgets(2));
      expect(find.text('Cancel'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('error code is shown without a raw exception', (tester) async {
    final controller = FakeSyncUiController();
    addTearDown(controller.dispose);
    final config = const NebulaPerfConfig.lowEnd().copyWith(
      enableHaptics: false,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: SyncSettingsScreen(controller: controller, config: config),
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

    expect(find.text('Backup needs attention'), findsOneWidget);
    expect(find.text('transport_timeout'), findsOneWidget);
    expect(find.textContaining('Exception'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
