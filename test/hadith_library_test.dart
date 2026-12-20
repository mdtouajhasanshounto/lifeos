import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:lifeos/services/hadith_library.dart';

void main() {
  late Directory dir;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('hadith_test');
    Hive.init(dir.path);
  });

  tearDownAll(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test('mergeEditions আরবি+বাংলা নম্বর ধরে মেলায়', () {
    final ben = jsonEncode({
      'hadiths': [
        {
          'hadithnumber': 1,
          'text': 'বাংলা এক',
          'grades': [
            {'grade': 'Sahih'}
          ],
        },
        {'hadithnumber': 2, 'text': 'বাংলা দুই', 'grades': []},
      ],
    });
    final ara = jsonEncode({
      'hadiths': [
        {'hadithnumber': 1, 'text': 'عربي واحد'},
        {'hadithnumber': 2, 'text': 'عربي اثنان'},
      ],
    });
    final list = HadithLibrary.mergeEditions('bukhari', ben, ara);
    expect(list.length, 2);
    expect(list[0].arabic, 'عربي واحد');
    expect(list[0].bangla, 'বাংলা এক');
    expect(list[0].grade, 'Sahih');
    expect(list[0].id, 'lib:bukhari:1');
  });

  test('sections ও sectionHadiths mock fetch + cache offline', () async {
    var calls = 0;
    HadithLibrary.fetcher = (uri) async {
      calls++;
      final u = uri.toString();
      if (u.endsWith('info.json')) {
        return jsonEncode({
          'bukhari': {
            'metadata': {
              'sections': {'0': '', '1': 'Revelation', '2': 'Belief'},
            },
          },
        });
      }
      if (u.contains('ben-bukhari')) {
        return jsonEncode({
          'hadiths': [
            {'hadithnumber': 1, 'text': 'নিয়তের হাদিস বাংলা', 'grades': []},
          ],
        });
      }
      if (u.contains('ara-bukhari')) {
        return jsonEncode({
          'hadiths': [
            {'hadithnumber': 1, 'text': 'إنما الأعمال بالنيات'},
          ],
        });
      }
      return null;
    };

    final secs = await HadithLibrary.sections('bukhari');
    expect(secs.map((s) => s.name), ['Revelation', 'Belief']);

    final first = await HadithLibrary.sectionHadiths('bukhari', 1);
    expect(first.single.bangla, contains('নিয়তের'));

    final callsBefore = calls;
    HadithLibrary.fetcher = (_) async => null; // offline
    final cached = await HadithLibrary.sectionHadiths('bukhari', 1);
    expect(cached.single.arabic, contains('الأعمال'));
    final secsCached = await HadithLibrary.sections('bukhari');
    expect(secsCached.length, 2);
    expect(calls, callsBefore);

    final found = await HadithLibrary.searchCached('নিয়তের');
    expect(found.length, 1);
  });

  test('favourite যোগ/বাদ ও তালিকা', () async {
    const h = LibraryHadith(
        bookId: 'bukhari', number: 1, arabic: 'عربي', bangla: 'বাংলা');
    expect(await HadithLibrary.toggleFavourite(h), isTrue);
    final favs = await HadithLibrary.favourites();
    expect(favs.single.id, 'lib:bukhari:1');
    expect(favs.single.bookNameBn, 'সহিহ বুখারী');
    expect(await HadithLibrary.favouriteIds(), contains('lib:bukhari:1'));
    expect(await HadithLibrary.toggleFavourite(h), isFalse);
    expect(await HadithLibrary.favourites(), isEmpty);
  });

  test('অধ্যায়ের বাংলা নাম', () {
    expect(HadithLibrary.sectionNameBn('Revelation'), 'ওহী');
    expect(HadithLibrary.sectionNameBn('Ablutions (Wudu\')'), 'অজু');
    expect(HadithLibrary.sectionNameBn('Unknown Chapter'), 'Unknown Chapter');
  });

  test('আট কিতাব তালিকায় আছে', () {
    expect(kHadithBooks.map((b) => b.id), [
      'bukhari',
      'muslim',
      'abudawud',
      'tirmidhi',
      'nasai',
      'ibnmajah',
      'malik',
      'nawawi',
    ]);
  });
}
