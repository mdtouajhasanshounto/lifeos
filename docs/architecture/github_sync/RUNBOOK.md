# GitHub Sync — Operations Runbook (Phases 14–16)

> Scope: flag-off, fixture-only implementation. This runbook describes the
> procedures the shipped code supports. It does not authorize real GitHub,
> device, or production-data operations during development.

## 0. Guardrails

- Feature flags stay off until a separate, explicitly approved rollout.
- Never place tokens, passphrases, recovery keys, or canonical record bodies in
  logs, journal records, exceptions, or issue text.
- Restore is metadata-planned and snapshot-guarded. No apply occurs before a
  verified encrypted safety snapshot and a persisted journal intent.
- Replace/mirror mode requires the typed phrase `RESTORE` plus an acknowledged
  preview. A wrong phrase causes zero writes.
- All drills use temporary Hive boxes and in-memory fakes. No real device,
  GitHub repository, or user profile is involved.

## 1. Preconditions before any restore

1. Confirm the backup manifest is compatible (`formatVersion` and
   `minReaderVersion`).
2. Review the preview: module scope, insert/update/conflict counts, local-only
   records, mirror deletes, media bytes, and snapshot-size estimate.
3. Confirm free-space guard. If the estimate cannot be accommodated, switch to
   selective mode and re-preview.
4. Confirm the safety snapshot was encrypted and verified. If verification
   fails, abort — do not apply.
5. For Replace: require the typed `RESTORE` phrase and checkbox acknowledgement.

## 2. Apply pipeline and journal phases

| Phase | Meaning | On interruption |
|---|---|---|
| `prepared` | Snapshot verified, journal intent persisted | Startup recovery rolls back from snapshot |
| `applying` | One module is being staged | Failed module is reverted; successful modules remain |
| `verifying` | Per-module counts/hashes checked | Non-terminal state triggers rollback on next start |
| `done` | Commit recorded, snapshot retained | No automatic action |
| `failed` | Apply failed after partial work | Manual review; snapshot retained |
| `rolled_back` | Snapshot restored, journal closed | No automatic action |

Journal records contain only ids, hashes, counts, mode, phase, timestamps, and
the encrypted snapshot artifact. They never contain record bodies or key
material.

## 3. Rollback procedure

### 3.1 Automatic startup rollback

1. Open the app with sync disabled.
2. The scheduler/restore recovery path reads the journal.
3. If the phase is not `done` or `rolled_back`, the encrypted snapshot is
   verified and restored.
4. The journal is marked `rolled_back` only after restoration succeeds.
5. If snapshot verification fails, recovery reports
   `manual_intervention_required` and performs no delete.

### 3.2 Manual rollback after `done`

1. Stop all sync cycles (flag off, no scheduler ticks).
2. Identify the snapshot id from the restore report.
3. Run the fixture rollback helper with the same key hierarchy; never paste key
   material into a terminal transcript.
4. Verify restored counts and hashes against the snapshot manifest.
5. Keep the snapshot for the retention window (14 days or until the next
   successful restore), then archive or delete per data policy.

### 3.3 Rollback failure

- Do **not** delete any data.
- Preserve the snapshot artifact and journal report.
- Escalate with snapshot id, plan hash, phase, and error code only.

## 4. Missing media drill

1. Build a fixture manifest with a media ref whose bytes are absent.
2. Preview and apply a merge restore.
3. Confirm data modules commit and the report lists the missing content hash.
4. Confirm the pending media list is persisted for a later retry.
5. Never treat missing media as a reason to delete data.

## 5. Scheduling reliability drill

1. Inject an online snapshot and a healthy device guard, then call the app-open
   cycle. Exactly one cycle must run.
2. Call the cycle port concurrently; single-flight must collapse duplicates.
3. Inject one failure and confirm bounded exponential backoff (base × 2ⁿ,
   capped). No real wall-clock delay is used in fixtures.
4. Inject offline, low battery, or low storage and confirm the cycle is skipped
   with a stable error code before the port is called.
5. Simulate an OS kill by persisting `cycleInProgress = true`, then call
   `resumeAfterRestart()`. A fresh cycle must run.

## 6. Security invariant drill

1. Feed a wrong `RESTORE` phrase to Replace mode; assert zero target writes.
2. Feed a corrupted snapshot; assert `snapshot_verification_failed` and zero
   writes.
3. Serialize plans, journals, results, and exceptions; assert no key material,
   passphrase, or canonical record body appears.
4. Verify module expansion: selecting `notes` or `tasks` always includes their
   dependent modules before apply.

## 7. Incident response

1. **Contain** — turn sync flags off; stop scheduler ticks.
2. **Preserve** — export journal report, snapshot manifest, plan hash, phase,
   error code, and timestamps. Do not export decrypted snapshots.
3. **Classify** — wrong key (no writes), snapshot failure (no writes), partial
   apply (per-module rollback), or verification mismatch (manual review).
4. **Recover** — use automatic rollback for non-terminal journals; use manual
   rollback only after verification succeeds.
5. **Communicate** — share only safe metadata. Never include secrets or user
   content in tickets, chat, or commit messages.
6. **Postmortem** — add a fixture that reproduces the sequence before changing
   code. Re-run the owned-file analyzer and targeted tests.

## 8. Fixture-only test matrix

Three simulated devices A/B/C exchange metadata-only manifests. Cycles are
replayed for ten iterations; canonical hashes must remain stable. No hardware,
network, GitHub account, or real Hive profile is used.

## 9. Approval checklist

- [ ] Flags remain off in shipped build.
- [ ] Typed `RESTORE` gate verified with a negative test.
- [ ] Snapshot verified before first write.
- [ ] Journal present before apply and after each module.
- [ ] Per-module rollback verified.
- [ ] Missing-media report verified.
- [ ] Backoff and app-open cycle verified with injected clock.
- [ ] No secrets in logs, `toString`, exceptions, or tickets.
- [ ] Targeted `flutter analyze --no-pub` passes for owned files.
