import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'data/backend.dart';
import 'state/library.dart';
import 'state/player.dart';
import 'ui/nav.dart';
import 'ui/shell.dart';

class MixferryApp extends StatelessWidget {
  const MixferryApp({super.key, required this.backend, required this.theme});
  final Backend backend;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) => MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => Library(backend)),
      ChangeNotifierProvider(create: (_) => Player()),
      ChangeNotifierProvider(create: (_) => Nav()),
    ],
    child: MaterialApp(
      title: 'Mixferry',
      debugShowCheckedModeBanner: false,
      theme: theme,
      home: const Shell(),
    ),
  );
}
