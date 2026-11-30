# 03 — Data Schema, Record Envelope & Backup Manifest

> DESIGN ONLY. এই document-এ যা আছে সব **specification**; কোনো serializer, adapter বা box তৈরি করা হয়নি।
>
> এই document-এর target: এমন একটি versioned on-GitHub format define করা যা
> (a) incremental sync করতে পারে, (b) partial/selective restore করতে পারে, (c) GitHub API payload limit মেনে চলে,
> (d) future schema migration বিনা data-loss-এ সম্ভব করে, এবং (e) privacy-excluded field কখনো payload-এ ঢুকতে না পারে।

---

## 1. Design constraints যেগুলো format নির্ধারণ করে

| Constraint | Source | Effect on format |
|---|---|---|
| 42টি Hive box, 37টি map-based | audit §4 | module-level registry দরকার, per-box hardcode নয় |
| মাত্র ৫টি typed adapter | audit §5.1 | envelope অবশ্যই untyped `Map` JSON হতে হবে, Hive typeId-র উপর নির্ভর নয় |
| `updatedAt` নেই বেশিরভাগ box-এ | audit D4 | প্রতিটি record-এ sync-level `contentHash` + `rev` লাগবে, entity timestamp-এর উপর ভরসা নয় |
| Hive auto-key device-local | audit §5.2, Decision 2 | `localKey` শুধু sidecar-এ; `id` কখনো export হবে না যেখানে সেটা Hive key |
| `qr_history`-তে id নেই | audit D3 | synthetic canonical id + `idSource` marker |
| GitHub single commit batched | 02 §C4 | manifest + shard-এ split; প্রতি shard একটি blob |
| Public repo | Decision 5 / prompt §6 | প্রতিটি data shard ও media blob ciphertext |
| Low-end device | prompt §6 | shard size bounded; streaming write; one giant JSON নয় |
| Selective restore | prompt §9 | per-module এবং per-shard addressing দরকার |

---

## 2. Repository layout (remote)

```text
<repo>/
  lifeos/
    manifest.json                     ← plaintext (non-sensitive metadata only)
    manifest.sig.json                 ← optional integrity (HMAC/Ed25519 later)
    data/
      money/
        shard-00.json.enc
        shard-01.json.enc
        index.json.enc                ← id → shard map + per-record rev/hash
      tasks/
        shard-00.json.enc
        index.json.enc
      notes/
        shard-00.json.enc
        ...
      habits/
      inbox/
      deen_personal/
      collections/
      settings/
    tombstones/
      tombstones-<gen>.enc            ← optional compaction of deleted records
    media/
      <sha256-prefix>/<sha256>.enc    ← content-addressed
    devices/
      <deviceId>.json                 ← plaintext minimal, non-sensitive (optional)
```

### 2.1 কেন `data/<module>/shard-NN.json.enc` (এক file `tasks.json` নয়)

| Alternative | Problem |
|---|---|
| `data/tasks.json` (single file) | প্রতি ছোট change-এ পুরো module re-upload; বড় notes DB-তে MB-scale diff; GitHub Contents API 1 MB soft limit-এ আটকে যাবে |
| per-record file (`data/tasks/<id>.json`) | হাজার হাজার file → tree API-তে বিশাল payload, rate limit burst, clone-এ ধীর |
| **per-module shard (chosen)** | change বন্টন ভালো; shard size cap করা যায়; selective restore-এ শুধু নির্দিষ্ট shard নামানো যায় |

Shard-এর সংখ্যা fixed নয়, কিন্তু **deterministic**: `shardIndex = firstNibble(sha256(canonicalId)) % activeShardCount`। Shard count বাড়ালে record অন্য shard-এ যাবে — এটা schema migration event, `manifest.shardEpoch` increment করে handle করা হবে।

> **Compromise:** sharding target 200–400 record/shard এবং প্রতি shard ≤ 512 KB plaintext। Shard count module-level `ceil(recordCount / 300)` হিসেবে compute হয়, কিন্তু প্রথম backup-এর পর **stable** রাখতে হবে (নাহলে প্রতি sync-এ সব shard move হবে)।

### 2.2 কেন `index.json.enc` আলাদা

Manifest-এ প্রতিটি record-এর rev/hash রাখলে manifest অত বড় হবে যে প্রতি change-এ সেটাই rewrite করতে হবে। তাই দুই স্তর:

- `manifest.json` → module-level counts, shard list, shard hashes, generation, schema versions।
- `data/<module>/index.json.enc` → per-record `{id, rev, hash, shard}`।

`manifest.json` শুধু shard hash বদলালে update হয়, অর্থাৎ প্রতি commit-এ ঠিক একটি ছোট manifest change।

---

## 3. Manifest schema

