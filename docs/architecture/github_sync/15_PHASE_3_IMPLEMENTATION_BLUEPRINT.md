# 15 — Phase 3 Implementation Blueprint

> **STATUS: BLUEPRINT ONLY — কোনো implementation নয়।**
> এই document-এ কোনো Dart file তৈরি/পরিবর্তিত হয়নি, কোনো Hive box open/create হয়নি, কোনো migration চালানো হয়নি, কোনো network request যায়নি, কোনো dependency যোগ হয়নি।
>
> **Phase 3 implementation-এর জন্য user-এর explicit approval বাধ্যতামূলক।** এই document সেই approval-এর *scope definition*, চেকলিস্ট নয়।

---

## 0. Scope contract (অলঙ্ঘনীয়)

### 0.1 Phase 3 যা **করবে**

| # | In scope | Deliverable type |
|---|---|---|
| 1 | ৪টি sidecar box-এর schema + namespaced key design | Dart class + documented Map schema |
| 2 | `SyncRepository` — sidecar-only read/write, journal API | Dart class |
| 3 | Write-ahead journal + startup recovery (idempotent) | Dart class + tests |
| 4 | Bounded local queue (persistent, coalescing) | Dart class + tests |
| 5 | Metadata identity **audit** (read-only), report sidecar-এ | Dart class + tests |
| 6 | Feature flag দিয়ে guarded box open | `main.dart`-এ ১ লাইন + helper |
| 7 | Unit/integration tests (Hive temp dir) | test files |

### 0.2 Phase 3 যা **করবে না** (hard exclusion)

| Forbidden in Phase 3 | কেন | কোন phase-এ |
|---|---|---|
| Network / `http` / `dio` / socket | Phase 3 = local foundation only | Phase 8+ |
| GitHub auth, token, secure storage | credential surface শূন্য রাখা | Phase 6 |
| Encryption, KDF, Recovery Key | crypto ভুলভাবে শুরু করা data-loss risk | Phase 7 |
| Serialization / envelope / manifest upload | payload তৈরি হলেই leak risk | Phase 5 |
| Existing user box-এ **কোনো write** | user data authority | Phase 9+ |
| Canonical ID auto-rewrite / remap | Correction 5 = deterministic + recoverable, আলাদা stage | Phase 4 |
| Media path migration / hashing | durable-migration আলাদা phase | Phase 12 |
| `deleteBox`, `box.clear()`, `box.delete()` (user boxes) | destructive | কখনো না |
| UI screen / conflict center / restore wizard | Phase 6/11/14 | পরে |
| নতুন `pubspec.yaml` dependency | Phase 3-এ শূন্য নতুন package | Phase 6/8/15 |
| Android/Gradle config change | O-02 আলাদা approval | আলাদা task |

> **Test rule:** Phase 3-এর কোনো test real device data-তে চলবে না — সব test `Directory.systemTemp`-এর isolated Hive path-এ।

---

## 1. B1 — Existing architecture reuse

### 1.1 Reuse map (exact files)

| Existing artifact | Path | Phase 3-এ কীভাবে | সীমা |
|---|---|---|---|
| Hive bootstrap | `lib/main.dart` L20–L67 | `Hive.initFlutter()` **একবারই** থাকে; এর পরে flag-guarded `await SyncBoxes.openIfEnabled();` — ৩ লাইনের কম insertion | existing 42 `openBox` call-এর ক্রম/নাম/type পরিবর্তন নয়; `CollectionSchema.migrate()` / `TaskManagerSchema.migrate()` untouched |
| Box-open pattern | `lib/features/task_manager/repositories/task_manager_boxes.dart` | **pattern** reuse: `const all`, `if (!Hive.isBoxOpen(name)) await Hive.openBox<dynamic>(name)`, `static Box<dynamic> box(name)` | class copy নয়, নতুন `lib/core/sync/sync_boxes.dart`; existing class untouched |
| Repository style | `lib/features/task_manager/repositories/task_trash_repository.dart` (static box getter, `Map<String,dynamic>` payload, manual `fromMap`) | একই style: adapter-free Map payload, static accessor, `listenable` optional | Phase 3-এ untyped `Box<dynamic>` — **কোনো নতুন `TypeAdapter` নয়** |
| Image store precedent | `lib/features/collection_studio/services/collection_image_store.dart` | শুধু *naming/layout discipline* reference (durable root, hash-named file) | media code Phase 3-এ নেই |
| Hashing | `lib/services/hash.dart` (`Sha256`) | **ছোট input only**: journal `expectedHash` (≤ 64 KB canonical JSON), key names, identity-audit fingerprints | ❌ streaming নয়, ❌ media নয় — পুরো file একবার memory-তে load করে; 1 MB+ input-এ ব্যবহার নিষিদ্ধ |
| UUID | `uuid: 4.6.0` (already direct dep) | `operationId`, `conflictId`, `deviceId` (v4) | নতুন package নয় |
| Settings/flag precedent | `lib/services/ai_settings.dart` (`static bool get onlineEnabled`) | flag **`sync_metadata`-এর ভিতরে** রাখা হবে (`cfg|foundation`), `settings` box-এ নয় | existing `settings` box-এ Phase 3 কোনো key লিখবে না |
| Errors/status style | `lib/services/*.dart`-এর ছোট value class pattern | `sync_status.dart`-এ enum + sealed result | UI coupling নেই |

### 1.2 যেগুলো reuse করা যাবে **না**

