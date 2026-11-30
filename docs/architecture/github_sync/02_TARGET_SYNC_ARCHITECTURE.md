# 02 — Target Sync Architecture

> DESIGN ONLY. এই document-এ কোনো code নেই যা execute করা যাবে; শুধু future implementation-এর architecture।
>
> Approved constraints যা এই design মেনে চলে:
> 1. Sidecar Hive boxes — existing boxes/adapters অপরিবর্তিত।
> 2. Embedded `id` = canonical ID; Hive auto-key কখনো remote identity নয়।
> 3. শুধু explicitly saved Inbox sync; clipboard + `deen_settings.lat/lng` exclude।
> 4. Notes media durable storage-এ verified migration।
> 5. PAT (dev) / OAuth Device Flow (app) / backend exchange (production) — pluggable `GitHubAuthProvider`।

---

## 1. Design principles

1. **Local-first, sync-optional.** প্রতিটি user action আগে local Hive-এ commit; sync কখনো UI path-এ block করবে না।
2. **One engine, one transport.** GitHub একটি `RemoteTransport` implementation; ভবিষ্যতে object-storage provider একই interface-এ যুক্ত হতে পারবে।
3. **Data is truth, metadata is derived.** sidecar metadata হারালে/desync হলে actual Hive data থেকে rebuild করা যাবে (tombstone ছাড়া)।
4. **Hash-based change detection.** timestamp-এর অনুপস্থিতি সত্ত্বেও content hash দিয়ে "বদলেছে কি" নির্ধারণ।
5. **Allowlist serialization.** কোন field যাবে তা explicit; "সব field minus কিছু" নয় — ভুলে secret leak হওয়ার সুযোগ কম।
6. **Idempotent by canonical ID + content hash.** একই operation দুইবার চালালেও same result।
7. **Crash-safe staging.** remote apply আগে stage → verify → apply → journal; মাঝপথে crash হলে resume/rollback।
8. **Bounded memory.** shard-by-shard serialize/upload; পুরো DB একসাথে memory-তে নয়।
9. **Fail closed on privacy/encryption.** policy violation বা encryption failure = abort, কখনো plaintext fallback নয়।
10. **No destructive defaults.** restore/edit conflict কোনোটাতেই silent overwrite/delete নয়।

11. **Causality over clocks.** version vector + common-ancestor hash দিয়ে sequential/concurrent নির্ধারণ; wall-clock timestamp কখনো একমাত্র ordering নয়।
12. **Device trust is explicit.** প্রতিটি device `active/stale/revoked/re-enrolled` state-এ থাকে; tombstone GC কেবল তখনই নিরাপদ যখন কোনো stale device ফিরে এসে পুরনো data push করতে পারবে না।

---

## 2. Logical component map

