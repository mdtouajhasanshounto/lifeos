/// Phase 8 — GitHub Git Data transport.
///
/// This is the only file that knows a GitHub URL. Callers inject an
/// [http.Client], an API base and an explicit session callback; no token,
/// user code, repo path or file content is ever logged. Public writes are
/// limited to `blobs → tree → commit → ref` with `force: false`.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../auth/auth_session.dart';
import '../sync_status.dart';
import 'github_models.dart';
import 'rate_limiter.dart';
import 'remote_transport.dart';
import 'retry_policy.dart';

/// Explicit credential callback. The transport calls
/// [AuthCredential.reveal] itself and never stores the returned token.
typedef TransportSessionProvider = Future<AuthSession> Function();

const int _mib = 1024 * 1024;

class GitHubTransportLimits {
  const GitHubTransportLimits({
    this.maxBlobBytes = 50 * _mib,
    this.maxManifestBytes = 1 * _mib,
    this.maxBlobsPerCommit = 40,
    this.maxChangesPerCommit = 500,
    this.maxTreeEntries = 500,
    this.maxCommitBytes = 100 * _mib,
    this.maxPathChars = 4096,
    this.maxMessageBytes = 10 * 1024,
  });

  static const GitHubTransportLimits defaults = GitHubTransportLimits();

  final int maxBlobBytes;
  final int maxManifestBytes;
  final int maxBlobsPerCommit;
  final int maxChangesPerCommit;
  final int maxTreeEntries;
  final int maxCommitBytes;
  final int maxPathChars;
  final int maxMessageBytes;
}

final RegExp _shaPattern = RegExp(r'^[0-9a-fA-F]{40}([0-9a-fA-F]{24})?$');
final RegExp _segmentPattern = RegExp(r'^[A-Za-z0-9_.-]+$');
const Set<String> _allowedModes = <String>{'100644', '100755', '120000'};

class _PublishPlan {
  const _PublishPlan({required this.blobChanges});

  final List<RemoteChange> blobChanges;
}