| Not reusable | কারণ |
|---|---|
| `CollectionBackupService` | এক module-এর JSON export; sync envelope/manifest নয় — ভিন্ন contract |
| `SharedInbox`, `AiFixStore` | ভিন্ন domain; side effect (monitor/init) আছে |
| `DeviceMonitorService` | OS-level service ≠ sync device registry; শুধু `deviceId` source হিসেবে Phase 4-এ আলোচনা |
| `SyncEngine`, `SyncCoordinator` | Phase 3-এ **তৈরি হবে না**; ভুল করে তৈরি করলে scope creep + duplicate engine |

### 1.3 Duplicate prevention (architecture-level)

```text
একটাই owner: SyncRepository  → sidecar box গুলোর একমাত্র writer
একটাই journal writer: SyncRepository.journal
একটাই queue mutator:  SyncQueue (SyncRepository-এর ভিতরে inject)
Phase 3-এ SyncEngine/SyncCoordinator/Transport/Auth/MediaManager শূন্য (file-ই থাকবে না)
```

Feature flag: `sync_metadata` box-এর `cfg|foundation` key-তে `{enabled: bool, schemaVersion: 1, createdAt}`। flag **না থাকলে** box open হবে না, কিছুই scan হবে না।

---

## 2. B2 — Four sidecar boxes

### 2.0 Common rules (সব box-এর জন্য)

| Rule | Value |
|---|---|
| Hive type | `Box<dynamic>` — **কোনো TypeAdapter নয়** |
| Value type | `Map<String, dynamic>` (Hive natively supports Map/List/primitives) |
| Timestamps | ISO-8601 UTC string (`DateTime.toUtc().toIso8601String()`) — epoch int নয় (Doc 03 §6-এর সাথে সামঞ্জস্য) |
| `schemaVersion` | প্রতি value-তে int, Phase 3 = `1` |
| Unknown fields | preserve (read → mutate → write-back সম্পূর্ণ map) |
| Box-level meta | `meta|schema` = `{schemaVersion: 1, createdAt, appVersion}` |
| Forward incompatibility | value-এর `schemaVersion > 1` ⇒ record **read-only**, `schema_incompatible` অবস্থা; migration attempt নয় |
| Box name | fixed constant, কখনো rename নয় |
| Retention/GC | শুধু sidecar key delete — user box কখনো নয় |

Four box নাম (locked, Doc 02 C3 / Doc 10 Phase 3):

```text
sync_metadata   sync_queue   sync_conflicts   sync_devices
```

---

### 2.1 `sync_metadata` — record ↔ canonical identity ↔ sync state

**Responsibility:** প্রতিটি syncable user record-এর `RecordMeta`; reverse lookup; module shard/checkpoint summary; media index (Phase 12-এ ব্যবহৃত হবে, Phase 3-এ শুধু schema placeholder); journal entries; identity audit report।

**Key strategy** (single box, prefixed keys — extra box নয়):

| Key pattern | Value | Cardinality |
|---|---|---|
| `rec\|<box>\|<canonicalId>` | `RecordMeta` | ১ / record |
| `idx\|<box>\|<canonicalId>` | `{localKey, localKeyType: "int"\|"string"}` | ১ / record |
| `idmap\|<box>\|<hiveKey>` | `{canonicalId, idSource}` | ১ / record |
| `stat\|<box>` | `ModuleMeta` | ১ / box |
| `media\|<sha256>` | `MediaMeta` | ১ / blob (Phase 12 active) |
| `jrn\|<operationId>` | `JournalEntry` | ১ / intent |
| `audit\|identity\|<runId>` | `IdentityAuditReport` | ১ / audit run |
| `cfg\|foundation` | `{enabled, schemaVersion, createdAt}` | ১ |
| `meta\|schema` | `{schemaVersion, createdAt, appVersion}` | ১ |

`canonicalId`-তে `|`, `\n`, surrogate থাকলে key-তে percent-encode — key namespace collision test বাধ্যতামূলক (Doc 10 Phase 3 tests)।

**Value schema — `RecordMeta`** (Doc 02 C8-এর field list-এর Phase 3 subset):

```text
Required:
  canonicalId: String
  box: String                // user box name, e.g. "notes"
  module: String             // logical module id (Phase 5 registry আসবে; Phase 3-এ literal)
  localKey: int|String
  rev: int                   // local monotonic, Phase 3-এ শুধু observed-change counter
  observedAt: String         // ISO-8601 UTC
  contentHash: String        // sha256 hex of canonical JSON (small input rule)
  syncStatus: String         // dirty|queued|uploading|synced|conflict|error|not_synced
  schemaVersion: 1

Optional (Phase 3-এ লেখা হয় না, field reserved):
  createdAt, entityUpdatedAt, deviceId, lastSyncedRev, lastSyncedHash,
  baseHash, versionVector, baseFieldHashes, deleted, deletedAt,
  gcBlocked, lastError, lastSyncedAt, reconcileRunId
```

> Phase 3-এ `deleted`/tombstone write **হয় না** (Phase 9-এ delete detection আসবে)। Field reserved থাকলে Phase 5/9-এ schema break হয় না।

**`ModuleMeta`**: `{box, module, recordCount, lastScanCursor, lastScanAt, scanState, schemaVersion}` — resumable scan-এর anchor।

**Query requirements (Phase 3-এ ব্যবহৃত)**

| Query | Method | Cost |
|---|---|---|
| এক record-এর meta | `get('rec\|box\|id')` | O(1) |
| canonicalId → localKey | `get('idx\|...')` | O(1) |
| localKey → canonicalId | `get('idmap\|...')` | O(1) |
| module-এর সব meta | `keys.where(prefix)` | O(n) keys — value load নেই |
| dirty record-এর তালিকা | `stat`-নয়; Phase 3-এ **index key রাখা হয় না** (overwrite cost) — bounded scan-এ `syncStatus` filter | O(n) কিন্তু slice-বাউন্ডেড |
| journal replay | `keys.where('jrn\|')` | O(journal ≤ 200) |

