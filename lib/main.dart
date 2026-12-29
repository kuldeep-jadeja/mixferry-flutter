import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'data/backend.dart';
import 'data/local_backend.dart';
import 'data/store.dart';
import 'data/supabase_backend.dart';
import 'state/player.dart';
import 'state/prefs.dart';
import 'ui/theme.dart';

/// Both values are public by design. Without them the app works on its own, on this phone.
const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _supabaseKey = String.fromEnvironment('SUPABASE_KEY');

Future<Backend> _openBackend(Directory folder) async {
  if (_supabaseUrl.isNotEmpty && _supabaseKey.isNotEmpty) {
    await Supabase.initialize(url: _supabaseUrl, publishableKey: _supabaseKey);
    return SupabaseBackend(Supabase.instance.client);
  }
  final backend = await LocalBackend.open(File('${folder.path}/library.json'));
  // The system may close an app in the background without a word.
  AppLifecycleListener(onHide: () => unawaited(backend.flush()));
  return backend;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The typefaces are in assets/fonts, so the app looks the same without a connection.
  GoogleFonts.config.allowRuntimeFetching = false;
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'Instrument Sans',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
    yield LicenseEntryWithLineBreaks(const [
      'Shrikhand',
    ], await rootBundle.loadString('assets/fonts/OFL-Shrikhand.txt'));
  });
  final folder = await getApplicationSupportDirectory();
  final store = FileStore(folder);
  final backend = await _openBackend(folder);
  final player = await Player.open(store);
  // The system may close an app in the background without a word.
  AppLifecycleListener(onHide: () => unawaited(player.flush()));
  ThemeData theme(Brightness brightness) => buildTheme(
    brightness: brightness,
    fonts: GoogleFonts.instrumentSansTextTheme,
    display: (style) => GoogleFonts.shrikhand(textStyle: style),
  );
  runApp(
    MixferryApp(
      backend: backend,
      prefs: await Prefs.open(store),
      player: player,
      day: theme(Brightness.light),
      night: theme(Brightness.dark),
    ),
  );
}
