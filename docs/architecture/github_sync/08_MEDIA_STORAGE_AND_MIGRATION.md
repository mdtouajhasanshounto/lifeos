# 08 — Media Storage & Migration

> DESIGN ONLY. এই document-এ কোনো ফাইল copy/move/delete হয়নি, কোনো directory তৈরি হয়নি, কোনো Hive reference বদলানো হয়নি। Decision 4 (verified migration) এখানে সম্পূর্ণ specification আকারে আছে।

---

## 1. Current state — audit findings (recap + implications)

| Source | Path today | Reference in DB | Durable? | Sync readiness |
|---|---|---|---|---|
| Notes voice | `<app-files>/lifeos_media/rec_<millis>.m4a` (`NoteMedia.kt`) | `notes_media[noteId][i].path` | ✅ | path আকারে নয়, hash দরকার |
| Notes image/video (gallery picker) | **picker-এর raw path** (cache/external) (`notes_screen.dart:2482/2492`) | `notes_media[noteId][i].path` | ❌ **cache eviction-এ হারায়** | ❌ migration বাধ্যতামূলক |
| Notes screenshot/share | `<cache>/…` (`MainActivity.copyStreamToCache`) | `inbox.path` | ❌ | inbox explicit save হলে copy দরকার |
| Collection covers | `<docs>/collection_studio/covers/<uuid>.<ext>` | `coverImagePath`, `CardDesign.backgroundImagePath`, `CardLayer.imagePath` | ✅ | hash/index দরকার |
| Collection exports | `<docs>/collection_studio/exports/` | — | derived | exclude |
| Task covers | `<docs>/task_manager/covers/<uuid>.<ext>` | `TaskCoverConfig.imagePath` | ✅ | hash/index |
| Task attachments | `<docs>/task_manager/attachments/` | `TaskProfile.attachments[].path` | ✅ | hash/index |
| FileProvider | `com.lifeos.lifeos.fileprovider` → `files/lifeos_media/`, `cache/.` | — | — | নতুন dir যোগ করতে হবে (Phase 11) |

### 1.1 মূল সমস্যা (কেন naive upload কাজ করবে না)

1. **Absolute path** `/data/user/0/com.lifeos.lifeos/...` — device-এ unique, অন্য device-এ অস্তিত্বহীন। Path upload করলে restore-এ ভাঙবে (D7)।
2. **Cache path** — OS যেকোনো সময় মুছে দিতে পারে (D6)। Upload-এর আগেই ফাইল হারাতে পারে।
3. **কোনো hash/index নেই** — একই ফাইল duplicate, বা hash mismatch ধরা পড়ে না।
4. **Delete semantics নেই** — record delete হলেও ফাইল থাকে; refcount নেই।
5. **File rename/rotate** — content একই, path ভিন্ন → duplicate upload।

### 1.2 Android app-managed storage behaviour (গুরুত্বপূর্ণ)

| Directory API | Path | Uninstall-এ | Auto Backup-এ | আমাদের ব্যবহার |
|---|---|---|---|---|
| `getApplicationDocumentsDirectory()` | `/data/user/0/<pkg>/app_flutter` | **মুছে যায়** | হ্যাঁ (allowBackup=true, quota-র মধ্যে) | Hive, durable media |
| `getApplicationSupportDirectory()` | `/data/user/0/<pkg>/files` | মুছে যায় | হ্যাঁ | `files/lifeos_media` (voice) |
| `getTemporaryDirectory()` / cache | `/data/user/0/<pkg>/cache` | মুছে যায় | ❌ না | picker/share temp |
| External app-specific | `/storage/emulated/0/Android/data/<pkg>/files` | মুছে যায় | ❌ | ব্যবহার হবে না (scoped storage জটিলতা, Android 11+) |
| Shared storage (MediaStore) | `/storage/emulated/0/…` | **থাকে** | user backup | ব্যবহার হবে না (privacy, permission) |

