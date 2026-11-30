# 16 — Master Implementation Checklist (Phase 3 → Phase 16)

> **CONSOLIDATED ROADMAP — কোনো implementation নয়।**
> Doc 10-এর phase definitions-এর সাথে **হুবহু traceable**; এখানে প্রতিটি phase-এর জন্য objective, dependency, expected files, data-safety, unit/integration/device tests, acceptance, rollback ও **approval checkpoint** এক জায়গায়।
>
> **নিয়ম:** প্রতিটি phase আলাদা approval-gated। এক phase-এর approval পরের phase-কে authorize করে না। কোনো phase নিজের scope বাড়াতে পারবে না।

---

## 0. Global rules (সব phase-এ প্রযোজ্য)

| # | Rule |
|---|---|
| G1 | Phase শুরুর আগে user-এর explicit written approval; approval-এ phase number উল্লেখ থাকতে হবে |
| G2 | আগের phase-এর acceptance ১০০% pass না হলে পরের phase শুরু নিষিদ্ধ |
| G3 | প্রতিটি phase-এ "Files expected to change" তালিকার বাইরে file touch নিষিদ্ধ |
| G4 | user box-এ destructive operation (`clear`, `deleteBox`, bulk delete) কখনো নয় |
| G5 | প্রতিটি phase-এর শেষে: `git status`, test run, data-safety statement, rollback proof |
| G6 | Commit/push শুধু user-এর আলাদা নির্দেশে |
| G7 | নতুন dependency শুধু সেই phase-এ যেখানে তালিকাভুক্ত; এক phase-এ একাধিক বড় dependency নয় |
| G8 | প্রতি phase-এ "no silent data loss" invariant: হয় operation সম্পূর্ণ, নয়তো reversible |
| G9 | `docs/architecture/github_sync/github_sync.zip` কখনো স্পর্শ/commit নয় |
| G10 | O-02 (Android backup config) ও O-04 (release signing) আলাদা approval-সাপেক্ষে; কোনো sync phase-এ নয় |

**Legend:** ✅ measurable pass · ⛔ blocking gate · 🔒 data-safety critical

---

## Phase 3 — Sync foundation (sidecar, journal, queue)

| Field | Detail |
|---|---|
| **Objective** | ৪টি sidecar box + `SyncRepository` + write-ahead journal + bounded local queue + read-only identity audit। **নেটওয়ার্ক নেই, serialization নেই, user-box write নেই** |
| **Dependencies** | Phase 2 docs (01–17); নতুন package নেই |
| **Files** | `NEW lib/core/sync/{sync_boxes,sync_models,sync_status,sync_repository}.dart`, `NEW lib/core/sync/queue/sync_queue.dart`, `NEW lib/core/sync/identity/identity_audit.dart`, `MOD lib/main.dart` (≤ 3 lines), `NEW test/core/sync/{sync_repository,sync_queue,journal_recovery,identity_audit}_test.dart` |
| **Data safety 🔒** | user box read-only; কোনো `deleteBox`/`clear` নয়; journal ছাড়া multi-key write নয়; ID rewrite নয়; flag off ⇒ box inert |
| **Unit tests** | box schema; key-encoding collision; `saveMeta` idempotent; CAS (`expectedRev`); queue dedup/bounded/FIFO; journal state machine; audit mutates nothing |
| **Integration tests** | R1–R6 crash recovery (simulated kill at 6 points); double `recoverOnStartup`; flag toggle; 10k-record reconcile resume |
| **Device tests** | low-end startup delta ≤ 20 ms; enable→kill→resume; storage-full behavior |
| **Acceptance ⛔** | 42 box + 5 adapter + `pubspec.yaml` unchanged; existing 32 tests pass; zero network/destructive symbols; 4 box schema v1 documented; crash tests pass |
| **Rollback** | flag off (L1) → code revert (L2) → sidecar rename archive (L3)। user data untouched |
| **Approval** | ⛔ শুরু করার আগে **explicit Phase 3 approval** + Doc 15 §13-এর P3-Q1…Q5-এর উত্তর |

