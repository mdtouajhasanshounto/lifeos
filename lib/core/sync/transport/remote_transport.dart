/// Phase 8 — provider-agnostic remote transport contract.
///
/// The sync engine depends on [RemoteTransport], never on a GitHub URL, token,
/// owner, repository or branch. Git-level concepts (ref/blob/tree/commit) are
/// intentional: they are portable across Git hosts and let one publish call
/// create a single atomic commit. Bytes handed to this layer are already
/// encrypted/simplified by earlier phases; the transport never encrypts and
/// never inspects record content.
library;

import 'dart:typed_data';

import '../sync_status.dart';

/// Non-sensitive operation label used in logs and typed errors.
enum RemoteOperation {
  readRef('read_ref'),
  readManifest('read_manifest'),
  readCommit('read_commit'),
  readTree('read_tree'),
  readBlob('read_blob'),
  createBlob('create_blob'),
  createTree('create_tree'),
  createCommit('create_commit'),
  updateRef('update_ref'),
  bootstrapRepo('bootstrap_repo'),
  probeRepo('probe_repo');

  const RemoteOperation(this.wire);

  final String wire;
}

/// Queue priority. `media` work is paused when the remaining request budget is
/// low; `metadata` work continues (Doc 06 §7.2).
enum RemoteRequestPriority {
  metadata('metadata'),
  media('media');

  const RemoteRequestPriority(this.wire);

  final String wire;
}

Map<String, Object?> _opDetails(
  RemoteOperation operation,
  int? statusCode, [
  Map<String, Object?> extra = const <String, Object?>{},
]) => <String, Object?>{
  'operation': operation.wire,
  'status': ?statusCode,
  ...extra,
};

String _shortSha(String sha) =>
    sha.length <= 12 ? sha : '${sha.substring(0, 8)}…';

/// Base transport error. Details never contain response bodies, tokens, paths
/// or payload bytes.
class TransportException extends SyncException {
  const TransportException(
    super.code,
    super.message, {
    super.details,
    this.operation,
    this.statusCode,
  });

  final RemoteOperation? operation;
  final int? statusCode;
}

class TransportAuthException extends TransportException {
  TransportAuthException._(
    RemoteOperation operation,
    int statusCode,
    String message,
  ) : super(
        SyncErrorCodes.transportAuth,
        message,
        details: _opDetails(operation, statusCode),
        operation: operation,
        statusCode: statusCode,
      );

  factory TransportAuthException.unauthorized(RemoteOperation operation) =>
      TransportAuthException._(
        operation,
        401,
        'Transport authentication was rejected (401).',
      );

  factory TransportAuthException.forbidden(RemoteOperation operation) =>
      TransportAuthException._(
        operation,
        403,
        'Transport credential lacks permission for this operation (403).',
      );
}

/// Rate-limit / secondary-burst failure. [retryAfter] and [waitUntil] are the
/// only timing data exposed; [budgetPaused] means low-priority work was
/// deferred before any I/O.
class TransportRateLimitException extends TransportException {
  const TransportRateLimitException._({
    required RemoteOperation operation,
    required int statusCode,
    required String message,
    required Map<String, Object?> details,
    this.retryAfter,
    this.waitUntil,
    this.remaining,
    this.resetAt,
    this.budgetPaused = false,
    this.waitExceededCap = false,
  }) : super(
         SyncErrorCodes.transportRateLimited,
         message,
         details: details,
         operation: operation,
         statusCode: statusCode,
       );

  final Duration? retryAfter;
  final DateTime? waitUntil;
  final int? remaining;
  final DateTime? resetAt;
  final bool budgetPaused;
  final bool waitExceededCap;