**Consequences:**
- App-managed durable storage **uninstall-এ হারায়** — তাই media-র একমাত্র দীর্ঘমেয়াদি নিরাপত্তা হলো remote backup।
- `allowBackup` default `true` মানে Android Auto Backup কিছু ফাইল নিতে **পারে**, কিন্তু **guarantee নয়** (quota 25 MB, rules অনুপস্থিত, Android 12+ data extraction rules)। এটাকে backup strategy ধরা যাবে না।
- Scoped storage-এর কারণে external app-specific dir ব্যবহার না করাই ভালো — permission/মigration জটিলতা বাড়ে, লাভ নেই।

---

## 2. Target durable layout

```text
<app-documents>/lifeos_media/            ← NEW durable root (Phase 11)
  <sha256>.<ext>                          ← content-addressed primary
  incoming/                               ← migration staging (.tmp)
    <uuid>.part
  thumbs/
    <sha256>.jpg                          ← optional derived thumbnail (regenerable)
```

Rules:
- **এক ফাইল = এক sha256**। একই content দুইবার এলে একই path (dedupe)।
- Extension original থেকে রাখা হয়, কিন্তু uniqueness sha-তে — extension collision নয়।
- `incoming/*.part` কখনো DB-তে reference হয় না; startup-এ stale `.part` (age > 24 h) cleanup।
- Existing `collection_studio/`, `task_manager/`, `files/lifeos_media` **অপরিবর্তিত** থাকে (Decision 4 + no destructive move)। নতুন Notes media নতুন root-এ যাবে; পুরনো voice file-ও ধীরে ধীরে migrate হবে (নিচে §5)।

### 2.1 কেন `<docs>/lifeos_media` এবং `<files>/lifeos_media` নয়

| Option | Pro | Con |
|---|---|---|
| `<docs>` (app_flutter) | Hive-এর সাথে একই root, path_provider-এ সহজ | Android Auto Backup-এ বড় ফাইল quota চাপ |
| `<files>` (app_support) | Voice ইতিমধ্যে এখানে | Documents-এর সাথে বিভক্ত |
| **`<docs>/lifeos_media` (chosen)** | পরিচ্ছন্ন, এক root, future export সহজ | Backup quota — `allowBackup=false`/rules দিয়ে নিয়ন্ত্রণ (future config, এই phase-এ নয়) |

> পুরনো voice `<files>/lifeos_media` **থাকবে**; migration optional এবং non-destructive (copy → verify → ref update → old delete only after verify)। Duplicate root চলতে পারে; `MediaIndex` canonical path root-agnostic।

---

## 3. Media index (local + remote)

### 3.1 Local index (`sync_metadata`, namespace `media|`)

```text
media|<sha256> → {
  sha256, bytes, mime, ext,
  durablePath,               // absolute local path (device-specific, NEVER uploaded)
  refCount,                  // কত record/field এই hash ব্যবহার করে
  refs: ["notes_media|notes|<noteId>|0", "collection_items|<id>|cover"],
  createdAt, lastSeenAt,
  uploadState: pending|uploading|uploaded|failed,
  remotePath: "lifeos/media/ab/cd/<sha>.enc",
  width?, height?, durationMs?,
  sourceKind: image|video|audio|file
}
```

- `refCount` GC-র জন্য: 0 হলে orphan candidate (delete করার আগে 7 দিন grace)।
- **Absolute path শুধু local index-এ** এবং কখনো serialize হবে না।
- Hash computation: streaming 1 MB chunk (`RandomAccessFile`), low RAM।

### 3.2 Remote media manifest (`media/index.json.enc`, encrypted)

```json
{
  "kind": "lifeos.media-index",
  "v": 1,
  "generation": 42,
  "items": {
    "3f9c…sha256": { "bytes": 182331, "mime": "image/jpeg", "ext": "jpg",
                     "path": "lifeos/media/3f/9c/3f9c….enc",
                     "width": 1080, "height": 1440, "createdAt": "2026-11-01T10:00:00Z",
                     "refs": 2 }
  }
}
```

- Remote-এ filename/notes link নেই — শুধু sha + structural data।
- `refs` count (কত record ব্যবহার করে) — leak কম, restore-এ completeness check-এ কাজে লাগে।

---

## 4. Data model changes (documented, NOT implemented)

বর্তমান `notes_media` shape:
```json
[ {"type":"image","path":"/abs/path.jpg"} ]
```