### 3.1 `manifest.json` (plaintext, non-sensitive)

Public repo-তে থাকবে — তাই এখানে **কোনো user content নেই**, শুধু structural metadata। ফাইল/record নাম, module নাম, ID hash prefix ইত্যাদি sensitive নয় ধরা হচ্ছে (single-user app, module names generic)। তবু `deviceId` raw না রেখে `deviceTag` (hash prefix) রাখা হবে।

```json
{
  "format": "lifeos.backup",
  "formatVersion": 1,
  "minReaderVersion": 1,
  "appVersion": "1.0.0+1",
  "schemaEpoch": 1,
  "shardEpoch": 1,
  "backupId": "bkp_7c1f4e2a-9d3b-4a55-a1e0-5f0e2c8b7d10",
  "deviceTag": "d3f1a9c2",
  "branch": "main",
  "baseDir": "lifeos",
  "createdAt": "2026-11-12T09:14:03Z",
  "updatedAt": "2026-11-12T09:41:55Z",
  "generation": 42,
  "parentGeneration": 41,
  "commit": {
    "sha": "9f2c...e1",
    "parentSha": "7a10...c3"
  },
  "encryption": {
    "alg": "AES-256-GCM",
    "kdf": "argon2id",
    "kdfProfileId": "argon2id-64m-t3-p4",
    "kdfParams": { "m": 65536, "t": 3, "p": 4, "saltB64": "…" },
    "keyId": "k1",
    "keyWrap": "android-keystore-aes-gcm",
    "recoveryKeyWrapped": false,
    "envelopeVersion": 1
  },
  "modules": {
    "tasks": {
      "schemaVersion": 2,
      "recordCount": 431,
      "tombstoneCount": 12,
      "shardCount": 2,
      "shards": [
        { "id": "shard-00", "path": "data/tasks/shard-00.json.enc", "bytes": 183442, "sha256": "…", "recordCount": 214 },
        { "id": "shard-01", "path": "data/tasks/shard-01.json.enc", "bytes": 176198, "sha256": "…", "recordCount": 217 }
      ],
      "index": { "path": "data/tasks/index.json.enc", "sha256": "…", "bytes": 20481 },
      "lastChangedGeneration": 42,
      "privacyPolicyId": "tasks.v1"
    }
  },
  "media": {
    "count": 87,
    "totalBytes": 21423330,
    "indexPath": "media/index.json.enc",
    "maxBlobBytes": 52428800,
    "oversizePolicy": "defer-external"
  },
  "checkpoints": {
    "lastFullScanAt": "2026-11-10T04:00:00Z",
    "lastUploadGeneration": 42,
    "lastDownloadGeneration": 41,
    "tombstoneGeneration": 40
  },
  "gc": {
    "gcEpoch": 3,
    "minRetainedGeneration": 40,
    "lastGcAt": "2026-10-01T03:00:00Z",
    "archive": {
      "path": "data/_gc/tombstones-gen040.json.enc",
      "sha256": "…",
      "bytes": 18211,
      "generation": 40,
      "pinned": true
    },
    "blockedReason": null
  },
  "idRegistry": {
    "generation": 40,
    "path": "data/_ids/owners.json.enc",
    "sha256": "…"
  },
  "integrity": {
    "manifestSha256": "computed-over-canonical-json-without-this-field",
    "signature": null
  }
}
```

### 3.2 Manifest field contract

| Field | Type | Required | Rule |
|---|---|---|---|
| `format` | string | ✅ | fixed `"lifeos.backup"`; অন্য value = reject |
| `formatVersion` | int | ✅ | এই design-এ `1`; reader backward-compatible হতে হবে |
| `minReaderVersion` | int | ✅ | reader-এর `formatVersion` এর চেয়ে বড় হলে abort (`schema_incompatible`) |
| `appVersion` | string | ✅ | informational + telemetry |
| `schemaEpoch` | int | ✅ | entity schema migration যেকোনো module-এ হলে +1 |
| `shardEpoch` | int | ✅ | shard layout বদলালে +1; mismatch হলে index rebuild |
| `backupId` | string | ✅ | repo-র logical backup chain id; device re-register-এ বদলায় না |
| `deviceTag` | string | ✅ | `sha256(deviceId)[0..8]` — raw deviceId কখনো manifest-এ নয় |
| `generation` | int | ✅ | প্রতি successful commit-এ monotonic +1; optimistic concurrency-র ভিত্তি |
| `parentGeneration` | int | ✅ | এই commit যে generation-এর উপর তৈরি; mismatch ⇒ remote changed |
| `encryption` | object | ✅ | keyId/alg ছাড়া reader কিছু decrypt করতে পারবে না |
| `modules` | map | ✅ | শুধু enabled+non-empty modules; absent module = "not in backup" |
| `media` | object | ✅ | count 0 হলেও object থাকবে |
| `checkpoints` | object | ✅ | device-agnostic; engine-এর resume hint |
| `gc.gcEpoch` | int | ✅ | প্রতিটি successful tombstone GC-তে +1; stale device re-entry gate |
| `gc.minRetainedGeneration` | int | ✅ | GC-এর পরে যে generation-এর নিচের device bulk upload করতে পারবে না |
| `gc.archive` | object | ✅ (GC হয়ে থাকলে) | encrypted pre-GC tombstone archive; `pinned: true` থাকলে কখনো delete হয় না |
| `gc.blockedReason` | string\|absent | ⚠️ | GC blocked হলে কারণ (`stale_device`, `active_ack_missing`, `archive_failed`, …) |
| `idRegistry` | object | ✅ | canonical-id owner registry (`idOwner`, `firstSeenGeneration`); encrypted |
| `encryption.kdfProfileId` | string | ✅ | supported profile id; `kdfParams`-এর সাথে মিলতে হবে (Correction 6) |
| `integrity.manifestSha256` | string | ✅ | field বাদ দিয়ে canonical JSON-এর sha256 |

