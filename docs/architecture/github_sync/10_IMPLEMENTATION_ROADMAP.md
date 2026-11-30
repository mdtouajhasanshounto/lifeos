# 10 — Implementation Roadmap

> DESIGN ONLY. নিচের কোনো phase শুরু করা হয়নি। প্রতিটি phase আলাদাভাবে testable, deployable এবং reversible হওয়ার জন্য ভাঙা হয়েছে।
>
> **Phase 3 শুরু করার আগে user-এর explicit approval লাগবে।**

---

## 0. Phase map (prompt-এর suggested sequence থেকে সামান্য পুনর্বিন্যাস)

| এই roadmap | Prompt-এর phase | কেন বদল |
|---|---|---|
| 3 Foundation | 3 | একই |
| 4 Identity | 4 | একই |
| 5 Serialization + Privacy | 5 | একই |
| 6 Auth | 6 | একই |
| **7 Encryption** | (prompt-এ আলাদা নেই; 5/7-এ implied) | **upload-এর আগে বাধ্যতামূলক**; transport-এর আগে হলে test করা সহজ |
| 8 Transport | 7 | একই (এক ধাপ পিছিয়েছে) |
| 9 First backup + upload | 8 | একই |
| 10 Download + two-way | 9 | একই |
| 11 Conflict | 10 | একই |
| 12 Media migration | 11 | একই |
| 13 Media backup/restore | 12 | একই |
| 14 Restore & recovery | 13 | একই |
| 15 Background & reliability | 14 | একই |
| 16 Security & multi-device validation | 15 | শেষ hardening আলাদা রাখা হলো |

**Dependency chain:** 3 → 4 → 5 → 6 → 7 → 8 → 9 → 10 → 11 → (12 ∥ 14-partial) → 13 → 14 → 15 → 16।

### 0.1 Correction-driven scope additions (Correction 1–6)

| Correction | Primary phase | Additional scope (এই roadmap-এ অন্তর্ভুক্ত) |
|---|---|---|
| 1 — Tombstone GC + device trust | 3 (schema), 10/11 (gates) | `sync_devices` state machine (active/stale/revoked/re-enrolled), `gcEpoch`/`minRetainedGeneration`, pre-GC archive, re-entry gate |
| 2 — Merge semantics | 11 | `threeWayScalar`, `eventState`, `threeWaySet`, `sessionUnion`; completion/uncompletion; derived `actualMinutes` |
| 3 — Causal revision | 3/5/10/11 | per-record `versionVector`, `baseHash`, `baseFieldHashes`; dominance classification |
| 4 — Android OS backup | 3 (policy review), 16 (verification) | read-only audit done; config change আলাদা approval-সাপেক্ষে (এই task-এ নয়) |
| 5 — Canonical ID reconciliation | 4 | deterministic owner, cross-device `idRegistry`, reconciliation set, pre-snapshot + journal resume |
| 6 — KDF parameter review | 7 | `kdfProfileId` + pinned params, fail-closed allocation, old-backup compatibility, RK re-issue |

> এই additions ছাড়া সংশ্লিষ্ট phase-এর acceptance সম্পূর্ণ নয়। কোনো phase-এ correction bypass করা যাবে না।

---

## 1. Cross-phase rules

1. **Feature flag:** `syncEnabled` (default `false`) — সব নতুন path এর পিছনে। Flag off ⇒ existing app behaviour byte-for-byte অপরিবর্তিত।
2. **No destructive migration কখনো:** কোনো phase-এ user box recreate/clear নয়।
3. **Additive only:** নতুন box, নতুন file, নতুন optional map key। Existing model/adapter অপরিবর্তিত (Decision 1)।
4. **Every phase-এ rollback:** git revert + flag off + sidecar box delete (user data untouched)।
5. **Definition of Done:** unit + integration test pass, `flutter analyze`-এ নতুন issue শূন্য, manual smoke (offline startup, existing module CRUD)।
6. **প্রতি phase-এ privacy regression test** (forbidden keys absent)।
7. **প্রতি phase-এ low-end perf budget:** startup delta < 150 ms, memory delta < 20 MB, no main-thread > 16 ms jank।

---

## Phase 3 — Sync foundation (metadata, queue, journal)

### Objective
চারটি sidecar box ও repository-layer তৈরি করা — **কোনো network নেই, কোনো serialization নেই**। শুধু local bookkeeping ও crash-safe journal।

