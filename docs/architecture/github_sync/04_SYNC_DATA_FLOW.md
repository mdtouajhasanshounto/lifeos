# 04 — Sync Data Flow

> DESIGN ONLY. এখানে বর্ণিত প্রতিটি step future implementation-এর specification। কোনো code, HTTP call বা Hive write এখন হয়নি।

এই document-এর প্রতিটি flow-এ থাকে:
1. Trigger
2. Mermaid sequence diagram
3. Step-by-step exact sequence
4. Idempotency requirement (কোন step দুইবার চললে কী হয়)
5. Failure/recovery

Notation:
- `SM` = `sync_metadata` box, `SQ` = `sync_queue`, `SC` = `sync_conflicts`, `SD` = `sync_devices`
- `J` = journal intent (`jrn|<uuid>` in `SM`)
- `gen` = manifest generation (monotonic int)
- `remote` = GitHub repository state

---

## Flow 0 — Common primitives (সব flow ব্যবহার করে)

### 0.1 Idempotency contract

| Primitive | Idempotency key | Double execution effect |
|---|---|---|
| `enqueue(job)` | `(kind, box, canonicalId, contentHash, seq)` | একই job হলে coalesce; নতুন seq হলে replace |
| `commitBatch` | `(parentSha, treeSha)` | একই parentSha-তে দ্বিতীয়বার ref update fail (non-fast-forward) → reconcile |
| `applyRemoteRecord` | `(box, id, remoteRev, remoteHash)` | remoteRev/hash ইতিমধ্যে applied হলে no-op |
| `markSynced` | `(box, id, rev, hash)` | hash mismatch হলে no-op + dirty পুনরুদ্ধার |
| `tombstone(id)` | `(box, id)` | existing hole rev বাড়ে না, শুধু timestamp refresh নয় — no-op |
| `mediaUpload(sha256)` | `sha256` | content-addressed → same blob path, no dup |
| `writeIntent(J)` | `j.uuid` | duplicate uuid = ignore |

### 0.2 Local write path (সব user action-এর একক path)

```mermaid
sequenceDiagram
  participant UI as UI/Service
  participant H as Hive box (user)
  participant W as ChangeDetector
  participant SM as sync_metadata
  participant SQ as sync_queue

  UI->>H: box.put(key, value)   %% existing app code, unchanged
  H-->>W: watch event (added/updated)
  W->>W: debounce 3s
  W->>SM: read rec|box|id
  alt metadata missing
    W->>SM: create meta {rev:1, hash:H1, status:dirty}
  else metadata exists
    W->>SM: rev+1, hash:H2, status:dirty
  end
  W->>SQ: enqueue recordUpsert (coalesced)
```

**গুরুত্বপূর্ণ:** metadata update ব্যর্থ হলেও user data ইতিমধ্যে safe (local source of truth)। পরের startup reconciliation hash-diff দিয়ে সেটা ধরে ফেলবে।

---

## Flow 1 — First-time device registration

**Trigger:** user "Connect GitHub" → device flow success + repo bound।

```mermaid
sequenceDiagram
  participant U as User
  participant A as GitHubAuthProvider
  participant GH as GitHub
  participant RG as DeviceRegistry
  participant SD as sync_devices
  participant SM as sync_metadata

  U->>A: connect(deviceFlow)
  A->>GH: POST /login/device/code (scopes: repo)
  GH-->>A: device_code, user_code, interval
  A-->>U: show user_code + URL
  U->>GH: authorize in browser
  A->>GH: poll POST /login/oauth/access_token
  GH-->>A: access_token, expires_in, refresh_token?
  A->>A: store in Keystore-backed secure storage
  A->>GH: GET /user (identity check)
  GH-->>A: login, id
  RG->>SD: read existing device records
  alt deviceId absent locally
    RG->>RG: generate uuid v4
    RG->>SD: put device {deviceId, name, platform, firstSeenAt}
  end
  RG->>GH: GET lifeos/manifest.json
  alt manifest absent (first device)
    RG->>SM: set state = "uninitialized"
    RG-->>U: ready for first backup (Flow 2)
  else manifest present (joining device)
    RG->>SM: set state = "needsFirstDownload"
    RG-->>U: offer restore (Flow 13) or merge (Flow 3)
  end
```

