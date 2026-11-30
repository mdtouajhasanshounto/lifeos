import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/scheduling/connectivity_monitor.dart';

import '_scheduling_fakes.dart';

void main() {
  test('monitor samples injected connectivity with no plugin access', () async {
    final provider = FakeConnectivityProvider(offlineSnapshot());
    final monitor = ConnectivityMonitor(
      provider: provider,
      clock: () => DateTime.utc(2026, 11, 30),
    );

    expect(monitor.isOnline, isFalse);
    final online = onlineSnapshot(metered: true);
    provider.emit(online);
    final sample = await monitor.refresh();

    expect(sample.isOnline, isTrue);
    expect(sample.isMetered, isTrue);
    expect(monitor.isOnline, isTrue);
    expect(sample.toSafeMap()['kind'], 'cellular');
    provider.close();
  });
}
