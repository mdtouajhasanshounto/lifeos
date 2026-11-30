/// Phase 8 — strict GitHub Git Data response models and request bodies.
///
/// Every parser is fail-closed: a missing, mistyped or unexpected field throws
/// [TransportMalformedResponseException] instead of being defaulted. Parsed
/// bytes are retained, but no `toString()` exposes content, paths or tokens.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'remote_transport.dart';

const Set<String> _kObjectModes = <String>{
  '100644',
  '100755',
  '120000',
  '040000',
};
const Set<String> _kTreeEntryTypes = <String>{'blob', 'tree', 'commit'};

Map<String, Object?> decodeObject(Uint8List body, RemoteOperation operation) {
  Object? decoded;
  try {
    decoded = jsonDecode(utf8.decode(body, allowMalformed: false));
  } on FormatException {
    throw TransportMalformedResponseException(operation);
  }
  if (decoded is! Map<String, Object?>) {
    throw TransportMalformedResponseException(operation);
  }
  return decoded;
}

Map<String, Object?> requiredMap(
  Map<String, Object?> json,
  String key,
  RemoteOperation operation,
) {
  final value = json[key];
  if (value is! Map<String, Object?>) {
    throw TransportMalformedResponseException(operation);
  }
  return value;
}

String requiredString(
  Map<String, Object?> json,
  String key,
  RemoteOperation operation, {
  bool allowEmpty = false,
}) {
  final value = json[key];
  if (value is! String || (!allowEmpty && value.isEmpty)) {
    throw TransportMalformedResponseException(operation);
  }
  return value;
}

int requiredInt(
  Map<String, Object?> json,
  String key,
  RemoteOperation operation, {
  bool allowNegative = false,
}) {
  final value = json[key];
  if (value is! int || (!allowNegative && value < 0)) {
    throw TransportMalformedResponseException(operation);
  }
  return value;
}

bool requiredBool(
  Map<String, Object?> json,
  String key,
  RemoteOperation operation,
) {
  final value = json[key];
  if (value is! bool) throw TransportMalformedResponseException(operation);
  return value;
}

List<Object?> requiredList(
  Map<String, Object?> json,
  String key,
  RemoteOperation operation,
) {
  final value = json[key];
  if (value is! List<Object?>) {
    throw TransportMalformedResponseException(operation);
  }
  return value;
}

Uint8List requiredBase64(
  Map<String, Object?> json,
  String key,
  RemoteOperation operation, {
  bool allowEmpty = false,
}) {
  final value = requiredString(json, key, operation, allowEmpty: allowEmpty);
  final compact = value.replaceAll(RegExp(r'\s+'), '');
  if (!allowEmpty && compact.isEmpty) {
    throw TransportMalformedResponseException(operation);
  }
  try {
    return Uint8List.fromList(base64.decode(compact));
  } on FormatException {
    throw TransportMalformedResponseException(operation);
  }
}

String _short(String value) =>
    value.length <= 12 ? value : '${value.substring(0, 8)}…';

/// `GET /git/ref/heads/{branch}`.
class GithubRef {
  GithubRef({required this.name, required this.sha, required this.objectType});

  final String name;
  final String sha;
  final String objectType;

  factory GithubRef.fromJson(Map<String, Object?> json) {
    const operation = RemoteOperation.readRef;
    final object = requiredMap(json, 'object', operation);
    return GithubRef(
      name: requiredString(json, 'ref', operation),
      sha: requiredString(object, 'sha', operation),
      objectType: requiredString(object, 'type', operation),
    );
  }

  @override
  String toString() =>
      'GithubRef(name: $name, sha: ${_short(sha)}, type: $objectType)';
}

/// Minimal response for POST blob/tree/commit (`{"sha": "..."}`).
class GithubObjectRef {
  GithubObjectRef(this.sha);

  final String sha;

  factory GithubObjectRef.fromJson(
    Map<String, Object?> json,
    RemoteOperation operation,
  ) => GithubObjectRef(requiredString(json, 'sha', operation));

  @override
  String toString() => 'GithubObjectRef(sha: ${_short(sha)})';
}

/// `GET /contents/lifeos/manifest.json` response, decoded but not interpreted.
class GithubContentsFile {
  GithubContentsFile({
    required this.sha,
    required this.bytes,
    required this.size,
  });

  final String sha;
  final Uint8List bytes;
  final int size;

  factory GithubContentsFile.fromJson(Map<String, Object?> json) {
    const operation = RemoteOperation.readManifest;
    final encoding = requiredString(json, 'encoding', operation);
    if (encoding != 'base64') {
      throw TransportMalformedResponseException(operation);
    }
    final bytes = requiredBase64(json, 'content', operation);
    final size = requiredInt(json, 'size', operation);
    if (size != bytes.length) {
      throw TransportMalformedResponseException(operation);
    }
    return GithubContentsFile(
      sha: requiredString(json, 'sha', operation),
      bytes: bytes,
      size: size,
    );
  }

  @override
  String toString() =>
      'GithubContentsFile(sha: ${_short(sha)}, bytes: ${bytes.length})';
}

/// `GET /git/blobs/{sha}` response.
class GithubBlob {
  GithubBlob({required this.sha, required this.bytes, required this.encoding});

  final String sha;
  final Uint8List bytes;
  final String encoding;

  factory GithubBlob.fromJson(Map<String, Object?> json) {
    const operation = RemoteOperation.readBlob;
    final encoding = requiredString(json, 'encoding', operation);
    if (encoding != 'base64') {
      throw TransportMalformedResponseException(operation);
    }
    return GithubBlob(
      sha: requiredString(json, 'sha', operation),
      bytes: requiredBase64(json, 'content', operation, allowEmpty: true),
      encoding: encoding,
    );
  }

