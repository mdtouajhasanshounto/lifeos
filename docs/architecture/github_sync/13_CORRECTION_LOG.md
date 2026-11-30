# 13 — Correction Log (Phase 2 → pre-Phase 3)

> **Scope:** documentation-only correction pass। এই log-এ Chapter 1–6 correction-এর before/after, rationale, affected documents, residual risks এবং verification record আছে।
>
> **কোনো Code / Hive box / adapter / migration / dependency / Android config / GitHub remote state পরিবর্তন করা হয়নি।** Phase 3 শুরু হয়নি।

---

## 1. Correction summary

| # | Area | Previous state | Corrected state | Primary docs |
|---|---|---|---|---|
| 1 | Tombstone GC + device trust | retention (180 d) **অথবা** all-device ack ⇒ GC | retention **এবং** no stale device **এবং** all active ack **এবং** revoked re-entry gate **এবং** pre-GC archive — সব একসাথে | 02, 03, 04, 05, 11, 12 |
| 2 | Merge semantics | `isCompleted/favorite/archived` OR; tags/dates union; sessions union by time; `actualMinutes` max | `eventState`, `threeWayScalar`, `threeWaySet`, `sessionUnion` by stable id; `actualMinutes` derived | 02, 05, 11, 12 |
| 3 | Revision ordering | `(rev, deviceTag, hash)`; timestamp hint | per-record `versionVector` + `baseHash`/`parentHash` + per-field base; dominance classification | 02, 03, 04, 05, 11 |
| 4 | Android OS backup | "allowBackup absent → default true" note | read-only audit + sensitive-data inventory + policy recommendation + migration/recovery impact; OS restore untrusted | 01, 07, 12 |
| 5 | Canonical ID | duplicate → lowest Hive key; missing → UUID | deterministic owner (earliest `createdAt`/lowest key), cross-device `idOwner`, reconciliation set, pre-snapshot, idempotent, interrupted-run recovery | 01, 02, 05, 09, 12 |
| 6 | Encryption parameters | adaptive Argon2id m (silent RAM-based), no profile id | fixed supported profiles, `kdfProfileId` pinned, fail-closed allocation, old-backup compatibility, RK lifecycle, offline guessing threat | 03, 07, 12 |

---

## 2. Correction 1 — Tombstone GC ও device trust

### Before
- `retention 180 days` **অথবা** `all registered device ack` — দুটোর যেকোনো একটি সত্য হলে GC।
- `sync_devices`-এ শুধু `trusted(bool)`; stale/revoked/re-enrolled ধারণা ছিল না।
- GC-র আগে কোনো archive snapshot বাধ্যতামূলক ছিল না।

### After
- Device state machine: `active` / `stale` / `revoked` / `re-enrolled`; stale = 30 দিন inactive বা 200 generation পিছিয়ে।
- GC eligibility (সব শর্ত):
  1. tombstone age ≥ retention;
  2. কোনো `stale` device নেই;
  3. প্রতিটি `active` device-এর `tombstoneAckGeneration >= tombstone.generation`;
  4. `revoked` device re-enrollment gate ছাড়া ফিরতে পারবে না;
  5. pre-GC encrypted tombstone archive তৈরি, hash verified, manifest-এ pinned;
  6. `gcEpoch++` + `minRetainedGeneration` একই commit-এ।
- Stale/revoked device ফিরলে Flow 16 reconciliation gate: manifest gap check → local safety snapshot → full index + archive download → per-record classification → archive-এ deleted থাকলে upload নয় (conflict copy/notice) → `state=re-enrolled` হলে তবেই upload।
- Honest limitation: archive corrupt/অনুপস্থিত হলে delete প্রমাণ অসম্ভব; silent resurrection নয়, user notice।

### Affected
- `02_TARGET_SYNC_ARCHITECTURE.md`: §3.2 state diagram + GC gate, `RecordMeta` GC fields, C16 device contract।
- `03_DATA_SCHEMA_AND_MANIFEST.md`: §9 tombstone schema + §9.1 GC eligibility + §9.2 residual risks; manifest `gc` block।
- `04_SYNC_DATA_FLOW.md`: Flow 15 (GC), Flow 16 (stale/revoked re-entry)।
- `05_CONFLICT_RESOLUTION.md`: §6 delete-vs-edit + GC rules; §12 re-entry।
- `11_TESTING_STRATEGY.md`: GC-01…GC-06, M-15/M-16।
- `12_FINAL_ARCHITECTURE_REVIEW.md`: ADR-008, risk register, guarantee #5।