  factory TransportRateLimitException.response({
    required RemoteOperation operation,
    required int statusCode,
    Duration? retryAfter,
    DateTime? waitUntil,
    int? remaining,
    DateTime? resetAt,
    bool waitExceededCap = false,
  }) {
    final message = waitExceededCap
        ? 'Rate-limit wait exceeds the transport cap.'
        : 'Transport rate limit reached (status $statusCode).';
    return TransportRateLimitException._(
      operation: operation,
      statusCode: statusCode,
      message: message,
      retryAfter: retryAfter,
      waitUntil: waitUntil,
      remaining: remaining,
      resetAt: resetAt,
      waitExceededCap: waitExceededCap,
      details: _opDetails(operation, statusCode, <String, Object?>{
        'retryAfterSeconds': retryAfter?.inSeconds,
        'remaining': remaining,
        'resetAt': resetAt?.toUtc().toIso8601String(),
        'waitExceededCap': waitExceededCap,
      }),
    );
  }

  factory TransportRateLimitException.budgetPaused(
    RemoteOperation operation, {
    required int remaining,
    required int threshold,
  }) => TransportRateLimitException._(
    operation: operation,
    statusCode: 0,
    message: 'Low-priority transport work is paused by the rate-limit budget.',
    remaining: remaining,
    budgetPaused: true,
    details: _opDetails(operation, null, <String, Object?>{
      'remaining': remaining,
      'threshold': threshold,
      'budgetPaused': true,
    }),
  );
}

class TransportNotFoundException extends TransportException {
  TransportNotFoundException(RemoteOperation operation, int statusCode)
    : super(
        SyncErrorCodes.transportNotFound,
        'Remote ref/blob/tree/commit was not found (status $statusCode).',
        details: _opDetails(operation, statusCode),
        operation: operation,
        statusCode: statusCode,
      );
}

/// Ref race / optimistic-lock conflict. The caller must re-fetch and re-plan;
/// the transport never force-updates a ref.
class TransportConflictException extends TransportException {
  TransportConflictException(RemoteOperation operation, int statusCode)
    : super(
        SyncErrorCodes.transportConflict,
        'Remote ref changed before publish completed (status $statusCode).',
        details: _opDetails(operation, statusCode),
        operation: operation,
        statusCode: statusCode,
      );
}

/// Repo আছে কিন্তু একদম খালি (প্রথম commit নেই) — GitHub git API 409
/// "Git Repository is empty" দেয়। এটা conflict নয়; Contents API দিয়ে
/// প্রথম ফাইল বসালেই branch তৈরি হয়।
class TransportRepoEmptyException extends TransportException {
  TransportRepoEmptyException(RemoteOperation operation, int statusCode)
    : super(
        SyncErrorCodes.transportRepoEmpty,
        'Remote repository is empty (status $statusCode).',
        details: _opDetails(operation, statusCode),
        operation: operation,
        statusCode: statusCode,
      );
}

class TransportPayloadTooLargeException extends TransportException {
  const TransportPayloadTooLargeException._(
    RemoteOperation operation,
    int? statusCode,
    String message,
    Map<String, Object?> details,
  ) : super(
        SyncErrorCodes.transportPayloadTooLarge,
        message,
        details: details,
        operation: operation,
        statusCode: statusCode,
      );

  factory TransportPayloadTooLargeException.local({
    required RemoteOperation operation,
    required String kind,
    required int bytes,
    required int limit,
  }) => TransportPayloadTooLargeException._(
    operation,
    null,
    'Transport $kind is $bytes bytes (limit $limit).',
    _opDetails(operation, null, <String, Object?>{
      'kind': kind,
      'bytes': bytes,
      'limit': limit,
    }),
  );

  factory TransportPayloadTooLargeException.count({
    required RemoteOperation operation,
    required String kind,
    required int count,
    required int limit,
  }) => TransportPayloadTooLargeException._(
    operation,
    null,
    'Transport $kind count is $count (limit $limit).',
    _opDetails(operation, null, <String, Object?>{
      'kind': kind,
      'count': count,
      'limit': limit,
    }),
  );

