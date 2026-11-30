/// Phase 8 — deterministic, injectable retry policy.
///
/// The policy deliberately has no clock: callers supply the wait duration from
/// [delayForRetry] or from a parsed rate-limit header, then invoke [pause].
/// Tests inject [sleep] and a fixed jitter sample, so no test depends on real
/// time or randomness.
library;

export 'remote_transport.dart' show isRetryableTransportError;

typedef AsyncDelay = Future<void> Function(Duration duration);
typedef JitterSample = double Function();

class RetryPolicy {
  RetryPolicy({
    this.maxRetries = 6,
    this.baseDelay = const Duration(seconds: 2),
    this.maxDelay = const Duration(minutes: 5),
    this.jitter = 0.2,
    this.jitterSample,
    AsyncDelay? sleep,
  }) : _sleep = sleep ?? _defaultSleep {
    if (maxRetries < 0) {
      throw ArgumentError.value(
        maxRetries,
        'maxRetries',
        'must not be negative',
      );
    }
    if (baseDelay.isNegative || maxDelay.isNegative) {
      throw ArgumentError.value(baseDelay, 'baseDelay', 'must not be negative');
    }
  }

  /// Retries after the first attempt. `6` means at most 7 network attempts.
  final int maxRetries;
  final Duration baseDelay;
  final Duration maxDelay;

  /// Fractional multiplier range: `1 - jitter` to `1 + 0`.
  final double jitter;

  final JitterSample? jitterSample;
  final AsyncDelay _sleep;

  int get maxAttempts => maxRetries + 1;

  bool canRetry(int retriesUsed) => retriesUsed < maxRetries;

  /// Exponential delay for [retryIndex] (`0` is the first retry), capped by
  /// [maxDelay] before jitter is applied.
  Duration delayForRetry(int retryIndex) {
    if (retryIndex < 0) {
      throw ArgumentError.value(
        retryIndex,
        'retryIndex',
        'must not be negative',
      );
    }
    final capped = _cappedMillis(retryIndex);
    if (capped == 0) return Duration.zero;

    final fraction = jitterSample?.call() ?? 0.5;
    final sample = fraction.isNaN
        ? 0.5
        : (fraction < 0
              ? 0.0
              : fraction > 1
              ? 1.0
              : fraction);
    final jitterFraction = jitter.isNaN
        ? 0.0
        : (jitter < 0
              ? 0.0
              : jitter > 1
              ? 1.0
              : jitter);
    final factor = 1.0 - jitterFraction + jitterFraction * sample;
    return Duration(milliseconds: (capped * factor).round());
  }

  /// Convenience for callers that did not get an explicit rate-limit delay.
  Future<void> wait(int retryIndex) => pause(delayForRetry(retryIndex));

  Future<void> pause(Duration duration) => _sleep(duration);

  int _cappedMillis(int retryIndex) {
    final cap = maxDelay.inMilliseconds;
    var value = baseDelay.inMilliseconds;
    if (value <= 0) return 0;
    if (value >= cap) return cap;
    for (var i = 0; i < retryIndex; i++) {
      final next = value * 2;
      if (next > cap || next < value) return cap;
      value = next;
    }
    return value > cap ? cap : value;
  }

  static Future<void> _defaultSleep(Duration duration) =>
      Future<void>.delayed(duration);
}
