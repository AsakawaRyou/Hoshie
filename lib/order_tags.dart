part of 'main.dart';

// Keep the chosen hue while separating surface and text lightness.
(Color, Color) tagColors(int tint, Brightness brightness) {
  final base = HSLColor.fromColor(Color(tint));
  final dark = brightness == Brightness.dark;
  final surface = base
      .withSaturation(base.saturation * .55)
      .withLightness(dark ? 0.19 : 0.94)
      .toColor();
  final ink = base.withLightness(dark ? 0.80 : 0.30).toColor();
  final a = surface.computeLuminance() + .05, b = ink.computeLuminance() + .05;
  if ((dark ? b / a : a / b) >= 4.5) {
    return (surface, ink);
  }
  return (surface, base.withLightness(dark ? 0.93 : 0.19).toColor());
}

class OrderTagChip extends StatelessWidget {
  final RowData tag;
  final bool selected;
  final VoidCallback? onTap;
  const OrderTagChip(this.tag, {this.selected = false, this.onTap, super.key});
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (surface, ink) = tagColors(tag['tint'] as int, theme.brightness);
    final name = tag['name'] as String;
    final label = Text(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.labelMedium?.copyWith(
        color: ink,
        fontWeight: FontWeight.w600,
      ),
    );
    if (onTap != null) {
      return FilterChip(
        label: label,
        selected: selected,
        checkmarkColor: ink,
        backgroundColor: surface,
        selectedColor: surface,
        side: BorderSide(
          color: selected ? ink : Colors.transparent,
          width: 1.4,
        ),
        shape: const StadiumBorder(),
        onSelected: (_) => onTap!(),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        child: label,
      ),
    );
  }
}

class OrderTagStrip extends StatelessWidget {
  final RowData order;
  const OrderTagStrip(this.order, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 5, bottom: 3),
    child: Wrap(
      spacing: 6,
      runSpacing: 5,
      children: [for (final tag in orderTags(order)) OrderTagChip(tag)],
    ),
  );
}

class OrderTagPicker extends StatelessWidget {
  final Set<int> selected;
  final VoidCallback create;
  final ValueChanged<int> toggle;
  const OrderTagPicker(this.selected, this.create, this.toggle, {super.key});
  @override
  Widget build(BuildContext context) => _ChoiceSection(
    rows: options('tag'),
    selected: selected,
    toggle: toggle,
    create: create,
    isTag: true,
  );
}
