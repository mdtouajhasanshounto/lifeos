import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/privacy_policy.dart';
import 'package:lifeos/core/sync/sync_status.dart';

void main() {
  group('PrivacyPolicy box exclusions', () {
    test('hard-excludes local-only boxes', () {
      expect(
        PrivacyPolicy.excludedBoxes,
        containsAll(<String>[
          'clipboard',
          'content_data',
          'content_meta',
          'learned_fixes',
        ]),
      );
      // qr/nova ব্যবহারকারীর নিজের data — allowlist দিয়ে sync হয়।
      expect(PrivacyPolicy.excludedBoxes, isNot(contains('qr_history')));
      expect(PrivacyPolicy.excludedBoxes, isNot(contains('nova_history')));
    });

    test('notes_media metadata syncs, nothing is deferred', () {
      expect(PrivacyPolicy.deferReasonFor('notes_media'), isNull);
      expect(PrivacyPolicy.deferredBoxes, isEmpty);
      expect(PrivacyPolicy.deferReasonFor('notes'), isNull);
    });
  });

  group('forbidden key guard', () {
    test('detects forbidden keys at any depth', () {
      final payload = <String, Object?>{
        'data': <String, Object?>{
          'items': <Object?>[
            <String, Object?>{'ok': true},
            <String, Object?>{'lat': 23.8},
          ],
        },
      };
      expect(PrivacyPolicy.firstForbiddenPath(payload), r'$.data.items[1].lat');
    });

    test('detects vault, pin, token and clipboard keys', () {
      for (final key in <String>[
        '_vault',
        'pin',
        'password',
        'secret',
        'token',
        'apiKey',
        'last_clipboard_text',
        'imagePath',
      ]) {
        expect(
          PrivacyPolicy.firstForbiddenPath({
            'x': {key: 'value'},
          }),
          isNotNull,
          reason: '$key must be forbidden',
        );
      }
    });

    test('allows structural "key" and user-facing "location"', () {
      expect(PrivacyPolicy.isForbiddenKey('key'), isFalse);
      expect(PrivacyPolicy.isForbiddenKey('location'), isFalse);
      expect(PrivacyPolicy.firstForbiddenPath({'key': 'subject'}), isNull);
    });

    test('assertClean throws privacy_violation with path only', () {
      try {
        PrivacyPolicy.assertClean('notes', {
          'data': {'lat': 23.8103},
        });
        fail('expected a privacy violation');
      } on SyncException catch (error) {
        expect(error.code, SyncErrorCodes.privacyViolation);
        expect(error.details?['path'], r'$.data.lat');
        expect(error.message.contains('23.8103'), isFalse);
      }
    });
  });

  group('URL redaction', () {
    test('strips secret query parameters', () {
      expect(
        PrivacyPolicy.redactUrlSecrets(
          'https://example.test/page?token=abc&id=7&api_key=zz',
        ),
        'https://example.test/page?id=7',
      );
    });

    test('leaves clean URLs untouched', () {
      const url = 'https://example.test/page?id=7';
      expect(PrivacyPolicy.redactUrlSecrets(url), url);
      expect(PrivacyPolicy.hasSecretQuery(url), isFalse);
    });

    test('detects secret query parameters case-insensitively', () {
      expect(
        PrivacyPolicy.hasSecretQuery('https://x.test/?ACCESS_TOKEN=abc'),
        isTrue,
      );
    });

    test('only treats URL-shaped fields as URLs', () {
      expect(
        PrivacyPolicy.looksLikeUrl(
          'homepage_url',
          'https://example.test/?token=a',
        ),
        isTrue,
      );
      expect(
        PrivacyPolicy.looksLikeUrl('note', 'https://example.test/?token=a'),
        isFalse,
      );
    });
  });
}
