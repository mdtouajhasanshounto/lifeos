/// INK & EMBER UI regression audit.
///
/// Covers layout at 720x1600 (1x and 2x density), overflow, scrolling,
/// keyboard/focus traversal, error and disabled states, real taps, navigation,
/// reduced-motion, custom icons, contrast and idle rebuild/frame guards.
/// No business logic, sync, storage or theme code is exercised here.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/security/kdf_profiles.dart';
import 'package:lifeos/core/sync/ui/ink_ember/ink_ember_components.dart';
import 'package:lifeos/core/sync/ui/ink_ember/ink_ember_page.dart';
import 'package:lifeos/core/sync/ui/ink_ember/ink_ember_paint.dart';
import 'package:lifeos/core/sync/ui/ink_ember/ink_ember_tokens.dart';
import 'package:lifeos/core/sync/ui/sync_setup_screen.dart';
import 'package:lifeos/core/sync/wiring/sync_setup_controller.dart';

Finder _field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

const InkEmberMotion _motion = InkEmberMotion.lowEnd();

InkEmberMotion get _testMotion =>
    const InkEmberMotion.lowEnd().copyWith(enableHaptics: false);

Widget _setup({
  Future<void> Function(SyncSetupInput)? onSubmit,
  VoidCallback? onPreview,
  VoidCallback? onBack,
}) => SyncSetupScreen(
  onSubmit: onSubmit ?? (_) async {},
  onPreview: onPreview ?? () {},
  onBack: onBack,
  config: _testMotion,
);

Widget _app({
  Future<void> Function(SyncSetupInput)? onSubmit,
  VoidCallback? onPreview,
  VoidCallback? onBack,
}) => MaterialApp(
  home: _setup(onSubmit: onSubmit, onPreview: onPreview, onBack: onBack),
);

Future<void> _view720(WidgetTester tester, {required double dpr}) async {
  tester.view.physicalSize = const Size(720, 1600);
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.reset);
  await tester.pump();
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// For actions that intentionally start an indeterminate loading animation,
/// `pumpAndSettle` would never settle until the future completes.
Future<void> _tapVisibleNoSettle(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pump();
}

Future<void> _fillValidSetup(WidgetTester tester) async {
  await tester.enterText(_field('Owner'), 'lifeos-user');
  await tester.enterText(_field('Repository'), 'lifeos-backup');
  await tester.enterText(_field('Branch'), 'main');
  await tester.enterText(_field('Passphrase'), 'correct horse battery staple');
  await tester.enterText(
    _field('Confirm passphrase'),
    'correct horse battery staple',
  );
  await tester.enterText(_field('Personal access token'), 'fixture_pat_value');
  await tester.pumpAndSettle();
}

double _linear(double value) => value <= 0.03928
    ? value / 12.92
    : math.pow((value + 0.055) / 1.055, 2.4).toDouble();

double _luminance(Color color) =>
    0.2126 * _linear(color.r) +
    0.7152 * _linear(color.g) +
    0.0722 * _linear(color.b);

double _contrast(Color a, Color b) {
  final x = _luminance(a);
  final y = _luminance(b);
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

class _Host extends StatelessWidget {
  const _Host();

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: Text('host')));
}

class _BuildProbe extends StatelessWidget {
  const _BuildProbe({required this.onBuild, required this.child});

  final VoidCallback onBuild;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    onBuild();
    return child;
  }
}

