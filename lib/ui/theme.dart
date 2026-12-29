import 'package:flutter/material.dart';

/// The colours of the Mixferry website.
class Palette extends ThemeExtension<Palette> {
  const Palette({
    this.ground = const Color(0xFFFFFFFF),
    this.surface = const Color(0xFFF1F6F5), // sea grey
    this.active = const Color(0xFFE3ECEA),
    this.border = const Color(0xFFDFE7E5),
    this.control = const Color(0xFFC9D4D1),
    this.text = const Color(0xFF17211F),
    this.muted = const Color(0xFF566461),
    this.accent = const Color(0xFF12514B),
    this.negative = const Color(0xFFA8261B),
    this.notice = const Color(0xFFFFFBEB),
    this.noticeText = const Color(0xFF7A350C),
  });

  /// White on dark, for the large player.
  static const dark = Palette(
    ground: Color(0xFF17211F),
    text: Color(0xFFFFFFFF),
    muted: Color(0xC7FFFFFF),
    active: Color(0x2EFFFFFF),
    accent: Color(0xFFFFFFFF),
    negative: Color(0xFFFFC9C2),
  );

  final Color ground, surface, active, border, control, text, muted, accent, negative, notice, noticeText;

  @override
  Palette copyWith() => this;
  @override
  Palette lerp(Palette? other, double t) => t < 0.5 ? this : other ?? this;
}

extension PaletteOf on BuildContext {
  Palette get palette => Theme.of(this).extension<Palette>()!;
}

/// [fonts] sets the typeface; tests leave it out.
ThemeData buildTheme({TextTheme Function(TextTheme)? fonts}) {
  const p = Palette();
  const ink = Color(0xFF17211F);
  const medium = FontWeight.w500;
  // Every weight is named here: the typeface has one file for each, and a page cannot make one up.
  var text = const TextTheme(
    headlineMedium: TextStyle(
      fontSize: 28, height: 34 / 28, fontWeight: FontWeight.w600, letterSpacing: -0.56, //
      color: ink,
    ),
    headlineSmall: TextStyle(
      fontSize: 24, height: 30 / 24, fontWeight: FontWeight.w600, letterSpacing: -0.48, //
      color: ink,
    ),
    titleLarge: TextStyle(
      fontSize: 18, height: 24 / 18, fontWeight: FontWeight.w600, letterSpacing: -0.18, //
      color: ink,
    ),
    titleMedium: TextStyle(fontSize: 16, height: 22 / 16, fontWeight: medium, letterSpacing: 0, color: ink),
    bodyLarge: TextStyle(fontSize: 16, height: 24 / 16, letterSpacing: 0, color: ink),
    bodyMedium: TextStyle(fontSize: 14, height: 20 / 14, letterSpacing: 0, color: ink),
    labelLarge: TextStyle(fontSize: 14, height: 20 / 14, fontWeight: medium, letterSpacing: 0, color: ink),
    labelMedium: TextStyle(
      fontSize: 12, height: 16 / 12, fontWeight: medium, letterSpacing: 0, //
      color: Color(0xFF566461),
    ),
  );
  if (fonts != null) text = fonts(text);

  OutlineInputBorder field(Color color, [double width = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(999),
    borderSide: BorderSide(color: color, width: width),
  );

  return ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: p.accent,
      primary: p.accent,
      surface: p.ground,
      onSurface: p.text,
      error: p.negative,
    ),
    scaffoldBackgroundColor: p.ground,
    textTheme: text,
    splashFactory: InkSparkle.splashFactory,
    extensions: const [p],
    textSelectionTheme: TextSelectionThemeData(cursorColor: p.accent, selectionHandleColor: p.accent),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.ground,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      hintStyle: TextStyle(color: p.muted),
      enabledBorder: field(p.control),
      focusedBorder: field(p.accent, 2),
      border: field(p.control),
    ),
  );
}