Target (future, sidecar-first):
```json
[ {"type":"image","path":"/abs/new/durable/path.jpg","sha256":"3f9c…","bytes":182331,"mime":"image/jpeg"} ]
```

Strategy to avoid touching existing models:
- **Phase 11**: `path` আপডেট হয় (existing field), সাথে `sha256` additive key যোগ হয়।
- map-based box, তাই schema migration ছাড়াই additive key সম্ভব।
- পুরনো record-এ `sha256` না থাকলে on-demand compute (migration scan)।
- `collection_items.coverImagePath` ও একইভাবে additive `coverImageSha256` (map-based)।
- `task_covers` map — `imagePath` + `imageSha256`।

> Hive adapter বদলানো হবে না (Decision 1)। নতুন key শুধু map value-তে।

---

## 5. Verified migration sequence (Decision 4 — exact)

```mermaid
sequenceDiagram
  participant M as MediaMigrator
  participant J as Journal (SM)
  participant FS as Filesystem
  participant H as Hive ref
  participant I as MediaIndex

  M->>M: enumerate refs needing migration
  M->>J: intent {op:mediaMigrate, refKey, oldPath, sha256Expected?}
  M->>FS: stat(oldPath) — exists? readable?
  alt missing source
    M->>J: mark missing (no abort of other refs)
    M->>M: UI report "media missing" (restore later)
  else exists
    M->>FS: copy oldPath → incoming/<uuid>.part (streaming)
    M->>M: sha256(source) streaming + sha256(copy) streaming
    alt hashes differ
      M->>FS: delete .part
      M->>J: abort (original intact), retry later
    else match
      M->>FS: rename .part → lifeos_media/<sha256>.<ext>
      M->>M: verify final (size + hash from disk)
      M->>H: update path (+ sha256) in notes_media / cover field
      M->>M: re-read ref; open file (validate)
      alt ref+open ok
        M->>I: register media|sha256 {path, refCount++, migrated}
        M->>J: commitIntent
        M->>FS: delete old ONLY if old in cache and refCount(old)==0
      else ref write failed
        M->>FS: keep both (durable copy + original)
        M->>J: intent stays open → retry
      end
    end
  end
```

### 5.1 Required ordering (violation = data loss risk)

```text
1 identify  →  2 copy  →  3 hash verify  →  4 atomic publish  →
5 re-verify  →  6 DB ref update  →  7 reopen validate  →  8 delete old
```

- Step 3 ব্যর্থ ⇒ step 4/6 কিছুই নয়।
- Step 6 ব্যর্থ ⇒ step 8 **কখনো** নয় (original থাকবে)।
- Step 7 ব্যর্থ ⇒ ref rollback to old path (journal-এ stored)।
- Step 8 শুধু: old path cache-এ **এবং** অন্য ref নেই **এবং** verify সফল।

### 5.2 Failure matrix (Decision 4 requirement)

| Failure | Original file | New copy | DB ref | Recovery |
|---|---|---|---|---|
| No storage | intact | partial `.part` deleted | unchanged | retry after free space |
| Copy interrupted (app kill) | intact | stale `.part` | unchanged | startup cleanup + retry |
| Hash mismatch | intact | deleted | unchanged | retry; report corruption |
| Rename fail | intact | `.part` | unchanged | retry |
| Disk full at publish | intact | `.part` | unchanged | cleanup + retry |
| App crash after publish, before ref | intact | final exists | unchanged | startup: verify + resume ref update (idempotent) |
| App crash after ref, before index | intact | final exists | **new path** | startup: index rebuild from ref |
| Ref write corrupts record | intact | final exists | possibly bad | journal restore old ref; verify |
| Delete old fails | intact | final | new path | orphan scan later; no data loss |

**Invariant:** original file কখনো step 3-এর আগে delete হয় না; এবং step 7 সফল না হলে step 8 হয় না।

---

## 6. Duplicate detection

| Duplicate type | Detection | Action |
|---|---|---|
| Same content, different path | sha256 match | one durable file; ref update to canonical path |
| Same file re-imported | sha256 match | no copy; refCount++ |
| Same name, different content | sha differs | both kept (by hash name) |
| Similar image (resized) | sha ভিন্ন | separate (no perceptual dedupe) |
| Same video re-encoded | sha ভিন্ন | separate; future: optional perceptual (out of scope) |