> **Index নকশা:** dirty-set-এর জন্য আলাদা index Phase 5-এ (`ChangeDetector` আসলে) — Phase 3-এ premature index নয়, কারণ index নিজেই dual-write hazard।

**Serialization:** canonical JSON (sorted keys, UTF-8, no whitespace) → `Sha256`. Map insert order-এর উপর নির্ভর নয়।

**Failure recovery:** value corrupt/parse fail ⇒ key **delete নয়**; `syncStatus=error` + `lastError='metadata_corrupt'` দিয়ে repair copy `rec|...|repair|<ts>`; startup reconcile original user record থেকে পুনর্গঠন করে (record নিজে অক্ষত)।

**Retention:** `rec`/`idx`/`idmap` — record delete + tombstone GC সম্পূর্ণ না হওয়া পর্যন্ত; `stat` — স্থায়ী; `jrn` — §4.6; `audit` — সর্বশেষ ৩ run; `media` — refcount 0 + verified delete (Phase 12)।

---

### 2.2 `sync_queue` — persistent local work queue

**Key strategy:**

| Key | Value | Notes |
|---|---|---|
| `job\|<seq:016d>\|<operationId>` | `QueueJob` | ordered key range scan; `seq` monotonic |
| `dedup\|<dedupKeyHash>` | `{operationId, seq}` | coalescing pointer |
| `stat\|queue` | `{nextSeq, pendingCount, processingCount, lastCompactAt, schemaVersion}` | counter + dashboard |

> `seq` zero-padded ⇒ Hive key-sort = FIFO। দুই box-এ (job+dedup) লেখা cross-box atomic নয় — §4 নিয়মে journal দিয়ে।

**`QueueJob` schema:**

```text
Required:
  operationId: String (uuid v4)
  seq: int
  type: String            // Phase 3: metadataReconcile|journalReplay|queueCompact|identityAudit
  targetBox: String       // sidecar box name only (Phase 3-এ user box নয়)
  canonicalId: String?    // null হলে key-level op
  dedupKey: String
  payloadHash: String     // small-input sha256
  state: String           // pending|processing|retry|failed|completed|cancelled
  attempts: int
  crashCount: int
  createdAt: String
  updatedAt: String
  schemaVersion: 1
Optional:
  notBefore: String       // backoff gate (Phase 3-এ সাধারণত null)
  lastError: String?
  completedAt: String?
  journalOperationId: String?
  batchId: String?
```

---

### 2.3 `sync_conflicts` — conflict entries (schema only in Phase 3)

| Key | Value |
|---|---|
| `cf\|<conflictId>` | `ConflictEntry` |
| `idxopen` | `{conflictIds: [...]}` — bounded ≤ 100 |
| `stat\|conflicts` | `{openCount, lastResolvedAt}` |

```text
ConflictEntry: conflictId, box, canonicalId, localHash, remoteHash,
  baseHash?, class (Doc 05 C1–C14), state(open|resolved|dismissed),
  createdAt, resolvedAt?, resolution?, copyOf?, schemaVersion
```

Phase 3-এ **শুধু box + empty schema + read API** (কোনো conflict তৈরি হবে না — merge Phase 11)। Retention: resolved + 30 দিন, তারপর prune; open কখনো auto-prune নয়।

---

### 2.4 `sync_devices` — device registry (schema only in Phase 3)

| Key | Value |
|---|---|
| `self` | `{deviceId}` pointer (deviceId = uuid v4, first run) |
| `dev\|<deviceId>` | `DeviceRecord` |
| `stat\|devices` | `{activeCount, staleCount, revokedCount, lastGcEpoch}` |

```text
DeviceRecord (Doc 02 C16 subset, Phase 3-এ কেবল self):
  deviceId, deviceTag, deviceName?, platform, appVersion,
  firstSeenAt, lastSeenAt, state(active|stale|revoked|re-enrolled),
  lastManifestGeneration?, tombstoneAckGeneration?,
  lastGcEpochSeen?, enrollEpoch?, schemaVersion
```

Phase 3-এ শুধু **self record** তৈরি হয় (local, network-শূন্য)। `tombstoneAckGeneration`/GC field reserved। Device delete **কখনো নয়** (GC trust history)।

**Correction 1 dependency:** Phase 10/11-এর GC gate এই box-এর `state` + `tombstoneAckGeneration`-এর উপর নির্ভর করে — তাই Phase 3-এ schema field গুলো এখনই reserved রাখা হয় (পরে field যোগ করলে cross-device incompatibility)।

---

### 2.5 Box-level decision table

| Box | Open cost target | Write frequency | Max keys (soft cap) | Compact/prune |
|---|---|---|---|---|
| `sync_metadata` | < 8 ms | প্রতিটি observed change (debounced) | ~ records × 3 | journal/audit prune |
| `sync_queue` | < 4 ms | op add/state change | 5 000 jobs | coalesce + completed > 24 h prune |
| `sync_conflicts` | < 3 ms | বিরল | 100 open | resolved > 30 d prune |
| `sync_devices` | < 3 ms | প্রথম run + sync | < 20 | কোনো prune নেই |

Documented in README-তে যোগ হবে Phase 3 implementation-এর পরে (documentation update, এখন নয়)।

---

## 3. B3 — Metadata repository

`SyncRepository` = sidecar box-গুলোর **একমাত্র** mutator (Doc 02 C3)। Phase 3 API (pseudocode signatures only):

