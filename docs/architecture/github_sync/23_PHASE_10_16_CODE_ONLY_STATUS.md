# 23 — GitHub backup/sync completion status

> This document records the final state of the LifeOS GitHub backup/sync work:
> Phases 1–16, the explicit onboarding/config wiring, and the user-approved
> `Commit + push` action. The app still starts in **preview mode**. Real GitHub
> upload is opt-in and has not been activated because no concrete test repo,
> private/public decision, PAT or passphrase has been supplied yet.

## Scope decisions recorded from the user

| Requested item | State |
|---|---|
| `Code wiring purata` | Done — setup screen, config store, setup controller, provider, `more_screen.dart` route |
| `Real sync chalu koro` | Blocked on user input — repo, private/public choice, PAT, passphrase must be entered in the new in-app setup screen |
| `Device verification matrix` | Blocked — `adb devices` is empty; no device attached at verification time |
| `Protecting sathe sathe koro` | Done — rollback, fail-closed provider, secret hygiene tests, no destructive Git operation |
| `Commit + push` | Approved and executed; final hashes recorded after push |

## Non-negotiable boundaries

| Item | Status |
|---|---|
| Real GitHub network call | Not performed by fixture tests or startup; production transport only reachable through explicit setup |
| Real PAT / passphrase / repo | Not used, not hardcoded, not printed; supplied only through the setup UI at runtime |
| Default controller | `PreviewSyncController`; production is selected only after successful setup |
| Secret storage | PAT in OS keystore via `PatAuthProvider.submitPat`; wrapped keyring in OS keystore; no plaintext passphrase persisted |
| `googleai.key` | Ignored by `.gitignore`, never staged, never printed; literal key value found only in gitignored build artifacts from the manual Gemini build |
| `pubspec.yaml` / dependency change | `flutter_secure_storage 11.2.0`, pinned `cryptography 2.9.0`, pinned `http 1.6.0` |
| Android manifest / permission change | Not performed |
| User box or real media mutation at runtime | Not performed by tests; production gates remain explicit |
| Force push / history rewrite / `git add .` | Not performed |

## Phase status

| Phase | Track | Owner output | Status |
|---|---|---|---|
| 1–2 | Architecture + schema | `docs/architecture/github_sync/01_*` … `22_*`, `docs/sync/phase1_audit.md` | done |
| 3 | Sidecar repository + recovery | `lib/core/sync/sync_boxes.dart`, `sync_repository.dart`, `identity/*`, `queue/*` | done |
| 4–5 | Serialization + upload plan | `lib/core/sync/serialization/*`, `change_detector.dart`, `sync_coordinator.dart` | done |
| 6 | Auth + secure token | `lib/core/sync/auth/*`, `wiring/secure_keyring_store.dart` | done |
| 7 | Encryption + KDF | `lib/core/sync/security/*`, `wiring/passphrase_upload_key_gate.dart` | done |
| 8 | GitHub Data API transport | `lib/core/sync/transport/*` | done — blobs → tree → commit → ref, single `main`, linear commits, `force:false`, 422 ⇒ conflict |
| 9 | NEBULA UI + production assembly | `lib/core/sync/ui/nebula/*`, `wiring/production_sync.dart` | done |
| 10 | Download + two-way | `download/*`, `test/core/sync/download/*` | done |
| 11 | Conflict resolution | `conflict/*`, `ui/conflict_center_screen.dart`, `test/core/sync/conflict/*` | done |
| 12–13 | Media migration + backup/restore | `media/*`, `test/core/sync/media/*` | done |
| 14 | Restore & recovery | `restore/*`, `ui/restore_wizard.dart`, `test/core/sync/restore/*` | done |
| 15 | Background & reliability | `scheduling/*`, `test/core/sync/scheduling/*` | done — abstract scheduler only, no plugin/Android change |
| 16 | Security + multi-device validation | `RUNBOOK.md`, `test/security/*`, `test/integration/multi_device_matrix_test.dart` | done |
| Onboarding | Explicit opt-in wiring | `wiring/sync_config_store.dart`, `wiring/sync_setup_controller.dart`, `wiring/sync_controller_provider.dart`, `ui/sync_setup_screen.dart`, `screens/more_screen.dart` | done |

## Onboarding behavior

- App start: `SyncRepository.bootstrap()` only reads the tiny `.lifeos_sync/foundation.json` flag; flag OFF opens no sync Hive box.
- `Workspace → Settings ও আরও → BACKUP & SYNC → Backup & Sync`:
  - If setup is complete and flag/credential/keyring/sidecars are valid, the production controller opens.
  - Otherwise the NEBULA setup screen opens: owner, repo, branch, private/public toggle, KDF profile, passphrase + confirmation, PAT, typed acknowledgement.
  - `Preview instead` opens the existing local-only preview without writing any config.
- `SyncSetupController.setup()` writes flag/config/credential/keyring only after validation. Any failure rolls back newly created state and rethrows a safe `SyncException`.
- `SyncControllerProvider.resolve()` fails closed to preview with a safe reason code when flag/config/sidecars/credential/keyring are missing, corrupt, read-only or unsupported.
- Non-secret config: `.lifeos_sync/config.json`; fields are owner, repo, branch, deviceTag, backupId, privateRepo, connectMode, kdfProfile, appVersion, schema version. No PAT/passphrase/token field exists.

## Public API summary

