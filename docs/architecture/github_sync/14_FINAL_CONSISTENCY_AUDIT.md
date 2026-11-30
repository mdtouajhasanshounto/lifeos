# 14 — Final Consistency Audit (Phase 2 close-out)

> **Scope:** documentation-only verification। কোনো code, Hive box, adapter, config, dependency বা remote state পরিবর্তন করা হয়নি।
> **Audited:** Documents 01–13 + README (Phase 2 + Correction pass 1–6)।
> **Date:** 2026-11-13 (design-time audit)।

---

## 1. Verdict

**Status: ⚠️ PASS WITH WARNINGS**

- Blocking contradictions: **0**
- Contradictions found and fixed during this audit: **11** (all documentation-only)
- Open items (documented, non-blocking): **4**
- Approved decisions changed: **0**

> "PASS WITH WARNINGS" এর অর্থ: architecture সিদ্ধান্ত স্থির ও বাস্তবায়ন-যোগ্য, কিন্তু কয়েকটি **residual limitation** (archive corruption, OS backup policy, low-RAM KDF, debug-signing) স্বাভাবিক risk হিসেবে থাকবে — সেগুলো design bug নয়, documented boundary।

---

## 2. Checklist (A1–A8)

### A1. Approved five decisions unchanged — ✅ PASS

| # | Decision | Evidence | Status |
|---|---|---|---|
| 1 | Four sidecar boxes; existing boxes/adapters unchanged | README §"Approved decisions" #1; Doc 02 C3/C16; Doc 03 §1; Doc 10 Phase 3 | ✅ |
| 2 | Embedded `id` = canonical; Hive auto-key untouched | README #2; Doc 01 §5.2–5.3; Doc 02 C7; Doc 05 §9 | ✅ |
| 3 | Explicit-save Inbox only; clipboard + precise lat/lng excluded | README #3; Doc 03 §10 allowlist; Doc 07 §5 exclusion; Doc 12 Q1/Q2 | ✅ |
| 4 | Verified media migration; original preserved until verified | README #4; Doc 08 §5.1 ৮-ধাপ + failure matrix | ✅ |
| 5 | PAT (dev) + OAuth Device Flow + backend exchange behind `GitHubAuthProvider` | README #5; Doc 07 §1; Doc 10 Phase 6 | ✅ |

**Variation check:** কোথাও কি decision-এর বিকল্প suদের আছে? `replaceWhole`/LWW শুধু append-only derived data-তে (Doc 05 §4.6) — Decision-বিরোধী নয়। `mirror/replace` restore mode শুধু explicit user confirmation-এ (Doc 09 §1) — Decision 4-এর সাথে সাংঘর্ষিক নয়।

---

### A2. Tombstone safety — ✅ PASS

| Requirement | Evidence | Status |
|---|---|---|
| GC requires device-trust gate (retention একা নয়) | Doc 03 §9.1 (৬ শর্ত); Doc 04 Flow 15; Doc 05 §6 rule 4; Doc 12 ADR-008 | ✅ |
| Stale device reconciliation ছাড়া upload করতে পারে না | Doc 02 §3.2; Doc 04 Flow 16; Doc 05 §12 | ✅ |
| Retention একা tombstone delete করতে পারে না | Doc 03 §9.1 condition #2/#3; Doc 12 Q7 | ✅ |
| Archive corruption fails closed | Doc 03 §9.2; Doc 04 Flow 16; Doc 05 §15 | ✅ |
| Revoked device ack GC-তে গোনা হয় না, re-entry gate বাধ্যতামূলক | Doc 02 C16 state table; Doc 05 §12 | ✅ |

**Note:** `ack` mane `tombstoneAckGeneration`; doc 02 C16 ও doc 03 §9.1 একই নাম ব্যবহার করে — consistent।

---

### A3. Conflict safety — ✅ PASS