> বিস্তারিত: Doc 15।

---

## Phase 4 — Canonical ID audit & reconciliation

| Field | Detail |
|---|---|
| **Objective** | Audit → deterministic owner নির্ধারণ → reconciliation set atomic apply → idempotent persist; duplicate/missing/cross-device same-id handle |
| **Dependencies** | Phase 3 (metadata, idmap, journal) |
| **Files** | `NEW lib/core/sync/identity/{identity_resolver,id_rules,reconciliation_set,id_registry}.dart`, `MOD lib/core/sync/sync_repository.dart`, `NEW test/core/sync/{identity_resolver,identity_duplicates,identity_interrupted}_test.dart` |
| **Data safety 🔒** | pre-snapshot **ছাড়া remap নিষিদ্ধ** (Doc 09 §6.2); কোনো record delete নয়; Hive key অপরিবর্তিত; foreign reference silent rewrite নয় (ambiguous ⇒ conflict notice); journal-ভিত্তিক resume |
| **Unit tests** | deterministic owner (earliest `createdAt` → lowest key); collision group mapping; relation set (notes_media/note_meta/notes_versions/ai_trees/task_profiles/task_covers/task_versions); second run 0 change |
| **Integration tests** | interrupted remap → resume/rollback; cross-device same-id/different-record; snapshot restore |
| **Device tests** | 10k records remap < 2 min; battery/thermal acceptable; force-kill mid-remap |
| **Acceptance ⛔** | pre-snapshot verified; `reconcileRunId` idempotent; 0 record loss; all child refs intact; rollback drill pass |
| **Rollback** | snapshot restore + journal rollback; runId-based abort |
| **Approval** | ⛔ typed confirmation (`RECONCILE`) + snapshot preview |

---

## Phase 5 — Serialization & privacy filtering

| Field | Detail |
|---|---|
| **Objective** | Hive → envelope → canonical JSON → hash; allowlist + forbidden-key guard; deterministic shard grouping। **network নেই** |
| **Dependencies** | Phase 3, 4 |
| **Files** | `NEW lib/core/sync/{module_registry,privacy_policy}.dart`, `NEW lib/core/sync/serialization/{record_envelope,backup_serializer,canonical_json}.dart`, `NEW lib/core/sync/serialization/modules/{money,tasks,notes,habits,inbox,deen,collections,settings}.dart`, `NEW test/core/sync/serialization/*_test.dart`, `NEW test/core/sync/privacy/*_test.dart` |
| **Data safety 🔒** | forbidden key (`lat`, `lng`, `clipboard`, `vault`, `pin`, `token`) ⇒ upload block; unknown field preserve; redaction test-এ প্রমাণিত |
| **Unit tests** | canonical JSON stability; envelope round-trip; 8 module serializers; exclusion list; sharding determinism; hash reproducibility |
| **Integration tests** | full-box serialize → no forbidden field in output; unknown-field forward compat |
| **Device tests** | 10k records serialize < 30 s; memory ≤ 40 MB |
| **Acceptance ⛔** | privacy test 100%; serialize is pure (no box write); Doc 03 §10 allowlist সম্পূর্ণ |
| **Rollback** | feature flag off; serialization code inert; no data mutation |
| **Approval** | ⛔ Phase 5 approval (privacy policy review সহ) |

---

## Phase 6 — GitHub authentication provider

| Field | Detail |
|---|---|
| **Objective** | `GitHubAuthProvider` + dev PAT + OAuth Device Flow + secure storage + backend exchange stub |
| **Dependencies** | Phase 3 (device registry) |
| **Files** | `NEW lib/core/sync/auth/{github_auth_provider,pat_auth_provider,device_flow_auth_provider,backend_exchange_auth_provider,auth_session,token_store}.dart`, `MOD pubspec.yaml` (+ `flutter_secure_storage`), `NEW test/core/sync/auth/*_test.dart` |
| **Data safety 🔒** | token কখনো log/backup/plaintext নয়; disconnect ⇒ token purge; encryption key নয় (আলাদা) |
| **Unit tests** | provider interface; PAT flow; device-flow polling/expiry; token refresh; scope check |
| **Integration tests** | mocked HTTP only; no real repo write; disconnect cleanup |
| **Device tests** | Keystore-backed storage; app uninstall/reinstall behaviour |
| **Acceptance ⛔** | zero token in logs (grep); storage encrypted; revoke path works; **real repo-তে কোনো write test নয়** |
| **Rollback** | provider swap (`PatAuthProvider`→stub); token delete-safe |
| **Approval** | ⛔ Phase 6 approval + OAuth app/client-id সিদ্ধান্ত |

