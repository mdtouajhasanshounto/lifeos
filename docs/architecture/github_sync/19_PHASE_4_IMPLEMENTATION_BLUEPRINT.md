# 19 — Phase 4 Implementation Blueprint (Canonical ID Audit & Reconciliation)

> **STATUS: IMPLEMENTED — uncommitted, local only.**
> Phase 4-এর non-destructive foundation বাস্তবে লেখা হয়েছে এবং `test/core/sync` suite-এ green।
> Doc 16 Phase 4-এর **destructive half** (referenced box-এর duplicate remap, cross-device same-id merge,
> 10k-record device drill) এখনো **approved নয়** — §9 দেখুন।

---

## 0. Scope contract

### 0.1 Phase 4-এ যা deliver হয়েছে

| # | Deliverable | Artifact |
|---|---|---|
| 1 | Byte-exact pre-reconciliation snapshot (create/verify/restore/prune) | `lib/core/sync/recovery/reconcile_snapshot.dart` |
| 2 | Deterministic, read-only dry-run plan | `lib/core/sync/identity/reconciliation_plan.dart` |
| 3 | Explicit reference graph + read-only integrity scan | `lib/core/sync/identity/reference_graph.dart` |
| 4 | Typed-confirmation gated applier + resume + rollback | `lib/core/sync/identity/reconciler.dart` |
| 5 | User-intent journal (map vs model), revert path | `lib/core/sync/sync_repository.dart` (`beginUserIntent`, `applyUserIntent`, `revertJournal`) |
| 6 | Phase 4 error codes + exceptions | `lib/core/sync/sync_status.dart` |
| 7 | Tests (Hive temp dir, no device data) | `test/core/sync/reconciliation_test.dart` |

### 0.2 Phase 4-এ যা **করা হয়নি** (hard exclusion, approval-gated)

| Forbidden / deferred | কারণ | কোথায় যাবে |
|---|---|---|
| `notes` / `tasks` duplicate **remap** | children duplicate parent id দিয়ে key করা; attribution safely করা যায় না ⇒ `ambiguousReference`-এ blocked | separate approval (Doc 09 §4.1) |
| Cross-device same-id / different-record merge | conflict model (Phase 10) দরকার | Phase 10 |
| Hive key rewrite / box re-key | canonical id embedded, key immutable | কখনো নয় (Correction 5) |
| User-box write without `RECONCILE` + verified snapshot | data authority | কখনো নয় |
| Network / auth / encryption / media migration | Phase 5+ | Phase 5–12 |
| New dependency / `pubspec.yaml` change | Phase 3 constraint অপরিবর্তিত | — |
| UI (conflict centre / restore wizard) | Phase 11/14 | Phase 11/14 |

---

## 1. Reuse map (new code only, zero modification of existing features)

| Reused | Path | ব্যবহার |
|---|---|---|
| `SyncBoxes` (4 sidecar boxes) | `lib/core/sync/sync_boxes.dart` | target/open check, `isReadOnly` fail-closed |
| `SyncRepository` (single sidecar writer) | `lib/core/sync/sync_repository.dart` | journal, `rec/idx/idmap`, plan & run-state persistence |
| `IdentityAuditor` (Phase 3, read-only) | `lib/core/sync/identity/identity_audit.dart` | duplicate/missing group source for the planner |
| `RecordMeta` / `SyncRecordIdentity` / `SyncCanonical` | `lib/core/sync/sync_models.dart` | id projection, hashing, `canWriteId` |
| `Sha256` | `lib/services/hash.dart` | deterministic id seed, file digest |
| Hive | `hive: 2.2.3` | user boxes (`Box<dynamic>` only in production paths) |

`lib/main.dart`-এ Phase 3-এর ২-লাইন insertion ছাড়া কোনো bootstrap change নেই।

---

## 2. Snapshot layer — `ReconcileSnapshot`

**Rule (Doc 09 §6.2 / §4.3 rule 1): pre-snapshot ছাড়া remap নিষিদ্ধ; snapshot verify fail = abort.**

