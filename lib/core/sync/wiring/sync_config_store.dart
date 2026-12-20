/// Setup — non-secret sync configuration persistence.
///
/// This file stores only public configuration: GitHub owner/repo/branch, the
/// stable device tag, backup id, KDF profile id and the private/public choice.
/// No PAT, passphrase, keyring, token, recovery key or raw key byte is ever
/// written here. Anything unreadable, corrupt or from a newer schema is
/// treated as absent (fail closed) so a half-written setup cannot silently
/// become an enabled sync.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../auth/auth_session.dart' show AuthMode;
import '../security/kdf_profiles.dart' show KdfProfile;
import '../sync_boxes.dart' show SyncBoxes;
import '../sync_status.dart' show SyncErrorCodes, SyncException;

/// Public, non-secret configuration captured during onboarding.
class SyncSetupConfig {
  const SyncSetupConfig({
    required this.owner,
    required this.repo,
    required this.branch,
    required this.deviceTag,
    required this.backupId,
    required this.privateRepo,
    required this.connectMode,
    this.kdfProfile = KdfProfile.defaultProfile,
    this.appVersion = '1.0.0+1',
    this.schemaVersion = SyncSetupConfig.currentSchemaVersion,
  });

  static const int currentSchemaVersion = 1;

  final String owner;
  final String repo;
  final String branch;
  final String deviceTag;
  final String backupId;
  final bool privateRepo;
  final AuthMode connectMode;
  final KdfProfile kdfProfile;
  final String appVersion;
  final int schemaVersion;

  static final RegExp _segment = RegExp(r'^[A-Za-z0-9_.-]+$');

  /// Fails closed before any object can reach the network or keystore.
  void validate() {
    if (!_segment.hasMatch(owner) || !_segment.hasMatch(repo)) {
      throw const SyncException(
        SyncErrorCodes.invalidState,
        'GitHub owner/repo must be plain path segments.',
      );
    }
    if (!_segment.hasMatch(branch)) {
      throw const SyncException(
        SyncErrorCodes.invalidState,
        'GitHub branch must be a plain path segment.',
      );
    }
    if (deviceTag.length != 8) {
      throw const SyncException(
        SyncErrorCodes.invalidState,
        'deviceTag must be exactly 8 characters.',
      );
    }
    if (backupId.length < 8 || backupId.length > 64) {
      throw const SyncException(
        SyncErrorCodes.invalidState,
        'backupId must be 8–64 characters.',
      );
    }
  }

  SyncSetupConfig copyWith({
    String? owner,
    String? repo,
    String? branch,
    bool? privateRepo,
  }) => SyncSetupConfig(
    owner: owner ?? this.owner,
    repo: repo ?? this.repo,
    branch: branch ?? this.branch,
    deviceTag: deviceTag,
    backupId: backupId,
    privateRepo: privateRepo ?? this.privateRepo,
    connectMode: connectMode,
    kdfProfile: kdfProfile,
    appVersion: appVersion,
    schemaVersion: schemaVersion,
  );

  Map<String, Object?> toMap() => <String, Object?>{
    'v': schemaVersion,
    'owner': owner,
    'repo': repo,
    'branch': branch,
    'deviceTag': deviceTag,
    'backupId': backupId,
    'privateRepo': privateRepo,
    'connectMode': connectMode.wire,
    'kdfProfile': kdfProfile.id,
    'appVersion': appVersion,
  };

  /// Null for any unknown, partial, mistyped or future schema. No guessing.
  static SyncSetupConfig? fromMap(Object? raw) {
    if (raw is! Map) return null;
    if (raw['v'] != currentSchemaVersion) return null;
    final owner = raw['owner'];
    final repo = raw['repo'];
    final branch = raw['branch'];
    final deviceTag = raw['deviceTag'];
    final backupId = raw['backupId'];
    final privateRepo = raw['privateRepo'];
    final mode = AuthMode.fromWire(raw['connectMode'] as String?);
    final rawProfile = raw['kdfProfile'] as String?;
    final profile = rawProfile == null ? null : KdfProfile.byId(rawProfile);
    final appVersion = raw['appVersion'];
    if (owner is! String ||
        repo is! String ||
        branch is! String ||
        deviceTag is! String ||
        backupId is! String ||
        privateRepo is! bool ||
        mode == null ||
        profile == null ||
        appVersion is! String) {
      return null;
    }
    final config = SyncSetupConfig(
      owner: owner,
      repo: repo,
      branch: branch,
      deviceTag: deviceTag,
      backupId: backupId,
      privateRepo: privateRepo,
      connectMode: mode,
      kdfProfile: profile,
      appVersion: appVersion,
    );
    try {
      config.validate();
    } on SyncException {
      return null;
    }
    return config;
  }

  @override
  String toString() =>
      'SyncSetupConfig(owner=$owner, repo=$repo, branch=$branch, '
      'deviceTag=$deviceTag, privateRepo=$privateRepo, '
      'connectMode=${connectMode.wire}, kdf=${kdfProfile.id})';
}

/// Reads/writes [SyncSetupConfig] in the same `.lifeos_sync` directory as the
/// bootstrap flag. Never writes a secret and never opens a Hive box.
class SyncConfigStore {
  SyncConfigStore({this.baseDir});

  final Directory? baseDir;

  Future<File> get file async {
    final base = baseDir ?? await getApplicationSupportDirectory();
    return File(
      [
        base.path,
        SyncBoxes.flagDirName,
        'config.json',
      ].join(Platform.pathSeparator),
    );
  }

  Future<SyncSetupConfig?> read() async {
    try {
      final target = await file;
      if (!await target.exists()) return null;
      return SyncSetupConfig.fromMap(jsonDecode(await target.readAsString()));
    } catch (_) {
      return null;
    }
  }

  Future<void> write(SyncSetupConfig config) async {
    config.validate();
    final target = await file;
    await target.parent.create(recursive: true);
    await target.writeAsString(jsonEncode(config.toMap()), flush: true);
  }

  Future<void> clear() async {
    final target = await file;
    if (await target.exists()) await target.delete();
  }
}