**Null policy:** manifest-এ কোনো field `null` রাখা যাবে না যদি সেটার "absent" অর্থ থাকে। Optional field বাদ দেওয়া হবে, `null` লেখা হবে না। ব্যতিক্রম শুধু array element-এর ভিতরে যেখানে null semantically meaningful (যেমন `deadline: null`)।

### 3.3 Manifest size budget

| Component | Target | Hard cap |
|---|---|---|
| `modules` entries | ≤ 12 | 32 |
| shard entries per module | ≤ 64 | 128 |
| manifest total | ≤ 24 KB | 48 KB |
| `index.json.enc` per module | ≤ 128 KB | 256 KB |

Cap ছাড়ালে shard count বাড়াতে হবে (এবং `shardEpoch` bump)।

---

## 4. Record envelope

### 4.1 Envelope (on-GitHub, decrypted view)

```json
{
  "e": 1,
  "box": "tasks",
  "id": "5f0e2c8b-7d10-4a55-a1e0-9d3b7c1f4e2a",
  "idSource": "embedded",
  "rev": 7,
  "deviceTag": "d3f1a9c2",
  "versionVector": { "d3f1a9c2": 7, "9a8b7c6d": 3 },
  "baseHash": "sha256:71c0…",
  "parentHash": "sha256:71c0…",
  "baseFieldHashes": {
    "isCompleted": "sha256:…",
    "tags": "sha256:…"
  },
  "updatedAt": "2026-11-12T09:31:10Z",
  "deleted": false,
  "deletedAt": null,
  "schemaVersion": 2,
  "hash": "sha256:9a1f…",
  "links": {
    "parentId": null,
    "noteId": null
  },
  "data": {
    "id": "5f0e2c8b-7d10-4a55-a1e0-9d3b7c1f4e2a",
    "title": "…",
    "priority": 1,
    "createdAt": "2026-11-01T06:12:00Z",
    "deadline": null,
    "isCompleted": false,
    "estimatedMinutes": 30,
    "actualMinutes": 0,
    "category": "work",
    "order": 3,
    "items": [],
    "expectedCost": null,
    "completedAt": null,
    "archived": false,
    "recurrence": null,
    "history": []
  },
  "media": []
}
```

### 4.2 Envelope field rules

| Field | Rule |
|---|---|
| `e` | envelope version; `1`। Reader অজানা হলে `schema_incompatible` |
| `box` | actual Hive box name (`tasks`, `collection_items`, …) |
| `id` | canonical id (Decision 2)। `string`, non-empty, ≤ 128 char |
| `idSource` | `embedded` \| `legacy-millis` \| `synthetic` \| `reconciled` |
| `rev` | int ≥ 1; প্রতি local mutation-এ +1; **device-local counter**, cross-device ordering নয় |
| `deviceTag` | যে device সর্বশেষ লিখেছে |
| `versionVector` | `{deviceTag → seq}` per-record causal counter (Correction 3)। Dominance ⇒ sequential; divergence ⇒ concurrent |
| `baseHash` | যে remote revision-এর উপর এই edit তৈরি (common ancestor); sidecar loss-এ absent হতে পারে |
| `parentHash` | linear history-র পূর্ববর্তী content hash (sequence প্রমাণে সহায়ক) |
| `baseFieldHashes` | mergeable field-গুলোর শেষ synced hash — 3-way merge base (শুধু allowlisted field, ছোট map) |
| `updatedAt` | UTC ISO-8601 (`2026-11-12T09:31:10Z`), seconds precision; **advisory**, conflict resolution-এর একমাত্র ভিত্তি নয় |
| `deleted` | tombstone flag; true হলে `data` বাদ |
| `schemaVersion` | per-module entity schema |
| `hash` | `sha256:` + hex of canonical JSON of `{data, media, deleted, rev?}` — **`rev` বাদ** যাতে hash content-ভিত্তিক থাকে |
| `links` | cross-record reference (future refactor); প্রথম version-এ শুধু `parentId` |
| `data` | privacy-filtered entity map; absent keys = unset |
| `media` | `[{kind, sha256, bytes, mime, name?, durationMs?, width?, height?}]` |

