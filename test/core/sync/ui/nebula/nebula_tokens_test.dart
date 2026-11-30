import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/ui/nebula/nebula_tokens.dart';

void main() {
  group('NEBULA tokens', () {
    test('palette matches the supplied ai_studio_code.txt seed', () {
      expect(NebulaColors.midnight, const Color(0xFF050712));
      expect(NebulaColors.deepSpace, const Color(0xFF0B1024));
      expect(NebulaColors.glassDark, const Color(0xFF10162F));
      expect(NebulaColors.electricBlue, const Color(0xFF2F6BFF));
      expect(NebulaColors.violet, const Color(0xFF7C3AED));
      expect(NebulaColors.neonMagenta, const Color(0xFFEC4899));
      expect(NebulaColors.cyan, const Color(0xFF00E5FF));
      expect(NebulaColors.textPrimary, const Color(0xFFF8FAFC));
    });

    test('alpha helper clamps safely across Flutter versions', () {
      expect(NebulaColors.alpha(NebulaColors.cyan, 2.0).a, 1.0);
      expect(NebulaColors.alpha(NebulaColors.cyan, -1).a, 0.0);
      expect(NebulaColors.alpha(NebulaColors.cyan, 0.5).a, closeTo(0.5, 0.01));
    });

    test('gradient stops are preserved', () {
      expect(NebulaColors.ctaGradient.colors, <Color>[
        const Color(0xFF9333EA),
        const Color(0xFF3B82F6),
        const Color(0xFF00D4FF),
      ]);
      expect(
        NebulaColors.primaryGlowGradient.colors,
        contains(NebulaColors.neonMagenta),
      );
      expect(
        NebulaColors.cardBorderGradient.colors,
        contains(const Color(0x8800E5FF)),
      );
    });
  });

  group('NebulaPerfConfig', () {
    test('default profile enables effects with 28 particles', () {
      const config = NebulaPerfConfig();
      expect(config.enableBlur, isTrue);
      expect(config.blurSigma, 14.0);
      expect(config.particleCount, 28);
      expect(config.enableAmbientAnimation, isTrue);
      expect(config.enableParticles, isTrue);
      expect(config.effectiveBlurSigma, 14.0);
    });

    test('low-end profile disables blur, particles and ambient motion', () {
      const config = NebulaPerfConfig.lowEnd();
      expect(config.enableBlur, isFalse);
      expect(config.blurSigma, 0.0);
      expect(config.particleCount, 0);
      expect(config.enableAmbientAnimation, isFalse);
      expect(config.enableParticles, isFalse);
      expect(config.effectiveBlurSigma, 0.0);
      expect(config.enableHaptics, isTrue);
    });

    test('copyWith keeps unspecified fields', () {
      const config = NebulaPerfConfig();
      final reduced = config.copyWith(
        enableAmbientAnimation: false,
        particleCount: 4,
      );
      expect(reduced.enableBlur, isTrue);
      expect(reduced.blurSigma, 14.0);
      expect(reduced.particleCount, 4);
      expect(reduced.enableAmbientAnimation, isFalse);
      expect(reduced.enableParticles, isFalse);
    });

    testWidgets('disableAnimations overrides an injected profile', (
      tester,
    ) async {
      final effective = await _resolveWithReducedMotion(
        tester,
        const NebulaPerfConfig(),
      );
      expect(effective.enableBlur, isFalse);
      expect(effective.particleCount, 0);
      expect(effective.enableAmbientAnimation, isFalse);
    });
  });
}

Future<NebulaPerfConfig> _resolveWithReducedMotion(
  WidgetTester tester,
  NebulaPerfConfig override,
) async {
  late NebulaPerfConfig resolved;
  await tester.pumpWidget(
    MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: Builder(
        builder: (context) {
          resolved = NebulaPerfConfig.fromContext(context, override: override);
          return const SizedBox.shrink();
        },
      ),
    ),
  );
  return resolved;
}
