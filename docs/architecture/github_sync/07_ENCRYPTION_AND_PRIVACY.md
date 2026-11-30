# 07 — Encryption & Privacy Design

> DESIGN ONLY. এই document-এ কোনো key তৈরি হয়নি, কোনো secret কোথাও লেখা হয়নি, কোনো dependency install হয়নি।
>
> **মূল নীতি:** public GitHub repository-তে **শূন্য plaintext personal data**। Encryption optional নয় — upload path-এর precondition।

---

## 1. চারটি আলাদা দায়িত্ব (গুলিয়ে ফেলা যাবে না)

```mermaid
flowchart LR
  subgraph A["1. GitHub Authentication"]
    A1["কে repository-তে লিখতে পারবে"]
    A2["OAuth token (repo scope)"]
  end
  subgraph B["2. Backup Encryption"]
    B1["remote data কে পড়তে পারবে"]
    B2["AES-256-GCM master key"]
  end
  subgraph C["3. User Identity"]
    C1["local app-এর owner কে"]
    C2["deviceId + GitHub login (advisory)"]
  end
  subgraph D["4. Recovery Mechanism"]
    D1["device হারালে data ফেরানো"]
    D2["recovery key / passphrase"]
  end
  A --> GH["GitHub repo"]
  B --> GH
  D --> B
  C -.-> A
```

| # | Responsibility | Credential | কোথায় থাকে | হারালে |
|---|---|---|---|---|
| 1 | GitHub auth | OAuth access/refresh token | Android Keystore-backed secure storage | repo re-connect (data অক্ষত) |
| 2 | Backup encryption | Master Key (MK) | local Keystore wrap + passphrase/recovery-key wrap | passphrase বা recovery key দিয়ে unwind |
| 3 | Identity | `deviceId`, GitHub login | `sync_devices` + secure storage | নতুন deviceId (data অক্ষত), login re-auth |
| 4 | Recovery | Recovery Key (RK) | **শুধু user-এর কাছে**, offline | RK হারালে + passphrase হারালে = data unrecoverable |

> **সবচেয়ে গুরুত্বপূর্ণ:** GitHub token থাকলেও encryption key ছাড়া data পড়া যাবে না; encryption key থাকলেও GitHub token ছাড়া remote-এ পৌঁছানো যাবে না।

---

## 2. Threat model

| Threat | In scope? | Mitigation |
|---|---|---|
| Public repo scrape (bot) | ✅ | সব data ciphertext |
| GitHub account compromise | ✅ | token revoke; data এখনো encrypted (attacker-এর key নেই) |
| Device theft (locked) | ✅ | Keystore key non-exportable; app-lock অতিরিক্ত |
| Device theft (unlocked, app data accessible) | ⚠️ partial | app-lock; তবে root/forensics-এ local plaintext পড়া সম্ভব |
| Malicious app with same UID | ❌ out of scope | Android sandbox |
| Shoulder surfing / screenshot | ❌ out of scope | app-level |
| Backup file copy (local export) | ⚠️ | encrypted exports only (future) |
| GitHub repo history leak | ✅ | প্রথম থেকেই encrypt (Doc 06 §11) |
| Quantum adversary | ❌ out of scope | AES-256 symmetric এখনো যুক্তিসঙ্গত |
| Supply-chain (malicious dependency) | ⚠️ partial | minimal deps, pinned versions, review |

---

## 3. Cryptographic primitives

| Primitive | Choice | Reason |
|---|---|---|
| AEAD cipher | **AES-256-GCM** | Android hardware acceleration, standard, authenticated |
| KDF (passphrase) | **Argon2id**, one of fixed supported profiles (see §3.1) | memory-hard, offline guessing প্রতিরোধ; profile manifest-এ pinned |
| Subkey derivation | **HKDF-SHA256** | per-file subkey, nonce/key reuse বিচ্ছিন্নকরণ |
| Hash | **SHA-256** | content addressing, integrity, existing `crypto` package-এ আছে |
| Random | `Random.secure()` / platform CSPRNG | nonce, salt, keys |
| Optional future | XChaCha20-Poly1305 | nonce-misuse resistance (library availability সাপেক্ষে) |

