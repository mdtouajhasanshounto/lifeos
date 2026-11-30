import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/core/sync/media/media_hasher.dart';

void main() {
  const hasher = MediaHasher();

  Iterable<List<int>> slices(List<int> bytes, int size) sync* {
    for (var start = 0; start < bytes.length; start += size) {
      final end = start + size < bytes.length ? start + size : bytes.length;
      yield bytes.sublist(start, end);
    }
  }

  group('bounded media hashing', () {
    test('matches the canonical SHA-256 vector', () async {
      final digest = await hasher.hashBytes(utf8.encode('abc'));

      expect(
        digest.sha256,
        'ba7816bf8f01cfea414140de5dae2223'
        'b00361a396177a9cb410ff61f20015ad',
      );
      expect(digest.bytes, 3);
      expect(digest.toMap(), <String, Object?>{
        'sha256': digest.sha256,
        'bytes': 3,
      });
    });

    test('hashes a chunked stream larger than one read chunk', () async {
      final bytes = Uint8List.fromList(
        List<int>.generate(mediaHashChunkBytes + 37, (index) => index % 251),
      );
      final expected = await hasher.hashBytes(bytes);

      final digest = await hasher.hashStream(
        Stream<List<int>>.fromIterable(slices(bytes, 4093)),
      );

      expect(digest.sha256, expected.sha256);
      expect(digest.bytes, bytes.length);
      expect(digest.toString(), isNot(contains('Uint8List')));
    });

    test('hashes a file incrementally through the production port', () async {
      final directory = Directory.systemTemp.createTempSync(
        'lifeos-media-hasher-',
      );
      try {
        final bytes = Uint8List.fromList(
          List<int>.generate(131_072, (index) => (index * 7) % 256),
        );
        final file = File('${directory.path}${Platform.pathSeparator}blob.bin');
        await file.writeAsBytes(bytes, flush: true);
        final expected = await hasher.hashBytes(bytes);

        final raf = await file.open(mode: FileMode.read);
        MediaDigest streamed;
        try {
          streamed = await hasher.hashRandomAccessFile(
            raf,
            length: bytes.length,
          );
        } finally {
          await raf.close();
        }

        final portDigest = await const IoMediaFilePort().hash(file.path);

        expect(streamed.sha256, expected.sha256);
        expect(streamed.bytes, bytes.length);
        expect(portDigest.sha256, expected.sha256);
        expect(portDigest.bytes, bytes.length);
      } finally {
        directory.deleteSync(recursive: true);
      }
    });
  });
}
