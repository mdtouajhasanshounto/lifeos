/// Phase 3 — sync foundation status primitives.
///
/// Pure Dart, no I/O. These types are shared by the sidecar repository,
/// the bounded local queue, and the startup journal recovery.
library;

/// Per-record sync lifecycle.
///
/// Phase 3 never sets [synced] or [uploading] on its own; those are reserved
/// for the upload phases. [notSynced] is used for records whose content hash
/// cannot be computed safely yet (typed Hive models, Phase 5 serialization).
enum SyncState { notSynced, dirty, queued, uploading, synced, conflict, error }

/// Wire name for [SyncState] (stored in maps, never the enum index).
String syncStateToWire(SyncState state) => switch (state) {
  SyncState.notSynced => 'not_synced',
  SyncState.dirty => 'dirty',
  SyncState.queued => 'queued',
  SyncState.uploading => 'uploading',
  SyncState.synced => 'synced',
  SyncState.conflict => 'conflict',
  SyncState.error => 'error',
};

/// Parses a wire name; unknown values return `null` (caller decides how to
/// fail safely) — never silently mapped to a default state.
SyncState? syncStateFromWire(String? value) {
  return switch (value) {
    'not_synced' => SyncState.notSynced,
    'dirty' => SyncState.dirty,
    'queued' => SyncState.queued,
    'uploading' => SyncState.uploading,
    'synced' => SyncState.synced,
    'conflict' => SyncState.conflict,
    'error' => SyncState.error,
    _ => null,
  };
}

/// Allowed Phase 3 transitions. `error` is reachable from everywhere.
const Map<SyncState, Set<SyncState>> kSyncStateTransitions = {
  SyncState.notSynced: {SyncState.dirty, SyncState.error},
  SyncState.dirty: {SyncState.queued, SyncState.error},
  SyncState.queued: {SyncState.dirty, SyncState.uploading, SyncState.error},
  SyncState.uploading: {SyncState.synced, SyncState.dirty, SyncState.error},
  SyncState.synced: {SyncState.dirty, SyncState.error},
  SyncState.conflict: {SyncState.dirty, SyncState.error},
  SyncState.error: {SyncState.dirty, SyncState.queued, SyncState.error},
};

bool canTransitionSyncState(SyncState from, SyncState to) {
  if (from == to) return true;
  return kSyncStateTransitions[from]?.contains(to) ?? false;
}

/// Journal lifecycle. Terminal states can never be replayed.
enum JournalState { intent, prepared, applied, committed, aborted, failed }

/// What a journal entry targets.
///
/// Phase 3 only ever wrote [sidecar]. Phase 4 adds user-box record remaps,
/// split by value shape so a typed Hive model is never faked into JSON.
enum JournalTargetKind {
  sidecar('sidecar'),
  map('user'),
  model('model');

  const JournalTargetKind(this.wire);

  final String wire;

  static JournalTargetKind fromWire(String? value) => switch (value) {
    'user' => JournalTargetKind.map,
    'model' => JournalTargetKind.model,
    _ => JournalTargetKind.sidecar,
  };
}

String journalStateToWire(JournalState state) => switch (state) {
  JournalState.intent => 'intent',
  JournalState.prepared => 'prepared',
  JournalState.applied => 'applied',
  JournalState.committed => 'committed',
  JournalState.aborted => 'aborted',
  JournalState.failed => 'failed',
};

JournalState? journalStateFromWire(String? value) {
  return switch (value) {
    'intent' => JournalState.intent,
    'prepared' => JournalState.prepared,
    'applied' => JournalState.applied,
    'committed' => JournalState.committed,
    'aborted' => JournalState.aborted,
    'failed' => JournalState.failed,
    _ => null,
  };
}

bool isTerminalJournalState(JournalState state) =>
    state == JournalState.committed ||
    state == JournalState.aborted ||
    state == JournalState.failed;

/// Queue lifecycle.
enum QueueState { pending, processing, retry, failed, completed, cancelled }

String queueStateToWire(QueueState state) => switch (state) {
  QueueState.pending => 'pending',
  QueueState.processing => 'processing',
  QueueState.retry => 'retry',
  QueueState.failed => 'failed',
  QueueState.completed => 'completed',
  QueueState.cancelled => 'cancelled',
};

QueueState? queueStateFromWire(String? value) {
  return switch (value) {
    'pending' => QueueState.pending,
    'processing' => QueueState.processing,
    'retry' => QueueState.retry,
    'failed' => QueueState.failed,
    'completed' => QueueState.completed,
    'cancelled' => QueueState.cancelled,
    _ => null,
  };
}