  factory TransportPayloadTooLargeException.remote(
    RemoteOperation operation,
    int statusCode,
  ) => TransportPayloadTooLargeException._(
    operation,
    statusCode,
    'Remote rejected the payload as too large (status $statusCode).',
    _opDetails(operation, statusCode),
  );
}

/// Fail-closed validation error raised before any network I/O.
class TransportInvalidRequestException extends TransportException {
  TransportInvalidRequestException(RemoteOperation operation, String reason)
    : super(
        SyncErrorCodes.transportInvalidRequest,
        'Invalid transport request: $reason',
        details: _opDetails(operation, null),
        operation: operation,
      );
}

class TransportNetworkException extends TransportException {
  TransportNetworkException._(
    RemoteOperation operation,
    int? statusCode,
    String message,
  ) : super(
        SyncErrorCodes.transportNetwork,
        message,
        details: _opDetails(operation, statusCode),
        operation: operation,
        statusCode: statusCode,
      );

  factory TransportNetworkException.socket(RemoteOperation operation) =>
      TransportNetworkException._(operation, null, 'Transport socket failure.');

  factory TransportNetworkException.client(RemoteOperation operation) =>
      TransportNetworkException._(
        operation,
        null,
        'Transport HTTP client failure.',
      );

  factory TransportNetworkException.server(
    RemoteOperation operation,
    int statusCode,
  ) => TransportNetworkException._(
    operation,
    statusCode,
    'Remote server failure (status $statusCode).',
  );
}

class TransportTimeoutException extends TransportException {
  TransportTimeoutException(RemoteOperation operation, Duration timeout)
    : super(
        SyncErrorCodes.transportTimeout,
        'Transport deadline exceeded after ${timeout.inMilliseconds} ms.',
        details: _opDetails(operation, null, <String, Object?>{
          'timeoutMs': timeout.inMilliseconds,
        }),
        operation: operation,
      );
}

class TransportMalformedResponseException extends TransportException {
  TransportMalformedResponseException(RemoteOperation operation)
    : super(
        SyncErrorCodes.transportMalformedResponse,
        'Remote response failed strict JSON/base64/shape validation.',
        details: _opDetails(operation, null),
        operation: operation,
      );
}

class TransportProtocolException extends TransportException {
  TransportProtocolException._(
    RemoteOperation operation,
    int? statusCode,
    String message,
  ) : super(
        SyncErrorCodes.transportProtocol,
        message,
        details: _opDetails(operation, statusCode),
        operation: operation,
        statusCode: statusCode,
      );

  factory TransportProtocolException.status(
    RemoteOperation operation,
    int statusCode,
  ) => TransportProtocolException._(
    operation,
    statusCode,
    'Unexpected remote status (status $statusCode).',
  );

  factory TransportProtocolException.truncated(RemoteOperation operation) =>
      TransportProtocolException._(
        operation,
        null,
        'Remote tree response was truncated; recursive view is incomplete.',
      );
}

bool isRetryableTransportError(Object error) => switch (error) {
  TransportNetworkException() => true,
  TransportTimeoutException() => true,
  TransportRateLimitException(:final budgetPaused, :final waitExceededCap) =>
    !budgetPaused && !waitExceededCap,
  _ => false,
};

/// A remote ref pointer. The `name` is structural (for example
/// `refs/heads/main`), not a user-visible path.
class RemoteRef {
  const RemoteRef({
    required this.name,
    required this.sha,
    required this.objectType,
  });

  final String name;
  final String sha;
  final String objectType;

  Map<String, Object?> toMap() => <String, Object?>{
    'name': name,
    'sha': sha,
    'objectType': objectType,
  };

  @override
  String toString() =>
      'RemoteRef(name: $name, sha: ${_shortSha(sha)}, objectType: $objectType)';
}

/// Manifest read result. A 304 has [notModified] set and no [bytes].
class RemoteManifestSnapshot {
  const RemoteManifestSnapshot._({
    required this.notModified,
    this.etag,
    this.bytes,
    this.sha,
  });