| # | Logical component | Proposed unit (future) | Responsibility | Reuse from current code |
|---|---|---|---|---|
| C1 | **Sync Coordinator** | `core/sync/sync_coordinator.dart` | single entry point; triggers (startup/resume/change/manual/connectivity); single-flight lock; exposes status stream | নতুন |
| C2 | **Sync Engine** | `core/sync/sync_engine.dart` | cycle orchestration: scan → stage upload → commit → pull → merge → finalize | নতুন |
| C3 | **Sync Repository** | `core/sync/sync_repository.dart` | সব Hive access abstraction: metadata/queue/conflicts/devices + read-only user-box scans; journal | Hive patterns (`CollectionStore`) |
| C4 | **GitHub Transport Provider** | `core/sync/transport/github_transport.dart` + `remote_transport.dart` interface | manifest/blob/tree/commit/ref operations, retry, rate-limit, conditional requests | `dart:io HttpClient` pattern (`content_repository.dart`) |
| C5 | **GitHub Auth Provider** | `core/sync/auth/github_auth_provider.dart` + `pat/device_flow/backend` impls | credential acquisition/refresh/revoke; token never logged | নতুন |
| C6 | **Snapshot Serializer** | `core/sync/serialization/backup_serializer.dart` + `module_registry.dart` + `modules/*.dart` | per-module to/from envelope; sharding; schema version; privacy allowlist | `TaskBackupService` / `CollectionBackupService` shapes |
| C7 | **Record Identity Resolver** | `core/sync/identity/identity_resolver.dart` | canonical id discovery, millis→UUID reconciliation, duplicate handling, `box|customKey` mapping | `Uuid` package |
| C8 | **Metadata Repository** | `core/sync/sync_repository.dart` (section) | per-record envelope (rev/hash/status/lastSynced), tombstones, indexes | নতুন |
| C9 | **Change Detector** | `core/sync/change_detector.dart` | box watchers + startup diff + debounce; hash compare; suppress during apply | Hive `box.watch()` |
| C10 | **Conflict Resolver** | `core/sync/conflict/conflict_resolver.dart` | classify (fast-forward / merge / conflict), field merge, conflict copies | নতুন |
| C11 | **Tombstone Manager** | `core/sync/change_detector.dart` + metadata section (folded) | delete interception, tombstone lifecycle, resurrection guard, GC | `TaskTrashRepository` precedent |
| C12 | **Media Manager** | `core/sync/media/media_manager.dart` + `media_index.dart` | durable paths, hash, refcount, migration, upload/download queue | `CollectionImageStore`, `TaskCoverStore`, `NoteMedia.kt` |
| C13 | **Restore Manager** | `core/sync/restore/restore_manager.dart` | preview, safety snapshot, staged apply, rollback, report | নতুন |
| C14 | **Sync Queue** | `core/sync/queue/sync_queue.dart` + `sync_queue` box | persistent jobs, coalescing, retry/backoff, ordering | নতুন |
| C15 | **Integrity Validator** | `core/sync/integrity/integrity_validator.dart` | hashes, manifest consistency, schema compat, decrypt verify | `crypto`/new crypto dep |
| C16 | **Device Registry** | `core/sync/sync_repository.dart` (devices section) + `sync_devices` box | device id/name, `state` (active/stale/revoked/re-enrolled), `enrollEpoch`, ack/gc generations, revoked/re-enrolled timestamps | `SharedPreferences` pattern (new storage) |
| C17 | **Encryption Service** | `core/sync/security/encryption_service.dart` | AES-256-GCM encrypt/decrypt, key wrap/unwrap, recovery key, rotation | নতুন |

**Consolidation decisions (avoid over-abstraction):**
- Tombstone Manager আলাদা class নয় — `ChangeDetector` + `SyncRepository` metadata API-তে থাকবে।
- Metadata Repository আলাদা class নয় — `SyncRepository`-এর namespaced section।
- Snapshot Serializer এক class নয় — registry + module serializer-গুলো।
- Device Registry আলাদা service নয় — repository + box।
- মোট proposed Dart files ≈ 20–24; নতুন box ৪টি।

---

## 3. Layered architecture

```mermaid
flowchart TB
  subgraph UI["UI / Settings"]
    U1["Settings > Cloud & Backup > GitHub Sync"]
    U2["Conflict Center"]
    U3["Restore Wizard"]
  end

  subgraph CORE["Sync Core (new)"]
    CO["SyncCoordinator"]
    EN["SyncEngine"]
    CD["ChangeDetector / Tombstones"]
    Q["SyncQueue"]
    REP["SyncRepository"]
    ID["IdentityResolver"]
    SER["BackupSerializer + ModuleRegistry"]
    PRIV["PrivacyPolicy (allowlist)"]
    CR["ConflictResolver"]
    INT["IntegrityValidator"]
    RM["RestoreManager"]
    MM["MediaManager"]
  end

  subgraph SEC["Security"]
    ENC["EncryptionService"]
    AUTH["GitHubAuthProvider"]
  end

  subgraph NET["Transport"]
    TR["GitHubTransport (RemoteTransport)"]
  end

  subgraph LOCAL["Local storage (existing)"]
    HB["42 Hive boxes (untouched)"]
    SM["sync_metadata"]
    SQ["sync_queue"]
    SC["sync_conflicts"]
    SD["sync_devices"]
    FS["Durable media dir"]
  end

  GH["GitHub repository (manifest + data + media)"]

  U1 --> CO
  U2 --> CR
  U3 --> RM
  CO --> EN
  EN --> CD
  EN --> Q
  EN --> REP
  EN --> ID
  EN --> SER
  SER --> PRIV
  EN --> CR
  EN --> INT
  EN --> RM
  EN --> MM
  SER --> ENC
  MM --> ENC
  ENC --> TR
  AUTH --> TR
  TR --> GH
  REP --> HB
  REP --> SM
  Q --> SQ
  CR --> SC
  REP --> SD
  MM --> FS
  CD --> HB
```

