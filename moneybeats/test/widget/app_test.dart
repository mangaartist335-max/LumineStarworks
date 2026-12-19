import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moneybeats/core/providers.dart';
import 'package:moneybeats/features/library/import_controller.dart';
import 'package:moneybeats/features/library/library_providers.dart';
import 'package:moneybeats/features/search/free_music_providers.dart';
import 'package:moneybeats/features/player/now_playing_screen.dart';
import 'package:moneybeats/main.dart';
import 'package:moneybeats/models/track.dart';
import 'package:moneybeats/services/free_music/internet_archive.dart';
import 'package:moneybeats/services/playlist_download.dart';

import '../helpers/fakes.dart';
import '../helpers/test_env.dart';

class _FakeSaver implements FileSaver {
  final saved = <String, Uint8List>{};
  @override
  Future<bool> save({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    saved[fileName] = bytes;
    return true;
  }
}

class _Harness {
  _Harness(this.env, this.audio, this.picker);
  final TestEnv env;
  final FakeAudioPlayerService audio;
  final FakeAudioFilePicker picker;

  late ProviderContainer container;
}

Future<_Harness> _pumpApp(
  WidgetTester tester, {
  Size size = const Size(420, 900),
  List<Track> seed = const [],
  List<Override> overrides = const [],
}) async {
  final env = (await tester.runAsync(() async {
    final env = await TestEnv.create(noIsolate: true);
    // Seed before the app starts so test I/O never races the app's queries.
    for (final t in seed) {
      await env.tracks.insert(t);
    }
    return env;
  }))!;
  final audio = FakeAudioPlayerService();
  final picker = FakeAudioFilePicker([
    File(fixturePath('tagged_with_art.mp3')),
    File(fixturePath('Sunny Hills - Morning Walk.mp3')),
  ]);
  addTearDown(() async {
    await tester.runAsync(env.dispose);
  });

  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final harness = _Harness(env, audio, picker);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        appDatabaseProvider.overrideWithValue(env.database),
        storageServiceProvider.overrideWithValue(env.storage),
        audioPlayerServiceProvider.overrideWithValue(audio),
        audioFilePickerProvider.overrideWithValue(picker),
        ...overrides,
      ],
      child: const MoneyBeatsApp(),
    ),
  );
  harness.container = ProviderScope.containerOf(
    tester.element(find.byType(MoneyBeatsApp)),
  );
  await _settle(tester);
  return harness;
}

