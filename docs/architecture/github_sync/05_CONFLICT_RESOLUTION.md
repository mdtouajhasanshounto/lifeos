# 05 — Conflict Resolution Strategy

> DESIGN ONLY. Naive Last-Write-Wins (LWW) **একমাত্র** strategy নয় — কারণ device clock অনির্ভরযোগ্য এবং বেশিরভাগ Hive box-এ `updatedAt` নেই।
>
> এই document-এ **Correction 2** (merge semantics), **Correction 3** (causal revision tracking) এবং **Correction 5** (canonical ID reconciliation)-এর design প্রয়োগ করা হয়েছে। কোনো code/DB/config change এই phase-এ নয়।

---

## 1. Conflict কেন অনিবার্য

| কারণ | Evidence |
|---|---|
| দুই device একই record edit করতে পারে (offline) | offline-first app, 42 box |
| Clock skew | `DateTime.now()` device clock; NTP নেই; timezone পরিবর্তনযোগ্য |
| `updatedAt` অনেক box-এ নেই | audit D4 (`expenses`, `habits`, `inbox`, `clipboard`, `prices`, `shopping_list`, `inventory`, `qr_history`) |
| `rev` local counter, দুই device-এ একই rev সম্ভব | rev device-agnostic নয় |
| Aggregate single-key record | `amal_routines:v1`, `deen_review:items` — field-level merge ছাড়া পুরো map overwrite হবে |
| Tombstone vs edit | B delete করে, A edit করে — কোনটা জেতে? |
| Duplicate canonical ID | millis id দুই device-এ একই (D2) |

**তাই base:** per-record **version vector** + **common-ancestor (`baseHash`) + per-field base hash** + **content-aware merge policy**। Wall-clock timestamp শুধু display/tie-break hint; কখনো একমাত্র ordering নয়।

---

## 2. Causal revision model (Correction 3)

### 2.1 Per-record metadata

`sync_metadata` sidecar-এ প্রতিটি record-এর জন্য:

```text
rev                 int, device-local mutation counter (increment on every observed change)
deviceId/deviceTag  কে শেষ লিখেছে (attribution only)
versionVector       { deviceTag → seq }  per-record causal counter
baseHash            শেষ successful sync-এ যে content hash ছিল (common ancestor)
parentHash          এই revision যে content থেকে তৈরি (linear hint)
baseFieldHashes     { field → hash } — mergeable allowlist field-এর base
lastSyncedHash      শেষ sync-এ remote/local-এ যা ছিল
contentHash         বর্তমান canonical payload hash
```

- `rev` কখনো cross-device ordering প্রমাণ নয়; দুই device-এ `rev=5` সম্পূর্ণ ভিন্ন content হতে পারে।
- `versionVector` per-device monotonically বাড়ে (device নিজের entry-তে +1), remote apply-এ remote entry merge হয়।
- `baseHash` **অপরিহার্য:** এটা ছাড়া "কে আগে বদলেছে" জানা যায় না, আর 3-way merge-এর base পাওয়া যায় না।
- `baseFieldHashes` শুধু mergeable field-এর জন্য (reversible booleans, tag/date sets, session list) — পুরো record copy নয়, তাই storage সাশ্রয়ী।

### 2.2 Sequential vs concurrent — নির্ধারণের নিয়ম

তিনটি input: `localHash`, `remoteHash`, `baseHash` + দুই পক্ষের `versionVector`।

| Situation | Classification | Action |
|---|---|---|
| `localHash == remoteHash` | converged | no-op, mark synced |
| `localHash == baseHash` | local unchanged | fast-forward download |
| `remoteHash == baseHash` | remote unchanged | fast-forward upload |
| `localVV` dominates `remoteVV` **এবং** `remoteHash == baseHash` | remote-seen, local ahead | upload (sequential) |
| `remoteVV` dominates `localVV` **এবং** `localHash == baseHash` | local-seen, remote ahead | download (sequential) |
| `localVV` dominates `remoteVV` কিন্তু `remoteHash != baseHash` | remote-এ unseen change | **concurrent** (divergence) |
| `remoteVV` dominates `localVV` কিন্তু `localHash != baseHash` | local-এ unseen change | **concurrent** |
| neither dominates (divergent vectors) | concurrent | merge policy / conflict |
| vectors equal, hashes different | same causal point, different content | concurrent (schema/sidecar anomaly) |
| `baseHash` absent (sidecar loss) | unknown base | policy-specific; default **manual/conflict copy** |
| `parentHash` chain linear এবং `local.parentHash == remoteHash` | sequential | local ahead |
| `parentHash` chain linear এবং `remote.parentHash == localHash` | sequential | remote ahead |