Steps:
1. Auth session acquire → token OS-backed store-এ (never logs, never prefs plaintext)।
2. Identity validation (`GET /user`) → ভুল repo/owner হলে abort।
3. Local `deviceId` না থাকলে generate; `SD`-এ persist; secure store-এ mirror।
4. `manifest.json` probe → first-device বনাম joining-device branch।
5. `SM` global state: `uninitialized | needsFirstDownload | ready`।

**Idempotent:** registration পুনরায় চালালে existing `deviceId` reuse; নতুন UUID তৈরি নয়। Token refresh হলে device record অপরিবর্তিত।

**Failure:** device flow abort → কোনো state change নয়। Manifest fetch fail → `blocked(network)`; registration আবার চালানো যাবে।

---

## Flow 2 — First backup (empty remote)

**Trigger:** Flow 1-এর `uninitialized` state + user "Start first backup"।

```mermaid
sequenceDiagram
  participant CO as Coordinator
  participant ID as IdentityResolver
  participant SER as Serializer
  participant EN as Encryption
  participant TR as Transport
  participant SM as sync_metadata
  participant GH as GitHub

  CO->>ID: fullScan(all syncable boxes)
  ID->>SM: write idmap/rec for every record
  ID-->>CO: identityReport {total, missing, dupes, legacyMillis}
  CO->>CO: if dupes>0 → queue conflict notices (no upload block)
  loop per module (bounded)
    CO->>SER: serialize module shards (streaming)
    SER->>EN: encrypt shard + index
    EN-->>TR: blobs (shard-00…, index)
  end
  CO->>SER: build manifest (gen=1, parent=0)
  TR->>GH: POST /git/blobs (each)
  TR->>GH: POST /git/trees (base_tree=empty, paths)
  TR->>GH: POST /git/commits (message, tree, parents=[])
  TR->>GH: POST /git/refs (refs/heads/main)
  TR->>GH: GET manifest.json (verify gen=1)
  CO->>SM: markSynced(all uploaded, hash match)
```

Steps:
1. **Identity scan first** — upload-এর আগে canonical id নিশ্চিত। Duplicate/missing থাকলে reconcile (Document 05 §9) কিন্তু upload abort নয়; reconciled id দিয়েই upload।
2. Module serialization **একবারে একটি module**, তার shard গুলো একে একে। মেমরি bound: এক shard ≤ 512 KB।
3. প্রতিটি shard encrypt → blob upload → sha সংরক্ষণ।
4. Manifest build (gen=1)।
5. Tree → commit → ref (single atomic-ish sequence; GitHub-এ multi-file commit atomic)।
6. Manifest re-read verify।
7. `markSynced` শুধু hash match হলে।

**Idempotency:** upload মাঝপথে crash হলে কোনো `markSynced` হয় না। পুনরায় চালালে:
- Blob পুনরায় upload → GitHub same content → একই sha (dedup, network waste ছাড়া নতুন blob তৈরি হয় না)।
- Ref update fail (already exists) → probe করে state reconcile।

**Failure:** quota/limit → `blocked(rate_limited)`; partial blob upload থাকলে orphan blob (GitHub GC নিজে করে)।

---

## Flow 3 — Startup synchronization

**Trigger:** app start (`main.dart` init-এর পরে, UI ready হওয়ার পরে — non-blocking)।

```mermaid
sequenceDiagram
  participant APP as App startup
  participant CO as Coordinator
  participant JR as Journal recovery
  participant SM as sync_metadata
  participant CD as ChangeDetector
  participant TR as Transport
  participant EN as Engine

  APP->>CO: onStartup()
  CO->>JR: recoverUnresolvedIntents()
  alt intent has stage=apply
    JR->>JR: rollback staged remote apply
  else intent has stage=upload
    JR->>JR: verify remote hash; mark synced if equal
  end
  CO->>CD: reconcileLocalHashes()
  CD->>SM: for each syncable record compute hash
  CD->>SM: compare with lastSyncedHash → dirty set
  CO->>TR: GET manifest (If-None-Match: etag)
  alt 304 Not Modified
    TR-->>CO: no remote change
  else 200
    TR-->>CO: manifest (gen N)
    CO->>EN: plan = diff(manifest, localState)
  end
  EN->>EN: run cycle (Flow 4/7 as needed)
  CO-->>APP: status stream updates (non-blocking)
```

