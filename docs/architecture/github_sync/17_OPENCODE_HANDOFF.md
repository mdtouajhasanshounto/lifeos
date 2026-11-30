# 17 — OpenCode Handoff Package

> **উদ্দেশ্য:** নতুন OpenCode session / ভিন্ন AI model যেন আগের conversation না পড়েই এই project সঠিকভাবে চালিয়ে যেতে পারে।
> **Last updated:** 2026-11-13 (Phase 2 close-out + Phase 3 documentation prep)।
> **এই document design/status only — কোনো implementation নেই।**

---

## 1. Project architecture summary

**LifeOS** = offline-first personal life-management Flutter app (Android primary)।

| দিক | বাস্তবতা |
|---|---|
| Storage | Hive 2.2.3, 42 boxes, ৫টি `TypeAdapter` (Task, Note, Expense, Habit, InboxItem) |
| State | `ChangeNotifier` + static repository/service classes; কোনো Riverpod/Bloc নয় |
| Layout | `lib/features/*` (feature-isolated), `lib/models`, `lib/services`, `lib/screens`, `lib/widgets`, `lib/nova`, `lib/phonex` |
| `lib/core/` | **নেই** — sync foundation নতুন তৈরি হবে |
| Sync (current) | নেই। শুধু Collection Studio-র module-local JSON export (`CollectionBackupService`) |
| Network | app-এ sync-জনিত কোনো networking নেই |
| Auth | app-lock (PIN) আছে; GitHub auth নেই; secure storage package নেই |

**Target sync architecture (Phase 2, approved):**

```text
Hive user boxes (42, unchanged)
   ↓ (read-only observe)
SyncRepository → 4 sidecar boxes (metadata / queue / conflicts / devices)
   ↓ (Phase 5+ serialize → privacy filter → Phase 7 encrypt)
RemoteTransport (GitHub Git Data API, Phase 8)
   ↓
Public/private GitHub repo: manifest.json + data/<module>/shard-NN.json.enc + media blobs
```

- ৪২ box → **৮ logical module**: `money`, `tasks`, `notes`, `habits`, `inbox`, `deen_personal`, `collections`, `settings`।
- ১৬টি sync flow (Doc 04), ১৭ component contract C1–C17 (Doc 02), ADR-001–013 (Doc 12)।
- Tombstone GC device-trust-gated (Correction 1), causal merge (Correction 3), ID reconciliation deterministic (Correction 5), KDF pinned fail-closed (Correction 6)।

---

## 2. Current verified project state

| Stage | Status | Evidence |
|---|---|---|
| Phase 1 — current architecture audit | ✅ Complete | Doc 01 |
| Phase 2 — architecture design | ✅ Complete | Doc 02–12 |
| Phase 2 — correction pass (6/6) | ✅ Complete | Doc 13 |
| Phase 2 — final consistency verification | ✅ **PASS WITH WARNINGS** (0 blocking, 11 fixed, 4 open) | Doc 14 |
| Phase 3 — implementation blueprint | ✅ Complete (documentation only) | Doc 15 |
| Phase 3 — master checklist | ✅ Complete (documentation only) | Doc 16 |
| Handoff package | ✅ Complete | Doc 17 (এই file) |
| Final status report | ✅ Complete | Doc 18 |
| **Phase 3 implementation** | ⛔ **NOT APPROVED / NOT STARTED** | — |

> **Phase 3 implementation requires explicit user approval.** Approval না থাকলে কোনো `.dart` file, box, dependency বা config পরিবর্তন করা যাবে না।

---

## 3. Five approved decisions (অপরিবর্তিত)

| # | Decision | Scope note |
|---|---|---|
| 1 | **চারটি sidecar Hive box**; existing 42 box + 5 adapter unchanged | `sync_metadata`, `sync_queue`, `sync_conflicts`, `sync_devices` |
| 2 | **Embedded `id` = canonical**; Hive auto-key untouched | key কখনো rewrite নয়; remap শুধু sidecar `idmap` |
| 3 | **শুধু explicitly saved Inbox** sync; raw clipboard + precise lat/lng default-excluded | allowlist Doc 03 §10, Doc 07 §5 |
| 4 | **Notes media**: verified durable migration; original file verified হওয়া পর্যন্ত সংরক্ষিত | ৮-ধাপ migration, Doc 08 §5 |
| 5 | Auth: **dev PAT + OAuth Device Flow + long-term backend token exchange**, `GitHubAuthProvider`-এর পিছনে | engine mechanism জানে না |