---

## Phase 7 — Encryption & key management

| Field | Detail |
|---|---|
| **Objective** | KDF pinned profiles + file envelope + Recovery Key lifecycle; fail-closed |
| **Dependencies** | Phase 5 (canonical bytes); `cryptography` dependency |
| **Files** | `NEW lib/core/sync/security/{encryption_service,key_store,key_derivation,kdf_profiles,recovery_key,file_envelope}.dart`, `MOD pubspec.yaml`, `NEW test/core/sync/security/*_test.dart` |
| **Data safety 🔒** | RK কখনো upload নয়; unsupported `kdfProfileId` ⇒ abort; silent downgrade নয়; wrong key ⇒ no write |
| **Unit tests** | KDF vector test (pinned params); encrypt/decrypt round-trip; profile mismatch; RK checksum; nonce uniqueness |
| **Integration tests** | old-backup compatibility; corruption detection; key rotation/re-issue |
| **Device tests** | low-RAM profile (**O-03**); 2 GB device; large shard (512 KB) |
| **Acceptance ⛔** | KDF vector locked; fail-closed proven; Doc 07 §3.1/§7.1 fully implemented |
| **Rollback** | crypto flag off; old plaintext path **নেই** ⇒ upload disabled (safe state) |
| **Approval** | ⛔ Phase 7 approval + passphrase UX সিদ্ধান্ত |

---

## Phase 8 — GitHub transport

| Field | Detail |
|---|---|
| **Objective** | `RemoteTransport` + `GitHubTransport`: ref/manifest/blob/tree/commit, ETag, retry, rate limit, error taxonomy। **user data upload নয়** (fixture only) |
| **Dependencies** | Phase 6, 7 |
| **Files** | `NEW lib/core/sync/transport/{remote_transport,github_transport,github_models,retry_policy,rate_limiter}.dart`, `MOD pubspec.yaml` (+ direct `http`), `NEW test/core/sync/transport/*_test.dart` |
| **Data safety 🔒** | real repo-তে write test নয়; test repo/fixture; commit atomicity proof; ref race handling |
| **Unit tests** | commit batch payload; ETag/304; retry/backoff; rate-limit headers; error mapping |
| **Integration tests** | mock server; recorded fixtures; concurrent ref change; partial failure |
| **Device tests** | airplane-mode behavior; slow network; large commit |
| **Acceptance ⛔** | provider-agnostic interface; no secrets in code; commit rollback-safe |
| **Rollback** | transport stub; no remote mutation from app |
| **Approval** | ⛔ Phase 8 approval + test repo designation |

---

## Phase 9 — First backup & upload queue (write path)

| Field | Detail |
|---|---|
| **Objective** | Identity scan → serialize → encrypt → batched commit → verify → `markSynced` (end-to-end write) |
| **Dependencies** | Phase 3–8 |
| **Files** | `NEW lib/core/sync/{sync_engine,sync_coordinator,change_detector}.dart`, `NEW lib/core/sync/integrity/integrity_validator.dart`, `NEW lib/core/sync/ui/sync_settings_screen.dart`, `MOD lib/main.dart`, `NEW test/core/sync/upload/*_test.dart` |
| **Data safety 🔒** | verify-before-`markSynced`; failed upload কখনো synced নয়; watcher suppression; user box write নয় (Phase 9-এ শুধু read) |
| **Unit tests** | upload plan; batch size; hash verify; `markSynced` gating; duplicate prevention |
| **Integration tests** | interrupted upload → retry idempotent; commit ack lost → hash match ⇒ synced |
| **Device tests** | 1000 records first backup; background interruption; storage/network flap |
| **Acceptance ⛔** | remote manifest verifiable; 0 false-synced; resume works; encryption gate active (Phase 7 না হলে upload বন্ধ) |
| **Rollback** | disable sync + mark dirty; remote data untouched |
| **Approval** | ⛔ Phase 9 approval + repo private/public সিদ্ধান্ত (Q5) |

