import 'package:flutter/material.dart';

import 'icons.dart';
import 'theme.dart';

enum Look { plain, primary, quiet, danger }

/// The pill button of the website.
class Pill extends StatelessWidget {
  const Pill(this.label, {super.key, this.onPressed, this.look = Look.plain, this.glyph});
  final String label;
  final VoidCallback? onPressed;
  final Look look;
  final Glyph? glyph;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (ink, fill, edge) = switch (look) {
      Look.plain => (p.text, p.ground, p.control),
      Look.primary => (Colors.white, p.text, p.text),
      Look.quiet => (p.text, Colors.transparent, Colors.transparent),
      Look.danger => (p.negative, p.ground, p.negative),
    };
    return Opacity(
      opacity: onPressed == null ? 0.45 : 1,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: ink,
          disabledForegroundColor: ink,
          backgroundColor: fill,
          disabledBackgroundColor: fill,
          minimumSize: const Size(0, 44),
          padding: EdgeInsets.symmetric(horizontal: look == Look.quiet ? 10 : 16),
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
    this.iconSize = 18,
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
    return Semantics(
      button: true,
      enabled: onPressed != null,
      toggled: isOn,
      label: label,
      excludeSemantics: true,
      onTap: onPressed,
      child: Opacity(
        opacity: onPressed == null ? 0.45 : 1,
        child: Material(
          color: fill ?? (on ? p.active : Colors.transparent),
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: SizedBox.square(
              dimension: size,
              child: Center(
                child: GlyphIcon(glyph, size: iconSize, color: ink ?? (on ? p.accent : p.muted)),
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
  const Cover(this.url, {super.key, this.size = 44, this.radius = 4});
  final String? url;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final empty = ColoredBox(color: context.palette.active);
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
        child: Text(
          text,
          style: (style ?? const TextStyle()).copyWith(decoration: TextDecoration.underline),
        ),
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
    decoration: BoxDecoration(color: context.palette.notice, borderRadius: BorderRadius.circular(8)),
    child: Text(text, style: TextStyle(color: context.palette.noticeText)),
  );
}

class Heading extends StatelessWidget {
  const Heading(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final styles = Theme.of(context).textTheme;
    final narrow = MediaQuery.sizeOf(context).width <= 640;
    return Semantics(
      header: true,
      child: Text(text, style: narrow ? styles.headlineSmall : styles.headlineMedium),
    );
  }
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
        style: Theme.of(context).textTheme.labelLarge!.copyWith(color: titleColor ?? context.palette.text),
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

/// The grey card with one field and one button: import, search and new playlist.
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
    this.padding = 16,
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
  final double padding;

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
        decoration: InputDecoration(hintText: hint, counterText: ''),
        onSubmitted: (_) => submit(),
      ),
    );
    final send = Pill(button, look: Look.primary, onPressed: busy ? null : submit);
    return Container(
      constraints: const BoxConstraints(maxWidth: 720),
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: context.palette.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ?above,
          ExcludeSemantics(child: Text(label, style: Theme.of(context).textTheme.labelLarge)),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, box) => box.maxWidth < 480
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [field, const SizedBox(height: 8), send],
                  )
                : Row(children: [Expanded(child: field), const SizedBox(width: 8), send]),
          ),
          if (below != null) Padding(padding: const EdgeInsets.only(top: 10), child: below),
        ],
      ),
    );
  }
}

/// The scrolling page of every screen.
class Page extends StatelessWidget {
  const Page({super.key, required this.slivers});
  final List<Widget> slivers;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width > 960;
    return Material(
      color: context.palette.ground,
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: wide ? 1040 : double.infinity),
          child: CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverPadding(
                padding: wide
                    ? const EdgeInsets.fromLTRB(32, 36, 32, 64)
                    : EdgeInsets.fromLTRB(16, 24, 16, 32 + MediaQuery.paddingOf(context).bottom),
                sliver: SliverMainAxisGroup(slivers: slivers),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One widget of a [Page], with space above it.
class Block extends StatelessWidget {
  const Block({super.key, required this.child, this.top = 0});
  final Widget child;
  final double top;

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: Padding(
      padding: EdgeInsets.only(top: top),
      child: Align(alignment: Alignment.topLeft, child: child),
    ),
  );
}