| Property | Value |
|---|---|
| Layout | `<baseDir>/.lifeos_sync/snapshots/<snapshotId>/manifest.json` + প্রতি box-এর copy |
| Unit | **`.hive` file bytes** (JSON নয় — typed model round-trip অসম্ভব) |
| Verification | per-file `bytes` + `sha256` + `recordCount`; mismatch ⇒ `SnapshotVerificationException` |
| Cap | `maxFileBytes = 64 MiB` (exceed ⇒ fail, truncate নয়) |
| Retention | `retention = 14 days`; `prune()` expired snapshot মুছে, live `snapshotId` protected |
| Coverage | `covers(boxes)` — plan-এর প্রতিটি target box snapshot-এ থাকতে হবে, নাহলে `SnapshotRequiredException` |
| Restore | copy-back + reopen; `restore()` returns restored box count |
| Side effect | file copy-এর আগে box close করতে হয় ⇒ **নতুন `Box` instance** (stale handle নয়) |

## 3. Deterministic plan — `ReconcilePlanner`

| Rule | Detail |
|---|---|
| Owner selection | valid `createdAt`-এর **earliest**; tie ⇒ **lowest Hive key** (int-এর আগে, তারপর string) |
| Reassigned id | `deriveId(box, oldId, keyTag, attempt)` = UUID-v4-shaped, `sha256('lifeos\|reconciled-id\|v1\|…')`; একই input ⇒ একই id |
| Collision | existing id বা এই run-এ reserve করা id হলে `attempt++`; 32 attempt-এর পর `identityConflict` (fail closed) |
| Roles | `owner` (কিছুই বদলায় না), `reassign` (duplicate loser), `assign` (missing id) |
| Local key token | `localKeyTag` (`i:0` / `s:abc`); Phase 3 audit-এর bare `'0'` ও tag দুটোই resolve হয়; int/string ambiguity ⇒ `ambiguous_key` |
| Incoming references | `notes`/`tasks`-এর duplicate **default blocked** (`ambiguousReference`), কারণ children duplicate parent id দিয়ে keyed |
| Opt-in | `assumeChildrenBelongToOwner: true` ⇒ owner keyed children রাখে, **child rewrite হয় না** |
| Non-writable id | typed model-এ write-যোগ্য `id` নেই ⇒ plan-time `unsupported_record_model`, journal তৈরি হয় না |
| Bounds | planner `maxEntries` / `maxScanPerBox`; applicability cap `maxPlanEntries = 80`; partial apply batch `500` |
| Purity | পুরো planning read-only; কোনো sidecar/user write নেই |

**Composite plan id:** `rcp|<first 16 of hashPlan(entries)>`; plan hash = canonical hash of ordered entries।
Persisted copy-তে `entriesHash` ⇒ reload-এ tamper ধরা পড়ে (`PlanMismatchException`)।

## 4. Reference graph — `ReferenceRelations`

Declared, inferred নয় (নতুন box accidental reconcile না হয়):

| Parent | Child | Key/field form |
|---|---|---|
| `notes` | `note_meta` | key = noteId; `links[]` |
| `notes` | `notes_media` | key = noteId |
| `notes` | `notes_versions` | key = noteId |
| `notes` | `ai_trees` | key = `n_<noteId>` |
| `tasks` | `ai_trees` | key = `t_<taskId>` |
| `tasks` | `task_profiles` | key = taskId; `taskId`, `relatedTaskIds[]` |
| `tasks` | `task_covers` | key = taskId; `taskId` |
| `tasks` | `task_versions` | key = taskId |
| `tasks` | `tasks` | `parentId` (self) |

`ReferenceIssue.reason ∈ {dangling, ambiguous, orphan}`; report bounded (`maxIssues = 2000`), `truncated` flag সহ।
Issue-এ শুধু **id/key** থাকে — record content নয়।

## 5. Guarded applier — `Reconciler`

### 5.1 `apply()` guard order (কোনো user write-এর আগে সবগুলো)