---

## Phase 10 — Download & two-way sync

| Field | Detail |
|---|---|
| **Objective** | Manifest diff → index/shard download → decrypt → verify → staged apply; fast-forward + converged cases |
| **Dependencies** | Phase 9 |
| **Files** | `MOD lib/core/sync/sync_engine.dart`, `NEW lib/core/sync/apply/record_applier.dart`, `MOD lib/core/sync/change_detector.dart`, `NEW test/core/sync/download/*_test.dart`, `NEW test/integration/two_device_sim_test.dart` |
| **Data safety 🔒** | staged apply + journal + rollback; failed download local corrupt করে না; suppressed watcher |
| **Unit tests** | diff algorithm; staged apply; rollback; hash verify; tombstone apply |
| **Integration tests** | two temp Hive dirs converge; interrupted apply; duplicate download |
| **Device tests** | 10k record pull; low storage; kill mid-apply |
| **Acceptance ⛔** | convergence test pass; 0 partial corruption; journal replay clean |
| **Rollback** | staged dir discard + journal abort; local data intact |
| **Approval** | ⛔ Phase 10 approval |

---

## Phase 11 — Conflict resolution

| Field | Detail |
|---|---|
| **Objective** | Causal merge (VV/base) + correct policies (eventState/threeWaySet/sessionUnion) + conflict copy + Conflict Center |
| **Dependencies** | Phase 10 |
| **Files** | `NEW lib/core/sync/conflict/{conflict_resolver,causal_order,merge_rules,conflict_copy}.dart`, `NEW lib/core/sync/ui/conflict_center_screen.dart`, `NEW test/core/sync/conflict/*_test.dart` |
| **Data safety 🔒** | unsafe OR/MAX নয়; base absent ⇒ auto-merge নয়; conflicted copy preserve; no silent loss |
| **Unit tests** | Doc 05 §4.1–4.9 matrix; uncompletion; tag removal; focus session id; copy bound |
| **Integration tests** | concurrent incompatible updates recoverable; conflict copy limits (3/24h) |
| **Device tests** | 100-conflict UI; resolve flow; undo |
| **Acceptance ⛔** | full merge matrix pass; 0 data loss; Doc 11 CR matrix pass |
| **Rollback** | resolver off ⇒ conflicts queued, no auto-merge |
| **Approval** | ⛔ Phase 11 approval |

---

## Phase 12 — Durable media migration (local)

| Field | Detail |
|---|---|
| **Objective** | Notes picker/cache path → durable `<docs>/lifeos_media/`; ৮-ধাপ verified migration; original preserved |
| **Dependencies** | Phase 3, 5 |
| **Files** | `NEW lib/core/sync/media/{media_index,media_hasher,media_migrator}.dart`, `NEW test/core/sync/media/migration_test.dart` |
| **Data safety 🔒** | originals verified হওয়া পর্যন্ত delete নয়; missing media ⇒ reference delete নয়; journal + rollback |
| **Unit tests** | ৮-ধাপ state machine; hash streaming; failure matrix; ref update ordering |
| **Integration tests** | temp files: copy→verify→ref update→safe delete; crash at each step |
| **Device tests** | 500 media files; storage full; app kill mid-migration |
| **Acceptance ⛔** | 0 orphan/corrupt ref; original preserved where unverified; Doc 08 §5.2 pass |
| **Rollback** | ref revert from journal; new copies pruned after verify |
| **Approval** | ⛔ Phase 12 approval (ক্ষতিকর path rewrite) |

---

## Phase 13 — Media backup & restore