| Requirement | Evidence | Status |
|---|---|---|
| No unsafe OR/MAX merge | Doc 05 §4.1–4.5, §5 (old→new table); Doc 12 ADR-009 | ✅ |
| Uncompletion represented | Doc 05 §4.2 `eventState` + `completionEvents[]` | ✅ |
| Removal represented (tags/dates) | Doc 05 §4.3 `threeWaySet` + removal events | ✅ |
| Focus sessions stable unique IDs | Doc 05 §4.4 `sessionId` (UUID), timestamp নয় | ✅ |
| Concurrent incompatible updates recoverable | Doc 05 §4.9, §7 (conflict copy), §14 invariant | ✅ |
| No auto-merge when correctness not guaranteed | Doc 05 §4.9 list; §10 (no base), §14 pseudocode | ✅ |
| Copy bound (no explosion) | Doc 05 §7.2 (3/24h → manual detach) | ✅ |

**Editorial fix applied:** Doc 05 §4.2 eventState table-এ একটি duplicate row (`true|false|false`) ছিল — সরানো হয়েছে (semantic পরিবর্তন নয়)।

---

### A4. Causal ordering — ✅ PASS

| Requirement | Evidence | Status |
|---|---|---|
| Common ancestor represented (`baseHash`, `baseFieldHashes`, `parentHash`) | Doc 03 §4.1–4.2; Doc 05 §2.1 | ✅ |
| Concurrent change detectable (version vector divergence) | Doc 05 §2.2 dominance table | ✅ |
| Clock not sole ordering | Doc 05 §2.2 (wall clock absent), §8; Doc 12 ADR-010 | ✅ |
| Missing causal metadata → defined recovery | Doc 05 §10 (C13, conservative copy); Doc 03 `baseHash` optional note | ✅ |
| Envelope backward compatible (additive fields) | Doc 03 §4.2; Doc 05 §2.4 | ✅ |

---

### A5. Encryption — ✅ PASS

| Requirement | Evidence | Status |
|---|---|---|
| Encryption ও GitHub auth আলাদা দায়িত্ব | Doc 07 §1 (4-way separation, Mermaid) | ✅ |
| Recovery Key কখনো upload হয় না | Doc 07 §4.4 (`wrapped MK` only; RK raw bytes/checksum manifest-এ নয়) | ✅ |
| KDF parameters pinned | Doc 03 manifest `kdfProfileId`/`kdfParams`; Doc 07 §3.1, §6 | ✅ |
| Unsupported profile fails safely | Doc 07 §6 `kdf_profile_mismatch` → abort | ✅ |
| No silent downgrade | Doc 07 §3.1, §7.1 (`kdf_memory_unavailable`) | ✅ |
| Legacy backup compatibility | Doc 07 §6 (no profile id ⇒ exact `kdfParams`) | ✅ |

---

### A6. Restore safety — ✅ PASS

| Requirement | Evidence | Status |
|---|---|---|
| Full restore snapshot | Doc 09 §6, §6.3 (snapshot fail ⇒ abort) | ✅ |
| Selective restore snapshot (affected boxes) | Doc 09 §4, §6.1 | ✅ |
| Interrupted restore recoverable | Doc 09 §13 crash matrix; §8 idempotent rollback | ✅ |
| Schema migration versioned | Doc 03 `schemaVersion` per module + `formatVersion`/`minReaderVersion` (Doc 09 §2) | ✅ |
| No silent overwrite | Doc 09 §1, §3.1 action table, §5 preview | ✅ |
| ID reconciliation restore path has pre-snapshot + journal | Doc 09 §4.3 | ✅ |

---

### A7. Media safety — ✅ PASS

| Requirement | Evidence | Status |
|---|---|---|
| Original preserved until verified | Doc 08 §5.1 ordering, §5.2 failure matrix invariant | ✅ |
| Missing media does not delete references | Doc 08 §10 ("never fabricate", placeholder + restore) | ✅ |
| Remote refs portable (no absolute path) | Doc 03 `media` (sha256/bytes/mime); Doc 08 §3.2 | ✅ |
| Path rewrite on restore | Doc 08 §11 | ✅ |
| No transcode by default | Doc 08 §7, §16 | ✅ |

---

### A8. Android OS backup — ✅ PASS