  factory RemoteManifestSnapshot.fetched({
    required Uint8List bytes,
    String? etag,
    String? sha,
  }) => RemoteManifestSnapshot._(
    notModified: false,
    etag: etag,
    bytes: bytes,
    sha: sha,
  );

  factory RemoteManifestSnapshot.notModified({String? etag}) =>
      RemoteManifestSnapshot._(notModified: true, etag: etag);

  final bool notModified;
  final String? etag;
  final Uint8List? bytes;
  final String? sha;

  Map<String, Object?> toMap() {
    final sha = this.sha;
    return <String, Object?>{
      'notModified': notModified,
      'bytes': bytes?.length ?? 0,
      if (etag != null) 'etag': etag,
      if (sha != null) 'sha': _shortSha(sha),
    };
  }

  @override
  String toString() => 'RemoteManifestSnapshot(${toMap()})';
}

class RemoteBlobSnapshot {
  const RemoteBlobSnapshot({
    required this.sha,
    required this.bytes,
    required this.encoding,
  });

  final String sha;
  final Uint8List bytes;
  final String encoding;

  @override
  String toString() =>
      'RemoteBlobSnapshot(sha: ${_shortSha(sha)}, bytes: ${bytes.length}, '
      'encoding: $encoding)';
}

class RemoteCommitSnapshot {
  RemoteCommitSnapshot({
    required this.sha,
    required this.treeSha,
    required Iterable<String> parentShas,
    required this.messageLength,
  }) : parentShas = List<String>.unmodifiable(parentShas);

  final String sha;
  final String treeSha;
  final List<String> parentShas;
  final int messageLength;

  @override
  String toString() =>
      'RemoteCommitSnapshot(sha: ${_shortSha(sha)}, '
      'tree: ${_shortSha(treeSha)}, parents: ${parentShas.length})';
}

class RemoteTreeEntrySnapshot {
  const RemoteTreeEntrySnapshot({
    required this.path,
    required this.mode,
    required this.type,
    required this.sha,
    this.size,
  });

  final String path;
  final String mode;
  final String type;
  final String sha;
  final int? size;

  /// Paths are deliberately omitted: value types must be safe to log.
  @override
  String toString() =>
      'RemoteTreeEntrySnapshot(type: $type, mode: $mode, '
      'sha: ${_shortSha(sha)}, size: ${size ?? 0})';
}

class RemoteTreeSnapshot {
  RemoteTreeSnapshot({
    required this.sha,
    required this.truncated,
    required Iterable<RemoteTreeEntrySnapshot> entries,
  }) : entries = List<RemoteTreeEntrySnapshot>.unmodifiable(entries);

  final String sha;
  final bool truncated;
  final List<RemoteTreeEntrySnapshot> entries;

  @override
  String toString() =>
      'RemoteTreeSnapshot(sha: ${_shortSha(sha)}, truncated: $truncated, '
      'entries: ${entries.length})';
}

/// One changed path in a publish batch. Blob bytes are opaque to the
/// transport; a [RemoteChange.delete] becomes a tree entry with `sha: null`.
class RemoteChange {
  const RemoteChange.blob({
    required this.path,
    required this.bytes,
    this.mode = '100644',
    this.priority = RemoteRequestPriority.metadata,
  });

  const RemoteChange.delete({required this.path, this.mode = '100644'})
    : bytes = null,
      priority = RemoteRequestPriority.metadata;

  final String path;
  final Uint8List? bytes;
  final String mode;
  final RemoteRequestPriority priority;

  bool get isDelete => bytes == null;

  /// Never prints [path] or [bytes].
  @override
  String toString() =>
      'RemoteChange(${isDelete ? 'delete' : 'blob:${bytes!.length}B'}, mode: $mode)';
}

