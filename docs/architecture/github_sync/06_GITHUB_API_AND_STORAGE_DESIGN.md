# 06 — GitHub API & Storage Design

> DESIGN ONLY. এই document-এ কোনো HTTP request পাঠানো হয়নি; কোনো repository তৈরি/পরিবর্তন করা হয়নি। সব endpoint/limit নিচে **design reference** হিসেবে লেখা।

---

## 1. GitHub কী এবং কী নয় (এই project-এর জন্য)

| GitHub যা দেয় | GitHub যা দেয় না |
|---|---|
| Versioned object store (git) | Transactional database |
| Atomic multi-file commit (এক commit-এ অনেক path) | Cross-commit atomicity |
| Content-addressed blobs (sha) | Unlimited storage |
| Full history (commit log) | Per-file granular ACL |
| Free public repo | Confidentiality (public = সবার পড়ার যোগ্য) |
| Conditional requests (ETag/304) | Push notification / webhook to app |
| REST + Git Data API | Real-time sync |

**সিদ্ধান্ত:** GitHub = backup + batched two-way sync transport। GitHub = media CDN নয়, unlimited object storage নয়, real-time bus নয়।

---

## 2. Repository layout (actual design)

```text
<repo>/                                  ← public repository (accepted)
  README.md                              ← static, human-readable, non-sensitive
  .gitignore                             ← ignore accidental plaintext exports
  lifeos/
    manifest.json                        ← plaintext structural metadata (Doc 03)
    manifest.lock.json                   ← optional debug (gen → commit sha)
    data/
      money/{index.json.enc, shard-00.json.enc, …}
      tasks/{…}
      notes/{…}
      habits/{…}
      inbox/{…}
      deen_personal/{…}
      collections/{…}
      settings/{…}
    tombstones/{gen}-tombstones.json.enc ← periodic compaction
    media/
      index.json.enc
      ab/cd/abcdef…sha256….enc           ← 2-level prefix sharding
    devices/{deviceTag}.json             ← optional, plaintext minimal
    schema/{format-1.json}               ← public format documentation (no data)
```

Rules:
- `lifeos/` prefix রাখা হয়েছে যাতে ভবিষ্যতে একই repo-তে অন্য content (README, docs) থাকতে পারে এবং `.gitignore`-এ `lifeos/` isolate করা সহজ হয়।
- **সব user data path `.enc` suffix** — ভুল করে কেউ plaintext লেখে কিনা code-review-এ ধরা পড়বে; CI/test-এ `.enc` ছাড়া `lifeos/data/**` বা `lifeos/media/**` থাকলে fail।
- `devices/<deviceTag>.json` optional; এতে শুধু `{deviceTag, platform, appVersion, firstSeenAt, lastSeenAt}` — কোনো name/IP/token নয়।

---

## 3. Branch strategy

| Option | Evaluation |
|---|---|
| Multiple branches per device | ❌ merge hell; ref conflict প্রতিটি device-এ; reader-কে branch merge করতে হবে |
| `main` + PR-based sync | ❌ manual approval, automation নয় |
| **Single branch `main`, linear commits** | ✅ chosen |
| Tag per backup (`backup-2026-11-12`) | ⚠️ optional retention marker, data না |

**Chosen:** একটাই branch (`main`), linear history, প্রতিটি sync = এক commit (batch), parent = সর্বশেষ commit sha।

- Force push **কখনো নয়** (`force:false`)।
- History rewrite নয় — কারণ অন্য device-এর `lastSyncedRev` ভেঙে যাবে।
- Optional: প্রতিদিনের প্রথম commit-এ lightweight tag `lifeos/gen-<N>` (retention/pinning-এর জন্য), কিন্তু tag তৈরি fail হলে sync fail নয়।

---

## 4. API surface যেটা ব্যবহার হবে