```dart
// read
Future<RecordMeta?> getMeta(String box, String canonicalId);
Future<Map<String, dynamic>?> getIndex(String box, String canonicalId);
Future<String?> resolveCanonicalId(String box, Object hiveKey);
Future<ModuleMeta> getModuleMeta(String box);
Future<List<RecordMeta>> listMeta(String box, {String? cursor, int limit = 500});

// write (journal-wrapped)
Future<void> saveMeta(RecordMeta meta);            // create or replace, rev assert
Future<void> updateMeta(String box, String canonicalId,
    Map<String, dynamic> Function(RecordMeta) mutate, {int? expectedRev});
Future<SyncStatus> updateSyncState(String box, String canonicalId,
    {required SyncStatus from, required SyncStatus to, int? expectedRev});

// reconcile / audit (read-only over user boxes)
Future<ReconcileReport> reconcileMetadata({int batchSize = 500, Duration slice});
Future<MissingMetaReport> detectMissingMetadata({int batchSize = 500});
Future<IdentityAuditReport> validateIdentity({int batchSize = 500});  // NO rewrite
```

### 3.1 Operation contracts

| Operation | Idempotent? | Rule |
|---|---|---|
| `getMeta` | ✅ | কোনো পার্শ্বপ্রতিক্রিয়া নেই |
| `saveMeta` | ✅ | একই `(box, canonicalId, contentHash, rev)` দ্বিতীয়বার লিখলে byte-identical value (no `observedAt` bump) |
| `updateMeta` | ✅ (expectedRev থাকলে CAS-সদৃশ) | `expectedRev` mismatch ⇒ `StaleMetadataError`, overwrite নয় |
| `updateSyncState` | ✅ | শুধু allowlisted transition; একই transition পুনরায় ⇒ no-op (event/queue dup নয়) |
| `reconcileMetadata` | ✅ | cursor-ভিত্তিক; দ্বিতীয় run-এ `changed == 0` |
| `detectMissingMetadata` | ✅ | read-only, report only |
| `validateIdentity` | ✅ | read-only, **কোনো `put` নয়** user box-এ; report sidecar-এ |

### 3.2 Invariants (প্রতিটি write-এ test-যোগ্য)

```text
I-1  প্রতিটি rec|box|id থাকলে idx|box|id থাকবে (একই value version-এ)
I-2  প্রতিটি idx|box|id-এর idmap|box|<localKey> reverse entry থাকবে
I-3  canonicalId কখনো শূন্য নয়, কখনো regenerate নয় (Phase 3-এ)
I-4  rev monotonically non-decreasing (কমতে পারে না)
I-5  syncStatus শুধু allowlisted graph-এ move করে
I-6  sidecar write কখনো user box value mutate করে না
I-7  journal intent ছাড়া multi-key write হয় না
```

`syncStatus` allowlist (Phase 3): `not_synced → dirty → queued → error → dirty` (loop), `synced` reserved (Phase 9+)। `uploading` Phase 3-এ অপ্রাপ্য।

### 3.3 Reconcile algorithm (bounded, resumable)

```text
1. ModuleMeta.lastScanCursor থেকে শুরু (null ⇒ box-এর প্রথম key)
2. প্রতি iteration: সর্বোচ্চ 500 key; প্রতিটি key-এর value hash (small-input rule)
3. meta আছে?  hash সমান → skip;  ভিন্ন → rev+1, syncStatus=dirty (observed change)
   meta নেই?  → RecordMeta তৈরি (rev=1, dirty), idx/idmap যোগ
4. journal: `reconcile|<runId>|<cursor>` intent → batch write → commit
5. প্রতি 500 record বা 50 ms-এ yield (UI jank নয়); cursor persist
6. box শেষ ⇒ lastScanCursor=null, scanState=idle
```

**Full scan-on-launch নিষিদ্ধ**: reconcile শুধু (a) explicit call, (b) unresolved journal থাকলে, (c) Phase 3 flag প্রথমবার enable হওয়ার পর একবার (resumable, background priority)।

### 3.4 `validateIdentity` (Phase 3 = audit only)

Output (`IdentityAuditReport`): `runId, startedAt, finishedAt, boxes[], duplicateIds[], missingIds[], millisIdCount, uuidCount, collisionRisk[], mappingPreview[], schemaVersion`।

- **কোনো record mutate/rename/delete নয়।** duplicate পেলে শুধু report।
- Deterministic preview: owner = earliest valid `createdAt`, tie-break lowest Hive key (Doc 02 C7 rule 3) — শুধু *প্রস্তাব*, লেখা নয়।
- `reconcileRunId` field Phase 3-এ **set হয় না**।

---

## 4. B4 — Journal (crash-safety core)

### 4.1 কেন দরকার

Hive-এ **cross-box atomic transaction নেই** (Doc 01 D12, Doc 02 §7)। তাই "user box write + metadata write" এক atomic operation নয়। Phase 3-এ user box write নেই, কিন্তু *sidecar-এর ভিতরেও* multi-key op (job + dedup + stat) atomically হয় না — তাই একই write-ahead নিয়ম।

### 4.2 `JournalEntry` schema

```text
Required:
  operationId: String (uuid v4)          // idempotency key
  operationType: String                  // metaUpsert|metaDelete|queueEnqueue|queueState|
                                         // queueCompact|identityAudit|schemaInit|reconcileBatch
  targetBox: String                      // sidecar box name
  targetKeys: List<String>               // 1..200; empty = scan-only op
  canonicalRecordId: String?             // null = queue/key-level op
  beforeHashes: Map<String,String>       // key → hash|null
  afterHashes: Map<String,String>        // key → hash|null
  state: String                          // intent|prepared|applied|committed|aborted|failed
  createdAt: String
  updatedAt: String
  attempts: int                          // recovery attempts
  crashCount: int
  completionState: String?               // committed|aborted|failed
  schemaVersion: 1
Optional:
  expectedRev: int?, appliedAt: String?, committedAt: String?,
  lastError: String?, parentOperationId: String?
```

