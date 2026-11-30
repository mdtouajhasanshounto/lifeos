/// Phase 8 — rate-limit header parsing, budget guard and non-sensitive state.
///
/// No host-I/O import is used, so the library stays web-compilable. clocks and
/// sleeps are injected; an HTTP date parser handles the `Retry-After` date form
/// without reading host time.
library;

import 'remote_transport.dart';

typedef RateLimitDelay = Future<void> Function(Duration duration);

class RateLimiter {
  RateLimiter({
    DateTime Function()? clock,
    RateLimitDelay? sleep,
    this.lowPriorityRemainingThreshold = 100,
    this.maxWait = const Duration(minutes: 5),
  }) : _clock = clock ?? DateTime.now,
       _sleep = sleep ?? _defaultSleep;

  final DateTime Function() _clock;
  final RateLimitDelay _sleep;

  /// Below this remaining count, `media` work is paused (Doc 06 §7.2).
  final int lowPriorityRemainingThreshold;
  final Duration maxWait;

  int? _remaining;
  DateTime? _resetAt;
  Duration? _retryAfter;
  DateTime? _blockedUntil;

  int? get remaining => _remaining;
  DateTime? get resetAt => _resetAt;
  Duration? get retryAfter => _retryAfter;
  DateTime? get blockedUntil => _blockedUntil;

  /// Updates observed state from any response. Safe to call for 2xx/304 too:
  /// successful responses carry fresh `X-RateLimit-*` headers.
  void observe(Map<String, String> headers, {required int statusCode}) {
    final now = _clock();
    final rawRemaining = _header(headers, 'x-ratelimit-remaining');
    final parsedRemaining = int.tryParse(rawRemaining?.trim() ?? '');
    if (parsedRemaining != null) _remaining = parsedRemaining;

    final parsedReset = _parseReset(_header(headers, 'x-ratelimit-reset'));
    if (parsedReset != null) _resetAt = parsedReset;

    final parsedRetryAfter = parseRetryAfter(
      _header(headers, 'retry-after'),
      now,
    );
    _retryAfter = parsedRetryAfter;
    if (parsedRetryAfter != null) {
      _blockedUntil = now.add(parsedRetryAfter);
    } else if (indicatesRateLimit(headers, statusCode)) {
      if (_resetAt != null && !_resetAt!.isBefore(now)) {
        _blockedUntil = _resetAt;
      } else if (statusCode == 403 || statusCode == 429) {
        _blockedUntil = now.add(const Duration(seconds: 1));
      }
    }
  }

  /// Waits only when GitHub requires it, then applies the low-priority budget
  /// guard. [TransportRateLimitException.budgetPaused] means the caller should
  /// defer media work, not fail the whole sync.
  Future<void> guard(
    RemoteOperation operation,
    RemoteRequestPriority priority,
  ) async {
    final now = _clock();
    final wait = requiredWait(now);
    if (wait != null) {
      if (wait > maxWait) {
        throw rateLimitException(
          operation,
          statusCode: 429,
          waitExceededCap: true,
        );
      }
      if (wait > Duration.zero) {
        await _sleep(wait);
        final after = _clock();
        final stillBlocked =
            (_blockedUntil != null && after.isBefore(_blockedUntil!)) ||
            (_remaining == 0 && _resetAt != null && after.isBefore(_resetAt!));
        if (stillBlocked) {
          // Injected clocks that do not advance cannot prove the wait ended.
          throw rateLimitException(
            operation,
            statusCode: 429,
            waitExceededCap: true,
          );
        }
      }
    }

    if (priority == RemoteRequestPriority.media &&
        _remaining != null &&
        _remaining! < lowPriorityRemainingThreshold) {
      throw TransportRateLimitException.budgetPaused(
        operation,
        remaining: _remaining!,
        threshold: lowPriorityRemainingThreshold,
      );
    }
  }

  Future<void> pause(Duration duration) => _sleep(duration);

