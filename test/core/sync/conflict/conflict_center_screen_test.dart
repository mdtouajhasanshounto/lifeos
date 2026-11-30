import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/conflict/conflict_resolver.dart';
import 'package:lifeos/core/sync/ui/conflict_center_screen.dart';
import 'package:lifeos/core/sync/ui/nebula/nebula_tokens.dart';

class FakeConflictPort implements ConflictActionPort {
  final List<({String id, ConflictAction action})> calls =
      <({String id, ConflictAction action})>[];

  @override
  Future<void> submit(String conflictId, ConflictAction action) async {
    calls.add((id: conflictId, action: action));
  }
}

ConflictCenterItem item({
  String id = 'conflict-1',
  String reason = 'same-field',
  String state = 'open',
  bool requiresDetach = false,
  String? copyId,
}) => ConflictCenterItem(
  conflictId: id,
  box: 'notes',
  module: 'notes',
  canonicalId: 'rec-1',
  reason: reason,
  state: state,
  localHash: 'sha-local',
  remoteHash: 'sha-remote',
  baseHash: 'sha-base',
  localDeviceTag: 'A',
  remoteDeviceTag: 'B',
  createdAt: '2026-11-30T09:40:00.000Z',
  changedFields: const <String>['title', 'tags'],
  copyId: copyId,
  requiresDetach: requiresDetach,
);

void main() {
  testWidgets('renders typed conflict data and routes actions to the port', (
    tester,
  ) async {
    final port = FakeConflictPort();
    final config = const NebulaPerfConfig.lowEnd().copyWith(
      enableHaptics: false,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ConflictCenterScreen(
          items: <ConflictCenterItem>[item(copyId: 'copy-1')],
          port: port,
          config: config,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Conflict Center'), findsOneWidget);
    expect(find.textContaining('notes · same-field'), findsOneWidget);
    expect(find.text('state: open'), findsOneWidget);
    expect(find.text('fields: title, tags'), findsOneWidget);
    expect(find.text('Keep local'), findsOneWidget);
    expect(find.text('Keep remote'), findsOneWidget);
    expect(find.text('Keep both'), findsOneWidget);
    expect(find.text('Edit & save'), findsOneWidget);

    await tester.ensureVisible(find.text('Keep both'));
    await tester.tap(find.text('Keep both'));
    await tester.pumpAndSettle();
    expect(port.calls, hasLength(1));
    expect(port.calls.single.id, 'conflict-1');
    expect(port.calls.single.action, ConflictAction.keepBoth);
    expect(tester.takeException(), isNull);
  });

  testWidgets('detach-only conflicts expose no resolution shortcuts', (
    tester,
  ) async {
    final port = FakeConflictPort();
    final config = const NebulaPerfConfig.lowEnd().copyWith(
      enableHaptics: false,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ConflictCenterScreen(
          items: <ConflictCenterItem>[
            item(
              id: 'conflict-2',
              state: 'merge_pending',
              requiresDetach: true,
            ),
          ],
          port: port,
          config: config,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Detach'), findsOneWidget);
    expect(find.text('Keep local'), findsNothing);
    expect(find.textContaining('1 detach required'), findsOneWidget);

    await tester.tap(find.text('Detach'));
    await tester.pumpAndSettle();
    expect(port.calls.single.action, ConflictAction.detach);
  });

  testWidgets('empty state is safe and secret-free', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ConflictCenterScreen(
          items: const <ConflictCenterItem>[],
          port: FakeConflictPort(),
          config: const NebulaPerfConfig.lowEnd(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No open conflicts.'), findsOneWidget);
    expect(find.textContaining('Exception'), findsNothing);
  });
}