- Duplicate detection **hash-first**; filename কখনো identity নয়।
- Cross-device duplicate: remote media index sha-based → একই blob।

---

## 7. Media type handling

| Type | Max size (design guard) | Processing |
|---|---|---|
| Image (jpg/png/webp/heic) | 20 MB | direct; optional thumbnail 256 px |
| Voice/audio (m4a/mp3/opus) | 50 MB | direct; duration metadata |
| Video (mp4/mkv/mov) | 50 MB direct; > 50 MB defer | no transcoding in Phase 12; user notice |
| Attachment (pdf/doc) | 50 MB | direct |
| Screenshot | 10 MB | direct |

- HEIC: Android decode support সাপেক্ষে; unsupported হলে original রাখা, thumbnail না।
- কোনো media **transcode/compress** করা হবে না by default (quality loss + CPU)। Future optional "compress before upload" setting।

---

## 8. Incremental upload

```mermaid
flowchart LR
  A["Local refs scan"] --> B["hash known?"]
  B -- no --> C["compute streaming hash"]
  B -- yes --> D["media index"]
  C --> D
  D --> E{"remote index contains sha?"}
  E -- yes --> F["skip upload (dedupe)"]
  E -- no --> G["encrypt + upload blob"]
  G --> H["update remote media index"]
  H --> I["commit (media commit before data commit)"]
```

- Upload batch: ≤ 20 blob / ≤ 100 MB per commit।
- প্রতিটি blob encrypted (Doc 07); path `lifeos/media/xx/yy/<sha>.enc`.
- Media index update **একই commit**-এ (index + blobs)।
- Data shard-এ শুধু `{sha256, bytes, mime}` reference; media commit আগে, data commit পরে (Doc 06 §10.2)।
- Retry: per-blob idempotent (sha same)।

---

## 9. Large video / attachment handling

| Size | Action |
|---|---|
| ≤ 20 MB | direct upload |
| 20–50 MB | direct, but WiFi + charging hint |
| 50–100 MB | **defer**: queue as `oversize`, UI prompt; optional future LFS/external |
| > 100 MB | **reject for GitHub**; store pointer + external provider (future) |

- Video playback/streaming remote থেকে নয় — শুধু restore-এ download।
- "Keep local only" flag যোগ করা যাবে (user চাইলে বড় video sync না করে)।
- Battery/network check: mobile data-তে default ≤ 5 MB auto; বড় হলে user confirm।

---

## 10. Missing media recovery

Case: DB ref আছে, file নেই (cache eviction, manual deletion, failed restore)।

```text
1. ref scan → stat(path) fail
2. if sha256 known:
     a. local search by sha in lifeos_media/ (maybe moved)
     b. remote media index lookup → download + verify → recreate path → update ref
3. if sha unknown:
     a. delete stale ref? না → mark "missing" placeholder
     b. UI: "media missing" list (Notes/Collections screen)
4. never fabricate empty file
```

- Missing media কখনো record delete করে না।
- UI-তে placeholder thumbnail + "restore from cloud" action।
- Restore report-এ `missingMedia: n`।

---

## 11. Restore on another device

```mermaid
sequenceDiagram
  participant R as RestoreManager
  participant MI as MediaIndex
  participant TR as Transport
  participant FS as lifeos_media
  participant H as Hive

  R->>MI: restore data shards first (refs contain sha256, no paths)
  R->>MI: collect distinct sha256 from restored records
  R->>TR: fetch remote media index (encrypted)
  loop per missing sha (bounded, 3 concurrent)
    R->>TR: download blob → decrypt → verify sha
    R->>FS: write <docs>/lifeos_media/<sha>.<ext>
    R->>MI: index register
  end
  R->>H: rewrite refs to new device paths (absolute)
  R->>H: verify each ref opens
```

