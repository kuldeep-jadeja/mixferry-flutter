import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'icons.dart';
import 'sea.dart';
import 'theme.dart';

enum Look { plain, primary, quiet, danger }

/// Gives way a little under the finger.
class Press extends StatefulWidget {
  const Press({super.key, required this.child, this.enabled = true});
  final Widget child;
  final bool enabled;

  @override
  State<Press> createState() => _PressState();
}

class _PressState extends State<Press> {
  bool _isDown = false;

  void _set(bool down) {
    if (_isDown != down) setState(() => _isDown = down);
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: widget.enabled ? (_) => _set(true) : null,
    onPointerUp: (_) => _set(false),
    onPointerCancel: (_) => _set(false),
    child: AnimatedScale(
      scale: _isDown && !MediaQuery.disableAnimationsOf(context) ? 0.97 : 1,
      duration: const Duration(milliseconds: 130),
      curve: const Cubic(0.23, 1, 0.32, 1),
      child: widget.child,
    ),
  );
}

class Pill extends StatelessWidget {
  const Pill(this.label, {super.key, this.onPressed, this.look = Look.plain, this.glyph, this.isOn});
  final String label;
  final VoidCallback? onPressed;
  final Look look;
  final Glyph? glyph;

  /// For one of several choices.
  final bool? isOn;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (ink, fill, edge) = isOn ?? false
        ? (p.ground, p.text, p.text)
        : switch (look) {
            Look.plain => (p.text, p.active, p.active),
            Look.primary => (p.ground, p.text, p.text),
            Look.quiet => (p.text, Colors.transparent, Colors.transparent),
            Look.danger => (p.negative, p.ground, p.negative),
          };
    return MergeSemantics(
      child: Semantics(
        selected: isOn,
        child: Press(
          enabled: onPressed != null,
          child: Opacity(
            opacity: onPressed == null ? 0.45 : 1,
            child: TextButton(
              onPressed: onPressed,
              style: TextButton.styleFrom(
                foregroundColor: ink,
                disabledForegroundColor: ink,
                backgroundColor: fill,
                disabledBackgroundColor: fill,
                minimumSize: const Size(0, 46),
                padding: EdgeInsets.symmetric(horizontal: look == Look.quiet ? 10 : 18),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: StadiumBorder(side: BorderSide(color: edge)),
                textStyle: Theme.of(context).textTheme.labelLarge,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (glyph != null) ...[GlyphIcon(glyph!, color: ink), const SizedBox(width: 8)],
                  Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A round button with only an icon. [label] is what a screen reader says.
class RoundButton extends StatelessWidget {
  const RoundButton(
    this.glyph, {
    super.key,
    required this.label,
    required this.onPressed,
    this.size = 44,
    this.iconSize = 20,
    this.isOn,
    this.fill,
    this.ink,
  });
  final Glyph glyph;
  final String label;
  final VoidCallback? onPressed;
  final double size;
  final double iconSize;

  /// For buttons that switch something on and off.
  final bool? isOn;
  final Color? fill;
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final on = isOn ?? false;
    final color = ink ?? p.text;
    return Semantics(
      button: true,
      enabled: onPressed != null,
      toggled: isOn,
      label: label,
      excludeSemantics: true,
      onTap: onPressed,
      child: Press(
        enabled: onPressed != null,
        child: Opacity(
          opacity: onPressed == null ? 0.45 : 1,
          child: Material(
            color: fill ?? (on ? color.withValues(alpha: 0.18) : Colors.transparent),
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPressed,
              child: SizedBox.square(
                dimension: size,
                child: Center(
                  child: GlyphIcon(glyph, size: iconSize, color: color),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Artwork from Spotify or YouTube. Decorative: the title is always next to it.
class Cover extends StatelessWidget {
  const Cover(this.url, {super.key, this.size = 46, this.radius = 8, this.empty});
  final String? url;
  final double size;
  final double radius;

  /// The colour while there is no picture.
  final Color? empty;

  /// The same picture in a size for the large player. Google's image server takes the size from
  /// the end of the address; other addresses stay as they are.
  static String? large(String? url) => url?.replaceFirst(RegExp(r'=w\d+-h\d+'), '=w720-h720');

  @override
  Widget build(BuildContext context) {
    final empty = ColoredBox(color: this.empty ?? context.palette.active);
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: SizedBox.square(
          dimension: size,
          child: url == null
              ? empty
              : Image.network(
                  url!,
                  fit: BoxFit.cover,
                  cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
                  frameBuilder: (_, image, frame, _) => frame == null ? empty : image,
                  errorBuilder: (_, _, _) => empty,
                ),
        ),
      ),
    );
  }
}

class Problem extends StatelessWidget {
  const Problem(this.text, {super.key, this.action, this.onAction});
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(text, style: TextStyle(color: context.palette.negative)),
        if (action != null) LinkText(action!, onTap: onAction!),
      ],
    ),
  );
}

class LinkText extends StatelessWidget {
  const LinkText(this.text, {super.key, required this.onTap, this.style});
  final String text;
  final VoidCallback onTap;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Semantics(
    link: true,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Text(text, style: (style ?? const TextStyle()).copyWith(decoration: TextDecoration.underline)),
      ),
    ),
  );
}

class Notice extends StatelessWidget {
  const Notice(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(color: context.palette.notice, borderRadius: BorderRadius.circular(12)),
    child: Text(text, style: TextStyle(color: context.palette.noticeText)),
  );
}

class Heading extends StatelessWidget {
  const Heading(this.text, {super.key, this.color, this.size = 34, this.maxLines});
  final String text;
  final Color? color;
  final double size;
  final int? maxLines;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: BigText(text, size: size, maxLines: maxLines, color: color ?? context.palette.text),
  );
}

/// Large letters that become a little smaller before a long word would break in two.
class BigText extends StatelessWidget {
  const BigText(this.text, {super.key, required this.size, required this.color, this.maxLines});
  final String text;
  final double size;
  final Color color;
  final int? maxLines;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final style = context.display(size);
      final words = TextPainter(
        text: TextSpan(text: text.trim().split(RegExp(r'\s+')).join('\n'), style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final share = box.maxWidth / words.width;
      words.dispose();
      return Text(
        text,
        maxLines: maxLines,
        overflow: maxLines == null ? null : TextOverflow.ellipsis,
        style: (share < 1 ? context.display(size * max(0.6, share * 0.98)) : style).copyWith(color: color),
      );
    },
  );
}

/// The name of a part of a page.
class Subheading extends StatelessWidget {
  const Subheading(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(text, style: context.display(20).copyWith(color: context.palette.text)),
  );
}

class Lead extends StatelessWidget {
  const Lead(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 520),
    child: Text(text, style: Theme.of(context).textTheme.bodyLarge),
  );
}

/// A title and a quieter line below it.
class TwoLines extends StatelessWidget {
  const TwoLines(this.title, this.about, {super.key, this.titleColor, this.aboutColor});
  final String title;
  final String about;
  final Color? titleColor;
  final Color? aboutColor;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.titleMedium!.copyWith(color: titleColor ?? context.palette.text),
      ),
      Text(
        about,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: aboutColor ?? context.palette.muted),
      ),
    ],
  );
}

/// One field and one button: import, search and new playlist.
class EntryForm extends StatelessWidget {
  const EntryForm({
    super.key,
    required this.label,
    required this.controller,
    required this.button,
    required this.onSubmit,
    this.hint,
    this.busy = false,
    this.maxLength,
    this.keyboard,
    this.action = TextInputAction.done,
    this.plainText = false,
    this.above,
    this.below,
    this.isCard = true,
    this.glyph,
    this.inField,
  });
  final String label;
  final TextEditingController controller;
  final String button;
  final VoidCallback onSubmit;
  final String? hint;
  final bool busy;
  final int? maxLength;
  final TextInputType? keyboard;
  final TextInputAction action;