Formal dominance: `A ⊒ B` iff প্রতিটি device tag-এ `A[tag] >= B[tag]` এবং অন্তত একটিতে `>`. এটা না হলে concurrent। **Wall clock এই decision-এ নেই।**

### 2.3 কেন এটা দরকার

- দুটি device একই field একই সময়ে বদলালে `versionVector` divergence দেখায় → conflict copy (data loss নেই)।
- একটি device আগে sync করে তারপর অন্যটি edit করলে vector dominance দেখায় → sequential fast-forward (অপ্রয়োজনীয় conflict copy নেই)।
- `rev` collision বা clock skew আর ভুল ordering তৈরি করে না।

### 2.4 Storage / performance trade-off

| Item | Cost | Mitigation |
|---|---|---|
| `versionVector` per record | `devices × ~20 B`; 10k record × 4 device ≈ 800 KB | শুধু syncable record; revoked + retention-পুরনো device entry prune; cap 16 device |
| `baseFieldHashes` | allowlisted 3–6 field × 32 B | শুধু mergeable field; hash prefix 16 B হলে আরও কম |
| `baseHash`/`parentHash` | 2 × 32 B | hex string নয়, base64/prefix |
| Recompute on every edit | O(changed fields) | ChangeDetector ইতিমধ্যে hash করে; additive |
| Sidecar rebuild | remote index + local scan | `baseHash` remote থেকে rebuild সম্ভব নয় → conservative manual mode |

> **Trade-off accepted:** সামান্য sidecar size বাড়িয়ে data-loss-prone LWW বাদ দেওয়া হয়েছে। Sidecar-compatible: নতুন field additive; পুরনো reader ignore করবে; কোনো Hive adapter change নেই।

---

## 3. Conflict detection ও class table

Local state: `lastSyncedRev, lastSyncedHash, baseHash, localVV, localHash`। Remote: `remoteRev, remoteHash, remoteVV, remoteParentHash`।

| # | Class | Example | Auto? | Default action |
|---|---|---|---|---|
| C1 | Non-overlapping fields, same record | A title বদলায়, B rating বদলায় | ✅ | field-level 3-way merge |
| C2 | Same scalar field, different value | দুজনেই `title` বদলায় | ❌ | conflict copy + NeedsUser |
| C3 | Set field, concurrent add | A tag `x`, B tag `y` | ✅ | threeWaySet union of additions |
| C3b | Set field, one side remove | A tag `x` remove, B অপরিবর্তিত | ✅ | removal preservable (reversible) |
| C4 | Derived/numeric field | `actualMinutes` | ✅ (শুধু sessions থেকে) | session union + derive; field value কখনো max/sum নয় |
| C5 | Free text field | `Note.content`, `review` | ❌ | conflict copy (no silent merge) |
| C6 | Delete vs edit | tombstone vs live edit | ❌ | edit conflict copy; original tombstone থাকে |
| C7 | Both delete | — | ✅ | converged delete |
| C8 | Duplicate canonical ID | millis collision | ❌ | deterministic owner + new UUID + reconciliation set |
| C9 | Aggregate map (single key) | `deen_review:items` | ⚠️ | key-level 3-way; per-key C1/C2 |
| C10 | Schema version mismatch | A app old, B app new | ❌ | newer schema read-only; local write blocked |
| C11 | Media same ref different blob | cover বদলেছে দুই device-এ | ❌ | both blobs retained; record conflict copy |
| C12 | Stale/revoked device reconnect | vector অনেক পিছিয়ে | ✅/❌ | Flow 16 gate; archive-এ deleted থাকলে upload নয় |
| C13 | Missing revision metadata | sidecar rebuild | ❌ | no base ⇒ manual/conflict copy (never silent overwrite) |
| C14 | Whole-record replace policy | `task_versions` snapshot | ⚠️ | policy-allowed LWW **শুধু** append-only derived data-তে |

---

## 4. Merge policy catalog (Correction 2)

