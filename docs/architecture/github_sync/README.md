# LifeOS — GitHub Auto Backup & Two-Way Sync (Phase 2 Design)

> **Status:** Phase 2 (design) + **Correction pass 1–6** + **Final independent verification** সম্পূর্ণ। Phase 3 blueprint/checklist/handoff তৈরি (documentation-only)। **কোনো application code, Hive box, adapter, migration, dependency বা GitHub state পরিবর্তন করা হয়নি।**
> **Phase 3 শুরু হবে শুধুমাত্র user-এর explicit approval-এর পরে।**
>
> **Verification verdict:** ⚠️ PASS WITH WARNINGS — 0 blocking contradiction, 11 documentation-only fix, 4 documented open items (Doc 14)।

---

## Documents (reading order)

| # | Document | কী আছে |
|---|---|---|
| 01 | [Current Architecture Audit](01_CURRENT_ARCHITECTURE_AUDIT.md) | প্রকৃত codebase audit: 42 Hive box, 5 adapter, 37 map-based box, services, media, auth, background, existing backup, technical debt, risk — সব file-path evidence সহ |
| 02 | [Target Sync Architecture](02_TARGET_SYNC_ARCHITECTURE.md) | Logical components C1–C17, layered + trust-boundary Mermaid, component contracts, state machine, failure/recovery matrix, error taxonomy, future file layout |
| 03 | [Data Schema & Manifest](03_DATA_SCHEMA_AND_MANIFEST.md) | Versioned manifest, module/shard layout, record envelope, tombstone, media ref, date/null/hash rules, privacy allowlist, sample JSON |
| 04 | [Sync Data Flow](04_SYNC_DATA_FLOW.md) | ১৬টি flow-এর sequence diagram + idempotency contract + duplicate prevention + crash recovery + tombstone GC + stale-device re-entry gate |
| 05 | [Conflict Resolution](05_CONFLICT_RESOLUTION.md) | Causal revision model, conflict classes C1–C14, threeWayScalar/eventState/threeWaySet/sessionUnion, conflict copies, delete-vs-edit, canonical ID reconciliation |
| 06 | [GitHub API & Storage](06_GITHUB_API_AND_STORAGE_DESIGN.md) | Repo layout, Contents vs Git Data API, atomicity limits, rate limits, retry, payload guards, media suitability, LFS evaluation, public-repo security |
| 07 | [Encryption & Privacy](07_ENCRYPTION_AND_PRIVACY.md) | AES-256-GCM, key hierarchy (MK/KEK/RK), pinned Argon2id profiles, fail-closed KDF, rotation, RK lifecycle, OS backup boundary, recovery, exclusion lists |
| 08 | [Media Storage & Migration](08_MEDIA_STORAGE_AND_MIGRATION.md) | Current media findings, durable layout, Decision 4-এর ৮-ধাপ verified migration, duplicate detection, missing media, restore path rewrite |
| 09 | [Restore & Recovery](09_RESTORE_AND_RECOVERY.md) | Full/selective restore, preview, encrypted safety snapshot, journal, per-module atomicity, rollback, crash matrix |
| 10 | [Implementation Roadmap](10_IMPLEMENTATION_ROADMAP.md) | Phase 3–16: objective, files, dependencies, risks, tests, acceptance, rollback |
| 11 | [Testing Strategy](11_TESTING_STRATEGY.md) | Unit / integration / device-level, Device A×B matrix, crash injection, performance budgets, CI gates |
| 12 | [Final Architecture Review](12_FINAL_ARCHITECTURE_REVIEW.md) | Executive summary, ADR-001–013, Existing vs Target, Risk Register, Open Questions, Final Recommendation, data-safety assessment, correction summary |
| 13 | [Correction Log](13_CORRECTION_LOG.md) | Correction 1–6: before/after, affected documents, rationale, residual risks |
| 14 | [Final Consistency Audit](14_FINAL_CONSISTENCY_AUDIT.md) | A1–A8 verification checklist, cross-document contradictions + severity + evidence, 11 fixed, 4 open items, final verdict **⚠️ PASS WITH WARNINGS** |
| 15 | [Phase 3 Implementation Blueprint](15_PHASE_3_IMPLEMENTATION_BLUEPRINT.md) | B1–B10: existing reuse, four sidecar box schemas, metadata repo ops, journal + crash recovery R1–R6, bounded queue, ID audit boundary, performance/security/acceptance/rollback |
| 16 | [Master Implementation Checklist](16_MASTER_IMPLEMENTATION_CHECKLIST.md) | Phase 3–16 consolidated: objective, dependencies, exact files, data safety, unit/integration/device tests, acceptance, rollback, approval gate per phase |
| 17 | [OpenCode Handoff](17_OPENCODE_HANDOFF.md) | ১৬-item handoff: state, decisions, corrections, doc index, open issues, Phase 3 scope/forbidden, safe/forbidden commands, git protection, ready-to-paste prompt |
| 18 | [Final Status Report](18_FINAL_STATUS_REPORT.md) | Phase 2 status, audit result, blueprint/checklist/handoff status, open questions, all risks, exact next action |
| 19 | [Phase 4 Implementation Blueprint](19_PHASE_4_IMPLEMENTATION_BLUEPRINT.md) | Canonical ID reconciliation: byte-exact snapshot, deterministic dry-run plan, reference graph, `RECONCILE`-gated applier, cursor resume, journal rollback, actual test results and open items |