Steps:
1. Journal recovery (crash-এর পরে সবচেয়ে গুরুত্বপূর্ণ)।
2. Local hash reconciliation — **কোনো record হারায় না**, শুধু dirty set পুনর্গঠন।
3. Manifest conditional fetch (ETag) → bandwidth সঞ্চয়।
4. **Causal classification (Correction 3):** per-record `versionVector` dominance + `baseHash`/`parentHash` common-ancestor দিয়ে sequential/concurrent নির্ধারণ; শুধু `updatedAt` নয়।
5. Gap check: `gc.gcEpoch` / `minRetainedGeneration` পিছিয়ে থাকলে Flow 16 gate বাধ্যতামূলক।
6. Diff → cycle।
7. UI কখনো block নয়; status chip দেখায় `sync running`।

**Idempotency:** startup যতবারই হোক, reconciliation একই dirty set দেয় (hash deterministic)। ETag 304 হলে কিছুই হয় না।

**Failure:** offline → dirty set persist, `idle(offline)`; পরের connectivity event-এ Flow 9।

---

## Flow 4 — Local record creation

**Trigger:** user নতুন note/task/expense/etc. save করে।

```mermaid
sequenceDiagram
  participant UI as UI
  participant H as Hive box
  participant W as ChangeDetector
  participant SM as sync_metadata
  participant SQ as sync_queue
  participant CO as Coordinator

  UI->>H: put(key, record with embedded id)
  H-->>W: watch(added)
  W->>SM: idx|box|id lookup
  W->>SM: rec meta {canonicalId, rev:1, hash, status:dirty}
  W->>SQ: enqueue(recordUpsert)
  SQ-->>CO: notify (debounced 3s or batch window)
  CO->>CO: schedule sync cycle (respect autoUpload flag)
```

Steps:
1. Local commit (already existing behaviour, unchanged)।
2. Watch event → canonical id resolve (embedded `id`; না থাকলে `synthetic` rule)।
3. Meta `rev=1`, `status=dirty`।
4. Queue enqueue — O(1) হালকা।
5. Debounce batch window (3 s) → coordinator trigger।

**Idempotent:** একই record-এ বারবার save → একই key-তে meta update, শুধু rev বাড়ে, queue entry coalesce হয় (এক job)।

**Failure:** metadata write fail → startup reconciliation ধরবে (hash-vs-missing)। Queue write fail → metadata dirty থাকে; startup scan dirty খুঁজে নেবে।

---

## Flow 5 — Local record update

**Trigger:** existing record edit।

```mermaid
sequenceDiagram
  participant UI as UI
  participant H as Hive
  participant W as ChangeDetector
  participant SM as sync_metadata
  participant SQ as sync_queue

  UI->>H: put(existingKey, updated)
  H-->>W: watch(updated)
  W->>SM: read rec meta
  W->>W: hash(new value) == meta.contentHash?
  alt same hash
    W->>W: no-op (metadata churn avoided)
  else changed
    W->>SM: rev+1, contentHash=new, status=dirty, observedAt=now
    W->>SQ: enqueue(recordUpsert, coalesce)
  end
```

**Idempotent:** একই content দুইবার লিখলে hash অপরিবর্তিত → নতুন rev তৈরি হয় না।

**Failure:** crash-এ rev increment হারালে — startup-এ hash mismatch ধরা পড়বে এবং rev+1 হবে (duplicate rev নয়, কারণ rev local counter only; remote compare-এ hash authoritative)।

---

## Flow 6 — Local deletion

**Trigger:** user delete করে (note/task/etc.)।

```mermaid
sequenceDiagram
  participant UI as UI
  participant H as Hive
  participant W as ChangeDetector
  participant SM as sync_metadata
  participant SQ as sync_queue
  participant TM as TombstoneMgr

  UI->>H: delete(key)
  H-->>W: watch(deleted, value absent)
  W->>SM: read rec meta by idx|box|hiveKey
  alt meta exists and lastSyncedRev > 0
    W->>TM: createTombstone(id, rev+1)
    TM->>SM: rec meta {deleted:true, deletedAt, rev+1, data:null}
    TM->>SQ: enqueue(recordDelete)
  else meta exists but never synced
    W->>SM: delete meta + idx + idmap (local only)
  else meta absent
    W->>W: nothing to sync (record never known remotely)
  end
```

