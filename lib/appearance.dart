import 'strings.dart';

import 'package:flutter/material.dart';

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