/// States that still occupy the bounded queue.
const Set<QueueState> kActiveQueueStates = {
  QueueState.pending,
  QueueState.processing,
  QueueState.retry,
};

bool isActiveQueueState(QueueState state) => kActiveQueueStates.contains(state);

/// Stable error codes (UI/telemetry-facing in later phases).
abstract final class SyncErrorCodes {
  static const String notInitialized = 'sync_not_initialized';
  static const String schemaIncompatible = 'schema_incompatible';
  static const String staleMetadata = 'stale_metadata';
  static const String metadataMissing = 'metadata_missing';
  static const String unsupportedValue = 'unsupported_value';
  static const String payloadTooLarge = 'payload_too_large';
  static const String queueFull = 'queue_full';
  static const String invalidState = 'invalid_state';
  static const String unknownJob = 'unknown_job';
  static const String unsupportedJobType = 'unsupported_job_type';
  static const String partialWrite = 'partial_write';
  static const String corruptRecord = 'corrupt_record';
  static const String forbiddenTarget = 'forbidden_target';
  static const String identityConflict = 'identity_conflict';

  // Phase 4 — reconciliation guards.
  static const String confirmationRequired = 'confirmation_required';
  static const String snapshotRequired = 'snapshot_required';
  static const String snapshotVerificationFailed =
      'snapshot_verification_failed';
  static const String reconcileInProgress = 'reconcile_in_progress';
  static const String planMismatch = 'plan_mismatch';
  static const String unsupportedRecordModel = 'unsupported_record_model';
  static const String staleRecord = 'stale_record';
  static const String ambiguousReference = 'ambiguous_reference';
  static const String readOnly = 'read_only';

  // Phase 5 — serialization & privacy.
  static const String privacyViolation = 'privacy_violation';
  static const String unsupportedSchema = 'unsupported_schema';
  static const String unsupportedBox = 'unsupported_box';
  static const String recordTooLarge = 'record_too_large';
  static const String duplicateId = 'duplicate_id';
  static const String missingId = 'missing_id';
  static const String unsupportedValueExcluded = 'unsupported_value_excluded';
  static const String excludedRecord = 'excluded_record';
  static const String largeRecord = 'large_record';

  // Phase 6 — GitHub authentication (UI-facing codes from Doc 02 §C5).
  static const String authRequired = 'auth_required';
  static const String authScopeMissing = 'auth_scope_missing';
  static const String authDenied = 'auth_denied';
  static const String authExpired = 'auth_expired';
  static const String authUnsupported = 'auth_unsupported';
  static const String authModeUnsupported = 'auth_mode_unsupported';
  static const String invalidCredential = 'invalid_credential';

  // Phase 7 — encryption & key management (Doc 07 §7 / §3.1).
  static const String kdfProfileMismatch = 'kdf_profile_mismatch';
  static const String kdfMemoryUnavailable = 'kdf_memory_unavailable';
  static const String wrongPassphrase = 'wrong_passphrase';
  static const String encryptionKeyInvalid = 'encryption_key_invalid';
  static const String integrityFailed = 'integrity_failed';
  static const String wrongBackupKey = 'wrong_backup_key';
  static const String unsupportedEnvelope = 'unsupported_envelope';
  static const String recoveryKeyInvalid = 'recovery_key_invalid';
  static const String passphraseTooShort = 'passphrase_too_short';
  static const String passphraseMismatch = 'passphrase_mismatch';

  // Phase 8 — GitHub transport (Doc 06 §9 / §21).
  static const String transportAuth = 'transport_auth';
  static const String transportRateLimited = 'transport_rate_limited';
  static const String transportNotFound = 'transport_not_found';
  static const String transportConflict = 'transport_conflict';
  static const String transportPayloadTooLarge = 'transport_payload_too_large';
  static const String transportInvalidRequest = 'transport_invalid_request';
  static const String transportNetwork = 'transport_network';
  static const String transportTimeout = 'transport_timeout';
  static const String transportMalformedResponse =
      'transport_malformed_response';
  static const String transportProtocol = 'transport_protocol';
  static const String transportRepoEmpty = 'transport_repo_empty';
  static const String policyBlocked = 'sync_policy_blocked';

  // Full-cycle media ধাপ (production wiring)।
  static const String mediaUploadFailed = 'media_upload_failed';
  static const String mediaRestoreFailed = 'media_restore_failed';
  static const String unexpected = 'sync_unexpected';
}

/// Base exception. Never contains user payload content.
class SyncException implements Exception {
  const SyncException(this.code, this.message, {this.details});

  final String code;
  final String message;
  final Map<String, Object?>? details;

