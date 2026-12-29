import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'data/backend.dart';
import 'data/store.dart';
import 'state/library.dart';
import 'state/player.dart';
import 'state/prefs.dart';
import 'state/search.dart';
import 'ui/nav.dart';
import 'ui/sea.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

class MixferryApp extends StatefulWidget {
  const MixferryApp({
    super.key,
    required this.backend,
    required this.day,
    required this.night,
    this.prefs,
    this.player,
  });
  final Backend backend;
  final ThemeData day, night;

  /// Without these two, the app starts as on its first day and remembers nothing.
  final Prefs? prefs;
  final Player? player;

  @override
  State<MixferryApp> createState() => _MixferryAppState();
}

class _MixferryAppState extends State<MixferryApp> {
  late final _prefs = widget.prefs ?? Prefs(MemoryStore());
  late final _player = widget.player ?? Player();

  @override
  Widget build(BuildContext context) => MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: _prefs),
      ChangeNotifierProvider.value(value: _player),
      ChangeNotifierProvider(create: (_) => Library(widget.backend, _prefs)),
      ChangeNotifierProvider(create: (context) => Search(context.read<Library>())),
      ChangeNotifierProvider(create: (_) => Nav()),
    ],
    child: Builder(
      builder: (context) => MaterialApp(
        title: 'Mixferry',
        debugShowCheckedModeBanner: false,
        theme: widget.day,
        darkTheme: widget.night,
        themeMode: context.select<Prefs, ThemeMode>((prefs) => prefs.theme),
        builder: (_, child) => NightTheme(
          data: widget.night,
          child: Sea(player: _player, child: child!),
        ),
        home: const Shell(),
      ),
    ),
  );
}