1. `confirmation == 'RECONCILE'` নাহলে `ConfirmationRequiredException`
2. sync initialized + `!isReadOnly` (নাহলে `readOnly`)
3. plan hash **এবং** `planId` recompute-match (`PlanMismatchException`)
4. applicable entry ≤ `maxPlanEntries` (80)
5. `snapshot.verify()` ok (নাহলে `SnapshotVerificationException`)
6. snapshot `covers(plan.targetBoxes)` (নাহলে `SnapshotRequiredException`)
7. অন্য run `applying`/`rolling_back` নয় (নাহলে `ReconcileInProgressException`)

### 5.2 Per-record preflight (`_remapOne`)

- box open? value আছে? `id` এখনো planned `oldCanonicalId`? `recordHash` অপরিবর্তিত? — না হলে `stale_record` (overwrite নয়, skip)
- `id` ইতিমধ্যে `newCanonicalId` ⇒ `already_applied` (idempotent)
- `map` path: non-String key থাকলে `unsupported_record_model` (key coerce নয়)
- `model` path: `id` write-যোগ্য নাহলে **journal-এর আগেই** `unsupported_record_model`
- write: `beginUserIntent(kind: map|model)` → `applyUserIntent` → committed কী না যাচাই

### 5.3 Journal semantics

| Kind | Stored `after` | মানে |
|---|---|---|
| `map` | full value | whole-record revert সম্ভব |
| `model` | id projection only | শুধু `id` field revert হয়, বাকি object অপরিবর্তিত |
| `reconcileRecord` | per-record user write | rollback-এর একক |
| `reconcileMeta` | `rec/idx/idmap` sidecar write | `restoreFiles` path-এ revert হয় |
| `reconcilePlan` | persisted plan | reload/tamper check |

Partial write ⇒ journal `prepared` থাকে (non-terminal) + `PartialWriteException`; run সেখানে **থামে**, cursor advance হয় না।

### 5.4 Run state (`cfg|reconcile`)

`state ∈ {applying, applied, rolling_back, rolled_back, failed}`; field: `runId`, `planHash`, `snapshotId`, `applied/skipped/failed`, **`cursor`**, `confirmedBy`।
`resume()` persisted plan + cursor থেকে শুরু ⇒ কোনো entry দুইবার apply বা double-count হয় না।
Permanent error (`stale_record`, `unsupported_record_model`) ⇒ signature করে cursor বাড়ে; transient/journal error ⇒ stop + resumable।

### 5.5 Rollback

- `rollback(runId, confirmation: 'RECONCILE')` — recorded run না হলে `PlanMismatchException`
- **Default:** `reconcileRecord` + `reconcileMeta` journal reverse replay; repair pass নেই (pre-run state exact)
- **`restoreFiles: true`:** snapshot `restore()` + শুধু `reconcileMeta` journals revert
- পরে `state = rolled_back`; একটি journal fail করলে বাকিগুলো চলে, `failures[]`-এ evidence থাকে

## 6. Repository additions (Phase 4 — sidecar-only)

`readReconcileState` / `writeReconcileState` / `reconcilePlanKeyPrefix = 'rcp|'` / `buildReconcilePlan` / `scanReferences` / `latestIdentityAudit` / `beginUserIntent` / `applyUserIntent` / `revertJournal`.
`writeSidecar(extras:)` ও journal `extras` (runId, reconciledFrom/To, planHash) যোগ হয়েছে।
`revertJournal` forbidden target (`_isValidJournalTarget`) ও percent-encoded user slot key মেনে চলে; unknown state ⇒ user data delete নয়, `failed` + evidence।

## 7. Error codes (Phase 4)

`confirmation_required`, `snapshot_required`, `snapshot_verification_failed`, `reconcile_in_progress`, `plan_mismatch`, `unsupported_record_model`, `stale_record`, `ambiguous_reference`, `read_only`।

## 8. Files

