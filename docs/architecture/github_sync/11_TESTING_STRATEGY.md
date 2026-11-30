# 11 — Testing Strategy

> DESIGN ONLY. এই document test plan; কোনো test লেখা হয়নি।
>
> Target: এমন confidence যে **data loss, silent overwrite, resurrection, duplicate upload, privacy leak** — এই পাঁচটি failure mode production-এ পৌঁছাবে না।

---

## 1. Test pyramid ও gate

```mermaid
flowchart TD
  L1["Unit tests\n(pure logic, fast, thousands)"] --> L2["Integration tests\n(temp Hive + fake transport)"]
  L2 --> L3["Device tests\n(2 emulator/physical, real OS)"]
  L3 --> L4["Manual release checklist\n(user data clone, restore drill)"]
```

| Level | Runtime | Frequency | Gate |
|---|---|---|---|
| Unit | < 30 s total | প্রতি commit | must pass |
| Integration | < 5 min | প্রতি PR | must pass |
| Device | 20–40 min | প্রতি release candidate | must pass |
| Manual | 1–2 h | প্রতি release | sign-off |

### 1.1 Existing patterns reuse

- `test/features/task_manager/task_manager_test_harness.dart` → temp Hive dir pattern
- `test/features/collection_studio/collection_test_harness.dart` → adapter/box setup
- Mocked HTTP: নতুন `FakeTransport` (in-memory git graph) preferred over HTTP mock — কারণ git semantics (parent, tree, ref) mock করা দরকার।

---

## 2. Unit tests

### 2.1 Canonical ID

| ID | Case | Expected |
|---|---|---|
| ID-01 | embedded unique id | unchanged |
| ID-02 | empty/missing id | synthetic, stable between scans |
| ID-03 | duplicate same content | one owner, other `duplicateOf`, no delete |
| ID-04 | duplicate different content | new UUID + `reconciledFrom` |
| ID-05 | millis id | `legacy-millis`, not regenerated |
| ID-06 | 10k scan | no false duplicate |
| ID-07 | id with `|`, `:`, unicode | key namespace safe |
| ID-08 | repeated reconciliation | zero changes second time |

### 2.2 Metadata consistency

| ID | Case | Expected |
|---|---|---|
| MD-01 | rev increments per change | monotonic |
| MD-02 | same hash re-write | no rev increment |
| MD-03 | delete → tombstone rev > last rev | ✅ |
| MD-04 | metadata missing, data intact | reconcile creates meta |
| MD-05 | metadata ahead (crash) | hash mismatch → dirty, no phantom upload |
| MD-06 | idx/idmap bidirectional | consistent |
| MD-07 | 5000 queue cap | oldest coalesced, no crash |
| MD-08 | journal begin/commit/abort | atomic semantics per op |

### 2.3 Serialization

| ID | Case | Expected |
|---|---|---|
| SER-01 | per-module golden payload | snapshot match |
| SER-02 | round-trip equality | deep equal |
| SER-03 | null vs missing | normalized |
| SER-04 | UTC date | no local offset leak |
| SER-05 | Bengali/emoji NFC | hash stable |
| SER-06 | map key order random | same hash |
| SER-07 | `task_versions` double-encoded | decoded correctly |
| SER-08 | 1 MB record | accepted; 1.01 MB → reject |
| SER-09 | unknown future field | preserved |
| SER-10 | empty collections | `[]`/`{}` present |

### 2.4 Privacy

| ID | Case | Expected |
|---|---|---|
| PRV-01 | `note_meta._vault.pin` | absent |
| PRV-02 | `deen_settings.lat/lng` | absent |
| PRV-03 | `settings.last_clipboard_text` | absent |
| PRV-04 | `clipboard` box | never serialized |
| PRV-05 | `inbox.processed=false` | absent |
| PRV-06 | nested forbidden key | guard aborts upload |
| PRV-07 | new unknown field | excluded by allowlist |
| PRV-08 | `content_data/meta` | absent |
| PRV-09 | log capture during sync | no secret/title |
| PRV-10 | manifest scan | no user string |

### 2.5 Crypto

