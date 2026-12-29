import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mixferry/data/backend.dart';
import 'package:mixferry/data/models.dart';
import 'package:mixferry/data/store.dart';
import 'package:mixferry/state/library.dart';
import 'package:mixferry/state/player.dart';
import 'package:mixferry/state/prefs.dart';
import 'package:mixferry/ui/player_panel.dart';
import 'package:mixferry/ui/sea.dart';
import 'package:mixferry/ui/theme.dart';
import 'package:provider/provider.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import 'fake_web_view.dart';

/// Android 14 makes small text much larger and large text only a little.
class _AndroidScaler extends TextScaler {
  const _AndroidScaler();
  @override
  double scale(double size) => size * max(1, 2.15 - size / 44);
  @override
  double get textScaleFactor => 2;
}

/// The player only asks it whether another video can be chosen.
class _Backend implements Backend {
  @override
  Accounts? get accounts => null;
  @override
  bool canChooseVideo(Track track) => true;
  @override
  Future<List<Playlist>> fetchLibrary() async => const [];
  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Track _song(String id) => Track(
  id: id,
  title: 'A song with quite a long name $id',
  artists: const ['The Artist', 'Somebody Else'],
  durationMs: 267000,
  status: TrackStatus.matched,
  youtubeId: id,
);

void main() {
  late FakeWebViews views;
  late Player player;
  late Prefs prefs;
  late Library library;

  setUp(() {
    views = FakeWebViews();
    WebViewPlatform.instance = views;
    player = Player()..start('list', [_song('a'), _song('b'), _song('c'), _song('d')], 0);
    prefs = Prefs(MemoryStore());
    library = Library(_Backend());
  });

  Future<void> show(
    WidgetTester tester,
    PanelShape shape, {
    Size size = const Size(390, 844),
    double? width,
    TextScaler scaler = TextScaler.noScaling,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: player),
          ChangeNotifierProvider.value(value: prefs),
          ChangeNotifierProvider.value(value: library),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: scaler, disableAnimations: true),
            child: NightTheme(
              data: buildTheme(brightness: Brightness.dark),
              child: Sea(player: player, child: child!),
            ),
          ),
          home: Material(
            child: Align(
              alignment: Alignment.bottomRight,
              child: SizedBox(
                width: width,
                child: PlayerPanel(shape: shape),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tell(WidgetTester tester, String message) async {
    views.tell(message);
    await tester.pumpAndSettle();
  }

  testWidgets('one video plays through every shape, as image and as video', (tester) async {
    await show(tester, PanelShape.bottom);
    await tell(tester, 'ready');
    await tell(tester, 'playing');
    expect(find.text('Image'), findsNothing);
    await tester.tap(find.bySemanticsLabel(RegExp('Open the large player')));
    expect(player.full, isTrue);

    await show(tester, PanelShape.full);
    expect(prefs.showsVideo, isFalse);
    await tester.tap(find.text('Video'));
    await tester.pumpAndSettle();
    expect(prefs.showsVideo, isTrue);
    await tester.tap(find.text('Image'));
    await tester.pumpAndSettle();
    expect(prefs.showsVideo, isFalse);

    await show(tester, PanelShape.side, size: const Size(1280, 800), width: 332);
    await tester.tap(find.text('Show video'));
    await tester.pumpAndSettle();
    expect(find.text('Show image'), findsOneWidget);
    await show(tester, PanelShape.bottom);

    expect((views.made, views.mounted), (1, 1));
    expect(views.scripts.where((script) => script.contains('loadVideoById')), hasLength(1));
  });

  testWidgets('a video that does not start says so, also in the small player', (tester) async {
    await show(tester, PanelShape.bottom);
    await tell(tester, 'ready');
    await tester.pump(const Duration(seconds: 14));
    expect(find.text('The song has not started.'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('The song has not started.'), findsOneWidget);
    player.next();
    await tester.pump();
    expect(find.text('The song has not started.'), findsNothing);
    await tell(tester, 'playing');
    await tester.pump(const Duration(seconds: 20));
    expect(find.text('The song has not started.'), findsNothing);
  });

  testWidgets('the small player tries again when YouTube did not load', (tester) async {
    await show(tester, PanelShape.bottom);
    await tell(tester, 'unavailable');
    expect(find.text('YouTube did not load.'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Try again'));
    await tester.pumpAndSettle();
    expect(views.made, 2);
    expect(find.text('YouTube did not load.'), findsNothing);
  });

  for (final (name, scaler) in const [
    ('normal text', TextScaler.noScaling),
    ('large text', TextScaler.linear(2)),
    ('the largest text', TextScaler.linear(3.1)),
    ('large text of Android 14', _AndroidScaler()),
  ]) {
    testWidgets('the player fits with $name', (tester) async {
      // An overflow fails the test.
      Future<void> all() async {
        await show(tester, PanelShape.bottom, size: const Size(320, 568), scaler: scaler);
        await show(tester, PanelShape.bottom, size: const Size(700, 900), scaler: scaler);
        for (final asVideo in const [false, true]) {
          prefs.showsVideo = asVideo;
          await show(tester, PanelShape.full, size: const Size(320, 568), scaler: scaler);
          await show(tester, PanelShape.full, size: const Size(667, 375), scaler: scaler);
          await show(tester, PanelShape.side, size: const Size(1280, 800), width: 332, scaler: scaler);
        }
      }

      await all();
      await tell(tester, 'ready');
      await tell(tester, 'error');
      await all();
    });
  }
}
