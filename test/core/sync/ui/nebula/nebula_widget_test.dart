import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/ui/nebula/nebula_button.dart';
import 'package:lifeos/core/sync/ui/nebula/nebula_glass_card.dart';
import 'package:lifeos/core/sync/ui/nebula/nebula_orb.dart';
import 'package:lifeos/core/sync/ui/nebula/nebula_page.dart';
import 'package:lifeos/core/sync/ui/nebula/nebula_progress.dart';
import 'package:lifeos/core/sync/ui/nebula/nebula_tokens.dart';

void main() {
  testWidgets('NEBULA components render together with effects disabled', (
    tester,
  ) async {
    final config = const NebulaPerfConfig.lowEnd().copyWith(
      enableHaptics: false,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: NebulaPage(
          title: 'NEBULA test',
          subtitle: 'Liquid Cyber Glass',
          config: config,
          body: Column(
            children: <Widget>[
              NebulaOrb(progress: 0.4, config: config),
              NebulaLiquidProgress(progress: 0.4, config: config),
              NebulaGlassCard(config: config, child: const Text('card')),
              NebulaMagneticButton(
                label: 'Connect',
                config: config,
                onPressed: () {},
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('NEBULA test'), findsOneWidget);
    expect(find.text('Liquid Cyber Glass'), findsOneWidget);
    expect(find.text('card'), findsOneWidget);
    expect(find.text('Connect'), findsOneWidget);
    expect(find.text('40%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('magnetic button is disabled while loading', (tester) async {
    final config = const NebulaPerfConfig.lowEnd().copyWith(
      enableHaptics: false,
    );
    var taps = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: NebulaMagneticButton(
          label: 'Start backup',
          config: config,
          loading: true,
          onPressed: () => taps++,
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Start backup'));
    await tester.pump();
    expect(taps, 0);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