**Idempotent:** একই delete দুইবার → tombstone already present → no-op (deletedAt আপডেট হবে না)।

**Resurrection guard:** remote-এ record এখনো আছে + local tombstone আছে → delete প্রয়োগ হবে (remote-এও)। যদি remote rev > tombstone rev হয় (remote-এ পরে edit হয়েছে) → **conflict** (Document 05 §6) — tombstone জিতে যাবে না, user কে দেখানো হবে।

**Failure:** tombstone write fail → startup-এ metadata missing + record missing ⇒ synced record হলে tombstone তৈরি হবে? না — কারণ hash নেই। তাই journal intent delete-এর আগে লেখা হবে: `{op:delete, box, id, rev}`। Startup-এ intent থাকলে tombstone নিশ্চিত হয়।

---

## Flow 7 — Remote update (download path)

**Trigger:** sync cycle-এ manifest-এ কোনো module-এর shard hash বদলেছে।

```mermaid
sequenceDiagram
  participant EN as Engine
  participant TR as Transport
  participant ENC as Encryption
  participant IV as Integrity
  participant CR as ConflictResolver
  participant SM as sync_metadata
  participant H as Hive (user box)

  EN->>TR: GET data/<module>/index.json.enc
  TR-->>ENC: ciphertext
  ENC->>IV: decrypt + verify tag
  IV->>IV: index.sha256 == manifest index hash?
  EN->>TR: GET affected shard(s)
  TR-->>IV: ciphertext → decrypt → verify sha256
  IV->>CR: local records (by id) + remote records
  CR-->>EN: plan {apply, merge, conflictCopy, noop}
  EN->>EN: write journal (stage=apply, restoreToken)
  loop per record in plan
    EN->>EN: increment suppressWatcher
    EN->>H: put/delete (preserve existing Hive key if exists, else new key)
    EN->>SM: rec meta = remote rev/hash/deviceTag
    EN->>EN: decrement suppressWatcher
  end
  EN->>SM: commitIntent
  EN->>EN: verify applied hashes == remote hashes
```

Steps:
1. Index আগে, shard পরে (index hash manifest-এ pinned)।
2. কোনো shard corrupt হলে শুধু ওই shard retry; অন্য shard apply হতে পারে না যতক্ষণ module plan অসম্পূর্ণ।
3. Apply **stage-then-commit**:
   - staging = in-memory plan + journal (disk)। বড় module হলে staging JSON temp file-এ।
   - apply করার সময় watcher suppress।
   - প্রতিটি record-এর **existing local Hive key** ব্যবহার (নতুন key শুধু নতুন record)।
4. Verify: apply শেষে local hash == remote hash সব record-এ।

**Idempotent:** একই remote rev/hash পুনরায় apply → meta ইতিমধ্যে সমান → no-op (Hive write-ও হবে না)।

**Failure:** shard decrypt fail → `integrity_failed`, local untouched। Apply মাঝপথে crash → journal-এ stage=apply; startup-এ rollback বা resume (per-record hash দেখে)।

---

## Flow 8 — Two-device synchronization (steady state)

**Trigger:** Device A change করে, তারপর Device B sync করে।

```mermaid
sequenceDiagram
  participant A as Device A
  participant GH as GitHub
  participant B as Device B

  A->>A: local edit → dirty → cycle
  A->>GH: commit gen 43 (parent 42)
  GH-->>A: ref updated
  Note over B: B এখনো gen 42 জানে
  B->>GH: GET manifest (etag old) → 200 gen 43
  B->>GH: GET index/shard (changed only)
  B->>B: conflict plan (local unchanged → fast-forward)
  B->>B: apply records, suppress watcher
  B->>B: meta = remote rev/hash
  B->>GH: (no upload needed)
  B-->>B: status: 3 downloaded, 0 uploaded
```

