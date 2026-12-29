import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:mixferry/app.dart';
import 'package:mixferry/data/backend.dart';
import 'package:mixferry/data/models.dart';
import 'package:mixferry/state/library.dart';
import 'package:mixferry/state/player.dart';
import 'package:mixferry/ui/theme.dart';
import 'package:mixferry/ui/track_list.dart';
import 'package:mixferry/ui/widgets.dart';
import 'package:provider/provider.dart';

Track _track(String id, String title) => Track(
  id: id,
  title: title,
  artists: const ['Coldplay'],
  durationMs: 267000,
  status: TrackStatus.matched,
  youtubeId: id,
);

/// Answers at once, from memory.
class _Memory implements Backend {
  final names = <String, String?>{};
  final lists = <String, List<Track>>{};
  final results = [_track('a', 'Yellow'), _track('b', 'Clocks'), _track('c', 'Fix You')];

  @override
  bool get onDevice => true;
  @override
  Accounts? get accounts => null;
  @override
  Future<List<Playlist>> fetchLibrary() async => [
    for (final id in lists.keys)
      Playlist(
        id: id,
        spotifyId: id.length == 22 ? id : null,
        title: names[id],
        status: ImportStatus.imported,
        sourceTotal: lists[id]!.length,
        tracks: lists[id]!.length,
      ),
  ];
  @override
  Future<List<Track>> fetchTracks(String id) async => [...lists[id]!];
  @override
  Future<String> requestImport(String id) async {
    names[id] = 'From Spotify';
    lists[id] = [...results];
    return id;
  }

  @override
  Future<SearchAnswer> search(
    String query, {
    bool videos = false,
    required bool Function() cancelled,
  }) async => SearchAnswer(query, query == 'nothing' ? const [] : results);

  @override
  bool canChooseVideo(Track track) => true;

  /// Holds back the answer to a choice.
  Completer<void>? gate;
  @override
  Future<Track> chooseVideo(String trackId, String searchId, String youtubeId) async {
    await gate?.future;
    late Track chosen;
    for (final list in lists.values) {
      final at = list.indexWhere((t) => t.id == trackId);
      if (at >= 0) chosen = list[at] = list[at].resolved(TrackStatus.matched, youtubeId: youtubeId);
    }
    return chosen;
  }

  @override
  Future<String> createPlaylist(String title) async {
    names[title] = title;
    lists[title] = [];
    return title;
  }

  @override
  Future<void> renamePlaylist(String id, String title) async => names[id] = title;
  @override
  Future<void> removePlaylist(String id) async => lists.remove(id);
  @override
  Future<bool> addTrack(String id, String track) async {
    if (lists[id]!.any((t) => t.id == track)) return false;
    lists[id]!.add(results.firstWhere((t) => t.id == track));
    return true;
  }

  @override
  Future<bool> addSearchResult(String id, String search, String video) => addTrack(id, video);
  @override
  Future<void> removeTrack(String id, String track) async => lists[id]!.removeWhere((t) => t.id == track);
  @override
  Future<void> moveTrack(String id, String track, String? before) async {
    final list = lists[id]!;
    final song = list.firstWhere((t) => t.id == track);
    list.remove(song);
    list.insert(before == null ? list.length : list.indexWhere((t) => t.id == before), song);
  }
}

