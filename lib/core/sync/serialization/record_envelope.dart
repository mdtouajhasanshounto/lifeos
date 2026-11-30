/// Phase 5 — versioned record envelope (Doc 03 §4).
///
/// The envelope is the only on-the-wire representation of a user record. It is
/// pure data: building one never touches Hive, and [RecordEnvelope.fromMap]
/// validates every field before anything is trusted.
library;

import 'canonical_json.dart';

import 'package:lifeos/core/sync/sync_status.dart';

abstract final class EnvelopeVersion {
  static const int current = 1;
}

abstract final class IdSources {
  static const String embedded = 'embedded';
  static const String inherited = 'inherited';
  static const String synthetic = 'synthetic';
  static const String legacyMillis = 'legacy-millis';
  static const String reconciled = 'reconciled';

  static const Set<String> all = {
    embedded,
    inherited,
    synthetic,
    legacyMillis,
    reconciled,
  };
}

/// Portable media descriptor (Doc 03 §8). Phase 5 never hashes media bytes —
/// media migration is Phase 12 — so `sha256`/`bytes` are optional here and no
/// envelope produced in Phase 5 contains a media entry.
class MediaRef {
  const MediaRef({
    required this.kind,
    this.sha256,
    this.bytes,
    this.mime,
    this.name,
    this.durationMs,
    this.width,
    this.height,
    this.sourceRef,
  });

  final String kind;
  final String? sha256;
  final int? bytes;
  final String? mime;
  final String? name;
  final int? durationMs;
  final int? width;
  final int? height;
  final String? sourceRef;

  Map<String, Object?> toMap() => <String, Object?>{
    'kind': kind,
    if (sha256 != null) 'sha256': sha256,
    if (bytes != null) 'bytes': bytes,
    if (mime != null) 'mime': mime,
    if (name != null) 'name': name,
    if (durationMs != null) 'durationMs': durationMs,
    if (width != null) 'width': width,
    if (height != null) 'height': height,
    if (sourceRef != null) 'sourceRef': sourceRef,
  };

  static MediaRef fromMap(Map<dynamic, dynamic> map) => MediaRef(
    kind: (map['kind'] as String?) ?? 'file',
    sha256: map['sha256'] as String?,
    bytes: (map['bytes'] as num?)?.toInt(),
    mime: map['mime'] as String?,
    name: map['name'] as String?,
    durationMs: (map['durationMs'] as num?)?.toInt(),
    width: (map['width'] as num?)?.toInt(),
    height: (map['height'] as num?)?.toInt(),
    sourceRef: map['sourceRef'] as String?,
  );
}

class RecordEnvelope {
  const RecordEnvelope({
    required this.box,
    required this.id,
    required this.idSource,
    required this.rev,
    required this.deviceTag,
    required this.updatedAt,
    required this.schemaVersion,
    required this.hash,
    required this.data,
    this.versionVector = const {},
    this.baseHash,
    this.parentHash,
    this.baseFieldHashes = const {},
    this.deleted = false,
    this.deletedAt,
    this.links = const {},
    this.media = const [],
    this.e = EnvelopeVersion.current,
  });

  final int e;
  final String box;
  final String id;
  final String idSource;
  final int rev;
  final String deviceTag;
  final Map<String, int> versionVector;
  final String? baseHash;
  final String? parentHash;
  final Map<String, String> baseFieldHashes;
  final String updatedAt;
  final bool deleted;
  final String? deletedAt;
  final int schemaVersion;

  /// `sha256:<hex>` over [_hashContent] (never includes `rev`).
  final String hash;
  final Map<String, Object?> links;
  final Map<String, Object?> data;
  final List<MediaRef> media;

  /// Builds a validated envelope and computes its content hash.
  factory RecordEnvelope.build({
    required String box,
    required String id,
    required String idSource,
    required String updatedAt,
    required int schemaVersion,
    required Map<String, Object?> data,
    String deviceTag = '',
    int rev = 1,
    List<MediaRef> media = const [],
    Map<String, Object?> links = const {},
    String? baseHash,
    String? parentHash,
    Map<String, String> baseFieldHashes = const {},
    bool deleted = false,
    String? deletedAt,
  }) {
    _validateIdentity(box: box, id: id, idSource: idSource);
    if (rev < 1) {
      throw const SyncException(
        SyncErrorCodes.invalidState,
        'Envelope rev must be >= 1.',
      );
    }
    if (!IdSources.all.contains(idSource)) {
      throw SyncException(
        SyncErrorCodes.invalidState,
        'Unknown idSource "$idSource".',
      );
    }
    final canonicalData = _asStringMap(
      CanonicalJson.normalize(data) ?? const <String, Object?>{},
    );
    final content = _hashContent(canonicalData, media, deleted);
    return RecordEnvelope(
      box: box,
      id: id,
      idSource: idSource,
      rev: rev,
      deviceTag: deviceTag,
      versionVector: {if (deviceTag.isNotEmpty) deviceTag: rev},
      updatedAt: updatedAt,
      deleted: deleted,
      deletedAt: deletedAt,
      schemaVersion: schemaVersion,
      hash: CanonicalJson.hashPrefixed(content),
      data: canonicalData,
      media: List<MediaRef>.unmodifiable(media),
      links: _asStringMap(
        CanonicalJson.normalize(links) ?? const <String, Object?>{},
      ),
      baseHash: baseHash,
      parentHash: parentHash,
      baseFieldHashes: Map<String, String>.unmodifiable(baseFieldHashes),
    );
  }

