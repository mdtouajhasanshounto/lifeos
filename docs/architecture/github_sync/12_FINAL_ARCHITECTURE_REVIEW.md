# 12 — Final Architecture Review

> DESIGN ONLY — Phase 2-এর সমাপ্তি document। কোনো code, Hive box, migration বা GitHub operation এই phase-এ হয়নি।

---

## A. Executive Summary

LifeOS-এর জন্য proposed system হলো একটি **local-first, single-engine, GitHub-transported backup ও two-way sync architecture**।

সহজ ভাষায়:

1. **আপনার ফোনই সত্য।** প্রতিটি note/task/expense আগের মতোই Hive-এ সেভ হয়। Sync কখনো UI আটকে রাখে না, কখনো local data-র জন্য অপেক্ষা করে না।
2. **Sync আলাদা বই রাখে।** চারটি নতুন sidecar box (`sync_metadata`, `sync_queue`, `sync_conflicts`, `sync_devices`) মনে রাখে কোন record কখন বদলেছে, কোনটা remote-এ গেছে, কোনটা conflict-এ আছে। পুরনো ৪২টি box বা তাদের adapter **ছোঁয়া হয় না**।
3. **পরিচয় = ভেতরের `id`।** Hive-এর auto number শুধু ওই ফোনের জন্য; অন্য ফোনে একই note-এর number আলাদা হবে। তাই sync সর্বদা ভেতরের `id` (canonical ID) দিয়ে মেলায়। যেখানে `id` নেই বা duplicate, সেখানে একবার UUID mapping তৈরি হয় — প্রতিবার নয়।
4. **GitHub শুধু পরিবহন।** প্রতিটি file AES-256-GCM দিয়ে encrypt হয়ে যায়, তাই public repo হলেও ভেতরের কথা কেউ পড়তে পারে না। GitHub token শুধু repo-তে ঢোকার চাবি; data পড়ার চাবি আলাদা (passphrase + recovery key)।
5. **Conflict-এ কিছু হারায় না।** একই জিনিস দুই ফোনে বদলালে অনুমান করে একটা মুছে ফেলা হয় না — দুটোই রাখা হয় ("conflicted copy"), তারপর আপনি ঠিক করেন।
6. **Delete ফিরে আসে না।** Delete একটি "tombstone" রেখে যায়; retention পার হলেও stale device থাকলে, active device-এর ack বাকি থাকলে, বা pre-GC archive তৈরি না হলে সেটা মোছে না — সব trust শর্ত একসাথে পূরণ হতে হবে।
7. **ভাঙলে ফিরে আসার পথ আছে।** প্রতিটি restore-এর আগে preview + encrypted snapshot + journal; মাঝপথে crash হলে rollback।