| ID | Case | Expected |
|---|---|---|
| CR-01 | encrypt/decrypt 1 KB–5 MB | identical |
| CR-02 | tamper 1 byte | `integrity_failed` |
| CR-03 | wrong key | keyCheck fail, no plaintext |
| CR-04 | wrong passphrase 5× | cooldown, no wipe |
| CR-05 | AAD path swap | fail |
| CR-06 | recovery key unwrap | success |
| CR-07 | rotation k1→k2 | both readable |
| CR-08 | truncated file | fail closed |
| CR-09 | nonce/salt uniqueness | 10k samples no dup |
| CR-10 | Argon2 params pinned | deterministic |
| CR-11 | profile mismatch | abort, no fallback |
| CR-12 | legacy manifest without profile id | exact params path |
| CR-13 | simulated allocation failure | `kdf_memory_unavailable`, no downgrade |
| CR-14 | RK re-issue | old RK rejected, new works |
| CR-15 | rotation re-wraps both passphrase + RK | both paths readable |

### 2.6 Hash & integrity

| ID | Case | Expected |
|---|---|---|
| H-01 | streaming hash == one-shot hash | equal |
| H-02 | 500 MB file | bounded memory |
| H-03 | hash of gzip/media | byte-exact |
| H-04 | manifest hash recompute | equal |
| H-05 | index count vs shard count | equal |

### 2.7 Merge rules (Correction 2)

| ID | Case | Expected |
|---|---|---|
| MR-01 | tags concurrent add | threeWaySet union, dedupe, stable sort |
| MR-02 | tag remove (other unchanged) | removed + removal event preserved |
| MR-03 | isCompleted complete + uncomplete | eventState; uncomplete applied |
| MR-04 | uncomplete vs re-complete (concurrent) | conflict, both events kept (not OR) |
| MR-05 | favorite/archived true vs false | conflict (not OR) |
| MR-06 | completedDates remove | removed + event (not silently ignored) |
| MR-07 | sessions union by stable `sessionId` | no timestamp dedupe |
| MR-08 | sessions same id different payload | conflict copy |
| MR-09 | actualMinutes derived | sum(unique sessions); field max/sum ignored |
| MR-10 | legacy manual minutes + sessions | sum + legacy adjustment, clamp ≥ 0 |
| MR-11 | field conflict | copy, both values |
| MR-12 | keyUnion aggregate | per-key 3-way merge |
| MR-13 | replaceWhole policy | newer rev only if allowed |
| MR-14 | manualOnly / no base | NeedsUser, no auto-merge |
| MR-15 | property: no input value lost | invariant |

### 2.8 Causal revision (Correction 3)

| ID | Case | Expected |
|---|---|---|
| CV-01 | complete then other edits after sync | dominance → sequential |
| CV-02 | both offline from same base | divergence → merge/conflict |
| CV-03 | same wall-clock time | causality decides |
| CV-04 | clock ±2 days | no wrong winner |
| CV-05 | `baseHash` missing | manual/conservative |
| CV-06 | vv pruning (revoked device old entries) | dominance unaffected |
| CV-07 | vv cap 16 devices | deterministic behavior documented |

### 2.9 ID reconciliation (Correction 5)

| ID | Case | Expected |
|---|---|---|
| ID-01 | duplicate local, earliest `createdAt` | owner + remap |
| ID-02 | cross-device simultaneous claim | lower deviceTag owner |
| ID-03 | child refs | duplicated for both ids |
| ID-04 | crash mid-set | resume/rollback, no half-rename |
| ID-05 | rerun | idempotent, zero changes |
| ID-06 | missing id synthetic | stable, content-derived |

### 2.10 Tombstone GC + device trust (Correction 1)

| ID | Case | Expected |
|---|---|---|
| GC-01 | retention passed + stale device | GC blocked |
| GC-02 | all active ack, no stale | archive then GC |
| GC-03 | archive upload fail | abort, tombstones intact |
| GC-04 | revoked device | ack not counted; re-entry gate |
| GC-05 | stale device after GC | Flow 16 gate; no resurrection upload |
| GC-06 | archive corrupt | fail-closed + user notice |

### 2.8 Queue / retry

| ID | Case | Expected |
|---|---|---|
| Q-01 | coalesce same record | one job |
| Q-02 | ordering per record | FIFO |
| Q-03 | backoff sequence | deterministic (fake clock) |
| Q-04 | max retries | blocked, not infinite |
| Q-05 | persistence across restart | intact |

---

## 3. Integration tests (no real network)

### 3.1 Fake transport

```text
FakeTransport implements RemoteTransport
  - in-memory git: refs, commits, trees, blobs (sha-addressed)
  - fault injection: failAt(step), latency, 429, 422, 500, partial body
  - ETag support
```

সব integration test **real HTTP নয়** — determinism ও speed।