### 4.3 Shard file (decrypted view)

```json
{
  "kind": "lifeos.shard",
  "v": 1,
  "module": "tasks",
  "shard": "shard-00",
  "shardEpoch": 1,
  "generation": 42,
  "records": [ { /* envelope */ }, { /* envelope */ } ]
}
```

Shard-এ শুধু **current state** থাকে, history নয়। History দরকার হলে সেটা Git commit history-তেই আছে (encrypted) — অতিরিক্ত duplication এড়ানো হলো।

### 4.4 Module index (decrypted view)

```json
{
  "kind": "lifeos.index",
  "v": 1,
  "module": "tasks",
  "generation": 42,
  "records": {
    "5f0e2c8b-7d10-4a55-a1e0-9d3b7c1f4e2a": { "rev": 7, "hash": "sha256:9a1f…", "shard": "shard-00", "deleted": false },
    "a1b2c3d4-0000-4000-8000-000000000001": { "rev": 1, "hash": "sha256:…", "shard": "shard-00", "deleted": false }
  },
  "tombstones": {
    "0b1c2d3e-0000-4000-8000-00000000000f": {
      "rev": 4,
      "deletedAt": "2026-09-01T00:00:00Z",
      "shard": "shard-01",
      "generation": 38,
      "gcEpoch": 3
    }
  },
  "idOwners": {
    "1730000000000": { "owner": "d3f1a9c2", "firstSeenGeneration": 12 }
  }
}
```

Index ছাড়া engine-কে সব shard download করতে হবে → তাই index সর্বদা shard-এর আগে fetch হয় এবং index hash manifest-এ pinned থাকে।

---

## 5. Module map (actual boxes → modules)

Audit-কৃত ৪২ box থেকে sync scope নির্ধারণ:

| Module id | Boxes included | Key strategy | Notes |
|---|---|---|---|
| `money` | `expenses`, `money_settings`, `debts`, `prices`, `market_items`, `shopping_list`, `inventory` | `id` embedded; `money_settings` single aggregate (`budgets`,`anomaly_note` → synthetic id `money_settings:root`); `market_items` custom list → synthetic `market_items:custom` | aggregate merge policy: map-union |
| `tasks` | `tasks`, `task_profiles`, `task_covers`, `task_templates`, `task_filters`, `task_versions`, `task_trash` | `Task.id`; extension boxes keyed by `Task.id` → same canonical id + `box` discriminator; templates/filters নিজের `id` | `task_versions` double-encoded JSON → decode then envelope (D8) |
| `notes` | `notes`, `note_meta`, `notes_media`, `notes_versions`, `ai_trees` | `Note.id`; `note_meta._vault` **excluded**; `ai_trees` keys `n_/t_<noteId>` → canonical `<noteId>` + box | versions max 30 → payload cap (see §7) |
| `habits` | `habits` | `id` | `completedDates` array → merge policy union |
| `inbox` | `inbox` **where `processed == true` only** | `id` | Decision 3; unprocessed `InboxItem` **কখনো** enter করবে না |
| `deen_personal` | `deen_settings` (location excluded), `salah_log`, `amal_log`, `amal_routines`, `tasbih_session`, `deen_meta`, `memorization`, `deen_arabic`, `deen_review` | composite key → synthetic canonical `box:key` | `content_meta`/`content_data` **excluded** (public-derived) |
| `collections` | `collection_categories`, `collection_items`, `collection_templates`, `collection_meta` | embedded `id`; `collection_meta` synthetic | richest model; sessions/quotes/verification preserved |
| `settings` | `settings` (allowlist), `learned_fixes`, `ai_trees` (`blueprint` only if not notes-bound?) | synthetic aggregate id `settings:root`; `learned_fixes` two maps | `last_clipboard_text` **excluded**; `theme_index` etc. included |
| ❌ `device` | `qr_history`? | — | **open question Q3**: QR history user-saved কিনা নির্ধারণ সাপেক্ষে হয় `inbox`-এ merge হবে, নয়তো `local_only` |
| ❌ `local_only` | `clipboard`, `nova_history`, `content_data`, `content_meta`, `learned_fixes`(?) | — | `clipboard` always local; `nova_history` optional future |