---

## 4. Six corrections (binding)

| # | Correction | মূল প্রভাব |
|---|---|---|
| 1 | Tombstone GC **device-trust-gated** | retention একা যথেষ্ট নয়; stale device upload বন্ধ; archive corruption ⇒ fail closed |
| 2 | Conflict merge **reversible user actions** সংরক্ষণ করে | uncompletion, tag removal, stable focus-session id; unsafe OR/MAX নয় |
| 3 | **Causal revision** = version vector + `baseHash`/`parentHash` common ancestor | wall clock একমাত্র ordering নয়; missing base ⇒ auto-merge নয় |
| 4 | **Android OS backup audit** | `allowBackup` অনুপস্থিত (= default true); config **পরিবর্তন করা হয়নি** |
| 5 | **Canonical ID reconciliation deterministic + recoverable** | owner = earliest `createdAt` → lowest key; pre-snapshot + journal; Phase 3-এ শুধু audit |
| 6 | **KDF profiles pinned + fail-closed** | unsupported profile ⇒ abort; silent downgrade নেই; RK কখনো upload নয় |

---

## 5. Document index (`docs/architecture/github_sync/`)

| Doc | বিষয় | কখন পড়বেন |
|---|---|---|
| `README.md` | index + approved decisions + status | প্রথমে |
| `01_CURRENT_ARCHITECTURE_AUDIT.md` | 42 box, 5 adapter, ID reality, Android manifest, risks | source truth about current code |
| `02_TARGET_SYNC_ARCHITECTURE.md` | component contracts C1–C17, layers, state machine, failure matrix | architecture বোঝার জন্য |
| `03_DATA_SCHEMA_AND_MANIFEST.md` | envelope, manifest, tombstone/GC, privacy, versioning | data format |
| `04_SYNC_DATA_FLOW.md` | Flow 1–16 (sync, GC, restore, re-entry gate) | end-to-end behaviour |
| `05_CONFLICT_RESOLUTION.md` | causal model, merge policies, ID reconciliation | merge correctness |
| `06_GITHUB_API_AND_STORAGE_DESIGN.md` | repo layout, atomic commit, limits, ETag | transport |
| `07_ENCRYPTION_AND_PRIVACY.md` | KDF profiles, RK lifecycle, exclusion list, OS backup | crypto/privacy |
| `08_MEDIA_STORAGE_AND_MIGRATION.md` | media paths, ৮-ধাপ migration, portable refs | media |
| `09_RESTORE_AND_RECOVERY.md` | restore modes, snapshot, crash matrix | restore |
| `10_IMPLEMENTATION_ROADMAP.md` | Phase 3–16 objective/files/deps/tests/acceptance/rollback | planning |
| `11_TESTING_STRATEGY.md` | test matrices (merge/convergence/ID/GC/crash) | testing |
| `12_FINAL_ARCHITECTURE_REVIEW.md` | ADR-001–013, risks, 14 guarantees (11 ✅, 3 partial), Q1–Q14 | decisions rationale |
| `13_CORRECTION_LOG.md` | correction before/after + verification | কেন বদলাল |
| `14_FINAL_CONSISTENCY_AUDIT.md` | A1–A8 audit, 11 fixes, 4 open items | verification evidence |
| `15_PHASE_3_IMPLEMENTATION_BLUEPRINT.md` | B1–B10 Phase 3 blueprint | Phase 3 শুরুর আগে বাধ্যতামূলক |
| `16_MASTER_IMPLEMENTATION_CHECKLIST.md` | Phase 3–16 consolidated checklist | phase-by-phase execution |
| `17_OPENCODE_HANDOFF.md` | এই file | নতুন session |
| `18_FINAL_STATUS_REPORT.md` | final status + next action | সারসংক্ষেপ |
| `github_sync.zip` | user-created snapshot (134 556 B) | **স্পর্শ/commit করবেন না** |

---

## 6. Current unresolved issues

| # | Issue | Severity | Impact | Next owner |
|---|---|---|---|---|
| O-01 | Tombstone archive corrupt/lost ⇒ deletion proof অসম্ভব | Medium | resurrection notice (silent নয়) | design-accepted |
| O-02 | Android `allowBackup` default `true`; `fullBackupContent`/`dataExtractionRules` নেই | **High (runtime)** | OS auto-backup app data (Hive সহ) cloud-এ নিতে পারে | **আলাদা approval-সাপেক্ষে config task** |
| O-03 | 2 GB device-এ default KDF memory profile | Medium | OOM/fallback risk | Phase 7 device test |
| O-04 | Release build debug keys দিয়ে signed | **High (release)** | release blocker, sync scope-এর বাইরে | release engineering |