| Operation | Endpoint | কেন |
|---|---|---|
| Get ref | `GET /repos/{o}/{r}/git/ref/heads/main` | parent sha, fast-forward check |
| Get commit | `GET /repos/{o}/{r}/git/commits/{sha}` | tree sha, parent verification |
| Get tree (recursive) | `GET /repos/{o}/{r}/git/trees/{sha}?recursive=1` | reconciliation (মাঝে মাঝে, cached) |
| Get blob | `GET /repos/{o}/{r}/git/blobs/{sha}` | shard/media download (base64) |
| Create blob | `POST /repos/{o}/{r}/git/blobs` | shard/media upload |
| Create tree | `POST /repos/{o}/{r}/git/trees` | batch path mapping |
| Create commit | `POST /repos/{o}/{r}/git/commits` | atomic multi-file change |
| Update ref | `PATCH /repos/{o}/{r}/git/refs/heads/main` | fast-forward publish |
| Get contents (metadata) | `GET /repos/{o}/{r}/contents/{path}?ref=main` | manifest ETag / small file |
| Put contents | `PUT /repos/{o}/{r}/contents/{path}` | ⚠️ শুধু ছোট single-file fallback (manifest) |
| Rate limit | `GET /rate_limit` | budget check (unauthenticated too) |
| User identity | `GET /user` | auth validation (Doc 07) |

> **`PUT /contents` primary path নয়।** এর প্রতিটি call এক commit তৈরি করে → batch-এ N commit, non-atomic across files। তাই শুধু `manifest.json` emergency repair-এ fallback।

### 4.1 কেন Git Data API (blobs→tree→commit→ref)

```mermaid
sequenceDiagram
  participant C as Client
  participant G as GitHub
  C->>G: POST /git/blobs × N (parallel, bounded 4)
  G-->>C: blob shas
  C->>G: POST /git/trees {base_tree: parentTree, tree:[{path,sha,mode}]}
  G-->>C: tree sha
  C->>G: POST /git/commits {message, tree, parents:[parentCommit]}
  G-->>C: commit sha
  C->>G: PATCH /git/refs/heads/main {sha: commit, force:false}
  alt fast-forward ok
    G-->>C: ref updated
  else not fast-forward (another device won)
    G-->>C: 422
    C->>C: pull → merge → retry (Doc 04 Flow 9)
  end
```

এক commit-এ সব shard/index/manifest একসাথে → device-এর দৃষ্টিতে **atomic snapshot**। মাঝপথে ব্যর্থ হলে ref বদলায় না → পুরনো consistent state।

---

## 5. Atomicity — সত্যিকার সীমা

| Claim | Reality |
|---|---|
| "Multi-file commit atomic" | ✅ commit object immutable; ref update একক pointer swap |
| "Commit তৈরি = data safe" | ✅ tree/blob immutable |
| "Ref update fail হলে কিছু হয়নি" | ✅ (orphan objects GC হবে) |
| "দুই device একসাথে commit করতে পারবে" | ❌ একজন ref update-এ হারে (422) |
| "Manifest ও shard একসাথে দেখা যাবে" | ✅ এক commit-এ থাকলে |
| "Blob upload ও ref update atomic" | ⚠️ blob আগেই থাকে (orphan), কিন্তু ref না বদলালে reader কিছু দেখে না |
| "History rewrite ছাড়া correction" | ✅ নতুন commit দিয়ে fix |

**Consequence:** প্রতিটি sync-এ manifest + যত shard বদলেছে সব **এক commit**-এ যেতে হবে। এজন্য batch plan আগে সম্পূর্ণ calculate হয়, তারপর upload।

---

## 6. Concurrency & optimistic locking

- Client সবসময় `GET ref` দিয়ে `parentSha` জানে।
- Commit creation-এ `parents:[parentSha]`।
- Ref PATCH `force:false`; parent mismatch হলে GitHub 422 (`Update is not a fast forward`)।
- 422 পেলে: re-fetch manifest → merge (Doc 05) → নতুন commit।
- **Retry limit:** 3 conflict-retry; তারপর `blocked(conflict_open)` + user notice।

কেন `If-Match` নয়: GitHub refs API ETag-ভিত্তিক conditional update সমর্থন করে না; fast-forward check-ই কার্যকর guard।

---

## 7. Rate limits & budget

| Bucket | Authenticated PAT / OAuth | Note |
|---|---|---|
| Primary REST | 5,000 req/hour | per token; `GET /rate_limit` দিয়ে যাচাই |
| Secondary | burst/concurrency limits | 403 + `Retry-After` সম্ভব |
| Search API | 30 req/min | ব্যবহার হবে না |
| Conditional 304 | primary limit-এ গোনা হয় না | manifest polling-এর জন্য গুরুত্বপূর্ণ |
| Raw media (`media.githubusercontent.com`) | আলাদা bucket নয় | large blob alternative |