### Files likely to change
```text
NEW  lib/core/sync/sync_models.dart              (RecordMeta, QueueJob, ConflictEntry, DeviceRecord, JournalEntry)
NEW  lib/core/sync/sync_status.dart              (SyncState, SyncResult, error codes)
NEW  lib/core/sync/sync_repository.dart          (namespaced read/write, journal API)
NEW  lib/core/sync/queue/sync_queue.dart         (bounded queue, coalescing)
MOD  lib/main.dart                               (open 4 boxes when flag on; no migration)
NEW  test/core/sync/sync_repository_test.dart
NEW  test/core/sync/sync_queue_test.dart
NEW  test/core/sync/journal_recovery_test.dart
```

### Dependencies
Phase 2 design docs (এই directory)। কোনো নতুন package নয়।

### Risks
| Risk | Mitigation |
|---|---|
| Sidecar write user data-র সাথে diverge | journal + hash reconcile (Phase 5-এ পূর্ণ) |
| Queue unbounded → disk | max 5000 + coalescing + compaction |
| Startup slowdown | lazy open behind flag; 4 box open < 20 ms |

### Tests
- box open/idempotent put
- key namespace collision (`rec|box|id` with special chars in id)
- queue coalesce/ordering/limit
- journal write → crash simulation → recovery no-op/rollback
- flag off ⇒ box খোলা হয় না

### Acceptance
- [ ] 4 box schema documented + implemented
- [ ] repository API-তে user box-এ কোনো write নেই
- [ ] crash-recovery test pass
- [ ] existing test suite (32 files in current working tree) unaffected

### Rollback
Flag off + 4 box unopened; শুধু নতুন file delete (user data untouched)।

---

## Phase 4 — Canonical ID audit & reconciliation

### Objective
প্রতিটি syncable record-এর canonical id নির্ধারণ ও persist; duplicate/missing **ও cross-device same-id** handle; reconciliation set atomic; **idempotent**।

### Files likely to change
```text
NEW  lib/core/sync/identity/identity_resolver.dart
NEW  lib/core/sync/identity/id_rules.dart
NEW  lib/core/sync/identity/reconciliation_set.dart
NEW  lib/core/sync/identity/id_registry.dart        (remote idOwner cache)
MOD  lib/core/sync/sync_repository.dart             (idmap + reconcileRunId)
NEW  test/core/sync/identity_resolver_test.dart
NEW  test/core/sync/identity_duplicates_test.dart
NEW  test/core/sync/identity_interrupted_test.dart
```

### Dependencies
Phase 3 (metadata, idmap, journal)।

### Risks
| Risk | Mitigation |
|---|---|
| Duplicate id → record merge ভুল | কখনো merge নয়; deterministic owner, অন্যটি নতুন UUID + reconciledFrom |
| Millis id দুই device-এ collision | remote `idOwner` + lower-deviceTag tie-break + conflict copy |
| Reconciliation বারবার নতুন UUID | persist; idempotent; `reconcileRunId` |
| Related refs ভেঙে যাওয়া | reconciliation set + child duplication + journal |
| Interrupted remap | encrypted pre-snapshot + resume/rollback |
| `qr_history` synthetic id ভুল | content hash ভিত্তিক, hiveKey নয় |

### Tests
- unique id unchanged
- missing id → synthetic, stable across scans
- duplicate same-content → duplicate-of (delete নয়)
- duplicate different-content → new UUID + mapping
- earliest `createdAt` owner; tie → lowest key
- cross-device simultaneous claim → deterministic owner + loser copy
- child refs resolve for owner and remapped id
- crash mid-set → resume/rollback, no half-rename
- rescan after persist → zero changes
- 10k record scan perf (< 2 s low-end target)

### Acceptance
- [ ] 100% syncable record-এ canonical id
- [ ] zero data loss in duplicate scenarios
- [ ] reconciliation set atomic + idempotent
- [ ] pre-snapshot mandatory; interrupted run resumable
- [ ] report UI data available

### Rollback
`idmap`/`rec` namespace clear (user boxes untouched); resolver off।

---

## Phase 5 — Serialization & privacy filtering

### Objective
Hive → envelope → canonical JSON → hash; allowlist + forbidden-key guard; shard grouping। **network নেই**।