  @override
  String toString() =>
      'GithubBlob(sha: ${_short(sha)}, bytes: ${bytes.length}, '
      'encoding: $encoding)';
}

/// One entry from a recursive tree response. The path is intentionally omitted
/// from [toString].
class GithubTreeEntry {
  GithubTreeEntry({
    required this.path,
    required this.mode,
    required this.type,
    required this.sha,
    this.size,
  });

  final String path;
  final String mode;
  final String type;
  final String sha;
  final int? size;

  factory GithubTreeEntry.fromJson(Map<String, Object?> json) {
    const operation = RemoteOperation.readTree;
    final mode = requiredString(json, 'mode', operation);
    final type = requiredString(json, 'type', operation);
    if (!_kObjectModes.contains(mode) || !_kTreeEntryTypes.contains(type)) {
      throw TransportMalformedResponseException(operation);
    }
    final rawSize = json['size'];
    final size = rawSize == null ? null : requiredInt(json, 'size', operation);
    return GithubTreeEntry(
      path: requiredString(json, 'path', operation, allowEmpty: true),
      mode: mode,
      type: type,
      sha: requiredString(json, 'sha', operation),
      size: size,
    );
  }

  @override
  String toString() =>
      'GithubTreeEntry(type: $type, mode: $mode, sha: ${_short(sha)}, '
      'size: ${size ?? 0})';
}

/// `GET /git/trees/{sha}?recursive=1` response.
class GithubTree {
  GithubTree({
    required this.sha,
    required this.truncated,
    required List<GithubTreeEntry> entries,
  }) : entries = List<GithubTreeEntry>.unmodifiable(entries);

  final String sha;
  final bool truncated;
  final List<GithubTreeEntry> entries;

  factory GithubTree.fromJson(Map<String, Object?> json) {
    const operation = RemoteOperation.readTree;
    final rawEntries = requiredList(json, 'tree', operation);
    final entries = <GithubTreeEntry>[];
    for (final raw in rawEntries) {
      if (raw is! Map<String, Object?>) {
        throw TransportMalformedResponseException(operation);
      }
      entries.add(GithubTreeEntry.fromJson(raw));
    }
    return GithubTree(
      sha: requiredString(json, 'sha', operation),
      truncated: requiredBool(json, 'truncated', operation),
      entries: entries,
    );
  }

  @override
  String toString() =>
      'GithubTree(sha: ${_short(sha)}, truncated: $truncated, '
      'entries: ${entries.length})';
}

/// `GET /git/commits/{sha}` response. Only structural fields are retained.
class GithubCommit {
  GithubCommit({
    required this.sha,
    required this.treeSha,
    required List<String> parentShas,
    required this.messageLength,
  }) : parentShas = List<String>.unmodifiable(parentShas);

  final String sha;
  final String treeSha;
  final List<String> parentShas;
  final int messageLength;

  factory GithubCommit.fromJson(Map<String, Object?> json) {
    const operation = RemoteOperation.readCommit;
    final tree = requiredMap(json, 'tree', operation);
    final rawParents = requiredList(json, 'parents', operation);
    final parents = <String>[];
    for (final raw in rawParents) {
      if (raw is! Map<String, Object?>) {
        throw TransportMalformedResponseException(operation);
      }
      parents.add(requiredString(raw, 'sha', operation));
    }
    final message = requiredString(
      json,
      'message',
      operation,
      allowEmpty: true,
    );
    if (utf8.encode(message).length > 10 * 1024) {
      throw TransportMalformedResponseException(operation);
    }
    return GithubCommit(
      sha: requiredString(json, 'sha', operation),
      treeSha: requiredString(tree, 'sha', operation),
      parentShas: parents,
      messageLength: utf8.encode(message).length,
    );
  }

  @override
  String toString() =>
      'GithubCommit(sha: ${_short(sha)}, tree: ${_short(treeSha)}, '
      'parents: ${parentShas.length})';
}

class GithubBlobRequest {
  const GithubBlobRequest(this.contentB64);

  final String contentB64;

  Map<String, Object?> toJson() => <String, Object?>{
    'content': contentB64,
    'encoding': 'base64',
  };
}

class GithubTreeEntryRequest {
  const GithubTreeEntryRequest({
    required this.path,
    required this.mode,
    required this.sha,
  });

  final String path;
  final String mode;
  final String? sha;

  Map<String, Object?> toJson() => <String, Object?>{
    'path': path,
    'mode': mode,
    'type': 'blob',
    'sha': sha,
  };

  @override
  String toString() =>
      'GithubTreeEntryRequest(mode: $mode, delete: ${sha == null})';
}

class GithubTreeRequest {
  const GithubTreeRequest({required this.baseTreeSha, required this.entries});

  final String baseTreeSha;
  final List<GithubTreeEntryRequest> entries;

  Map<String, Object?> toJson() => <String, Object?>{
    'base_tree': baseTreeSha,
    'tree': <Object?>[for (final entry in entries) entry.toJson()],
  };
}

class GithubCommitRequest {
  const GithubCommitRequest({
    required this.message,
    required this.treeSha,
    required this.parentSha,
  });

  final String message;
  final String treeSha;
  final String parentSha;

  Map<String, Object?> toJson() => <String, Object?>{
    'message': message,
    'tree': treeSha,
    'parents': <String>[parentSha],
  };
}

/// Ref PATCH body. [force] is fixed to `false`; no caller can request a rewrite.
class GithubRefUpdateRequest {
  const GithubRefUpdateRequest(this.commitSha);

  final String commitSha;

  Map<String, Object?> toJson() => <String, Object?>{
    'sha': commitSha,
    'force': false,
  };
}