ModuleRegistry-তে per-module + per-field policy declare হবে। Policy **কম** সংখ্যক, প্রতিটির সুনির্দিষ্ট semantics:

```text
threeWayScalar   reversible scalar; base/local/remote compare
eventState       boolean event + timestamp/history; completion ও uncompletion
threeWaySet      add/remove distinguishable set merge
sessionUnion     stable-id session list union; derived totals
keyUnion         aggregate map key-level recursive merge
replaceWhole     append-only/derived record; explicit policy ছাড়া ব্যবহার নয়
manualOnly       কখনো auto নয়
```

### 4.1 `threeWayScalar` — reversible boolean/scalar

```text
if local == remote:            return local
if local == base:              return remote      # local unchanged
if remote == base:             return local       # remote unchanged
if both changed, local == remote: return local
else:                          CONFLICT (NeedsUser)   # NOT OR, NOT LWW
```

- প্রযোজ্য: `favorite`, `archived`, `isPinned`, `private` (ব্যতিক্রম: privacy-safe true-wins), `rating`, `priority`।
- **`false` একটি বৈধ পরিবর্তন** — unarchive/unfavorite হারায় না।
- দুই পক্ষই ভিন্নভাবে বদলালে (`true` vs `false`) কোনো silent pick নেই; conflict copy/NeedsUser।

### 4.2 `eventState` — completion **ও uncompletion**

`isCompleted` + `completedAt` + optional `completionEvents[]` একসাথে evaluate হয়:

| base | local | remote | Result |
|---|---|---|---|
| false | true | false | completed (local event) |
| false | false | true | completed (remote event) |
| true | false | true | uncompleted (local event) — remote unchanged |
| true | true | false | uncompleted (remote event) |
| false | true | true | completed; `completedAt` differ হলে earlier event canonical, both event ids history-তে |
| true | false | false | uncompleted; two independent uncompletion events converge |
| true | false | true (with new `completedAt`) | **concurrent uncomplete vs re-complete → CONFLICT**, OR নয় |

Rules:
- Completion **idempotent** (already true + true = true); uncompletion **reversible** এবং হারায় না।
- `completedAt` removal কখনো silently ignore নয়: uncompletion event-এ `completedAt` clear + `completionEvents`-এ `{eventId, type: uncomplete, at}` append।
- `completionEvents` unique `eventId` (UUID) দ্বারা dedupe; same id different payload → conflict।
- `completedDates` (habits) `threeWaySet`, `isCompleted` থেকে আলাদা; দুটোকে একই field ভাবা যাবে না।

### 4.3 `threeWaySet` — add/remove distinguishable

Base `B`, local `L`, remote `R`:

```text
added   = (L \ B) ∪ (R \ B)
removed = (B \ L) ∪ (B \ R)
result  = (B ∪ added) \ removed
conflict if an element is in added on one side AND in removed on the other
           (possible only when the other side saw the add earlier — genuine race)
```

- Concurrent add (দুই পক্ষই নতুন) → union; কেউ হারায় না।
- Sequential remove (base-এ ছিল, এক পক্ষ সরিয়েছে, অপর পক্ষ অপরিবর্তিত) → remove wins; **history event** রাখা হয় যাতে undo/restore সম্ভব।
- এক পক্ষ add + অপর পক্ষ একই element remove (উভয়ই base-এর বাইরে/ভিতরে ভিন্ন view) → conflict, silent union নয়।
- প্রযোজ্য: `tags`, `completedDates`, `bookmarks`, `categories` (list), `relatedTaskIds`।
- Removal event sidecar-এ `{field, op: remove, value, at, deviceTag}` হিসেবে থাকবে; এটাই "removal silently ignore" প্রতিরোধ করে।

### 4.4 `sessionUnion` — focus sessions

- প্রতিটি session-এর **stable unique `sessionId`** (UUID v4) বাধ্যতামূলক; `startedAt` unique key নয় (একই millisecond সম্ভব)।
- Union by `sessionId`; same id different payload → conflict copy, silently overwrite নয়।
- `actualMinutes` **কখনো** দুই পক্ষের `actualMinutes`-এর max/sum নয়; `sum(unique sessions-এর minutes)` থেকে derive হয়।
- Legacy record যাতে session list নেই: `legacyManualMinutes` আলাদা scalar (threeWayScalar); total = `sum(sessions) + legacyManualMinutes` (negative clamp 0)। Legacy scalar কে session হিসেবে গণ্য করা যায় না।
- Session delete: `sessionTombstones` (id + deletedAt) → union-এর পরে বাদ; silent loss নয়।

