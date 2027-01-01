import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:mixferry/app.dart';
import 'package:mixferry/core/playlist_link.dart';
import 'package:mixferry/data/backend.dart';
import 'package:mixferry/data/models.dart';
import 'package:mixferry/data/store.dart';
import 'package:mixferry/state/library.dart';
import 'package:mixferry/state/player.dart';
import 'package:mixferry/state/prefs.dart';
import 'package:mixferry/ui/theme.dart';
import 'package:mixferry/ui/track_list.dart';
import 'package:mixferry/ui/widgets.dart';
import 'package:provider/provider.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import 'fake_web_view.dart';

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
  final links = <String, PlaylistLink>{};
  final results = [_track('a', 'Yellow'), _track('b', 'Clocks'), _track('c', 'Fix You')];

  @override
  bool get onDevice => true;
  @override
  Accounts? get accounts => null;
  @override
  Future<List<Playlist>> fetchLibrary() async => [
    for (final id in lists.keys.toList().reversed)
      Playlist(
        id: id,
        from: links[id],
        title: names[id],
        status: ImportStatus.imported,
        sourceTotal: lists[id]!.length,
        tracks: lists[id]!.length,
      ),
  ];
  @override
  Future<List<Track>> fetchTracks(String id) async => [...lists[id]!];
  @override
  List<Source> get sources => Source.values;
  @override
  Future<String> requestImport(PlaylistLink link) async {
    names[link.id] = 'From ${link.source.label}';
    lists[link.id] = [...results];
    links[link.id] = link;
    return link.id;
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
  Future<String> Function()? get backUp => null;
  @override
  Future<int> Function(String)? get restore => null;
  @override
  Future<void> moveTrack(String id, String track, String? before) async {
    final list = lists[id]!;
    final song = list.firstWhere((t) => t.id == track);
    list.remove(song);
    list.insert(before == null ? list.length : list.indexWhere((t) => t.id == before), song);
  }
}

Widget _app(Backend backend, {Player? player, Prefs? prefs}) => MixferryApp(
  backend: backend,
  player: player,
  prefs: prefs,
  day: buildTheme(),
  night: buildTheme(brightness: Brightness.dark),
);