/// Pumps a few frames. (Not pumpAndSettle: the playing indicator animates forever.)
Future<void> _settle(WidgetTester tester, [int frames = 6]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Lets real file I/O (and isolates) progress while also pumping frames,
/// until [done] returns true.
Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() done, {
  int maxRounds = 200,
}) async {
  for (var i = 0; i < maxRounds && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Runs a widget test, then unmounts the app and lets its final database
/// write (saving the playback session) finish inside the fake clock.
void appTest(
  String description,
  Future<void> Function(WidgetTester tester) body,
) {
  testWidgets(description, (tester) async {
    await body(tester);
    await tester.pumpWidget(const SizedBox());
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  });
}

void main() {
  appTest('empty library welcomes the user with an import button', (
    tester,
  ) async {
    await _pumpApp(tester);
    expect(find.text('Your music, beautifully offline'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Import music'), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Wallet'), findsOneWidget);
  });

  appTest('importing real MP3s through the picker fills the library', (
    tester,
  ) async {
    final h = await _pumpApp(tester);

    // Tap the real Import button; the fake picker returns two fixture MP3s.
    await tester.tap(find.widgetWithText(FilledButton, 'Import music'));
    await _pumpUntil(
      tester,
      () => h.container.read(importControllerProvider).lastResult != null,
    );
    final result = h.container.read(importControllerProvider).lastResult!;
    expect(result.imported, hasLength(2));
    expect(h.picker.cleanUps, 1);
    // Let the library reload from the database.
    await _pumpUntil(
      tester,
      () => find.text('Midnight Drive').evaluate().isNotEmpty,
    );
    await _settle(tester);

    // Home now shows the recently added songs with their real tag data.
    expect(find.text('Recently added'), findsWidgets);
    expect(find.text('Midnight Drive'), findsWidgets);
    expect(find.text('Morning Walk'), findsWidgets);

    // Library tab lists them; tapping one starts playback at that song.
    await tester.tap(find.text('Library'));
    await _settle(tester);
    expect(find.text('Your Library'), findsOneWidget);
    await tester.tap(find.text('Midnight Drive').last);
    await _settle(tester);
    expect(h.audio.calls.where((c) => c.startsWith('playTracks:')), isNotEmpty);
    expect(h.audio.queue.currentTrack!.title, 'Midnight Drive');
  });

  appTest('wallet shows a zero balance and a coming-soon message', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.tap(find.text('Wallet'));
    await _settle(tester);
    final balance = find.byKey(const Key('wallet-balance'));
    expect(balance, findsOneWidget);
    expect(tester.widget<Text>(balance).data, r'$0.00');
    // Available, pending and lifetime paid: all zero, nothing simulated.
    expect(find.text(r'$0.00'), findsNWidgets(3));
    expect(find.text('Pending balance'), findsOneWidget);
    expect(find.text('Lifetime paid rewards'), findsOneWidget);
    expect(find.text('Rewards coming soon'), findsOneWidget);
  });

  appTest('mini player and Now Playing controls drive the audio engine', (
    tester,
  ) async {
    final tracks = [
      makeTrack('a', title: 'Alpha Song', artist: 'Ari'),
      makeTrack('b', title: 'Beta Song', artist: 'Bo'),
      makeTrack('c', title: 'Gamma Song', artist: 'Cy'),
    ];
    final h = await _pumpApp(tester, seed: tracks);
    await h.audio.playTracks(tracks, sourceLabel: 'Album · Test');
    await _settle(tester);

    // Mini player appears with the current song.
    expect(find.text('Alpha Song'), findsWidgets);
    await tester.tap(find.byTooltip('Pause'));
    await _settle(tester);
    expect(h.audio.calls.last, 'pause');

    // Open Now Playing.
    await tester.tap(find.text('Ari').last);
    await _settle(tester, 8);
    expect(find.byType(NowPlayingScreen), findsOneWidget);
    expect(find.text('PLAYING FROM ALBUM'), findsOneWidget);

    await tester.tap(find.byTooltip('Next').last);
    await _settle(tester);
    expect(h.audio.calls.last, 'next');
    expect(find.text('Beta Song'), findsWidgets);

    await tester.tap(find.byTooltip('Previous').last);
    await _settle(tester);
    expect(h.audio.calls.last, 'previous');

    await tester.tap(find.byTooltip('Shuffle off').last);
    await _settle(tester);
    expect(h.audio.calls.last, 'shuffle:true');

    await tester.tap(find.byTooltip('Repeat off').last);
    await _settle(tester);
    expect(h.audio.calls.last, 'repeat:all');

    await tester.tap(find.byTooltip('Mute').last);
    await _settle(tester);
    expect(h.audio.calls.last, 'volume:0.00');

    // Seeking: tap the middle of the seek bar.
    h.audio.emitPosition(
      const Duration(seconds: 10),
      duration: const Duration(minutes: 3),
    );
    await _settle(tester);
    final seekBar = find.byType(Slider).first;
    await tester.tap(seekBar);
    await _settle(tester);
    expect(h.audio.calls.last, startsWith('seek:'));
    final seekMs = int.parse(h.audio.calls.last.split(':').last);
    expect(seekMs, inInclusiveRange(60000, 120000));

    // Queue sheet.
    await tester.tap(find.byTooltip('Queue'));
    await _settle(tester, 8);
    expect(find.text('Now playing'), findsOneWidget);
    expect(find.text('Next up (shuffled)'), findsOneWidget);
  });

  appTest('playlists can be created from the library', (tester) async {
    // Wider phone: the test font makes every chip much wider than Manrope.
    final h = await _pumpApp(
      tester,
      size: const Size(760, 900),
      seed: [makeTrack('a', title: 'Alpha Song')],
    );

    await tester.tap(find.text('Library'));
    await _settle(tester);
    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Playlists'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Playlists'));
    await _settle(tester);
    await tester.tap(find.text('New playlist'));
    await _settle(tester);
    await tester.enterText(find.byType(TextField), 'Sunday Morning');
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await _settle(tester, 10);

    expect(find.text('Sunday Morning'), findsWidgets);
    final saved = await tester.runAsync(() => h.env.playlists.getAll());
    expect(saved!.single.name, 'Sunday Morning');
  });

  appTest('search finds songs by artist', (tester) async {
    await _pumpApp(
      tester,
      seed: [
        makeTrack('a', title: 'Ocean Eyes', artist: 'Blue Lagoon'),
        makeTrack('b', title: 'Desert Road', artist: 'Sandy'),
      ],
    );
    // On phones, search opens from the Home header.
    await tester.tap(find.byTooltip('Search'));
    await _settle(tester);
    expect(find.text('Browse your library'), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'lagoon');
    await _settle(tester);
    expect(find.text('Ocean Eyes'), findsOneWidget);
    expect(find.text('Desert Road'), findsNothing);
  });

  appTest('free music can be found and downloaded into the library', (
    tester,
  ) async {
    final mp3 = File(fixturePath('tagged_with_art.mp3')).readAsBytesSync();
    // A song with no cover of its own, and the album's cover picture.
    final plain = File(fixturePath('tone_440.mp3')).readAsBytesSync();
    final cover = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
    );
    final asked = <String>[];
    final archive = InternetArchiveClient(
      httpClient: MockClient((req) async {
        asked.add('${req.url.host}${req.url.path}');
        if (req.url.path == '/advancedsearch.php') {
          return http.Response(
            jsonEncode({
              'response': {
                'docs': [
                  {
                    'identifier': 'night_album',
                    'title': 'Night Album',
                    'creator': 'Neon Rivers',
                    'licenseurl':
                        'https://creativecommons.org/licenses/by/4.0/',
                  },
                ],
              },
            }),
            200,
          );
        }
        if (req.url.path == '/metadata/night_album') {
          return http.Response(
            jsonEncode({
              'd1': 'ia1.us.archive.org',
              'dir': '/1/items/night_album',
              'metadata': {
                'title': 'Night Album',
                'creator': 'Neon Rivers',
                'licenseurl': 'https://creativecommons.org/licenses/by/4.0/',
              },
              'files': [
                {
                  'name': '01 Midnight Drive.mp3',
                  'format': 'VBR MP3',
                  'source': 'original',
                  'title': 'Midnight Drive',
                  'track': '1',
                  'length': '0:05',
                },
                {
                  'name': '02 Tone 440.mp3',
                  'format': 'VBR MP3',
                  'source': 'original',
                  'title': 'Tone 440',
                  'track': '2',
                },
                {
                  'name': '02 Tone 440.png',
                  'format': 'PNG',
                  'source': 'derivative',
                },
                {
                  'name': 'Night Album cover.png',
                  'format': 'PNG',
                  'source': 'original',
                  'size': '${cover.length}',
                },
              ],
            }),
            200,
          );
        }
        if (req.url.host == 'ia1.us.archive.org') {
          final file = req.url.pathSegments.last;
          if (file == 'Night Album cover.png') {
            return http.Response.bytes(cover, 200);
          }
          if (file == '02 Tone 440.mp3') return http.Response.bytes(plain, 200);
          return http.Response.bytes(mp3, 200);
        }
        return http.Response('not found', 404);
      }),
    );
    final h = await _pumpApp(
      tester,
      overrides: [internetArchiveClientProvider.overrideWithValue(archive)],
    );

    await tester.tap(find.byTooltip('Search'));
    await _settle(tester);
    await tester.tap(find.text('Free music').first);
    await _settle(tester);
    expect(find.text('Find free music to keep'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'synthwave');
    await tester.pump(const Duration(milliseconds: 700));
    await _pumpUntil(
      tester,
      () => find.text('Night Album').evaluate().isNotEmpty,
    );
    expect(find.text('Neon Rivers · CC BY 4.0'), findsOneWidget);

    await tester.tap(find.text('Night Album'));
    await _pumpUntil(
      tester,
      () => find.text('Midnight Drive').evaluate().isNotEmpty,
    );
    await _settle(tester);
    expect(find.textContaining('Shared under CC BY 4.0'), findsOneWidget);

    await tester.tap(find.byTooltip('Download Midnight Drive'));
    await _pumpUntil(
      tester,
      () => find
          .text('Added "Midnight Drive" to your library')
          .evaluate()
          .isNotEmpty,
    );
    await _settle(tester);
    expect(
      asked,
      contains(
        'ia1.us.archive.org/1/items/night_album/01%20Midnight%20Drive.mp3',
      ),
    );
    expect(
      asked,
      contains(
        'ia1.us.archive.org/1/items/night_album/Night%20Album%20cover.png',
      ),
    );
    var library = h.container.read(libraryTracksProvider);
    expect(library.map((t) => t.title), ['Midnight Drive']);
    expect(library.single.genre, 'Synthwave');
    // A song with its own cover keeps it.
    expect(library.single.artworkPath, endsWith('.jpg'));
    // Now it's in the library, it can go straight into a playlist.
    expect(find.byTooltip('Add to playlist'), findsOneWidget);

    // A song without a cover gets the album's.
    await tester.tap(find.byTooltip('Download Tone 440'));
    await _pumpUntil(
      tester,
      () => find.text('Added "Tone 440" to your library').evaluate().isNotEmpty,
    );
    await _settle(tester);
    library = h.container.read(libraryTracksProvider);
    final tone = library.singleWhere((t) => t.title == 'Tone 440');
    expect(tone.artworkPath, endsWith('.png'));
    expect(File(tone.artworkPath!).readAsBytesSync(), cover);
    expect(find.text('All in your library'), findsOneWidget);
  });

  appTest('desktop layout uses a sidebar and a full-width player bar', (
    tester,
  ) async {
    await _pumpApp(tester, size: const Size(1280, 800));
    expect(find.text('MoneyBeats'), findsOneWidget);
    expect(find.text('Pick a song to start listening'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Playlists'), findsOneWidget);
  });
  appTest('a playlist downloads as one ZIP', (tester) async {
    final saver = _FakeSaver();
    final h = await _pumpApp(
      tester,
      size: const Size(760, 900),
      seed: [
        makeTrack('a', title: 'Alpha Song', artist: 'Ari'),
        makeTrack('b', title: 'Beta Song', artist: 'Bo'),
      ],
      overrides: [
        fileSaverProvider.overrideWithValue(saver),
        playlistDownloaderProvider.overrideWithValue(
          PlaylistDownloader(
            readBytes: (path) async => Uint8List.fromList(utf8.encode(path)),
          ),
        ),
      ],
    );
    await tester.runAsync(
      () => h.env.playlists.create('Road Trip', trackIds: ['b', 'a']),
    );
    await tester.tap(find.text('Library'));
    await _settle(tester);
    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Playlists'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Playlists'));
    await _settle(tester);

    // Straight from the playlist list.
    expect(find.byTooltip('Download "Liked songs"'), findsOneWidget);
    await tester.tap(find.byTooltip('Download "Road Trip"'));
    await _pumpUntil(tester, () => saver.saved.isNotEmpty);
    await _settle(tester);
    expect(saver.saved.keys.single, 'Road Trip.zip');
    expect(find.text('Saved "Road Trip" with 2 songs'), findsOneWidget);

    // And from the playlist's own page.
    saver.saved.clear();
    await tester.tap(find.text('Road Trip'));
    await _settle(tester, 8);
    await tester.tap(find.byTooltip('Download "Road Trip"').last);
    await _pumpUntil(tester, () => saver.saved.isNotEmpty);
    final zip = saver.saved['Road Trip.zip']!;
    final text = latin1.decode(zip);
    expect(text.indexOf('01 - Bo - Beta Song.mp3'), greaterThan(0));
    expect(
      text.indexOf('01 - Bo - Beta Song.mp3'),
      lessThan(text.indexOf('02 - Ari - Alpha Song.mp3')),
    );
    expect(text, contains('Road Trip.m3u'));
  });
  appTest('an album downloads from its page and from a long press', (
    tester,
  ) async {
    final saver = _FakeSaver();
    await _pumpApp(
      tester,
      size: const Size(760, 900),
      seed: [
        makeTrack(
          'a',
          title: 'Second',
          artist: 'Ari',
          album: 'Blue Hour',
          trackNumber: 2,
        ),
        makeTrack(
          'b',
          title: 'First',
          artist: 'Ari',
          album: 'Blue Hour',
          trackNumber: 1,
        ),
      ],
      overrides: [
        fileSaverProvider.overrideWithValue(saver),
        playlistDownloaderProvider.overrideWithValue(
          PlaylistDownloader(
            readBytes: (path) async => Uint8List.fromList(utf8.encode(path)),
          ),
        ),
      ],
    );
    await tester.tap(find.text('Library'));
    await _settle(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Albums'));
    await _settle(tester);

    // Long press the cover.
    await tester.longPress(find.text('Blue Hour'));
    await _settle(tester);
    await tester.tap(find.text('Download album'));
    await _pumpUntil(tester, () => saver.saved.isNotEmpty);
    await _settle(tester);
    expect(saver.saved.keys.single, 'Ari - Blue Hour.zip');
    expect(find.text('Saved "Blue Hour" with 2 songs'), findsOneWidget);

    // The album's own page, in track order.
    saver.saved.clear();
    await tester.tap(find.text('Blue Hour'));
    await _settle(tester, 8);
    await tester.tap(find.byTooltip('Download "Blue Hour"'));
    await _pumpUntil(tester, () => saver.saved.isNotEmpty);
    final text = latin1.decode(saver.saved['Ari - Blue Hour.zip']!);
    expect(
      text.indexOf('01 - Ari - First.mp3'),
      allOf(greaterThan(0), lessThan(text.indexOf('02 - Ari - Second.mp3'))),
    );
    expect(text, contains('Ari - Blue Hour.m3u'));
  });
}