Key rules:
- **শুধু changed shard download** (manifest shard hash diff)।
- Fast-forward condition: local `rev == lastSyncedRev` (= local-এ কোনো unuploaded change নেই) এবং local hash == `lastSyncedHash`। তাহলে merge দরকার নেই।
- Upload ও download একই cycle-এ থাকলে **download আগে, upload পরে** — নাহলে নিজের পুরনো state আবার push হয়ে remote overwrite করতে পারে।

**Idempotency:** B-তে apply শেষে meta sync; আবার একই manifest এলে 304/নো change।

**Ordering guarantee:** GitHub ref update linear; দুই device একসাথে commit করলে একজন `remote_changed` পাবে (parent mismatch) → pull → merge → retry (Flow 7+9)।

---

## Flow 9 — Offline changes then reconnection

```mermaid
sequenceDiagram
  participant U as User
  participant APP as App
  participant SQ as sync_queue
  participant SM as sync_metadata
  participant NET as Connectivity
  participant CO as Coordinator
  participant GH as GitHub

  U->>APP: many edits while offline
  APP->>SM: dirty flags grow (persisted)
  APP->>SQ: jobs accumulate (bounded 5000, coalesced)
  CO->>GH: attempt → NetworkError
  CO->>CO: backoff (2s, 4s, 8s … cap 5m), status idle(offline)
  NET-->>CO: connectivity regained
  CO->>CO: jitter debounce (2–5s)
  CO->>GH: GET manifest
  alt remote advanced
    CO->>CO: download+merge first (Flow 7)
  end
  CO->>GH: commit batch (parent current)
  CO->>SM: markSynced per verified hash
```

Steps:
1. Offline-এ সব edit local-এ commit; queue persist।
2. Retry backoff exponential + jitter; UI-তে `pending: N` দেখায়।
3. Reconnect-এ **pull-then-push** (নাহলে stale parent-এ commit ⇒ conflict loop)।
4. Batch commit: এক commit-এ অনেক record (bounded 500 record / 20 MB plaintext)।

**Idempotent:** reconnect event multiple বার এলে single-flight guard → একই cycle।

**Failure:** offline দীর্ঘ হলে queue compaction চালু (same record-এর পুরনো job বাদ, শুধু শেষ state) — disk grow নিয়ন্ত্রণে।

---

## Flow 10 — App restart during an upload

```mermaid
sequenceDiagram
  participant W as Worker
  participant J as Journal
  participant GH as GitHub
  participant R as Restart
  participant RC as Recovery

  W->>J: intent {op:upload, module, shard, gen:43, parent:42, localHash}
  W->>GH: blobs → tree → commit
  Note over W: CRASH before ref update
  R->>RC: startup
  RC->>J: read unresolved intent
  RC->>GH: GET refs/heads/main → still 42?
  alt ref still 42 (commit not landed)
    RC->>RC: mark intent aborted; records remain dirty
    RC->>W: requeue upload (gen 43 retry)
  else ref advanced and commit tree == intended tree
    RC->>RC: commit landed, ack lost
    RC->>RC: markSynced(hash verified from manifest)
  else ref advanced by ANOTHER device
    RC->>RC: rebase needed → pull first (Flow 7), then re-upload
  end
  RC->>J: commitIntent
```

Three crash windows:
| Crash point | Remote state | Recovery |
|---|---|---|
| before blob upload | unchanged | requeue, no side effect |
| after blobs, before commit | blobs orphan | requeue; GitHub GC later; no ref change |
| after commit, before ref update | commit exists, ref unchanged | requeue (safe; duplicate commit object harmless) |
| after ref update, before markSynced | ref advanced | verify hash → markSynced |
| after ref update by other device | ref different | pull-then-merge, re-serialize |

**Idempotency:** intent-এর `localHash` + manifest hash compare; সমান হলে duplicate upload নয়।

---

## Flow 11 — App restart during a download

```mermaid
sequenceDiagram
  participant W as Worker
  participant ST as Staging
  participant J as Journal
  participant H as Hive
  participant R as Restart
  participant RC as Recovery

  W->>J: intent {op:download, module, shard, remoteHash, stagePath}
  W->>ST: write staged records (hash-verified)
  W->>H: apply partial (some keys written)
  Note over W: CRASH
  R->>RC: startup recovery
  RC->>J: read intent
  RC->>ST: staging file exists?
  alt staging intact
    RC->>H: verify each staged record's local hash
    RC->>H: resume apply for remaining records
  else staging missing/corrupt
    RC->>H: delete/revert applied records to lastSyncedHash values (from SM snapshot)
  end
  RC->>J: commitIntent after verification
```