---

## 3. Correction 2 — Merge semantics

### Before
| Field | Previous rule |
|---|---|
| `isCompleted` | OR (true wins) |
| `favorite` | OR |
| `archived` | OR |
| `tags` | union (removal হারায়) |
| `completedDates` | union |
| `sessions` | union by timestamp |
| `actualMinutes` | max |

### After
- `isCompleted` + `completedAt` → **`eventState`**: completion idempotent, uncompletion reversible; concurrent uncomplete vs re-complete = conflict (both events preserved), OR নয়।
- `favorite`/`archived` → **`threeWayScalar`**: base/local/remote; one-side change wins (false সহ), both-side divergent = conflict।
- `tags`/`completedDates` → **`threeWaySet`**: `added = (L\B)∪(R\B)`, `removed = (B\L)∪(B\R)`; removal event sidecar-এ; add/remove distinguishable।
- `completedDates` removal silently ignore নয়; removal event + undo path।
- Sessions → **`sessionUnion`** by stable `sessionId` (UUID); timestamp unique key নয়; same id different payload = conflict।
- `actualMinutes` → unique sessions থেকে **derived** (`sum(sessions) + legacyManualMinutes`); field-এর max/sum নয়।
- Incompatible concurrent ops → conflict copy / NeedsUser; যেখানে correctness guaranteed নয় সেখানে auto-merge নয় (no base, schema mismatch, same-id different payload, media slot divergence)।

### Affected
- `02_TARGET_SYNC_ARCHITECTURE.md`: C10 conflict contract, RecordMeta `baseFieldHashes`।
- `05_CONFLICT_RESOLUTION.md`: পূর্ণ merge policy catalog, field semantics, test matrix।
- `11_TESTING_STRATEGY.md`: MR-01…MR-15, M-07/M-07b।
- `12_FINAL_ARCHITECTURE_REVIEW.md`: ADR-009, risk register, guarantee delta।

---

## 4. Correction 3 — Causal revision tracking

### Before
- `(rev, deviceTag, hash)` compare; `updatedAt` tie-break hint।
- `rev` device-local; same rev different content possible.
- কোনো common-ancestor বা per-field base ছিল না।

### After
- Per-record `versionVector {deviceTag→seq}`, `baseHash`, `parentHash`, `baseFieldHashes`, `lastSyncedHash`।
- Classification: hash equality → converged; one side `== baseHash` → fast-forward; vv dominance + base check → sequential; divergence → concurrent; base absent → manual।
- `rev` শুধু local mutation counter; cross-device ordering নয়। Wall-clock কখনো একমাত্র ordering নয়।
- Trade-off: sidecar size বাড়ে (vv + hashes); revoked/পুরনো device entry prune; cap 16 device; 10k record ≈ 800 KB (4 device)।
- Sidecar-compatible: additive field; পুরনো reader ignore; Hive adapter change নেই।

### Affected
- `02_TARGET_SYNC_ARCHITECTURE.md`: design principles 11–12, RecordMeta, C7।
- `03_DATA_SCHEMA_AND_MANIFEST.md`: envelope `versionVector`/`baseHash`/`parentHash`/`baseFieldHashes`।
- `04_SYNC_DATA_FLOW.md`: startup causal classification step।
- `05_CONFLICT_RESOLUTION.md`: §2 causal model, §14 algorithm।
- `11_TESTING_STRATEGY.md`: CV-01…CV-07।

---

## 5. Correction 4 — Android Auto Backup security

### Before
- শুধু note: `allowBackup` অনুপস্থিত → default `true`, rules নেই।

### After (read-only audit, verified)
| Check | Result |
|---|---|
| `android:allowBackup` | অনুপস্থিত → platform default **true** |
| `android:fullBackupContent` | অনুপস্থিত |
| `android:dataExtractionRules` | অনুপস্থিত |
| `res/xml/backup_rules.xml` / `data_extraction_rules.xml` | নেই (শুধু `app_lock_config.xml`, `file_paths.xml`) |
| `minSdk` / `targetSdk` | 24 / `flutter.targetSdkVersion` |

