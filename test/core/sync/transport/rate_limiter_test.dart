import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/transport/rate_limiter.dart';
import 'package:lifeos/core/sync/transport/remote_transport.dart';

import '_transport_helpers.dart';

void main() {
  final now = DateTime.utc(2026, 11, 30, 12, 0, 0);

  group('RateLimiter', () {
    test('parses delta-seconds and IMF-fixdate Retry-After', () {
      expect(RateLimiter.parseRetryAfter('3', now), const Duration(seconds: 3));
      expect(
        RateLimiter.parseRetryAfter('Sun, 30 Nov 2026 12:00:05 GMT', now),
        const Duration(seconds: 5),
      );
      expect(RateLimiter.parseRetryAfter('bad', now), isNull);
      expect(
        RateLimiter.parseHttpDate('Sun, 30 Nov 2026 12:00:05 UTC'),
        isNull,
      );
    });

    test('Retry-After seconds are awaited before the request', () async {
      final clock = FakeClock(now);
      final limiter = RateLimiter(clock: () => clock.now, sleep: clock.sleep);
      limiter.observe(<String, String>{'retry-after': '3'}, statusCode: 429);

      await limiter.guard(
        RemoteOperation.readRef,
        RemoteRequestPriority.metadata,
      );

      expect(clock.now, now.add(const Duration(seconds: 3)));
      expect(limiter.snapshot()['retryAfterSeconds'], 3);
    });

    test('X-RateLimit-Reset waits until reset with a safety margin', () async {
      final clock = FakeClock(now);
      final limiter = RateLimiter(clock: () => clock.now, sleep: clock.sleep);
      final reset = now.add(const Duration(seconds: 2));
      limiter.observe(<String, String>{
        'x-ratelimit-remaining': '0',
        'x-ratelimit-reset': '${reset.millisecondsSinceEpoch ~/ 1000}',
      }, statusCode: 403);

      await limiter.guard(
        RemoteOperation.readRef,
        RemoteRequestPriority.metadata,
      );

      expect(clock.now, now.add(const Duration(seconds: 3)));
      expect(limiter.remaining, 0);
    });

    test('low remaining budget pauses media but not metadata', () async {
      final limiter = RateLimiter(clock: () => now, sleep: (_) async {});
      limiter.observe(<String, String>{
        'x-ratelimit-remaining': '10',
      }, statusCode: 200);

      await expectLater(
        limiter.guard(RemoteOperation.readBlob, RemoteRequestPriority.media),
        throwsA(
          isA<TransportRateLimitException>().having(
            (error) => error.budgetPaused,
            'budgetPaused',
            isTrue,
          ),
        ),
      );
      await limiter.guard(
        RemoteOperation.readManifest,
        RemoteRequestPriority.metadata,
      );
    });

    test('a wait longer than the cap fails closed', () async {
      final clock = FakeClock(now);
      final limiter = RateLimiter(
        clock: () => clock.now,
        sleep: clock.sleep,
        maxWait: const Duration(minutes: 5),
      );
      limiter.observe(<String, String>{'retry-after': '600'}, statusCode: 429);

      await expectLater(
        limiter.guard(RemoteOperation.readRef, RemoteRequestPriority.metadata),
        throwsA(
          isA<TransportRateLimitException>().having(
            (error) => error.waitExceededCap,
            'waitExceededCap',
            isTrue,
          ),
        ),
      );
      expect(clock.now, now);
    });
  });
}