### 5.1 Boxes explicitly OUT of scope (hard exclusion)

```text
clipboard                 (Decision 3 — raw clipboard buffer)
content_data              (public Quran/Hadith bundle cache; re-downloadable)
content_meta              (derived download state)
learned_fixes             (device-specific AI correction memory — optional, default off)
nova_history              (calculator local history — optional, default off)
```

> `learned_fixes` এবং `nova_history` reversible: `settings.syncOptionalModules` flag দিয়ে future-এ enable করা যাবে। তবে প্রথম release-এ default `false` রাখা হবে যাতে accidental upload না হয়।

### 5.2 Field-level exclusions (always)

| Box | Field | Reason |
|---|---|---|
| `deen_settings` | `lat`, `lng` | Decision 3 — precise location |
| `deen_settings` | `location_name` | location inference সম্ভব → default exclude (opt-in) |
| `note_meta` | `_vault.pin` | unsalted sha256 short PIN (D10) |
| `settings` | `last_clipboard_text` | clipboard leak |
| `collection_items.metadata` | `*_url` with token query? | generic URL sanitizer |
| any box | key starting `__` | internal sentinel (`__seeded__`, `_vault`) |
| any box | value field named `pin`, `password`, `secret`, `token`, `apiKey`, `key` | defense-in-depth deny pattern |

**Deny pattern বাস্তবায়ন:** allowlist serializer + final `_assertNoForbiddenKeys(map)` pass; violation হলে upload abort (`privacy_violation`), কখনো "filter করে এগিয়ে যাওয়া" নয় — কারণ silent filter ভুল ডিজাইন করা allowlist-কে লুকিয়ে রাখে।

---

## 6. Date, null, number, string encoding rules

| Type | Canonical form | Rule |
|---|---|---|
| DateTime | string `YYYY-MM-DDTHH:MM:SSZ` UTC | local date-only value (`salah_log` key `yyyy-MM-dd`) key হিসেবে থাকবে, value-এর ভিতরে UTC timestamp; timezone offset কখনো রাখা হবে না |
| Date-only | string `YYYY-MM-DD` (no zone) | শুধু key/`completedDates`-এর মতো calendar semantics-এ; device timezone-এ interpret |
| null | key বাদ দেওয়া | optional field-এ `null` serialize করবেন না; array element-এ `null` অনুমোদিত |
| missing vs null | অভিন্ন ধরা হবে | `fromMap`-এ `??` fallback আছে, তাই loss নেই |
| double | JSON number | `1.0` → `1.0` (Dart double preservation); NaN/Infinity **reject** (upload abort) |
| int | JSON number | `> 2^53` হলে string-এ cast (Dart int 64-bit; JSON safe range) — বর্তমানে এমন id নেই, তবে guard থাকবে |
| bool | JSON bool | `0/1` cast করা হবে না |
| enum | lowercase string | `status: "watching"` |
| Map key | string | non-string Hive map key (`int`) হলে canonical string (`"1"`) + `keyType` map-এ; future-proof |
| Empty collection | `[]` / `{}` | always present in `data` (schema stability) |
| Long string | UTF-8, NFC normalized | emoji/Bengali text integrity; NFC normalization hash-এর আগে |

> **Hash stability:** hash সবসময় canonical JSON (sorted keys, no whitespace, UTF-8) এর উপর। `DateTime` hash করার আগে UTC-তে normalize। Map key ordering deterministic না হলে দুই device একই record-এ ভিন্ন hash পাবে → infinite sync loop। তাই serializer-এ **sorted-key JSON** বাধ্যতামূলক।

---

## 7. Size & sharding policy (performance)

| Item | Policy |
|---|---|
| Record size soft cap | 256 KB; এর বেশি হলে `largeRecord` flag + separate shard |
| Record hard cap | 1 MB; ছাড়ালে upload abort + UI warning (কোনো record silently drop নয়) |
| Shard plaintext target | 256–512 KB |
| Shard hard cap | 4 MB (GitHub blob API comfortably handles; কিন্তু tree payload বাড়ে) |
| `notes_versions` | max 30 snapshot × record → shard-এ `versions` আলাদা array হিসেবে রাখা হবে; per-record 1 MB cap apply |
| `task_versions` | একই; max retained versions enforce |
| Serialization | streaming: `IOSink`-এ record-by-record write; পুরো module memory-তে নয় |
| Shard count growth | 300 record/shard target; 64 shard/module-এ থামাতে হবে → তারপর module split বা compression |
| `media/index.json.enc` | প্রতি entry ~120 byte; 10k media ≈ 1.2 MB → 4k-এর বেশি হলে media index shard করা হবে (`media/index-00.json.enc`) |

---

