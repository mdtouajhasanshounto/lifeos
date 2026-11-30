# 09 — Restore & Recovery

> DESIGN ONLY. এই document restore-এর specification দেয়; কোনো restore চালানো হয়নি।
>
> **অলঙ্ঘনীয় নিয়ম:** কোনো restore local data-কে **silent overwrite** করবে না। প্রতিটি restore-এর আগে preview, snapshot, journal — তিনটিই বাধ্যতামূলক।

---

## 1. Restore modes

| Mode | Local existing data | Remote data | Use case |
|---|---|---|---|
| **Merge (default)** | থাকে | যোগ/update হয় | একই device-এ পুরনো data + cloud, বা নতুন device-এ partial local |
| **Selective** | নির্বাচিত module বাদে সব থাকে | শুধু নির্বাচিত module | একটি module corrupt হলে |
| **Replace / Mirror** | ⚠️ snapshot নিয়ে সরানো হয় | remote-ই final | নতুন/factory device, user explicit |
| **Fresh install** | খালি | সব | প্রথম device setup |

`Replace` কখনো default নয়; দুইটি আলাদা confirm step লাগে (typed word `RESTORE` + snapshot preview)।

---

## 2. Restore pipeline (high level)

```mermaid
flowchart TD
  A["Start restore"] --> B["Fetch manifest (public)"]
  B --> C{"formatVersion compatible?"}
  C -- no --> C1["Block: update app required"]
  C -- yes --> D["Unlock encryption key"]
  D --> E{"key valid?"}
  E -- no --> E1["Block: wrong key\nno local write"]
  E -- yes --> F["Fetch module indexes"]
  F --> G["Verify index hashes vs manifest"]
  G --> H{"integrity ok?"}
  H -- no --> H1["Retry shard once → block"]
  H -- yes --> I["Build restore plan\n(records, media, conflicts, bytes)"]
  I --> J["PREVIEW to user"]
  J --> K{"user confirms?"}
  K -- no --> K1["Abort, nothing changed"]
  K -- yes --> L["Pre-restore safety snapshot"]
  L --> M["Write journal intent"]
  M --> N["Apply module-by-module\n(staged, verified)"]
  N --> O{"verify counts+hashes"}
  O -- ok --> P["Commit journal\nreport + retain snapshot 14d"]
  O -- fail --> Q["Rollback from snapshot"]
  Q --> R["Report failure + one-tap retry"]
```

---

## 3. Full restore

### 3.1 Steps

1. **Manifest fetch** ও `formatVersion` / `minReaderVersion` যাচাই।
2. **Key unlock** — passphrase বা recovery key (Doc 07 §10)। ব্যর্থ হলে এখানেই থামা; কোনো Hive write নয়।
3. **Index fetch** (সব selected module) → manifest-এর shard/index hash-এর সাথে মিলিয়ে verify।
4. **Shard fetch** — module-by-module, shard-by-shard (bounded memory)। প্রতিটি decrypt + plaintext hash verify।
5. **Plan build** — নিচের টেবিল অনুযায়ী প্রতিটি record-এর action নির্ধারণ:
   | Local | Remote | Action |
   |---|---|---|
   | নেই | আছে | insert |
   | আছে, hash সমান | আছে | no-op |
   | আছে, hash ভিন্ন | আছে | conflict policy (Doc 05) |
   | আছে | নেই (tombstone) | local-only রাখা (merge) / delete (mirror) |
   | আছে | নেই (tombstone নেই) | local-only রাখা |
6. **Preview** — modules, insert/update/conflict/local-only counts, media bytes needed, schema warnings।
7. **Safety snapshot** — §6।
8. **Apply** — staged, per-module, journal সহ।
9. **Verify** — per-record hash, count reconciliation, refs openable (media)।
10. **Report** — restored/skipped/conflicts/missing media; conflict Center entries।

### 3.2 Memory discipline

