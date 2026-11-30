import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/security/key_derivation.dart';
import 'package:lifeos/core/sync/security/kdf_profiles.dart';
import 'package:lifeos/core/sync/sync_status.dart';

Future<void> expectSyncCode(
  Future<Object> Function() action,
  String code,
) async {
  try {
    await action();
    fail('expected SyncException($code)');
  } on SyncException catch (error) {
    expect(error.code, code);
  }
}

void main() {
  group('PassphrasePolicy', () {
    test('accepts 12 UTF-8 bytes with matching confirmation', () {
      expect(
        () => PassphrasePolicy.validate(
          '123456789012',
          confirmation: '123456789012',
        ),
        returnsNormally,
      );
    });

    test('rejects short passphrase before any KDF', () {
      expect(
        () => PassphrasePolicy.validate('short', confirmation: 'short'),
        throwsA(
          isA<SyncException>().having(
            (error) => error.code,
            'code',
            SyncErrorCodes.passphraseTooShort,
          ),
        ),
      );
    });

    test('counts UTF-8 bytes, not Dart string length', () {
      // 3 code points but 12 UTF-8 bytes; 2 code points must be rejected.
      const threeEmoji = '\u{1F600}\u{1F601}\u{1F602}';
      expect(utf8.encode(threeEmoji).length, 12);
      expect(
        () => PassphrasePolicy.validate(threeEmoji, confirmation: threeEmoji),
        returnsNormally,
      );
      const twoEmoji = '\u{1F600}\u{1F601}';
      expect(
        () => PassphrasePolicy.validate(twoEmoji, confirmation: twoEmoji),
        throwsA(
          isA<SyncException>().having(
            (error) => error.code,
            'code',
            SyncErrorCodes.passphraseTooShort,
          ),
        ),
      );
    });

    test('requires confirmation to match', () {
      expect(
        () => PassphrasePolicy.validate('123456789012', confirmation: 'other'),
        throwsA(
          isA<SyncException>().having(
            (error) => error.code,
            'code',
            SyncErrorCodes.passphraseMismatch,
          ),
        ),
      );
    });
  });

  group('KdfParams', () {
    KdfParams params({int m = 65536, int t = 3, int p = 4}) => KdfParams(
      m: m,
      t: t,
      p: p,
      salt: Uint8List.fromList(List<int>.generate(32, (i) => i)),
    );

    test('round-trips through the manifest map', () {
      final original = params();
      final decoded = KdfParams.fromMap(original.toMap());
      expect(decoded, original);
      expect(decoded.m, 65536);
      expect(decoded.t, 3);
      expect(decoded.p, 4);
      expect(decoded.salt.length, 32);
    });

    test('toString exposes only public parameters', () {
      final text = params().toString();
      expect(text, contains('m: 65536'));
      expect(text, isNot(contains(base64.encode(params().salt))));
    });

    test('rejects out-of-range parameters and salt', () {
      expect(() => params(p: 0), throwsA(isA<SyncException>()));
      expect(() => params(m: 8), throwsA(isA<SyncException>()));
      expect(
        () => KdfParams(m: 65536, t: 3, p: 4, salt: Uint8List(15)),
        throwsA(
          isA<SyncException>().having(
            (error) => error.code,
            'code',
            SyncErrorCodes.kdfProfileMismatch,
          ),
        ),
      );
    });

    test('rejects incomplete or non-base64 manifests', () {
      final complete = params().toMap();
      final missing = Map<String, Object?>.from(complete)..remove('p');
      expectSyncCode(
        () async => KdfParams.fromMap(missing),
        SyncErrorCodes.kdfProfileMismatch,
      );
      final badSalt = Map<String, Object?>.from(complete)..['saltB64'] = '!!!';
      expectSyncCode(
        () async => KdfParams.fromMap(badSalt),
        SyncErrorCodes.kdfProfileMismatch,
      );
    });
  });

  group('pinned KDF profiles', () {
    test('profile ids and parameters match the locked decisions', () {
      expect(KdfProfile.defaultProfile.id, 'argon2id-64m-t3-p4');
      expect(KdfProfile.defaultProfile.m, 65536);
      expect(KdfProfile.defaultProfile.t, 3);
      expect(KdfProfile.defaultProfile.p, 4);
      expect(KdfProfile.lowRam.id, 'argon2id-32m-t3-p2');
      expect(KdfProfile.lowRam.m, 32768);
      expect(KdfProfile.lowRam.t, 3);
      expect(KdfProfile.lowRam.p, 2);
      expect(KdfProfile.highMemory.id, 'argon2id-128m-t4-p4');
      expect(KdfProfile.highMemory.m, 131072);
      expect(KdfProfile.highMemory.t, 4);
      expect(KdfProfile.highMemory.p, 4);
    });

    KdfParams pinnedParams() => KdfParams(
      m: KdfProfile.defaultProfile.m,
      t: KdfProfile.defaultProfile.t,
      p: KdfProfile.defaultProfile.p,
      salt: Uint8List.fromList(List<int>.generate(32, (i) => i)),
    );

    test('accepts an exact pinned match', () {
      final profile = resolveKdfProfile(
        profileId: KdfProfile.defaultProfile.id,
        params: pinnedParams(),
        pinned: true,
      );
      expect(profile, KdfProfile.defaultProfile);
    });

    test('rejects parameter drift under a pinned id', () {
      final drifted = KdfParams(
        m: KdfProfile.lowRam.m,
        t: 3,
        p: 2,
        salt: pinnedParams().salt,
      );
      expectSyncCode(
        () async => resolveKdfProfile(
          profileId: KdfProfile.defaultProfile.id,
          params: drifted,
          pinned: true,
        ),
        SyncErrorCodes.kdfProfileMismatch,
      );
    });

    test('rejects unknown or missing pinned profile ids', () {
      expectSyncCode(
        () async => resolveKdfProfile(
          profileId: 'argon2id-8m-t1-p1',
          params: pinnedParams(),
          pinned: true,
        ),
        SyncErrorCodes.kdfProfileMismatch,
      );
      expectSyncCode(
        () async => resolveKdfProfile(
          profileId: null,
          params: pinnedParams(),
          pinned: true,
        ),
        SyncErrorCodes.kdfProfileMismatch,
      );
    });

    test('legacy path uses the exact old parameters without downgrade', () {
      final legacy = KdfParams(
        m: 16384,
        t: 5,
        p: 1,
        salt: Uint8List.fromList(List<int>.generate(16, (i) => i + 1)),
      );
      final profile = resolveKdfProfile(
        profileId: null,
        params: legacy,
        pinned: null,
      );
      expect(profile.legacy, isTrue);
      expect(profile.m, 16384);
      expect(profile.t, 5);
      expect(profile.p, 1);
    });

    test('rejects malformed legacy pinning combinations', () {
      expectSyncCode(
        () async => resolveKdfProfile(
          profileId: null,
          params: pinnedParams(),
          pinned: false,
        ),
        SyncErrorCodes.kdfProfileMismatch,
      );
      expectSyncCode(
        () async => resolveKdfProfile(
          profileId: KdfProfile.defaultProfile.id,
          params: pinnedParams(),
          pinned: null,
        ),
        SyncErrorCodes.kdfProfileMismatch,
      );
    });
  });

  group('key checks', () {
    test('are deterministic, 8 bytes and domain-separated', () async {
      const backend = CryptographyBackend();
      final key = Uint8List.fromList(List<int>.generate(32, (i) => i));
      final keyCheck = await keyCheckBytes(
        backend: backend,
        key: key,
        label: 'lifeos-keycheck',
      );
      final wrapCheck = await keyCheckBytes(
        backend: backend,
        key: key,
        label: 'lifeos-wrapcheck',
      );
      expect(keyCheck.length, 8);
      expect(wrapCheck.length, 8);
      expect(keyCheck, isNot(wrapCheck));
      expect(
        await keyCheckBytes(
          backend: backend,
          key: key,
          label: 'lifeos-keycheck',
        ),
        keyCheck,
      );
    });
  });
}
