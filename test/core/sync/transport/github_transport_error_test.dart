import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart' as http_testing;
import 'package:lifeos/core/sync/sync_status.dart';
import 'package:lifeos/core/sync/transport/rate_limiter.dart';
import 'package:lifeos/core/sync/transport/remote_transport.dart';
import 'package:lifeos/core/sync/transport/retry_policy.dart';

import '_transport_helpers.dart';

Future<SyncException> _captureCode(Future<void> Function() action) async {
  try {
    await action();
  } on SyncException catch (error) {
    return error;
  }
  fail('expected a typed SyncException');
}

void main() {
  group('GitHubTransport error taxonomy and retries (mock only)', () {
    test('HTTP statuses map to stable typed codes', () async {
      final cases = <({int status, String code})>[
        (status: 401, code: SyncErrorCodes.transportAuth),
        (status: 403, code: SyncErrorCodes.transportAuth),
        (status: 404, code: SyncErrorCodes.transportNotFound),
        (status: 409, code: SyncErrorCodes.transportConflict),
        (status: 413, code: SyncErrorCodes.transportPayloadTooLarge),
        (status: 422, code: SyncErrorCodes.transportPayloadTooLarge),
        (status: 429, code: SyncErrorCodes.transportRateLimited),
        (status: 500, code: SyncErrorCodes.transportNetwork),
        (status: 418, code: SyncErrorCodes.transportProtocol),
      ];

      for (final entry in cases) {
        final transport = buildTransport(
          client: http_testing.MockClient(
            (_) async => http.Response('{}', entry.status),
          ),
        );
        addTearDown(transport.dispose);
        final error = await _captureCode(() => transport.readRef());
        expect(error.code, entry.code, reason: 'status ${entry.status}');
        expect(error.toString(), isNot(contains(testToken)));
        expect(error.details.toString(), isNot(contains(testToken)));
      }
    });

    test('403 with rate headers maps to rate limit, not auth', () async {
      final now = DateTime.utc(2026, 11, 30, 12);
      final clock = FakeClock(now);
      final reset = now.add(const Duration(seconds: 2));
      final transport = buildTransport(
        clock: clock,
        client: http_testing.MockClient(
          (_) async => http.Response(
            '{}',
            403,
            headers: <String, String>{
              'x-ratelimit-remaining': '0',
              'x-ratelimit-reset': '${reset.millisecondsSinceEpoch ~/ 1000}',
            },
          ),
        ),
      );
      addTearDown(transport.dispose);

      final error = await _captureCode(() => transport.readRef());
      expect(error.code, SyncErrorCodes.transportRateLimited);
      expect(error, isA<TransportRateLimitException>());
      expect((error as TransportRateLimitException).waitUntil, isNotNull);
      expect(error.details.toString(), isNot(contains(testToken)));
    });

    test('5xx retries with injected exponential backoff', () async {
      final clock = FakeClock(DateTime.utc(2026, 11, 30, 12));
      final delays = <Duration>[];
      var attempts = 0;
      final transport = buildTransport(
        clock: clock,
        retryPolicy: RetryPolicy(
          maxRetries: 2,
          jitter: 0,
          sleep: (duration) async {
            delays.add(duration);
            await clock.sleep(duration);
          },
        ),
        client: http_testing.MockClient((request) async {
          attempts++;
          if (attempts < 3) {
            return http.Response('service down', 503);
          }
          return http.Response(jsonEncode(refBody(shaOf('1'))), 200);
        }),
      );
      addTearDown(transport.dispose);

      final ref = await transport.readRef();

      expect(ref.sha, shaOf('1'));
      expect(attempts, 3);
      expect(delays, <Duration>[Duration(seconds: 2), Duration(seconds: 4)]);
      expect(transport.requestBudget()['retries'], 2);
    });

    test('429 respects Retry-After before retrying', () async {
      final clock = FakeClock(DateTime.utc(2026, 11, 30, 12));
      final delays = <Duration>[];
      var attempts = 0;
      final transport = buildTransport(
        clock: clock,
        rateLimiter: RateLimiter(clock: () => clock.now, sleep: clock.sleep),
        retryPolicy: RetryPolicy(
          maxRetries: 1,
          jitter: 0,
          sleep: (duration) async {
            delays.add(duration);
            await clock.sleep(duration);
          },
        ),
        client: http_testing.MockClient((request) async {
          attempts++;
          if (attempts == 1) {
            return http.Response(
              'slow down',
              429,
              headers: <String, String>{'retry-after': '1'},
            );
          }
          return http.Response(jsonEncode(refBody(shaOf('1'))), 200);
        }),
      );
      addTearDown(transport.dispose);

      await transport.readRef();

      expect(attempts, 2);
      expect(delays, <Duration>[Duration(seconds: 1)]);
    });

    test(
      'timeout and malformed JSON are typed without response bodies',
      () async {
        final timeoutTransport = buildTransport(
          client: http_testing.MockClient((_) async {
            throw TimeoutException('timed out', const Duration(seconds: 5));
          }),
        );
        addTearDown(timeoutTransport.dispose);
        final timeoutError = await _captureCode(
          () => timeoutTransport.readRef(),
        );
        expect(timeoutError.code, SyncErrorCodes.transportTimeout);
        expect(timeoutError.toString(), isNot(contains('timed out')));
        expect(timeoutError.details.toString(), isNot(contains('timed out')));

        final malformedTransport = buildTransport(
          client: http_testing.MockClient(
            (_) async => http.Response('secret_response_body', 200),
          ),
        );
        addTearDown(malformedTransport.dispose);
        final malformedError = await _captureCode(
          () => malformedTransport.readRef(),
        );
        expect(malformedError.code, SyncErrorCodes.transportMalformedResponse);
        expect(
          malformedError.toString(),
          isNot(contains('secret_response_body')),
        );
        expect(
          malformedError.details.toString(),
          isNot(contains('secret_response_body')),
        );
      },
    );
  });
}
