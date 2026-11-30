import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'auth sources contain no log sinks, secrets, network or ambient config',
    () {
      final dir = Directory('lib/core/sync/auth');
      expect(dir.existsSync(), isTrue);
      final files = dir
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('.dart'))
          .toList();
      expect(files, isNotEmpty);

      const forbidden = <String>[
        'print(',
        'debugPrint(',
        'developer.log',
        'String.fromEnvironment',
        'ghp_',
        'github_pat_',
        "client_id'",
        'HttpClient(',
        "package:http/http.dart",
        "package:hive/hive.dart",
        'shared_preferences',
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