void main() {
  late _Memory memory;
  Future<void> open(WidgetTester tester, {Size size = const Size(390, 844)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    memory = _Memory();
    await tester.pumpWidget(MixferryApp(backend: memory, theme: buildTheme()));
    await tester.pumpAndSettle();
  }

  Finder label(String text) => find.bySemanticsLabel(text);

  testWidgets('refuses other links and brings a playlist over', (tester) async {
    await open(tester);
    expect(find.text('Bring a Spotify playlist across'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'https://example.com');
    await tester.tap(find.text('Bring it over'));
    await tester.pumpAndSettle();
    expect(find.textContaining('not a Spotify playlist link'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'spotify:playlist:37i9dQZF1DXcBWIGoYBM5M');
    await tester.tap(find.text('Bring it over'));
    await tester.pumpAndSettle();
    expect(find.text('From Spotify'), findsOneWidget);
    expect(find.text('3 songs, 13 min'), findsOneWidget);
    expect(find.text('Yellow'), findsOneWidget);
    expect(find.text('Update from Spotify'), findsOneWidget);

    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove it'));
    await tester.pumpAndSettle();
    expect(find.text('Bring a Spotify playlist across'), findsOneWidget);
  });

  testWidgets('search, save in an own playlist, reorder, rename, take out', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'nothing');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.textContaining('No songs found'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'coldplay');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    await tester.tap(label('Add Yellow to a playlist'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Mine');
    await tester.tap(find.text('Create and add'));
    await tester.pumpAndSettle();
    expect(find.text('Added to Mine.'), findsOneWidget);
    await tester.tap(find.widgetWithText(Pill, 'Mine'));
    await tester.pumpAndSettle();
    expect(find.text('Already in Mine.'), findsOneWidget);
    await memory.addTrack('Mine', 'b');
    await memory.addTrack('Mine', 'c');

    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mine'));
    await tester.pumpAndSettle();
    List<String> saved() => [for (final t in memory.lists['Mine']!) t.title];
    expect(saved(), ['Yellow', 'Clocks', 'Fix You']);

    final handle = await tester.startGesture(tester.getCenter(label('Move Yellow, 1 of 3')));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 8; i++) {
      await handle.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await handle.up();
    await tester.pumpAndSettle();
    expect(saved(), ['Clocks', 'Yellow', 'Fix You']);

    await tester.tap(label('Take Clocks out of this playlist'));
    await tester.pumpAndSettle();
    expect(saved(), ['Yellow', 'Fix You']);
    expect(find.text('Clocks'), findsNothing);

    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Ours');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Ours'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a song without a video gets one that the user chooses', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    memory.names['Mine'] = 'Mine';
    memory.lists['Mine'] = [_track('a', 'Yellow').resolved(TrackStatus.noMatch)];
    await tester.enterText(find.byType(TextField), 'spotify:playlist:37i9dQZF1DXcBWIGoYBM5M');
    await tester.tap(find.text('Bring it over'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mine'));
    await tester.pumpAndSettle();
    expect(find.text('No video found'), findsOneWidget);

    await tester.tap(label('Choose a video for Yellow'));
    await tester.pumpAndSettle();
    expect(find.text('On Spotify this song is 4:27 long.'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Yellow Coldplay');
    await tester.tap(find.text('Clocks'));
    await tester.pumpAndSettle();
    expect(memory.lists['Mine']!.single.youtubeId, 'b');
    expect(find.text('No video found'), findsNothing);
    expect(find.text('Choose the right video'), findsNothing);
    semantics.dispose();
  });

  testWidgets('a choice that finishes late reaches the playlist that is open then', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    await memory.createPlaylist('Mine');
    memory.lists['Mine'] = [
      for (final t in memory.results.take(2)) t.resolved(TrackStatus.noMatch),
    ];
    await tester.enterText(find.byType(TextField), 'spotify:playlist:37i9dQZF1DXcBWIGoYBM5M');
    await tester.tap(find.text('Bring it over'));
    await tester.pumpAndSettle();
    Future<void> reopen() async {
      await tester.tap(find.text('Library'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mine'));
      await tester.pumpAndSettle();
    }

    Future<void> choose() async {
      memory.gate = Completer();
      await tester.ensureVisible(label('Choose a video for Yellow'));
      await tester.pumpAndSettle();
      await tester.tap(label('Choose a video for Yellow'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fix You'));
      await tester.pumpAndSettle();
    }

    // It fails after the user went on to another song: that panel stays, and the problem is shown.
    await reopen();
    await choose();
    // The open panel pushed the next song off the screen.
    await tester.ensureVisible(label('Choose a video for Clocks'));
    await tester.pumpAndSettle();
    await tester.tap(label('Choose a video for Clocks'));
    await tester.pumpAndSettle();
    memory.gate!.completeError(const UserError('Not this one'));
    await tester.pumpAndSettle();
    expect(find.text('Not this one'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Clocks Coldplay');

    // It works after the user left and came back.
    await choose();
    await reopen();
    expect(find.text('No video found'), findsNWidgets(2));
    memory.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('No video found'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('the current song offers another video, and the player switches to it', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
    final backend = _Memory();
    final tracks = [...backend.results];
    final player = Player()..start('list', tracks, 1);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => Library(backend)),
          ChangeNotifierProvider.value(value: player),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          home: Material(
            child: CustomScrollView(
              slivers: [
                TrackList(
                  tracks: tracks,
                  onPlay: (_) {},
                  onRemove: (_) {},
                  onMove: (_, _) {},
                  canChoose: (_) => true,
                  onChoose: (track, _, id) async =>
                      player.replaceVideo(track.resolved(TrackStatus.matched, youtubeId: id)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(label('Choose another video for Yellow'), findsNothing);
    await tester.tap(label('Choose another video for Clocks'));
    await tester.pumpAndSettle();
    expect(find.text('In use'), findsOneWidget);
    final before = player.queue.play;
    await tester.tap(find.text('Fix You').first);
    await tester.pumpAndSettle();
    expect((player.track!.id, player.track!.youtubeId), ('b', 'c'));
    expect(player.queue.play, greaterThan(before));
    semantics.dispose();
  });

  testWidgets('the typeface comes with the app', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    addTearDown(() => GoogleFonts.config.allowRuntimeFetching = true);
    await tester.runAsync(() async {
      buildTheme(fonts: GoogleFonts.instrumentSansTextTheme);
      await GoogleFonts.pendingFonts();
    });
  });

  testWidgets('a tablet shows the playlists in the side bar', (tester) async {
    await open(tester, size: const Size(1280, 800));
    await tester.enterText(find.byType(TextField), 'spotify:playlist:37i9dQZF1DXcBWIGoYBM5M');
    await tester.tap(find.text('Bring it over'));
    await tester.pumpAndSettle();
    expect(find.text('Playlists'), findsOneWidget);
    expect(find.text('From Spotify'), findsNWidgets(2));
  });
}