### 7.1 Request budget per sync (typical)

| Step | Requests |
|---|---|
| ref + manifest (+304) | 2 |
| index fetch (changed modules only) | 1–3 |
| shard download (changed) | 1–10 |
| blob upload (batched shards) | 1–10 |
| tree + commit + ref | 3 |
| verification manifest | 1 |
| **মোট** | **~10–30** |

5,000/hour বাজেটে ~150+ sync/hour নিরাপদ। কিন্তু **concurrency** সীমিত (নিচে)।

### 7.2 Throttle policy

- এমনকি ছোট sync-ও সর্বোচ্চ `1 commit / 20 s` (debounce + min interval)।
- 403/429 → `Retry-After` বা `X-RateLimit-Reset` respect; exponential backoff + jitter।
- `X-RateLimit-Remaining < 100` হলে low-priority (media) কাজ pause, শুধু metadata sync।

---

## 8. Payload limits (design-এ hard-coded guard)

| Limit | Value | Design response |
|---|---|---|
| Contents API JSON file read | ~1 MB | manifest ছোট রাখা (Doc 03 §3.3) |
| Contents API raw (Accept header) | up to 100 MB | ব্যবহার হবে না (blob API preferable) |
| Git blob single object | 100 MB | media hard cap; এর বেশি = reject / external provider |
| Git tree creation payload | entry count ও total size limit (docs: 100k entries / ~7 MB) | batch commit ≤ 500 path change; tree entry শুধু changed path (`base_tree` reuse) |
| Commit message | sensible limit (~10 KB) — generic text | no data leak |
| File path | ≤ 4096 char, path segment limits | content-addressed media path ছোট |
| Repo size | recommended < 5 GB | media policy + external provider threshold |
| Push size | commit pack limit ~2 GB | batch limit অনেক ছোট রাখা হয় |

> **Tree payload কৌশল:** `base_tree` = parent tree sha; `tree` array-তে শুধু **changed** path। ফলে 500 change-ও কয়েক KB JSON।

---

## 9. Retry & error semantics

| HTTP | Error class | Action |
|---|---|---|
| 401 | `AuthError` | token refresh (device flow) বা re-auth prompt; retry নয় |
| 403 + rate limit | `RateLimitError` | wait until reset (cap), resume queue |
| 403 + secondary | `RateLimitError` | `Retry-After` + jitter, backoff |
| 404 (repo/path) | `NotFoundError` | repo re-bind prompt; shard missing → manifest reconcile |
| 409 | `ConflictError` | re-fetch, merge, retry |
| 422 (ref not FF) | `ConflictError` | pull→merge→retry |
| 413 / 422 (payload) | `PayloadTooLargeError` | shard split (bump shardEpoch) বা record reject + user notice |
| 429 | `RateLimitError` | backoff |
| 5xx | `NetworkError(retryable)` | exponential backoff (2s→5m, jitter, max 6 tries) |
| timeout / socket | `NetworkError` | idempotent retry |
| 304 | success (no body) | no-op |

**Retry বন্ধ করার শর্ত:** 401/403-scope, 404-repo, schema mismatch, privacy violation, integrity mismatch (decrypt fail)। Integrity fail-এ শুধু re-download একবার, তারপর abort।

---

## 10. Media upload strategy

### 10.1 Content-addressed layout

```text
lifeos/media/<first2>/<next2>/<sha256>.enc
```
- 256×256 prefix bucket → এক directory-তে হাজার হাজার file নয় (git tree entry limit ও clone performance)।
- একই content দুইবার upload হলে path same → কোন change নেই (tree diff-এ absent)।

### 10.2 Suitability matrix

| Media type | Typical size | GitHub suitability | Policy |
|---|---|---|---|
| Compressed cover image | 20–300 KB | ✅ good | direct |
| Note image | 0.5–5 MB | ✅ acceptable | direct, batched |
| Voice memo | 0.2–5 MB | ✅ acceptable | direct |
| Podcast/long audio | 10–50 MB | ⚠️ risky | direct with cap, else external |
| Short video | 5–50 MB | ⚠️ risky | direct with cap |
| Long video | 100 MB–2 GB | ❌ unsuitable | external object storage |
| Screenshot | 0.1–2 MB | ✅ | direct |
| Attachments (docs) | 0.1–20 MB | ⚠️ cap | direct ≤ 50 MB |

