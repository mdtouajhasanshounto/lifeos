import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/transport/remote_transport.dart';
import 'package:lifeos/core/sync/transport/retry_policy.dart';

void main() {
  group('RetryPolicy', () {
    test('exponential sequence is deterministic without jitter', () async {
      final delays = <Duration>[];
      final policy = RetryPolicy(
        maxRetries: 6,
        baseDelay: const Duration(seconds: 2),
        jitter: 0,
        sleep: (duration) async => delays.add(duration),
      );

      expect(policy.maxAttempts, 7);
      expect(policy.canRetry(5), isTrue);
      expect(policy.canRetry(6), isFalse);
      for (var index = 0; index < 6; index++) {
        await policy.wait(index);
      }
      expect(delays, <Duration>[
        Duration(seconds: 2),
        Duration(seconds: 4),
        Duration(seconds: 8),
        Duration(seconds: 16),
        Duration(seconds: 32),
        Duration(seconds: 64),
      ]);
    });

    test('delay is capped at five minutes before jitter', () {
      final policy = RetryPolicy(
        maxRetries: 6,
        baseDelay: const Duration(minutes: 1),
        maxDelay: const Duration(minutes: 5),
        jitter: 0,
      );
      final delays = <Duration>[
        for (var index = 0; index < 6; index++) policy.delayForRetry(index),
      ];
      expect(delays, <Duration>[
        Duration(minutes: 1),
        Duration(minutes: 2),
        Duration(minutes: 4),
        Duration(minutes: 5),
        Duration(minutes: 5),
        Duration(minutes: 5),
      ]);
    });

    test('jitter stays inside the configured fraction', () {
      final low = RetryPolicy(
        baseDelay: const Duration(seconds: 2),
        jitter: 0.2,
        jitterSample: () => 0,
      );
      final high = RetryPolicy(
        baseDelay: const Duration(seconds: 2),
        jitter: 0.2,
        jitterSample: () => 1,
      );
      expect(low.delayForRetry(0), const Duration(milliseconds: 1600));
      expect(high.delayForRetry(0), const Duration(seconds: 2));
    });

    test('only network, timeout and active rate-limit errors retry', () {
      const operation = RemoteOperation.readRef;
      expect(
        isRetryableTransportError(TransportNetworkException.socket(operation)),
        isTrue,
      );
      expect(
        isRetryableTransportError(
          TransportTimeoutException(operation, const Duration(seconds: 5)),
        ),
        isTrue,
      );
      expect(
        isRetryableTransportError(
          TransportRateLimitException.response(
            operation: operation,
            statusCode: 429,
          ),
        ),
        isTrue,
      );
      expect(
        isRetryableTransportError(
          TransportRateLimitException.budgetPaused(
            operation,
            remaining: 5,
            threshold: 100,
          ),
        ),
        isFalse,
      );
      expect(
        isRetryableTransportError(
          TransportRateLimitException.response(
            operation: operation,
            statusCode: 429,
            waitExceededCap: true,
          ),
        ),
        isFalse,
      );
      expect(
        isRetryableTransportError(TransportConflictException(operation, 422)),
        isFalse,
      );
      expect(
        isRetryableTransportError(
          TransportAuthException.unauthorized(operation),
        ),
        isFalse,
      );
    });
  });
}