- Sensitive data inventory: 42 Hive box, clipboard/settings, vault/app-lock PIN, `deen_settings.lat/lng`, `EventStore` SQLite, media।
- Recommendation: primary `allowBackup="false"`; alternative default-deny `dataExtractionRules` + `fullBackupContent` (API ≤30/31+)। **এই task-এ config পরিবর্তন নয়।**
- Device migration/user recovery impact: OS restore আর ভরসাযোগ্য নয়; GitHub backup configure না করলে device হারালে data ফেরানো যাবে না; partial OS restore inconsistent state।
- OS-restored `sync_metadata` untrusted → startup reconciliation gate বাধ্যতামূলক।
- Adjacent finding (scope-এর বাইরে): release build debug keys দিয়ে signed।

### Affected
- `01_CURRENT_ARCHITECTURE_AUDIT.md` §8.1, D14/D16, R13/R14।
- `07_ENCRYPTION_AND_PRIVACY.md` §8.2 OS backup boundary, limitations।
- `12_FINAL_ARCHITECTURE_REVIEW.md` ADR-011, risk register, Q13।

---

## 6. Correction 5 — Canonical ID reconciliation

### Before
- Duplicate: lowest Hive key owner; অন্যগুলো নতুন UUID।
- Missing: UUID/`synthetic`।
- Cross-device same-id conflict-এর deterministic owner ছিল না; related refs remap একসাথে ছিল না; pre-snapshot/journal ছিল না।

### After
- **Deterministic owner:** earliest valid `createdAt`; tie → lowest Hive key (local only); unique UUID/millis কখনো regenerate নয়।
- **Cross-device:** encrypted `idRegistry` (`idOwner`, `firstSeenGeneration`); simultaneous claim → lower `deviceTag`; owner stale হলে re-election + conflict copy।
- **Reconciliation set:** notes ↔ meta/media/versions/ai_trees; tasks ↔ profiles/covers/versions/trash/parent refs; collections ↔ templates/meta; child payload owner ও নতুন id উভয়ের জন্য copy; ambiguous foreign ref → conflict notice।
- **Safety:** pre-reconciliation encrypted snapshot; journal per record; `reconcileRunId`; `reconcileInProgress` gate; interrupted run resume/rollback; rerun idempotent; half-renamed state upload হয় না।
- Hive auto-key অপরিবর্তিত; শুধু embedded id + idmap।

### Affected
- `01_CURRENT_ARCHITECTURE_AUDIT.md` §5.3 reconciliation rule table, D16, R14।
- `02_TARGET_SYNC_ARCHITECTURE.md` C7 rules।
- `05_CONFLICT_RESOLUTION.md` §9 (owner/cross-device/set/idempotency/interrupted)।
- `09_RESTORE_AND_RECOVERY.md` §4.3 reconciliation restore path।
- `12_FINAL_ARCHITECTURE_REVIEW.md` ADR-012, risk register।
- `11_TESTING_STRATEGY.md` ID-01…ID-06, GC-adjacent tests।

---

## 7. Correction 6 — Encryption parameter review

### Before
- Argon2id m=64 MiB, adaptive `min(64MiB, deviceMemoryClass)` — silent downgrade possibility.
- Manifest-এ `kdfParams` ছিল, কিন্তু profile id/pinning explicit নয়।
- Allocation failure behavior/documentation ছিল না।
- RK lifecycle (re-issue/revoke) এবং public wrapped-key guessing threat বিস্তারিত ছিল না।