### Files likely to change
```text
NEW  lib/core/sync/module_registry.dart
NEW  lib/core/sync/privacy_policy.dart
NEW  lib/core/sync/serialization/record_envelope.dart
NEW  lib/core/sync/serialization/backup_serializer.dart
NEW  lib/core/sync/serialization/canonical_json.dart
NEW  lib/core/sync/serialization/modules/{money,tasks,notes,habits,inbox,deen,collections,settings}.dart
NEW  test/core/sync/serialization/*_test.dart
NEW  test/core/sync/privacy/*_test.dart
```

### Dependencies
Phase 3, 4।

### Risks
| Risk | Mitigation |
|---|---|
| নতুন field leak | allowlist default-deny + forbidden-key guard |
| Hash instability (map order) | canonical sorted JSON + unit golden |
| DateTime timezone mismatch | UTC normalize test |
| Large record memory spike | streaming serializer + 1 MB cap |
| `task_versions` double-encoded | explicit decode test |

### Tests
- golden JSON per module (snapshot)
- round-trip: Hive value → envelope → Hive value সমান
- forbidden keys absent (`pin`, `lat`, `lng`, `last_clipboard_text`)
- `inbox.processed == false` কখনো serialize হয় না
- unicode (Bengali/emoji) NFC + hash stability
- 10k record serialize perf + memory bound

### Acceptance
- [ ] সব module round-trip lossless
- [ ] privacy tests zero violation
- [ ] hash deterministic দুইবার চালালে same
- [ ] shard assignment deterministic

### Rollback
Serializer কখনো user data লিখে না (read-only) ⇒ নিঃশর্ত rollback।

---

## Phase 6 — GitHub authentication provider

### Objective
`GitHubAuthProvider` abstraction + PAT (dev) + OAuth Device Flow (app) + secure storage; backend exchange stub (production)।

### Files likely to change
```text
NEW  lib/core/sync/auth/github_auth_provider.dart
NEW  lib/core/sync/auth/pat_auth_provider.dart        (dev only, secure storage input)
NEW  lib/core/sync/auth/device_flow_auth_provider.dart
NEW  lib/core/sync/auth/backend_exchange_auth_provider.dart (interface-only stub)
NEW  lib/core/sync/auth/auth_session.dart
NEW  lib/core/sync/auth/token_store.dart              (secure storage wrapper)
MOD  pubspec.yaml                                     (+ flutter_secure_storage)
NEW  test/core/sync/auth/*_test.dart                  (mocked HTTP)
```

### Dependencies
Phase 3 (device registry)। নতুন dependency: `flutter_secure_storage`।

### Risks
| Risk | Mitigation |
|---|---|
| Token log/APK-এ leak | no toString, redacted logger, `String.fromEnvironment` নয় |
| PAT accidentally committed | dev-only UI input, secure storage, `.gitignore` |
| Device flow polling abuse | respect `interval`, backoff on `slow_down` |
| Scope বেশি | `repo` only (private) / `public_repo` (public) |
| Token expiry | refresh or re-auth prompt |

### Tests
- PAT mock → session; never appears in log capture
- device flow state machine (pending/slow_down/expired/denied/success)
- refresh expiry path
- disconnect clears storage
- unauthorized repo → typed error
- backend provider returns `not-implemented` (production off)

### Acceptance
- [ ] abstraction-এ engine নির্ভরশীল, concrete provider নয়
- [ ] token কোথাও plaintext persist নয়
- [ ] revoke/disconnect কাজ করে
- [ ] mock-HTTP test-এ কোনো real GitHub call নেই

### Rollback
Auth module unused (flag off); package removal সম্ভব।

---

## Phase 7 — Encryption & key management

### Objective
AES-256-GCM file envelope, MK/KEK/RK hierarchy, **pinned Argon2id profiles**, keyring, rotation-ready metadata; fail-closed KDF behavior।

### Files likely to change
```text
NEW  lib/core/sync/security/encryption_service.dart
NEW  lib/core/sync/security/key_store.dart
NEW  lib/core/sync/security/key_derivation.dart
NEW  lib/core/sync/security/kdf_profiles.dart
NEW  lib/core/sync/security/recovery_key.dart
NEW  lib/core/sync/security/file_envelope.dart
MOD  pubspec.yaml                                    (+ cryptography)
NEW  test/core/sync/security/*_test.dart
```