### 4.5 `keyUnion`

- Aggregate map (`deen_review:items`, `settings`, `task_profiles.customFields`) key-level recursive merge।
- প্রতিটি key-এর value scalar হলে `threeWayScalar`; nested map হলে recursive `keyUnion`; set হলে `threeWaySet`।
- Same key, same value → converge; same key, different changed value → conflict copy/NeedsUser।
- Aggregate record-এর পুরো map কখনো blindly replace হয় না (single-key overwrite data loss)।

### 4.6 `replaceWhole`

- শুধু append-only/derived data (`task_versions`, `notes_versions`, `task_templates` snapshot)।
- `updatedAt` উভয় পক্ষে থাকলে এবং `remote.rev >= local.rev` হলে policy-allowed LWW; তবু snapshot/conflict copy রাখা হয়।
- User-authored content-এ `replaceWhole` নিষিদ্ধ।

### 4.7 `manualOnly`

- `inbox` free text, vault-adjacent metadata, schema mismatch, unknown module: কখনো auto নয়।
- NeedsUser + conflict copy; user ছাড়া কোনো overwrite নেই।

### 4.8 Module policy matrix

| Module | Policy | Auto-merge fields | Manual / conflict-copy fields |
|---|---|---|---|
| `notes` | `threeWayScalar` + `threeWaySet` | `tags` (set), `isPinned`, `isArchived`, `private` (privacy true-wins) | `title`, `content` |
| `notes_versions` | `replaceWhole` (append log) | union by `(at, hash)`, same id conflict | — |
| `tasks` | `eventState` + `threeWayScalar` + `threeWaySet` | `isCompleted`/`completedAt` (eventState), `favorite`, `archived`, `tags`, `items` (keyUnion by item id), `sessions` (sessionUnion) | `title`, `description`, `priority`, `deadline`, `category`, `expectedCost`, `recurrence` |
| `task_profiles` | `keyUnion` | `tags`, `relatedTaskIds` (set), `customFields` (recursive) | conflicting scalar key |
| `task_covers` | `replaceWhole` | — | `imagePath` (media conflict) |
| `task_versions` | `replaceWhole`/append | snapshot union by `at` | — |
| `habits` | `threeWaySet` + `eventState` | `completedDates` (set), `isCompleted`-like state if present | `name` |
| `expenses` | `threeWayScalar` | — | `title`, `amount`, `category`, `date`, `isIncome` |
| `inbox` | `manualOnly` | `processed` (eventState) | `text`, `ocrText`, `path` |
| `deen_personal` | `keyUnion` | daily logs key-level; `salah` counters eventState | conflicting scalar |
| `collections` | `threeWayScalar` + `threeWaySet` + `sessionUnion` | `tags`, `favorite`, `sessions` (by sessionId), `quotes` (by id) | `title`, `rating`, `review`, `notes`, `status`, `coverImagePath` |
| `settings` | `keyUnion` | প্রতি key আলাদা `threeWayScalar` | same-key conflicting scalar |
| unknown/new module | `manualOnly` | — | সব |

### 4.9 Auto-merge কখন **নয়**

- `baseHash`/`baseFieldHashes` absent (sidecar loss বা প্রথমবার unknown)।
- Field allowlist-এ নেই।
- দুই পক্ষই base থেকে ভিন্নভাবে scalar বদলেছে।
- Same stable id-তে ভিন্ন payload (sessions, events, aggregate keys)।
- Schema version mismatch।
- Media same slot different blob।

এসব ক্ষেত্রে **NeedsUser / conflict copy** — "correctness guaranteed নয়" এমন কিছু auto-merge করা হয় না।

---

## 5. Field-semantics detail (কেন OR/max বাদ)