**সবচেয়ে গুরুত্বপূর্ণ rule:** apply করার আগে journal-এ প্রতিটি affected record-এর **pre-state hash** রাখা হবে (`beforeHash`), যাতে rollback সম্ভব হয়। Remote apply-এ কোনো record overwrite হলে save-state হিসেবে পুরনো value staging-এ রাখা হয় (bounded — এক shard)।

**Failure:** staging corrupt → `integrity_failed`, shard পুনরায় download। Local data কখনো আংশিক-নতুন+আংশিক-পুরনো state-এ স্থায়ী থাকে না।

---

## Flow 12 — Interrupted media migration

**Trigger:** `mediaMigrate` job (Notes picker path → durable `lifeos_media/`)।

```mermaid
sequenceDiagram
  participant MM as MediaMigrator
  participant FS as Filesystem
  participant J as Journal
  participant SM as sync_metadata
  participant H as Hive (notes_media)
  participant V as Verifier

  MM->>J: intent {op:mediaMigrate, box:notes_media, noteId, oldPath, newPath}
  MM->>FS: copy oldPath → <docs>/lifeos_media/<sha256>.<ext>.tmp
  MM->>V: sha256(tmp) == sha256(oldPath)?
  alt mismatch
    MM->>FS: delete tmp
    MM->>J: abort intent (original untouched)
  else match
    MM->>FS: rename tmp → final (atomic)
    MM->>FS: verify final exists + size/hash
    MM->>H: update notes_media[nid] path → newPath
    MM->>V: re-read Hive ref + open file
    alt ref ok and file openable
      MM->>SM: media|sha256 register {path, refs, migrated:true}
      MM->>J: commitIntent
      MM->>FS: delete old temp only if oldPath under cache and refcount==0
    else ref write failed
      MM->>FS: keep both files
      MM->>J: intent remains → retry ref update
    end
  end
```

Steps exact ordering (Decision 4):
1. original identify (existing `notes_media` entry)
2. copy → `.tmp`
3. hash verify (source vs tmp) — streaming, low memory
4. atomic rename tmp → final
5. verify final (hash + size)
6. DB ref update (only after 4/5)
7. re-open/validate via `NoteMedia`-equivalent check
8. delete old **only if** it was a cache file **and** refcount 0 **and** verify succeeded

**Failure matrix:**
| Stage | Original file | App state |
|---|---|---|
| copy fail (no space) | intact | unchanged, retry later |
| hash mismatch | intact | tmp deleted, job error |
| rename fail | intact + tmp | retry; cleanup stale `.tmp` on startup |
| DB ref update fail | intact + durable copy | retry (both files kept) |
| verify-after-ref fail | intact | revert ref to oldPath (stored in journal) |
| old delete fail | intact | orphan cleanup scan later |

**Idempotent:** একই source hash থাকলে final file already exists → শুধু ref update (copy skip)।

---

## Flow 13 — Full restore on a new device

```mermaid
sequenceDiagram
  participant U as User
  participant RS as RestoreManager
  participant TR as Transport
  participant ENC as Encryption
  participant IV as Integrity
  participant SNAP as SafetySnapshot
  participant H as Hive
  participant J as Journal

  U->>RS: start restore (select all modules)
  RS->>TR: GET manifest
  RS->>ENC: derive/unlock key (password or recovery key)
  ENC-->>RS: keyId ready (else abort)
  RS->>IV: verify manifest integrity
  RS->>TR: GET index + shards (streamed, one module at a time)
  RS->>IV: verify each decrypt/hash
  RS-->>U: PREVIEW {modules, records, media, conflicts, schemaWarnings, bytesNeeded}
  U->>RS: confirm
  RS->>SNAP: export local (or empty-state marker) → restore/<restoreId>/snapshot
  RS->>J: intent {op:restore, restoreId, plan}
  loop per module
    RS->>H: apply staged records (existing ids preserved; local-only preserved unless mirror mode)
    RS->>H: write new local keys for missing records
  end
  RS->>IV: post-apply verification (counts + hashes)
  alt all good
    RS->>J: commitIntent
    RS-->>U: report {restored, skipped, conflicts, missingMedia}
  else mismatch
    RS->>H: rollback from snapshot
    RS-->>U: restore_failed + one-tap rollback available
  end
```