**Hard rules:**
- `maxBlobBytes` = 50 MB (configurable down)। এর বেশি → `defer-external` (queue + UI warning)।
- এক commit-এ media bytes ≤ 100 MB **এবং** ≤ 20 blob।
- Media upload **আলাদা commit** (data commit-এর সাথে মিশিয়ে বিশাল commit নয়), কিন্তু manifest-এ media index pinned → data+media consistency দুই commit-এর মাঝে সাময়িক অসম্পূর্ণ হতে পারে; তাই media commit **আগে**, data/manifest commit **পরে**।

### 10.3 Git LFS evaluation

| Aspect | LFS | Verdict |
|---|---|---|
| Large file support | ✅ 2 GB/file (plan limits) | উন্নত |
| Free quota | storage + bandwidth সীমিত (plan-dependent) | দ্রুত শেষ |
| Client support | git-lfs binary/protocol দরকার | Dart-এ বিশুদ্ধ HTTP দিয়ে LFS batch API সম্ভব, কিন্তু জটিল |
| Public repo | LFS objects billable ও bandwidth count | ❌ personal backup-এ ব্যয় unpredictability |
| Encryption | LFS pointer + local encryption | সম্ভব, কিন্তু pointer file semantics যোগ করে |
| Restore | pointer resolve + download | বেশি step |

**সিদ্ধান্ত:** Git LFS **প্রাথমিক পথ নয়**। কারণ (a) bandwidth quota, (b) Dart client complexity, (c) এই design-এর `.enc` content-addressed blob ইতিমধ্যে dedupe করে। LFS ভবিষ্যতে একটি `RemoteTransport` adapter হিসেবে বিবেচ্য।

### 10.4 External object storage (recommended for large media)

`RemoteTransport` interface-এর দ্বিতীয় implementation (future):
- S3-compatible / Cloudflare R2 / Backblaze B2।
- Presigned URL দিয়ে direct upload, sha256 key।
- GitHub-এ শুধু media index + pointer (`{"provider":"r2","key":"sha256…"}`)।
- **কোনো secret app-এ নয়**; presign backend (Doc 07 §8)।

---

## 11. Public repository security

### 11.1 ঝুঁকি মডেল

| Asset | Public repo-তে থাকলে |
|---|---|
| Plaintext notes/finance/tasks | ❌ সম্পূর্ণ leak |
| Filenames with titles | ❌ metadata leak |
| Commit messages with record titles | ❌ leak + history-তে স্থায়ী |
| Device name | ⚠️ fingerprinting |
| Tokens/keys | ❌ catastrophic |
| Shard structure/counts | ⚠️ low (generic) |
| Timestamps of activity | ⚠️ behavioural pattern |

### 11.2 নিয়ম

1. **Encryption gate:** encryption key ready না হলে upload path disabled (fail-closed)।
2. **Commit message template (fixed):**
   ```text
   lifeos backup gen <N> | modules:<k> | records:<n> | media:<m>
   ```
   কোনো title, note text, category, amount, filename নয়।
3. **Path names:** শুধু module id + shard id + sha256; user string নয়।
4. **Manifest:** শুধু structural metadata (Doc 03 §3.1)।
5. **Secrets:** `.gitignore`-এ `*.key`, `.env`, `googleai.key`; CI-তে secret scan (ভবিষ্যতে gitleaks)।
6. **History সচেতনতা:** file delete করলেও পুরনো commit-এ থাকে। তাই **প্রথম upload থেকেই** encrypt; পরে "delete করে লুকানো" সম্ভব নয়।
7. **Repo visibility:** public গ্রহণযোগ্য কারণ ciphertext; কিন্তু user কে স্পষ্ট দেখাতে হবে "repo public, content encrypted"।

### 11.3 History-leak mitigation