---

## Approved decisions (অপরিবর্তিত)

1. **Sidecar Hive boxes** — existing 42 box/5 adapter unchanged; `sync_metadata`, `sync_queue`, `sync_conflicts`, `sync_devices`।
2. **Embedded `id` = canonical ID** — Hive auto-key কখনো cross-device identity নয়; missing/duplicate → one-time UUID reconciliation।
3. **Clipboard ও location privacy** — শুধু explicitly saved Inbox; raw clipboard/history/monitoring state ও `deen_settings.lat/lng` বাদ।
4. **Notes media durable migration** — copy → hash verify → DB ref update → validate → old delete; original কখনো আগে delete নয়।
5. **GitHub auth** — dev PAT (secure storage), app OAuth Device Flow, production backend exchange; `GitHubAuthProvider` abstraction।

---

## এক নজরে architecture

```mermaid
flowchart LR
  UI["LifeOS UI\n(42 existing Hive boxes)"] --> CO["SyncCoordinator"]
  CO --> EN["SyncEngine"]
  EN --> SER["Serializer\n+ Privacy"]
  SER --> ENC["AES-256-GCM"]
  ENC --> TR["GitHubTransport"]
  TR --> GH["GitHub repo\n(manifest + encrypted shards + media)"]
  EN --> CR["ConflictResolver"]
  EN --> RM["RestoreManager"]
  EN --> MM["MediaManager"]
  MM --> FS["durable lifeos_media/"]
  EN --> SM["4 sidecar boxes"]
```

---

## Scope / non-goals

- ✅ Android-first, offline-first, single-user।
- ❌ Real-time collaboration, server-side merge, public-content sync, notification/telemetry sync, multi-user repo।

---

## Phase 2 completion checklist

- [x] Read-only audit সম্পূর্ণ (evidence সহ)
- [x] ১০টি required design document + testing + final review
- [x] কোনো Dart/Kotlin/Gradle/YAML/JSON/config modify নয়
- [x] কোনো Hive box create/open নয়, migration নয়, dependency install নয়
- [x] GitHub API write নয়
- [x] Data-safety guarantee assessment (11 ✅, 3 partial চিহ্নিত)
- [x] Correction 1–6 applied (documentation-only) + `13_CORRECTION_LOG.md`
- [x] Final independent consistency verification (`14_FINAL_CONSISTENCY_AUDIT.md`)
- [x] Phase 3 blueprint (`15`), master checklist (`16`), handoff (`17`), status report (`18`)
- [ ] **User approval → Phase 3**

---

## Phase status

| Stage | Status |
|---|---|
| Phase 1 — audit | ✅ complete |
| Phase 2 — design | ✅ complete |
| Phase 2 — correction pass (6/6) | ✅ complete |
| Phase 2 — independent verification | ✅ PASS WITH WARNINGS (0 blocking) |
| Phase 3 — implementation blueprint | ✅ complete (docs only) |
| Phase 3 — implementation | ⛔ **not approved / not started** |
| Phase 4–16 | ⛔ not started (approval-gated, Doc 16) |