### 4.3 State machine

```mermaid
stateDiagram-v2
  [*] --> intent: beginIntent (journal put)
  intent --> prepared: preconditions hashed/validated
  prepared --> applied: target keys written
  applied --> committed: afterHashes verified
  intent --> aborted: precondition fail / no-op
  prepared --> aborted: write fail (best-effort)
  applied --> failed: hash verify mismatch
  failed --> prepared: retry (attempts++)
  committed --> [*]
  aborted --> [*]
```

Rule:
- `intent` → journal **আগে** লেখা হয়, target write পরে।
- `applied` **শুধু** afterHashes মিললে `committed`; mismatch ⇒ `failed` + `syncStatus=error`।
- `attempts >= 5` ⇒ op `failed` + queue `failed` (silent retry loop নয়)।
- `completed` journal entry immutable (append-only)।

### 4.4 Crash recovery matrix (৬টি বাধ্যতামূলক scenario)

| # | Scenario | Detection | Recovery (idempotent) | Data loss? |
|---|---|---|---|---|
| R1 | **Record saved, metadata missing** | user record আছে, `rec|...` নেই (bounded scan) | observed-change metadata তৈরি (`dirty`), upload **নয়** | না |
| R2 | **Metadata saved, queue missing** | `rec.observedAt`-এর পরে `queue`-এ job নেই; `stat|queue.nextSeq` gap | `dedup|...` pointer দেখে job reconstruct; pointer-ও না থাকলে নতুন `metadataReconcile` job | না |
| R3 | **Journal interrupted** (`intent`/`prepared`/`applied`) | startup-এ `state ∈ {intent, prepared, applied}` | `beforeHashes` vs actual: সব before ⇒ abort (target অক্ষত); সব after ⇒ commit; mixed ⇒ per-key replay (write missing after-value), তারপর verify | না (journal-এ hash আছে, payload নেই) |
| R4 | **Duplicate operation** (double enqueue/crash-resume) | `journal.operationId` already `committed` বা `dedup` pointer একই payloadHash | second call = **no-op**, existing result ফেরত | না |
| R5 | **Partial write** (কিছু key গেছে, কিছু যায়নি) | afterHashes-এর subset present | missing keys পুনরায় write; extra/stale key থাকলে delete **নয়**, `aborted` journal + `error` status | না |
| R6 | **App restart mid-op** | journal `applied` কিন্তু process মরে গেছে | R3 path; `crashCount++`; ৩ বার একই op-এ crash ⇒ `failed` + UI-তে report (infinite loop blocked) | না |

> **সৎ সীমা:** journal নিজেও single-box Hive write; journal write-এর মাঝখানে crash হলে Hive নিজের box-recovery-এর উপর নির্ভর (Hive append-only log)। Phase 3 এই guarantee-এর বাইরে কিছু দাবি করে না — "exactly-once" নয়, **"at-least-once + idempotent"**।

### 4.5 Recovery entry point

```text
SyncRepository.recoverOnStartup()
  1. journal scan (max 200 entries; committed > 200 হলে fail-safe prune)
  2. প্রতিটি non-terminal entry → §4.4 matrix
  3. queue-এ যেসব job `processing` state-এ আছে → `retry` (crashCount++)
  4. dedup pointer orphan (target job নেই) → pointer delete (orphan, safe)
  5. report: {recovered, aborted, failed, skipped}
  6. `stat|queue` counters recompute (counter drift correction)
```

`recoverOnStartup` double-call safe (দ্বিতীয়বার `{recovered:0}`)।

### 4.6 Journal retention

| Entry state | Retention |
|---|---|
| `committed` | 7 দিন বা সর্বশেষ 200 entry (যেটা আগে) |
| `aborted` | 24 ঘণ্টা |
| `failed` | user/engineering resolution পর্যন্ত (auto-prune নয়) |
| `intent`/`prepared`/`applied` | startup recovery না হওয়া পর্যন্ত (কখনো prune নয়) |

Prune শুধু `SyncRepository` করে, startup recovery-এর পরে।

---

## 5. B5 — Local queue

### 5.1 States & transitions

```mermaid
stateDiagram-v2
  [*] --> pending: enqueue
  pending --> processing: claim (single worker)
  processing --> completed: success
  processing --> retry: transient (local IO/lock)
  processing --> failed: attempts >= max || permanent
  retry --> pending: notBefore elapsed
  pending --> cancelled: user/flag off (only not-yet-processing)
  processing --> pending: crash recovery (crashCount++)
  completed --> [*]
  failed --> [*]
  cancelled --> [*]
```

| State | Terminal? | Upload-eligible? (ভবিষ্যৎ) |
|---|---|---|
| `pending` | না | হ্যাঁ |
| `processing` | না | না (double-send guard) |
| `retry` | না | হ্যাঁ (notBefore-এর পরে) |
| `failed` | হ্যাঁ (manual retry) | না |
| `completed` | হ্যাঁ | না |
| `cancelled` | হ্যাঁ | না |

### 5.2 Deduplication key

```text
dedupKey = "<type>|<targetBox>|<canonicalId ?? '*'>|<payloadHash>"
```

Coalescing rules:

