import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The colours around the playlists. The playlists bring their own: see [Tide].
class Palette extends ThemeExtension<Palette> {
  const Palette({
    required this.sky,
    required this.ground,
    required this.surface,
    required this.active,
    required this.control,
    required this.text,
    required this.muted,
    required this.accent,
    required this.negative,
    required this.notice,
    required this.noticeText,
  });

  static const day = Palette(
    sky: Color(0xFFE3F1F6),
    ground: Color(0xFFFFFFFF),
    surface: Color(0xFFEFF5F7),
    active: Color(0xFFCBDDE4),
    control: Color(0xFF7A898F),
    text: Tide.ink,
    muted: Color(0xFF4D5A60),
    accent: Color(0xFF0F5C56),
    negative: Color(0xFFA8261B),
    notice: Color(0xFFFFF1CC),
    noticeText: Color(0xFF5A3A05),
  );

  static const night = Palette(
    sky: Color(0xFF0C2A35),
    ground: Color(0xFF14191C),
    surface: Color(0xFF20282C),
    // Light on top of whatever is there: the water of the player has many colours.
    active: Color(0x26FFFFFF),
    control: Color(0xFF7D8B91),
    text: Color(0xFFF3F6F7),
    muted: Color(0xFFAEBAC0),
    accent: Color(0xFF93DFC3),
    negative: Color(0xFFFFB3A8),
    notice: Color(0xFF3B2E10),
    noticeText: Color(0xFFFFDF9A),
  );

  /// Behind the titles of the pages that belong to no playlist.
  final Color sky;
  final Color ground, surface, active, control, text, muted, accent, negative, notice, noticeText;

  @override
  Palette copyWith() => this;
  @override
  Palette lerp(Palette? other, double t) => t < 0.5 ? this : other ?? this;
}

extension PaletteOf on BuildContext {
  Palette get palette => Theme.of(this).extension<Palette>()!;
}

/// The colour of one playlist, from the surface of the water down.
class Tide {
  const Tide(this.base, this.on, this.muted, this.deep, this.deepest);

  /// Text on light colours, and the bottom of the sea. It stays the same at night.
  static const ink = Color(0xFF12181B);

  final Color base;

  /// Text on [base], and quieter text.
  final Color on, muted;

  /// White text is readable on both.
  final Color deep, deepest;

  bool get isDark => on != ink;

  static const _white = Color(0xFFFFFFFF);

  /// For what comes from no playlist.
  static const harbour = Tide(
    Color(0xFF0F5C56),
    _white,
    Color(0xFFB4DAD5),
    Color(0xFF0A4440),
    Color(0xFF073330), //
  );

  static const all = [
    Tide(Color(0xFFFF6B4A), ink, Color(0xFF4A1A0E), Color(0xFFC2361A), Color(0xFF7C1F10)),
    Tide(Color(0xFF2541C8), _white, Color(0xFFCBD4FB), Color(0xFF1B3099), Color(0xFF132269)),
    Tide(Color(0xFFFFB91F), ink, Color(0xFF4D3A08), Color(0xFF915700), Color(0xFF5E3800)),
    Tide(Color(0xFF651D49), _white, Color(0xFFE8C2D9), Color(0xFF4B1436), Color(0xFF340D25)),
    Tide(Color(0xFF6CC3EE), ink, Color(0xFF0F3B52), Color(0xFF1D6890), Color(0xFF12435E)),
    harbour,
    Tide(Color(0xFFFFA3C4), ink, Color(0xFF5A1F38), Color(0xFFAB2C60), Color(0xFF6F1A3D)),
    Tide(Color(0xFF93DFC3), ink, Color(0xFF1B4A39), Color(0xFF1D6E54), Color(0xFF134534)),
  ];

  static Tide of(int? colour) => colour == null ? harbour : all[colour];
}

/// White or dark signs next to the clock of the phone. The bottom of the app is always dark, and so are
/// the phone's own buttons there.
SystemUiOverlayStyle systemBars({required bool isDark}) =>
    (isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
      systemNavigationBarColor: Tide.ink,
      systemNavigationBarIconBrightness: Brightness.light,
      systemNavigationBarContrastEnforced: false,
    );

/// The painted letters of titles. They have one weight.
extension DisplayOf on BuildContext {
  TextStyle display(double size) =>
      Theme.of(this).textTheme.displaySmall!.copyWith(fontSize: size, height: 1.16);
}

/// [fonts] and [display] set the typefaces; tests leave them out.
ThemeData buildTheme({
  Brightness brightness = Brightness.light,
  TextTheme Function(TextTheme)? fonts,
  TextStyle Function(TextStyle)? display,
}) {
  final p = brightness == Brightness.light ? Palette.day : Palette.night;
  final ink = p.text;
  const medium = FontWeight.w500;
  const semi = FontWeight.w600;
  // Every weight is named here: the typeface has one file for each, and a page cannot make one up.
  var text = TextTheme(
    displaySmall: TextStyle(fontWeight: FontWeight.w400, letterSpacing: 0, color: ink),
    titleLarge: TextStyle(
      fontSize: 18,
      height: 24 / 18,
      fontWeight: semi,
      letterSpacing: -0.18, //
      color: ink,
    ),
    titleMedium: TextStyle(fontSize: 16, height: 21 / 16, fontWeight: semi, letterSpacing: 0, color: ink),
    bodyLarge: TextStyle(fontSize: 16, height: 24 / 16, letterSpacing: 0, color: ink),
    bodyMedium: TextStyle(fontSize: 14, height: 20 / 14, letterSpacing: 0, color: ink),
    labelLarge: TextStyle(fontSize: 15, height: 20 / 15, fontWeight: semi, letterSpacing: 0, color: ink),
    labelMedium: TextStyle(
      fontSize: 12,
      height: 16 / 12,
      fontWeight: medium,
      letterSpacing: 0, //
      color: p.muted,
    ),
  );
  if (fonts != null) text = fonts(text);
  if (display != null) text = text.copyWith(displaySmall: display(text.displaySmall!));

  OutlineInputBorder field(Color color, [double width = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(999),
    borderSide: BorderSide(color: color, width: width),
  );

  return ThemeData(
    brightness: brightness,
    colorScheme: ColorScheme.fromSeed(
      brightness: brightness,
      seedColor: p.accent,
      primary: p.accent,
      surface: p.ground,
      onSurface: p.text,
      error: p.negative,
    ),
    scaffoldBackgroundColor: p.ground,
    textTheme: text,
    splashFactory: InkSparkle.splashFactory,
    extensions: [p],
    textSelectionTheme: TextSelectionThemeData(cursorColor: p.accent, selectionHandleColor: p.accent),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.ground,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      hintStyle: TextStyle(color: p.muted),
      enabledBorder: field(p.control),
      focusedBorder: field(p.accent, 2),
      border: field(p.control),
    ),
  );
}

/// The dark theme, for the deep water of the player. The player looks the same by day and by night.
class NightTheme extends InheritedWidget {
  const NightTheme({super.key, required this.data, required super.child});
  final ThemeData data;

  static ThemeData of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<NightTheme>()!.data;

  @override
  bool updateShouldNotify(NightTheme old) => data != old.data;
}