| Field | পুরনো (বাদ) | নতুন rule | কারণ |
|---|---|---|---|
| `isCompleted` | OR | `eventState` completion + uncompletion | OR করলে uncomplete কখনো সম্ভব নয় |
| `favorite` | OR | `threeWayScalar` | unfavorite একটি বৈধ reversible intent |
| `archived` | OR | `threeWayScalar` | unarchive reversible |
| `tags` | union | `threeWaySet` addition/removal আলাদা | union করলে remove চিরতরে হারায় |
| `completedDates` | union | `threeWaySet` + removal events | ভুল করে যোগ করা date remove করা যায় |
| `sessions` | union by timestamp | `sessionUnion` by stable `sessionId` | timestamp collision |
| `actualMinutes` | max | unique sessions থেকে derive | max ভুল total দেয়; sessions-ই truth |
| `order` | local/max | `threeWayScalar` (conflict হলে manual) | reorder intent হারানো যাবে না |
| `items` | union by name | `keyUnion` by item id + eventState | same-name duplicate নয় |

---

## 6. Delete-vs-edit conflict ও tombstone rules

Scenario: Device B note delete করে (tombstone rev 6, deletedAt T2)। Device A offline-এ edit করে (rev 6, hash H)। A reconnect করে।

```mermaid
sequenceDiagram
  participant A as Device A (edited)
  participant GH as GitHub
  participant B as Device B (deleted)

  B->>GH: tombstone rev6, gen 44
  A->>GH: manifest gen44 (was 43)
  A->>A: remote deleted, local edited + vv divergence → C6
  A->>GH: GET tombstone record (no data)
  A->>A: resurrect as CONFLICT COPY (new id)
  A->>A: original id remains tombstone
  A->>GH: upload conflict copy (gen 45)
  A-->>A: Conflict Center: "Deleted on Device B, edited on Device A"
```

Rules:
1. Edit data হিসেবে টিকে যাবে (conflict copy) — user work হারাবে না।
2. Original id deleted থাকে — resurrection prevention।
3. Conflict copy: নতুন UUID, `conflictOf`, `conflictReason = deleted-elsewhere`, `conflictAt`।
4. Tombstone **GC শুধু** Doc 03 §9.1-এর সব শর্ত পূরণ হলে; retention একা নয়। কোনো `stale` device থাকলে GC নেই।
5. GC হয়ে গেলে এবং stale device ফিরে এলে: Flow 16 gate; archive-এ delete পাওয়া গেলে **upload নয়** — conflict copy + notice।
6. `deletedAt`-এর বয়স দিয়ে minor edit discard করার কোনো default নেই; user setting থাকলেও default safe (copy)।
7. Tombstone-এর `versionVector` delete event-কেও cover করে, যাতে edit-vs-delete causal ordering বোঝা যায়।

---

## 7. Conflict copy — format ও আচরণ

### 7.1 Local representation

```json
{
  "id": "c1d2e3f4-…-uuid",
  "conflictOf": "1730000000000",
  "conflictReason": "same-field|deleted-elsewhere|duplicate-id|media-diverged|session-diverged",
  "conflictAt": "2026-11-12T09:40:00Z",
  "conflictDevice": "d3f1a9c2",
  "conflictPeerDevice": "9a8b7c6d",
  "conflictBaseHash": "sha256:…",
  "title": "Original title (conflicted copy 2026-11-12)"
}
```

- Copy একই module-এ যায়; parent/child relation copy-ও বহন করে না (orphan এড়াতে), শুধু `conflictOf`।
- `sync_conflicts` box: `{conflictId, box, originalId, copyId, localRev, remoteRev, baseHash, createdAt, status}`।
- Resolution journal-ভুক্ত; Undo 14 দিন snapshot থেকে।

### 7.2 Copy bound

- একই `(originalId, conflictReason)`-এ 24 ঘণ্টায় সর্বোচ্চ 3 copy।
- 4th conflict → copy নয়, **merge pending** state; Conflict Center-এ detach (user resolution বাধ্যতামূলক)।

---

## 8. Clock skew handling

| ব্যবহার | নিয়ম |
|---|---|
| `updatedAt` | শুধু display + policy-allowed tie-break hint |
| Causal ordering | `versionVector` + `baseHash`/`parentHash` (primary) |
| Conflict decision | causality; timestamp নয় |
| Tombstone GC | `deletedAt` + device state/ack + archive (retention একা নয়) |
| Media file mtime | ব্যবহার হয় না (sha256 authoritative) |
| GitHub commit time | optional reference, ordering প্রমাণ নয় |

---

## 9. Canonical ID reconciliation (Correction 5)

### 9.1 Deterministic owner (local duplicate)

Prerequisite: encrypted safety snapshot + journal (Doc 09 §4.3)।

