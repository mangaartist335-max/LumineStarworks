import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moneybeats/services/free_music/internet_archive.dart';

void main() {
  group('search', () {
    test('asks only for openly licensed music and reads the results', () async {
      late Uri asked;
      final client = InternetArchiveClient(
        httpClient: MockClient((req) async {
          asked = req.url;
          return http.Response(
            jsonEncode({
              'response': {
                'docs': [
                  {
                    'identifier': 'DWK123',
                    'title': 'Curses From Past Times (LP)',
                    'creator': ['ProleteR'],
                    'licenseurl':
                        'http://creativecommons.org/licenses/by-nc-nd/3.0/',
                    'year': '2012',
                  },
                  {
                    // No license: left out.
                    'identifier': 'mystery',
                    'title': 'Mystery',
                  },
                  {
                    'identifier': 'old_jazz',
                    'title': 'Free 20s Jazz Collection',
                    'licenseurl':
                        'http://creativecommons.org/licenses/publicdomain/',
                  },
                ],
              },
            }),
            200,
          );
        }),
      );
      final albums = await client.search('lo-fi  Jazz!');
      expect(asked.host, 'archive.org');
      expect(asked.path, '/advancedsearch.php');
      final q = asked.queryParameters['q']!;
      expect(
        q,
        startsWith(
          '(title:(lo AND fi AND jazz) OR creator:(lo AND fi AND jazz) '
          'OR subject:(lo AND fi AND jazz))',
        ),
      );
      expect(q, contains('mediatype:audio'));
      expect(q, contains('licenseurl:*creativecommons*'));
      expect(q, contains('-collection:(oldtimeradio'));
      expect(asked.queryParametersAll['fl[]'], contains('licenseurl'));

      expect([for (final a in albums) a.identifier], ['DWK123', 'old_jazz']);
      expect(albums.first.creator, 'ProleteR');
      expect(albums.first.year, 2012);
      expect(albums.first.license.name, 'CC BY-NC-ND 3.0');
      expect(albums.last.license.name, 'Public domain');
      expect(
        albums.first.coverUrl.toString(),
        'https://archive.org/services/img/DWK123',
      );
    });

    test('says so kindly when archive.org cannot be reached', () async {
      final client = InternetArchiveClient(
        httpClient: MockClient((_) async => throw Exception('offline')),
      );
      await expectLater(
        client.search('jazz'),
        throwsA(
          isA<FreeMusicException>().having(
            (e) => e.message,
            'message',
            contains("Couldn't reach the Internet Archive"),
          ),
        ),
      );
    });
  });

  group('license names', () {
    test('reads Creative Commons and public-domain addresses', () {
      String name(String url) => FreeMusicLicense.fromUrl(url).name;
      expect(name('https://creativecommons.org/licenses/by/4.0/'), 'CC BY 4.0');
      expect(
        name('http://creativecommons.org/licenses/by-nc-sa/3.0/us/'),
        'CC BY-NC-SA 3.0',
      );
      expect(
        name('http://creativecommons.org/publicdomain/zero/1.0/'),
        'CC0 (public domain)',
      );
      expect(
        name('http://creativecommons.org/licenses/publicdomain/'),
        'Public domain',
      );
      expect(FreeMusicLicense.isOpen(null), isFalse);
      expect(
        FreeMusicLicense.isOpen('https://example.com/all-rights-reserved'),
        isFalse,
      );
    });
  });

  group('album', () {
    Map<String, Object?> metadata({String? license}) => {
      'server': 'ia800.us.archive.org',
      'd1': 'ia800.us.archive.org',
      'dir': '/0/items/DWK123',
      'workable_servers': ['ia800.us.archive.org'],
      'metadata': {
        'title': 'Curses From Past Times (LP)',
        'creator': 'ProleteR',
        'date': '2012-03-01',
        'licenseurl': ?license,
      },
      'files': [
        {'name': 'cover.jpg', 'format': 'JPEG'},
        // The original and a smaller copy of track 2: one is kept.
        {
          'name': 'ProleteR_-_02_-_Downtown_Irony.mp3',
          'format': 'VBR MP3',
          'source': 'original',
          'title': 'Downtown Irony',
          'creator': 'ProleteR',
          'track': '02',
          'length': '04:21',
          'size': '10460560',
        },
        {
          'name': 'ProleteR_-_02_-_Downtown_Irony_64kb.mp3',
          'format': '64Kbps MP3',
          'source': 'derivative',
          'original': 'ProleteR_-_02_-_Downtown_Irony.mp3',
        },
        {
          'name': 'ProleteR_-_01_-_April_Showers.mp3',
          'format': 'VBR MP3',
          'source': 'original',
          'title': 'April Showers',
          'track': '1/12',
          'length': '269.5',
        },
        // A FLAC original with only a 128 kbps MP3 made from it.
        {
          'name': 'bonus/03 Soul Key.flac',
          'format': 'Flac',
          'source': 'original',
        },
        {
          'name': 'bonus/03 Soul Key.mp3',
          'format': '128Kbps MP3',
          'source': 'derivative',
          'original': 'bonus/03 Soul Key.flac',
        },
        // Far too big to download.
        {
          'name': 'whole_album_mix.mp3',
          'format': 'VBR MP3',
          'source': 'original',
          'size': '${200 * 1024 * 1024}',
        },
      ],
    };

    InternetArchiveClient clientFor(Map<String, Object?> json) =>
        InternetArchiveClient(
          httpClient: MockClient((req) async {
            expect(req.url.toString(), 'https://archive.org/metadata/DWK123');
            return http.Response(jsonEncode(json), 200);
          }),
        );

    test('lists one MP3 per song, in track order, with lengths', () async {
      final details = await clientFor(
        metadata(license: 'http://creativecommons.org/licenses/by-nc-nd/3.0/'),
      ).album('DWK123');
      expect(details.album.year, 2012);
      expect(details.server, 'ia800.us.archive.org');
      expect(
        [for (final t in details.tracks) t.fileName],
        [
          'ProleteR_-_01_-_April_Showers.mp3',
          'ProleteR_-_02_-_Downtown_Irony.mp3',
          'bonus/03 Soul Key.mp3',
        ],
      );
      final first = details.tracks.first;
      expect(first.title, 'April Showers');
      expect(first.trackNumber, 1);
      expect(first.duration, const Duration(milliseconds: 269500));
      expect(first.album, 'Curses From Past Times (LP)');
      expect(
        details.tracks[1].duration,
        const Duration(minutes: 4, seconds: 21),
      );
      // No tags: the title comes from the file name.
      expect(details.tracks[2].title, 'Soul Key');
      expect(details.tracks[2].importName, '03 Soul Key.mp3');
    });

    test('refuses an album without an open license', () async {
      await expectLater(
        clientFor(metadata()).album('DWK123'),
        throwsA(isA<FreeMusicException>()),
      );
    });
  });

  group('download', () {
    const track = FreeMusicTrack(
      albumId: 'DWK123',
      fileName: 'bonus/03 Soul Key.mp3',
      title: 'Soul Key',
    );

    test('tries the file server first, then archive.org', () async {
      final urls = InternetArchiveClient.downloadUrls(
        track,
        server: 'ia800.us.archive.org',
        dir: '/0/items/DWK123',
      );
      expect(urls.map((u) => u.toString()), [
        'https://ia800.us.archive.org/0/items/DWK123/bonus/03%20Soul%20Key.mp3',
        'https://archive.org/download/DWK123/bonus/03%20Soul%20Key.mp3',
      ]);

      final asked = <String>[];
      final client = InternetArchiveClient(
        httpClient: MockClient((req) async {
          asked.add(req.url.host);
          return req.url.host == 'archive.org'
              ? http.Response.bytes([1, 2, 3], 200)
              : http.Response('gone', 503);
        }),
      );
      final bytes = await client.download(
        track,
        server: 'ia800.us.archive.org',
        dir: '/0/items/DWK123',
      );
      expect(bytes, [1, 2, 3]);
      expect(asked, ['ia800.us.archive.org', 'archive.org']);
    });

    test('explains a failed download', () async {
      final client = InternetArchiveClient(
        httpClient: MockClient((_) async => http.Response('nope', 404)),
      );
      await expectLater(
        client.download(track),
        throwsA(isA<FreeMusicException>()),
      );
    });
  });

  group('cover', () {
    test("picks the uploader's cover, not waveforms or thumbnails", () {
      expect(
        InternetArchiveClient.pickCover([
          {
            'name': '__ia_thumb.jpg',
            'format': 'Item Tile',
            'source': 'original',
          },
          {'name': '01 Song.png', 'format': 'PNG', 'source': 'derivative'},
          {'name': '01 Song_spectrogram.png', 'format': 'Spectrogram'},
          {
            'name': 'big_photo.jpg',
            'format': 'JPEG',
            'source': 'original',
            'size': '900000',
          },
          {
            'name': 'Front Cover.jpg',
            'format': 'JPEG',
            'source': 'original',
            'size': '200000',
          },
          {
            'name': 'Front Cover_thumb.jpg',
            'format': 'JPEG Thumb',
            'source': 'derivative',
          },
        ]),
        'Front Cover.jpg',
      );
      // Without a named cover, the biggest picture wins.
      expect(
        InternetArchiveClient.pickCover([
          {
            'name': 'a.jpg',
            'format': 'JPEG',
            'source': 'original',
            'size': '100',
          },
          {
            'name': 'b.png',
            'format': 'PNG',
            'source': 'original',
            'size': '500',
          },
        ]),
        'b.png',
      );
      // archive.org's tile is the fallback, and some albums have nothing.
      expect(
        InternetArchiveClient.pickCover([
          {
            'name': '__ia_thumb.jpg',
            'format': 'Item Tile',
            'source': 'original',
          },
        ]),
        '__ia_thumb.jpg',
      );
      expect(InternetArchiveClient.pickCover([]), isNull);
    });

    test(
      'downloads the cover, and shrugs off anything that is not a picture',
      () async {
        const album = FreeMusicAlbum(
          identifier: 'night_album',
          title: 'Night Album',
          licenseUrl: 'https://creativecommons.org/licenses/by/4.0/',
        );
        const details = FreeMusicAlbumDetails(
          album: album,
          tracks: [],
          server: 'ia1.us.archive.org',
          dir: '/1/items/night_album',
          coverFile: 'cover.jpg',
        );
        final jpeg = [0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4];
        final asked = <String>[];
        var client = InternetArchiveClient(
          httpClient: MockClient((req) async {
            asked.add(req.url.toString());
            return http.Response.bytes(jpeg, 200);
          }),
        );
        expect(await client.downloadCover(details), jpeg);
        expect(asked, [
          'https://ia1.us.archive.org/1/items/night_album/cover.jpg',
        ]);

        client = InternetArchiveClient(
          httpClient: MockClient((_) async => http.Response('<html>', 200)),
        );
        expect(await client.downloadCover(details), isNull);
        expect(
          await client.downloadCover(
            const FreeMusicAlbumDetails(album: album, tracks: []),
          ),
          isNull,
        );
      },
    );
  });
}
