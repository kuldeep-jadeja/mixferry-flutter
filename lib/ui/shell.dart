import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../state/library.dart';
import '../state/player.dart';
import 'icons.dart';
import 'nav.dart';
import 'player_panel.dart';
import 'theme.dart';

enum _Part { menu, main, player }

/// The menu, the page and the player. Pages change; the player stays.
class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  /// Links that another app, such as Spotify, shared with this one.
  static const _shared = MethodChannel('com.mixferry.mixferry/share');

  @override
  void initState() {
    super.initState();
    _shared.setMethodCallHandler((call) async {
      if (call.method == 'shared') await _receive(call.arguments as String?);
    });
    // The link that opened the app came before there was anyone to listen.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await _receive(await _shared.invokeMethod<String>('take'));
      } on MissingPluginException {
        // Tests, and phones where other apps cannot share with this one.
      }
    });
  }

  @override
  void dispose() {
    _shared.setMethodCallHandler(null);
    super.dispose();
  }

  Future<void> _receive(String? text) async {
    if (text == null || !mounted) return;
    final nav = context.read<Nav>();
    context.read<Player>().setFull(false);
    final playlist = await context.read<Library>().receive(text);
    // Without a playlist, the library page says what went wrong.
    playlist == null ? nav.go(libraryRoute) : nav.open(Nav.playlist(playlist));
  }

  @override
  Widget build(BuildContext context) {
    final Size(:width, :height) = MediaQuery.sizeOf(context);
    final wide = width > 960;
    final hasPlayer = context.select<Player, bool>((p) => p.track != null);
    // A phone on its side has no height for a player under the page.
    final beside = !wide && hasPlayer && width >= 600 && height < 480;
    final full = context.select<Player, bool>((p) => p.full) && hasPlayer && !wide;
    final bars = MediaQuery.paddingOf(context);
    final nav = context.read<Nav>();
    final listId = context.select<Player, String?>((p) => p.listId);
    final isDark = Tide.of(context.select<Library, int?>((l) => l.colourOf(listId))).isDark;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        final navigator = nav.key.currentState!;
        if (full) {
          context.read<Player>().setFull(false);
        } else if (navigator.canPop()) {
          navigator.pop();
        } else {
          SystemNavigator.pop();
        }
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        // The pages say this for themselves; this is for the large player.
        value: systemBars(isDark: isDark),
        child: Scaffold(
          // The page moves up for the keyboard; the player stays behind it.
          resizeToAvoidBottomInset: false,
          backgroundColor: Tide.ink,
          // Newer phones draw their own buttons on top of the app. Nothing of the app may be there, in any
          // layout, so the whole app ends above them.
          body: Padding(
            padding: EdgeInsets.only(bottom: bars.bottom),
            child: MediaQuery.removePadding(
              context: context,
              removeBottom: true,
              child: CustomMultiChildLayout(
                delegate: _Layout(
                  wide: wide,
                  beside: beside,
                  full: full,
                  side: (width > 1240 ? 232 : 200) + bars.left,
                  playerSide: !hasPlayer
                      ? 0
                      : (width > 1240
                                ? 392
                                : wide
                                ? 332
                                : 300) +
                            bars.right,
                  keyboard: MediaQuery.viewInsetsOf(context).bottom,
                ),
                children: [
                  LayoutId(
                    id: _Part.main,
                    child: ExcludeSemantics(
                      excluding: full,
                      child: ExcludeFocus(
                        excluding: full,
                        // What stands next to the page already keeps clear of that side.
                        child: _Inside(
                          left: wide,
                          right: hasPlayer && (wide || beside),
                          child: Navigator(
                            key: nav.key,
                            observers: [nav.observer],
                            onGenerateRoute: nav.build,
                          ),
                        ),
                      ),
                    ),
                  ),
                  LayoutId(
                    id: _Part.menu,
                    child: ExcludeSemantics(
                      excluding: full,
                      child: wide ? const _Sidebar() : _Inside(right: beside, child: const _Bar()),
                    ),
                  ),
                  LayoutId(
                    id: _Part.player,
                    child: PlayerPanel(
                      shape: full
                          ? PanelShape.full
                          : wide || beside
                          ? PanelShape.side
                          : PanelShape.bottom,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A part of the screen that does not reach the left or the right edge.
class _Inside extends StatelessWidget {
  const _Inside({this.left = false, this.right = false, required this.child});
  final bool left, right;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      MediaQuery.removePadding(context: context, removeLeft: left, removeRight: right, child: child);
}

class _Layout extends MultiChildLayoutDelegate {
  _Layout({
    required this.wide,
    required this.beside,
    required this.full,
    required this.side,
    required this.playerSide,
    required this.keyboard,
  });
  final bool wide, beside, full;
  final double side, playerSide, keyboard;

  @override
  void performLayout(Size size) {
    if (wide) {
      layoutChild(_Part.menu, BoxConstraints.tightFor(width: side, height: size.height));
      layoutChild(_Part.player, BoxConstraints.tightFor(width: playerSide, height: size.height));
      layoutChild(
        _Part.main,
        BoxConstraints.tightFor(width: size.width - side - playerSide, height: size.height - keyboard),
      );
      positionChild(_Part.menu, Offset.zero);
      positionChild(_Part.main, Offset(side, 0));
      positionChild(_Part.player, Offset(size.width - playerSide, 0));
      return;
    }
    if (beside && !full) {
      final width = size.width - playerSide;
      final menu = layoutChild(_Part.menu, BoxConstraints.tightFor(width: width));
      layoutChild(_Part.player, BoxConstraints.tightFor(width: playerSide, height: size.height));
      layoutChild(
        _Part.main,
        BoxConstraints.tight(Size(width, max(0, size.height - max(menu.height, keyboard)))),
      );
      positionChild(_Part.main, Offset.zero);
      positionChild(_Part.menu, Offset(0, size.height - menu.height));
      positionChild(_Part.player, Offset(width, 0));
      return;
    }
    final menu = layoutChild(_Part.menu, BoxConstraints.tightFor(width: size.width));
    final player = layoutChild(
      _Part.player,
      full ? BoxConstraints.tight(size) : BoxConstraints(minWidth: size.width, maxWidth: size.width),
    );
    // Behind the large player the page keeps its height; nobody sees it.
    final covered = full ? menu.height : max(menu.height + player.height, keyboard);
    layoutChild(_Part.main, BoxConstraints.tight(Size(size.width, max(0, size.height - covered))));
    positionChild(_Part.main, Offset.zero);
    positionChild(_Part.menu, Offset(0, size.height - menu.height));
    positionChild(_Part.player, Offset(0, full ? 0 : size.height - menu.height - player.height));
  }

  @override
  bool shouldRelayout(_Layout old) =>
      wide != old.wide ||
      beside != old.beside ||
      full != old.full ||
      side != old.side ||
      playerSide != old.playerSide ||
      keyboard != old.keyboard;
}

/// The pages of the menu.
const _pages = [
  ('Library', Glyph.library, libraryRoute),
  ('Search', Glyph.search, searchRoute),
  ('Settings', Glyph.settings, settingsRoute),
];

const _quiet = Color(0xFFA5B0B5);

/// The bottom of a phone.
class _Bar extends StatelessWidget {
  const _Bar();

  @override
  Widget build(BuildContext context) {
    final open = context.select<Nav, String>((nav) => Nav.tabOf(nav.route));
    return Material(
      color: Tide.ink,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              for (final (label, glyph, route) in _pages)
                Expanded(
                  child: MergeSemantics(
                    child: Semantics(
                      button: true,
                      selected: open == route,
                      child: InkResponse(
                        onTap: () => context.read<Nav>().go(route),
                        radius: 44,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              GlyphIcon(glyph, color: open == route ? Colors.white : _quiet, size: 22),
                              const SizedBox(height: 4),
                              Text(
                                label,
                                maxLines: 1,
                                style: Theme.of(context).textTheme.labelMedium!.copyWith(
                                  color: open == route ? Colors.white : _quiet,
                                  fontWeight: open == route ? FontWeight.w600 : null,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The side of a tablet.
class _Sidebar extends StatelessWidget {
  const _Sidebar();

  @override
  Widget build(BuildContext context) {
    final library = context.watch<Library>();
    final playlists = library.playlists ?? const [];
    return Material(
      color: Tide.ink,
      child: SafeArea(
        right: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 24, 12, 24),
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 10, bottom: 24),
              child: Row(
                children: [
                  const Mark(size: 32),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('Mixferry', style: context.display(22).copyWith(color: Colors.white)),
                  ),
                ],
              ),
            ),
            for (final (label, glyph, route) in _pages)
              _SideLink(label, route, sign: GlyphIcon(glyph, color: Colors.white, size: 20)),
            if (playlists.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 24, 10, 6),
                child: Text(
                  'Playlists',
                  style: Theme.of(context).textTheme.labelMedium!.copyWith(color: _quiet, fontSize: 13),
                ),
              ),
            for (final p in playlists)
              _SideLink(
                p.name,
                Nav.playlist(p.id),
                sign: Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    color: Tide.of(library.colourOf(p.id)).base,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SideLink extends StatelessWidget {
  const _SideLink(this.label, this.route, {required this.sign});
  final String label;
  final String route;
  final Widget sign;

  @override
  Widget build(BuildContext context) {
    final isOpen = context.select<Nav, bool>((nav) => nav.route == route);
    return Semantics(
      link: true,
      selected: isOpen,
      child: Material(
        color: isOpen ? const Color(0xFF2B353A) : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.read<Nav>().go(route),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
            child: Row(
              children: [
                sign,
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelLarge!.copyWith(color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
