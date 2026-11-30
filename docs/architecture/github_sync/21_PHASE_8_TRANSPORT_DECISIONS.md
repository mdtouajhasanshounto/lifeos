# Phase 8 — GitHub transport decisions (pre-implementation)

This document records the decisions taken before writing Phase 8 code. It is a
companion to `10_IMPLEMENTATION_ROADMAP.md`, `16_MASTER_IMPLEMENTATION_CHECKLIST.md`
and `06_GITHUB_API_AND_STORAGE_DESIGN.md`. Nothing in this phase contacts a real
GitHub repository.

## 1. Dependency rationale

| Decision | Detail |
|---|---|
| Add `http` as a **direct** dependency | The transport needs `http.Client` injection and `package:http/testing.dart` `MockClient`. Relying on a transitive dependency would be fragile. |
| Exact version `1.6.0` | Already present in `pubspec.lock` and the local pub cache. `http 1.6.0` declares `sdk: ^3.4.0`, compatible with project `sdk: ^3.13.3`. No new transitive packages are introduced. |
| No commit/push | Dependency change is local only; `pubspec.lock` is refreshed offline. |

Rationale for pinning: Phase 7 pinned `cryptography` for KDF reproducibility.
Phase 8 does not need byte-reproducible HTTP, but pinning to the already-locked
version avoids an unrelated dependency graph change in a security-sensitive
sync stack.

## 2. Interface boundary

`RemoteTransport` is provider-agnostic. It exposes Git-level operations (ref,
manifest, blob, commit, tree, publish) but never a GitHub URL, token, owner,
repo or branch in its contract. `GitHubTransport` is the only GitHub-specific
implementation; it takes:

- an injected `http.Client` (a real client is created only when none is supplied);
- a configurable API base `Uri` (GitHub Enterprise is untested);
- an explicit `Future<AuthSession> Function()` credential callback. The token is
  obtained through `AuthCredential.reveal()` at request time and is never logged,
  stored or included in an exception.

Publish is a single composite call (`blobs → tree → commit → ref`) so the caller
cannot accidentally create multiple commits for one backup batch. Deletions are
represented as tree entries with `sha: null`; no destructive Git command is used.

## 3. Error taxonomy

Stable codes are added to `SyncErrorCodes` and surfaced as typed
`TransportException` subclasses:

| Code | Meaning | Retry |
|---|---|---|
| `transport_auth` | 401 or non-rate-limit 403 | No |
| `transport_rate_limited` | 403 with rate headers, or 429 | Only after `Retry-After`/reset wait |
| `transport_not_found` | 404 repo/path | No |
| `transport_conflict` | 409, or 422 on ref update | No (caller re-plans) |
| `transport_payload_too_large` | 413, 422 on object creation, or local guard | No |
| `transport_invalid_request` | Bad sha/path/mode/count before I/O | No |
| `transport_network` | socket/client/5xx failure | Yes, except ref PATCH outcome ambiguity |
| `transport_timeout` | timeout while sending/reading | Yes, except ref PATCH outcome ambiguity |
| `transport_malformed_response` | strict JSON/base64/shape failure | No |
| `transport_protocol` | unexpected status or truncated tree | No |

Exception details contain only operation name, status code and numeric/safe
metadata. No response body, token, file path, record content or decrypted bytes
are retained.

## 4. Retry, rate limits and budget

- `RetryPolicy`: 6 retries maximum, exponential `2 s → 5 min` cap, injectable
  clock-free jitter sample and sleep. Deterministic tests use `jitter: 0`.
- Rate headers: `Retry-After` (delta seconds or HTTP date) and
  `X-RateLimit-Reset` are parsed without `dart:io`; `X-RateLimit-Remaining == 0`
  blocks until reset (capped at 5 min).
- `X-RateLimit-Remaining < 100` pauses requests marked `media`; metadata
  requests continue.
- A non-sensitive request budget records counts by operation, status, 304 and
  retry. It is available through `RemoteTransport.requestBudget()` and emitted
  through the injected logger.
- `PATCH /git/refs/heads/main` is never retried after a timeout/5xx: the server
  may have applied it before the response was lost. On such failure the
  transport performs a best-effort `readRef()` and logs `updated`/`unchanged`/
  `unknown` without exposing the sha in a claim.

## 5. Guards (Doc 06 §15)

Enforced before any request: blob ≤50 MB, manifest ≤1 MB, 40 blobs/commit,
500 changed paths/commit, 500 tree entries/commit, 100 MB total blob bytes,
4096-char paths with ≤255-char segments and no traversal, 10 KB commit message.
Limits are constructor-injectable for small-fixture tests.

## 6. Atomicity and rollback

The ref moves only on the final `PATCH`, with `force: false` and the supplied
parent sha. A failure before that call leaves the ref unchanged; orphan blobs,
trees or commits are immutable and are not deleted. A 422 from the ref PATCH is
a typed conflict, and the caller must re-fetch and re-plan (Phase 10/11), never
force-update.

## 7. Test boundary

All Phase 8 tests use `package:http/testing.dart` `MockClient` and small
fixture bytes. There is no real repository designation, no credential, no
network test, no commit and no push. Device tests (airplane mode, slow network,
large commit) remain pending and are not claimed as passed.