### 3.2 Scenario suites

| Suite | Cases |
|---|---|
| Backup | first backup; empty module; large module; 3 modules partial failure |
| Two-way | A→B; B→A; simultaneous; converged edit |
| Offline | 100 edits offline → reconnect → one batch |
| Crash | kill after blob / after commit / after ref / after apply / after verify |
| Conflict | CF-01…CF-14 (Doc 05) |
| Tombstone | delete → GC guard → old device return |
| Restore | full, selective, replace, rollback, wrong key, missing media |
| Media | migration happy/fail/resume; upload dedupe; restore path rewrite |
| Schema | old format read; new format minReader; unknown field |
| Idempotency | 10× sync → stable hashes, no growth |
| Privacy | payload scan on every fixture |

### 3.3 Crash-injection technique

`SyncEngine`-এ injectable `CrashPoint` enum (test-only):
```text
none, afterIntent, afterBlob, afterTree, afterCommit, afterRef,
afterStageApply, midApply(k), afterApply, afterVerify, afterSnapshot
```
Test harness প্রতিটি point-এ "process kill" simulate করে (new repository instance, same temp dirs) → recovery চালায় → assertion।

### 3.4 Temp environment

প্রতি test-এ:
```text
<temp>/hive/          (Hive.init, unique dir)
<temp>/lifeos_media/  (media)
<temp>/restore/       (snapshot)
```
`tearDown`-এ recursive delete। কোনো user dir touch নয়।

---

## 4. Device-level tests (real OS)

| ID | Setup | Steps | Expected |
|---|---|---|---|
| DEV-01 | Android low-end (2 GB RAM) | first backup 5k records | completes, < 15 min, no OOM |
| DEV-02 | two devices, same account | A create → B sync | B sees record |
| DEV-03 | two devices offline edits | both edit same note → reconnect | conflict copy, both preserved |
| DEV-04 | network drop mid-upload | airplane mode during commit | no false synced; resume ok |
| DEV-05 | network drop mid-download | kill network | local consistent |
| DEV-06 | app kill (swipe) during upload | relaunch | resume |
| DEV-07 | app kill during media migration | relaunch | original intact, resume |
| DEV-08 | storage full during restore | fill disk | abort + rollback + report |
| DEV-09 | battery saver + background | screen off 1 h | sync on next open |
| DEV-10 | OEM aggressive kill (Xiaomi/Oppo) | background sync | documented degradation |
| DEV-11 | clock changed ±2 h | conflict scenario | no wrong winner |
| DEV-12 | uninstall → reinstall | restore from cloud | data+media recovered |
| DEV-13 | rotate recovery key usage | new device only RK | restore works |
| DEV-14 | token revoke | sync attempt | blocked(auth), no data loss |
| DEV-15 | public repo inspection | browse GitHub | zero plaintext strings |

### 4.1 Multi-device matrix (Device A × Device B)

| # | A action | B action | Order | Expected |
|---|---|---|---|---|
| M-01 | create note N | — | A→B | B has N |
| M-02 | edit N title | edit N content | A→B→A | auto merge (different fields) |
| M-03 | edit N title=X | edit N title=Y | offline both | conflict copy |
| M-04 | delete N | edit N | B then A | tombstone + copy |
| M-05 | delete N | delete N | both | converged |
| M-06 | add tag | add tag | both | union |
| M-07 | complete task | uncomplete task (after seeing completion) | A→B→A | uncompleted (eventState) |
| M-07b | uncomplete task | re-complete task | offline both | conflict, both events |
| M-08 | create same millis id | create same millis id | both | deterministic owner + remap |
| M-08b | duplicate id + child records | — | both | reconciliation set, refs intact |
| M-09 | media A | media B (same slot) | both | union/conflict, both files |
| M-10 | settings theme | settings theme different | both | conflict copy |
| M-11 | A offline 7 days | B 500 edits | A returns | per-record merge, no loss |
| M-12 | A restore | B normal sync | interleaved | converges |
| M-13 | A token expired | B sync | A retries | A re-auth, no dup |
| M-14 | A schema old app | B new schema write | A reads | blocked write, no corrupt |
| M-15 | A delete → GC | B (offline) returns after GC | — | gate blocks upload; conflict/notice (not silent resurrection) |
| M-16 | A stale 60 days | B many edits | A returns | full reconciliation before upload |
| M-17 | OS restore of old `sync_metadata` | normal sync | — | treated untrusted; reconciliation gate |