> AES-GCM nonce: **12 bytes random per encryption**। Per-file subkey ব্যবহার করা হয়, তাই ভিন্ন file-এ nonce collision-এর প্রভাব নেই। একই file re-encrypt হলে নতুন subkey salt + নতুন nonce।

### 3.1 KDF profiles (Correction 6)

Device RAM দেখে **silent downgrade নয়**। `kdfProfileId` + `kdfParams` manifest-এ pin থাকে; backup যে profile-এ তৈরি, restore ঠিক সেই profile-ই ব্যবহার করে।

| Profile id | Argon2id params | Target device | Notes |
|---|---|---|---|
| `argon2id-64m-t3-p4` | m=64 MiB, t=3, p=4 | ≥3 GB RAM, default | strongest default; ~1–3 s low-end |
| `argon2id-32m-t3-p2` | m=32 MiB, t=3, p=2 | 2 GB RAM class | **explicit user choice** with warning |
| `argon2id-128m-t4-p4` | m=128 MiB, t=4, p=4 | future/high-memory | only new backups; old backups unaffected |
| `argon2id-legacy` | whatever exact params in `kdfParams` | old backup | read-only compatibility path |

Rules:

- Setup-এ device memory class detect করে **recommended** profile দেখানো হয়; user explicit-ভাবে কম profile বেছে নিলে সতর্কতা + recorded choice (telemetry-free)।
- Manifest-এ `kdfProfileId` এবং canonical `kdfParams` **দুটোই** থাকবে; mismatch ⇒ `kdf_profile_mismatch` (restore abort)।
- পুরনো backup-এর params কখনো "upgrade" করা হয় না; re-key/rotation-এ নতুন profile ব্যবহার হতে পারে (নতুন keyring entry)।
- Profile বদলানো একটি explicit migration event; ভিন্ন device-এ ভিন্ন profile চলতে পারে, কিন্তু একই backup chain-এ একটি pinned profile।
- Silent fallback (memory কম পেলে m কমিয়ে দেওয়া) **নিষিদ্ধ** — নিচে §7.1।

---

## 4. Key hierarchy

```mermaid
flowchart TD
  PASS["User passphrase\n(never stored)"] -->|Argon2id + salt| KEK["KEK (32 B)"]
  RK["Recovery Key\n32 B random, user-held"] -->|HKDF| RKEK["Recovery KEK"]
  KS["Android Keystore\n(non-exportable AES key)"] -->|unwrap| MK_LOCAL["MK (local convenience)"]
  KEK -->|AES-GCM unwrap| MK["Master Key (MK, 32 B)"]
  RKEK -->|AES-GCM unwrap| MK
  MK -->|HKDF info=path, salt=fileSalt| FK["Per-file key"]
  FK -->|AES-256-GCM| CT["shard/media ciphertext"]
  MK -->|HKDF| INDEXK["Index/manifest key"]
```

### 4.1 Master key (MK)

- 32 random bytes, device-এ প্রথম setup-এ generate।
- দুইভাবে wrap হয়ে সংরক্ষিত:
  1. **Passphrase wrap:** `wrap_kek(MK)` → local `key_store` + manifest-এ `encryption.keyring` (public repo-তে wrapped blob রাখা নিরাপদ, কারণ KEK ছাড়া অকার্যকর)।
  2. **Keystore wrap:** Android Keystore AES key (`setUserAuthenticationRequired=false`, non-exportable) → local secure storage; এতে app খুললে passphrase ছাড়াই sync চলে (convenience)।
- **Recovery key wrap:** `wrap_rk(MK)` → user-কে দেওয়া RK দিয়ে unwrap সম্ভব; শুধু user-এর offline copy।

### 4.2 Passphrase vs recovery key — কেন দুটোই