### 3.1 Trust boundaries

```mermaid
flowchart LR
  DEV["Device A (plaintext local)"] -->|"serialize + privacy filter"| ENC["AES-256-GCM"]
  ENC -->|"ciphertext only"| GH["Public GitHub repo"]
  GH -->|"ciphertext"| DEC["decrypt on Device B"]
  DEC --> B["Device B (plaintext local)"]
  AUTH["GitHub token (Keystore)"] --> GH
  KEY["Master key (Keystore / passphrase / recovery key)"] --> ENC
```

- GitHub token = **repo access** only; data confidentiality token-এর উপর নির্ভর করে না।
- Public repo-তে plaintext personal data কখনো যাবে না (Phase 7 encryption gate ব্যতীত upload disabled)।

### 3.2 Device trust & tombstone lifecycle (Correction 1)

```mermaid
stateDiagram-v2
  [*] --> Active: first registration
  Active --> Stale: no sync > activeWindow\n(or generation gap too large)
  Active --> Revoked: user removes device
  Stale --> ReEnrolled: full reconciliation + user confirm
  Revoked --> ReEnrolled: re-enrollment (active-device approval\nor passphrase + recovery key)
  ReEnrolled --> Active: normal sync
  Stale --> Revoked: user removes device
```

Tombstone GC gate — **সব** শর্ত পূরণ না হলে GC হবে না:

```mermaid
flowchart TD
  A["Tombstone age >= retention"] --> B{"any device in state=stale?"}
  B -- "yes" --> X["GC blocked (gcBlocked=true)"]
  B -- "no" --> C{"all active devices\nackGeneration >= tombstoneGeneration?"}
  C -- "no" --> X
  C -- "yes" --> D{"revoked devices cannot\nre-enter without re-enrollment?"}
  D -- "no" --> X
  D -- "yes" --> E["Write encrypted tombstone archive snapshot\n+ pin in manifest"]
  E --> F["GC tombstones; gcEpoch++\nminRetainedGeneration = gen"]
  F --> G["GC committed (single batched commit)"]
```

**কেন retention একা যথেষ্ট নয়:** 180 দিন offline একটি device ফিরে এলে তার `lastSyncedHash`-ভিত্তিক upload পুরনো deleted record পুনরায় তৈরি করতে পারে। তাই stale device-এর অস্তিত্ব থাকলে retention কখনো GC authorize করে না; stale device-কে প্রথমে reconciliation gate পার হতে হবে।

**Stale device-এর ফেরার শর্ত (reconciliation gate):**

1. Manifest-এ `gcEpoch`/`minRetainedGeneration` তুলনা — device পিছিয়ে থাকলে `reconciliationRequired`।
2. Local state-এর encrypted safety snapshot।
3. Full module index + tombstone archive download (GC হয়েছে এমন record-এর জন্য)।
4. প্রতিটি local-only record যাচাই: tombstone archive-এ delete পাওয়া গেলে **upload নয়** — conflict copy বা local "recovered items" hold-এ যায় (user confirm)।
5. সব module reconcile শেষ হলে `state=re-enrolled`, নতুন `enrollEpoch`, `tombstoneAckGeneration` সেট → তারপরই upload অনুমোদিত।

**যা এখনো guarantee করা যায় না (documented):** tombstone archive নষ্ট/অনুপস্থিত + stale device ফিরে এলে delete প্রমাণ করা অসম্ভব হতে পারে; সেক্ষেত্রে silent resurrection নয়, বরং conflict copy + user notice (Document 05 §6.4)।

---

## 4. Component contracts

### C1 — SyncCoordinator