### Dependencies
Phase 5 (canonical bytes)। নতুন dependency: `cryptography` (বা equivalent)।

### Risks
| Risk | Mitigation |
|---|---|
| Nonce reuse | per-file random salt + random nonce + subkey |
| Wrong key → garbage apply | keyCheck + GCM tag; apply বন্ধ |
| Argon2 allocation fail on low-end | **fail-closed** `kdf_memory_unavailable`; no silent lower-memory derive |
| Silent profile downgrade | manifest-pinned `kdfProfileId` + explicit user choice |
| Old backup incompatible | legacy exact `kdfParams` path |
| Key হারানো | recovery key flow + mandatory confirmation UX; RK re-issue |
| Envelope version drift | version byte + AAD |

### Tests
- encrypt→decrypt round-trip (random 1 KB–5 MB)
- tamper 1 byte → tag fail
- wrong key → keyCheck fail, no plaintext
- AAD path swap → fail
- KDF vector stability (pinned params/profile)
- profile mismatch → abort; legacy manifest (no profile id) → exact params
- simulated allocation failure → no downgrade, retryable error
- key rotation: k1 data → k2 re-encrypt → old reader knowledge; both wraps re-written
- memory/perf: 5 MB file < 2 s low-end

### Acceptance
- [ ] কোনো plaintext remote path নেই (gate)
- [ ] recovery key derive path test pass
- [ ] rotation-এর পর পুরনো+নতুন data পড়া যায়
- [ ] KDF profile manifest-pinned; allocation failure fail-closed
- [ ] crypto test vector documented

### Rollback
সব encrypted test artifact delete; key store clear; user data (Hive) untouched।

---

## Phase 8 — GitHub transport

### Objective
`RemoteTransport` + `GitHubTransport`: ref/manifest/blob/tree/commit, retry, rate limit, error taxonomy। **কোনো user data upload নয়** (fixture দিয়ে test)।

### Files likely to change
```text
NEW  lib/core/sync/transport/remote_transport.dart
NEW  lib/core/sync/transport/github_transport.dart
NEW  lib/core/sync/transport/github_models.dart
NEW  lib/core/sync/transport/retry_policy.dart
NEW  lib/core/sync/transport/rate_limiter.dart
MOD  pubspec.yaml                                    (+ http direct dependency)
NEW  test/core/sync/transport/*_test.dart            (mock server / recorded fixtures)
```

### Dependencies
Phase 6, 7।

### Risks
| Risk | Mitigation |
|---|---|
| Ref update race | fast-forward only, 422 → conflict |
| Rate-limit burn | budget guard, ETag 304, batch |
| Payload too large | guard table (Doc 06 §15) |
| Retry storm | exponential + jitter + cap |
| Malformed JSON | strict parse + typed error |

### Tests
- mocked 200/304/401/403/422/429/5xx
- backoff sequence deterministic (fake clock)
- batch commit parent mismatch → ConflictError
- tree payload limit → PayloadTooLargeError
- ETag caching
- timeout handling

### Acceptance
- [ ] কোনো real repo write test-এ নেই
- [ ] error taxonomy সম্পূর্ণ
- [ ] retry idempotent (mock verify)
- [ ] request budget log

### Rollback
Transport unused; mock-only test; কোনো remote state নেই।

---

## Phase 9 — First backup & upload queue (write path)

### Objective
Identity scan → serialize → encrypt → batched commit → verify → markSynced। প্রথম end-to-end write path।

### Files likely to change
```text
NEW  lib/core/sync/sync_engine.dart                  (upload half)
NEW  lib/core/sync/sync_coordinator.dart
NEW  lib/core/sync/change_detector.dart
NEW  lib/core/sync/integrity/integrity_validator.dart
NEW  lib/core/sync/ui/sync_settings_screen.dart      (minimal connect/backup)
MOD  lib/main.dart                                   (coordinator init behind flag)
NEW  test/core/sync/upload/*_test.dart
```

### Dependencies
Phase 3–8।

### Risks
| Risk | Mitigation |
|---|---|
| Partial upload marked synced | verify manifest before markSynced |
| Huge first backup (time/battery) | module-by-module progress, resumable |
| Watcher loop (apply triggers upload) | suppressWatcher counter |
| Commit too large | batch guard |
| User data change during backup | snapshot-per-shard read; dirty re-queue |