| Scenario | Passphrase | Recovery Key |
|---|---|---|
| দৈনন্দিন ব্যবহার | ✅ (বা Keystore convenience) | ❌ |
| Passphrase ভুলে যাওয়া | ❌ | ✅ |
| Device হারানো | ✅ (নতুন device-এ টাইপ) | ✅ |
| Passphrase + RK দুটোই হারানো | ❌ | ❌ → data unrecoverable |

Recovery key **must never be uploaded** — না manifest-এ, না repo-তে, না কোনো log-এ, না analytics-এ। শুধু local display + user-managed print/save।

### 4.3 Recovery key format

- 32 random bytes → **Base32** (padding ছাড়া), 52 char, 4-char groups: `K7QF-2M3B-…`
- সাথে checksum 4 char (ভুল টাইপ ধরা)।
- UI-তে শুধু একবার পূর্ণ দেখানো + copy/print; পরে শুধু masked।
- QR হিসেবে দেখানো যেতে পারে (offline print), কিন্তু screenshot warning।

### 4.4 RK lifecycle ও public wrapped-key metadata (Correction 6)

`manifest.encryption.keyring` public repo-তে থাকে, তাই wrapped MK blob ও `kdfParams` attacker-এর কাছে। এর অর্থ:

- Attacker salt + params + wrapped MK নিয়ে **offline passphrase guessing** চালাতে পারে (GitHub account বা rate limit নেই)। এটা by design গ্রহণযোগ্য, কারণ Argon2id-এর memory/time cost-ই একমাত্র সুরক্ষা।
- তাই low-memory profile-এ brute-force cost অনেক কমে; user-কে explicit warning + recommended profile default।
- `keyCheck` (8 B) guessing-এ কোনো সুবিধা দেয় না; KDF step-ই bottleneck।
- Wrapped MK কখনো RK বা passphrase ছাড়া unwrap হয় না; public metadata থেকে MK derive করা যায় না (AES-GCM security-এর উপর নির্ভর)।

RK lifecycle:

| Stage | Action | Persistence |
|---|---|---|
| Creation | 32 B random; `wrap_rk(MK)` → keyring entry `k1r` | RK শুধু user; wrapped blob manifest-এ |
| Daily use | RK লাগে না (passphrase/Keystore) | — |
| RK re-issue | নতুন RK generate → নতুন `wrap_rk(MK)` entry; পুরনো entry revoke (keyring-এ `revokedAt`) | পুরনো RK আর কাজ করবে না |
| Passphrase change | MK unchanged; শুধু passphrase-wrap entry নতুন KEK-এ re-wrap | RK wrap অপরিবর্তিত |
| MK rotation | নতুন MK2 → passphrase-wrap + RK-wrap উভয় নতুন entry | পুরনো keyId lazy re-encrypt |
| RK loss | passphrase path থাকে; দুটোই হারালে data unrecoverable | কোনো escrow নেই |

- `wrappedBy` field শুধু `passphrase`/`recovery-key`; RK-এর raw bytes বা checksum manifest-এ কখনো নয়।
- Multiple RK entry থাকলে restore-এ যেকোনো non-revoked entry দিয়ে unwrap চেষ্টা; failure count/cooldown UI-only।

---

## 5. File encryption format

### 5.1 Binary envelope

```text
offset  size   field
0       8      magic  "LIFEOS1\x00"
8       1      envelopeVersion = 1
9       1      alg = 1 (AES-256-GCM)
10      1      keyIdLen (1..32)
11      n      keyId (utf8, e.g. "k1")
11+n    32     fileSalt (HKDF salt)
43+n    12     nonce
55+n    m      ciphertext
55+n+m  16     GCM tag
```

AAD (additional authenticated data) = `magic || envelopeVersion || alg || keyId || fileSalt || nonce || canonicalPath || formatVersion`

- `canonicalPath` bind করায় এক shard-এর ciphertext অন্য path-এ বসানো (swap attack) ধরা পড়বে।
- Header byte-ও authenticated → version downgrade attack প্রতিরোধ।

### 5.2 শুধু ciphertext-এ কী থাকে