Rules:
- **Preview ছাড়া কোনো apply নেই**।
- Default mode = **merge** (local-only records থাকবে); "mirror remote" destructive mode শুধু explicit confirmation + snapshot।
- Restore key unlock ব্যর্থ হলে **কোনো Hive write হয় না**।
- Media restore: hash check, missing হলে skipped report (restore fail নয়)।

**Idempotent:** একই `restoreId` পুনরায় চালালে phase flag দেখে resume; completed হলে no-op।

---

## Flow 14 — Selective module restore

```mermaid
sequenceDiagram
  participant U as User
  participant RS as RestoreManager
  participant TR as Transport
  participant H as Hive
  participant SNAP as SafetySnapshot

  U->>RS: choose modules ["notes","collections"]
  RS->>TR: manifest → filter modules
  RS->>RS: dependency check (notes → notes_media/note_meta; collections → media)
  RS->>RS: estimate size + conflict count per module
  RS-->>U: preview (per module toggle)
  U->>RS: confirm
  RS->>SNAP: snapshot only affected boxes
  RS->>TR: fetch only those modules' index+shards
  RS->>H: apply (merge default)
  RS->>RS: verify + report
  RS->>SNAP: retain snapshot 14 days (or until next successful sync)
```

Key rules:
- Module dependency graph বাধ্যতামূলক: `notes` ছাড়া `notes_media` restore করলে orphan ref তৈরি হবে → তাই parent module select না হলে child বাদ।
- Cross-module reference (`task.profile`, `collection_item` cover) scope-এর বাইরে থাকলে ref থাকবে কিন্তু unresolved; রিপোর্টে দেখানো হবে।
- Snapshot শুধু affected box-এর, যাতে disk/সময় কম লাগে।

---

## Flow 15 — Tombstone garbage collection (Correction 1)

**Trigger:** maintenance window (app foreground, charging optional) এবং `retention` পার হওয়া tombstone আছে।

```mermaid
flowchart TD
  A["Collect GC candidates\n(deletedAt + retention passed)"] --> B{"any device state=stale?"}
  B -- "yes" --> X["block: gcBlocked=stale_device\nnotify user, no deletion"]
  B -- "no" --> C{"all active devices\ntombstoneAck >= tombstone.generation?"}
  C -- "no" --> X2["block: gcBlocked=active_ack_missing"]
  C -- "yes" --> D{"revoked devices cannot\nre-enter without gate?"}
  D -- "no" --> X3["block: gcBlocked=revoked_reentry_unproven"]
  D -- "yes" --> E["Build tombstone archive\n{id,box,deletedAt,generation,vv}"]
  E --> F["Encrypt archive + upload\n(separate commit)"]
  F --> G{"archive hash verified\nand manifest pinned?"}
  G -- "no" --> X4["block: gcBlocked=archive_failed\nrollback pin"]
  G -- "yes" --> H["Single batched commit:\nremove tombstones + gcEpoch++\n+ minRetainedGeneration update"]
  H --> I["Verify index counts + commit sha\nreport gcEpoch"]
```

Steps:
1. Candidate set = index `tombstones` যাদের `deletedAt` retention পেরিয়েছে।
2. Device registry snapshot পড়ে stale/revoked/active evaluation।
3. Archive **আগে** তৈরি ও pin; archive ছাড়া কোনো deletion নেই।
4. এক commit-এ tombstone removal + `gcEpoch` + `minRetainedGeneration`; partial success নেই।
5. `idOwners`-এ `deletedAtGeneration` রেখে id reuse block।

**Idempotency:** একই `gcEpoch`-এ দ্বিতীয় run no-op; commit conflict হলে re-fetch + re-evaluate।

**Failure:** archive upload fail → GC abort, tombstones অক্ষত; commit fail → retry same archive (hash stable)।

---

## Flow 16 — Stale / revoked device re-entry reconciliation gate (Correction 1)

