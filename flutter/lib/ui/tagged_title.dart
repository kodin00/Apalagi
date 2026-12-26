import 'package:material_ui/material_ui.dart';

import '../item.dart';

/// [title] for screen readers, which would spell out the brackets of a tag.
String spokenTitle(String title) {
  final (tag, text) = splitTag(title);
  return tag == null ? title : '$tag, $text';
}

/// The background and text colour of [tag], the same on every start and phone.
(Color, Color) tagColors(String tag, Brightness brightness) {
  // String.hashCode may change between Dart versions.
  final hash = tag.runes.fold(7, (hash, rune) => (hash * 131 + rune) % 9973);
  final hue = hash * 137.508 % 360;
  Color color(double saturation, double lightness) =>
      HSLColor.fromAHSL(1, hue, saturation, lightness).toColor();
  return brightness == Brightness.light
      ? (color(0.75, 0.86), color(0.85, 0.2))
      : (color(0.5, 0.25), color(0.8, 0.86));
}

/// The title of a todo, with a leading `[tag]` drawn as a chip.
class TaggedTitle extends StatelessWidget {
  const TaggedTitle(this.item, {super.key});

  final Item item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final done = item.completed;
    final style = theme.textTheme.bodyLarge?.copyWith(
      color: done ? colors.onSurfaceVariant : null,
    );
    final struck = style?.copyWith(
      decoration: done ? TextDecoration.lineThrough : null,
    );
    final (tag, text) = splitTag(item.title);
    if (tag == null) return Text(text, style: struck);

    final (background, foreground) = done
        ? (colors.surfaceContainerHighest, colors.onSurfaceVariant)
        : tagColors(tag, theme.brightness);
    return Text.rich(
      TextSpan(
        children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Container(
              margin: const EdgeInsetsDirectional.only(end: 6),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                tag,
                // The span already scales the whole chip.
                textScaler: TextScaler.noScaling,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: foreground,
                  fontWeight: done ? null : FontWeight.w700,
                ),
              ),
            ),
          ),
          TextSpan(text: text, style: struck),
        ],
      ),
      style: style,
      semanticsLabel: spokenTitle(item.title),
    );
  }
}