| Remote-এ | Remote-এ নেই |
|---|---|
| ciphertext bytes | record id? (index-এর ভিতরে, তাই encrypted) |
| keyId + salt + nonce | module name? (path-এ আছে — generic) |
| (path-এ) module/shard id | record count / titles / dates |
| file size (approx) | media original filename (encrypted metadata-তে) |

> File size leak করে (কত data আছে)। Pad/obfuscate করা সম্ভব কিন্তু জটিল ও ব্যয়বহুল; **গ্রহণ করা limitation** হিসেবে document করা হলো। বড় media-তে size ইতিমধ্যে content থেকে অনুমেয়।

### 5.3 Manifest encryption

`manifest.json` plaintext (শুধু structural)। কিন্তু manifest-এর sensitive অংশ (record counts?) leak করে — গ্রহণযোগ্য। **কোনো user content manifest-এ নেই** (Doc 03 §3.1)।

বিকল্প (ভবিষ্যৎ): `manifest.json` কে শুধু pointer রেখে বাকি encrypted `manifest.enc` — restore flow-এ বেশি step লাগে। প্রথম version-এ plaintext manifest।

---

## 6. Encryption metadata (`manifest.encryption`)

```json
{
  "alg": "AES-256-GCM",
  "envelopeVersion": 1,
  "kdf": "argon2id",
  "kdfProfileId": "argon2id-64m-t3-p4",
  "kdfParams": { "m": 65536, "t": 3, "p": 4, "saltB64": "…" },
  "kdfParamsPinned": true,
  "keyId": "k1",
  "keyring": {
    "k1": {
      "wrap": "aes-256-gcm",
      "wrappedBy": "passphrase",
      "nonceB64": "…",
      "wrappedKeyB64": "…",
      "createdAt": "2026-11-12T09:00:00Z",
      "checkB64": "…"
    },
    "k1r": {
      "wrap": "aes-256-gcm",
      "wrappedBy": "recovery-key",
      "nonceB64": "…",
      "wrappedKeyB64": "…",
      "createdAt": "2026-11-12T09:00:00Z"
    }
  },
  "keyCheck": "sha256(mk || 'lifeos-keycheck')[0..8]"
}
```

- `keyCheck` দিয়ে ভুল key দ্রুত ধরা (GCM tag fail-এর আগেই), কিন্তু এটি attack surface বাড়ায় না (8 byte হ্যাশ, brute force এখনো KDF-এ আটকে)।
- `keyring`-এ একাধিক `keyId` থাকতে পারে (rotation)।
- `kdfProfileId` + `kdfParams` + `kdfParamsPinned` একসাথে verify হয়; কোনোটা absent/mismatch ⇒ `kdf_profile_mismatch`, কোনো fallback নয়।
- **Old backup compatibility:** পুরনো manifest-এ `kdfProfileId` না থাকলে শুধু `kdfParams` authoritative (legacy path); restore সেই exact params ব্যবহার করে, "সুবিধাজনক" নতুন profile-এ switch করে না। নতুন backup সবসময় profile id সহ।
- `saltB64` per-backup; একই passphrase ভিন্ন backup-এ ভিন্ন KEK দেয়।

---

## 7. Wrong password / wrong key behavior

| Situation | Behavior |
|---|---|
| Passphrase ভুল | `keyCheck` mismatch → **তৎক্ষণাৎ reject**, কোনো decrypt attempt নয় |
| Passphrase সঠিক কিন্তু keyring corrupt | GCM unwrap fail → `encryption_key_invalid` |
| সঠিক key, shard corrupt | GCM tag fail → `integrity_failed` (শুধু ওই shard re-download) |
| সঠিক key, ভিন্ন backup chain | `backupId`/keyring mismatch → `wrong-backup-key` |
| 5 বার ভুল passphrase | 30 s cooldown (UI), কোনো lockout/wipe নয় (data-safety) |
| Decrypt আংশিক | **কিছুই apply হয় না** — পুরো shard buffer verify |

**কখনো:** ভুল key-তে "আংশিক restore" নয়, "নতুন empty backup" নয়, "key reset" নয় (local data intact থাকবে, শুধু sync paused)।