## 8. Media reference schema (portable)

DB-তে যেহেতু absolute path আছে (audit §8, D7), remote-এ path যাবে না। বরং:

```json
{
  "kind": "image",
  "sha256": "3f9c…",
  "bytes": 182331,
  "mime": "image/jpeg",
  "name": "IMG_20261101_120000.jpg",
  "width": 1080,
  "height": 1440,
  "durationMs": null,
  "sourceRef": "notes_media[noteId][0]"
}
```

Restore-এ:
1. `sha256` → `<docs>/lifeos_media/<sha256>.<ext>` path compute।
2. Remote media blob download (missing হলে) → hash verify।
3. নতুন local path লিখা হবে DB-তে (existing absolute path **কখনো** সরাসরি copy হবে না)।
4. একই hash আগে থাকলে reuse (dedup)।

**কেন `sha256` কে filename:** content-addressed → duplicate detection, integrity, এবং device-independent path।

---

## 9. Tombstone schema ও GC eligibility

```json
{
  "e": 1,
  "box": "notes",
  "id": "0b1c2d3e-0000-4000-8000-00000000000f",
  "idSource": "embedded",
  "rev": 9,
  "deviceTag": "d3f1a9c2",
  "versionVector": { "d3f1a9c2": 9, "9a8b7c6d": 2 },
  "deleted": true,
  "deletedAt": "2026-11-12T08:00:00Z",
  "generation": 41,
  "gcEpoch": 3,
  "deleteReason": "user",
  "schemaVersion": 1,
  "hash": "sha256:…",
  "data": null,
  "media": []
}
```

Rules:
- Tombstone কখনো `data` বহন করে না (privacy + size)।
- `rev` অবশ্যই deleted হওয়া record-এর সর্বশেষ rev-এর চেয়ে বড়; `versionVector` delete event-ও cover করে।
- Tombstone index-এ `tombstones` map-এ থাকে; shard-এও envelope হিসেবে থাকতে পারে (index rebuild-এর জন্য)।
- Tombstone-এ `generation` ও `gcEpoch` বাধ্যতামূলক — GC gate ও stale-device detection এগুলো ছাড়া অসম্ভব।

### 9.1 GC eligibility (Correction 1 — সব শর্ত একসাথে)

Retention কখনো **একা** GC authorize করে না। নিচের প্রতিটি শর্ত একই evaluation-এ সত্য হতে হবে:

| # | Condition | Failure behavior |
|---|---|---|
| 1 | `now - deletedAt >= retentionDays` (default 180) | GC skip |
| 2 | `sync_devices`-এ কোনো device `state == stale` নেই | `gcBlocked=stale_device` |
| 3 | প্রতিটি `state == active` device-এর `tombstoneAckGeneration >= tombstone.generation` | `gcBlocked=active_ack_missing` |
| 4 | `revoked` device re-enrollment gate ছাড়া upload করতে পারবে না (state machine enforced) | `gcBlocked=revoked_reentry_unproven` |
| 5 | Pre-GC encrypted tombstone archive snapshot তৈরি, hash verify, manifest-এ pinned (`pinned:true`) | `gcBlocked=archive_failed` |
| 6 | `gcEpoch` increment + `minRetainedGeneration` update একই batched commit-এ | abort, retry |

Additional rules:

- **Stale definition:** `lastSeenAt` > 30 দিন অথবা `lastManifestGeneration` > 200 generation পিছিয়ে — যেকোনোটা হলে stale।
- **Stale device ফিরলে:** full reconciliation (index + tombstone archive + per-record classification) সম্পূর্ণ না হলে upload নিষিদ্ধ (Doc 04 Flow 16)। সে `state=re-enrolled`, নতুন `enrollEpoch` পায়।
- **Archive retention:** pinned archive কখনো GC হয় না; এটাই পরবর্তী stale re-entry-তে delete প্রমাণের source। Archive-এ `{id, box, deletedAt, generation, vv}` থাকে, payload থাকে না।
- **GC failure:** কোনো partial GC নেই — হয় পুরো set, নয়তো কিছুই নয় (single commit)।
- **GC-এর পর index entry:** `tombstones` map থেকে সরানো হয়, কিন্তু `idOwners` entry-তে `deletedAtGeneration` রাখা হয় যাতে পুরনো id পুনরায় ব্যবহার না হয়।
- **Idempotency:** একই `gcEpoch`-এ দ্বিতীয় GC run কোনো পরিবর্তন করে না।

### 9.2 Residual resurrection risks (honest)