### Tests
- first backup on fixture DB → manifest counts match
- crash after commit before ack → recovery marks synced
- crash before commit → retry, no duplicate record
- 10k record upload batching
- watcher suppression (no self-trigger)
- flag off ⇒ no network

### Acceptance
- [ ] first backup verified (manifest ↔ local hash)
- [ ] failed upload কখনো synced নয়
- [ ] resume after kill
- [ ] progress UI

### Rollback
Repo delete/ignore; local flag off; remote-এ কিছু না থাকলে কোনো প্রভাব নেই।

---

## Phase 10 — Download & two-way sync

### Objective
Manifest diff → index/shard download → decrypt → verify → staged apply; fast-forward + converged cases।

### Files likely to change
```text
MOD  lib/core/sync/sync_engine.dart                  (download half)
NEW  lib/core/sync/apply/record_applier.dart
MOD  lib/core/sync/change_detector.dart              (suppress during apply)
NEW  test/core/sync/download/*_test.dart
NEW  test/integration/two_device_sim_test.dart       (two temp Hive dirs)
```

### Dependencies
Phase 9।

### Risks
| Risk | Mitigation |
|---|---|
| Partial apply corrupts local | journal + beforeHashes + rollback |
| Watcher re-upload applied data | suppressWatcher |
| Shard corrupt | integrity fail → re-download once |
| Local Hive key mismatch | preserve existing key; new key শুধু new id |
| Deletion resurrection | tombstone guard |

### Tests
- remote-only record insert
- remote update fast-forward
- converged same-hash no-op
- corrupt shard → no apply
- crash mid-apply → rollback/resume
- two-device simulation (A edit → B pull → B edit → A pull)

### Acceptance
- [ ] applied records hash == remote hash
- [ ] no duplicate Hive records per canonical id
- [ ] crash recovery verified
- [ ] two-device sim converges

### Rollback
Flag off; download path unused; `sync_metadata` clear → rebuild on next enable।

---

## Phase 11 — Conflict resolution

### Objective
C1–C14 classification, **causal revision evaluation**, merge policies (threeWayScalar/eventState/threeWaySet/sessionUnion), conflict copy, tombstone-vs-edit, Conflict Center data layer।

### Files likely to change
```text
NEW  lib/core/sync/conflict/conflict_resolver.dart
NEW  lib/core/sync/conflict/causal_order.dart
NEW  lib/core/sync/conflict/merge_rules.dart
NEW  lib/core/sync/conflict/conflict_copy.dart
NEW  lib/core/sync/ui/conflict_center_screen.dart
NEW  test/core/sync/conflict/*_test.dart
```

### Dependencies
Phase 10।

### Risks
| Risk | Mitigation |
|---|---|
| Silent overwrite | conflict copy default; NeedsUser when base absent |
| Copy explosion | 3/day guard + detach |
| Wrong merge rule | golden tests per field |
| Uncompletion হারানো | eventState + completion history |
| Tag removal হারানো | threeWaySet + removal events |
| Tombstone জিতে যাওয়া | edit → conflict copy |
| Metadata loss → false conflict | conservative rebuild; no auto-merge without base |

### Tests
CF-01 … CF-14, CV-01 … CV-05, MR-01 … MR-10, ID-01 … ID-05 (Doc 05 §16) সব।

### Acceptance
- [ ] কোনো conflict-এ data loss নেই (property test)
- [ ] reversible booleans-এ OR নেই; uncomplete কাজ করে
- [ ] causal divergence ছাড়া conflict copy তৈরি হয় না
- [ ] conflict copy deterministic id/name
- [ ] manual resolution persists
- [ ] delete-vs-edit case passes

### Rollback
Conflict feature flag; default path fast-forward-only (conflict → block, no auto)।

---

## Phase 12 — Durable media migration

### Objective
Decision 4-এর verified migration: copy→hash→publish→ref→verify→delete-old। **কোনো upload নয়**।

### Files likely to change
```text
NEW  lib/core/sync/media/media_index.dart
NEW  lib/core/sync/media/media_hasher.dart
NEW  lib/core/sync/media/media_migrator.dart
NEW  test/core/sync/media/migration_test.dart        (temp files + temp Hive)
```

### Dependencies
Phase 3, 5।

