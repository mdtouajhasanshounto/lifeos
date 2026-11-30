# Phase 7 — Security decisions & dependency rationale

Status: implementation decisions locked before code. Scope: encryption/key management only; no GitHub transport, no UI.

## 1. Dependency decision

`cryptography` **2.9.0** is approved and added as an exact pin (`cryptography: 2.9.0`) for reproducible crypto behavior.

**Verified before adding (2026-11-29):**

| Check | Result |
|---|---|
| pub.dev latest | 2.9.0 (published 2025-11-21) |
| SDK constraint | `>=3.3.0 <4.0.0` — compatible with project SDK `^3.13.3` (local Dart 3.13.7, Flutter 3.47.9) |
| AES-256-GCM | `AesGcm.with256bits()`; `encrypt/decrypt` accept 12-byte nonce and `aad`; tag = 16 bytes |
| Argon2id | `DartArgon2id(parallelism, memory, iterations, hashLength, maxIsolates: 1)`; RFC 9106 / version 0x13. One isolate keeps peak memory predictable; output is identical to the multi-isolate factory. |
| HKDF-SHA256 | `Hkdf(hmac: Hmac(Sha256()), outputLength: 32)`; salt passed as `nonce`, context as `info` |
| CSPRNG | `Random.secure()` / package `SecureRandom`; no home-grown RNG |

No FFI/Kotlin plugin or Android config change is required by this dependency (pure-Dart implementations are used). Rationale: one audited, maintained package covers all primitives instead of mixing three sources; AES-256-GCM is hardware-accelerated on Android and standard; Argon2id is memory-hard; HKDF isolates per-file keys. `pointycastle`/`argon2` FFI were rejected as unnecessary second crypto stacks.

## 2. Passphrase UX decisions (user-approved)

- User-created; minimum **12 UTF-8 bytes**; confirmation required; mismatch or short input is rejected before any KDF/wrap.
- The same passphrase works on every device; no device-bound salt other than the per-backup `saltB64`.
- Plaintext passphrase is never persisted, logged, serialized into `toString()`, or sent to a server. There is no server-side recovery.
- Rotation is safe: passphrase change keeps the MK and re-wraps; MK rotation writes both passphrase and Recovery Key wraps before new writes; old keyIds stay readable for lazy re-encryption.

## 3. Cryptographic choices and pinned settings

| Item | Decision |
|---|---|
| MK/KEK/subkeys | 32 random bytes each; CSPRNG only |
| Passphrase KDF | Argon2id, 32-byte output; salt 32 random bytes per backup |
| Profiles | `argon2id-64m-t3-p4` (m=65536 KiB, t=3, p=4, default ≥3 GB); `argon2id-32m-t3-p2` (m=32768 KiB, t=3, p=2, 2 GB class, explicit user choice); `argon2id-128m-t4-p4` (m=131072 KiB, t=4, p=4, future/high-memory) |
| Legacy restore | `argon2id-legacy`: exact per-entry `kdfParams` from the old manifest; never upgraded on read. A stale per-entry profile label is ignored in legacy mode so an older wrap stays readable. |
| Pinning | `kdfProfileId` + exact `kdfParams` + `kdfParamsPinned: true` on new backups; absent/profile mismatch ⇒ `kdf_profile_mismatch`. No silent downgrade or automatic retry with lower `m`. |
| Memory failure | Pre-flight allocation probe plus mapping of allocation errors to `kdf_memory_unavailable`; parameters never change. |
| Per-file key | HKDF-SHA256(ikm=MK, salt=new 32 B `fileSalt`, info=`lifeos-file-v1` ‖ path ‖ formatVersion), 32-byte output |
| File encryption | AES-256-GCM, 12-byte random nonce per encryption, 16-byte tag, new salt+nonce on every re-encrypt |
| File AAD | `magic ‖ version ‖ alg ‖ keyIdLen ‖ keyId ‖ fileSalt ‖ nonce ‖ pathLen(4 LE) ‖ canonicalPath ‖ formatVersion(4 LE)`. Length prefixes are added here to make Doc 07 §5.1 unambiguous. |
| MK wrapping | AES-256-GCM over 32-byte MK; 12-byte random nonce; ciphertext and 16-byte tag stored as `wrappedKeyB64`/`tagB64`. AAD = canonical JSON of `{v, alg, keyId, wrappedBy, backupId, kdfProfileId, kdfParams}` using each entry's own KDF snapshot so rotation cannot invalidate other entries. |
| Fast wrong-key checks | `keyCheck = sha256(MK ‖ 'lifeos-keycheck')[0..8]` and `wrapCheck = sha256(KEK ‖ 'lifeos-wrapcheck')[0..8]`. Both are 8-byte public hashes; offline guessing cost remains the KDF. |
| Recovery Key | 32 random bytes → unpadded RFC 4648 Base32 (52 chars) + 4-char checksum, shown in 4-char groups. Only the wrapped MK blob is stored; raw RK is never uploaded. |

`wrapCheck` extends the Doc 06 manifest so a wrong passphrase is rejected before any GCM unwrap; authentication of the wrap itself still uses GCM.

## 4. Fail-closed behavior

Wrong passphrase, wrong RK, corrupt wrap, corrupt shard, unsupported envelope/alg/profile, AAD path mismatch, and KDF allocation failure all throw typed `SyncException` codes and return no plaintext. No partial restore, no empty-backup fallback, no key reset, and no local Hive write.

## 5. Verification status

- Package/algorithm compatibility: **verified** (table above).
- KDF vector: locked with the real pinned profile in `test/core/sync/security/kdf_vector_test.dart`.
  - `argon2id-64m-t3-p4`, password `correct horse battery staple`, salt bytes `0..31`, hash length 32 B.
  - KEK (hex): `0b220637b2f1ea0425e3c3e4ea5c5c14fd91b0f26b5726839a04f2e387f75f73`.
  - Measured desktop timing (Windows, Dart 3.13.7, single isolate): **2351 ms**. This is a desktop reference only, not a device acceptance result.
- Unit tests: 53 Phase 7 tests pass; full `test/core/sync` suite passes (221 tests). Format and analyzer are clean.
- Device verification (low-RAM 2 GB Android profile, 512 KB shard timing): **pending** — production approval for `argon2id-32m-t3-p2` remains blocked until an actual device run is recorded.
- Known limitation: Dart cannot guarantee memory zeroization because of GC and immutable `String`; best-effort byte overwrites are used, but memory-forensic resistance is not claimed.
- Known limitation: GitHub repository metadata (size, timing, module names) is outside the encrypted envelope.