| Requirement | Evidence | Status |
|---|---|---|
| Policy documented (incl. verified absence of `allowBackup`) | Doc 01 §8.1; Doc 07 §8.2 | ✅ |
| No configuration changed | Doc 01 §8.1 "এই task-এ পরিবর্তন নয়"; Doc 07 §8.2; Doc 13 §10 | ✅ |
| Device migration implications explained | Doc 01 §8.1; Doc 07 §8.2; Doc 12 ADR-011 | ✅ |
| OS restore = untrusted source | Doc 04 Flow 3 gap check + Flow 16; Doc 11 M-17 | ✅ |

---

## 3. Cross-document contradictions (found → resolved)

| # | Severity | Contradiction | Where | Resolution |
|---|---|---|---|---|
| X-01 | **Medium** | Guarantee arithmetic inconsistent: table-এ 11 ✅ + 3 ⚠️ (#4/#5/#9), কিন্তু summary বলত "12 ✅, 2 partial, 1 conditional" | Doc 12 §A line 21, §G conclusion, §H checklist; README checklist | ✅ Fixed → 11 ✅ + 3 partial everywhere |
| X-02 | Low | Transport implementation-কে "Phase 7" বলা, roadmap-এ Phase 8 | Doc 06 §17 | ✅ Fixed → Phase 8 |
| X-03 | Low | Security audit "Phase 15", roadmap-এ Phase 16 | Doc 07 §17 | ✅ Fixed → Phase 16 |
| X-04 | Low | Media implementation "Phase 11/12", roadmap-এ 12/13 | Doc 08 §17 | ✅ Fixed → Phase 12/13 |
| X-05 | Low | Restore implementation "Phase 13", roadmap-এ Phase 14 | Doc 09 §17 | ✅ Fixed → Phase 14 |
| X-06 | Low | Notes media migration "Phase 11", roadmap-এ Phase 12 | Doc 01 §12 table | ✅ Fixed → Phase 12 |
| X-07 | Low | WorkManager/background "Phase 14", roadmap-এ Phase 15 (২ জায়গায়) | Doc 01 §9 + §12 table | ✅ Fixed → Phase 15 |
| X-08 | Low | Encryption gate "Phase 5", roadmap-এ Phase 7 | Doc 02 design principles | ✅ Fixed → Phase 7 |
| X-09 | Low | UI files "Phase 9 UI" (conflict center/restore wizard আসলে 11/14) | Doc 02 future layout | ✅ Fixed → Phase 6/11/14 |
| X-10 | Low | "existing 35 test files" — actual working tree-এ 32 (`*_test.dart`), tracked 24 | Doc 10 Phase 3 acceptance | ✅ Fixed → "32 files in current working tree" |
| X-11 | Low | `eventState` table-এ duplicate row | Doc 05 §4.2 | ✅ Fixed (duplicate removed) |

**Contradiction check method:** terminology scan (`OR`/`max`/`adaptive`/`retention`+`ack`), phase-reference scan, numeric-count reconciliation, and heading/section cross-reference resolution।

---

## 4. Open items (documented, non-blocking)

| # | Item | Why open | Where documented | Severity |
|---|---|---|---|---|
| O-01 | Tombstone archive corrupt/lost ⇒ delete proof impossible | তথ্যগতভাবে অসম্ভব (backup archive-ও হারাতে পারে) | Doc 03 §9.2; Doc 13 §9 | Medium |
| O-02 | Android `allowBackup` policy এখনো apply হয়নি | config change আলাদা approval-সাপেক্ষে | Doc 01 §8.1; Doc 12 Q13 | High (runtime) |
| O-03 | 2 GB device-এ default KDF profile | hardware test ছাড়া নিশ্চিত নয় | Doc 07 §3.1/§7.1; Doc 12 Q14 | Medium |
| O-04 | Release build debug keys দিয়ে signed (adjacent finding) | এই task-এর scope-এর বাইরে; security incident নয় কিন্তু release blocker | Doc 01 §8.1 note; Doc 13 §5 | **High (release)** |

**Backlog (design-level, Phase 3+ এ সিদ্ধান্ত):** os backup policy (O-02), low-RAM profile (O-03), signing (O-04), external media provider choice (Doc 06 Q-G3 / Doc 12 Q8)।

---

## 5. Non-contradictions explicitly verified

| Check | Result |
|---|---|
| "Retention alone authorizes GC" elsewhere? | ❌ nowhere (only in 13 "before" column) |
| `isCompleted` OR / `actualMinutes` max outside 13 "before"? | ❌ none |
| Session identity by timestamp anywhere? | ❌ none (only in 05 "old→new" table and 13 "before") |
| Silent KDF downgrade wording? | ❌ none (only 13 "before") |
| Duplicate owner by lowest Hive key alone? | ❌ none (earliest `createdAt` primary) |
| Duplicate flow count (১৪ vs ১৬)? | ✅ ১৬ consistent (04/12/README) |
| ADR count ADR-001…013? | ✅ |
| Doc 09 reconciliation ref `§4.4` vs actual `§4.3`? | ✅ all point to §4.3 |
| Doc 03 tombstone retention old wording? | ✅ replaced by §9.1 gate |
| Doc 02 C16 `lastManifestGeneration` matches doc 03? | ✅ |
| Approved 5 decisions count in README? | ✅ 5 |

---

## 6. Evidence index (continuity for future sessions)

| Topic | Primary document section |
|---|---|
| 42 box inventory, 5 adapters | Doc 01 §4 |
| Canonical ID reality / millis collisions | Doc 01 §5.2–§5.3 |
| Android manifest backup config audit | Doc 01 §8.1 |
| Component contracts C1–C17 | Doc 02 §2 |
| Device trust state machine + GC | Doc 02 §3.2 |
| Manifest schema, envelope, tombstone, GC eligibility | Doc 03 §3, §4, §9 |
| Flows 1–16 (incl. GC + re-entry gate) | Doc 04 |
| Conflict classes C1–C14 + merge policies | Doc 05 §3–§4 |
| Causal model + ID reconciliation | Doc 05 §2, §9 |
| GitHub transport/atomicity/limits | Doc 06 §4–§9, §15 |
| Crypto, KDF profiles, RK lifecycle, OS backup | Doc 07 §3.1, §4.4, §7.1, §8.2 |
| Media ৮-ধাপ migration + failure matrix | Doc 08 §5 |
| Restore pipeline, snapshot, crash matrix | Doc 09 §2, §6, §13 |
| Phase objectives/acceptance | Doc 10 |
| Test matrices (MR/CV/ID/GC/CR) | Doc 11 §2.7–§2.10 |
| ADRs, risks, guarantees, open questions | Doc 12 §B, §D, §E, §G |
| Correction before/after + verification | Doc 13 |

---

## 7. Required corrections (status)

| Correction | Owner | Status |
|---|---|---|
| X-01 guarantee arithmetic | this audit | ✅ applied |
| X-02…X-09 phase references | this audit | ✅ applied |
| X-10 test count | this audit | ✅ applied |
| X-11 duplicate merge row | this audit | ✅ applied |
| O-02 Android config change | future config task (separate approval) | ⏳ pending |
| O-03 low-RAM profile verification | Phase 7 device test | ⏳ pending |
| O-04 release signing | release engineering (outside sync scope) | ⏳ pending |

> কোনো approved decision বা architecture semantics এই audit-এ পরিবর্তন করা হয়নি — শুধু ভুল cross-reference, সংখ্যা, ও duplicate row ঠিক করা হয়েছে।

---

## 8. Acceptance

- [x] A1–A8 checklist সম্পূর্ণ, প্রতিটি claim-এ document section evidence
- [x] সমস্ত cross-document contradiction চিহ্নিত; ১১টি fixed, ০টি blocking
- [x] Severity assign করা হয়েছে (Medium/Low/Info)
- [x] Open items আলাদা করে documented (design bug নয়)
- [x] Approved decisions অপরিবর্তিত
- [x] কোনো code/config/DB/dependency/GitHub change নয়
- [ ] Phase 3 — user approval pending (এই document-এর scope নয়)

---

## 9. Final statement

Phase 2 architecture **internally consistent** এবং **implementation-ready**। একমাত্র বাকি gate হলো user-এর explicit Phase 3 approval। Android `allowBackup` policy (O-02) এবং release signing (O-04) **আলাদা approval** ছাড়া পরিবর্তন করা যাবে না।