### Risks
| Risk | Mitigation |
|---|---|
| Original হারানো | delete শুধু শেষ ধাপে, verify-এর পরে |
| Disk full | pre-check + `.part` cleanup |
| Media path ref corrupt | journal + rollback to oldPath |
| Duplicate files | sha dedupe |
| Large video slow | streaming + resumable + progress |
| Migration আবার চালালে আবার copy | final exists → skip copy |

### Tests
- happy path (cache file → durable, ref updated)
- hash mismatch → original intact, no ref change
- crash after publish before ref → resume
- crash after ref before index → rebuild
- disk full simulation
- duplicate content → one file
- 100 file batch idempotent

### Acceptance
- [ ] original কখনো verify-এর আগে delete নয়
- [ ] interrupted migration resume
- [ ] no broken ref (open test)
- [ ] user data refs updated only verified

### Rollback
Migration journal abort; old ref restore; durable copy orphan (safe to delete)।

---

## Phase 13 — Media backup & restore

### Objective
Content-addressed encrypted media upload/download, media index sync, path rewrite on restore।

### Files likely to change
```text
NEW  lib/core/sync/media/media_manager.dart
MOD  lib/core/sync/serialization/modules/notes.dart        (sha refs)
MOD  lib/core/sync/serialization/modules/collections.dart  (sha refs)
NEW  test/core/sync/media/*_test.dart
```

### Dependencies
Phase 12, 11 (transport/encryption ready)।

### Risks
| Risk | Mitigation |
|---|---|
| Repo bloat | 50 MB cap, defer, dedupe |
| Download fail → broken ref | pending queue, placeholder |
| Path rewrite ভুল | sha verify + open test |
| Mobile data burn | WiFi default for > 5 MB |
| Bandwidth quota | incremental only |

### Tests
- upload dedupe (same sha)
- > 50 MB defer (no upload, queue)
- restore path rewrite + open
- missing blob → report, data ok
- media index shard split

### Acceptance
- [ ] media refs কখনো absolute path upload করে না
- [ ] dedupe verified
- [ ] restore-এ media openable
- [ ] oversize queue visible

### Rollback
Media sync flag off; index delete; data sync unbounded।

---

## Phase 14 — Restore & recovery

### Objective
Full/selective restore, preview, safety snapshot, per-module atomic apply, rollback।

### Files likely to change
```text
NEW  lib/core/sync/restore/restore_manager.dart
NEW  lib/core/sync/restore/restore_plan.dart
NEW  lib/core/sync/restore/safety_snapshot.dart
NEW  lib/core/sync/ui/restore_wizard.dart
NEW  test/core/sync/restore/*_test.dart
```

### Dependencies
Phase 10, 13।

### Risks
| Risk | Mitigation |
|---|---|
| Overwrite local | preview + snapshot + merge default |
| Snapshot fail | abort restore |
| Partial apply | per-module rollback |
| Key fail mid-restore | reject before write |
| Disk full | preview free-space check |
| Network drop | resume by shard |

### Tests
- full restore empty device
- selective restore with dependency expansion
- preview counts accuracy
- rollback restores exact hashes
- crash each stage (snapshot/apply/verify)
- reconciliation crash mid-set → resume/rollback
- wrong key → zero writes
- missing media report

### Acceptance
- [ ] silent overwrite কখনো নয়
- [ ] rollback exact
- [ ] preview without write
- [ ] key failure-এ zero mutation

### Rollback
Restore UI hidden; snapshot delete; local data untouched।

---

## Phase 15 — Background sync & reliability

### Objective
Connectivity trigger, WorkManager best-effort, foreground service for large sync, retry/backoff, battery-aware scheduling।

### Files likely to change
```text
NEW  lib/core/sync/scheduling/connectivity_monitor.dart
NEW  lib/core/sync/scheduling/sync_scheduler.dart
NEW  android/.../SyncWorker.kt (or WorkManager plugin integration)
MOD  android/app/src/main/AndroidManifest.xml   (permissions/service, review)
MOD  pubspec.yaml                                (+ connectivity_plus, workmanager optional)
NEW  test/core/sync/scheduling/*_test.dart
```

### Dependencies
Phase 9–14।

### Risks
| Risk | Mitigation |
|---|---|
| Doze/background kill | foreground-first; background opportunistic |
| Battery drain | min interval, charging/WiFi conditions |
| Double sync | single-flight + WorkManager unique work |
| New permissions | minimal; user-visible rationale |
| OEM restrictions | degrade gracefully (startup sync) |