**Trigger:** registered device reconnect করে কিন্তু `state != active` অথবা `lastGcEpochSeen < manifest.gc.gcEpoch` অথবা `lastManifestGeneration < minRetainedGeneration`।

```mermaid
sequenceDiagram
  participant D as Returning device
  participant TR as Transport
  participant RG as ReconcileGate
  participant SNAP as SafetySnapshot
  participant ARC as Tombstone archive
  participant U as User

  D->>TR: GET manifest
  TR-->>D: gcEpoch, minRetainedGeneration, archive pointer
  D->>RG: evaluate gap
  alt gap within retained history
    RG->>D: normal delta sync allowed
  else gap beyond retained / state stale
    RG->>SNAP: encrypted local safety snapshot (mandatory)
    RG->>TR: fetch all module indexes + tombstone archive
    RG->>ARC: decrypt + verify hash
    RG->>RG: classify each local-only record
    alt record deleted in archive
      RG->>U: "recovered item" hold — do NOT upload
    else record never seen remotely
      RG->>U: review list (keep local / discard local)
    end
    RG->>D: full reconciliation apply
    RG->>TR: set device state=re-enrolled, enrollEpoch++, ackGeneration
  end
  Note over D: upload allowed only after gate passes
```

Rules:
- Gate না পারলে কোনো upload নেই — এমনকি user-triggered "sync now"-ও blocked (কারণসহ UI message)।
- Local-only record যা archive-এ deleted হিসেবে আছে → **upload নয়**; conflict copy + user notice (silent resurrection নয়)।
- Archive corrupt হলে gate fail-closed; user can restore from archive-less snapshot বা support path।
- Re-enrollment active device approval অথবা passphrase + recovery key দিয়ে; state transition journal-ভুক্ত।

**Idempotency:** `reconcileRunId` persist; resume করলে already-classified record skip।

**Failure:** download interrupted → snapshot থেকে rollback, gate অসম্পূর্ণ; `state` active হয় না।

---

## 17. Duplicate prevention strategies (consolidated)

| Duplicate scenario | Prevention |
|---|---|
| একই record দুইবার upload | queue coalesce by `(box,id)`; content hash skip if == lastSyncedHash |
| একই blob দুইবার | GitHub blob sha content-addressed → same sha, no duplicate object |
| একই media ফাইল | sha256 filename → content-addressed |
| একই remote record দুইবার apply | `(remoteRev,remoteHash)` gate |
| একই commit দুইবার | ref update non-fast-forward → detect; probe tree equality |
| একই restore দুইবার | `restoreId` + phase flags |
| একই tombstone | existing tombstone no-op |
| একই job re-enqueue | job key `(kind,box,id,seq)` |

---

## 18. Foreground vs background

| Work | Foreground (UI alive) | Background (best-effort) |
|---|---|---|
| Local watch + queue | ✅ always | ❌ (process মরে গেলে timer নেই) |
| Hash of small record | ✅ | — |
| Full identity scan | ✅ first run, user-visible progress | ⚠️ resumable, chunked |
| Upload batch | ✅ user-triggered or auto | ⚠️ WorkManager only if OS allows |
| Large media upload | ✅ with progress notification + wake lock | ⚠️ foreground service preferred |
| Download/apply | ✅ only (avoid apply while app killed) | ❌ |
| Restore | ✅ only | ❌ |
| Media migration | ✅ or foreground service | ⚠️ |
| Manifest refresh (light) | ✅ | ✅ |

> Background execution guarantee **নেই** (Android battery optimization)। তাই design-এ background শুধু "opportunistic" — app খোলার সময় startup sync সর্বদা সত্যিকারের convergence point।

---

## 19. Flow-level acceptance criteria

- [x] ১৬টি flow-এর sequence + failure handling
- [x] Tombstone GC gate (retention + device trust + archive) — Flow 15
- [x] Stale/revoked device re-entry reconciliation — Flow 16
- [x] প্রতি flow-এ idempotency নির্ধারিত (§0.1 + per-flow)
- [x] duplicate upload/download প্রতিরোধের টেবিল
- [x] crash-recovery upload/download/media তিনটিই journal-ভিত্তিক
- [x] restore preview/snapshot/rollback বাধ্যতামূলক
- [ ] বাস্তবায়ন — Phase 8–14