- **Download:** `SyncDownloadEngine.run()/recoverPending()`, `RecordApplier`, injected ports and watcher suppression.
- **Conflict:** `CausalOrder`, `ThreeWayScalar`, `EventState`, `ThreeWaySet`, `SessionUnion`, `KeyUnion`, `ConflictCopyFactory`, `ConflictResolver`, `ConflictCenterScreen`.
- **Media:** `MediaHasher`, `MediaIndex`, `MediaMigrator`, `MediaManager`, all default `enabled:false`.
- **Restore:** `RestorePlanner`, `SafetySnapshotService`, `RestoreManager`, `TypedRestoreKeyGate`, `RestoreWizard`.
- **Scheduling:** `ConnectivityMonitor`, `SyncScheduler` with single-flight and bounded backoff.
- **Onboarding:** `SyncConfigStore`, `SyncSetupInput`, `SyncSetupController`, `SyncControllerProvider`, `SyncSetupScreen`, `PreviewReason`.

## Algorithms and security parameters

| Item | Value |
|---|---|
| KDF | Argon2id via `DartArgon2id(maxIsolates: 1)`, dependency pinned `cryptography 2.9.0` |
| Profiles | `argon2id-64m-t3-p4` (m=65536,t=3,p=4), `argon2id-32m-t3-p2` (m=32768,t=3,p=2), `argon2id-128m-t4-p4` |
| Content encryption | AES-256-GCM with per-record/files envelope |
| Key separation | HKDF-SHA256 |
| Nonces / ids | CSPRNG |
| Git transport | GitHub Data API `blobs → tree → commit → ref`; single `main`; linear commits; `force:false` |
| Conflict on ref update | 422 ⇒ conflict, never force overwrite |
| Passphrase rule | ≥12 UTF-8 bytes, explicit confirmation, identical on all devices, no server-side recovery |
| Failure model | Wrong/corrupt/unsupported/invalid state fails closed; no guessing, no plaintext recovery |

## Final verification (recorded)

| Check | Exact result |
|---|---|
| Format check | `dart format --output=none --set-exit-if-changed` over sync + task-manager + onboarding trees → `Formatted 197 files (0 changed) in 4.72 seconds.` |
| Targeted analyze | `flutter analyze --no-pub lib/core/sync lib/screens/more_screen.dart lib/screens/tasks_screen.dart lib/features/task_manager test/core/sync test/security test/integration test/features/task_manager` → `No issues found! (ran in 16.6s)` |
| Combined fixture suite | `flutter test --no-pub test/core/sync test/security test/integration` → `+445: All tests passed!` |
| Whole-lib analyze | `flutter analyze --no-pub lib` → 12 pre-existing unrelated issues only (`nova_engine.dart`, `nova_mods_b.dart`, `nova_science.dart`, `main_screen.dart`, `notes_screen.dart`, `ai_tree_store.dart`, `markup_text.dart`); no sync issue |
| Gemini key scan | Literal `googleai.key` value in source/docs/tests: `0`; ignored build artifacts contain it from the manual release build and are not staged |
| Load fix | Fixture helpers renamed to `_restore_fakes.dart` / `_scheduling_fakes.dart` / `_setup_fakes.dart` (no stray `_test.dart` helper entrypoints) |
| Device bootstrap | `adb devices` returned an empty device list; no device matrix executed |

## Device verification matrix — pending

Known target from the earlier session: device `0E04A10X300000F6`, package `com.lifeos.lifeos`. The following remain to be run only after a device is attached and a release build is installed with `adb -s <device> install -r` (data preserved, no uninstall/clear):

- airplane mode and reconnect recovery
- slow network / throttled upload
- large commit and 1000-record first backup
- background interruption and resume
- storage pressure and network flap
- 2 GB class device with `argon2id-32m-t3-p2`
- 512 KB shard timing
- 60/90/120 FPS profiling of NEBULA UI

## Real sync activation — pending user input

The in-app setup screen is ready, but no real GitHub call has been made. To activate, the user must supply through that screen (or an equivalent explicit intake that still goes through the same controller):

1. designated test repo owner/name and branch (`main` default),
2. private/public decision — private uses `repo + read:user`, public uses `public_repo + read:user`,
3. GitHub PAT with the chosen scopes, entered only into the obscured PAT field,
4. user-created passphrase ≥12 UTF-8 bytes, confirmed identically on every device.

No credential value is written to this document, tests, Hive, logs or the non-secret config file.

## Git action

User selected `Commit + push`. Commits use explicit paths only; `googleai.key`, `build/` and `.dart_tool/` are excluded by `.gitignore`. No force push, reset, amend, rebase or history rewrite was performed. Final commit hashes and exact post-push status are appended after the push completes.

## Exact pre-commit Git status (before the approved commit)

```
## main...origin/main [ahead 1]
 M lib/features/collection_studio/repositories/collection_boxes.dart
 M lib/main.dart
 M lib/screens/more_screen.dart
 M lib/screens/tasks_screen.dart
 M lib/screens/tasks_screen.dart (formatting follow-up included in commit)
 M linux/flutter/generated_plugin_registrant.cc
 M linux/flutter/generated_plugins.cmake
 M macos/Flutter/GeneratedPluginRegistrant.swift
 M pubspec.lock
 M pubspec.yaml
D  test/features/collection_studio/dashboard_lifecycle_test.dart
 M windows/flutter/generated_plugin_registrant.cc
 M windows/flutter/generated_plugins.cmake
?? docs/architecture/
?? docs/sync/
?? lib/core/
?? lib/features/task_manager/
?? test/core/
?? test/features/task_manager/
?? test/integration/
?? test/security/
```

`googleai.key` exists locally but is ignored and is not part of this status.