class GitHubTransport implements RemoteTransport {
  GitHubTransport({
    required this.owner,
    required this.repo,
    required this.sessionProvider,
    http.Client? client,
    Uri? apiBase,
    this.branch = 'main',
    RetryPolicy? retryPolicy,
    RateLimiter? rateLimiter,
    DateTime Function()? clock,
    this.timeout = const Duration(seconds: 30),
    this.limits = GitHubTransportLimits.defaults,
    void Function(String message)? logger,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       _apiBase = _normalizeBase(apiBase ?? Uri.https('api.github.com')),
       _retryPolicy = retryPolicy ?? RetryPolicy(),
       _rateLimiter = rateLimiter ?? RateLimiter(),
       _clock = clock ?? DateTime.now,
       // ignore: prefer_initializing_formals — keep `logger` as the public parameter name.
       _logger = logger {
    _validateSegment(owner, 'owner');
    _validateSegment(repo, 'repo');
    _validateSegment(branch, 'branch');
  }

  final String owner;
  final String repo;
  final String branch;
  final Duration timeout;
  final GitHubTransportLimits limits;

  final TransportSessionProvider sessionProvider;
  final http.Client _client;
  final bool _ownsClient;
  final Uri _apiBase;
  final RetryPolicy _retryPolicy;
  final RateLimiter _rateLimiter;
  final DateTime Function() _clock;
  final void Function(String message)? _logger;

  final RemoteRequestBudget _budget = RemoteRequestBudget();
  Map<String, String>? _pathToGitSha;
  bool _isClosed = false;

  @override
  bool get isClosed => _isClosed;

  String get _repoPath => '/repos/$owner/$repo';
  String get _refPath => '$_repoPath/git/ref/heads/$branch';
  String get _refUpdatePath => '$_repoPath/git/refs/heads/$branch';
  String get _contentsPath => '$_repoPath/contents/lifeos/manifest.json';

  @override
  Future<RemoteRef> readRef() async {
    try {
      return await _readRefRaw();
    } on TransportRepoEmptyException {
      // খালি repo: প্রথম ফাইল বসিয়ে branch বানিয়ে আবার পড়া।
      await _bootstrapEmptyRepo();
      return _readRefRaw();
    }
  }

  Future<RemoteRef> _readRefRaw() => _request<RemoteRef>(
    operation: RemoteOperation.readRef,
    method: 'GET',
    uri: _uri(_refPath),
    parse: (response) {
      final ref = GithubRef.fromJson(
        _decodeObject(response, RemoteOperation.readRef),
      );
      if (ref.objectType != 'commit') {
        throw TransportMalformedResponseException(RemoteOperation.readRef);
      }
      return RemoteRef(
        name: ref.name,
        sha: ref.sha,
        objectType: ref.objectType,
      );
    },
  );

  /// সংযোগ পরীক্ষার জন্য read-only যাচাই — কিছুই লেখা হয় না।
  /// Repo আছে কিনা, token-এর লেখার (push) অনুমতি আছে কিনা, আর repo
  /// খালি কিনা জানায়। খালি হলে চালু করার সময় নিজে bootstrap হবে।
  Future<({bool empty, bool canPush, bool privateRepo})> probeRepo() async {
    final info = await _request<Map<String, Object?>>(
      operation: RemoteOperation.probeRepo,
      method: 'GET',
      uri: _uri(_repoPath),
      parse: (response) => _decodeObject(response, RemoteOperation.probeRepo),
    );
    final permissions = info['permissions'];
    final canPush = permissions is Map && permissions['push'] == true;
    final privateRepo = info['private'] == true;
    var empty = false;
    try {
      await _readRefRaw();
    } on TransportRepoEmptyException {
      empty = true;
    }
    return (empty: empty, canPush: canPush, privateRepo: privateRepo);
  }

  /// Branch না থাকলে (খালি repo) Contents API দিয়ে প্রথম ফাইল বসিয়ে
  /// branch তৈরি করে, তারপর ref ফেরত দেয়।
  Future<RemoteRef> ensureBranchExists() async {
    try {
      return await _readRefRaw();
    } on TransportRepoEmptyException {
      await _bootstrapEmptyRepo();
      return _readRefRaw();
    }
  }

  Future<void> _bootstrapEmptyRepo() async {
    const operation = RemoteOperation.bootstrapRepo;
    final content = base64.encode(
      utf8.encode(
        '# LifeOS Backup\n\n'
        'এই repository-তে LifeOS অ্যাপের এনক্রিপ্ট করা backup থাকে।\n'
        'ফাইলগুলো passphrase ছাড়া পড়া যায় না।\n',
      ),
    );
    try {
      await _request<void>(
        operation: operation,
        method: 'PUT',
        uri: _uri('$_repoPath/contents/lifeos/README.md'),
        body: _jsonBytes(<String, Object?>{
          'message': 'lifeos: first backup commit',
          'content': content,
          'branch': branch,
        }),
        parse: (_) {},
      );
      _log('transport.bootstrap_ok');
    } on TransportException catch (error) {
      // অন্য কোথাও থেকে এর মধ্যে commit হয়ে গেলে (422/409) সেটাই যথেষ্ট।
      if (error.statusCode == 422 || error.statusCode == 409) {
        _log('transport.bootstrap_race');
        return;
      }
      rethrow;
    }
  }

  @override
  Future<RemoteManifestSnapshot> readManifest({
    String? ifNoneMatch,
    RemoteRequestPriority priority = RemoteRequestPriority.metadata,
  }) async {
    try {
      return await _readManifestRaw(
        ifNoneMatch: ifNoneMatch,
        priority: priority,
      );
    } on TransportRepoEmptyException {
      await _bootstrapEmptyRepo();
      return _readManifestRaw(ifNoneMatch: ifNoneMatch, priority: priority);
    }
  }

  Future<RemoteManifestSnapshot> _readManifestRaw({
    String? ifNoneMatch,
    RemoteRequestPriority priority = RemoteRequestPriority.metadata,
  }) {
    const operation = RemoteOperation.readManifest;
    final extra = <String, String>{
      if (ifNoneMatch != null && ifNoneMatch.isNotEmpty)
        'If-None-Match': ifNoneMatch,
    };
    return _request<RemoteManifestSnapshot>(
      operation: operation,
      method: 'GET',
      uri: _uri(_contentsPath, <String, dynamic>{'ref': branch}),
      extraHeaders: extra,
      priority: priority,
      onNotModified: (response) => RemoteManifestSnapshot.notModified(
        etag: _header(response.headers, 'etag'),
      ),
      parse: (response) {
        final file = GithubContentsFile.fromJson(
          _decodeObject(response, operation),
        );
        if (file.bytes.length > limits.maxManifestBytes) {
          throw TransportPayloadTooLargeException.local(
            operation: operation,
            kind: 'manifest',
            bytes: file.bytes.length,
            limit: limits.maxManifestBytes,
          );
        }
        return RemoteManifestSnapshot.fetched(
          bytes: file.bytes,
          etag: _header(response.headers, 'etag'),
          sha: file.sha,
        );
      },
    );
  }

  @override
  Future<RemoteBlobSnapshot> readBlob(
    String sha, {
    RemoteRequestPriority priority = RemoteRequestPriority.metadata,
  }) {
    const operation = RemoteOperation.readBlob;
    _validateSha(sha, operation);
    return _request<RemoteBlobSnapshot>(
      operation: operation,
      method: 'GET',
      uri: _uri('$_repoPath/git/blobs/$sha'),
      priority: priority,
      parse: (response) {
        final blob = GithubBlob.fromJson(_decodeObject(response, operation));
        return RemoteBlobSnapshot(
          sha: blob.sha,
          bytes: blob.bytes,
          encoding: blob.encoding,
        );
      },
    );
  }

  @override
  Future<RemoteBlobSnapshot> readBlobByPath(
    String path, {
    required String expectedSha256,
    RemoteRequestPriority priority = RemoteRequestPriority.metadata,
  }) async {
    var map = _pathToGitSha;
    if (map == null) {
      final ref = await readRef();
      final commit = await readCommit(ref.sha);
      final tree = await readTree(commit.treeSha);
      map = <String, String>{
        for (final entry in tree.entries)
          if (entry.type == 'blob') entry.path: entry.sha,
      };
      _pathToGitSha = map;
    }
    final gitSha = map[path];
    if (gitSha == null) {
      throw TransportNotFoundException(RemoteOperation.readBlob, 404);
    }
    return readBlob(gitSha, priority: priority);
  }

  @override
  Future<RemoteCommitSnapshot> readCommit(String sha) {
    const operation = RemoteOperation.readCommit;
    _validateSha(sha, operation);
    return _request<RemoteCommitSnapshot>(
      operation: operation,
      method: 'GET',
      uri: _uri('$_repoPath/git/commits/$sha'),
      parse: (response) {
        final commit = GithubCommit.fromJson(
          _decodeObject(response, operation),
        );
        return RemoteCommitSnapshot(
          sha: commit.sha,
          treeSha: commit.treeSha,
          parentShas: commit.parentShas,
          messageLength: commit.messageLength,
        );
      },
    );
  }

  @override
  Future<RemoteTreeSnapshot> readTree(String sha) {
    const operation = RemoteOperation.readTree;
    _validateSha(sha, operation);
    return _request<RemoteTreeSnapshot>(
      operation: operation,
      method: 'GET',
      uri: _uri('$_repoPath/git/trees/$sha', <String, dynamic>{'recursive': 1}),
      parse: (response) {
        final tree = GithubTree.fromJson(_decodeObject(response, operation));
        if (tree.truncated) {
          throw TransportProtocolException.truncated(operation);
        }
        return RemoteTreeSnapshot(
          sha: tree.sha,
          truncated: tree.truncated,
          entries: <RemoteTreeEntrySnapshot>[
            for (final entry in tree.entries)
              RemoteTreeEntrySnapshot(
                path: entry.path,
                mode: entry.mode,
                type: entry.type,
                sha: entry.sha,
                size: entry.size,
              ),
          ],
        );
      },
    );
  }

  @override
  Future<RemotePublishResult> publish(RemotePublishRequest request) async {
    const validationOperation = RemoteOperation.createTree;
    final plan = _validatePublishRequest(request, validationOperation);
    final budgetBefore = _budget.requests;
    var stage = 'validate';
    String? commitSha;

    try {
      final blobShas = <String>[];
      stage = 'blob';
      for (final change in plan.blobChanges) {
        final sha = await _request<String>(
          operation: RemoteOperation.createBlob,
          method: 'POST',
          uri: _uri('$_repoPath/git/blobs'),
          body: _jsonBytes(
            GithubBlobRequest(base64.encode(change.bytes!)).toJson(),
          ),
          priority: change.priority,
          parse: (response) => GithubObjectRef.fromJson(
            _decodeObject(response, RemoteOperation.createBlob),
            RemoteOperation.createBlob,
          ).sha,
        );
        blobShas.add(sha);
      }

      stage = 'tree';
      var cursor = 0;
      final entries = <GithubTreeEntryRequest>[
        for (final change in request.changes)
          GithubTreeEntryRequest(
            path: change.path,
            mode: change.mode,
            sha: change.isDelete ? null : blobShas[cursor++],
          ),
      ];
      final treeSha = await _request<String>(
        operation: RemoteOperation.createTree,
        method: 'POST',
        uri: _uri('$_repoPath/git/trees'),
        body: _jsonBytes(
          GithubTreeRequest(
            baseTreeSha: request.baseTreeSha,
            entries: entries,
          ).toJson(),
        ),
        parse: (response) => GithubObjectRef.fromJson(
          _decodeObject(response, RemoteOperation.createTree),
          RemoteOperation.createTree,
        ).sha,
      );

      stage = 'commit';
      commitSha = await _request<String>(
        operation: RemoteOperation.createCommit,
        method: 'POST',
        uri: _uri('$_repoPath/git/commits'),
        body: _jsonBytes(
          GithubCommitRequest(
            message: request.message,
            treeSha: treeSha,
            parentSha: request.parentSha,
          ).toJson(),
        ),
        parse: (response) => GithubObjectRef.fromJson(
          _decodeObject(response, RemoteOperation.createCommit),
          RemoteOperation.createCommit,
        ).sha,
      );

      stage = 'ref';
      await _request<RemoteRef>(
        operation: RemoteOperation.updateRef,
        method: 'PATCH',
        uri: _uri(_refUpdatePath),
        body: _jsonBytes(GithubRefUpdateRequest(commitSha).toJson()),
        parse: (response) {
          final ref = GithubRef.fromJson(
            _decodeObject(response, RemoteOperation.updateRef),
          );
          if (ref.sha != commitSha || ref.name != 'refs/heads/$branch') {
            throw TransportMalformedResponseException(
              RemoteOperation.updateRef,
            );
          }
          return RemoteRef(
            name: ref.name,
            sha: ref.sha,
            objectType: ref.objectType,
          );
        },
      );

      final result = RemotePublishResult(
        commitSha: commitSha,
        treeSha: treeSha,
        refSha: commitSha,
        blobShas: blobShas,
        requestCount: _budget.requests - budgetBefore,
      );
      _pathToGitSha = null;
      _log(
        'transport.publish_ok changes=${request.changes.length} '
        'blobs=${blobShas.length} requests=${result.requestCount}',
      );
      return result;
    } on SyncException catch (error) {
      if (stage == 'ref' &&
          error is! TransportConflictException &&
          commitSha != null) {
        try {
          final current = await readRef();
          _log(
            'transport.publish_aborted stage=ref code=${error.code} '
            'ref_sha=${current.sha == commitSha ? 'updated' : 'unchanged'}',
          );
        } catch (_) {
          // The original failure is authoritative; ref state is unknown.
          _log(
            'transport.publish_aborted stage=ref code=${error.code} '
            'ref_sha=unknown',
          );
        }
      } else {
        _log(
          'transport.publish_aborted stage=$stage code=${error.code} '
          'ref_unchanged',
        );
      }
      rethrow;
    }
  }

  @override
  Map<String, Object?> requestBudget() => _budget.toMap();

  @override
  void dispose() {
    if (_isClosed) return;
    _isClosed = true;
    if (_ownsClient) _client.close();
    _log('transport.closed');
  }

  Future<T> _request<T>({
    required RemoteOperation operation,
    required String method,
    required Uri uri,
    required T Function(http.Response response) parse,
    Uint8List? body,
    Map<String, String>? extraHeaders,
    RemoteRequestPriority priority = RemoteRequestPriority.metadata,
    T Function(http.Response response)? onNotModified,
  }) async {
    if (_isClosed) {
      throw TransportInvalidRequestException(operation, 'transport is closed');
    }
    var retriesUsed = 0;
    while (true) {
      try {
        await _rateLimiter.guard(operation, priority);
        final response = await _send(
          operation,
          method,
          uri,
          body: body,
          extraHeaders: extraHeaders,
        );
        _rateLimiter.observe(response.headers, statusCode: response.statusCode);
        _budget.record(
          operation: operation,
          status: response.statusCode,
          priority: priority,
        );
        _log(
          'transport.response op=${operation.wire} status=${response.statusCode}',
        );

        if (response.statusCode == 304 && onNotModified != null) {
          return onNotModified(response);
        }
        if (_isSuccess(response.statusCode)) return parse(response);
        throw _mapResponseError(operation, response);
      } on TransportException catch (error) {
        if (!isRetryableTransportError(error)) rethrow;
        if (operation == RemoteOperation.updateRef &&
            error is! TransportRateLimitException) {
          // PATCH outcome may be ambiguous after a lost response. Re-read and
          // re-plan instead of retrying a ref mutation blindly.
          rethrow;
        }
        if (!_retryPolicy.canRetry(retriesUsed)) rethrow;
        final wait = _retryWait(error, retriesUsed);
        retriesUsed++;
        _budget.recordRetry();
        _log(
          'transport.retry op=${operation.wire} retry=$retriesUsed '
          'wait_ms=${wait.inMilliseconds}',
        );
        await _retryPolicy.pause(wait);
      }
    }
  }

  Future<http.Response> _send(
    RemoteOperation operation,
    String method,
    Uri uri, {
    Uint8List? body,
    Map<String, String>? extraHeaders,
  }) async {
    final AuthSession session;
    try {
      session = await sessionProvider();
    } on SyncException {
      rethrow;
    } on Object {
      throw TransportNetworkException.client(operation);
    }
    if (session.isExpiredAt(_clock())) {
      throw AuthException.expired(session.providerId);
    }
    if (!session.hasRequiredScopes(GitHubScopes.defaultRequired)) {
      throw AuthException.scopeMissing(session.providerId);
    }
    final token = session.credential.reveal();
    if (token.isEmpty) {
      throw AuthException.invalidCredential(session.providerId);
    }

    final headers = <String, String>{
      'Accept': 'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28',
      'User-Agent': 'LifeOS-Sync/1.0',
      'Authorization': 'Bearer $token',
      if (body != null) 'Content-Type': 'application/json',
      ...?extraHeaders,
    };
    final request = http.Request(method, uri)..headers.addAll(headers);
    if (body != null) request.bodyBytes = body;

    try {
      final streamed = await _client.send(request).timeout(timeout);
      return await http.Response.fromStream(streamed).timeout(timeout);
    } on TimeoutException {
      throw TransportTimeoutException(operation, timeout);
    } on http.ClientException {
      throw TransportNetworkException.client(operation);
    } on SyncException {
      rethrow;
    } on Object {
      // Handshake/Socket/secure-storage জাতীয় অজানা ব্যর্থতা network
      // code-এই যাবে, sync_unexpected হয়ে হারাবে না।
      throw TransportNetworkException.client(operation);
    }
  }

  TransportException _mapResponseError(
    RemoteOperation operation,
    http.Response response,
  ) {
    final status = response.statusCode;
    switch (status) {
      case 401:
        return TransportAuthException.unauthorized(operation);
      case 403:
        if (_rateLimiter.indicatesRateLimit(response.headers, status)) {
          return _rateLimiter.rateLimitException(operation, statusCode: status);
        }
        return TransportAuthException.forbidden(operation);
      case 404:
        return TransportNotFoundException(operation, status);
      case 409:
        if (_isEmptyRepoBody(response)) {
          return TransportRepoEmptyException(operation, status);
        }
        return TransportConflictException(operation, status);
      case 413:
        return TransportPayloadTooLargeException.remote(operation, status);
      case 422:
        if (operation == RemoteOperation.updateRef) {
          return TransportConflictException(operation, status);
        }
        return TransportPayloadTooLargeException.remote(operation, status);
      case 429:
        return _rateLimiter.rateLimitException(operation, statusCode: status);
      default:
        if (status >= 500) {
          return TransportNetworkException.server(operation, status);
        }
        return TransportProtocolException.status(operation, status);
    }
  }

  bool _isEmptyRepoBody(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map) {
        final message = decoded['message'];
        return message is String && message.toLowerCase().contains('empty');
      }
    } catch (_) {
      // Body পড়া না গেলে conflict হিসেবেই থাকবে।
    }
    return false;
  }

