import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../state/library.dart';
import '../state/player.dart';
import 'account_view.dart';
import 'icons.dart';
import 'nav.dart';
import 'player_panel.dart';
import 'theme.dart';

enum _Part { menu, main, player }

/// The menu, the page and the player. Pages change; the player stays.
class Shell extends StatelessWidget {
  const Shell({super.key});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final wide = width > 960;
    final hasPlayer = context.select<Player, bool>((p) => p.track != null);
    final full = context.select<Player, bool>((p) => p.full) && hasPlayer && !wide;
    final nav = context.read<Nav>();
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
        value: full ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        child: Scaffold(
          // The page moves up for the keyboard; the player stays behind it.
          resizeToAvoidBottomInset: false,
          body: CustomMultiChildLayout(
            delegate: _Layout(
              wide: wide,
              full: full,
              side: width > 1240 ? 232 : 200,
              playerSide: !hasPlayer
                  ? 0
                  : width > 1240
                  ? 392
                  : 332,
              keyboard: MediaQuery.viewInsetsOf(context).bottom,
            ),
            children: [
              LayoutId(
                id: _Part.main,
                child: ExcludeSemantics(
                  excluding: full,
                  child: ExcludeFocus(
                    excluding: full,
                    child: Navigator(
                      key: nav.key,
                      observers: [nav.observer],
                      onGenerateRoute: nav.build,
                    ),
                  ),
                ),
              ),
              LayoutId(
                id: _Part.menu,
                child: ExcludeSemantics(excluding: full, child: wide ? const _Sidebar() : const _TopBar()),
              ),
              LayoutId(
                id: _Part.player,
                child: PlayerPanel(
                  shape: wide
                      ? PanelShape.side
                      : full
                      ? PanelShape.full
                      : PanelShape.bottom,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Layout extends MultiChildLayoutDelegate {
  _Layout({
    required this.wide,
    required this.full,
    required this.side,
    required this.playerSide,
    required this.keyboard,
  });
  final bool wide, full;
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
    final menu = layoutChild(_Part.menu, BoxConstraints.tightFor(width: size.width));
    final player = layoutChild(
      _Part.player,
      full ? BoxConstraints.tight(size) : BoxConstraints(minWidth: size.width, maxWidth: size.width),
    );
    // Behind the large player the page keeps the whole height; nobody sees it.
    final covered = full ? 0.0 : max(player.height, keyboard);
    layoutChild(
      _Part.main,
      BoxConstraints.tight(Size(size.width, max(0, size.height - menu.height - covered))),
    );
    positionChild(_Part.menu, Offset.zero);
    positionChild(_Part.main, Offset(0, menu.height));
    positionChild(_Part.player, Offset(0, size.height - player.height));
  }

  @override
  bool shouldRelayout(_Layout old) =>
      wide != old.wide ||
      full != old.full ||
      side != old.side ||
      playerSide != old.playerSide ||
      keyboard != old.keyboard;
}

class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () => context.read<Nav>().go(libraryRoute),
    child: SizedBox(
      height: 44,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Mark(),
          const SizedBox(width: 10),
          Text('Mixferry', style: Theme.of(context).textTheme.titleLarge),
        ],
      ),
    ),
  );
}

class _MenuLink extends StatelessWidget {
  const _MenuLink(this.label, this.route);
  final String label;
  final String route;

  @override
  Widget build(BuildContext context) {
    final isOpen = context.select<Nav, bool>((nav) => nav.route == route);
    return Semantics(
      link: true,
      selected: isOpen,
      child: Material(
        color: isOpen ? context.palette.active : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.read<Nav>().go(route),
          child: Container(
            constraints: const BoxConstraints(minHeight: 40),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Align(
              alignment: Alignment.centerLeft,
              widthFactor: 1,
              heightFactor: 1,
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar();

  @override
  Widget build(BuildContext context) => Material(
    color: context.palette.surface,
    child: const SafeArea(
      bottom: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _Brand(),
                SizedBox(width: 8),
                Expanded(child: Align(alignment: Alignment.centerRight, child: AccountView(compact: true))),
              ],
            ),
            SizedBox(height: 4),
            Row(
              children: [
                _MenuLink('Library', libraryRoute),
                SizedBox(width: 4),
                _MenuLink('Search', searchRoute),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _Sidebar extends StatelessWidget {
  const _Sidebar();

  @override
  Widget build(BuildContext context) {
    final playlists = context.watch<Library>().playlists ?? const [];
    return Material(
      color: context.palette.surface,
      child: SafeArea(
        right: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: _Brand()),
              const SizedBox(height: 24),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    const _MenuLink('Library', libraryRoute),
                    const _MenuLink('Search', searchRoute),
                    if (playlists.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 24, 10, 6),
                        child: Text('Playlists', style: Theme.of(context).textTheme.labelMedium),
                      ),
                    for (final p in playlists) _MenuLink(p.name, Nav.playlist(p.id)),
                  ],
                ),
              ),
              const AccountView(compact: false),
            ],
          ),
        ),
      ),
    );
  }
}