| Scenario | Result | Mitigation |
|---|---|---|
| Stale device archive পাওয়ার আগেই ফিরে এল | upload blocked; reconciliation বাধ্যতামূলক | `minRetainedGeneration` gate |
| Archive corrupt/অনুপস্থিত | delete প্রমাণ করা যায় না | conflict copy + user notice; silent resurrection নয় |
| Revoked device bypass (modified client) | রোধ করা অসম্ভব | server-side branch protection/review; E2E integrity; documented trust boundary |
| Git history-তে পুরনো live shard | tombstone-এর পরে history read করলে পুরনো record দেখা যায় | documented limitation (Doc 06 §11.3); history rewrite নয় |

> **কেন retention একা যথেষ্ট নয়:** 180 দিন offline একটি device ফিরে এলে তার `lastSyncedHash`-ভিত্তিক upload deleted record পুনরায় তৈরি করতে পারে। তাই stale device-এর অস্তিত্ব থাকলে retention কখনো GC authorize করে না।

---

## 10. Privacy enforcement পাইপলাইন

```mermaid
flowchart LR
  A["Hive box (raw value)"] --> B["ModuleSerializer.toEnvelope()"]
  B --> C["FieldAllowlist (per module)"]
  C --> D["ForbiddenKeyGuard\n(pin/password/secret/token/lat/lng)"]
  D --> E["SizeGuard\n(record 1MB)"]
  E --> F["CanonicalJSON + SHA-256"]
  F --> G["Encrypt (AES-GCM)"]
  G --> H["Blob upload"]
  C -.violation.-> X["abort upload\nprivacy_violation"]
  D -.violation.-> X
  E -.violation.-> X
```

তিনটি স্তর কেন:
1. **Allowlist** — নতুন field যোগ হলে default-এ বাদ যাবে (fail-closed)।
2. **Deny-pattern** — allowlist-এ ভুলে ঢুকে গেলেও শেষ রক্ষা।
3. **Unit test** — প্রতিটি module-এর golden payload; snapshot test-এ forbidden key থাকলে fail।

`privacyPolicyId` manifest-এ pinned (যেমন `notes.v1`) → দুই device ভিন্ন policy নিয়ে একই shard লিখলে engine সেটা detect করবে।

---

## 11. Sample: Notes record (media + tags + vault excluded)

Input Hive:
```text
notes[12]       = Note(id:"1730000000000", title:"…", content:"…", tags:["idea"], ...)
notes_media["1730000000000"] = [{"type":"image","path":"/data/user/0/com.lifeos.lifeos/cache/xyz.jpg"}]
note_meta["1730000000000"]   = {"tags":["idea","later"],"links":[],"private":false}
note_meta["_vault"]          = {"pin":"<sha256 hex>"}          ← EXCLUDED
notes_versions["1730000000000"] = [ ...30 snapshots... ]
```

Serialized envelope (`notes` module, `box: notes`):
```json
{
  "e": 1,
  "box": "notes",
  "id": "1730000000000",
  "idSource": "legacy-millis",
  "rev": 3,
  "deviceTag": "d3f1a9c2",
  "updatedAt": "2026-11-01T10:22:00Z",
  "deleted": false,
  "schemaVersion": 1,
  "hash": "sha256:6b2e…",
  "links": {},
  "data": {
    "id": "1730000000000",
    "title": "…",
    "content": "…",
    "createdAt": "2026-10-31T18:00:00Z",
    "updatedAt": "2026-11-01T10:22:00Z",
    "isPinned": false,
    "isArchived": false,
    "tags": ["idea", "later"],
    "private": false
  },
  "media": [
    { "kind": "image", "sha256": "3f9c…", "bytes": 182331, "mime": "image/jpeg", "name": "xyz.jpg", "sourceRef": "notes_media[0]" }
  ]
}
```

`notes_versions` আলাদা envelope (একই canonical id, ভিন্ন `box: notes_versions`):
```json
{
  "e": 1,
  "box": "notes_versions",
  "id": "1730000000000",
  "idSource": "inherited",
  "rev": 3,
  "deleted": false,
  "data": { "versions": [ { "at": "2026-10-20T…Z", "title": "…", "content": "…" } ] }
}
```

> একই canonical id একাধিক box-এ থাকলে envelope-এর `box` discriminator দিয়েই আলাদা করা হয়; `sync_metadata`-এ key হবে `rec|<box>|<id>`। এতে `notes` এবং `notes_versions` একই id পেলেও সংঘর্ষ হয় না।

---

## 12. Sample: aggregate record (salah_log)

