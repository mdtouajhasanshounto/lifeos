/// Sync ব্যর্থতার নিরাপদ diagnostic — কোন ধাপে, কোন ধরনের exception।
///
/// আগে অজানা exception coordinator-এ ধরা পড়ে শুধু `sync_unexpected`
/// হয়ে যেত, আসল কারণ কোথাও থাকত না — screenshot দেখে বোঝার উপায়
/// ছিল না। এখন প্রতিটা ব্যর্থতায় ধাপ + exception-এর ধরন + code থাকে।
/// Payload, token, passphrase, record-এর লেখা — কিছুই এখানে আসে না।
library;

import 'sync_status.dart';

/// ধাপের স্থায়ী নাম → বাংলায় দেখানোর নাম।
const Map<String, String> syncStageLabelsBn = <String, String>{
  'connect': 'সংযোগ',
  'unlock': 'unlock',
  'media_upload': 'ছবি/ফাইল তোলা',
  'download': 'repo থেকে নামানো',
  'snapshot': 'ফোনের data পড়া',
  'detect': 'পরিবর্তন খোঁজা',
  'mark_uploading': 'backup-এর হিসাব লেখা',
  'read_base': 'repo-র অবস্থা পড়া',
  'build_shards': 'এনক্রিপ্ট করা',
  'manifest': 'backup তালিকা বানানো',
  'publish_data': 'repo-তে data তোলা',
  'publish_manifest': 'repo-তে তালিকা তোলা',
  'verify': 'তোলা backup যাচাই',
  'mark_synced': 'হিসাব শেষ করা',
  'media_restore': 'ছবি/ফাইল নামানো',
  'auto_sync': 'নিজে নিজে sync',
  'unknown': 'অজানা ধাপ',
};

class SyncDiagnostic {
  const SyncDiagnostic({
    required this.stage,
    required this.code,
    required this.causeType,
    required this.at,
    this.detail,
  });

  final String stage;
  final String code;

  /// Exception-এর runtime ধরন (যেমন HiveError, FormatException)।
  /// বার্তা নয় — বার্তায় record-এর তথ্য থাকতে পারে।
  final String causeType;
  final DateTime at;

  /// Safe detail (box + type/path names only, never payload text).
  final String? detail;

  String get stageLabelBn => syncStageLabelsBn[stage] ?? stage;

  /// পর্দায় দেখানোর ছোট লাইন: ধাপ + কারণের ধরন।
  String get lineBn => 'ধাপ: $stageLabelBn · কারণ: $causeType';

  /// Copy করে পাঠানোর মতো বিবরণ। গোপন কিছু নেই।
  String get copyText =>
      'LifeOS sync diagnostic\n'
      'code: $code\n'
      'stage: $stage ($stageLabelBn)\n'
      'cause: $causeType\n'
      '${detail == null ? '' : 'detail: $detail\n'}'
      'at: ${at.toUtc().toIso8601String()}';

  Map<String, Object?> toMap() => <String, Object?>{
    'stage': stage,
    'code': code,
    'causeType': causeType,
    'at': at.toUtc().toIso8601String(),
    if (detail != null) 'detail': detail,
  };

  static SyncDiagnostic? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final stage = raw['stage'];
    final code = raw['code'];
    final causeType = raw['causeType'];
    final at = DateTime.tryParse(raw['at']?.toString() ?? '');
    if (stage is! String || code is! String || causeType is! String) {
      return null;
    }
    return SyncDiagnostic(
      stage: stage,
      code: code,
      causeType: causeType,
      at: at ?? DateTime.now().toUtc(),
      detail: raw['detail']?.toString(),
    );
  }
}

/// শেষ ব্যর্থতার diagnostic (in-memory; repository-তে সংরক্ষণও হয়)।
abstract final class SyncDiagnostics {
  static SyncDiagnostic? last;

  static SyncDiagnostic record({
    required String stage,
    required String code,
    required Object error,
    DateTime? at,
    String? detail,
  }) {
    final diagnostic = SyncDiagnostic(
      stage: stage,
      code: code,
      causeType: error.runtimeType.toString(),
      at: (at ?? DateTime.now()).toUtc(),
      detail: detail,
    );
    last = diagnostic;
    return diagnostic;
  }

  static void clear() => last = null;
}

/// যেকোনো ব্যর্থতাকে ধাপসহ [SyncException]-এ বদলে দেয়। SyncException
/// হলে code/message থাকে, details-এ ধাপ যোগ হয়; অজানা exception হলে
/// `sync_unexpected` code-এ ধাপ + ধরন থাকে — কারণ আর হারায় না।
SyncException wrapSyncFailure(Object error, {required String stage}) {
  if (error is SyncException) {
    final box = error.details?['box']?.toString();
    final detail = error.details?['detail']?.toString();
    final diagnostic = SyncDiagnostics.record(
      stage: error.details?['stage']?.toString() ?? stage,
      code: error.code,
      error: error,
      detail: [
        if (box != null) 'box: $box',
        if (detail != null) detail,
      ].join(' · ').ifEmptyNull,
    );
    return SyncException(
      error.code,
      error.message,
      details: <String, Object?>{
        ...?error.details,
        'stage': diagnostic.stage,
        'causeType': diagnostic.causeType,
      },
    );
  }
  final diagnostic = SyncDiagnostics.record(
    stage: stage,
    code: SyncErrorCodes.unexpected,
    error: error,
  );
  return SyncException(
    SyncErrorCodes.unexpected,
    'Unexpected sync failure at $stage (${diagnostic.causeType}).',
    details: <String, Object?>{
      'stage': stage,
      'causeType': diagnostic.causeType,
    },
  );
}

/// SyncException-এর details থেকে diagnostic বের করে (থাকলে)।
SyncDiagnostic? diagnosticOf(SyncException error) {
  final stage = error.details?['stage']?.toString();
  if (stage == null) return SyncDiagnostics.last;
  return SyncDiagnostic(
    stage: stage,
    code: error.code,
    causeType:
        error.details?['causeType']?.toString() ?? error.runtimeType.toString(),
    at: DateTime.now().toUtc(),
    detail: SyncDiagnostics.last?.detail,
  );
}

extension on String {
  String? get ifEmptyNull => isEmpty ? null : this;
}