| Aspect | Design |
|---|---|
| Input | triggers: `appStartup`, `appResume`, `localChange(debounced)`, `connectivityRegained`, `manualSync`, `scheduled`, `restoreRequested`, `pause` |
| Output | `Stream<SyncStatus>` (`idle/running/uploading/downloading/merging/error/blocked`), `SyncResult{uploaded, downloaded, conflicts, media, bytes, duration, error}` |
| Depends on | SyncEngine, auth state, settings (autoUpload/autoDownload), device registry |
| Error handling | engine error → categorized; auth error → `blocked(authRequired)`; never throws to UI; status stream carries error |
| Concurrency | single-flight; second trigger coalesces into one follow-up run; per-module lock inside engine |
| Reuse | নতুন (কোনো existing coordinator নেই) |

শর্ত: auto-upload/auto-download toggle off হলে coordinator upload/download step skip করবে, কিন্তু metadata scan চালু থাকবে (pending count UI-র জন্য)।

### C2 — SyncEngine

Cycle (high level):

```text
1 authCheck       → valid credential? else blocked
2 pullManifest    → ETag/If-None-Match; parse+verify (encrypted)
3 detectLocal     → dirty/tombstone/identity issues from metadata + journal
4 detectRemote    → manifest rev/hash diff per module shard
5 resolve         → fast-forward / merge / conflict (ConflictResolver)
6 stageLocal      → apply remote changes into staging + journal
7 commitLocal     → apply staged changes (suppress watcher), update metadata, verify hashes
8 stageUpload     → serialize dirty records into shards (bounded)
9 upload          → blobs → tree → commit → ref (single atomic commit)
10 verifyUpload   → re-read manifest/commit; only then mark synced
11 finalize       → queue compaction, conflict notifications, status
```

| Aspect | Design |
|---|---|
| Input | SyncPlan (from coordinator) |
| Output | SyncResult + updated manifest checkpoint |
| Depends on | C3–C16 |
| Error handling | step-scoped; upload failure ⇒ metadata unmarked; local apply failure ⇒ rollback stage from journal; pull failure ⇒ local untouched |
| Reuse | নতুন |

### C3 — SyncRepository

- Owns all reads/writes of `sync_metadata`, `sync_queue`, `sync_conflicts`, `sync_devices`.
- Provides read-only iteration over user boxes by key ranges (no full value load).
- Provides journal API: `beginIntent`, `commitIntent`, `abortIntent`, `recoverOnStartup`.
- Never writes user boxes except through `RecordWriter` used by apply/merge (with watcher suppression).

Metadata key namespaces (single box, prefixed keys — avoids extra boxes):

```text
rec|<box>|<canonicalId>     → RecordMeta
idx|<box>|<canonicalId>     → localHiveKey (fast lookup)
idmap|<box>|<hiveKey>       → canonicalId (reverse lookup, esp. qr_history)
stat|<box>                  → module shard/checkpoint summary
media|<sha256>              → MediaMeta
jrn|<uuid>                  → JournalEntry (intent)
```

### C4 — GitHubTransport (`RemoteTransport` interface)

| Method | Purpose |
|---|---|
| `getManifest(etag?)` | fetch `manifest.json` (+304) |
| `getBlob(path)` / `getBlobStream(path)` | shard/media read |
| `listTree(ref)` | optional reconciliation |
| `commitBatch(parentSha, changes[])` | atomic multi-file commit (blobs→tree→commit→updateRef) |
| `getRef(branch)` | parent sha / optimistic concurrency |
| `rateLimitState()` | remaining/reset |

Error categories: `AuthError`, `RateLimitError(retryAfter)`, `NetworkError(retryable)`, `ConflictError(remoteChanged)`, `PayloadTooLargeError`, `IntegrityError`, `NotFoundError`।
GitHub specifics Document 06-এ।

### C5 — GitHubAuthProvider

```text
abstract GitHubAuthProvider {
  Future<AuthSession?> current();
  Future<AuthSession> connect(AuthMode mode);
  Future<AuthSession> ensureFresh();
  Future<void> disconnect();
  Stream<AuthState> changes;
}
```