---

## 5. Performance tests

| ID | Metric | Budget (low-end) |
|---|---|---|
| P-01 | startup delta with flag on | < 150 ms |
| P-02 | memory delta idle | < 20 MB |
| P-03 | hash 100 MB file | < 8 s, < 30 MB RAM |
| P-04 | serialize 5k records | < 6 s |
| P-05 | 10 shard apply | < 10 s |
| P-06 | queue enqueue | < 2 ms main thread |
| P-07 | UI jank during sync | no frame > 32 ms in critical screens |
| P-08 | 500 media index entries | < 3 s load |
| P-09 | restore 5k records | < 3 min |
| P-10 | repeated sync 10× | no memory growth > 10% |

Profiling tool: Flutter DevTools memory + `Timeline`; release-mode measurement।

---

## 6. Security tests

| ID | Test |
|---|---|
| SEC-01 | `git grep`/binary strings scan → no token/key |
| SEC-02 | log capture entire sync → no token/passphrase/title/lat/lng |
| SEC-03 | APK `strings` scan → no embedded secret |
| SEC-04 | encrypted artifact entropy check (not plaintext JSON) |
| SEC-05 | wrong-key restore → zero Hive writes (spy repository) |
| SEC-06 | forbidden-key fuzz (random field names) → guard aborts |
| SEC-07 | deep-link/intent injection → no token exposure |
| SEC-08 | exported components review (manifest) |
| SEC-09 | backup/export files encrypted (future) |
| SEC-10 | dependency audit (`flutter pub outdated`, advisory scan) |

---

## 7. Test data policy

- **কোনো real user data নয়** test fixture-এ।
- Synthetic Bengali/English/emoji content।
- Media: generated 1×1 PNG, short synthesized audio, tiny mp4 (বা placeholder binary)।
- Fixture generator deterministic seed।
- Temp dirs sidecar-এ `test-` prefix; cleanup বাধ্যতামূলক।

---

## 8. CI gates

```text
1. dart format --set-exit-if-changed (new files only)
2. flutter analyze  → নতুন issue 0 (existing 17 baseline গ্রহণযোগ্য, নতুন নয়)
3. unit tests       → all pass
4. integration tests→ all pass
5. privacy suite    → all pass (hard gate)
6. crypto vectors   → all pass (hard gate)
7. secret scan      → clean
8. coverage (core/sync) → ≥ 80% line, ≥ 70% branch
```

> Baseline: audit-এ 17 pre-existing analyze issue আছে (unrelated)। Phase 3+ শুরুতে সেগুলো fix করা হবে না; শুধু নতুন issue শূন্য রাখতে হবে।

---

## 9. Manual release checklist

- [ ] Fresh install → connect → first backup → verify GitHub tree
- [ ] Second device restore (full) → সব module খোলে
- [ ] Notes media খোলে (image/video/voice)
- [ ] Collection cover ও card design render
- [ ] Conflict তৈরি করে UI resolution
- [ ] Rollback একটি restore-এর
- [ ] Disconnect GitHub → local app fully functional
- [ ] Uninstall → reinstall → restore
- [ ] Airplane mode-এ সব core feature কাজ করে
- [ ] GitHub repo-তে plaintext search → শূন্য ফলাফল

---

## 10. Honest gaps (যা automated test-এ সম্পূর্ণ ধরা যাবে না)

| Gap | Why | Mitigation |
|---|---|---|
| OEM background kill | device-specific | device matrix + documented degradation |
| Real GitHub rate-limit behaviour | production only | staging repo + budget guard |
| Long-term tombstone GC | সময় লাগে | fake clock + accelerated retention test |
| Forensic local plaintext | OS-level | app-lock + documented limitation |
| Network flakiness সব pattern | infinite | fault injection coverage |
| User behaviour (double tap, kill timing) | human | manual exploratory + telemetry-free crash logs |

---

## 11. Acceptance criteria

- [x] Unit / integration / device স্তর আলাদা
- [x] Canonical ID, metadata, serialization, privacy, crypto, hash, retry, duplicate, conflict, tombstone, media, restore, schema, offline, multi-device, interruption — সব covered
- [x] Causal (CV), merge semantics (MR), ID reconciliation (ID), GC/device trust (GC), KDF/profile (CR) cases
- [x] Device A/B realistic scenarios
- [x] Performance budget
- [x] CI gate ও manual checklist
- [ ] বাস্তবায়ন — প্রতি phase-এর সাথে