/// A single-commit publish plan. [parentSha] and [baseTreeSha] must come from a
/// prior [RemoteTransport.readRef] / [RemoteTransport.readCommit] pair; the
/// transport does not silently refresh them.
class RemotePublishRequest {
  RemotePublishRequest({
    required this.message,
    required this.parentSha,
    required this.baseTreeSha,
    required Iterable<RemoteChange> changes,
  }) : changes = List<RemoteChange>.unmodifiable(changes);

  final String message;
  final String parentSha;
  final String baseTreeSha;
  final List<RemoteChange> changes;

  @override
  String toString() =>
      'RemotePublishRequest(changes: ${changes.length}, '
      'blobs: ${changes.where((change) => !change.isDelete).length})';
}

class RemotePublishResult {
  RemotePublishResult({
    required this.commitSha,
    required this.treeSha,
    required this.refSha,
    required Iterable<String> blobShas,
    required this.requestCount,
  }) : blobShas = List<String>.unmodifiable(blobShas);

  final String commitSha;
  final String treeSha;
  final String refSha;
  final List<String> blobShas;
  final int requestCount;

  @override
  String toString() =>
      'RemotePublishResult(commit: ${_shortSha(commitSha)}, '
      'tree: ${_shortSha(treeSha)}, blobs: ${blobShas.length}, '
      'requests: $requestCount)';
}

/// Non-sensitive request counters. No URL, path or status body is retained.
class RemoteRequestBudget {
  final Map<String, int> _byOperation = <String, int>{};
  final Map<String, int> _byStatus = <String, int>{};
  final Map<String, int> _byPriority = <String, int>{};
  int _requests = 0;
  int _conditional304 = 0;
  int _retries = 0;

  void record({
    required RemoteOperation operation,
    required int status,
    required RemoteRequestPriority priority,
  }) {
    _requests++;
    if (status == 304) _conditional304++;
    _byOperation[operation.wire] = (_byOperation[operation.wire] ?? 0) + 1;
    _byStatus[status.toString()] = (_byStatus[status.toString()] ?? 0) + 1;
    _byPriority[priority.wire] = (_byPriority[priority.wire] ?? 0) + 1;
  }

  void recordRetry() => _retries++;

  int get requests => _requests;
  int get retries => _retries;

  Map<String, Object?> toMap() => <String, Object?>{
    'requests': _requests,
    'conditional304': _conditional304,
    'retries': _retries,
    'byOperation': Map<String, int>.unmodifiable(_byOperation),
    'byStatus': Map<String, int>.unmodifiable(_byStatus),
    'byPriority': Map<String, int>.unmodifiable(_byPriority),
  };
}

abstract interface class RemoteTransport {
  Future<RemoteRef> readRef();

  Future<RemoteManifestSnapshot> readManifest({
    String? ifNoneMatch,
    RemoteRequestPriority priority = RemoteRequestPriority.metadata,
  });

  Future<RemoteBlobSnapshot> readBlob(
    String sha, {
    RemoteRequestPriority priority = RemoteRequestPriority.metadata,
  });

  /// Repo-র path ধরে blob পড়া। Manifest-এ থাকে SHA-256, কিন্তু GitHub
  /// git blob API চায় git SHA-1 — তাই production-এ path → tree → SHA-1
  /// পথে যেতে হয়। [expectedSha256] যাচাই caller-এর কাজ।
  Future<RemoteBlobSnapshot> readBlobByPath(
    String path, {
    required String expectedSha256,
    RemoteRequestPriority priority = RemoteRequestPriority.metadata,
  });

  Future<RemoteCommitSnapshot> readCommit(String sha);

  Future<RemoteTreeSnapshot> readTree(String sha);

  /// Creates blobs, tree, commit and updates the ref in one call. The ref moves
  /// only on the final step; a conflict is surfaced as
  /// [TransportConflictException].
  Future<RemotePublishResult> publish(RemotePublishRequest request);

  Map<String, Object?> requestBudget();

  bool get isClosed;

  void dispose();
}