Implementations: `PatAuthProvider` (dev only, secret typed/loaded from secure storage), `DeviceFlowAuthProvider` (OAuth device flow), `BackendExchangeAuthProvider` (production). Engine শুধু interface জানে → mechanism swap-এ engine rewrite নেই।

### C6 — BackupSerializer + ModuleRegistry

- `ModuleDescriptor { id, boxes[], keyStrategy, serializer, mergePolicy, privacyPolicy, shardBy }`
- Modules: `money`, `tasks`, `notes`, `habits`, `inbox`, `deen_personal`, `collections`, `settings` (+ internal `sync_meta` নয়)।
- Record envelope (see Document 03) serialize/deserialize; unknown fields preserve (forward compat)।
- Sharding: per module by record count/size; deterministic by canonical id hash → same record always same shard (avoids cross-shard churn)।

### C7 — IdentityResolver

- Scan pass: for each syncable box, build `id → [hiveKey]` (full scan; bounded batch 500 records, resumable via `scanCursor`).
- Rules:
  1. non-empty unique `id` (UUID বা millis) → canonical, **unchanged**; কখনো regenerate নয়। `idSource = uuid|legacy-millis`।
  2. missing id (`qr_history`) → content-derived synthetic id persist `idmap` (sidecar only); Hive key ব্যবহার নয়।
  3. duplicate id → deterministic owner: earliest valid `createdAt`, tie-break lowest Hive key; বাকিগুলো নতুন UUID v4 + `reconciledFrom`; কোনো record delete নয়।
  4. cross-device same-id/different-record → remote index-এর `idOwner` + `firstSeenGeneration` owner ঠিক করে; local ভিন্ন record নতুন UUID + conflict copy।
  5. সম্পর্কযুক্ত record একসাথে remap হয় (reconciliation set): `notes_media`, `note_meta`, `notes_versions`, `ai_trees`, `task_profiles`, `task_covers`, `task_versions`; child payload owner ও নতুন id উভয়ের জন্য copy হয়, যাতে কোনো relationship ভাঙে না।
  6. foreign reference (`Task.parentId`, `relatedTaskIds`, collection links) owner-এর দিকেই থাকে; ambiguous হলে conflict notice, silent rewrite নয়।
- **Pre-snapshot:** reconciliation-এর আগে encrypted safety snapshot (Document 09 §6.2 format) — interrupted remap থেকে rollback সম্ভব।
- **Idempotent:** `reconcileRunId` + persisted mapping; দ্বিতীয় scan-এ কোনো পরিবর্তন নেই।
- **Interrupted reconciliation:** প্রতিটি remap set journal-ভুক্ত; startup-এ incomplete run resume/rollback (Document 09 §4.3)।
- Cross-device: remote record matched by canonical id only; local Hive key = `idx` lookup।

### C8/C11 — Metadata & Tombstones

RecordMeta fields:

```text
canonicalId, box, module, localKey, localRev, deviceId,
createdAt, entityUpdatedAt?, observedAt, lastSyncedRev, lastSyncedHash,
contentHash, baseHash, versionVector{deviceTag→seq}, baseFieldHashes{field→hash},
deleted, deletedAt?, gcBlocked?, syncStatus(dirty|queued|uploading|synced|conflict|error),
lastError?, lastSyncedAt?, schemaVersion, reconcileRunId?
```

- `rev` = local monotonic counter (per record) incremented on every detected change; **কখনো একা cross-device ordering নয়**।
- `versionVector` = per-device causal counter (Correction 3)। sequential/concurrent নির্ধারণ `vv` dominance + `baseHash`/`parentHash` common-ancestor দিয়ে হয় (Document 05 §2)।
- `baseFieldHashes` = শেষ successful sync-এ mergeable field-গুলোর hash (ছোট allowlist: reversible booleans, tag/date sets) — 3-way merge-এর base, পুরো record copy নয়।
- Tombstone: `deleted=true, rev+1, deletedAt`, payload stripped except `{id, box, rev, vv, deviceId, deletedAt}`.
- **GC eligibility (Correction 1):** retention (default 180 days) কেবল একটি শর্ত, যথেষ্ট নয়। সব শর্ত একসাথে সত্য হতে হবে:
  1. `tombstoneAge >= retention` AND
  2. কোনো `stale` device নেই AND
  3. প্রতিটি `active` device-এর `tombstoneAckGeneration >= tombstoneGeneration` AND
  4. revoked device-গুলো re-enrollment gate ছাড়া ফিরতে পারবে না AND
  5. GC-এর আগে encrypted tombstone archive snapshot তৈরি ও pinned।