### Tests
- connectivity regain → single cycle
- WorkManager duplicate → unique work no-op
- interval/battery constraints (mock)
- kill during background → resumed on next start

### Acceptance
- [ ] background না হলেও sync guaranteed on app open
- [ ] no wake-lock leak
- [ ] duplicate trigger coalesced

### Rollback
Scheduler off; শুধু startup/manual sync।

---

## Phase 16 — Security & multi-device validation

### Objective
Threat-model test, pen-test checklist, Device A/B matrix, performance budgets, incident runbook।

### Files likely to change
```text
NEW  test/security/*_test.dart
NEW  test/integration/multi_device_matrix_test.dart
NEW  docs/architecture/github_sync/RUNBOOK.md (future)
MOD  code only for bugfix (no architecture change)
```

### Dependencies
সব phase।

### Risks
| Risk | Mitigation |
|---|---|
| Test gap multi-device | explicit A/B matrix |
| Secret leak | gitleaks + log scan |
| Perf regression low-end | budgets + profiling |
| Backup corruption undiscovered | periodic self-test restore |

### Tests
- full matrix: A/B create/edit/delete/conflict/offline/restore
- token/key never logged
- encrypted artifact scan (no plaintext strings)
- 10k record + 500 media perf
- repeated sync idempotency (10 cycles → stable hashes)

### Acceptance
- [ ] matrix green
- [ ] secret scan clean
- [ ] perf budgets met
- [ ] 10-cycle stability no drift

### Rollback
Release candidate hold; previous build।

---

## 2. Per-phase file-change summary (impact heatmap)

| Phase | New files | Modified existing | New deps | User data touch |
|---|---|---|---|---|
| 3 | 8 | `main.dart` | — | ❌ |
| 4 | 4 | repository | — | ❌ |
| 5 | 12 | — | — | ❌ (read-only) |
| 6 | 7 | `pubspec.yaml` | secure storage | ❌ |
| 7 | 6 | `pubspec.yaml` | crypto | ❌ |
| 8 | 6 | `pubspec.yaml` | http direct | ❌ |
| 9 | 6 | `main.dart` | — | ⚠️ metadata only |
| 10 | 4 | engine | — | ⚠️ apply (staged) |
| 11 | 5 | — | — | ⚠️ conflict copies |
| 12 | 4 | — | — | ⚠️ media refs (verified) |
| 13 | 3 | serializers | — | ⚠️ refs (sha) |
| 14 | 5 | — | — | ⚠️ restore (snapshot) |
| 15 | 4 | manifest, pubspec | connectivity | ❌ |
| 16 | 3 | bugfix | — | ❌ |

---

## 3. Estimated effort (indicative, not a commitment)

| Phase | Effort | Blocking risk |
|---|---|---|
| 3 | S | low |
| 4 | M | medium (data correctness) |
| 5 | L | medium (privacy) |
| 6 | M | medium |
| 7 | L | high (crypto correctness) |
| 8 | M | medium |
| 9 | L | high |
| 10 | L | high |
| 11 | L | high |
| 12 | M | high (data loss path) |
| 13 | M | medium |
| 14 | L | high |
| 15 | M | medium |
| 16 | L | — |

S ≈ 1–2 days, M ≈ 3–5, L ≈ 1–2 weeks (single developer, tests সহ)।

---

## 4. Stop criteria (কোনো phase-এ এগোনো যাবে না যদি)

- Previous phase-এর acceptance criteria incomplete
- Privacy golden test fail
- Data-loss property test fail
- `flutter analyze`-এ নতুন issue
- User data corruption-এর কোনো report
- Encryption gate bypass পাওয়া যায়

---

## 5. Explicit non-goals for Phases 3–16

- Real-time collaboration
- Server-side sync service (GitHub Actions merge নয়)
- iOS/desktop-specific scheduling
- Multi-user shared repo
- Automatic conflict semantic merge (AI-based)
- Media transcoding
- Public content bundle sync

---

## 6. Approval gate

> **এই roadmap-এর কোনো phase বাস্তবায়ন এই phase-এ (Phase 2) করা হবে না।**
>
> Phase 3 শুরু করার আগে:
> 1. User এই design documents review করবেন।
> 2. Open questions (Doc 11 §E) resolve করবেন।
> 3. Explicit approval দেবেন।
>
> Approval ছাড়া কোনো file change নয়।
