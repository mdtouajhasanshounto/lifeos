/// সহজ বাংলা বার্তা — setup validation, connection test আর sync error-এর
/// জন্য। কোড/ইংরেজি exception ব্যবহারকারীকে দেখানো হয় না; প্রতিটি ব্যর্থতার
/// কারণ + পরের করণীয় বাংলায় বলা হয়।
library;

import 'package:http/http.dart' as http;

import '../auth/auth_session.dart';
import '../sync_diagnostics.dart';
import '../sync_status.dart';
import '../transport/github_transport.dart';
import '../transport/remote_transport.dart';

/// Setup ফর্ম যাচাই। ঠিক থাকলে `null`, নইলে বাংলায় কারণ।
String? validateSetupInputBn({
  required String owner,
  required String repo,
  required String branch,
  required String pat,
  required String passphrase,
  required String confirmation,
  required bool understood,
  bool restoreMode = false,
}) {
  final segment = RegExp(r'^[A-Za-z0-9_.-]+$');
  if (owner.trim().isEmpty) {
    return 'GitHub username (owner) দিন — যেমন আপনার GitHub প্রোফাইলের নাম।';
  }
  if (!segment.hasMatch(owner.trim())) {
    return 'Owner-এ শুধু ইংরেজি অক্ষর, সংখ্যা, ড্যাশ (-) আর আন্ডারস্কোর (_) থাকতে পারে।';
  }
  if (repo.trim().isEmpty) {
    return 'Repository-র নাম দিন — ধাপ ১-এ যে private repo বানিয়েছেন তার নাম।';
  }
  if (!segment.hasMatch(repo.trim())) {
    return 'Repository নামে শুধু ইংরেজি অক্ষর, সংখ্যা, ড্যাশ (-), ডট (.) আর আন্ডারস্কোর (_) থাকতে পারে।';
  }
  if (branch.trim().isEmpty || !segment.hasMatch(branch.trim())) {
    return 'Branch-এর নাম ঠিক নয় — সাধারণত main থাকে।';
  }
  if (pat.trim().isEmpty) {
    return 'GitHub token (PAT) দিন — ধাপ ২ অনুযায়ী বানিয়ে কপি করে বসান।';
  }
  if (RegExp(r'\s').hasMatch(pat.trim())) {
    return 'Token-এর মাঝে ফাঁক (space) আছে — পুরো token-টা আবার কপি করে বসান।';
  }
  if (passphrase.isEmpty) {
    return restoreMode
        ? 'আগের ফোনে দেওয়া passphrase-টা দিন — এটা ছাড়া backup খোলা যাবে না।'
        : 'একটা passphrase বেছে নিন — এটাই আপনার backup-এর চাবি।';
  }
  if (!restoreMode && passphrase.length < 12) {
    return 'Passphrase অন্তত ১২ অক্ষরের হতে হবে — লম্বা বাক্যের মতো কিছু দিন, মনে রাখা সহজ হবে।';
  }
  if (!restoreMode && passphrase != confirmation) {
    return 'দুইবার দেওয়া passphrase মিলছে না — আবার মিলিয়ে লিখুন।';
  }
  if (!understood) {
    return restoreMode
        ? 'নিচের সম্মতির ঘরে টিক দিন — restore করলে এই ফোনে backup-এর data নামবে।'
        : 'নিচের সম্মতির ঘরে টিক দিন — চালু করলে এনক্রিপ্ট করা data আপনার repo-তে উঠবে।';
  }
  return null;
}

/// Sync error code → সহজ বাংলা কারণ + করণীয়। [diagnostic] থাকলে শেষে
/// ধাপ + কারণের ধরন যোগ হয়, যাতে screenshot-এই আসল জায়গা ধরা যায়।
String banglaSyncError(String? code, {SyncDiagnostic? diagnostic}) {
  final base = _banglaSyncErrorBase(code);
  final diag = diagnostic ?? SyncDiagnostics.last;
  if (diag == null || diag.code != code) return base;
  return '$base (${diag.lineBn})';
}