- **GC blocked হলে** `gcBlocked=true` + UI-তে কারণ দেখানো হয়; কোনো forced GC নেই।
- GC-এর পর `gcEpoch` increment; `minRetainedGeneration` manifest-এ pinned; নিচের generation-এর device কেবল full reconciliation-এর পরে upload করতে পারবে।

### C9 — ChangeDetector

- `box.watch()` per syncable box → event(added/updated/deleted) → key → debounce (default 3 s) → hash value (skip if `suppressWatcher` counter > 0)।
- Startup: reconcile journal; compare `contentHash` vs `lastSyncedHash`; missing metadata → create (observed change, not necessarily upload if identical to remote)।
- Hash: canonical JSON encoding → SHA-256 (streaming for media)।
- Coalescing: একই record-এর multiple events → one queue job।
- Deletion detection requires pre-delete snapshot: Hive delete event value নেই, তাই:
  - Option A (chosen): tombstone metadata already exists for synced records → event deleted + metadata present ⇒ tombstone।
  - Option B: unsynced record delete ⇒ metadata absent ⇒ শুধু index cleanup।
  - Edge: metadata লিখার আগেই delete (crash) ⇒ record কখনো remote-এ যায়নি ধরে নেওয়া safe।

### C10 — ConflictResolver

- Input: local envelope+payload, remote envelope+payload, module merge policy, causal metadata (`versionVector`, `baseHash`, `baseFieldHashes`)।
- Output: `Merged`, `ConflictCopy`, `NeedsUser`, `FastForward`, `RemoteWins` (শুধু policy-অনুমোদিত append-only ক্ষেত্রে)।
- Merge policies: `threeWayScalar`, `eventState`, `threeWaySet`, `sessionUnion`, `keyUnion`, `replaceWhole`, `manualOnly`; base না থাকলে auto-merge নয় (Document 05 §4)।
- Field-level merge শুধু allowlisted fields/modules-এ (Document 05)।
- সবক্ষেত্রে data preserve; conflict copy = new canonical id + `conflictOf` marker in sidecar/notes field (UI-facing).

### C12 — MediaManager

- Durable root: `<docs>/lifeos_media/` (নতুন; existing `collection_studio/`, `task_manager/`, `files/lifeos_media` অপরিবর্তিত)।
- Local media index in `sync_metadata` (`media|<sha256>`), refs discovered during serialization।
- Upload: content-addressed (sha256) → no duplicates; incremental only missing hashes।
- Migration state machine Document 08-এ।

### C13 — RestoreManager

- `preview(manifest, modules, mode)` → counts + conflicts + schema warnings (local data untouched)।
- `apply(plan)` → safety snapshot → staged writes + journal → verify → report; `rollback(restoreId)`.
- Restore কখনো auto-delete local-only data করে না unless user explicitly opts into "mirror remote"।

### C14 — SyncQueue

Job types: `recordUpsert`, `recordDelete`, `mediaUpload`, `mediaDownload`, `mediaMigrate`, `manifestRefresh`, `restoreApply`।
Ordering: per-record FIFO by `(canonicalId, seq)`; cross-record no ordering guarantee; commit batching allowed।
Bounded: max jobs (e.g., 5000) with compaction (coalesce same record), persistence after each mutation।

### C15 — IntegrityValidator

- ciphertext sha256 (transport), plaintext sha256 (payload), manifest counts, schema version, encryption keyId, decrypt tag validation, JSON shape validation।

### C16 — DeviceRegistry