- একই সময়ে এক shard (≤ 4 MB) memory-তে; apply হলে release।
- Plan-এ শুধু metadata (id, hash, action), record body নয়।
- 10k records-এ plan ≈ 1–2 MB — acceptable।
- মিডিয়া stream download → file; কখনো পুরো video memory-তে নয়।

---

## 4. Selective restore

```mermaid
sequenceDiagram
  participant U as User
  participant R as RestoreManager
  participant DEP as DependencyGraph
  participant TR as Transport

  U->>R: select ["notes","collections"]
  R->>DEP: expand dependencies
  DEP-->>R: notes → notes_media, note_meta, notes_versions, ai_trees
  DEP-->>R: collections → collection_categories, collection_templates
  R->>TR: fetch only these modules
  R-->>U: preview per module (independent toggles)
  U->>R: confirm selection
  R->>R: snapshot affected boxes only
  R->>R: apply selected modules
```

### 4.1 Module dependency graph

```text
tasks        → task_profiles, task_covers, task_versions, task_templates, task_filters
notes        → note_meta, notes_media, notes_versions, ai_trees
collections  → collection_categories, collection_templates
habits       → (none)
inbox        → (media only)
deen_personal→ (none, but content ids referenced → public content re-download note)
settings     → (none)
money        → (none)
```

Rule: parent module select না করে child select করা যাবে না (orphan ref প্রতিরোধ)। UI-তে dependent module auto-select + disabled toggle।

### 4.2 Partial module restore-এর সীমা

- Cross-module reference (task profile → cover → media) scope-এর বাইরে হলে dangling pointer থাকবে; report-এ `danglingRefs`।
- `notes` restore করে `notes_media` না করলে media placeholder দেখাবে, পরে media restore সম্ভব (resumable)।

### 4.3 ID reconciliation restore path (Correction 5)

Canonical ID reconciliation (Doc 05 §9) একটি **destructive-looking** operation, তাই restore-এর মতো একই safety discipline:

```mermaid
sequenceDiagram
  participant R as Reconciler
  participant SNAP as Snapshot
  participant J as Journal
  participant H as Hive
  participant TR as Transport

  R->>SNAP: encrypted pre-reconciliation snapshot\n(all boxes in reconciliation set)
  SNAP-->>R: snapshotId + sha256 verified
  R->>J: begin(reconcileRunId, setHash)
  R->>H: per record remap (id + idmap)
  R->>J: apply(recordKey, oldId, newId)
  alt interrupted
    R->>J: resume from last applied OR rollback via snapshot + inverse idmap
  end
  R->>TR: upload only after all sets complete (reconcileInProgress=false)
  R-->>R: verify: every id unique, refs resolve, counts equal
```

Rules:
1. Snapshot **আগে**; snapshot fail ⇒ reconciliation শুরু নয়।
2. Journal per record; `reconcileRunId` persistent; crash-এ resume/rollback, half-renamed state sync হয় না।
3. Reconciliation set (parent + children) atomic; child refs owner ও নতুন id উভয়ের জন্য।
4. Snapshot retention 14 দিন বা পরবর্তী successful sync; encrypted, sync scope-এর বাইরে।
5. Rollback-এ Hive key অপরিবর্তিত; শুধু embedded id/idmap revert।
6. Restore-এর সাথে collision হলে (একই `id` remote ও local-এ ভিন্ন content) restore apply-এর আগে reconciliation preview দেখানো হয়, silent overwrite নয়।

> **Snapshot failure = abort**, "best effort" নয় — কারণ interrupted remap relationship ভাঙতে পারে (audit D16, risk R14)।

---

## 5. Preview — কী দেখাবে

```text
┌─ Restore preview ─────────────────────────────┐
│ Source: github.com/<owner>/<repo> @ gen 87     │
│ Created: 2026-11-12 09:14 UTC (2 devices)      │
│ Backup size: 41.2 MB (data 3.1 MB, media 38 MB)│
│                                                │
│ Module          Insert  Update  Conflict  Local│
│ Notes              142      18         3      5│
│ Tasks              431       7         1      2│
│ Collections         88      12         0      0│
│ …                                              │
│ Media: 87 files, 38.1 MB (needs 38.1 MB free)  │
│ Free storage: 1.2 GB ✅                        │
│ Schema: compatible ✅ (v1)                     │
│ Conflicts: 4 → will create conflict copies     │
│                                                │
│ [ Cancel ]            [ Restore (merge) ]      │
└────────────────────────────────────────────────┘
```