void main() {
  testWidgets('720x1600 layout has no overflow and scrolls to actions', (
    tester,
  ) async {
    for (final dpr in <double>[1, 2]) {
      await _view720(tester, dpr: dpr);
      await tester.pumpWidget(_app());
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(SingleChildScrollView), findsOneWidget);
      expect(find.text('Backup & Sync চালু করুন'), findsOneWidget);
      expect(find.byType(InkEmberCard), findsNWidgets(4)); // ধাপ ১–৪

      final actions = find.widgetWithText(InkEmberButton, 'Preview দেখুন');
      await _tapVisible(tester, actions);
      final rect = tester.getRect(actions);
      final logicalHeight =
          tester.view.physicalSize.height / tester.view.devicePixelRatio;
      expect(rect.bottom, lessThanOrEqualTo(logicalHeight));
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('field focus, tab traversal and typing work', (tester) async {
    await _view720(tester, dpr: 2);
    await tester.pumpWidget(_app());
    await _tapVisible(tester, _field('Owner'));

    final owner = tester.widget<TextField>(_field('Owner'));
    expect(FocusManager.instance.primaryFocus, owner.focusNode);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is InkEmberSketchOutline &&
            widget.focused &&
            widget.showFocus,
      ),
      findsOneWidget,
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    final repo = tester.widget<TextField>(_field('Repository'));
    expect(FocusManager.instance.primaryFocus, repo.focusNode);

    await tester.enterText(_field('Repository'), 'lifeos-backup');
    await tester.pump();
    expect(repo.controller!.text, 'lifeos-backup');
    expect(tester.takeException(), isNull);
  });

  testWidgets('error state, real taps and busy disabled state are visible', (
    tester,
  ) async {
    final gate = Completer<void>();
    await _view720(tester, dpr: 2);
    await tester.pumpWidget(_app(onSubmit: (_) => gate.future));

    final submit = find.widgetWithText(InkEmberButton, 'চালু করুন');
    await _tapVisible(tester, submit);
    expect(find.textContaining('GitHub username'), findsOneWidget);
    expect(
      find
          .byWidgetPredicate(
            (widget) => widget is InkEmberSketchOutline && widget.hasError,
          )
          .evaluate()
          .length,
      greaterThanOrEqualTo(6),
    );

    await _fillValidSetup(tester);
    await _tapVisible(tester, find.byType(InkEmberSwitchRow).first);
    expect(find.textContaining('public_repo আর read:user'), findsOneWidget);
    await _tapVisible(tester, find.byType(InkEmberCheckRow));

    await _tapVisibleNoSettle(tester, submit);

    expect(tester.widget<TextField>(_field('Owner')).enabled, isFalse);
    expect(tester.widget<InkEmberButton>(submit).loading, isTrue);
    expect(tester.widget<InkEmberButton>(submit).onPressed, isNull);
    expect(
      tester
          .widget<InkEmberSwitchRow>(find.byType(InkEmberSwitchRow).first)
          .onChanged,
      isNull,
    );
    expect(
      tester.widget<InkEmberCheckRow>(find.byType(InkEmberCheckRow)).onChanged,
      isNull,
    );
    expect(
      tester
          .widget<InkEmberDropdown<KdfProfile>>(
            find.byType(InkEmberDropdown<KdfProfile>),
          )
          .onChanged,
      isNull,
    );

    gate.complete();
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(_field('Owner')).enabled, isTrue);
    expect(tester.widget<InkEmberButton>(submit).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('back affordance is labelled and pops the setup route', (
    tester,
  ) async {
    await _view720(tester, dpr: 2);
    var popped = false;
    await tester.pumpWidget(const MaterialApp(home: _Host()));
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));

    navigator.push(
      InkEmberPage.route<void>(
        _setup(
          onBack: () {
            popped = true;
            navigator.pop();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byTooltip('Back'), findsOneWidget);
    await _tapVisible(tester, find.byTooltip('Back'));
    expect(popped, isTrue);
    expect(find.text('host'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('route transition respects reduced-motion MediaQuery', (
    tester,
  ) async {
    await _view720(tester, dpr: 2);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Navigator(
            initialRoute: 'host',
            onGenerateRoute: (settings) => PageRouteBuilder<void>(
              settings: settings,
              pageBuilder: (context, animation, secondaryAnimation) =>
                  const _Host(),
              transitionsBuilder: (
                context,
                animation,
                secondaryAnimation,
                child,
              ) => child,
            ),
          ),
        ),
      ),
    );
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));

    navigator.push(InkEmberPage.route<void>(const SizedBox.shrink()));
    await tester.pump();

    expect(find.byType(SlideTransition), findsNothing);
    expect(find.byType(FadeTransition), findsOneWidget);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('all sketch icons paint without image assets', (tester) async {
    await _view720(tester, dpr: 2);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Wrap(
            children: <Widget>[
              for (final value in InkEmberIconData.values)
                InkEmberIcon(icon: value, size: 18),
            ],
          ),
        ),
      ),
    );

    expect(
      find.byType(InkEmberIcon),
      findsNWidgets(InkEmberIconData.values.length),
    );
    expect(
      find.descendant(
        of: find.byType(InkEmberIcon),
        matching: find.byType(CustomPaint),
      ),
      findsNWidgets(InkEmberIconData.values.length),
    );
    expect(find.byType(Image), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('idle frames do not rebuild or schedule animations', (
    tester,
  ) async {
    await _view720(tester, dpr: 2);
    var builds = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: _BuildProbe(onBuild: () => builds++, child: _setup()),
      ),
    );
    await tester.pumpAndSettle();

    final before = builds;
    final cardWidget = tester.widget<InkEmberCard>(
      find.byType(InkEmberCard).first,
    );
    final cardId = identityHashCode(cardWidget);

    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(builds, before);
    expect(
      identityHashCode(
        tester.widget<InkEmberCard>(find.byType(InkEmberCard).first),
      ),
      cardId,
    );
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.takeException(), isNull);
  });

  test('text palette meets 4.5:1 contrast and low-end motion is zero', () {
    const pairs = <List<Color>>[
      <Color>[InkEmberColors.paper, InkEmberColors.background],
      <Color>[InkEmberColors.paper, InkEmberColors.surface],
      <Color>[InkEmberColors.muted, InkEmberColors.surface],
      <Color>[InkEmberColors.primary, InkEmberColors.surface],
      <Color>[InkEmberColors.fire, InkEmberColors.surface],
      <Color>[InkEmberColors.yellow, InkEmberColors.surface],
      <Color>[InkEmberColors.background, InkEmberColors.primary],
    ];
    for (final pair in pairs) {
      expect(_contrast(pair[0], pair[1]), greaterThanOrEqualTo(4.5));
    }

    expect(const InkEmberMotion().micro, isNot(Duration.zero));
    expect(_motion.micro, Duration.zero);
    expect(_motion.reveal, Duration.zero);
  });

  test('theme, navigation scope and asset usage remain guarded', () {
    final theme = File('lib/theme/app_theme.dart').readAsStringSync();
    final app = File('lib/app.dart').readAsStringSync();
    final more = File('lib/screens/more_screen.dart').readAsStringSync();
    final route = File('lib/core/sync/ui/sync_route.dart').readAsStringSync();
    final sketch = Directory('lib/core/sync/ui/ink_ember')
        .listSync(recursive: true)
        .whereType<File>()
        .map((file) => file.readAsStringSync())
        .join('\n');

    expect(theme.contains('InkEmber'), isFalse);
    expect(app.contains('InkEmber'), isFalse);
    // More পর্দা shared route ব্যবহার করে; INK & EMBER setup আর NEBULA
    // settings route সেখানেই থাকে।
    expect(more, contains('openBackupSync'));
    expect(route, contains('InkEmberPage.route<void>('));
    expect(route, contains('NebulaPage.route<void>('));
    expect(sketch.contains('Image.asset'), isFalse);
    expect(sketch.contains('AssetImage'), isFalse);
    expect(sketch.contains('NetworkImage'), isFalse);
    expect(sketch.contains('BackdropFilter'), isFalse);
  });
}