| Situation | Action |
|---|---|
| একই `dedupKey`, `pending` | নতুন job নয়; existing `updatedAt` refresh |
| একই `dedupKey`, `processing` | নতুন job নয়; `_rerunRequested` equivalent flag (job-এ `rerunRequested: true`) |
| একই record, **ভিন্ন** payloadHash | পুরনো `pending` job cancel + নতুন job (latest-state wins); `processing` হলে নতুন job `pending`-এ (serial) |
| একই record, delete op পরে upsert | সব pending cancel, শুধু delete রাখা (Phase 9+) |
| `completed` job | dedup key **প্রতিস্থাপনযোগ্য** (completed prune-এর পর key মুক্ত) |

### 5.3 Retry policy

| Parameter | Phase 3 value | Future (network) |
|---|---|---|
| base delay | 2 s | 2 s |
| multiplier | 2× | 2× + jitter ±20% |
| cap | 5 min | 15 min (`Retry-After` override) |
| max attempts | 5 | 8 |
| crash retry | 3 | 3 |

Phase 3-এ retry trigger শুধু local (`file_lock`, `box_closed`, `corrupt_value`) — network error নেই।

### 5.4 Ordering

- FIFO by `seq` (zero-padded key)।
- **Per-record serialization:** একই `canonicalId`-এর job একসাথে processing নয় (single worker-এ স্বয়ংক্রিয়, তবে test-এ explicit)।
- Cross-record ordering guarantee **নেই** (Doc 02 C14-এর সাথে সামঞ্জস্যপূর্ণ)।
- Batch: `seq` range scan ≤ 50 jobs/iteration, প্রতিটি job-এর পরে `stat` counter update একবার (per-job write নয় → write amplification কমানো)।

### 5.5 Bounded behavior

| Limit | Value | Overflow policy |
|---|---|---|
| max active jobs | 5 000 | enqueue fail-fast `QueueFullError` (silent drop **নয়**) + `syncStatus=error` |
| max jobs/record | 8 | coalescing-এ থাকবে; অতিক্রম হলে সবচেয়ে পুরনো pending cancel |
| max payload hash size | 64 KB | reject (`PayloadTooLargeError`) |
| DB growth soft cap | 5 MB | compaction: completed > 24 h prune, cancelled > 1 h prune |
| single job runtime | 30 s soft | abort + `retry` (attempts++) |

Priority (Phase 3): `journalReplay` > `metadataReconcile` > `identityAudit` > `queueCompact` (numeric `priority` field)।

### 5.6 Queue crash recovery

| Crash point | Leftover | Recovery |
|---|---|---|
| job put-এর আগে | কিছুই নেই | caller retry → নতুন job (dedup key একই হলে একই operationId পুনরায় ব্যবহার) |
| job put, dedup pointer না | `job` আছে, pointer নেই | startup: orphan job detect ⇒ pointer reconstruct |
| dedup pointer, job না | pointer orphan | pointer delete (safe, §4.5) |
| processing-এ crash | `processing` stuck | `state=pending`, `crashCount++`, `attempts++` |
| completed কিন্তু stat counter stale | `stat` drift | startup recompute counters |

**No network:** Phase 3 queue-এর কোনো job external I/O করে না; সব job `targetBox` sidecar।

---

## 6. B6 — Canonical ID reconciliation (Phase 3-এ শুধু prerequisite)

### 6.1 Phase 3 যা করবে

```text
✅ প্রতিটি syncable box-এর id inventory (bounded scan)
✅ duplicate/missing id report (IdentityAuditReport)
✅ millis-ID collision risk-এর তালিকা (notes, expenses, habits, inbox,
   nova_history, clipboard, prices, shopping_list, inventory; qr_history id-less)
✅ deterministic owner *প্রস্তাব* (createdAt → lowest key)
✅ sidecar-এ report persist (audit|identity|<runId>)
✅ user-এর জন্য machine-readable + human-readable summary
```

### 6.2 Phase 3 যা করবে **না**

```text
❌ কোনো record-এর id বদলানো
❌ নতুন UUID assign
❌ reconciliation set তৈরি/apply (notes_media, note_meta, notes_versions, ai_trees,
   task_profiles, task_covers, task_versions)
❌ pre-snapshot ছাড়া কোনো remap
❌ foreign reference rewrite (Task.parentId, relatedTaskIds, collection links)
❌ Hive auto-key পরিবর্তন
```

### 6.3 Future approved stage (Phase 4) — prerequisite checklist

Phase 4 শুরু করার আগে বাধ্যতামূলক:

| # | Prerequisite | Owner |
|---|---|---|
| 1 | IdentityAuditReport পর্যালোচনা (duplicate set-এর সংখ্যা/আকার) | user |
| 2 | Reconciliation set enumeration freeze (কোন box কোন box-এর সাথে remap) | design |
| 3 | Pre-snapshot mechanism (Doc 09 §6.2) বাস্তবায়িত | Phase 4 |
| 4 | Journal-based resume/rollback (Doc 09 §4.3) | Phase 4 |
| 5 | Idempotency proof: `reconcileRunId` দ্বিতীয় run-এ 0 change | Phase 4 test |
| 6 | Explicit user approval (typed confirmation) | user |

### 6.4 Determinism rule (future-proofing)

```text
owner(canonicalId) = min by (createdAt valid ASC, localKey ASC)
collision group-এর প্রতিটি non-owner: নতুন uuid v4 + reconciledFrom=<old id>
Hive key অপরিবর্তিত; sidecar idmap নতুন id ধরে
একই input-এ একই output — random/timestamp-নির্ভর নয়
```

---

## 7. B7 — Performance (low-end Android)

### 7.1 Budgets