```text
deviceId (uuid v4, first run, stored in sync_devices + Keystore-backed secure store),
deviceTag (sha256(deviceId)[0..8]),
deviceName, platform, appVersion, firstSeenAt, lastSeenAt,
lastManifestGeneration, lastSyncAt, tombstoneAckGeneration,
lastGcEpochSeen, state(active|stale|revoked|re-enrolled),
enrollEpoch, revokedAt?, revokedReason?, reEnrolledAt?, trustNote?
```

Device states (Correction 1):

| State | Meaning | Upload allowed? | Transition |
|---|---|---|---|
| `active` | `lastSeenAt` within `activeWindow` (default 30 d) **এবং** `lastManifestGeneration` within `activeGenWindow` (default 200) | ✅ | inactivity → `stale`; user action → `revoked` |
| `stale` | registered কিন্তু window-এর বাইরে | ❌ | full reconciliation + user confirm → `re-enrolled`; user action → `revoked` |
| `revoked` | user explicitly removed (lost/replaced device) | ❌ | re-enrollment (active device approval বা passphrase+RK) → `re-enrolled` |
| `re-enrolled` | reconciliation সম্পূর্ণ, নতুন `enrollEpoch` | ✅ | normal operation → `active` |

- Device id কখনো Hive key/ID-তে ব্যবহার হবে না; শুধু attribution/merge tie-break।
- `stale`/`revoked` device কোনো অবস্থাতেই পুরনো `lastSyncedHash`-এর ভিত্তিতে upload করতে পারবে না — reconcile gate বাধ্যতামূলক (Document 04 Flow 16)।
- `revoked` state UI-তে স্পষ্ট; revoke করলে সেই device-এর tombstone ack আর GC-তে গোনা হয় না (সে আর ফিরবে না ধরে নেওয়া হয়), কিন্তু সে re-enroll করলে নতুন epoch-এ full reconciliation ছাড়া কিছুই push করতে পারবে না।

---

## 5. Target file layout (future phases, not created now)

```text
lib/core/sync/
  sync_coordinator.dart
  sync_engine.dart
  sync_repository.dart
  sync_models.dart
  sync_status.dart
  change_detector.dart
  module_registry.dart
  privacy_policy.dart
  serialization/
    backup_serializer.dart
    record_envelope.dart
    modules/{money,tasks,notes,habits,inbox,deen,collections,settings}.dart
  identity/identity_resolver.dart
  conflict/conflict_resolver.dart
  integrity/integrity_validator.dart
  queue/sync_queue.dart
  media/{media_manager,media_index,media_migrator}.dart
  restore/restore_manager.dart
  security/{encryption_service,key_store,recovery_key}.dart
  transport/{remote_transport,github_transport,github_models}.dart
  auth/{github_auth_provider,pat_auth_provider,device_flow_auth_provider,backend_exchange_auth_provider}.dart
  ui/{sync_settings_screen,conflict_center_screen,restore_wizard}.dart   (Phase 6/11/14 UI)
```

> `lib/core/` এখন নেই; নতুন directory future phase-এ তৈরি হবে। Existing `lib/features/*` untouched।

---

## 6. State machine

```mermaid
stateDiagram-v2
  [*] --> Idle
  Idle --> Scanning: trigger
  Scanning --> Blocked: auth missing
  Scanning --> Pulling: manifest needed
  Pulling --> Merging: remote changes
  Pulling --> Uploading: no remote changes
  Merging --> StagingLocal: plan ready
  StagingLocal --> Uploading: applied
  Uploading --> Verifying: commit ok
  Uploading --> Retrying: network/rate limit
  Verifying --> Done: remote confirmed
  Verifying --> Retrying: mismatch
  Retrying --> Uploading: backoff elapsed
  Retrying --> Blocked: max attempts / auth
  Merging --> Blocked: unresolved conflict policy
  Blocked --> Idle: user action
  Done --> Idle
  Scanning --> Idle: nothing to do
```

---

## 7. Failure & recovery matrix