### 7.1 KDF memory allocation failure (fail-closed)

| Situation | Required behavior |
|---|---|
| Argon2id m=64 MiB allocate fail (low RAM) | **abort** with `kdf_memory_unavailable`; render setup/restore guidance |
| User chooses lower profile | explicit confirmation + warning; **নতুন** backup-এ profile pinned |
| Restore-এ pinned profile allocate fail | abort; "close other apps / retry"; **কখনো** silent lower-memory derive নয় |
| Retry after failure | same pinned params দিয়েই; partial key/state persist নয় |
| Passphrase entry | failure-এর পরে field clear; retry cooldown |
| Keystore convenience path | MK unwrap fail করলে passphrase path; KDF bypass নয় |

Rationale: silent downgrade attacker-এর offline guessing cost কমিয়ে দেয় এবং একই backup দুই device-এ ভিন্ন key derive করার ঝুঁকি তৈরি করে। তাই allocation failure = hard error, retryable, কিন্তু parameters অপরিবর্তিত।

- `kdf_memory_unavailable` UI-তে actionable: background app বন্ধ, device restart, অথবা (setup-এ) explicit low-memory profile selection — কিন্তু restore-এ pinned profile ছাড়া কোনো path নেই।
- কোনো automatic "try m=32 then m=16" loop নেই।

---

## 8. Key storage on device

| Item | Storage | Backup to Android cloud? |
|---|---|---|
| MK (Keystore-wrapped) | `flutter_secure_storage` (Android Keystore/EncryptedSharedPreferences) | ❌ (Keystore key device-bound) |
| Passphrase-derived KEK | কখনো persist নয় (memory only, zeroize after use) | ❌ |
| MK (passphrase-wrapped) | `sync_metadata` বা secure storage-এ wrapped blob | ⚠️ wrapped, তাই leak হলেও passphrase দরকার |
| Recovery key | **শুধু user** | ❌ |
| GitHub token | secure storage | ❌ |
| deviceId | `sync_devices` + secure storage | ⚠️ non-secret |

> `flutter_secure_storage` বর্তমানে dependency নয় (audit)। Phase 6-এ যোগ হবে; design-এ fallback হিসেবে `EncryptedSharedPreferences` + Keystore সরাসরি ব্যবহার বিবেচ্য।

### 8.2 Android OS backup boundary (Correction 4)

`android:allowBackup` manifest-এ **অনুপস্থিত** ⇒ platform default `true`; কোনো `fullBackupContent`/`dataExtractionRules` নেই (Doc 01 §8.1)। তাই Android Auto Backup/D2D transfer app-private Hive, prefs, ছোট media নিতে পারে — **আমাদের GitHub E2E encryption এই path cover করে না**।

Design boundary:

| Data | OS backup-এ যাওয়া উচিত? | কারণ |
|---|---|---|
| `sync_metadata` (wrapped MK + deviceId + tombstones) | ❌ | stale generation/device state বহন করে; OS restore untrusted source |
| `sync_journal`, `sync_queue` | ❌ | interrupted state অন্য device-এ অর্থহীন |
| Raw Hive user boxes | ❌ | plaintext personal data; GitHub backup-ই একমাত্র encrypted path |
| Media | ❌ | quota + plaintext |
| App-lock PIN hash / vault PIN | ❌ | weak auth material |
| Non-sensitive UI preference (theme) | ⚠️ optional | allowlist করা যায়, কিন্তু default-deny নিরাপদ |

Recommendation (future config task, এই phase-এ পরিবর্তন নয়): `android:allowBackup="false"` **অথবা** default-deny `dataExtractionRules` + `fullBackupContent`। OS-restored `sync_metadata` কে **untrusted** ধরে startup reconciliation gate (Doc 04 Flow 16) বাধ্যতামূলক; OS restore কখনো "verified backup" নয়।

- Keystore-wrapped MK device-bound, তাই OS restore-এর পরে decrypt হবে না — প্রত্যাশিত; passphrase/RK-ই আসল recovery path।
- User-কে setup-এ স্পষ্ট: "GitHub backup configure না করলে device হারালে OS restore-এর উপর ভরসা করবেন না।"