  Duration _retryWait(TransportException error, int retryIndex) {
    if (error is TransportRateLimitException) {
      final retryAfter = error.retryAfter;
      if (retryAfter != null) return retryAfter;
      final waitUntil = error.waitUntil;
      if (waitUntil != null) {
        final wait = waitUntil.difference(_clock());
        if (!wait.isNegative) return wait;
      }
    }
    return _retryPolicy.delayForRetry(retryIndex);
  }

  Map<String, Object?> _decodeObject(
    http.Response response,
    RemoteOperation operation,
  ) => decodeObject(response.bodyBytes, operation);

  _PublishPlan _validatePublishRequest(
    RemotePublishRequest request,
    RemoteOperation operation,
  ) {
    if (request.changes.isEmpty) {
      throw TransportInvalidRequestException(operation, 'empty commit');
    }
    if (request.changes.length > limits.maxChangesPerCommit) {
      throw TransportPayloadTooLargeException.count(
        operation: operation,
        kind: 'changes',
        count: request.changes.length,
        limit: limits.maxChangesPerCommit,
      );
    }
    if (request.changes.length > limits.maxTreeEntries) {
      throw TransportPayloadTooLargeException.count(
        operation: operation,
        kind: 'tree_entries',
        count: request.changes.length,
        limit: limits.maxTreeEntries,
      );
    }
    final messageBytes = utf8.encode(request.message).length;
    if (messageBytes > limits.maxMessageBytes) {
      throw TransportPayloadTooLargeException.local(
        operation: operation,
        kind: 'commit_message',
        bytes: messageBytes,
        limit: limits.maxMessageBytes,
      );
    }
    _validateSha(request.parentSha, operation);
    _validateSha(request.baseTreeSha, operation);

    final paths = <String>{};
    final blobs = <RemoteChange>[];
    var totalBlobBytes = 0;
    for (final change in request.changes) {
      _validatePath(change.path, operation, limits.maxPathChars);
      if (!paths.add(change.path)) {
        throw TransportInvalidRequestException(operation, 'duplicate path');
      }
      if (!_allowedModes.contains(change.mode)) {
        throw TransportInvalidRequestException(
          operation,
          'unsupported tree mode',
        );
      }
      final bytes = change.bytes;
      if (bytes == null) continue;
      if (bytes.length > limits.maxBlobBytes) {
        throw TransportPayloadTooLargeException.local(
          operation: RemoteOperation.createBlob,
          kind: 'blob',
          bytes: bytes.length,
          limit: limits.maxBlobBytes,
        );
      }
      totalBlobBytes += bytes.length;
      if (totalBlobBytes > limits.maxCommitBytes) {
        throw TransportPayloadTooLargeException.local(
          operation: operation,
          kind: 'commit_bytes',
          bytes: totalBlobBytes,
          limit: limits.maxCommitBytes,
        );
      }
      blobs.add(change);
    }
    if (blobs.length > limits.maxBlobsPerCommit) {
      throw TransportPayloadTooLargeException.count(
        operation: RemoteOperation.createBlob,
        kind: 'blobs',
        count: blobs.length,
        limit: limits.maxBlobsPerCommit,
      );
    }
    return _PublishPlan(blobChanges: List<RemoteChange>.unmodifiable(blobs));
  }