  /// Parses and validates an envelope read from a shard/manifest snapshot.
  ///
  /// Fails closed (`unsupported_schema`, `corrupt_record`) instead of guessing.
  factory RecordEnvelope.fromMap(Map<dynamic, dynamic> raw) {
    final version = (raw['e'] as num?)?.toInt() ?? EnvelopeVersion.current;
    if (version != EnvelopeVersion.current) {
      throw SyncException(
        SyncErrorCodes.unsupportedSchema,
        'Unsupported envelope version $version.',
      );
    }
    final box = raw['box'];
    final id = raw['id'];
    if (box is! String || box.isEmpty || id is! String || id.isEmpty) {
      throw const SyncException(
        SyncErrorCodes.corruptRecord,
        'Envelope is missing box/id.',
      );
    }
    final idSource = (raw['idSource'] as String?) ?? IdSources.embedded;
    _validateIdentity(box: box, id: id, idSource: idSource);

    final dataRaw = raw['data'];
    if (dataRaw is! Map) {
      throw const SyncException(
        SyncErrorCodes.corruptRecord,
        'Envelope data is not a map.',
      );
    }
    final data = _asStringMap(CanonicalJson.normalize(dataRaw));
    final mediaRaw = raw['media'];
    final media = <MediaRef>[
      if (mediaRaw is List)
        for (final item in mediaRaw)
          if (item is Map) MediaRef.fromMap(item),
    ];
    final deleted = raw['deleted'] == true;
    final expected = raw['hash'];
    if (expected is String && expected.startsWith('sha256:')) {
      final actual = CanonicalJson.hashPrefixed(
        _hashContent(data, media, deleted),
      );
      if (actual != expected) {
        throw const SyncException(
          SyncErrorCodes.corruptRecord,
          'Envelope hash does not match its content.',
        );
      }
    }
    final linksRaw = raw['links'];
    final vectorRaw = raw['versionVector'];
    return RecordEnvelope(
      e: version,
      box: box,
      id: id,
      idSource: idSource,
      rev: ((raw['rev'] as num?) ?? 1).toInt(),
      deviceTag: (raw['deviceTag'] as String?) ?? '',
      versionVector: <String, int>{
        if (vectorRaw is Map)
          for (final entry in vectorRaw.entries)
            if (entry.value is num)
              entry.key.toString(): (entry.value as num).toInt(),
      },
      baseHash: raw['baseHash'] as String?,
      parentHash: raw['parentHash'] as String?,
      baseFieldHashes: <String, String>{
        if (raw['baseFieldHashes'] is Map)
          for (final entry in (raw['baseFieldHashes'] as Map).entries)
            if (entry.value is String)
              entry.key.toString(): entry.value as String,
      },
      updatedAt: (raw['updatedAt'] as String?) ?? '1970-01-01T00:00:00.000Z',
      deleted: deleted,
      deletedAt: raw['deletedAt'] as String?,
      schemaVersion: ((raw['schemaVersion'] as num?) ?? 1).toInt(),
      hash: (expected as String?) ?? '',
      links: _asStringMap(
        linksRaw is Map ? CanonicalJson.normalize(linksRaw) : null,
      ),
      data: data,
      media: List<MediaRef>.unmodifiable(media),
    );
  }

  Map<String, Object?> toMap() => <String, Object?>{
    'e': e,
    'box': box,
    'id': id,
    'idSource': idSource,
    'rev': rev,
    if (deviceTag.isNotEmpty) 'deviceTag': deviceTag,
    if (versionVector.isNotEmpty) 'versionVector': versionVector,
    if (baseHash != null) 'baseHash': baseHash,
    if (parentHash != null) 'parentHash': parentHash,
    if (baseFieldHashes.isNotEmpty) 'baseFieldHashes': baseFieldHashes,
    'updatedAt': updatedAt,
    'deleted': deleted,
    if (deletedAt != null) 'deletedAt': deletedAt,
    'schemaVersion': schemaVersion,
    'hash': hash,
    if (links.isNotEmpty) 'links': links,
    'data': data,
    'media': [for (final item in media) item.toMap()],
  };

  String toCanonicalJson() => CanonicalJson.encode(toMap());

  static void _validateIdentity({
    required String box,
    required String id,
    required String idSource,
  }) {
    if (box.isEmpty) {
      throw const SyncException(
        SyncErrorCodes.corruptRecord,
        'Envelope box is empty.',
      );
    }
    if (id.isEmpty || id.length > 128) {
      throw const SyncException(
        SyncErrorCodes.corruptRecord,
        'Envelope id must be 1..128 characters.',
      );
    }
    if (!IdSources.all.contains(idSource)) {
      throw SyncException(
        SyncErrorCodes.unsupportedSchema,
        'Unknown idSource "$idSource".',
      );
    }
  }

  /// `{data, media, deleted}` — `rev`/`updatedAt` are deliberately excluded so
  /// the hash is content-based (Doc 03 §4.2).
  static Map<String, Object?> _hashContent(
    Map<String, Object?> data,
    List<MediaRef> media,
    bool deleted,
  ) => <String, Object?>{
    'data': data,
    'media': [for (final item in media) item.toMap()],
    'deleted': deleted,
  };

  static Map<String, Object?> _asStringMap(Object? value) {
    if (value is! Map) return <String, Object?>{};
    return <String, Object?>{
      for (final entry in value.entries) entry.key.toString(): entry.value,
    };
  }
}