### 8.1 Zeroization

Dart-এ guaranteed memory zeroize সম্ভব নয় (GC, immutable String)। তাই:
- Passphrase `String` হিসেবে দীর্ঘকাল রাখা হবে না; `Uint8List` ব্যবহার, ব্যবহারের পরে overwrite চেষ্টা।
- Key material কখনো `toString()`, log, crash report, analytics-এ যাবে না।
- **Honest limitation:** Dart runtime-এ memory forensic protection সম্পূর্ণ নয়।

---

## 9. Key rotation

Trigger:
- Passphrase পরিবর্তন
- Suspected key compromise
- প্রতি 24 মাসে scheduled (optional)
- Recovery key re-issue

Process (zero-downtime):
```text
1. generate MK2 (new keyId k2)
2. manifest.keyring[k2] = wrap_kek2(MK2) + wrap_rk(MK2)
3. new writes → k2 (immediate)
4. old shards remain k1 → lazy re-encrypt on next touch
5. background job: re-encrypt k1 shards → k2, one shard per commit
6. when no k1 refs remain → remove k1 from keyring (তবে পুরনো Git history-তে k1 ciphertext থাকবে)
7. old MK1 শুধু history decrypt-এর জন্য রাখা যায় (optional)
```

| Risk | Mitigation |
|---|---|
| Rotation মাঝপথে crash | উভয় keyId keyring-এ বৈধ; resume |
| Reader পুরনো app | `minReaderVersion` বাড়ানো, পুরনো app blocked |
| Git history-তে পুরনো ciphertext | key compromise হলে rotation যথেষ্ট **নয়** — নতুন repo/backupId দরকার (documented) |

### 9.1 Rotation safety

- Rotation শুরু হওয়ার **আগে** নতুন keyring entry fully written + verify (unwrap test) — তারপর new writes।
- `keyId` manifest-এ pinned; reader দুই keyId জানে, তাই crash-এ mixed state পড়া যায়।
- Re-encrypt job per-shard commit; crash হলে resume; কোনো shard "half re-encrypted" নয় (temp + atomic rename + hash verify)।
- Rotation-এর সময় `minReaderVersion` bump শুধু তখনই যখন পুরনো reader নতুন shard পড়তে পারে না।
- MK rotation-এ **wrapped MK (passphrase + RK) উভয়ই** নতুন keyId-তে re-wrap; শুধু একটি wrap করলে অন্য path dead হয়ে যাবে।
- Rotation চলাকালীন backup নিলে pinned `kdfProfileId`/params অপরিবর্তিত; শুধু MK/keyId বদলায়।
- Compromise-এ rotation একা যথেষ্ট নয়: পুরনো ciphertext Git history-তে immutable; নতুন `backupId`/repo + key change ছাড়া "erase" guarantee নেই।

---

## 10. New device restore (encrypted backup)

```mermaid
sequenceDiagram
  participant N as New Device
  participant U as User
  participant GH as GitHub
  participant K as Keyring

  N->>GH: GET manifest.json (public)
  N->>N: read encryption.kdfParams + keyring
  U->>N: enter passphrase OR recovery key
  N->>N: Argon2id(passphrase, salt) → KEK
  N->>K: unwrap MK (GCM tag verify)
  alt unwrap fail
    N-->>U: "wrong passphrase or key" (no writes)
  else success
    N->>N: keyCheck verify
    N->>GH: GET + decrypt indexes/shards (Doc 04 Flow 13)
    N->>N: stage → preview → apply
  end
```

Two paths:
- **Passphrase path:** Argon2id (slow ~1–3 s on low-end, acceptable one-time)।
- **Recovery key path:** HKDF (fast) — RK sufficiently high-entropy।
- **নতুন device-এ local data থাকলে:** restore merge mode (Doc 09), silent overwrite নয়।

### 10.1 Lost device, no passphrase