| Field | Detail |
|---|---|
| **Objective** | Content-addressed media upload/download; sha refs in notes/collections payloads |
| **Dependencies** | Phase 12, 11 |
| **Files** | `NEW lib/core/sync/media/media_manager.dart`, `MOD lib/core/sync/serialization/modules/notes.dart`, `MOD lib/core/sync/serialization/modules/collections.dart`, `NEW test/core/sync/media/*_test.dart` |
| **Data safety 🔒** | no transcode default; dedupe by sha; interrupted upload/download recoverable; refcount GC verify-first |
| **Unit tests** | sha dedupe; chunk upload; download verify; refcount |
| **Integration tests** | media round-trip across two temp dirs; missing blob placeholder |
| **Device tests** | 200 MB media; slow network; low storage |
| **Acceptance ⛔** | no duplicate blobs; missing media ⇒ placeholder + restore path |
| **Rollback** | media sync off; local files untouched |
| **Approval** | ⛔ Phase 13 approval |

---

## Phase 14 — Restore & recovery

| Field | Detail |
|---|---|
| **Objective** | Merge/Selective/Replace restore pipeline + preview + safety snapshot + rollback + wizard |
| **Dependencies** | Phase 10, 13 |
| **Files** | `NEW lib/core/sync/restore/{restore_manager,restore_plan,safety_snapshot}.dart`, `NEW lib/core/sync/ui/restore_wizard.dart`, `NEW test/core/sync/restore/*_test.dart` |
| **Data safety 🔒** | snapshot fail ⇒ abort; no silent overwrite; `Replace` double-confirm (typed `RESTORE`); journal + rollback |
| **Unit tests** | plan generation; selective module; snapshot integrity; rollback idempotent |
| **Integration tests** | crash matrix (Doc 09 §13); interrupted apply; rollback after partial |
| **Device tests** | full restore 10k records; low storage; kill mid-restore |
| **Acceptance ⛔** | preview accurate; snapshot always; rollback drill pass; 0 silent overwrite |
| **Rollback** | one-tap rollback to snapshot |
| **Approval** | ⛔ Phase 14 approval |

---

## Phase 15 — Background sync & reliability

| Field | Detail |
|---|---|
| **Objective** | Connectivity monitor + WorkManager/JobScheduler + retry/backoff orchestration |
| **Dependencies** | Phase 9–14 |
| **Files** | `NEW lib/core/sync/scheduling/{connectivity_monitor,sync_scheduler}.dart`, `NEW android/.../SyncWorker.kt` (or plugin integration), `MOD android/app/src/main/AndroidManifest.xml` (permissions, review), `MOD pubspec.yaml` (+ `connectivity_plus`, `workmanager` optional), `NEW test/core/sync/scheduling/*_test.dart` |
| **Data safety 🔒** | background task কখনো force-apply নয়; battery/storage guard; OS-killed task resume-safe |
| **Unit tests** | scheduler policy; backoff; connectivity transitions |
| **Integration tests** | simulated offline→online; repeated wakeups idempotent |
| **Device tests** | Doze mode; OEM battery killers; reboot persistence |
| **Acceptance ⛔** | no duplicate work; battery budget; manifest change reviewed (আলাদা approval) |
| **Rollback** | scheduler disable; manifest revert |
| **Approval** | ⛔ Phase 15 approval + **Android config change approval (O-02 merged decision)** |

---

## Phase 16 — Security & multi-device validation

| Field | Detail |
|---|---|
| **Objective** | Security audit, GC hardening validation, multi-device matrix, runbook, release verification |
| **Dependencies** | সব phase |
| **Files** | `NEW test/security/*_test.dart`, `NEW test/integration/multi_device_matrix_test.dart`, `NEW docs/architecture/github_sync/RUNBOOK.md`, `MOD code only for bugfix (no architecture change)` |
| **Data safety 🔒** | full disaster-recovery drill; archive corruption fail-closed proven; revoked device re-entry gate |
| **Unit tests** | security invariants (no token leak, no RK upload, KDF fail-closed) |
| **Integration tests** | 3-device matrix; GC + stale device + re-entry; archive corruption |
| **Device tests** | OS auto-backup interaction (**O-01/O-02**); migration device→device; release build signing (**O-04**, আলাদা) |
| **Acceptance ⛔** | 14 guarantees re-verified (11 ✅ + 3 partial documented); no open High security finding |
| **Rollback** | N/A (audit phase); findings ⇒ bugfix-only |
| **Approval** | ⛔ Phase 16 approval (release gate) |

