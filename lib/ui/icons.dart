import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'theme.dart';

enum Glyph {
  play('<path d="M5 3.5v9l7.500-4.500z" fill="#000" stroke="none"/>'),
  pause('<path d="M4.500 3.500h2.500v9H4.500zM9 3.500h2.500v9H9z" fill="#000" stroke="none"/>'),
  add('<path d="M8 3v10M3 8h10"/>'),
  search('<circle cx="7" cy="7" r="4.250"/><path d="M10.200 10.200 13.500 13.500"/>'),
  close('<path d="M4 4l8 8M12 4l-8 8"/>'),
  up('<path d="M3.500 10 8 5.500l4.500 4.500"/>'),
  down('<path d="M3.500 6 8 10.500 12.500 6"/>'),
  queue('<path d="M2.500 4h11M2.500 8h11M2.500 12h6.500"/>'),
  grip('<path d="M6 4h.01M10 4h.01M6 8h.01M10 8h.01M6 12h.01M10 12h.01" stroke-width="2"/>'),
  previous('<path d="M4 3.500v9M12 3.500 6 8l6 4.500z"/>'),
  next('<path d="M12 3.500v9M4 3.500 10 8l-6 4.500z"/>'),
  shuffle(
    '<path d="M2 4.500h2.500l6 7H14M2 11.500h2.500l1.600-1.900M8.900 6.400l1.600-1.900H14M12 2.500l2 2-2 2M12 9.500l2 2-2 2"/>',
  ),
  repeat(
    '<path d="M2.500 7.500V6a2 2 0 0 1 2-2h9M11.500 2l2 2-2 2M13.500 8.500V10a2 2 0 0 1-2 2h-9M4.500 14l-2-2 2-2"/>',
  ),
  repeatOne(
    '<path d="M2.500 7.500V6a2 2 0 0 1 2-2h9M11.500 2l2 2-2 2M13.500 8.500V10a2 2 0 0 1-2 2h-9M4.500 14l-2-2 2-2M7.300 7l1-.7V10"/>',
  );

  const Glyph(this.path);
  final String path;
}

class GlyphIcon extends StatelessWidget {
  const GlyphIcon(this.glyph, {super.key, required this.color, this.size = 18});
  final Glyph glyph;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => SvgPicture.string(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16" fill="none" stroke="#000" '
    'stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round">${glyph.path}</svg>',
    width: size,
    height: size,
    colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
  );
}

/// The ferry with a play sign as its sail.
class Mark extends StatelessWidget {
  const Mark({super.key});

  @override
  Widget build(BuildContext context) => SvgPicture.asset('assets/mark.svg', width: 28, height: 28);
}

class Ferry extends StatelessWidget {
  const Ferry({super.key});

  @override
  Widget build(BuildContext context) => SvgPicture.string(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 28 20">'
    '<path d="M9 1v8l7-4zM1 11h26l-4 8H5z"/></svg>',
    width: 28,
    height: 20,
    colorFilter: ColorFilter.mode(context.palette.accent, BlendMode.srcIn),
  );
}
