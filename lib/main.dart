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
import 'data/supabase_backend.dart';
import 'ui/theme.dart';

/// Both values are public by design. Without them the app works on its own, on this phone.
const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _supabaseKey = String.fromEnvironment('SUPABASE_KEY');

Future<Backend> _openBackend() async {
  if (_supabaseUrl.isNotEmpty && _supabaseKey.isNotEmpty) {
    await Supabase.initialize(url: _supabaseUrl, publishableKey: _supabaseKey);
    return SupabaseBackend(Supabase.instance.client);
  }
  final folder = await getApplicationSupportDirectory();
  final backend = await LocalBackend.open(File('${folder.path}/library.json'));
  // The system may close an app in the background without a word.
  AppLifecycleListener(onHide: () => unawaited(backend.flush()));
  return backend;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The typeface is in assets/fonts, so the app looks the same without a connection.
  GoogleFonts.config.allowRuntimeFetching = false;
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'Instrument Sans',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  final backend = await _openBackend();
  runApp(
    MixferryApp(
      backend: backend,
      theme: buildTheme(fonts: GoogleFonts.instrumentSansTextTheme),
    ),
  );
}