- Recovery key থাকলে ✅ restore।
- শুধু passphrase মনে থাকলে ✅।
- দুটোই না থাকলে ❌ অসম্ভব — কোনো backdoor নেই, GitHub-এ RK নেই। UI-তে setup-এর সময় বারবার সতর্কতা।

---

## 11. Privacy — encryption-এর বাইরের স্তর

Encryption confidentiality দেয়, কিন্তু **ভুল data encrypt করা** ঠেকায় না। তাই privacy policy আলাদা:

### 11.1 Exclusion list (hard)

| Data | Box/field | Reason |
|---|---|---|
| Raw clipboard buffer ও history | `clipboard` box | Decision 3 |
| Clipboard monitoring state | `settings.last_clipboard_text` | Decision 3 |
| Precise location | `deen_settings.lat/lng` | Decision 3 (opt-in ছাড়া নয়) |
| Location name | `deen_settings.location_name` | inference risk |
| Vault PIN | `note_meta._vault.pin` | weak hash (D10) |
| App-lock PIN hash | native prefs | device-local auth |
| AI API keys | `String.fromEnvironment`, `googleai.key` | secret |
| Device telemetry | `EventStore` SQLite | device-local |
| Public content cache | `content_data`, `content_meta` | re-downloadable, huge |
| Unprocessed inbox items | `inbox` where `processed != true` | Decision 3 |

### 11.2 Opt-in list (default off)

| Data | Flag | Note |
|---|---|---|
| `learned_fixes` | `syncOptionalModules.learnedFixes` | device-specific AI memory |
| `nova_history` | `syncOptionalModules.novaHistory` | calculator history |
| `qr_history` | `syncOptionalModules.qrHistory` | open question Q-F1 |
| `lat/lng` | `syncPrivate.location` | per-restore confirmation |

### 11.3 Runtime prevention (তিন স্তর, Doc 03 §10)

1. **Allowlist serializer** — নতুন field default-এ বাদ।
2. **Forbidden-key guard** — `pin`, `password`, `secret`, `token`, `apiKey`, `lat`, `lng` pattern → abort।
3. **Golden tests** — প্রতি module-এর sample payload snapshot; forbidden key থাকলে CI fail।

### 11.4 Logs / telemetry

- Structured log শুধু counts/timings/`generation`/hash-prefix।
- Hash-prefix-ও log করা যাবে না যদি সেটা content guess করতে দেয় (low entropy content, যেমন `amount=500`)। তাই শুধু `recordCount`, `shardId`।
- কোনো third-party analytics/crash SDK নেই (audit); যোগ করা হলে privacy review বাধ্যতামূলক।

### 11.5 Public repo metadata leaks (গ্রহণযোগ্য)

| Leak | Impact | Mitigation |
|---|---|---|
| Activity timing | pattern (কখন লিখছে) | commit time obfuscation সম্ভব নয়; গ্রহণ |
| Data volume | কত ডেটা | shard padding (future) |
| Module names | কোন module ব্যবহার করে | generic names |
| Record count (manifest) | scale | দরকার (restore planning); গ্রহণ |
| Device count | কত device | `devices/` optional |

---

## 12. Crypto library plan (future dependency, not installed)

| Need | Options | Note |
|---|---|---|
| AES-GCM | `cryptography` (pure Dart + platform), `pointycastle` | `cryptography` API সহজ, AES-GCM সমর্থিত |
| Argon2id | `cryptography` (Argon2id আছে), `argon2` FFI | low-end-এ 64 MiB memory ~1–3 s; acceptable one-time |
| Secure storage | `flutter_secure_storage` | Keystore-backed |
| Keystore direct | platform channel (Kotlin) | বেশি control, বেশি কাজ |

**Sizing note:** Argon2id m=64 MiB low-end (2 GB RAM) device-এ allocation fail করতে পারে। **Silent downgrade নয়** — profile manifest-এ pinned, failure-এ `kdf_memory_unavailable` (hard error)। Setup-এ recommended profile মাপা হয়, user explicit-ভাবে কম profile বেছে নিলে warning + pinned। বিস্তারিত §3.1 ও §7.1।