| Situation | Mitigation |
|---|---|
| ভুলে plaintext upload হয়েছে | সাথে সাথে token revoke, repo delete/private, key rotate, force-push নয় → নতুন repo/backupId; documented incident procedure |
| Metadata leak (title in message) | ভবিষ্যতে message template enforce; history rewrite risky → নতুন repo |
| Key leak | key rotation + সব shard re-encrypt + নতুন commit chain |
| Device tag leak | low risk; tag rotate possible (নতুন deviceTag) |

> **গুরুত্বপূর্ণ:** Git history immutable ধরে নিলে "delete = privacy" ভুল ধারণা। তাই এই architecture-এ plaintext কখনো remote-এ যাবে না — এটাই একমাত্র নির্ভরযোগ্য প্রতিরক্ষা।

---

## 12. Repository bootstrap (future, Phase 7)

Manual (user) অথবা guided:
1. User GitHub-এ empty **private বা public** repo তৈরি করে (design both সমর্থন করে; default পরামর্শ: private)।
2. App repo bind করে: owner/name/branch.
3. App প্রাথমিক `lifeos/manifest.json` + `README.md` commit করে (encryption ready থাকলে)।
4. Branch protection optional: force-push block, deletion block — sync-এ বাধা দেয় না (fast-forward only)।

> Design public repo গ্রহণ করে, কিন্তু **default recommendation private** — কারণ ciphertext হলেও metadata (activity timing, size) leak করে। এটা challenge নয়, risk note।

---

## 13. Multi-repo / multi-account

Single-user, single repo assumed. ভবিষ্যতে:
- `backupId` repo-তে bound।
- একই user-এর দুই repo = দুই independent backup chain (সমর্থিত, কিন্তু sync নয়)।
- Account switch → device registry reset নয়; শুধু auth session বদল, `deviceId` থাকে।

---

## 14. Observability (non-sensitive)

Local log (device-only) events:
```text
sync.start trigger=startup gen=42
remote.manifest 304
upload.plan modules=3 records=18 bytes=412333
upload.commit sha=9f2c… gen=43 ref=main
upload.verify ok
sync.done ms=8210 up=18 down=0 conflicts=0
```
কোনো record content, title, path, token, device name নয়। Log ring buffer (max 500 entries)।

---

## 15. Limits summary table (implementation guard)

| Guard | Value | Enforcement |
|---|---|---|
| `maxRecordBytes` | 1 MB | serializer abort |
| `maxShardBytes` | 4 MB | shard split |
| `maxBlobBytes` (media) | 50 MB | defer-external |
| `maxBlobsPerCommit` | 40 | batch split, multiple commits (media then data) |
| `maxChangesPerCommit` | 500 path | batch split |
| `maxCommitBytes` | 100 MB | batch split |
| `maxTreeEntries` | 500 (per design) | ≤ blob count + manifest |
| `minCommitInterval` | 20 s | coordinator |
| `maxConflictRetries` | 3 | then blocked |
| `maxNetworkRetries` | 6 | backoff cap 5 min |
| `manifestFetchETag` | always | 304 savings |
| `mediaIndexShardThreshold` | 4000 entries | split index |

---

## 16. Open questions (GitHub-specific)

| # | Question | Default |
|---|---|---|
| Q-G1 | Repo public না private? | private recommended; public supported with encryption |
| Q-G2 | Daily tag retention কত দিন? | 14 tags, then delete tag (commit থাকে) |
| Q-G3 | Large media external provider কোনটি? | undecided (R2/B2/S3) — Phase 12 |
| Q-G4 | GitHub Enterprise/self-hosted সমর্থন? | API base URL configurable, untested |
| Q-G5 | Commit signing (GPG/SSH)? | optional, low priority |
| Q-G6 | Branch protection user চালু করলে? | fast-forward commits unaffected |

---

## 17. Acceptance criteria

- [x] Contents vs Git Data API তুলনা ও সিদ্ধান্ত
- [x] Tree/Blob/Commit/Ref ব্যবহার sequence
- [x] Branch strategy ও optimistic concurrency
- [x] Atomicity-র প্রকৃত সীমা
- [x] Rate limit, retry, payload guard
- [x] Media suitability (small ✅, large ❌), LFS মূল্যায়ন, object storage সুপারিশ
- [x] Public repo security + history leak সতর্কতা
- [ ] বাস্তবায়ন — Phase 8