String _banglaSyncErrorBase(String? code) => switch (code) {
  SyncErrorCodes.transportNetwork => 'ইন্টারনেট সংযোগ পাওয়া যাচ্ছে না। নেট চালু হলে নিজে নিজেই আবার চেষ্টা হবে।',
  SyncErrorCodes.transportTimeout =>
    'GitHub-এর উত্তর পেতে দেরি হচ্ছে। একটু পরে আবার চেষ্টা হবে।',
  SyncErrorCodes.transportNotFound => 'Repository খুঁজে পাওয়া যাচ্ছে না। Owner আর repository-র নাম ঠিক আছে কিনা দেখুন; token বানানোর সময় এই repo-টা বেছে দেওয়া ছিল কিনা তাও মিলিয়ে নিন — বেছে না দিলে GitHub repo-টা লুকিয়ে রাখে।',
  SyncErrorCodes.transportRepoEmpty => 'Repository-টা একদম খালি। চিন্তা নেই — পরের sync-এ অ্যাপ নিজেই প্রথম ফাইল বসিয়ে চালু করে নেবে।',
  SyncErrorCodes.policyBlocked => 'এখন sync থামিয়ে রাখা হয়েছে — ব্যাটারি কম বা ফোনে জায়গা কম থাকলে এমন হয়। চার্জে লাগিয়ে বা জায়গা খালি করে আবার চেষ্টা করুন।',
  SyncErrorCodes.transportRateLimited => 'GitHub সাময়িকভাবে অনুরোধ কমাতে বলছে। কিছুক্ষণ পরে নিজে নিজেই আবার চেষ্টা হবে।',
  SyncErrorCodes.authRequired ||
  SyncErrorCodes.invalidCredential ||
  SyncErrorCodes.transportAuth ||
  SyncErrorCodes.authExpired ||
  SyncErrorCodes.authDenied => 'GitHub token কাজ করছে না — মেয়াদ শেষ বা ভুল token হতে পারে। নতুন token বানিয়ে আবার setup করুন।',
  SyncErrorCodes.authScopeMissing => 'Token-এ লেখার অনুমতি নেই। Token বানানোর সময় এই repository বেছে নিয়ে Contents: Read and write অনুমতি দিন।',
  SyncErrorCodes.wrongPassphrase => 'Passphrase মিলছে না। আগের ফোনে যে passphrase দিয়েছিলেন ঠিক সেটাই লাগবে — ভুল হলে backup খোলা যাবে না।',
  SyncErrorCodes.encryptionKeyInvalid => 'Backup-এর চাবি মিলছে না। Passphrase ঠিক আছে কিনা আর সঠিক repo বেছেছেন কিনা দেখুন।',
  SyncErrorCodes.transportConflict => 'অন্য ফোন থেকে একই সময়ে backup হয়েছে। একটু পরে আবার sync করলেই মিলে যাবে।',
  SyncErrorCodes.transportPayloadTooLarge => 'একটা ফাইল GitHub-এর সীমার চেয়ে বড়। বড় ফাইল টুকরো করে পাঠানোর চেষ্টা চলবে; তবু ব্যর্থ হলে ফাইলটা ছোট করুন।',
  SyncErrorCodes.notInitialized =>
    'Backup এখনো চালু হয়নি। আগে setup শেষ করুন।',
  SyncErrorCodes.privacyViolation => 'গোপনীয়তার সুরক্ষা একটি record আটকে দিয়েছে — কোনো গোপন তথ্য পাঠানো হয়নি।',
  SyncErrorCodes.passphraseTooShort => 'Passphrase অন্তত ১২ অক্ষরের হতে হবে।',
  SyncErrorCodes.passphraseMismatch =>
    'দুইবার দেওয়া passphrase মিলছে না — আবার মিলিয়ে লিখুন।',
  // Record/data-র সমস্যা — কোনটা আটকেছে সেটাই বলা হয়, generic নয়।
  SyncErrorCodes.recordTooLarge ||
  SyncErrorCodes.payloadTooLarge ||
  SyncErrorCodes.largeRecord => 'একটা record অনেক বড় বলে backup আটকে গেছে। বড় নোট/ফাইল ছোট করে আবার চেষ্টা করুন।',
  SyncErrorCodes.duplicateId => 'দুটি record-এর পরিচয় (id) এক হয়ে গেছে বলে backup আটকে গেছে। কোনো data পাঠানো হয়নি।',
  SyncErrorCodes.missingId => 'একটা record-এর পরিচয় (id) নেই বলে backup আটকে গেছে। কোনো data পাঠানো হয়নি।',
  SyncErrorCodes.unsupportedValue ||
  SyncErrorCodes.unsupportedBox ||
  SyncErrorCodes.unsupportedSchema ||
  SyncErrorCodes.schemaIncompatible => 'অ্যাপের কোনো data এই সংস্করণে backup-এর জন্য তৈরি নয়। অ্যাপ হালনাগাদ করে আবার চেষ্টা করুন।',
  SyncErrorCodes.corruptRecord => 'ফোনের একটা record পড়া যাচ্ছে না বলে backup আটকে গেছে। কোনো data পাঠানো হয়নি।',
  SyncErrorCodes.metadataMissing ||
  SyncErrorCodes.staleMetadata ||
  SyncErrorCodes.identityConflict => 'Backup-এর হিসাবের খাতা (metadata) মিলছে না। আবার sync চাপ দিন; তবু হলে অ্যাপ বন্ধ করে খুলে চেষ্টা করুন।',
  SyncErrorCodes.integrityFailed ||
  SyncErrorCodes.partialWrite ||
  SyncErrorCodes.snapshotVerificationFailed =>
    'Backup যাচাইয়ে মেলেনি, তাই সফল ধরা হয়নি। আবার sync চাপ দিন।',
  SyncErrorCodes.transportInvalidRequest ||
  SyncErrorCodes.transportMalformedResponse ||
  SyncErrorCodes.transportProtocol => 'GitHub-এর উত্তর বোঝা যাচ্ছে না। একটু পরে আবার চেষ্টা করুন; বারবার হলে branch-এর নাম (main) মিলিয়ে দেখুন।',
  SyncErrorCodes.mediaUploadFailed => 'ছবি/ফাইল (media) repo-তে উঠতে পারেনি বলে sync আটকে গেছে। ইন্টারনেট দেখে আবার চেষ্টা করুন।',
  SyncErrorCodes.mediaRestoreFailed => 'লেখা sync হয়েছে, কিন্তু ছবি/ফাইল (media) নামাতে আটকে গেছে। আবার sync চাপ দিলে বাকিটা নামবে।',
  SyncErrorCodes.kdfProfileMismatch ||
  SyncErrorCodes.kdfMemoryUnavailable ||
  SyncErrorCodes.wrongBackupKey ||
  SyncErrorCodes.unsupportedEnvelope ||
  SyncErrorCodes.recoveryKeyInvalid => 'Backup-এর চাবির ব্যবস্থা মিলছে না। Passphrase আর সঠিক repo বেছেছেন কিনা দেখুন।',
  SyncErrorCodes.authUnsupported || SyncErrorCodes.authModeUnsupported =>
    'এই সংযোগের ধরন এখন সমর্থিত নয়। Token (PAT) দিয়ে আবার setup করুন।',
  SyncErrorCodes.queueFull =>
    'Sync-এর অপেক্ষার তালিকা ভরে গেছে। একটু পরে আবার চেষ্টা করুন।',
  SyncErrorCodes.invalidState => 'Backup-এর অবস্থা মিলছে না বলে sync আটকে গেছে। অ্যাপ বন্ধ করে খুলে আবার চেষ্টা করুন।',
  SyncErrorCodes.unexpected || 'sync_ui_action_failed' => 'অপ্রত্যাশিত সমস্যায় sync আটকে গেছে। আবার চেষ্টা করুন; বারবার হলে এই বার্তাটা জানান।',
  'needs_passphrase' => 'Sync-এর জন্য passphrase দিয়ে unlock করুন।',
  'not_configured' => 'Backup এখনো চালু হয়নি। আগে setup শেষ করুন।',
  'upload_cancelled' => 'Backup বাতিল করা হয়েছে।',
  'setup_repo_required' => 'Owner, repository আর branch — তিনটাই দিন।',
  'setup_confirmation_required' => 'নিচের সম্মতির ঘরে টিক দিন।',
  // অজানা code: কারণ বোঝা যায়নি সেটা সৎভাবে বলা হয়, আর code-টা
  // ছোট করে থাকে যাতে জানালে ঠিক জায়গাটা ধরা যায়।
  _ =>
    'কিছু একটা আটকে গেছে। আবার চেষ্টা করুন; বারবার হলে এই code-টা জানান: ${code ?? 'unknown'}',
};