| Metric | Target | Measurement |
|---|---|---|
| Cold start delta (flag off) | **0 ms** (কোনো import-time work নেই) | `Stopwatch` in `main()` (debug only) |
| Cold start delta (flag on, boxes empty) | ≤ 20 ms | 4 box open |
| Box open | ≤ 8 ms each | debug log |
| Reconcile throughput | ≥ 300 records/s (small JSON) | benchmark test |
| UI frame impact | 0 dropped frame (16 ms) — 50 ms slices | integration test |
| Peak memory | ≤ 8 MB sidecar working set (৫০k record-এ) | DevTools |
| Sidecar disk | ≤ 5 MB / 10k records | file size check |
| Write amplification | ≤ 3 Hive puts / observed change | instrumented test |

### 7.2 Rules

| Rule | Implementation constraint |
|---|---|
| **Lazy open** | flag check first; boxes শুধু flag on হলে open |
| **No full scan on launch** | reconcile explicit/`journal`-driven |
| **No full media hashing** | Phase 3-এ media touch শূন্য |
| **Bounded iteration** | `limit=500`, `Duration(milliseconds: 50)` slice, `await Future.delayed(Duration.zero)` yield |
| **No `box.values` bulk read** | `keys` + `get(key)` selective |
| **Batched writes** | `putAll` ≤ 200 entries/chunk |
| **No per-record counter write** | `stat` update প্রতি batch-এ একবার |
| **No `box.watch()` in Phase 3** | watcher Phase 5 (`ChangeDetector`) |
| **No duplicate `Hive.initFlutter()`** | এক call site |
| **No `toJson` of full user box** | per-record only, 64 KB cap |
| **Compaction threshold-based** | 5 MB / 5 000 jobs, সময়ভিত্তিক নয় |

### 7.3 Low-end guard

```text
if (Runtime RAM < 3 GB)  → reconcile chunk 250, journal cap 100
jank-free guarantee: প্রতিটি sidecar write awaited, কিন্তু scan loop yield করে
battery: Phase 3-এ কোনো timer/isolate/background isolate নেই
```

---

## 8. B8 — Security (Phase 3 boundary)

| Requirement | Phase 3 stance | Verification |
|---|---|---|
| No token storage | কোনো auth code/token/secure-storage import নেই | `grep -r "secure_storage\|token\|Authorization" lib/core/sync` = 0 |
| No encryption implementation | crypto import নেই (hash.dart-ও শুধু integrity) | import audit |
| No sensitive content in logs | log-এ শুধু `box`, `canonicalId` (truncated/hashed), `operationId`, counts | log review + test grep |
| No plaintext personal backup | Phase 3-এ কোনো file export/backup তৈরি হয় না | file-write audit |
| No network | `http`, `dio`, `HttpClient`, `Socket` import শূন্য | static check |
| No Android backup change | manifest/Gradle untouched | `git diff` |
| Journal payload-free | journal-এ hash + key + metadata, record value নয় | schema review |
| Data at rest honesty | sidecar Hive = app-এর মতোই plaintext; Phase 3 **নিরাপত্তা উন্নতি দাবি করে না** | doc statement |
| Device ID | uuid v4; log-এ `deviceTag = sha256(id)[0..8]` | test |

Additional: sidecar value-তে user payload কপি নিষিদ্ধ (metadata = reference, content নয়)। `contentHash` থেকে content reconstruct করা যায় না — hash শুধু integrity।

---

## 9. B9 — Acceptance criteria (measurable)

### 9.1 Non-regression (hard gates)

| # | Criterion | Method | Pass |
|---|---|---|---|
| A1 | Existing 42 box + 5 adapter untouched | `git diff lib/main.dart` = শুধু guarded ৩ লাইন insertion + import | ✅ |
| A2 | Existing 32 test files pass | `flutter test` | 100% |
| A3 | No new dependency | `git diff pubspec.yaml` | empty |
| A4 | No user-box write | code review + test asserting `Hive.box('notes').length` unchanged after all APIs | ✅ |
| A5 | Flag off ⇒ box তৈরি হয় না | test: flag absent → `Hive.isBoxOpen('sync_metadata') == false` | ✅ |
| A6 | No network API | static grep (`http`, `dio`, `Socket`, `HttpClient`) | 0 hits |
| A7 | No destructive call | grep `deleteBox`, `.clear(`, `.delete(` (user boxes) | 0 hits |
| A8 | Startup delta (flag on) | Stopwatch, 5 runs, low-end device | p95 ≤ 20 ms |
| A9 | No full scan on launch | instrumentation: `reconcileMetadata` call count on cold start = 0 | ✅ |

### 9.2 Functional

| # | Criterion | Test |
|---|---|---|
| B1 | 4 box schema + `meta|schema` v1 | `sync_repository_test` |
| B2 | Key namespace collision (`id` = `a|b\nc`) | key-encoding test |
| B3 | `saveMeta` idempotent (byte-identical) | double-save compare |
| B4 | `updateMeta` CAS mismatch ⇒ `StaleMetadataError` | test |
| B5 | `reconcileMetadata` second run `changed==0` | idempotency test |
| B6 | `detectMissingMetadata` creates nothing | length assert |
| B7 | `validateIdentity` mutates nothing | hash-before/after of all boxes |
| B8 | Queue dedup: 100 same-key enqueues ⇒ 1 job | test |
| B9 | Queue bounded: 5 001 ⇒ `QueueFullError` | test |
| B10 | Queue FIFO order preserved | seq test |
| B11 | Journal: each of R1–R6 simulated | `journal_recovery_test` |
| B12 | `recoverOnStartup` double-call no-op | test |
| B13 | Processing job after crash ⇒ pending, crashCount++ | test |
| B14 | Journal prune respects caps | test |
| B15 | Flag on/off toggle without data loss | test |