| Failure point | State after crash | Recovery on next start |
|---|---|---|
| Main record written, metadata not | record newer than metadata | journal intent → recompute hash/rev (observed change) |
| Metadata written, record not | metadata ahead | verify actual value hash; mismatch → mark dirty, no upload of phantom state |
| Queue job written, upload not | job pending | resume job; idempotent by canonical id/hash |
| Upload committed, ack lost | remote ahead, local `uploading` | manifest/refetch: if remote hash == local hash → mark synced |
| Download staged, apply partial | journal present | rollback stage or re-apply from staged file (hash-verified) |
| Apply done, metadata not | metadata stale | startup reconcile by hash |
| Media copy done, ref not updated | duplicate file, old ref valid | journal → verify → update ref or delete new copy |
| Ref updated, old not deleted | orphan old file | media GC scan (refcount=0) later, never before verify |
| Delete tombstone written, upload not | tombstone queued | retry; record already gone locally (expected) |
| Crash during restore | journal + safety snapshot | resume or one-tap rollback |

**Hive cross-box atomicity:** কোনো multi-box transaction নেই। তাই প্রতিটি mutating operation-এর আগে `jrn|<uuid>` intent (target box/key/expected hash/op) লেখা হয়, mutate করার পরে `commitIntent`। Startup-এ unresolved intent = reconcile candidate। Intent নিজেই idempotent।

---

## 8. Concurrency model

- Single `SyncEngine` instance; `_running` guard + `_rerunRequested` flag।
- Per-record apply lock (দুই module একই record touch করলে serial)।
- Watcher suppression counter during remote apply/merge/restore (Step 7)।
- UI writes কখনো block হয় না; queue append O(1) হালকা।
- Isolate ব্যবহার: serialization/hash/encryption of large shards & media (Phase 8+)।

---

## 9. Error taxonomy (UI-facing)

| Code | Meaning | Retry | User action |
|---|---|---|---|
| `auth_required` | token absent/expired/revoked | না | Connect GitHub |
| `auth_scope_missing` | insufficient permission | না | Reconnect with repo scope |
| `network_offline` | no connectivity | হ্যাঁ (auto) | — |
| `rate_limited` | GitHub 403/429 + reset | হ্যাঁ (scheduled) | Wait / reduce batch |
| `remote_changed` | ref moved during commit | হ্যাঁ (rebase) | — |
| `schema_incompatible` | backup newer than app | না | Update app |
| `encryption_key_invalid` | wrong passphrase/key | না | Enter correct key |
| `integrity_failed` | hash mismatch | হ্যাঁ (re-download) | Retry / report |
| `privacy_violation` | forbidden field in payload | না | Bug — blocked upload |
| `conflict_open` | unresolved conflicts | না | Conflict Center |
| `storage_full` | device storage | হ্যাঁ (after free space) | Free storage |
| `restore_failed` | partial apply | — | Rollback |

---

## 10. What existing components are reused

| Existing | Used by | How |
|---|---|---|
| Hive boxes (read-only) | SyncRepository/Serializers | `box.keys` + `box.get`, watchers |
| `CollectionSchema`/`TaskManagerSchema` style | sync schema versioning | same pattern, separate meta box |
| `TaskTrashRepository` | tombstone UX | restore/delete-forever concepts |
| `CollectionBackupService`/`TaskBackupService` | serializer field mapping | reference, not called |
| `CollectionImageStore`/`TaskCoverStore` | media manager | directory conventions, copy logic |
| `NoteMedia.kt` output dir | media index | voice files stay in place |
| `DeenStore` aggregates | deen serializers | read via public APIs |
| `content_repository.dart` HTTP style | GitHub transport | only as low-level reference |
| `AuthProvider` (new) | engine | interface only |

**Not reused:** app-lock auth (device-local), AI keys (never uploaded), content repository (public data), device events SQLite (device-local)।

---

## 11. Non-goals (explicit)

- Real-time collaboration / presence।
- Server-side merge or GitHub Actions processing।
- E2E sync of downloaded public Quran/Hadith content।
- Sync of OS clipboard buffer, notification/event telemetry, app-lock pins, AI keys।
- Multi-user shared repositories (single-user design)।
- iOS/desktop scheduling guarantees (Android-first; architecture platform-agnostic, but scheduling platform-specific)।
- GitHub as a database with transactional guarantees — এটা eventual-consistency backup/sync, strict OLTP নয়।