অবশ্যই দেখাতে হবে: (a) `formatVersion` compatibility, (b) free space, (c) conflict count, (d) local-only count (replace mode-এ delete হবে এমন), (e) `minReaderVersion` warning।

---

## 6. Pre-restore safety snapshot

### 6.1 Scope

| Mode | Snapshot content |
|---|---|
| Merge | শুধু যে records update/delete হতে পারে (affected set) |
| Selective | affected box-গুলোর সম্পূর্ণ export |
| Replace | সব syncable box (full export) + media index |

### 6.2 Location ও format

```text
<docs>/lifeos_restore/<restoreId>/
  snapshot.json.enc          ← encrypted (same key hierarchy)
  snapshot.manifest.json     ← plaintext structural (counts, boxes, hashes)
  media-refs.json            ← absolute paths + hashes (local only, not uploaded)
  journal.json               ← apply intent + phase flags
```

- Snapshot **encrypted** (device-এ plaintext export নয়)।
- Retention: 14 দিন অথবা পরবর্তী successful restore পর্যন্ত।
- Disk space guard: snapshot size estimate preview-এ; ≤ 20% free space না থাকলে warning + selective mode suggest।

### 6.3 Snapshot create fail

Restore **abort** — snapshot ছাড়া apply নয় (Merge mode-এও)।

---

## 7. Apply / journal design

```json
{
  "restoreId": "rst_…",
  "phase": "prepared|applying|verifying|done|failed|rolled_back",
  "snapshotPath": "…",
  "modules": ["notes", "tasks"],
  "mode": "merge",
  "applied": { "notes": { "count": 160, "hashes": "…" } },
  "beforeHashes": { "notes|1730…": "sha256:…", "tasks|…": "sha256:…" },
  "startedAt": "2026-11-12T10:00:00Z",
  "updatedAt": "2026-11-12T10:04:31Z"
}
```

- প্রতি module apply-এর আগে `phase=applying`, শেষে count/hash update।
- Crash হলে startup-এ `phase != done` দেখে resume/rollback।
- `beforeHashes` সীমিত (affected set) — rollback-এর জন্য snapshot-ই primary, journal শুধু দ্রুত revert hint।

---

## 8. Rollback

| Trigger | Rollback scope |
|---|---|
| User taps rollback | snapshot-এর affected set |
| Verify fail (hash/count) | একই |
| Crash-এর পরে inconsistent | journal + verify → partial rollback |
| Wrong key | কোনো rollback দরকার নেই (write হয়নি) |

Process:
```text
1. read snapshot.manifest
2. decrypt snapshot
3. for each affected record: restore previous value (or delete if didn't exist)
4. verify hashes == beforeHashes
5. delete journal (or mark rolled_back)
6. report + keep snapshot until user dismisses
```

**Rollback নিজেও idempotent** — দুইবার চালালে একই state।

Rollback fail (rare — disk full): UI-তে snapshot path দেখানো + manual instruction; কোনো data delete নয়।

---

## 9. Partial restore failure

Case: notes apply সফল, tasks-এ fail।

Options (design choice):
- **Per-module atomicity:** module শেষ না হলে সেই module-এর partial apply rollback; অন্যান্য সফল module থাকে।
- Global all-or-nothing নয় — কারণ বড় restore-এ সব rollback ব্যয়বহুল এবং সফল অংশ নষ্ট করা অর্থহীন।
- Report-এ স্পষ্ট: `notes: restored (160)`, `tasks: failed, rolled back`, `retry available`।

---

## 10. Missing media handling

