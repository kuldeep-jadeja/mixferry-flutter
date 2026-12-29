import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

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
  previous('<path d="M4 3.500v9M12 3.500 6 8l6 4.500z" fill="#000"/>'),
  next('<path d="M12 3.500v9M4 3.500 10 8l-6 4.500z" fill="#000"/>'),
  back('<path d="M10 3.500 5.500 8l4.500 4.500"/>'),
  more('<path d="M3.500 8h.01M8 8h.01M12.500 8h.01" stroke-width="2.200"/>'),
  sort('<path d="M3 4.500h10M3 8h7M3 11.500h4"/>'),
  library('<path d="M3 3v10M6.500 3v10M9.800 3.300l3.200 9.500"/>'),
  settings(
    '<path d="M2.500 5h6M11.500 5h2M2.500 11h2M7.500 11h6"/><circle cx="10" cy="5" r="1.500"/>'
    '<circle cx="6" cy="11" r="1.500"/>',
  ),
  image(
    '<rect x="2.500" y="3" width="11" height="10" rx="1.500"/><circle cx="6" cy="6.300" r="1"/><path d="M3 11.500l3.500-3 2 1.700 2-1.900 2.800 2.700"/>',
  ),
  video(
    '<rect x="2" y="3.500" width="12" height="9" rx="1.500"/><path d="M6.800 6v4l3.200-2z" fill="#000"/>',
  ),
  moon('<path d="M13 9.500A5.500 5.500 0 0 1 6.500 3a5.500 5.500 0 1 0 6.500 6.500z"/>'),
  swap('<path d="M2.500 5.500h9M9 3l2.500 2.500L9 8M13.500 10.500h-9M7 8l-2.500 2.500L7 13"/>'),
  playNext('<path d="M2.500 4h11M2.500 8h5M2.500 12h5M10 8.500v5l3.500-2.500z"/>'),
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
  const Mark({super.key, this.size = 28});
  final double size;

  @override
  Widget build(BuildContext context) => SvgPicture.asset('assets/mark.svg', width: size, height: size);
}