### 9.3 Device tests (manual, low-end)

| # | Test | Pass |
|---|---|---|
| C1 | First enable → background audit completes, UI unaffected | scroll 60 fps |
| C2 | Enable → kill app during reconcile → relaunch → resume, no duplicate meta | ✅ |
| C3 | Disable flag → boxes not opened; app normal | ✅ |
| C4 | 10k records: reconcile ≤ 60 s, memory ≤ 8 MB | ✅ |
| C5 | Storage full mid-write → error surfaced, no corruption | ✅ |

### 9.4 Exit criteria

```text
সব A, B pass + C1–C5 pass + user explicit approval ⇒ Phase 3 "done"
এর একটাও fail ⇒ Phase 3 incomplete; Phase 4 শুরু নিষিদ্ধ
```

---

## 10. B10 — Rollback

### 10.1 Rollback levels

| Level | Trigger | Action | User data risk |
|---|---|---|---|
| **L1 — Feature disable** (default) | bug/suspicion | `cfg|foundation.enabled=false`; box আর open হয় না | শূন্য |
| **L2 — Code revert** | release-এ সমস্যা | Phase 3 files revert + `main.dart` insertion revert; sidecar box disk-এ থাকে | শূন্য (কেউ পড়ে না) |
| **L3 — Sidecar reset** (rare, explicit) | sidecar corrupt/অবিশ্বস্ত | 4 box **rename** করে archive (delete নয়) → নতুন খালি box | শূন্য (user box untouched) |
| **L4 — Full app downgrade** | critical | পুরনো APK install; extra box উপেক্ষিত | শূন্য |

### 10.2 Rollback guarantees

| Guarantee | How |
|---|---|
| User data অক্ষত | Phase 3 user box-এ **লেখেই না** ⇒ rollback-এ user data reconcile করার দরকার নেই |
| No `deleteBox` | sidecar delete কখনো না; unopened box inert |
| No schema migration of user data | Phase 3-এ কোনো `Hive.registerAdapter`/box upgrade নেই |
| Journal replay-যোগ্য নয় এমন কিছু নেই | committed journal শুধু audit trail |
| Re-enable safe | L1-এর পরে L1 undo ⇒ startup recovery আবার idempotent চলে |

### 10.3 Rollback procedure (future implementation-এর জন্য)

```text
1. flag off (runtime) → verify: 4 box unopened, app normal
2. backup 4 sidecar box files (copy, not move) — optional, forensic
3. code revert → `flutter test` (existing suite)
4. verify: pubspec unchanged, main.dart-এ শুধু pre-Phase-3 লাইন
5. user box checksum before/after identical
6. report
```

**নিষিদ্ধ:** `git reset --hard`, `git clean`, `deleteBox`, sidecar `clear()`, user box-এ "repair" write।

---

## 11. Expected file changes (Phase 3 implementation-এ, এখন নয়)

```text
NEW  lib/core/sync/sync_boxes.dart          (4 box names + guarded open)
NEW  lib/core/sync/sync_models.dart         (RecordMeta, QueueJob, JournalEntry, ConflictEntry,
                                             DeviceRecord, ModuleMeta, reports — Map codecs)
NEW  lib/core/sync/sync_status.dart         (enums + errors + SyncResult)
NEW  lib/core/sync/sync_repository.dart     (sidecar CRUD + journal API + reconcile + audit)
NEW  lib/core/sync/queue/sync_queue.dart    (bounded queue, coalescing)
NEW  lib/core/sync/identity/identity_audit.dart (read-only audit; Phase 3)
MOD  lib/main.dart                          (import + guarded openCall, ≤ 3 lines)
NEW  test/core/sync/sync_repository_test.dart
NEW  test/core/sync/sync_queue_test.dart
NEW  test/core/sync/journal_recovery_test.dart
NEW  test/core/sync/identity_audit_test.dart
```

**এর বাইরে কোনো file নয়।** বিশেষভাবে: `lib/models/*`, `*.g.dart`, `lib/screens/*`, `android/*`, `pubspec.yaml`, `test/features/*` untouched।

---

## 12. Traceability (design → blueprint)

| Design source | Blueprint section |
|---|---|
| Doc 02 §2 C3 (SyncRepository) | B2, B3 |
| Doc 02 §2 C14 (SyncQueue) | B5 |
| Doc 02 §7 failure matrix | B4.4 |
| Doc 02 C8/C11 (RecordMeta) | B2.1 |
| Doc 02 C16 (DeviceRecord) | B2.4 |
| Doc 03 §4.1 (causal fields) | B2.1 reserved fields |
| Doc 05 §9 (ID reconciliation) | B6 |
| Doc 10 Phase 3 (scope/tests/acceptance/rollback) | §0, §9, §10 |
| Doc 11 (test matrices) | §9 |
| Doc 12 ADR-008 (device trust) | B2.4 |
| Doc 14 O-01…O-04 | B8 (unchanged, open) |

---

## 13. Open decisions requiring user input **before** Phase 3 starts

| # | Question | Proposed default |
|---|---|---|
| P3-Q1 | Feature flag default (on/off) | **off**; user explicit enable |
| P3-Q2 | First-enable audit: automatic background না manual button | manual (data-safe default) |
| P3-Q3 | Reconcile chunk size (low-end 250 vs 500) | adaptive (RAM-ভিত্তিক) |
| P3-Q4 | Journal retention 7 দিন vs 200 entry | যেটা আগে |
| P3-Q5 | `sync_devices` self-record-এ deviceName/ appVersion রাখা | হ্যাঁ (non-sensitive), fallback `unknown` |

---

**Blueprint শেষ। এখানে থামুন — implementation নয়।**