> **Breaking risk:** Argon2 params manifest-এ pinned; ভবিষ্যতে বাড়ালে পুরনো backup-এর exact params অনুযায়ীই derive করতে হবে; profile id mismatch = abort।

---

## 13. Integrity verification chain

```text
1. transport sha256 (GitHub blob sha)     → bytes ঠিক আছে?
2. file envelope GCM tag                  → decrypt সঠিক + tamper নেই
3. AAD path binding                       → shard swap নেই
4. plaintext sha256 == envelope.hash      → logical record অপরিবর্তিত
5. manifest shard sha256 == computed      → manifest সত্য বলে
6. record count == index count            → completeness
7. keyCheck                               → সঠিক key
```

কোনো ধাপ fail → apply বন্ধ, `integrity_failed`, local untouched।

---

## 14. Honest limitations (যা guarantee করা যায় না)

| Guarantee | Achievable? | Why |
|---|---|---|
| Public repo-তে plaintext নেই | ✅ | mandatory encryption gate |
| GitHub compromise-এ data গোপন | ✅ | E2E key off-platform |
| Passphrase ছাড়া decrypt | ❌ | by design |
| Passphrase + RK দুটো হারালে recover | ❌ | no backdoor |
| Local device-এ plaintext নেই | ❌ | app চালাতে local plaintext লাগে |
| Memory-তে key কখনো ছিল না | ❌ | runtime limitation |
| File size/metadata গোপন | ❌ | GitHub tree visible |
| Git history থেকে পুরনো ciphertext মুছে ফেলা | ❌ | immutable history; rotation alone insufficient |
| Supply-chain attack সম্পূর্ণ প্রতিরোধ | ❌ | minimized deps only |
| Public wrapped-key metadata থেকে offline guessing প্রতিরোধ | ⚠️ partial | Argon2id cost-এর উপর নির্ভর; low-memory profile দুর্বল |
| OS backup (Android) থেকে plaintext সুরক্ষা | ⚠️ conditional | `allowBackup` policy এখনো প্রয়োগ হয়নি (Doc 01 §8.1) |
| KDF params device-ভেদে ভিন্ন হওয়া | ✅ prevented | manifest-pinned profile + fail-closed |

---

## 15. Setup UX (design intent)

```text
[Cloud & Backup] → GitHub Sync
  1. Connect GitHub (OAuth device flow)
  2. Choose repository (private recommended)
  3. Set backup passphrase  (strength meter, min 12 chars)
  4. Show recovery key ONCE  → "print/save offline" checkbox (required)
  5. First backup preview (counts, size, modules) → Start
  6. Verify: "restore test" optional prompt (recommended)
```

- Passphrase কখনো "hint" আকারে সংরক্ষিত নয়।
- Recovery key না নিয়ে এগোনো যাবে না (checkbox + confirm)।
- Setup-এ "আমি আমার passphrase ও recovery key হারালে data ফেরানো যাবে না" স্পষ্ট।

---

## 16. Acceptance criteria

- [x] AEAD (AES-256-GCM) + per-file subkey
- [x] Per-user key, recovery key, KDF (Argon2id), key storage
- [x] Key rotation ও backup compatibility
- [x] Wrong password behavior (fail-closed)
- [x] Lost device recovery path
- [x] Encryption metadata + integrity chain
- [x] Recovery key কখনো upload নয়
- [x] GitHub auth / encryption / identity / recovery আলাদা
- [x] Privacy exclusion + runtime guards
- [x] KDF profiles manifest-pinned; no silent RAM-based downgrade (Correction 6)
- [x] KDF allocation failure fail-closed; old backup params preserved
- [x] Offline passphrase-guessing threat documented
- [x] RK + wrapped MK lifecycle (rotation, re-issue, revoke)
- [x] Android OS backup boundary + untrusted-restore stance (Correction 4)
- [x] Honest limitations
- [ ] বাস্তবায়ন — Phase 7 (crypto), Phase 6 (auth), Phase 16 (audit)