| File | Lines | State |
|---|---|---|
| `lib/core/sync/identity/reference_graph.dart` | 372 | new |
| `lib/core/sync/identity/reconciliation_plan.dart` | 487 | new |
| `lib/core/sync/identity/reconciler.dart` | 769 | new |
| `lib/core/sync/recovery/reconcile_snapshot.dart` | 407 | new |
| `lib/core/sync/sync_repository.dart` | 1443 | modified (Phase 3 file) |
| `lib/core/sync/sync_models.dart` | 1412 | modified |
| `lib/core/sync/sync_status.dart` | 279 | modified |
| `test/core/sync/reconciliation_test.dart` | 626 | new (12 tests) |

## 9. Acceptance vs Doc 16

| Doc 16 Phase 4 gate | Status |
|---|---|
| Deterministic owner (earliest `createdAt` → lowest key) | ✅ test-covered |
| Collision group mapping / deterministic new id | ✅ |
| Second run 0 change (idempotent) | ✅ |
| Snapshot verified before remap | ✅ |
| `reconcileRunId` idempotent / interrupted resume | ✅ (cursor-based) |
| 0 record loss, no delete | ✅ (কোনো delete path নেই) |
| **All child refs intact** | ⚠️ partial — `notes`/`tasks` duplicate remap **blocked by default** (safety), opt-in-এ child rewrite নেই |
| **Cross-device same-id / different-record** | ⚠️ partial — duplicate grouping আছে, merge decision Phase 10 |
| **10k records < 2 min / force-kill drill (device)** | ⚠️ not run — 80-entry cap ও device drill এখনো pending |
| Typed confirmation `RECONCILE` + snapshot preview | ✅ confirmation ✅; UI preview ❌ (Phase 11) |

## 10. Tests actually run

| Command | Result |
|---|---|
| `flutter test --no-pub test/core/sync/reconciliation_test.dart` | **12 passed** |
| `flutter test --no-pub test/core/sync` | **61 passed** (49 Phase 3 + 12 Phase 4) |
| `flutter analyze --no-pub lib/core/sync test/core/sync` | **No issues found** |
| `dart format lib/core/sync test/core/sync` | 15 files, 1 changed |
| `flutter analyze --no-pub` (whole project) | **17 issues, 0 in sync paths** (pre-existing) |
| Full app test suite | not re-run in this pass; earlier baseline = 233 passed / 4 pre-existing failures (`deen_store_test`, `dua_recommender_test`, `task_brain_test`, `widget_test` — none import `lib/core/sync`) |

Covered cases: reference graph dangling/ambiguous/orphan + truncation; deterministic plan & zero writes; referenced-box blocking; non-writable id refusal; collision-free derived ids; guard-only failures; apply→idempotent→rollback; byte-exact snapshot + tamper detection + restore; typed final-id refusal without journal; journal recovery forward/fail-closed; revert idempotency + forbidden targets।

## 11. Blockers / open items

1. **`notes`/`tasks` reference-aware remap** — duplicate parent-এর children attribution unsafe; আলাদা approval ও design দরকার।
2. **Device drill** (10k record, force-kill) — low-end Android-এ চালানো হয়নি; 80-entry plan cap বাস্তবে কতটা যথেষ্ট তা যাচাই দরকার।
3. **Commit/push** — `lib/main.dart`-এ pre-existing `task_manager` changes ⇒ isolated Phase 3/4 commit guarantee নেই; তাই uncommitted রাখা হয়েছে।
4. **UI preview** — destructive run-এর আগে user-facing snapshot/plan preview Phase 11-এ।

## 12. Safety confirmations

- `reset` / `clean` / `checkout` / destructive stash / `git add .` / push / branch — **কোনোটিই চালানো হয়নি**।
- `pubspec.yaml`, Hive box set (42 user + 4 sidecar), adapter/typeId, Android config — **অপরিবর্তিত**।
- User box-এ write শুধুমাত্র `Reconciler.apply` → `beginUserIntent`, অর্থাৎ `RECONCILE` + verified snapshot + hash-matched plan-এর পিছনে।
- কোনো record delete নেই; `box.clear()`/`deleteBox` sync code-এ নেই।
- journal/canonical id/issue report-এ record content নয়, শুধু id/key/hash।
- Unknown journal state ⇒ data preserve + `failed` (silent repair নয়)।