### After
- Supported profiles: `argon2id-64m-t3-p4` (default), `argon2id-32m-t3-p2` (2 GB class, explicit choice + warning), `argon2id-128m-t4-p4` (future), `argon2id-legacy` (exact params)।
- Manifest-এ `kdfProfileId` + canonical `kdfParams` + `kdfParamsPinned`; mismatch ⇒ `kdf_profile_mismatch` abort।
- **Silent downgrade নিষিদ্ধ:** allocation failure ⇒ `kdf_memory_unavailable` (retryable, hard error); restore-এ pinned profile বাধ্যতামূলক; কোনো "try lower m" loop নেই।
- Old backup: profile id absent হলে exact `kdfParams` authoritative; re-key/rotation নতুন keyring entry।
- Offline guessing threat: public repo-তে salt + params + wrapped MK = attacker offline guessing; Argon2id cost-ই সুরক্ষা; low-memory profile দুর্বল — explicit warning।
- RK lifecycle: create → daily non-use → re-issue (পুরনো revoke) → passphrase change (MK unchanged) → MK rotation (উভয় wrap) → RK loss (passphrase path)।
- Rotation safety: new keyring entry verify তারপর write; per-shard commit; crash resume; both passphrase + RK re-wrap।

### Affected
- `03_DATA_SCHEMA_AND_MANIFEST.md`: manifest `encryption.kdfProfileId`।
- `07_ENCRYPTION_AND_PRIVACY.md` §3.1 profiles, §4.4 RK lifecycle/guessing, §6 pinning/compat, §7.1 allocation failure, §8.2 OS boundary, §9.1 rotation, §12 sizing, §14 limits।
- `12_FINAL_ARCHITECTURE_REVIEW.md` ADR-013, risk register, Q14।

---

## 8. Cross-document consistency checks

| Check | Result |
|---|---|
| GC-তে retention একা authorize করে? | ❌ না — 03 §9.1, 04 Flow 15, 05 §6, 12 ADR-008 সব জায়গায় gate |
| `isCompleted` OR উল্লেখ আছে? | ❌ নেই — 05 §4.2/§5-এ eventState |
| `actualMinutes` max উল্লেখ? | ❌ নেই — derived from sessions |
| Session timestamp unique দাবি? | ❌ নেই — stable `sessionId` |
| Duplicate owner "lowest Hive key" একা? | ❌ নেই — earliest `createdAt`, cross-device registry |
| KDF "adaptive m" silent? | ❌ নেই — profiles + fail-closed |
| `allowBackup` config পরিবর্তন? | ❌ হয়নি — শুধু audit/recommendation |
| Flow count | Flow 0 (common primitives) + Flow 1–16; trailing sections renumbered 17–19 |
| ADR count | ADR-001–013 |
| Approved 5 decisions | অপরিবর্তিত |

---

## 9. Residual risks (documented, unresolved)

| # | Risk | Why unresolved | Handling |
|---|---|---|---|
| 1 | Tombstone archive corrupt/অনুপস্থিত + stale device | delete প্রমাণ অসম্ভব | fail-closed gate; conflict copy + user notice; silent resurrection নয় |
| 2 | Modified client tombstone bypass | client trust boundary | server-side branch protection/review; documented limitation |
| 3 | Git history-তে পুরনো live shard | immutable history | documented; history rewrite নয় |
| 4 | Cross-device simultaneous ID claim, owner offline | deterministic tie-break থাকলেও content merge manual | owner re-election + conflict copy |
| 5 | Offline passphrase guessing (low-memory profile) | public wrapped key | strong default + explicit warning; no silent downgrade |
| 6 | OS backup policy এখনো apply হয়নি | config change এই task-এর বাইরে | Phase 3 decision; Phase 16 verification |
| 7 | Legacy manual minutes vs sessions reconciliation | legacy data-তে session id নেই | separate scalar; documented |

---

## 10. Verification record

| Check | Result |
|---|---|
| Markdown-only change | ✅ (Dart/Kotlin/Gradle/YAML/JSON/config নয়) |
| Hive box create/open/migrate | ✅ none |
| Dependency change | ✅ none |
| Android config change | ✅ none (read-only audit) |
| GitHub remote change | ✅ none |
| Approved 5 decisions | ✅ unchanged |
| Phase 3 started | ❌ no |
| Stray script scan (Cyrillic/Arabic/Devanagari/CJK/Hangul; U+0964 excluded) | ✅ CLEAN |
| Literal three-question-mark sequence / U+FFFD | ✅ 0 |
| `git status` scope | ✅ নতুন `docs/architecture/` only (prior user work untouched) |

---

## 11. Next gate

- [ ] User Phase 2 correction review
- [ ] User explicit Phase 3 approval
- [ ] Phase 3: 4 sidecar boxes + journal + queue (no network)
