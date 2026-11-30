// Fixture-only doubles for Phase 9 wiring tests. No real keystore, no network.

import 'package:http/http.dart' as http;
import 'package:lifeos/core/sync/auth/token_store.dart';

const String fixturePassphrase = 'correct horse battery staple';
const String fixtureDeviceTag = 'dev00001';
const String fixtureBackupId = 'bkp_12345678-a1b2-c3d4-e5f6';

class MemorySecureStorageBackend implements SecureStorageBackend {
  final Map<String, String> values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

/// Any unexpected request fails the test loudly; fixtures never touch GitHub.
class NoNetworkClient extends http.BaseClient {
  int calls = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    calls++;
    throw StateError('network access is forbidden in wiring tests');
  }

  @override
  void close() {}
}