- Data restore প্রথমে (media refs sha সহ)।
- Media download আলাদা phase; fail হলে restore fail নয়।
- Report: `media: 80/87 downloaded, 7 pending (retry in background)`।
- `mediaPending` queue persistent; next app start-এ retry।

---

## 11. Encryption key failure

| Failure | Behavior |
|---|---|
| Wrong passphrase | reject before any write; show attempts + recovery key option |
| Recovery key checksum fail | UI: "invalid key format"; no write |
| Key valid, shard decrypt fail | shard re-download একবার; তারপর abort (integrity) |
| Keyring missing keyId | `schema_incompatible` / newer backup; abort |
| Key rotation in progress | multiple keyIds valid; newest new writes-এর জন্য |

**কখনো:** key failure-এ "empty restore" বা "reset local data" নয়।

---

## 12. Network interruption

- শুধু **idempotent GET** (manifest/index/shard/blob) — resume নিরাপদ।
- Resume point: completed shard list journal-এ।
- Timeout: per-request 30 s; 3 retry; তারপর partial pause।
- Offline হলে restore paused state persist; app restart-এ resume offer।
- Media large download: HTTP Range ব্যবহার করা যাবে (GitHub blob API range সমর্থন করে না — তাই পুরো blob; ভবিষ্যতে CDN pointer)।

---

## 13. Crash recovery matrix

| Crash point | State | Startup action |
|---|---|---|
| Before preview | কিছুই নয় | no-op |
| During snapshot creation | আংশিক snapshot | delete incomplete snapshot dir; abort restore |
| After snapshot, before journal | snapshot আছে, restore নেই | orphan snapshot cleanup (7 দিন) |
| During apply (module k) | module k partial | journal → rollback module k, তারপর resume/abort prompt |
| After apply, before verify | সব applied | verify চালান; ok হলে done, নাহলে rollback |
| After verify, before report | applied+verified | mark done, report regenerate |
| During rollback | partial rollback | rollback আবার চালান (idempotent) |

---

## 14. Restore vs Sync-এর সম্পর্ক

- Restore শেষে `sync_metadata` **rebuild** হয় (remote rev/hash = lastSynced)।
- Restore-এ তৈরি conflict copy গুলো normal record হিসেবে queue-তে যায় (পরের sync-এ upload)।
- Restore নিজে **কোনো upload করে না** (শুধু download/apply), যাতে অসম্পূর্ণ restore remote-এ না যায়। ব্যতিক্রম: Replace mode-এ local-only delete গুলো remote-এ reflect করতে হবে — সেটা পরের sync-এ tombstone হিসেবে যাবে; restore-এর অংশ নয়।

---

## 15. Restore report (user-facing)

```text
Restore completed ✔
  Notes        160 records (142 new, 18 updated)
  Tasks        438 records (431 new, 7 updated)
  Conflicts      4 (conflict copies created)
  Media         80 downloaded, 7 pending
  Skipped        5 local-only records kept
  Duration      3m 21s
  Snapshot      kept until 2026-11-26 (rollback available)
```

---

## 16. Honest limitations

| Guarantee | Status |
|---|---|
| Restore silent overwrite করবে না | ✅ |
| Restore সবসময় rollback করা যাবে | ⚠️ snapshot disk space থাকলে |
| Restore কখনো fail করবে না | ❌ |
| Partial restore সবসময় atomic | ❌ per-module atomic only |
| Media সবসময় restore হবে | ❌ > 50 MB defer / remote missing |
| Key ছাড়া restore | ❌ by design |
| Restore নিজে remote mutate করবে না | ✅ |

---

## 17. Acceptance criteria

- [x] Full + selective restore
- [x] Preview before restore (counts, conflicts, bytes)
- [x] Integrity verification chain
- [x] Schema compatibility guard
- [x] Migration during restore (read-time)
- [x] Pre-restore safety snapshot (encrypted)
- [x] Rollback + idempotent
- [x] Partial failure policy (per-module)
- [x] Missing media
- [x] Encryption key failure
- [x] Network interruption resume
- [x] Crash recovery matrix
- [ ] বাস্তবায়ন — Phase 14