Additional backlog: external media provider choice (Doc 06 Q-G3 / Doc 12 Q8); `Task.location` sync scope (Doc 12 Q1); `inbox.processed` predicate (Q2); `qr_history`/`learned_fixes`/`nova_history` opt-in (Q3/Q4); repo private vs public (Q5)।

**Guarantee arithmetic (locked):** 14-এর মধ্যে **11 ✅, 3 ⚠️ partial (#4, #5, #9)**। কোনো doc-এ "12 ✅" লিখবেন না।

---

## 7. Phase 3 exact scope

**এক বাক্যে:** *৪টি sidecar box + metadata repository + journal + bounded local queue + read-only identity audit, কোনো network নেই।*

### In scope
1. `lib/core/sync/sync_boxes.dart` — ৪ box নাম + flag-guarded open।
2. `sync_models.dart` — `RecordMeta`, `QueueJob`, `JournalEntry`, `ConflictEntry`, `DeviceRecord`, `ModuleMeta` (Map codec, adapter-free)।
3. `sync_status.dart` — enums, error types, `SyncResult`।
4. `sync_repository.dart` — namespaced CRUD, `beginIntent`/`commitIntent`/`abortIntent`, `recoverOnStartup`, bounded `reconcileMetadata`, `detectMissingMetadata`, `validateIdentity` (read-only)।
5. `queue/sync_queue.dart` — pending/processing/retry/failed/completed/cancelled, dedup key, backoff, bounded 5 000।
6. `identity/identity_audit.dart` — read-only audit report (duplicate/missing id)।
7. `lib/main.dart` — ≤ 3 লাইন guarded open (existing 42 box/5 adapter untouched)।
8. ৪টি test file (`test/core/sync/`)।

### Explicitly OUT
network · auth · token · encryption · KDF · serialization/envelope/manifest · user-box write · ID remap · media migration/hash · UI · new dependency · Android/Gradle change।

### Acceptance (summary)
- 42 box + 5 adapter + `pubspec.yaml` unchanged (git diff)।
- Existing 32 test files pass।
- flag off ⇒ ৪ box unopened।
- zero network symbols; zero destructive calls।
- journal R1–R6 recovery idempotent; queue dedup/bounded/FIFO.
- startup delta ≤ 20 ms (flag on), no full scan on launch.

---

## 8. Phase 3 forbidden actions

```text
❌ Dart/UI/model/adapter file modify (except the sanctioned main.dart insert)
❌ Hive box open/create (before approval)
❌ Hive migration / deleteBox / clear / user-box delete
❌ pubspec dependency add/update
❌ AndroidManifest / Gradle / res-xml change
❌ GitHub repo/API/network call (read বা write)
❌ token/credential create, store বা log
❌ encryption/KDF code
❌ ID rewrite সিদ্ধান্ত (audit report-এ সীমাবদ্ধ থাকতে হবে)
❌ git reset / clean / checkout / commit / push
❌ docs/architecture/github_sync/github_sync.zip স্পর্শ বা commit
❌ approved ৫ decision বা ৬ correction-এর semantics পরিবর্তন
```

---

## 9. Future implementation roadmap (Phase 3 → 16)

| Phase | বিষয় | Network? | Gate |
|---|---|---|---|
| 3 | Sync foundation (sidecar/journal/queue/audit) | ❌ | **user approval** |
| 4 | Canonical ID audit & reconciliation (remap যুক্ত) | ❌ | Phase 3 + pre-snapshot + approval |
| 5 | Serialization + privacy filtering (envelope) | ❌ | Phase 3/4 |
| 6 | `GitHubAuthProvider` (PAT/device flow/backend) | ✅ (auth only) | Phase 3 device registry |
| 7 | Encryption & key management (KDF pinned) | ❌ | Phase 5 |
| 8 | GitHub transport (`RemoteTransport`) | ✅ (fixture-first) | Phase 6/7 |
| 9 | First backup & upload queue (write path) | ✅ | Phase 7/8, encryption gate |
| 10 | Download & two-way sync | ✅ | Phase 9 |
| 11 | Conflict resolution (merge engine + Conflict Center) | ✅ | Phase 5/10 |
| 12 | Durable media migration (local) | ❌ | Phase 3, approval |
| 13 | Media backup & restore | ✅ | Phase 12 |
| 14 | Restore & recovery UI/pipeline | ✅ | Phase 9/10 |
| 15 | Background scheduling + connectivity | — | Phase 10, new deps |
| 16 | Security audit, GC hardening, release verification | — | Phase 9–15 |

বিস্তারিত (files/tests/rollback/approval checkpoint): Doc 16।

---

## 10. Important existing source paths

| Path | কেন গুরুত্বপূর্ণ |
|---|---|
| `lib/main.dart` | `Hive.initFlutter()` + 42 `openBox` + 5 adapter — **one call site**; user-modified, সাবধানে |
| `lib/services/hash.dart` | pure-Dart `Sha256`; **শুধু ছোট input** (streaming নয়) |
| `lib/models/{task,note,expense,habit,inbox_item}.dart` + `.g.dart` | ৫টি adapter; canonical `id` field |
| `lib/features/task_manager/repositories/task_manager_boxes.dart` | box-open pattern (`Hive.isBoxOpen` guard) |
| `lib/features/task_manager/repositories/task_trash_repository.dart` | static repository + `Map` payload precedent |
| `lib/features/collection_studio/services/collection_image_store.dart` | durable media root precedent |
| `lib/features/collection_studio/services/collection_backup_service.dart` | module-local JSON export — **sync backup নয়** |
| `lib/services/ai_settings.dart` | feature-flag getter precedent |
| `lib/screens/notes_screen.dart` (~L2482/L2492) | raw picker path bug-এর source (media, Phase 12) |
| `android/app/src/main/AndroidManifest.xml` | `allowBackup`/rules absence — **পরিবর্তন নয়** |
| `test/` | 32 `*_test.dart` (tracked 24); `test/features/task_manager/` 8 untracked |
| `docs/architecture/github_sync/` | এই design set |

---

## 11. Safe commands (read-only)

```powershell
git status --porcelain
git log --oneline -5
git diff --stat
git diff -- lib/main.dart
Get-ChildItem docs\architecture\github_sync -File | Select-Object Name,Length
Select-String -Path docs\architecture\github_sync\*.md -Pattern 'pattern'
Get-Content docs\architecture\github_sync\14_FINAL_CONSISTENCY_AUDIT.md
flutter --version
flutter analyze            # read-only, network লাগতে পারে না
flutter test               # read-only; ধীর, quota-সাশ্রয়ী নয়
```

> Windows PowerShell console বাংলা ম্যাংগেল করে — output যাচাইয়ে codepoint/`Select-String` ব্যবহার করুন; U+0964 (`।`) false positive।

## 12. Must-NOT-run commands

```powershell
git reset --hard          ❌
git clean -fd             ❌
git checkout -- .         ❌
git stash drop / clear    ❌
git push / commit         ❌ (auto)
flutter pub get / upgrade ❌ (dependency change)
flutter clean             ❌ (build artifact delete — user work-এ অপ্রয়োজনীয়)
Remove-Item / del / rmdir (repo-তে) ❌
Hive.deleteBoxFromDisk / box.clear / box.delete  ❌
dart run build_runner build ❌ (generated model overwrite)
```

---

## 13. Git state & user work protection

```text
root:    D:/FLUTTER/PARSONAL/lifeos-main
branch:  main
HEAD:    751dea7 "First"
remote:  github.com/mdtouajhasanshounto/lifeos.git
```

Working tree (এই session-এ **স্পর্শ করা হয়নি**):

```text
 M lib/main.dart
 M lib/screens/tasks_screen.dart
D  test/features/collection_studio/dashboard_lifecycle_test.dart   (staged delete)
?? docs/architecture/        (এই design set — untracked)
?? docs/sync/                (আগের user docs — untracked)
?? lib/features/task_manager/ (29 files, untracked)
?? test/features/task_manager/ (8 test files, untracked)
```

Rules:
- এই modified/untracked user work **কখনো revert/delete/stage/commit নয়**।
- `docs/architecture/github_sync/github_sync.zip` = user snapshot; untouchable।
- নতুন doc লিখলে untracked-ই থাকবে; auto-commit নেই।
- Commit/push শুধু user-এর explicit নির্দেশে।

---

## 14. What has NOT been implemented

| # | Not implemented | Note |
|---|---|---|
| 1 | কোনো sync code (`lib/core/sync/*`) | শুধু blueprint |
| 2 | ৪টি sidecar box create/open | শুধু schema design |
| 3 | কোনো Hive migration / adapter | শূন্য |
| 4 | GitHub auth/transport/API/repo | শূন্য (design reference only) |
| 5 | Encryption/KDF/Recovery Key | শূন্য |
| 6 | Serialization/envelope/manifest generation | শূন্য |
| 7 | Media migration/upload/download | শূন্য |
| 8 | Conflict resolution engine/UI | শূন্য |
| 9 | Restore pipeline/UI | শূন্য |
| 10 | ID reconciliation (rewrite) | শুধু Phase 3 audit plan |
| 11 | Android backup config change | ইচ্ছাকৃতভাবে অপরিবর্তিত (O-02) |
| 12 | Dependency additions | `pubspec.yaml` অপরিবর্তিত |
| 13 | Background scheduling/connectivity | শূন্য (Phase 15) |
| 14 | Tests for sync | শুধু test plan (Doc 11/15/16) |

---

## 15. Exact next step

**একটাই পরবর্তী কাজ:** user-এর **explicit approval** নিয়ে **Phase 3** শুরু করা — এবং *শুধু* Doc 15 §7/§11-এ তালিকাভুক্ত file।

Approval message-এ থাকা উচিত:
1. "Phase 3 implementation approved" (স্পষ্ট ভাষায়)।
2. Doc 15 §13-এর P3-Q1…P3-Q5-এর উত্তর (flag default off, manual first audit, adaptive chunk, journal retention, self-device fields)।
3. Phase 4 starts না — শুধু Phase 3।

Approval ছাড়া বিকল্প next step: শুধু documentation/spec পড়া ও প্রশ্নের উত্তর।

---

## 16. Ready-to-paste prompt (পরবর্তী OpenCode session-এর জন্য)

```text
You are continuing the LifeOS Flutter project (offline-first Hive app) at
D:\FLUTTER\PARSONAL\lifeos-main.

READ FIRST (in this order, do not re-read everything else):
1. docs/architecture/github_sync/17_OPENCODE_HANDOFF.md   (this handoff)
2. docs/architecture/github_sync/15_PHASE_3_IMPLEMENTATION_BLUEPRINT.md
3. docs/architecture/github_sync/14_FINAL_CONSISTENCY_AUDIT.md
4. docs/architecture/github_sync/10_IMPLEMENTATION_ROADMAP.md (Phase 3 section)

STATE: Phase 1 done, Phase 2 design + 6 corrections done, Phase 2 independent
verification = PASS WITH WARNINGS (0 blocking, 11 fixed, 4 open), Phase 3
blueprint + master checklist + handoff written. Phase 3 implementation is
NOT approved and NOT started.

BINDING DECISIONS (do not change):
- 4 sidecar boxes (sync_metadata, sync_queue, sync_conflicts, sync_devices);
  existing 42 Hive boxes + 5 adapters unchanged.
- embedded `id` is canonical; Hive auto-key never rewritten.
- only explicitly saved Inbox syncs; clipboard + precise lat/lng excluded.
- media = verified durable migration; original preserved until verified.
- dev PAT + OAuth Device Flow + backend token exchange behind GitHubAuthProvider.

BINDING CORRECTIONS: GC device-trust-gated; reversible merge semantics; causal
version-vector revision; Android OS backup audited (config NOT changed);
deterministic recoverable ID reconciliation; KDF pinned + fail-closed.

DATA-SAFETY RULES (override everything):
- Do not modify Dart source, models, adapters, UI, pubspec, Android/Gradle.
- Do not open/create Hive boxes, run migrations, write user data.
- Do not delete/rename files. No git reset/clean/checkout. No auto-commit/push.
- Do not touch docs/architecture/github_sync/github_sync.zip.
- Do not make network requests or create credentials.
- Protect the existing dirty working tree (lib/main.dart, tasks_screen.dart,
  staged test delete, untracked docs/architecture, docs/sync,
  lib/features/task_manager, test/features/task_manager).

TASK: Wait. Do not implement anything yet. First confirm you have understood
the handoff and ask for explicit Phase 3 approval. If approval is given, follow
15_PHASE_3_IMPLEMENTATION_BLUEPRINT.md §7 and §11 exactly, nothing more.

Report at the end: files changed, tests run, git status, and explicitly confirm
no network / no user-data write / no destructive command.
```

---

**Handoff শেষ। Phase 3 implementation-এর জন্য explicit user approval ছাড়া কিছুই করবেন না।**