class ConnectionTestResult {
  const ConnectionTestResult({
    required this.ok,
    required this.messageBn,
    this.code,
  });

  final bool ok;
  final String messageBn;

  /// ব্যর্থ হলে stable error code (UI-তে দেখানো হয় না, বার্তাই দেখায়)।
  final String? code;
}

/// "সংযোগ পরীক্ষা করুন" — আসল GitHub-এ শুধু পড়ার অনুরোধ পাঠিয়ে
/// যাচাই করে owner/repo/branch/token ঠিক আছে কিনা। কিছুই লেখা হয় না,
/// token সংরক্ষণও হয় না। [client] টেস্টে fake দেওয়া যায়।
Future<ConnectionTestResult> testGitHubConnection({
  required String owner,
  required String repo,
  required String branch,
  required String pat,
  http.Client? client,
  Uri? apiBase,
}) async {
  final validation = validateSetupInputBn(
    owner: owner,
    repo: repo,
    branch: branch,
    pat: pat,
    passphrase: 'connection-test-only',
    confirmation: 'connection-test-only',
    understood: true,
  );
  if (validation != null) {
    return ConnectionTestResult(ok: false, messageBn: validation);
  }
  final transport = GitHubTransport(
    owner: owner.trim(),
    repo: repo.trim(),
    branch: branch.trim(),
    apiBase: apiBase,
    client: client,
    sessionProvider: () async => AuthSession(
      providerId: 'pat',
      credential: AuthCredential(
        token: pat.trim(),
        mode: AuthMode.pat,
        scopes: const <String>{GitHubScopes.repo, GitHubScopes.readUser},
      ),
      connectedAt: DateTime.now().toUtc(),
    ),
  );
  try {
    final probe = await transport.probeRepo();
    if (!probe.canPush) {
      return ConnectionTestResult(
        ok: false,
        code: SyncErrorCodes.authScopeMissing,
        messageBn: banglaSyncError(SyncErrorCodes.authScopeMissing),
      );
    }
    return ConnectionTestResult(
      ok: true,
      messageBn: probe.empty
          ? 'সংযোগ ঠিক আছে ✓ Repository পাওয়া গেছে, তবে একদম খালি — '
                'চালু করলে অ্যাপ নিজেই প্রথম ফাইল বসিয়ে নেবে।'
          : 'সংযোগ ঠিক আছে ✓ Repository পাওয়া গেছে, token-ও কাজ করছে।',
    );
  } on TransportNotFoundException {
    return ConnectionTestResult(
      ok: false,
      code: SyncErrorCodes.transportNotFound,
      messageBn: banglaSyncError(SyncErrorCodes.transportNotFound),
    );
  } on SyncException catch (error) {
    return ConnectionTestResult(
      ok: false,
      code: error.code,
      messageBn: banglaSyncError(error.code),
    );
  } catch (_) {
    return ConnectionTestResult(
      ok: false,
      code: SyncErrorCodes.transportNetwork,
      messageBn: banglaSyncError(SyncErrorCodes.transportNetwork),
    );
  } finally {
    transport.dispose();
  }
}