---

## Cross-phase dependency graph

```mermaid
flowchart LR
  P3[3 foundation] --> P4[4 ID]
  P3 --> P5[5 serialize]
  P4 --> P5
  P3 --> P6[6 auth]
  P5 --> P7[7 crypto]
  P6 --> P8[8 transport]
  P7 --> P8
  P8 --> P9[9 upload]
  P9 --> P10[10 download]
  P10 --> P11[11 conflict]
  P3 --> P12[12 media migrate]
  P12 --> P13[13 media sync]
  P11 --> P13
  P10 --> P14[14 restore]
  P13 --> P14
  P14 --> P15[15 background]
  P15 --> P16[16 security]
```

> **Critical path:** 3 → 4 → 5 → 7 → 8 → 9 → 10 → 11 → 14 → 15 → 16।
> Phase 6 (auth) ও Phase 12 (media migration) parallel-eligible; কিন্তু **প্রতিটি আলাদা approval**।

---

## Phase gate summary

| Phase | Network | User-box write | Dependency change | Android config | Approval |
|---|---|---|---|---|---|
| 3 | ❌ | ❌ | ❌ | ❌ | **এখনই প্রয়োজন** |
| 4 | ❌ | ✅ (remap, snapshot-সহ) | ❌ | ❌ | ⛔ |
| 5 | ❌ | ❌ | ❌ | ❌ | ⛔ |
| 6 | ✅ (auth only) | ❌ | ✅ | ❌ | ⛔ |
| 7 | ❌ | ❌ | ✅ | ❌ | ⛔ |
| 8 | ✅ | ❌ | ✅ | ❌ | ⛔ |
| 9 | ✅ | ❌ | ❌ | ❌ | ⛔ |
| 10 | ✅ | ✅ | ❌ | ❌ | ⛔ |
| 11 | ✅ | ✅ | ❌ | ❌ | ⛔ |
| 12 | ❌ | ✅ (path rewrite) | ❌ | ❌ | ⛔ |
| 13 | ✅ | ❌ | ❌ | ❌ | ⛔ |
| 14 | ✅ | ✅ (restore) | ❌ | ❌ | ⛔ |
| 15 | ✅ | ❌ | ✅ | ✅ | ⛔ |
| 16 | ✅ (audit) | ❌ | ❌ | ❌ | ⛔ |

---

## Compliance with Doc 10 (traceability)

| Doc 10 section | এখানে |
|---|---|
| Phase 3 (L57–100) | Phase 3 (Doc 15-এ বিস্তারিত) |
| Phase 4 (L102–154) | Phase 4 |
| Phase 5 (L156–202) | Phase 5 |
| Phase 6 (L204–250) | Phase 6 |
| Phase 7 (L252–304) | Phase 7 |
| Phase 8 (L306–351) | Phase 8 |
| Phase 9 (L353–398) | Phase 9 |
| Phase 10 (L400–443) | Phase 10 |
| Phase 11 (L445–488) | Phase 11 |
| Phase 12 (L490–534) | Phase 12 |
| Phase 13 (L536–577) | Phase 13 |
| Phase 14 (L579–625) | Phase 14 |
| Phase 15 (L627–668) | Phase 15 |
| Phase 16 (L670–710) | Phase 16 |

> Doc 10-এর objective/acceptance-এর সাথে কোনো semantic পার্থক্য নেই; এখানে শুধু unit/integration/device test ও approval gate স্পষ্টভাবে আলাদা করা হয়েছে।

---

**শেষ কথা:** Phase 3 ছাড়া কোনো phase approved নয়। Phase 3-ও approved নয় — **user approval pending**।