**Numerically:** 42 box → 8 logical module; 4 নতুন sidecar box; ~20–24 নতুন Dart file; 3 নতুন dependency (secure storage, crypto, connectivity — পর্যায়ক্রমে); ১৬টি sync flow; 14টি data-safety guarantee-এর 11টি সম্পূর্ণ, 3টি partial (#4, #5, #9) (নিচে §G)।

---

## B. Architecture Decision Record (ADR)

### ADR-001 — Sidecar Hive boxes (existing boxes unchanged)

**Decision:** Sync state চারটি নতুন box-এ; existing 42 box/5 adapter অপরিবর্তিত।

**Followed how:**
- `sync_metadata` — namespaced keys: `rec|`, `idx|`, `idmap|`, `stat|`, `media|`, `jrn|` (এক box-এ ছয় namespace, অতিরিক্ত box নয়)।
- `sync_queue` — persistent job list (bounded 5000, coalesced)।
- `sync_conflicts` — open/resolved conflict entries।
- `sync_devices` — device registry (active/stale/revoked/re-enrolled), ack ও `gcEpoch` state।
- কোনো existing model-এ field যোগ হয়নি (Phase 11-এ শুধু map-based value-তে additive key, model/adapter নয়)।
- Cross-box atomicity নেই বলে **write-ahead journal** (`jrn|<uuid>`) + startup hash reconciliation (Doc 02 §7)।

**Consequence:** migration ছাড়াই sync যোগ করা যায়; uninstall/flag-off-এ sidecar মুছে দিলে user data অক্ষত।

---

### ADR-002 — Embedded `id` = canonical ID

**Decision:** cross-device identity শুধু embedded `id`; Hive auto-key কখনো নয়।

**Followed how:**
- `IdentityResolver` (Doc 02 §C7): unique id অপরিবর্তিত; missing → synthetic (content-hash ভিত্তিক); duplicate → primary + নতুন UUID (`reconciledFrom`); millis id → `legacy-millis` flag, regenerate নয়।
- দুই device-এর ভিন্ন Hive key একই logical record বোঝায় `idx|box|id → localHiveKey` ম্যাপিং দিয়ে; remote shard-এ Hive key কখনো যায় না।
- Reconciliation **idempotent**: persist হওয়ার পর দ্বিতীয় scan-এ পরিবর্তন নেই।

**Consequence:** duplicate/missing id-র জন্য one-time cost, কিন্তু কোনো record merge/delete নয়।

---

### ADR-003 — Clipboard ও location privacy

**Decision:** শুধু explicitly saved Inbox sync; raw clipboard/history/monitoring state ও `deen_settings.lat/lng` বাদ।

**Followed how:**
- `inbox` module filter: `processed == true` **এবং** explicit save marker।
- Hard exclude: `clipboard` box, `settings.last_clipboard_text`, `note_meta._vault.pin`, `deen_settings.lat/lng/location_name`, `content_data`, `content_meta`।
- তিন স্তরের enforcement: allowlist serializer → forbidden-key guard → golden privacy tests (upload abort on violation)।
- Location restore কখনো silent নয়; opt-in flag + confirmation।

**Consequence:** কিছু user data ইচ্ছাকৃতভাবে sync-এর বাইরে; এটা documented behaviour, bug নয়।

---

### ADR-004 — Notes media durable storage (verified migration)

**Decision:** copy → hash verify → publish → DB ref update → reopen validate → old delete।

**Followed how:**
- ৮-ধাপ sequence (Doc 08 §5) journal-ভিত্তিক; প্রতিটি ধাপে failure matrix।
- Original file verify-এর আগে কখনো delete হয় না; ref update ব্যর্থ হলে original + নতুন copy দুটোই থাকে।
- Content-addressed `<docs>/lifeos_media/<sha256>.<ext>`; duplicate auto-dedupe।
- Phase 2-এ **কোনো path পরিবর্তন হয়নি** (audit-only)।

**Consequence:** cache-eviction data loss বন্ধ হবে, কিন্তু migration সময়সাপেক্ষ ও resumable।

---

### ADR-005 — GitHub authentication abstraction

**Decision:** Dev = PAT (secure storage), App = OAuth Device Flow, Production = backend token exchange; `GitHubAuthProvider` interface।

**Followed how:**
- Engine শুধু `GitHubAuthProvider` জানে; `PatAuthProvider` / `DeviceFlowAuthProvider` / `BackendExchangeAuthProvider` বিনিময়যোগ্য।
- Token কখনো `String.fromEnvironment`, source, APK, log বা manifest-এ নয়।
- Least privilege: private repo → `repo`; public → `public_repo`।
- Expiry/refresh/revoke/disconnect flows design-কৃত (Doc 07 §1)।

**Consequence:** auth mechanism বদলালেও sync engine rewrite নয়; backend phase-এ app-এ কোনো permanent secret থাকবে না।

---

### ADR-006 (supporting) — Content-hash change detection, not timestamps

**Decision:** SHA-256 canonical JSON; `updatedAt` শুধু hint।

**Why:** 42 box-এর বেশিরভাগে `updatedAt` নেই; clock skew; device timezone।

**Consequence:** hash compute cost (streaming, bounded), কিন্তু নির্ভরযোগ্য।

---

### ADR-007 (supporting) — Single batched commit, never force-push

**Decision:** blobs → tree → commit → fast-forward ref; parent mismatch ⇒ merge-retry।

**Consequence:** GitHub-এ per-sync atomic snapshot; concurrent device-এ deterministic loser/winner।

---

### ADR-008 (Correction 1) — Tombstone GC is device-trust-gated, not retention-only

**Decision:** GC কেবল তখনই যখন retention + কোনো stale device নেই + সব active device ack + revoked re-entry gate + pre-GC encrypted archive pinned — সব একসাথে।

**Why:** retention একা authorize করলে দীর্ঘ offline device ফিরে deleted record পুনরায় upload করতে পারে।

**Consequence:** GC দেরিতে/কম frequente; archive storage খরচ; কিন্তু resurrection ঝুঁকি ব্যাপকভাবে কমে। Archive corrupt হলে fail-closed + conflict notice (silent resurrection নয়)।

---

### ADR-009 (Correction 2) — No OR/max for reversible user intent

**Decision:** `isCompleted`/`favorite`/`archived` = `eventState`/`threeWayScalar`; tags/completedDates = `threeWaySet`; sessions = `sessionUnion` by stable id; `actualMinutes` sessions থেকে derive।

**Why:** OR করলে uncomplete/unfavorite/remove অসম্ভব; max ভুল total দেয়; timestamp dedupe collision-prone।

**Consequence:** কিছু concurrent boolean conflict NeedsUser-এ যায় (auto-merge নয়) — সঠিকতার বিনিময়ে সামান্য manual resolution।

---

### ADR-010 (Correction 3) — Causality (version vector + common ancestor), not wall clock

**Decision:** per-record `versionVector`, `baseHash`, per-field base hashes; dominance দিয়ে sequential/concurrent।

**Why:** `rev` device-local, clock skew, `updatedAt` অনুপস্থিত।

**Consequence:** sidecar size সামান্য বাড়ে; sidecar হারালে auto-merge বন্ধ (conservative)।

---

### ADR-011 (Correction 4) — OS backup is outside the encryption boundary

**Decision:** Android OS backup-কে untrusted source ধরা; `allowBackup`/rules policy আলাদা config approval-সাপেক্ষে (এই task-এ পরিবর্তন নয়)।

**Why:** OS backup plaintext app data নিতে পারে, GitHub E2E encryption bypass হয়; partial restore inconsistent state তৈরি করে।

**Consequence:** OS restore-এর উপর recovery guarantee নেই; user-কে GitHub backup configure করতে হবে।

---

### ADR-012 (Correction 5) — Deterministic owner + atomic reconciliation set

**Decision:** earliest valid `createdAt`/lowest key (local), remote `idOwner` + `firstSeenGeneration` (cross-device); related records একসাথে remap; pre-snapshot + journal।

**Why:** millis ID collision, missing ID, relationship corruption।

**Consequence:** একবার remap lagতে পারে; snapshot storage; কিন্তু idempotent ও resumable।

---

### ADR-013 (Correction 6) — Manifest-pinned KDF profiles, fail-closed

**Decision:** fixed supported profiles; `kdfProfileId` + `kdfParams` pinned; allocation failure = `kdf_memory_unavailable`, কোনো silent downgrade নয়।

**Why:** silent RAM-based downgrade offline guessing cost কমায় এবং cross-device key mismatch তৈরি করে।

**Consequence:** 2 GB device-এ setup-এ explicit lower profile choice লাগতে পারে; restore-এ pinned profile বাধ্যতামূলক।

---

## C. Existing vs Target Architecture

### C.1 Component comparison

| Layer | Existing (verified) | Target (future) | Action |
|---|---|---|---|
| Storage | 42 Hive box, 5 adapter, map-based majority | same boxes + 4 sidecar | **add only** |
| Bootstrap | `main.dart` opens 42 boxes | + 4 conditional open (flag) | small change |
| Models | 5 typed models, 3 nested structures | unchanged | none |
| Identity | embedded `id` mixed (uuid/millis), `qr_history` id-less | canonical id + sidecar map | new resolver |
| Serialization | 2 manual backup services (Collection/Task) | central module registry + envelope | new, old kept |
| Backup | manual JSON export (`exports/`) | GitHub encrypted versioned backup | new |
| Sync | none | coordinator/engine/queue | new |
| Conflict | none (manual import skip-by-id) | resolver + conflict center | new |
| Transport | read-only public `HttpClient` | `RemoteTransport` + GitHub | new |
| Auth | none (app-lock only) | `GitHubAuthProvider` | new |
| Encryption | none | AES-256-GCM + keyring | new |
| Media (voice) | durable `<files>/lifeos_media` | index + content address | additive |
| Media (notes image/video) | **cache path (broken)** | durable copy + sha ref | migration |
| Media (collection/task) | durable `<docs>/…` | index + sha ref | additive |
| Background | foreground `DeviceMonitorService`, boot receiver | + connectivity/WorkManager (best-effort) | new, non-destructive |
| Public content | GitHub read + Hive cache | excluded from sync | policy |
| Device data | `EventStore` SQLite | excluded | none |
| Testing | 35 test files + harnesses | + sync suites | additive |

### C.2 What must NOT be touched

```text
❌ lib/models/*.dart, *.g.dart          (5 adapters)
❌ existing 42 box names/keys
❌ existing absolute media paths
❌ app-lock PIN hash, AI keys
❌ public content bundle
❌ existing manual backup features
```

### C.3 Gap inventory (target-minus-existing)

| Gap | Owner document | Phase |
|---|---|---|
| Sidecar schema + journal | Doc 02, 03 | 3 |
| Identity reconciliation | Doc 05 §9 | 4 |
| Module serializers + privacy | Doc 03 | 5 |
| Auth abstraction | Doc 07 §1 | 6 |
| Encryption/keyring | Doc 07 | 7 |
| GitHub transport | Doc 06 | 8 |
| Upload pipeline | Doc 04 Flow 2/5 | 9 |
| Download/apply | Doc 04 Flow 7 | 10 |
| Conflict engine | Doc 05 | 11 |
| Media migration | Doc 08 | 12 |
| Media sync | Doc 08 §8–11 | 13 |
| Restore | Doc 09 | 14 |
| Background | Doc 04 §18 | 15 |
| Security/multi-device validation | Doc 11 | 16 |

---

## D. Risk Register

| Risk | Severity | Probability | Mitigation |
|---|---|---|---|
| Canonical ID collision (millis) | **Critical** | High | deterministic owner + reconciliation set + snapshot (Doc 05 §9) |
| Notes media loss (cache path) before migration | **Critical** | High (already happening) | migrate early (Phase 12) + missing-media recovery |
| Metadata/data divergence (no cross-box transaction) | High | Medium | write-ahead journal + startup hash reconcile |
| Deletion resurrection | High | Medium | tombstones + **full GC gate** + stale re-entry gate + archive |
| Public repo plaintext leak | **Critical** | Low (with gate) | encryption mandatory, allowlist, forbidden-key guard, golden tests |
| GitHub token/key leak | **Critical** | Low | Keystore, no logs, no env-embed, revoke flow |
| Conflict copy explosion | Medium | Medium | 3/day guard + detach to manual |
| Wrong merge of reversible state | High | Medium | threeWayScalar/eventState + CV tests; no OR/max |
| Restore overwrite | High | Low | preview + snapshot + merge default + rollback |
| GitHub rate limit / quota | Medium | Medium | ETag 304, batch, budget guard, backoff |
| Large media repo bloat | Medium | High (if unfiltered) | 50 MB cap, defer, dedupe, external provider plan |
| Android OS backup of plaintext data | **High** | High (current default) | allowBackup/dataExtractionRules policy (Doc 01 §8.1); OS restore untrusted |
| Android background kill | Medium | **High** | foreground-first; startup sync as convergence point |
| Low-end performance regression | Medium | Medium | streaming, bounded queues, shard caps, perf budgets |
| Schema drift (map-based boxes) | High | Medium | envelope schemaVersion, unknown-field preserve, golden tests |
| `task_versions` double-encoded JSON | Low | Medium | explicit decode + round-trip test |
| Deen progress orphan on content update | Medium | Medium | content-id contract + mapping (future) |
| Key loss (passphrase + RK) | **Critical** | Low | mandatory RK save UX, warning, no backdoor |
| KDF silent downgrade / OOM | High | Medium | pinned profiles + fail-closed (Doc 07 §3.1/§7.1) |
| Offline passphrase guessing via public wrapped key | High | Medium | strong default profile + explicit warning; documented limit |
| Git history immutable (old ciphertext/plaintext) | High | Low | encrypt from first upload; incident = new repo/backupId |
| Dependency supply chain | Medium | Low | minimal deps, pinned, review |
| Clock skew wrong winner | Medium | Medium | causality (vv + baseHash), no timestamp LWW |
| Interrupted ID reconciliation | High | Medium | reconciliation set + pre-snapshot + journal resume/rollback |
| Dart memory zeroization gap | Low | High | documented limitation; short-lived key material |
| User confusion (sync vs backup semantics) | Medium | Medium | plain-language UI, status chip, manual test restore |

---

## E. Open Questions

শুধু সেই প্রশ্নগুলো যেগুলো codebase পড়ে বা approved decision দিয়ে উত্তর পাওয়া যায় না।

| # | Question | Why unresolved | Suggested default |
|---|---|---|---|
| Q1 | `tasks.location` (free-text location) কি sync হবে? এটা কি precise location হিসেবে গণ্য? | Decision 3 শুধু `deen_settings.lat/lng` উল্লেখ করে; `Task.location` free text — sensitive হতে পারে | Default **include** (user-typed text, GPS নয়), কিন্তু `syncPrivate.taskLocation=false` দিয়ে বন্ধযোগ্য |
| Q2 | `inbox.processed == true` কি "explicitly saved"-এর সমতুল্য? | codebase-এ `processed` মানে "review করা হয়েছে", "saved" নয় | Default: `processed == true` **এবং** user save action; exact predicate Phase 5-এ code trace করে চূড়ান্ত |
| Q3 | `qr_history` sync হবে? | কোনো `id` নেই, ephemeral কিনা স্পষ্ট নয় | Default **off** (opt-in module) |
| Q4 | `learned_fixes` ও `nova_history` sync? | device-specific value, low benefit | Default **off** (opt-in) |
| Q5 | Repo public না private? | risk preference user-এর | **Private recommended**; public supported (encrypted) |
| Q6 | Backup passphrase user চাইবে, নাকি Keystore-only convenience? | UX trade-off: convenience vs cross-device restore | **Passphrase + recovery key** mandatory at setup (Keystore local convenience) |
| Q7 | Tombstone retention কত? | retention আর GC authorize করে না (Correction 1); শুধু earliest eligibility | 180 days default, 90–365 adjustable; GC সব trust শর্ত পূরণে নির্ভরশীল |
| Q8 | Large media external provider কোনটি? | account/budget নির্ভর | Phase 13-এ সিদ্ধান্ত; R2/B2/S3 adapter |
| Q9 | Conflict copy-তে user-facing suffix বাংলায় হবে? | localization preference | `(conflicted copy YYYY-MM-DD)` English term + Bengali explanatory text |
| Q10 | `task_trash`-এর `trashId` canonical id হবে? | trash local-only semantics বনাম cross-device consistency | Default: **local-only** (trash sync নয়; delete-ই tombstone) — Phase 5-এ নিশ্চিত |
| Q11 | Background sync-এর জন্য foreground service চাইবে? | battery/notification trade-off | Default: opportunistic only; large media-তে user-triggered foreground service |
| Q12 | Backup verification "test restore" setup-এ বাধ্যতামূলক? | time vs confidence | **Optional but strongly recommended** prompt |
| Q13 | Android `allowBackup` policy কখন apply হবে? | config change আলাদা approval-সাপেক্ষে (এই task-এ নয়) | Phase 3-এ policy decision, Phase 16-এ verification; default recommendation `false` |
| Q14 | 2 GB device-এ default KDF profile? | RAM allocation fail হতে পারে | `argon2id-32m-t3-p2` explicit choice + warning; silent নয় |

> উপরের কোনো প্রশ্ন approved decision-এর পুনরায় অনুমোদন নয় — শুধু codebase/UX থেকে উত্তরহীন বিস্তারিত।

---

## F. Final Recommendation

### F.1 GitHub কি এই LifeOS-এর জন্য উপযুক্ত primary backup transport?

**হ্যাঁ, শর্তসহ — metadata ও ছোট/মাঝারি media-র জন্য ভালো; বড় media-র জন্য একা যথেষ্ট নয়।**

**উপযুক্ত কেন:**
- Versioned, immutable, content-addressed object store — backup-এর জন্য আদর্শ।
- Atomic multi-file commit — এক sync = এক snapshot।
- Free, reliable, world-readable public repo বা private repo।
- REST + Git Data API mature, conditional request (ETag) supported।
- আপনার app ইতিমধ্যে GitHub-hosted public content পড়ে (proven network path ধারণা)।

**সীমা:**
- Real-time sync bus নয় (per-sync commit, 20 s min interval)।
- Transactional DB নয় (cross-commit atomicity নেই)।
- 100 MB/file, ~5 GB repo practical limit — বড় video/library-এর জন্য নয়।
- Rate limit (5k/hour) — many small commits নয়, batch দরকার।
- Git history immutable — ভুল plaintext একবার গেলে "delete" যথেষ্ট নয়।

### F.2 কোথায় additional storage provider দরকার

| Data | GitHub | External provider |
|---|---|---|
| Manifest, indexes, JSON shards (≤ 4 MB) | ✅ | — |
| Note images, covers, voice (≤ 50 MB) | ✅ | — |
| Short video (≤ 50 MB) | ⚠️ acceptable | optional |
| Long video / large attachments (> 50 MB) | ❌ | ✅ object storage |
| Future full media library (GB scale) | ❌ | ✅ |

`RemoteTransport` interface ইচ্ছাকৃতভাবে provider-agnostic — GitHub প্রথম implementation, object storage দ্বিতীয় (Phase 13+)। কোনো secret app-এ নয়; presigned URL backend থেকে।

### F.3 Implementation recommendation

1. **এই design অনুমোদন করুন** (বা Q1–Q14-এ সিদ্ধান্ত দিন)।
2. **Correction 1–6 ইতিমধ্যে incorporated** — implementation-এ এগুলোর বাইরে যাওয়া যাবে না; বিশেষ করে GC gate, causal merge, ID reconciliation snapshot, KDF fail-closed।
3. **Phase 3 দিয়ে শুরু করুন** — শুধু sidecar box + journal + queue, কোনো network নয়। এটি সবচেয়ে কম ঝুঁকির ভিত্তি।
4. **Phase 7 (encryption) বাধ্যতামূলক gate** — এর আগে কোনো remote upload নয়।
5. **Phase 12 (media migration) তাড়াতাড়ি করুন** — কারণ cache-path bug ইতিমধ্যে data loss তৈরি করছে; sync-এর জন্য অপেক্ষা করা উচিত নয় (তবে Phase 2-এ নয়)।
6. প্রতিটি phase-এ privacy + crypto gate green রাখুন; কোনো phase skip করবেন না।

### F.4 সিদ্ধান্তের সারমর্ম

> **Build it slowly, local-first, encrypted-first, and never let a failed network operation be mistaken for a successful one.**

---

## G. Data-safety guarantee assessment (prompt §5 — 14 guarantees)

| # | Guarantee | Status | Explanation |
|---|---|---|---|
| 1 | Local data source of truth until sync established | ✅ achievable | sync কখনো local write-এর পূর্বশর্ত নয় |
| 2 | No destructive box recreate | ✅ by design | শুধু additive box; কোনো `deleteBox`/`clear` নয় |
| 3 | No Hive auto-key rewrite | ✅ by design | key কেবল read; রিম্যাপ শুধু sidecar-এ |
| 4 | Canonical IDs stable across devices | ⚠️ **partial** | নতুন record-এ ✅ (UUID); legacy millis collision-এ একবার remap লাগে — "stable" তখন থেকে, সর্বদা নয় |
| 5 | Deleted records don't reappear | ⚠️ **partial** | GC এখন device-trust-gated + pre-GC archive (Correction 1); residual: archive corrupt/lost, modified client, Git history read — documented; silent resurrection নয়, conflict notice |
| 6 | Failed upload not marked synced | ✅ achievable | verify-before-markSynced |
| 7 | Failed download doesn't corrupt local | ✅ achievable | staged apply + journal + rollback |
| 8 | Failed media migration preserves original | ✅ achievable | delete শুধু শেষ ধাপে, verify-এর পরে |
| 9 | Failed restore has recovery path | ⚠️ **partial** | snapshot থাকলে ✅; snapshot ব্যর্থ/disk-full হলে restore abort (recovery path সীমিত, কিন্তু data অক্ষত) |
| 10 | Duplicate sync safe/idempotent | ✅ achievable | content hash + canonical id + commit sha + reconcileRunId |
| 11 | Privacy-excluded data never in payload | ✅ achievable (with tests) | allowlist + guard + abort |
| 12 | No token/key committed or embedded | ✅ achievable | Keystore + no env embed + secret scan |
| 13 | Existing functionality unaffected | ✅ achievable | flag-gated, read-only integration, additive |
| 14 | Works offline, syncs on reconnect | ✅ achievable | local-first + queue persist + connectivity trigger |

**11 ✅, 3 ⚠️ partial (#4, #5, #9)।** কোনো guarantee "সম্পূর্ণ অসম্ভব" নয়, কিন্তু #4/#5/#9-এর সীমা স্পষ্টভাবে user-facing documentation-এ থাকা উচিত।

### G.1 Correction-পরবর্তী guarantee delta

| Correction | Guarantee impact |
|---|---|
| 1 — GC gate | #5 stronger: retention একা GC করতে পারে না; stale device ফিরলে upload blocked |
| 2 — merge semantics | "no data loss" stronger: uncomplete/remove/favorite-off হারায় না; কিছু conflict NeedsUser-এ যায় |
| 3 — causality | clock skew guarantee stronger; `updatedAt` আর ordering নয় |
| 4 — OS backup | নতুন guarantee boundary: OS backup encrypted নয়, তাই recovery guarantee GitHub path-এর উপর নির্ভরশীল |
| 5 — ID reconciliation | #4 improved (deterministic owner) কিন্তু legacy remap একবার লাগে; interrupted run resumable |
| 6 — KDF | key derivation cross-device deterministic; offline guessing সীমা documented |

### G.2 যে guarantee সম্পূর্ণ অসম্ভব (honest)

- "কোনো conflict কখনো হবে না" — offline multi-device-এ অসম্ভব।
- "Passphrase + recovery key দুটো হারালেও data ফেরানো যাবে" — backdoor ছাড়া অসম্ভব।
- "Git history থেকে পুরনো ciphertext সম্পূর্ণ মুছে ফেলা যাবে" — immutable history-তে অসম্ভব।
- "Local device-এ কখনো plaintext থাকবে না" — app চালানোর জন্য অসম্ভব।
- "Background sync সব OEM-এ guarantee" — Android ecosystem-এ অসম্ভব।

---

## H. Final sign-off checklist

- [x] Audit সম্পূর্ণ (evidence সহ)
- [x] ৫টি approved decision অনুসৃত, challenge করা হয়নি
- [x] Target architecture + component contracts
- [x] Data schema + manifest + privacy allowlist
- [x] ১৬টি sync flow + idempotency
- [x] Conflict strategy (LWW-একমাত্র নয়)
- [x] GitHub API/storage সীমা ও সিদ্ধান্ত
- [x] Encryption/key/recovery design
- [x] Media migration (Decision 4 exact)
- [x] Restore/recovery + rollback
- [x] Roadmap (Phase 3–16)
- [x] Testing strategy (unit/integration/device + A/B matrix)
- [x] Risk register, open questions, recommendation
- [x] Data-safety guarantee assessment (11 ✅, 3 partial চিহ্নিত)
- [x] Correction 1–6 applied + correction log (`13_CORRECTION_LOG.md`)
- [ ] **User approval** ← পরবর্তী একমাত্র step

---

## I. Correction implementation summary (6/6)

| # | Correction | Primary documents | Status |
|---|---|---|---|
| 1 | Tombstone GC + device trust | 02, 03, 04, 05, 11, 12 | ✅ documented |
| 2 | Merge semantics (no OR/max) | 02, 05, 11, 12 | ✅ documented |
| 3 | Causal revision tracking | 02, 03, 04, 05, 11 | ✅ documented |
| 4 | Android Auto Backup security | 01, 07, 12 | ✅ documented (config change নয়) |
| 5 | Canonical ID reconciliation | 01, 02, 05, 09, 12 | ✅ documented |
| 6 | KDF / encryption parameters | 03, 07, 12 | ✅ documented |

**Remaining unresolved (design-level):** OS backup policy application (Q13), low-RAM default profile (Q14), archive-corruption resurrection edge, modified-client trust boundary, Git history immutability। এগুলো documented limitation/open question, নতুন approved decision নয়।

**No code/DB/config/dependency/GitHub change:** এই correction pass-এ শুধু Markdown পরিবর্তন হয়েছে।