  @override
  String toString() => 'SyncException($code): $message';
}

class SyncNotInitializedException extends SyncException {
  const SyncNotInitializedException()
    : super(
        SyncErrorCodes.notInitialized,
        'Sync foundation is not initialized (feature flag off or boxes closed).',
      );
}

class SchemaIncompatibleException extends SyncException {
  const SchemaIncompatibleException(int found, int supported)
    : super(
        SyncErrorCodes.schemaIncompatible,
        'Sidecar schema $found is newer than supported $supported; writes disabled.',
        details: const {},
      );
}

class StaleMetadataException extends SyncException {
  const StaleMetadataException(int expected, int actual)
    : super(
        SyncErrorCodes.staleMetadata,
        'Metadata revision mismatch: expected $expected, found $actual.',
      );
}

class UnsupportedValueException extends SyncException {
  const UnsupportedValueException(String reason)
    : super(SyncErrorCodes.unsupportedValue, 'Unsupported value: $reason');
}

class PayloadTooLargeException extends SyncException {
  const PayloadTooLargeException(int bytes, int limit)
    : super(
        SyncErrorCodes.payloadTooLarge,
        'Journal payload is $bytes bytes (limit $limit).',
      );
}

class QueueFullException extends SyncException {
  const QueueFullException(int limit)
    : super(
        SyncErrorCodes.queueFull,
        'Local queue reached its $limit job limit; enqueue refused.',
      );
}

class InvalidStateTransitionException extends SyncException {
  const InvalidStateTransitionException(String from, String to)
    : super(
        SyncErrorCodes.invalidState,
        'Transition "$from" -> "$to" is not allowed.',
      );
}

class UnknownJobException extends SyncException {
  const UnknownJobException(String operationId)
    : super(SyncErrorCodes.unknownJob, 'Queue job "$operationId" not found.');
}

class UnsupportedJobTypeException extends SyncException {
  const UnsupportedJobTypeException(String type)
    : super(
        SyncErrorCodes.unsupportedJobType,
        'Job type "$type" is not known.',
      );
}

class PartialWriteException extends SyncException {
  const PartialWriteException(String operationId)
    : super(
        SyncErrorCodes.partialWrite,
        'Sidecar write "$operationId" could not be verified; recovery will reconcile it.',
      );
}

class CorruptRecordException extends SyncException {
  const CorruptRecordException(String key)
    : super(
        SyncErrorCodes.corruptRecord,
        'Stored record "$key" is unreadable; evidence preserved.',
      );
}

/// Raised when a destructive reconciliation is attempted without the typed
/// confirmation word. Nothing is written before this check.
class ConfirmationRequiredException extends SyncException {
  const ConfirmationRequiredException(String word)
    : super(
        SyncErrorCodes.confirmationRequired,
        'Reconciliation requires the typed confirmation "$word".',
      );
}

/// Raised when no verified pre-reconciliation snapshot is available.
class SnapshotRequiredException extends SyncException {
  const SnapshotRequiredException([String reason = 'missing snapshot'])
    : super(
        SyncErrorCodes.snapshotRequired,
        'Reconciliation is blocked: $reason.',
      );
}

/// Raised when a snapshot file could not be created/verified byte-for-byte.
/// Reconciliation must abort (Doc 09 §4.3 rule 1: snapshot fail = abort).
class SnapshotVerificationException extends SyncException {
  const SnapshotVerificationException(String reason)
    : super(
        SyncErrorCodes.snapshotVerificationFailed,
        'Pre-reconciliation snapshot failed verification: $reason',
      );
}

/// Another reconciliation run is still marked in progress.
class ReconcileInProgressException extends SyncException {
  const ReconcileInProgressException(String runId)
    : super(
        SyncErrorCodes.reconcileInProgress,
        'Reconciliation run "$runId" is already in progress; finish or roll it '
        'back first.',
      );
}

/// The supplied plan does not match its own hash / the applied run.
class PlanMismatchException extends SyncException {
  const PlanMismatchException(String reason)
    : super(SyncErrorCodes.planMismatch, 'Reconcile plan mismatch: $reason');
}

/// Small result wrapper so callers do not need exceptions for expected
/// conditions (unresolved conflicts etc. arrive in later phases).
class SyncResult<T> {
  const SyncResult._({required this.ok, this.value, this.error});

  factory SyncResult.success(T value) =>
      SyncResult<T>._(ok: true, value: value);

  factory SyncResult.failure(SyncException error) =>
      SyncResult<T>._(ok: false, error: error);

  final bool ok;
  final T? value;
  final SyncException? error;
}
