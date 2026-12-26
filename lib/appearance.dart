import 'strings.dart';

import 'package:flutter/material.dart';

String styleName(bool mono) => mono ? tr('极简黑白') : 'Material Design 3';

ColorScheme appearanceColors(Brightness brightness, int seed, bool mono) {
  if (!mono) {
    return ColorScheme.fromSeed(seedColor: Color(seed), brightness: brightness);
  }
  final dark = brightness == Brightness.dark;
  final paper = dark ? Colors.black : Colors.white;
  final ink = dark ? Colors.white : Colors.black;
  return ColorScheme.fromSeed(
    seedColor: Colors.black,
    dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
    brightness: brightness,
    surface: paper,
    onSurface: ink,
    primary: ink,
    onPrimary: paper,
    surfaceTint: Colors.transparent,
    secondaryContainer: ink,
    onSecondaryContainer: paper,
    error: ink,
    onError: paper,
    errorContainer: ink,
    onErrorContainer: paper,
  );
}

class ThemeStylePicker extends StatelessWidget {
  final bool mono;
  final int seed;
  final ValueChanged<bool> onChange;
  const ThemeStylePicker({
    super.key,
    required this.mono,
    required this.seed,
    required this.onChange,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Widget option(bool minimal) {
      final selected = minimal == mono;
      final preview = appearanceColors(theme.brightness, seed, minimal);
      final corners = BorderRadius.circular(minimal ? 6 : 16);
      Widget line(double width, Color color) => FractionallySizedBox(
        widthFactor: width,
        child: Container(
          height: 5,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
      );
      return Semantics(
        selected: selected,
        button: true,
        inMutuallyExclusiveGroup: true,
        child: Material(
          color: preview.surface,
          shape: RoundedRectangleBorder(
            borderRadius: corners,
            side: BorderSide(
              color: selected ? scheme.primary : scheme.outlineVariant,
              width: selected ? 2 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              if (!selected) onChange(minimal);
            },
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: preview.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(minimal ? 4 : 12),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              color: preview.primary,
                              borderRadius: BorderRadius.circular(
                                minimal ? 4 : 13,
                              ),
                            ),
                            child: Icon(
                              Icons.star_rounded,
                              color: preview.onPrimary,
                              size: 16,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                line(.9, preview.onSurface),
                                const SizedBox(height: 6),
                                line(.6, preview.outline),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          styleName(minimal),
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: preview.onSurface,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        selected
                            ? Icons.check_circle
                            : Icons.radio_button_unchecked,
                        color: selected ? scheme.primary : scheme.outline,
                        size: 20,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        if (box.maxWidth < 320 * scale) {
          return Column(
            children: [option(false), const SizedBox(height: 10), option(true)],
          );
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: option(false)),
              const SizedBox(width: 12),
              Expanded(child: option(true)),
            ],
          ),
        );
      },
    );
  }
}

class AppearancePicker extends StatelessWidget {
  final int mode;
  final ValueChanged<int> onChange;
  const AppearancePicker({
    super.key,
    required this.mode,
    required this.onChange,
  });
  static List<String> get labels => [tr('跟随系统'), tr('浅色'), tr('暗色')];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.labelLarge!
        .copyWith(fontWeight: FontWeight.w600);
    final scale = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        // Reserve the selected label's full width even before selection.
        final measure = TextPainter(
          text: TextSpan(text: labels.first, style: style),
          textDirection: Directionality.of(context),
          textScaler: scale,
          maxLines: 1,
        )..layout();
        final vertical =
            box.maxWidth * .4 < measure.width + 24 || measure.height > 36;
        measure.dispose();
        Widget choice(int i) {
          final selected = mode == i;
          final radius = BorderRadius.circular(vertical ? 12 : 32);
          return Semantics(
            selected: selected,
            button: true,
            inMutuallyExclusiveGroup: true,
            child: Material(
              color: selected ? scheme.secondaryContainer : Colors.transparent,
              borderRadius: radius,
              child: InkWell(
                borderRadius: radius,
                onTap: () => onChange(i),
                child: Container(
                  alignment: Alignment.center,
                  constraints: const BoxConstraints(minHeight: 48),
                  padding: const EdgeInsets.symmetric(
                    vertical: 6,
                    horizontal: 6,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      labels[i],
                      softWrap: false,
                      maxLines: 1,
                      style: style.copyWith(
                        color: selected
                            ? scheme.onSecondaryContainer
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        return DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: scheme.outlineVariant),
            borderRadius: BorderRadius.circular(vertical ? 16 : 36),
          ),
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: vertical
                ? Column(children: [for (int i = 0; i < 3; i++) choice(i)])
                : Row(
                    children: [
                      for (int i = 0; i < 3; i++)
                        Expanded(flex: i == 0 ? 4 : 3, child: choice(i)),
                    ],
                  ),
          ),
        );
      },
    );
  }
}