```mermaid
flowchart TD
  A["Scan: id → [hiveKey1, hiveKey2]"] --> B{"hash equal?"}
  B -- "yes" --> C["exact duplicate: keep owner, other = alias (no delete)"]
  B -- "no" --> D["owner = earliest valid createdAt"]
  D --> D2{"createdAt tie / invalid?"}
  D2 -- "yes" --> E["tie-break: lowest Hive key (local only)"]
  D2 -- "no" --> F["other records → new UUID v4"]
  E --> F
  F --> G["persist idmap + reconciledFrom=oldId"]
  G --> H["conflict notice (non-blocking)"]
```

- Owner selection: **earliest valid `createdAt`**, tie-break **lowest Hive key** (শুধু local deterministic; Hive key কখনো remote identity নয়)।
- Unique UUID/millis ID **কখনো regenerate নয়**।
- Hive auto-key অপরিবর্তিত থাকে; remap শুধু embedded `id` + sidecar `idmap`।
- Duplicate record delete হয় না; নতুন UUID-তে copy (content preserved)।

### 9.2 Cross-device same-ID / different-record

- Remote `idRegistry` (encrypted, `data/_ids/owners.json.enc`) → `{id: {owner: deviceTag, firstSeenGeneration}}`.
- প্রথম successfully uploaded claim owner; একই generation-এ দুই claim হলে **lower deviceTag** deterministic winner; loser নতুন UUID + conflict copy।
- Owner device offline-এ থাকলেও registry authoritative; owner record না পাওয়া গেলে (`owner` stale) winner re-election + conflict copy — silent overwrite নয়।
- Owner নিয়ম শুধু identity; content merge policy আলাদা।

### 9.3 Related records ও foreign refs — reconciliation **set**

একটি record remap হলে তার সাথে যুক্ত সব record একই set-এ:

```text
notes ↔ note_meta, notes_media, notes_versions, ai_trees
tasks ↔ task_profiles, task_covers, task_versions, task_trash, parentId/relatedTaskIds
collections ↔ collection_templates, collection_meta, media refs
```

Rules:
- Child payload **owner ও নতুন id উভয়ের জন্য** duplicate করা হয় (relationship ভাঙে না)।
- Foreign reference (`Task.parentId`, `relatedTaskIds`, collection links) **owner-এর দিকেই** থাকে; ambiguous হলে conflict notice, silent rewrite নয়।
- `idmap` bidirectional: old→new, new→old (audit)।
- Remap set journal-ভুক্ত; atomic per set।

### 9.4 Idempotency ও interrupted run

- `reconcileRunId` per run; persisted mapping দেখে দ্বিতীয় scan-এ কোনো পরিবর্তন নেই।
- প্রতিটি remap step journal-এ `intent → applied`; crash হলে startup-এ:
  - applied set verify করে resume, অথবা
  - incomplete set rollback (snapshot + inverse idmap)।
- Half-renamed state কখনো sync-এ যায় না (`reconcileInProgress` gate)।
- Pre-reconciliation snapshot encrypted; retention 14 দিন বা পরবর্তী successful sync পর্যন্ত।

### 9.5 Missing ID (`qr_history`)

- Hive key device-local ⇒ id হিসেবে ব্যবহার নয়।
- `synthetic:<sha256-prefix>` content-derived; `idSource=synthetic`; `idmap` persist।
- একই content দুই device-এ → একই synthetic id (dedupe); ভিন্ন content → ভিন্ন id।
- Synthetic id কখনো regenerate নয়।

---

## 10. Missing revision metadata (sidecar loss)

Scenario: `sync_metadata` corrupt/মুছে গেছে, user boxes intact।

Recovery:
1. প্রতিটি record hash compute; remote index থেকে `remoteHash`।
2. `localHash == remoteHash` → synced (rev = remoteRev)।
3. `localHash != remoteHash` → **C13**; `baseHash` নেই ⇒ auto-merge **নয়**।
4. Conservative: remote কে base ধরা, local conflict copy (user work রক্ষা)।
5. `settings`/aggregate → `keyUnion` (base ছাড়া শুধু additive key; conflicting key manual)।
6. journal `metadataRebuild=true`; UI report।

> Cost: একবার সব conflicting record copy; silent data loss-এর চেয়ে ভালো।

---

## 11. Media conflict