- **Path rewrite বাধ্যতামূলক**: source device-এর absolute path নতুন device-এ অবৈধ।
- একই sha আগে থাকলে download skip (dedupe)।
- Media download fail → data restore তবু সফল; media "pending" হিসেবে queue (background retry)।
- Selective restore: module-এর media সব নয়, শুধু selected records-এর sha।

---

## 12. Avoiding broken Notes/Collection references

| Risk | Prevention |
|---|---|
| Record delete → file orphan | refCount index; GC 7-day grace |
| File delete → record broken | missing-media detection + restore path |
| Path change after migration | journal + ref update + reopen validate |
| Cover replace | নতুন sha ref, পুরনো sha refCount--; 0 হলে grace-এর পরে delete |
| Restore path mismatch | sha-based rewrite, path never uploaded |
| Collection card JSON-এ `imagePath` | serializer `collection_items`-এর ভেতরের `cardDesign`/layers-এ path → sha mapping (Phase 12) |
| `task_covers` | same |
| Media migration half-done | startup scan: durable copy exists but ref old → resume |
| Same note multiple media | per-ref journal, এক fail অন্যদের আটকায় না |

---

## 13. Orphan / GC policy

```text
orphan = media index entry with refCount == 0
grace  = 7 days since refCount became 0
delete = only when grace expired AND no pending upload AND no conflict copy refs
```
- GC কখনো synced record-এর live ref মুছবে না।
- Remote orphan blob: রাখা হয় (history-তে থাকবেই); media index থেকে বাদ দেওয়া যায় না যদি অন্য device ref করে — তাই `refs` count global নয়, device-local; remote GC conservative (index entry কখনো auto-delete নয়, শুধু নতুন index-এ absent)।

---

## 14. Migration rollout plan (future phases)

| Phase | Scope | Risk control |
|---|---|---|
| 11a | Notes voice files → index (path অপরিবর্তিত) | hash only, no move |
| 11b | Notes image/video picker → durable copy | per-file journal + user progress |
| 11c | Collection covers / task covers → index + sha key | additive field, no move |
| 11d | Old cache cleanup (verified only) | only cache-origin files |
| 11e | Full media index verification | count/hash report |
| 12 | Media upload/download | content-addressed, incremental |

প্রতিটি phase-এ **idempotent resume** এবং "stop anytime" behaviour।

---

## 15. Storage math (low-end device)

| Item | Estimate |
|---|---|
| 100 notes × 2 images × 1.5 MB | ~300 MB |
| 500 collection covers × 200 KB | ~100 MB |
| 50 voice × 2 MB | ~100 MB |
| Duplicate savings (hash dedupe) | 5–15% |
| Working space for one migration | +1 largest file + 1 shard |
| Restore working space | + selected media bytes (preview-এ দেখানো) |

**Rule:** restore preview-এ `bytesNeeded` + free space check; insufficient হলে partial/selective restore offer।

---

## 16. Honest limitations

| Claim | Reality |
|---|---|
| "Media কখনো হারাবে না" | ❌ cache source হারাতে পারে migration-এর আগে |
| "Uninstall-এ media থাকবে" | ❌ app-managed dir uninstall-এ যায়; শুধু remote copy রক্ষা করে |
| "সব video GitHub-এ যাবে" | ❌ > 50 MB defer, > 100 MB reject |
| "Original quality সবসময়" | ✅ (no transcode) |
| "Android Auto Backup media রক্ষা করবে" | ❌ unreliable, quota-limited |
| "Migration instantaneous" | ❌ বড় collection-এ minutes-scale, resumable |
| "Path কখনো বদলাবে না" | ❌ migration/restore-এ বদলায়; identity = sha |

---

## 17. Acceptance criteria

- [x] Current media findings + evidence
- [x] Temporary vs durable classification
- [x] App-managed directory strategy + Android uninstall behavior
- [x] Decision 4-এর ৮-ধাপ verified sequence + failure matrix
- [x] Hash verification, duplicate detection, interrupted recovery
- [x] Media index (local + remote), incremental upload
- [x] Large video handling (defer/reject)
- [x] Missing media recovery, restore path rewrite
- [x] Broken ref prevention
- [x] Phase 2-এ কোনো path পরিবর্তন হয়নি
- [ ] বাস্তবায়ন — Phase 12/13