  /// For links: no corrections and no capitals.
  final bool plainText;
  final Widget? above;
  final Widget? below;

  /// Without the grey card, on a page of its own colour.
  final bool isCard;

  /// Makes the button round and small, with this icon instead of its words.
  final Glyph? glyph;

  /// A small button at the end of the field.
  final Widget? inField;

  @override
  Widget build(BuildContext context) {
    void submit() {
      if (busy || controller.text.trim().isEmpty) return;
      FocusManager.instance.primaryFocus?.unfocus();
      onSubmit();
    }

    final field = Semantics(
      label: label,
      child: TextField(
        controller: controller,
        maxLength: maxLength,
        keyboardType: keyboard,
        textInputAction: action,
        autocorrect: !plainText,
        enableSuggestions: !plainText,
        style: Theme.of(context).textTheme.bodyLarge,
        decoration: InputDecoration(
          hintText: hint,
          counterText: '',
          suffixIcon: inField,
          suffixIconConstraints: const BoxConstraints(minHeight: 48),
        ),
        onSubmitted: (_) => submit(),
      ),
    );
    final send = glyph == null
        ? Pill(button, look: Look.primary, onPressed: busy ? null : submit)
        : RoundButton(
            glyph!,
            label: button,
            size: 48,
            fill: context.palette.text,
            ink: context.palette.ground,
            onPressed: busy ? null : submit,
          );
    return Container(
      constraints: const BoxConstraints(maxWidth: 720),
      padding: isCard ? const EdgeInsets.all(16) : null,
      decoration: isCard
          ? BoxDecoration(color: context.palette.surface, borderRadius: BorderRadius.circular(20))
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ?above,
          ExcludeSemantics(child: Text(label, style: Theme.of(context).textTheme.labelLarge)),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, box) => box.maxWidth < 480 && glyph == null
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [field, const SizedBox(height: 8), send],
                  )
                : Row(
                    children: [
                      Expanded(child: field),
                      const SizedBox(width: 8),
                      send,
                    ],
                  ),
          ),
          if (below != null) Padding(padding: const EdgeInsets.only(top: 10), child: below),
        ],
      ),
    );
  }
}