- `notes_media[nid]` → union by sha256; same sha different name → same blob, alias name।
- `collection_items.coverImagePath` / `task_covers.imagePath` → single slot C2; both blobs retained; record-এ একটি primary, conflict copy-তে অন্যটি।
- Media hash authoritative; mtime নয়।
- Media delete vs reference: refcount 0 + grace period; history snapshot।

---

## 12. Stale / revoked device re-entry

- `stale`: 30 দিন inactive বা 200 generation পিছিয়ে।
- `revoked`: user explicitly removed (lost device)।
- `re-enrolled`: full reconciliation সম্পূর্ণ, নতুন `enrollEpoch`।

Rules:
- `stale`/`revoked` device-এর upload blocked; Flow 16 gate (manifest `gcEpoch`, `minRetainedGeneration`, tombstone archive, local snapshot, per-record classification)।
- Archive-এ deleted record পাওয়া গেলে upload নয় — "recovered items" hold + user decision।
- Gate-এর আগে কোনো "sync now" নেই; UI কারণ দেখায়।
- `revoked` device re-enroll করতে পারে **শুধু** active device approval বা passphrase + recovery key দিয়ে; নতুন epoch-এ পুরনো ack carry হয় না।
- Tombstone GC-তে revoked device-এর ack গোনা হয় না, কিন্তু re-entry gate বাধ্যতামূলক।

---

## 13. Manual resolution UX (Conflict Center)

| Element | Content |
|---|---|
| List | type, module, title, devices, causal info (`vv`, base hash) |
| Detail | side-by-side local/remote, changed fields highlighted, base version |
| Actions | `Keep local`, `Keep remote`, `Keep both (copy)`, `Edit & save` |
| Bulk | module-level keep-all (explicit confirm) |
| Safety | প্রতিটি action journal; Undo 14 দিন snapshot থেকে |

Outcomes:
- `Keep local` → rev+1, new vv; remote version audit log-এ 14 দিন (silent loss নয়)।
- `Keep remote` → local apply; আগের local snapshot-এ।
- `Keep both` → conflict copy (default auto path)।

---

## 14. Resolution algorithm (pseudocode, documentation only)

```text
resolve(local, remote, policy):
  if local.hash == remote.hash and local.deleted == remote.deleted:
      return Noop

  if remote.hash == local.baseHash:      # local ahead (sequential)
      return FastForwardLocal
  if local.hash == remote.baseHash:      # remote ahead (sequential)
      return FastForwardRemote

  causal = classify(local.vv, remote.vv, local.baseHash, local.hash, remote.hash)
  if causal == LOCAL_AHEAD and remote.hash == local.baseHash:  return FastForwardLocal
  if causal == REMOTE_AHEAD and local.hash == local.baseHash:  return FastForwardRemote
  if causal == CONCURRENT:
      if local.deleted != remote.deleted:
          return DeleteVsEdit(edited_side = conflict_copy)
      if not local.baseFieldHashes:      # no base ⇒ no safe merge
          return NeedsUser
      switch policy.kind:
        case eventState:      return mergeEventState(local, remote, base)
        case threeWayScalar:  return mergeScalar(local, remote, base)   # conflict if both changed differently
        case threeWaySet:     return mergeSet(local, remote, base)      # add/remove distinct
        case sessionUnion:    return mergeSessions(local, remote)       # by sessionId; derive totals
        case keyUnion:        return mergeKeys(local, remote, base)
        case replaceWhole:    return policy.allowedLWW ? RemoteWins : ConflictCopy
        case manualOnly:      return NeedsUser
  return NeedsUser
```

**Invariant:** কোনো branch-এ local/remote data silently বাদ যায় না। `RemoteWins` শুধু policy-allowed append-only data-তে, snapshot সহ। Auto-merge শুধু তখনই যখন base + policy correctness দেয়।

---

## 15. Honest limits

| Guarantee | Status | Why |
|---|---|---|
| কোনো conflict-এ data loss নয় | ✅ achievable | conflict copy + snapshot + event history |
| সব conflict auto-resolve | ❌ impossible | semantic text; uncomplete vs re-complete |
| Conflict শূন্য | ❌ impossible | offline multi-device |
| Conflict copy bounded | ⚠️ partial | 3/day guard + manual detach |
| Tombstone কখনো GC হবে না | ❌ by design | gate-সাপেক্ষে GC |
| Edit-এর total order নির্ভুল | ❌ impossible | causality partial order; concurrent-এ order নেই |
| Duplicate ID সব ক্ষেত্রে auto-fix | ⚠️ partial | ambiguous cross-device owner → conflict notice |
| Removal কখনো হারাবে না | ✅ achievable | set base diff + removal events |
| Uncompletion সব ক্ষেত্রে বুঝবে | ⚠️ partial | true↔false race → NeedsUser (silent pick নয়) |