void main() {
  late _Memory memory;
  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    Player? player,
    _Memory? backend,
    Prefs? prefs,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Water that moves for ever would never settle.
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    memory = backend ?? _Memory();
    await tester.pumpWidget(_app(memory, player: player, prefs: prefs));
    await tester.pumpAndSettle();
  }

  Finder label(String text) => find.bySemanticsLabel(text);

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> bringOver(WidgetTester tester) async {
    await tester.enterText(find.byType(TextField), 'spotify:playlist:37i9dQZF1DXcBWIGoYBM5M');
    await tester.pump();
    await tap(tester, find.text('Bring it over from Spotify'));
  }

  testWidgets('refuses other links and brings a playlist over', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    expect(find.text('Bring a playlist across'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'https://example.com');
    await tap(tester, find.text('Bring it over'));
    expect(find.textContaining('not a playlist link'), findsOneWidget);

    await bringOver(tester);
    expect(find.text('From Spotify'), findsOneWidget);
    expect(find.text('3 songs, 13 min'), findsOneWidget);
    expect(find.text('Yellow'), findsOneWidget);

    await tap(tester, label('Playlist options'));
    expect(find.text('Update from Spotify'), findsOneWidget);
    await tap(tester, find.text('Remove'));
    await tap(tester, find.text('Remove it'));
    expect(find.text('Bring a playlist across'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('search, save in an own playlist, reorder, rename, take out', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    await tap(tester, find.text('Search'));
    await tester.enterText(find.byType(TextField), 'nothing');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.textContaining('No songs found'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'coldplay');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();

    await tap(tester, label('More for Yellow'));
    await tap(tester, find.text('Add to a playlist'));
    await tester.enterText(find.byType(TextField).last, 'Mine');
    await tap(tester, find.text('Create and add'));
    expect(find.text('Added to Mine.'), findsOneWidget);
    await tap(tester, find.widgetWithText(Pill, 'Mine'));
    expect(find.text('Already in Mine.'), findsOneWidget);
    await memory.addTrack('Mine', 'b');
    await memory.addTrack('Mine', 'c');

    await tap(tester, find.text('Library').last);
    await tap(tester, find.text('Mine'));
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

    await tap(tester, label('More for Clocks'));
    await tap(tester, find.text('Take out'));
    expect(saved(), ['Yellow', 'Fix You']);
    expect(find.text('Clocks'), findsNothing);

    await tap(tester, label('Playlist options'));
    await tap(tester, find.text('Rename'));
    await tester.enterText(find.byType(TextField), 'Ours');
    await tap(tester, find.text('Save'));
    expect(find.text('Ours'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('results stay when another page was open, and the words are remembered', (tester) async {
    final semantics = tester.ensureSemantics();
    final store = MemoryStore();
    await open(tester, prefs: await Prefs.open(store));
    await tap(tester, find.text('Search'));
    await tester.enterText(find.byType(TextField), 'coldplay');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tap(tester, find.text('Settings'));
    await tap(tester, find.text('Search'));
    expect(find.text('Fix You'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'coldplay');
    await tap(tester, find.text('Clear results'));
    expect(find.text('Fix You'), findsNothing);
    await tap(tester, find.widgetWithText(Pill, 'coldplay'));
    expect(find.text('Fix You'), findsOneWidget);
    expect((await Prefs.open(store)).recent, ['coldplay']);

    await tap(tester, find.text('Settings'));
    await tap(tester, find.text('Dark'));
    expect(Theme.of(tester.element(find.text('Dark'))).brightness, Brightness.dark);
    await tap(tester, find.text('Forget them'));
    (await Prefs.open(store)).showsVideo = true;
    final saved = await Prefs.open(store);
    expect(saved.showsVideo, isTrue);
    expect(saved.recent, isEmpty);
    expect(saved.theme, ThemeMode.dark);
    semantics.dispose();
  });

  testWidgets('sorts the library, starts an empty playlist, finds a song in a long one', (tester) async {
    final semantics = tester.ensureSemantics();
    final backend = _Memory();
    await backend.createPlaylist('Apple');
    await backend.createPlaylist('Zebra');
    backend.lists['Apple'] = [for (var i = 0; i < 12; i++) _track('s$i', 'Song $i')];
    await open(tester, backend: backend);
    double top(String name) => tester.getTopLeft(find.text(name)).dy;
    expect(top('Zebra'), lessThan(top('Apple')));
    await tap(tester, label('Sort playlists'));
    await tap(tester, find.text('By name'));
    expect(top('Apple'), lessThan(top('Zebra')));

    await tap(tester, find.text('Apple'));
    await tap(tester, label('Find in this playlist'));
    await tester.enterText(find.byType(TextField), 'song 11');
    await tester.pumpAndSettle();
    expect(find.text('Song 11'), findsOneWidget);
    expect(find.text('Song 1'), findsNothing);
    await tester.enterText(find.byType(TextField), 'xyz');
    await tester.pumpAndSettle();
    expect(find.textContaining('No song here matches'), findsOneWidget);

    await tap(tester, find.text('Library'));
    await tap(tester, label('Add a playlist'));
    await tester.enterText(find.byType(TextField).last, 'Fresh');
    await tap(tester, find.text('Create'));
    expect(memory.lists.keys, contains('Fresh'));
    expect(find.textContaining('No songs here yet'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a song without a video gets one that the user chooses', (tester) async {
    final semantics = tester.ensureSemantics();
    final backend = _Memory();
    backend.names['Mine'] = 'Mine';
    backend.lists['Mine'] = [_track('a', 'Yellow').resolved(TrackStatus.noMatch)];
    await open(tester, backend: backend);
    await tap(tester, find.text('Mine'));
    expect(find.text('No video found'), findsOneWidget);

    await tap(tester, label('Find a video for Yellow'));
    expect(find.text('On Spotify this song is 4:27 long.'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Yellow Coldplay');
    await tap(tester, find.text('Clocks'));
    expect(memory.lists['Mine']!.single.youtubeId, 'b');
    expect(find.text('No video found'), findsNothing);
    expect(find.text('Choose the right video'), findsNothing);
    semantics.dispose();
  });

  testWidgets('a choice that finishes late reaches the playlist that is open then', (tester) async {
    final semantics = tester.ensureSemantics();
    final backend = _Memory();
    await backend.createPlaylist('Mine');
    backend.lists['Mine'] = [for (final t in backend.results.take(2)) t.resolved(TrackStatus.noMatch)];
    await open(tester, backend: backend);
    Future<void> reopen() async {
      await tap(tester, find.text('Library').last);
      await tap(tester, find.text('Mine'));
    }

    Future<void> choose() async {
      memory.gate = Completer();
      await tap(tester, label('Find a video for Yellow'));
      await tap(tester, find.text('Fix You'));
    }

    // It fails after the user went on to another song: that panel stays, and the problem is shown.
    await tap(tester, find.text('Mine'));
    await choose();
    await tap(tester, label('Find a video for Clocks'));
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

  testWidgets('the wrong video of the current song changes in the player too', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
    final backend = _Memory()..names['Mine'] = 'Mine';
    final tracks = backend.lists['Mine'] = [...backend.results];
    final player = Player()..start('list', [...tracks], 1);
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
              slivers: [TrackList(tracks: tracks, onPlay: (_) {})],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, label('More for Clocks'));
    await tap(tester, find.text('Wrong video'));
    expect(find.text('In use'), findsOneWidget);
    final before = player.queue.play;
    await tap(tester, find.text('Fix You').first);
    expect((player.track!.id, player.track!.youtubeId), ('b', 'c'));
    expect(player.queue.play, greaterThan(before));

    await tap(tester, label('More for Yellow'));
    await tap(tester, find.text('Play next'));
    expect([for (final s in player.upcoming) s.track.title], ['Yellow', 'Fix You']);
    semantics.dispose();
  });

  testWidgets('a link that Spotify shares opens its playlist', (tester) async {
    final semantics = tester.ensureSemantics();
    const channel = 'com.mixferry.mixferry/share';
    Future<void> share(String text) async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        channel,
        const StandardMethodCodec().encodeMethodCall(MethodCall('shared', text)),
        (_) {},
      );
      await tester.pumpAndSettle();
    }

    await open(tester);
    await share('Listen: https://open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC');
    expect(find.textContaining('Only Spotify and YouTube playlists'), findsOneWidget);
    await share('My mix https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=abc');
    expect(find.text('From Spotify'), findsOneWidget);
    expect(find.text('3 songs, 13 min'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a YouTube link is pasted, named and brought over', (tester) async {
    final semantics = tester.ensureSemantics();
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => call.method == 'Clipboard.getData' && copied != null ? {'text': copied} : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await open(tester);
    await tap(tester, find.text('Paste'));
    expect(find.textContaining('nothing to paste'), findsOneWidget);
    copied = 'https://youtu.be/kPa7bsKwL-c';
    await tap(tester, find.text('Paste'));
    expect(find.textContaining('nothing to paste'), findsNothing);
    await tap(tester, label('Empty the field'));
    copied = 'https://youtube.com/playlist?list=PLMC9KNkIncKtPzgY-5rmhvj7fax8fdxoj&si=x';
    await tap(tester, find.text('Paste'));
    expect(find.textContaining('nothing to paste'), findsNothing);
    await tap(tester, label('Empty the field'));
    expect(find.text('Bring it over'), findsOneWidget);
    await tap(tester, find.text('Paste'));
    await tap(tester, find.text('Bring it over from YouTube'));
    expect(find.text('From YouTube'), findsOneWidget);
    expect(find.text('Yellow'), findsOneWidget);
    await tap(tester, label('Playlist options'));
    expect(find.text('Update from YouTube'), findsOneWidget);
    semantics.dispose();
  });

  // Newer phones draw their own buttons on top of the app.
  for (final (name, size, bars, scale) in const [
    ('a small phone', Size(360, 640), FakeViewPadding(top: 24, bottom: 48), 1.0),
    ('a phone with larger text', Size(360, 740), FakeViewPadding(top: 32, bottom: 48), 1.3),
    ('a tall phone', Size(412, 915), FakeViewPadding(top: 36, bottom: 24), 1.0),
    ('a phone on its side', Size(800, 360), FakeViewPadding(left: 32, top: 24, right: 48), 1.0),
    ('a tablet', Size(1280, 800), FakeViewPadding(top: 24, bottom: 48), 1.0),
  ]) {
    testWidgets('nothing lies under the buttons of $name', (tester) async {
      final semantics = tester.ensureSemantics();
      WebViewPlatform.instance = FakeWebViews();
      tester.view.padding = tester.view.viewPadding = bars;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final backend = _Memory();
      await backend.createPlaylist('Mine');
      backend.lists['Mine'] = [for (var i = 0; i < 30; i++) _track('s$i', 'Song $i')];
      final player = Player();
      await open(tester, size: size, backend: backend, player: player);
      final free = Rect.fromLTRB(bars.left, 0, size.width - bars.right, size.height - bars.bottom);

      void check(String where, {List<String> shown = const []}) {
        // What can be touched: every button that is on the screen at all.
        for (final e in find.byType(RoundButton).hitTestable().evaluate()) {
          final box = e.renderObject! as RenderBox;
          final middle = box.localToGlobal(box.size.center(Offset.zero));
          expect(free.contains(middle), isTrue, reason: '${(e.widget as RoundButton).label}, $where');
        }
        for (final text in shown) {
          final place = tester.getRect(find.text(text).last);
          expect(free.expandToInclude(place), free, reason: '$text, $where');
        }
      }

      check('library', shown: ['Library', 'Search', 'Settings', 'Mine']);
      await tap(tester, label('Add a playlist'));
      check('adding', shown: ['Paste', 'Bring it over']);
      await tap(tester, label('Add a playlist'));
      await tap(tester, find.text('Mine').last);
      player.start('Mine', backend.lists['Mine']!, 0);
      await tester.pumpAndSettle();
      check('playlist', shown: ['Play', 'Shuffle']);
      player.setFull(true);
      await tester.pumpAndSettle();
      check('player');
      expect(label('Shuffle').hitTestable(), findsWidgets);
      if (size.height > 480) check('player', shown: ['Add to a list', 'Wrong video', 'Sleep timer']);
      semantics.dispose();
    });
  }

  testWidgets('the typefaces come with the app', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    addTearDown(() => GoogleFonts.config.allowRuntimeFetching = true);
    await tester.runAsync(() async {
      buildTheme(
        fonts: GoogleFonts.instrumentSansTextTheme,
        display: (style) => GoogleFonts.shrikhand(textStyle: style),
      );
      await GoogleFonts.pendingFonts();
    });
  });

  testWidgets('a tablet shows the playlists in the side bar', (tester) async {
    await open(tester, size: const Size(1280, 800));
    await bringOver(tester);
    expect(find.text('Playlists'), findsOneWidget);
    expect(find.text('From Spotify'), findsNWidgets(2));
  });

  testWidgets('nothing overflows on a small phone with large text', (tester) async {
    final semantics = tester.ensureSemantics();
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final backend = _Memory();
    await backend.createPlaylist('A playlist with quite a long name');
    backend.lists.values.single.addAll([
      backend.results[0].resolved(TrackStatus.noMatch),
      backend.results[1],
    ]);
    await open(tester, size: const Size(320, 640), backend: backend);
    await tap(tester, label('Add a playlist'));
    await tap(tester, label('Add a playlist'));
    await tap(tester, find.textContaining('A playlist with'));
    await tap(tester, label('More for Clocks'));
    await tap(tester, find.text('Search').last);
    await tap(tester, find.text('Settings'));
    semantics.dispose();
  });

  testWidgets('playlists near each other have different colours', (tester) async {
    final backend = _Memory();
    for (var i = 0; i < 20; i++) {
      await backend.createPlaylist('Playlist $i');
    }
    final library = Library(backend);
    addTearDown(library.dispose);
    await library.refresh();
    final colours = [for (final p in library.playlists!) library.colourOf(p.id)!];
    for (var i = 0; i + 6 <= colours.length; i++) {
      expect(colours.sublist(i, i + 6).toSet(), hasLength(6));
    }
    // A new playlist does not change the colours of the others.
    await backend.createPlaylist('Another');
    await library.refresh();
    expect([for (final p in library.playlists!.skip(1)) library.colourOf(p.id)], colours);
  });

  test('text is readable on every colour', () {
    double contrast(Color a, Color b) {
      final x = a.computeLuminance(), y = b.computeLuminance();
      return (max(x, y) + 0.05) / (min(x, y) + 0.05);
    }

    for (final t in Tide.all) {
      expect(contrast(t.on, t.base), greaterThan(4.5), reason: 'title on ${t.base}');
      expect(contrast(t.muted, t.base), greaterThan(4.5), reason: 'line on ${t.base}');
      expect(contrast(Colors.white, t.deep), greaterThan(4.5), reason: 'white on ${t.deep}');
      expect(contrast(Colors.white, t.deepest), greaterThan(4.5), reason: 'white on ${t.deepest}');
      for (final p in [Palette.day, Palette.night]) {
        // The current song, where the water has reached.
        final water = Color.alphaBlend(t.base.withValues(alpha: 0.36), p.ground);
        expect(contrast(p.text, water), greaterThan(4.5), reason: 'current song in ${t.base}');
      }
    }
    for (final p in [Palette.day, Palette.night]) {
      for (final ground in [p.ground, p.surface, p.sky]) {
        for (final ink in [p.text, p.muted, p.negative, p.accent]) {
          expect(contrast(ink, ground), greaterThan(4.5), reason: '$ink on $ground');
        }
      }
      expect(contrast(p.noticeText, p.notice), greaterThan(4.5));
    }
  });
}