`salah_log`-এর key `2026-11-12`, value map। Canonical id synthetic:
```
id = "salah_log:2026-11-12"      idSource = "synthetic"
```
```json
{
  "e": 1,
  "box": "salah_log",
  "id": "salah_log:2026-11-12",
  "idSource": "synthetic",
  "rev": 1,
  "data": {
    "date": "2026-11-12",
    "fajr":  { "mode": "jamaat", "ts": "2026-11-12T05:12:00Z" },
    "dhuhr": { "mode": "alone",  "ts": "2026-11-12T12:20:00Z" },
    "asr":   { "mode": "missed", "ts": null },
    "maghrib": { "mode": "alone", "ts": "2026-11-12T17:41:00Z" },
    "isha":  { "mode": "jamaat", "ts": "2026-11-12T19:05:00Z" }
  }
}
```

`amal_routines` key `v1` → `id = "amal_routines:v1"`; `deen_review` key `items` → `id = "deen_review:items"`। Aggregate record-এ field-level merge সম্ভব নয়, তাই map-union policy (Document 05)।

---

## 13. Schema versioning & migration

| Level | Field | Migration trigger |
|---|---|---|
| Envelope format | `e` | envelope shape বদলালে |
| Backup format | `formatVersion` | manifest/repo layout বদলালে |
| Module entity | `modules.<id>.schemaVersion` | entity field অর্থ/type বদলালে |
| Shard layout | `shardEpoch` | shard count/algorithm বদলালে |
| Privacy policy | `privacyPolicyId` | allowlist বদলালে |

Rules:
- Reader সবসময় **পুরনো `formatVersion` পড়তে পারবে**; নতুন format লিখতে `minReaderVersion` বাড়াবে।
- Entity migration **read-time lazy**: shard পড়ার সময় `schemaVersion < current` হলে in-memory migrate → apply করার সময় নতুন version-এ লিখা।
- Migration কখনোই backward নয় (downgrade app version backup লিখবে না; `minReaderVersion` guard)।
- `schemaEpoch` mismatch-এ full re-serialize হয় না; শুধু affected module।
- অজানা field: preserve (envelope `data`-তে রেখে দেওয়া), কারণ ভবিষ্যতে হয়তো ব্যবহার হবে — data loss রোধ।

---

## 14. Example: চূড়ান্ত shard-write flow (format দৃষ্টিকোণে)

```mermaid
sequenceDiagram
  participant D as Device
  participant R as Remote (GitHub)
  D->>D: dirty records collect (bounded batch, ≤ 500)
  D->>D: per module → assign shard by hash(id)
  D->>R: GET data/<module>/index.json.enc (decrypt)
  D->>D: merge remote index + local changes → new index
  D->>D: serialize each affected shard fully (stream from Hive by key range)
  D->>D: encrypt shard + index
  D->>R: POST blobs (shard-NN, index) → blob shas
  D->>R: POST tree (base_tree + paths) → tree sha
  D->>R: POST commit (parentSha, tree) → commit sha
  D->>R: PATCH refs/heads/main (sha=commit, force=false)
  D->>R: GET manifest (verify generation/commit)
  D->>D: mark records synced iff remote hash == local hash
```

*(Actual HTTP semantics Document 06-এ; এখানে শুধু format-এর ক্রম।)*

---

## 15. Open items (format-specific)

| # | Item | why open | Default |
|---|---|---|---|
| Q-F1 | `qr_history` sync হবে কি? | user-saved বনাম ephemeral scrape — code থেকে নির্ধারণযোগ্য নয় | `local_only` |
| Q-F2 | `ai_trees` sync হবে? | note blueprint (valuable) বনাম AI ephemeral cache | `notes` module-এ include, কিন্তু `ticks_*` বাদ |
| Q-F3 | `learned_fixes` sync? | device-specific benefit | default off, settings-এ opt-in |
| Q-F4 | `nova_history` sync? | low value | default off |
| Q-F5 | `task_versions` retention | 30 snapshot cap কিনা | existing cap respect |
| Q-F6 | media per-module index split threshold | 4k entries ধরা হয়েছে | tune after Phase 12 |

---

## 16. Acceptance criteria (এই document-এর)

- [x] Versioned manifest schema সংজ্ঞায়িত
- [x] Module-level data organization shard ভিত্তিক (scalability + partial restore)
- [x] Canonical ID stable; Hive auto-key কখনো export হয় না
- [x] UTC date, null/missing, number, string encoding rule
- [x] Tombstone schema + retention
- [x] GC eligibility: retention + no stale device + active acks + revoked re-entry gate + pre-GC archive (Correction 1)
- [x] Causal envelope fields (`versionVector`, `baseHash`, `parentHash`, `baseFieldHashes`) (Correction 2/3)
- [x] KDF profile pinning (`kdfProfileId` + `kdfParams`) (Correction 6)
- [x] Portable media reference (sha256 content-addressed)
- [x] Privacy-excluded field-এর তিন-স্তর প্রতিরক্ষা
- [x] Sample manifest + record + aggregate + tombstone
- [ ] বাস্তবায়ন — Phase 3+ (এই phase-এ নয়)