  static void _validateSha(String sha, RemoteOperation operation) {
    if (!_shaPattern.hasMatch(sha)) {
      throw TransportInvalidRequestException(operation, 'invalid object sha');
    }
  }

  static void _validatePath(
    String path,
    RemoteOperation operation,
    int maxChars,
  ) {
    if (path.isEmpty ||
        path.length > maxChars ||
        path.startsWith('/') ||
        path.contains('\\') ||
        path.codeUnits.any((unit) => unit < 32 || unit == 127)) {
      throw TransportInvalidRequestException(operation, 'invalid path shape');
    }
    for (final segment in path.split('/')) {
      if (segment.isEmpty ||
          segment == '.' ||
          segment == '..' ||
          segment.length > 255) {
        throw TransportInvalidRequestException(
          operation,
          'invalid path segment',
        );
      }
    }
  }

  static void _validateSegment(String value, String label) {
    if (value.isEmpty || !_segmentPattern.hasMatch(value)) {
      throw ArgumentError.value(value, label, 'invalid GitHub path segment');
    }
  }

  static Uri _normalizeBase(Uri base) {
    if (!base.hasScheme || base.host.isEmpty) {
      throw ArgumentError.value(base, 'apiBase', 'must have scheme and host');
    }
    final path = switch (base.path) {
      '' || '/' => '/',
      final value when value.endsWith('/') => value,
      final value => '$value/',
    };
    return base.replace(path: path, query: '', fragment: '');
  }

  Uri _uri(
    String path, [
    Map<String, dynamic> query = const <String, dynamic>{},
  ]) {
    final clean = path.startsWith('/') ? path.substring(1) : path;
    return _apiBase.replace(
      path: '${_apiBase.path}$clean',
      queryParameters: query.isEmpty
          ? const <String, dynamic>{}
          : query.map(
              (key, value) => MapEntry<String, dynamic>(key, value.toString()),
            ),
    );
  }

  Uint8List _jsonBytes(Map<String, Object?> value) =>
      Uint8List.fromList(utf8.encode(jsonEncode(value)));

  bool _isSuccess(int status) => status >= 200 && status < 300;

  String? _header(Map<String, String> headers, String name) {
    final lower = name.toLowerCase();
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == lower) return entry.value;
    }
    return null;
  }

  void _log(String message) => _logger?.call(message);
}