/// The space at the sides of a page. On a phone on its side, the camera and the phone's own buttons are
/// there. Both sides get the same space, so that the page stays in the middle.
double gutter(BuildContext context) {
  final bars = MediaQuery.paddingOf(context);
  return (MediaQuery.sizeOf(context).width > 960 ? 32 : 20) + max(bars.left, bars.right);
}

/// The scrolling page of every screen.
class Page extends StatefulWidget {
  const Page({
    super.key,
    required this.slivers,
    this.top,
    this.topFills = false,
    this.isDark,
    this.bottom = 32,
  });
  final List<Widget> slivers;

  /// The colour behind the clock of the phone, and above the page when it is pulled down.
  final Color? top;

  /// The whole page has the colour of its top.
  final bool topFills;

  /// Whether [top] needs white signs on it. Null: like the rest of the app.
  final bool? isDark;
  final double bottom;

  @override
  State<Page> createState() => _PageState();
}

class _PageState extends State<Page> {
  /// How far the page is pulled down below its top.
  final _pulled = ValueNotifier<double>(0);

  @override
  void dispose() {
    _pulled.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Page(:slivers, :top, :topFills, :isDark, :bottom) = widget;
    final dark = isDark ?? Theme.of(context).brightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: systemBars(isDark: dark),
      child: Material(
        color: context.palette.ground,
        child: Stack(
          children: [
            if (top != null && topFills)
              Positioned.fill(child: ColoredBox(color: top))
            else if (top != null)
              ValueListenableBuilder(
                valueListenable: _pulled,
                builder: (_, pulled, _) => Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: pulled + 1,
                  child: ColoredBox(color: top),
                ),
              ),
            NotificationListener<ScrollUpdateNotification>(
              onNotification: (scroll) {
                if (scroll.metrics.axis == Axis.vertical && scroll.depth == 0) {
                  _pulled.value = max(0, -scroll.metrics.pixels);
                }
                return false;
              },
              child: CustomScrollView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  ...slivers,
                  if (bottom > 0) SliverToBoxAdapter(child: SizedBox(height: bottom)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The coloured top of a page, down to the wave where the page itself begins.
class PageHead extends StatelessWidget {
  const PageHead({super.key, required this.color, required this.child, this.wave = 2});
  final Color color;
  final Widget child;
  final int wave;

  @override
  Widget build(BuildContext context) {
    final side = gutter(context);
    return ColoredBox(
      color: color,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(side, MediaQuery.paddingOf(context).top + 20, side, 12),
            child: Align(
              alignment: Alignment.topLeft,
              child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1040), child: child),
            ),
          ),
          Water(color: context.palette.ground, swell: Swell.of(wave), child: const SizedBox(height: 26)),
        ],
      ),
    );
  }
}

/// Waves down to the end of an empty page, and the ferry that waits on them.
class OpenSea extends StatelessWidget {
  const OpenSea(this.tides, {super.key});

  /// The numbers of the colours in [Tide.all], from the furthest wave to the nearest.
  final List<int> tides;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 240),
    child: Stack(
      children: [
        for (final (i, tide) in tides.indexed)
          Positioned.fill(
            child: FractionallySizedBox(
              alignment: Alignment.bottomCenter,
              heightFactor: 1 - i / (tides.length + 0.6),
              child: Water(
                color: Tide.all[tide].base,
                swell: Swell.of(tide),
                top: i == 0 ? 40 : 0,
                ferry: i == 0 ? () => 0.18 : null,
                ferryColor: context.palette.text,
                ferryWidth: 64,
              ),
            ),
          ),
      ],
    ),
  );
}

/// One widget of a [Page], with space above it.
class Block extends StatelessWidget {
  const Block({super.key, required this.child, this.top = 0});
  final Widget child;
  final double top;

  @override
  Widget build(BuildContext context) {
    final side = gutter(context);
    return SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.fromLTRB(side, top, side, 0),
        child: Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1040), child: child),
        ),
      ),
    );
  }
}

/// Something that opened under a song. It scrolls into view by itself.
class Reveal extends StatefulWidget {
  const Reveal({super.key, required this.child});
  final Widget child;

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 200),
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