---

## 16. Test matrix (conflict/causal/ID)

| ID | Scenario | Expected |
|---|---|---|
| CF-01 | A edits title, B edits rating | 3-way merge, no conflict |
| CF-02 | A ও B same title ভিন্ন | conflict copy, both preserved |
| CF-03 | A adds tag x, B adds tag y | set union |
| CF-04 | A removes tag x (B unchanged) | removal preserved + event |
| CF-05 | A deletes, B edits | tombstone + conflict copy |
| CF-06 | Same millis id, different records | deterministic owner + new UUID |
| CF-07 | Same rev, different hash | causal divergence → conflict copy |
| CF-08 | Metadata emptied | rebuild + conservative copies |
| CF-09 | Old device 90 gen behind, no local change | fast-forward |
| CF-10 | Old device behind, local changes | per-record causal rules |
| CF-11 | Cover image two devices | both blobs; record conflict |
| CF-12 | Settings same key different value | conflict copy |
| CF-13 | 4th conflict/24h | manual detach, no copy |
| CF-14 | Schema newer remote | read-only block |
| CV-01 | A edits (vv A=2), B syncs then edits (vv B=1,A=2) | B sequential ahead, fast-forward |
| CV-02 | A and B edit offline from same base | vv divergence → policy merge |
| CV-03 | Same wall-clock timestamp, different content | causality decides; no LWW |
| CV-04 | Clock 2 days ahead device | no wrong fast-forward/conflict |
| CV-05 | `baseHash` missing | NeedsUser/manual, never silent |
| MR-01 | Complete on A, uncomplete on B (B saw completion) | uncompleted |
| MR-02 | Uncomplete on A, re-complete on B (concurrent) | conflict, both events kept |
| MR-03 | favorite true/false concurrent | conflict, not OR |
| MR-04 | archived true/false concurrent | conflict, not OR |
| MR-05 | tags add vs remove same element | conflict or removal-event per rule |
| MR-06 | completedDates removal | removed + event, not silently ignored |
| MR-07 | sessions same `startedAt` different ids | both kept |
| MR-08 | sessions same id different payload | conflict copy |
| MR-09 | actualMinutes 30 vs 40, sessions 30+10 | derived 40 from sessions; field values ignored |
| MR-10 | legacy manual minutes + sessions | sum + legacy adjustment |
| ID-01 | local duplicate id, earliest createdAt | owner + remap set |
| ID-02 | cross-device same id, simultaneous claim | lower deviceTag owner, loser copy |
| ID-03 | related child refs | child duplicated for both ids |
| ID-04 | interrupted reconciliation | resume/rollback, no half-rename |
| ID-05 | rerun reconciliation | idempotent, zero changes |
| GC-01 | retention passed, stale device exists | GC blocked |
| GC-02 | all active ack, no stale | archive + GC |
| GC-03 | archive upload fail | GC abort, tombstones intact |
| GC-04 | stale device returns after GC | Flow 16 gate, no resurrection upload |

---

## 17. Acceptance criteria

- [x] Naive LWW একমাত্র strategy নয়
- [x] Causal revision: version vector + common ancestor + per-field base (Correction 3)
- [x] Reversible booleans: OR নয়, threeWayScalar
- [x] Completion **ও** uncompletion; completed-date removal event
- [x] Tags/completedDates add/remove distinguishable (threeWaySet)
- [x] Sessions stable unique id; `actualMinutes` derived
- [x] Incompatible concurrent ops → conflict/NeedsUser, not fake auto-merge
- [x] Delete-vs-edit + GC gate (Correction 1)
- [x] Duplicate/missing/cross-device ID reconciliation + related set + snapshot (Correction 5)
- [x] Clock skew-এর প্রভাব সীমিত
- [x] Media conflict
- [x] Old/stale/revoked device reconnect
- [x] Preservation invariant documented
- [ ] বাস্তবায়ন — Phase 4/10/11