  /// Time to wait from headers, before generic exponential backoff is used.
  Duration? requiredWait(DateTime now) {
    Duration? wait;
    final blocked = _blockedUntil;
    if (blocked != null && now.isBefore(blocked)) {
      wait = blocked.difference(now);
    }
    final reset = _resetAt;
    if (reset != null &&
        (_remaining == 0 || blocked == reset) &&
        now.isBefore(reset)) {
      final resetWait = reset.difference(now) + const Duration(seconds: 1);
      if (wait == null || resetWait > wait) wait = resetWait;
    }
    return wait;
  }

  TransportRateLimitException rateLimitException(
    RemoteOperation operation, {
    required int statusCode,
    bool waitExceededCap = false,
  }) {
    final now = _clock();
    final wait = requiredWait(now);
    DateTime? waitUntil;
    if (wait != null && wait > Duration.zero) waitUntil = now.add(wait);
    return TransportRateLimitException.response(
      operation: operation,
      statusCode: statusCode,
      retryAfter: _retryAfter,
      waitUntil: waitUntil,
      remaining: _remaining,
      resetAt: _resetAt,
      waitExceededCap: waitExceededCap || (wait != null && wait > maxWait),
    );
  }

  bool indicatesRateLimit(Map<String, String> headers, int statusCode) {
    final remaining = _header(headers, 'x-ratelimit-remaining');
    return statusCode == 429 ||
        (statusCode == 403 &&
            (remaining == '0' ||
                _header(headers, 'retry-after') != null ||
                _header(headers, 'x-ratelimit-secondary-limit') != null));
  }

  Map<String, Object?> snapshot() => <String, Object?>{
    'remaining': _remaining,
    'resetAt': _resetAt?.toUtc().toIso8601String(),
    'retryAfterSeconds': _retryAfter?.inSeconds,
    'blockedUntil': _blockedUntil?.toUtc().toIso8601String(),
    'lowPriorityThreshold': lowPriorityRemainingThreshold,
    'maxWaitMs': maxWait.inMilliseconds,
  };

  static DateTime? _parseReset(String? value) {
    if (value == null) return null;
    final seconds = int.tryParse(value.trim());
    if (seconds == null) return null;
    try {
      return DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
    } on ArgumentError {
      return null;
    }
  }

  static Duration? parseRetryAfter(String? value, DateTime now) {
    if (value == null) return null;
    final raw = value.trim();
    if (raw.isEmpty) return null;
    final seconds = num.tryParse(raw);
    if (seconds != null && seconds >= 0) {
      return Duration(milliseconds: (seconds * 1000).round());
    }
    final date = parseHttpDate(raw);
    if (date == null) return null;
    final delta = date.difference(now);
    return delta.isNegative ? Duration.zero : delta;
  }

  /// Minimal IMF-fixdate parser (`Sun, 06 Nov 1994 08:49:37 GMT`).
  static DateTime? parseHttpDate(String value) {
    const months = <String, int>{
      'jan': 1,
      'feb': 2,
      'mar': 3,
      'apr': 4,
      'may': 5,
      'jun': 6,
      'jul': 7,
      'aug': 8,
      'sep': 9,
      'oct': 10,
      'nov': 11,
      'dec': 12,
    };
    final match = RegExp(
      r'^(?:[A-Za-z]{3}, )?([0-9]{2}) ([A-Za-z]{3}) ([0-9]{4}) '
      r'([0-9]{2}):([0-9]{2}):([0-9]{2}) GMT$',
    ).firstMatch(value.trim());
    if (match == null) return null;
    final month = months[match.group(2)!.toLowerCase()];
    if (month == null) return null;
    final day = int.parse(match.group(1)!);
    final year = int.parse(match.group(3)!);
    final hour = int.parse(match.group(4)!);
    final minute = int.parse(match.group(5)!);
    final second = int.parse(match.group(6)!);
    try {
      final parsed = DateTime.utc(year, month, day, hour, minute, second);
      if (parsed.day != day ||
          parsed.month != month ||
          parsed.year != year ||
          parsed.hour != hour ||
          parsed.minute != minute ||
          parsed.second != second) {
        return null;
      }
      return parsed;
    } on ArgumentError {
      return null;
    }
  }

  static String? _header(Map<String, String> headers, String name) {
    final lower = name.toLowerCase();
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == lower) return entry.value;
    }
    return null;
  }

  static Future<void> _defaultSleep(Duration duration) =>
      Future<void>.delayed(duration);
}
