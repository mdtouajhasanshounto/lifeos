import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('transport sources contain no secret sinks or ambient secrets', () {
    final dir = Directory('lib/core/sync/transport');
    expect(dir.existsSync(), isTrue);
    final files = dir
        .listSync()
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'))
        .toList();
    expect(files.length, 5);

    const forbidden = <String>[
      'print(',
      'debugPrint(',
      'developer.log',
      'gh'
          'p_',
      'github'
          '_pat_',
      'String.fromEnvironment',
      'dart:io',
    ];
    for (final file in files) {
      final source = file.readAsStringSync();
      for (final token in forbidden) {
        expect(
          source.contains(token),
          isFalse,
          reason: '${file.path} must not contain "$token"',
        );
      }
    }
  });

  test(
    'transport tests are fixture-only and never construct a real client',
    () {
      final dir = Directory('test/core/sync/transport');
      final files = dir
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('.dart'))
          .toList();
      expect(files, isNotEmpty);

      // Split literals so this test does not flag its own source.
      const forbidden = <String>[
        'IO'
            'Client(',
        'https://api.'
            'github.com',
        'Http'
            'Client(',
        'gh'
            'p_',
        'github'
            '_pat_',
      ];
      for (final file in files) {
        final source = file.readAsStringSync();
        for (final token in forbidden) {
          expect(
            source.contains(token),
            isFalse,
            reason: '${file.path} must not contain "$token"',
          );
        }
      }
    },
  );
}
