import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mixferry/data/backend.dart';
import 'package:mixferry/data/local_backend.dart';
import 'package:mixferry/data/models.dart';
import 'package:mixferry/data/youtube_search.dart';

import 'fakes.dart';

void main() {
  late Directory folder;
  late File file;
  late FakeSites sites;

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('mixferry');
    file = File('${folder.path}/library.json');
    sites = FakeSites();
  });
  final opened = <LocalBackend>[];
  tearDown(() async {
    for (final b in opened) {
      await b.flush();
    }
    opened.clear();
    await folder.delete(recursive: true);
  });

  Future<LocalBackend> open() async {
    final b = await LocalBackend.open(
      file,
      client: sites.client,
      rest: const Duration(milliseconds: 1),
    );
    opened.add(b);
    return b;
  }

  Future<Playlist> settled(LocalBackend b, String id) async {
    for (var i = 0; i < 400; i++) {
      final p = (await b.fetchLibrary()).firstWhere((p) => p.id == id);
      if (!p.isMoving) return p;
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    fail('The playlist never settled');
  }

  Future<SearchAnswer> search(LocalBackend b, String q) => b.search(q, cancelled: () => false);
  Matcher says(String text) => throwsA(isA<UserError>().having((e) => e.message, 'message', contains(text)));

  test('imports a playlist, finds the videos and keeps both', () async {
    var b = await open();
    final id = await b.requestImport(playlistId);
    final p = await settled(b, id);
    expect((p.title, p.madeBy, p.tracks, p.noMatch, p.sourceTotal), ('My mix', 'Kai', 3, 0, 3));
    final tracks = await b.fetchTracks(id);
    expect(tracks.map((t) => t.youtubeId), songs.map((s) => s.id));
    expect(tracks.first.album, 'Album');

    await b.flush();
    b = await open();
    expect((await b.fetchTracks(id)).map((t) => t.title), songs.map((s) => s.title));
  });

  test('says when a song has no video, and tries again on an update', () async {
    sites.music = songs.take(2).toList();
    final b = await open();
    final id = await b.requestImport(playlistId);
    expect((await settled(b, id)).noMatch, 1);
    sites.music = songs;
    expect(await b.requestImport(playlistId), id);
    expect((await settled(b, id)).noMatch, 0);
  });

  test('a private playlist fails with a reason', () async {
    sites.playlist = null;
    final b = await open();
    final p = await settled(b, await b.requestImport(playlistId));
    expect(p.status, ImportStatus.failed);
    expect(p.error, contains('public on Spotify'));
  });

  test('goes on after the app was closed in the middle', () async {
    // YouTube refuses, so the songs are still waiting when the app closes.
    sites.youtubeStatus = 429;
    var b = await open();
    final id = await b.requestImport(playlistId);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect((await b.fetchLibrary()).single.pending, 3);
    expect(sites.searches, 1, reason: 'a refusal must stop the searching');
    await b.flush();
    sites.youtubeStatus = 200;
    b = await open();
    expect((await settled(b, id)).noMatch, 0);
  });

  test('being offline does not turn songs into "no video"', () async {
    final b = await open();
    sites.youtubeStatus = 200;
    final id = await b.requestImport(playlistId);
    while ((await b.fetchLibrary()).single.status == ImportStatus.queued) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    sites.offline = true;
    await Future<void>.delayed(const Duration(milliseconds: 60));
    sites.offline = false;
    expect((await settled(b, id)).noMatch, 0);
  });

  // No pause after opening: a search at that very moment once waited forever.
  test('searches once and remembers the answer', () async {
    final b = await open();
    final found = await search(b, '  Coldplay ');
    expect(found.results.map((t) => t.title), ['Yellow', 'Clocks']);
    await search(b, 'coldplay');
    expect(sites.searches, 1);
    sites.offline = true;
    await expectLater(search(b, 'halo'), says('connection'));
  });

  test('the user can choose the video of a song', () async {
    sites.music = songs.take(2).toList();
    var b = await open();
    final id = await b.requestImport(playlistId);
    await settled(b, id);
    final halo = (await b.fetchTracks(id)).last;
    expect((halo.status, b.canChooseVideo(halo)), (TrackStatus.noMatch, true));

    final found = await b.search('coldplay', videos: true, cancelled: () => false);
    expect(b.canChooseVideo(found.results.first), isFalse, reason: 'a search result is its video');
    sites.blocked.add('aaaaaaaaaaa');
    await expectLater(b.chooseVideo(halo.id, found.id, 'aaaaaaaaaaa'), says('does not allow'));
    await expectLater(b.chooseVideo(halo.id, 'other', 'bbbbbbbbbbb'), says('too old'));
    expect((await b.chooseVideo(halo.id, found.id, 'bbbbbbbbbbb')).title, 'Halo');
    expect((await b.fetchLibrary()).single.noMatch, 0);

    // The choice survives closing the app and an update from Spotify, also when a better match exists.
    await b.flush();
    sites.music = songs;
    b = await open();
    await b.requestImport(playlistId);
    await settled(b, id);
    expect((await b.fetchTracks(id)).last.youtubeId, 'bbbbbbbbbbb');
  });

  test('a search for a video has room for ordinary videos', () async {
    sites.music = [
      for (var i = 0; i < 20; i++) (id: 'song$i', title: 'Halo', artist: 'Beyoncé', seconds: 261),
    ];
    sites.videos = [
      (id: 'song0', title: 'Halo', artist: 'Beyoncé', seconds: 261),
      (id: 'live', title: 'Halo (Live)', artist: 'A fan', seconds: 300),
    ];
    final b = await open();
    final found = await b.search('halo', videos: true, cancelled: () => false);
    expect(found.results.map((t) => t.youtubeId), ['song0', 'song1', 'song2', 'song3', 'song4', 'live']);
    // The ordinary search keeps its own answer.
    expect((await search(b, 'halo')).results, hasLength(20));
  });

  test('own playlists: add, move, remove, rename', () async {
    final b = await open();
    final id = await b.createPlaylist(' Mine ');
    final found = await search(b, 'coldplay halo');
    for (final t in found.results) {
      expect(await b.addSearchResult(id, found.id, t.youtubeId!), isTrue);
    }
    expect(await b.addSearchResult(id, found.id, found.results.first.youtubeId!), isFalse);
    Future<List<String>> titles() async => [for (final t in await b.fetchTracks(id)) t.title];
    expect(await titles(), ['Yellow', 'Clocks', 'Halo']);

    final ids = [for (final t in await b.fetchTracks(id)) t.id];
    await b.moveTrack(id, ids[2], ids[0]);
    expect(await titles(), ['Halo', 'Yellow', 'Clocks']);
    await b.moveTrack(id, ids[2], null);
    expect(await titles(), ['Yellow', 'Clocks', 'Halo']);
    await b.removeTrack(id, ids[1]);
    expect(await titles(), ['Yellow', 'Halo']);

    await b.renamePlaylist(id, 'Ours');
    expect((await b.fetchLibrary()).single.title, 'Ours');
    await expectLater(b.renamePlaylist(id, '  '), says('1 to 100'));

    // The same video from Spotify counts as the same song.
    final imported = await b.requestImport(playlistId);
    await settled(b, imported);
    final yellow = (await b.fetchTracks(imported)).first;
    expect(await b.addTrack(id, yellow.id), isFalse);

    await b.removePlaylist(id);
    expect((await b.fetchLibrary()).map((p) => p.id), [imported]);
  });

  test('sets a damaged file aside', () async {
    await file.writeAsString('{"playlists": [');
    final b = await open();
    expect(await b.fetchLibrary(), isEmpty);
    expect(File('${file.path}.damaged').existsSync(), isTrue);
  });

  test('reads video titles and lengths', () {
    final read = readVideoTitle('Queen – Bohemian Rhapsody (Official Video)', ['Queen']);
    expect((read.title, read.credit.single), ('Bohemian Rhapsody', 'Queen'));
    expect(parseClock('1:02:03'), 3723000);
    expect(parseClock('Coldplay'), isNull);
  });
}
