part of 'main.dart';

class SpendingTrend extends StatefulWidget {
  final List<RowData> orders;
  final DateTime now;
  const SpendingTrend(this.orders, this.now, {super.key});
  @override
  State<SpendingTrend> createState() => _SpendingTrendState();
}

class _SpendingTrendState extends State<SpendingTrend> {
  int index = 11;
  bool line = false;
  bool byCount = false;
  late final months = List.generate(
    12,
    (i) => DateTime(widget.now.year, widget.now.month - 11 + i),
  );
  late final sums = [
    for (final m in months)
      currencyTotals(periodPayments(widget.orders, m, monthly: true)),
  ];
  late final codes = orderedCodes({
    for (final r in widget.orders) r['base'] as String,
    if (widget.orders.isEmpty) unit,
  });
  late String code = codes.first;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    final values = byCount
        ? <int>[for (final m in months) orderCounts(widget.orders, m)[2]]
        : <int>[for (final row in sums) row[code] ?? 0];
    String display(int value) =>
        byCount ? orderCount(value) : amount(code, value);
    final total = values.fold<int>(0, (sum, value) => sum + value);
    final month = months[index];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 22, bottom: 10),
          child: Text(
            "${tr('近十二个月')} · ${display(total)}",
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Wrap(
            spacing: 8,
            children: [
              for (final mode in [false, true])
                ChoiceChip(
                  key: ValueKey(mode ? 'trend-count' : 'trend-money'),
                  label: Text(
                    (mode
                        ? const ['稿件数', '稿件數', 'Orders', '依頼数']
                        : const ['金额', '金額', 'Amount', '金額'])[language],
                  ),
                  selected: byCount == mode,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => byCount = mode),
                ),
            ],
          ),
        ),
        if (!byCount && codes.length > 1)
          menu<String>(tr('币种'), code, {
            for (final k in codes) k: k,
          }, (k) => setState(() => code = k)),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    dateKey(month).substring(0, 7),
                    style: theme.textTheme.labelMedium,
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      display(values[index]),
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: c.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            for (final mode in [false, true])
              IconButton(
                tooltip: tr(mode ? '折线图' : '条形图'),
                isSelected: line == mode,
                color: line == mode ? c.primary : c.outline,
                onPressed: () => setState(() => line = mode),
                icon: Icon(mode ? Icons.show_chart : Icons.bar_chart),
              ),
          ],
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 164,
          child: CustomPaint(
            painter: _TrendPainter(values, index, line, c),
            child: Row(
              children: [
                for (int i = 0; i < 12; i++)
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: i == index,
                      label:
                          '${dateKey(months[i]).substring(0, 7)} · ${display(values[i])}',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => index = i),
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Row(
          children: [
            for (int i = 0; i < 12; i++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '${months[i].month}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: i == index ? c.primary : c.onSurfaceVariant,
                        fontWeight: i == index
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        Wrap(
          spacing: 6,
          children: [
            for (final paid in [false, true])
              TextButton(
                onPressed: () => Navigator.pop(
                  context,
                  OrderFilter.period(month, payment: paid),
                ),
                child: Text(tr(paid ? '查看当月付款约稿' : '查看当月下单约稿')),
              ),
          ],
        ),
      ],
    );
  }
}

class _TrendPainter extends CustomPainter {
  final List<int> values;
  final int selected;
  final bool line;
  final ColorScheme colors;
  _TrendPainter(this.values, this.selected, this.line, this.colors);
  @override
  void paint(Canvas canvas, Size size) {
    final high = values.fold<int>(0, (a, b) => a > b ? a : b);
    final low = values.fold<int>(0, (a, b) => a < b ? a : b);
    final span = high == low ? 1 : high - low;
    final step = size.width / 12;
    double y(int v) => 10 + (high - v) / span * (size.height - 20);
    final base = y(0);
    final brush = Paint()..isAntiAlias = true;
    for (int i = 0; i <= 4; i++) {
      final h = 10 + (size.height - 20) * i / 4;
      canvas.drawLine(
        Offset(0, h),
        Offset(size.width, h),
        brush..color = colors.outlineVariant.withAlpha(100),
      );
    }
    canvas.drawLine(
      Offset(0, base),
      Offset(size.width, base),
      brush..color = colors.outline,
    );
    Offset? prev;
    for (int i = 0; i < 12; i++) {
      final p = Offset((i + .5) * step, y(values[i]));
      final ink = values[i] < 0 ? colors.error : colors.primary;
      if (i == selected) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(i * step, 0, step, size.height),
            const Radius.circular(8),
          ),
          brush..color = ink.withAlpha(19),
        );
      }
      if (line) {
        if (prev != null) {
          canvas.drawLine(
            prev,
            p,
            brush
              ..color = colors.primary
              ..strokeWidth = 2,
          );
        }
        canvas.drawCircle(p, i == selected ? 5 : 3, brush..color = ink);
      } else if (values[i] != 0) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromPoints(
              Offset(p.dx - step * .29, base),
              Offset(p.dx + step * .29, p.dy),
            ),
            const Radius.circular(4),
          ),
          brush..color = i == selected ? ink : ink.withAlpha(150),
        );
      }
      prev = p;
    }
  }

  @override
  bool shouldRepaint(_TrendPainter old) =>
      old.selected != selected ||
      old.line != line ||
      old.values != values ||
      old.colors != colors;
}
