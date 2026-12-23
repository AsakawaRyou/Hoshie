part of 'main.dart';

class CurrencyManager extends StatefulWidget {
  final Database db;
  const CurrencyManager(this.db, {super.key});
  @override
  State<CurrencyManager> createState() => _CurrencyManagerState();
}

class _CurrencyManagerState extends State<CurrencyManager> {
  List<String> codes = units.keys.toList();
  bool busy = false;

  Future<void> edit([String? code]) async {
    if (busy) {
      return;
    }
    final changed = await Navigator.push<String>(
      context,
      MaterialPageRoute<String>(
        builder: (_) => CustomUnitPage(widget.db, code: code),
      ),
    );
    if (!mounted || changed == null) {
      return;
    }
    setState(() => codes = units.keys.toList());
    if (code == null && changed.isNotEmpty) {
      message(context, tr('已添加币种 {}', changed));
    }
  }

  Future<void> choose(String code) async {
    if (busy || code == unit) {
      return;
    }
    setState(() => busy = true);
    try {
      final approved = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: Text(tr('切换主要币种？')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$unit → $code',
                style: Theme.of(dialog).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              Text(tr('新设置只影响新约稿，已有记录的币种保持不变。')),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(tr('取消')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(tr('确认切换')),
            ),
          ],
        ),
      );
      if (!mounted || approved != true) {
        return;
      }
      final count = await widget.db.update('prefs', {
        'unit': code,
      }, where: 'id=1');
      if (count != 1) {
        throw StateError('Missing currency preference');
      }
      unit = code;
    } catch (_) {
      if (mounted) {
        message(context, tr('保存失败'));
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  Future<void> move(int from, int to) async {
    if (busy || from == to) {
      return;
    }
    final before = codes;
    final next = List<String>.of(before);
    next.insert(to, next.removeAt(from));
    setState(() {
      busy = true;
      codes = next;
    });
    try {
      await widget.db.transaction((t) async {
        await t.delete('currency_order');
        for (int i = 0; i < next.length; i++) {
          await t.insert('currency_order', {'code': next[i], 'rank': i});
        }
      });
      final ordered = {for (final code in next) code: units[code]!};
      units
        ..clear()
        ..addAll(ordered);
      hasUnitOrder = true;
    } catch (_) {
      codes = before;
      if (mounted) {
        message(context, tr('保存失败'));
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(title: Text(tr('币种管理'))),
        floatingActionButton: FloatingActionButton(
          tooltip: tr('自定义币种'),
          onPressed: busy ? null : () => edit(),
          child: const Icon(Icons.add),
        ),
        body: SafeArea(
          child: ReorderableListView.builder(
            header: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
              child: Text(
                tr('点选主要币种，拖动右侧手柄排序。更换主要币种仅影响新约稿。'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            padding: const EdgeInsets.only(bottom: 100),
            buildDefaultDragHandles: false,
            onReorderItem: move,
            itemCount: codes.length,
            itemBuilder: (_, i) {
              final code = codes[i];
              final selected = unit == code;
              return ListTile(
                key: ValueKey(code),
                selected: selected,
                contentPadding: const EdgeInsets.only(left: 16, right: 8),
                minLeadingWidth: 0,
                horizontalTitleGap: 12,
                leading: Icon(
                  selected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  size: 21,
                ),
                title: Text(code),
                subtitle: Text(
                  unitLabel(code),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: busy ? null : () => choose(code),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!builtinUnits.containsKey(code))
                      IconButton(
                        tooltip: tr('编辑'),
                        icon: const Icon(Icons.edit_outlined, size: 20),
                        onPressed: busy ? null : () => edit(code),
                      ),
                    ReorderableDragStartListener(
                      index: i,
                      enabled: !busy,
                      child: const SizedBox.square(
                        dimension: 48,
                        child: Icon(Icons.drag_handle),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class PaymentSummary extends StatelessWidget {
  final List<RowData> rows;
  final DateTime now;
  const PaymentSummary(this.rows, this.now, {super.key});
  @override
  Widget build(BuildContext context) {
    final all = currencyTotals(rows);
    final year = currencyTotals(periodPayments(rows, now, monthly: false));
    final month = currencyTotals(periodPayments(rows, now, monthly: true));
    final codes = orderedCodes({...all.keys, ...month.keys, ...year.keys});
    if (codes.isEmpty) {
      codes.add(unit);
    }
    final theme = Theme.of(context);
    Widget amounts(
      String label,
      Map<String, int> values, {
      bool large = false,
    }) {
      final style = large
          ? theme.textTheme.headlineSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w600,
            )
          : theme.textTheme.titleMedium;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(label),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 5),
          for (final code in codes)
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                amount(code, values[code] ?? 0),
                style: style,
                maxLines: 1,
              ),
            ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        amounts('累计实付', all, large: true),
        const SizedBox(height: 18),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: amounts('本年实付', year)),
            const SizedBox(width: 12),
            Expanded(child: amounts('本月实付', month)),
          ],
        ),
      ],
    );
  }
}

List<int> orderCounts(List<RowData> rows, DateTime now) {
  final month = dateKey(now).substring(0, 7);
  final year = month.substring(0, 4);
  int y = 0, m = 0;
  for (final row in rows) {
    final day = row['orderedOn'] as String? ?? '';
    if (day.startsWith(year)) {
      y++;
    }
    if (day.startsWith(month)) {
      m++;
    }
  }
  return [rows.length, y, m];
}

class OrderCounts extends StatelessWidget {
  final List<RowData> rows;
  final DateTime now;
  final ValueChanged<OrderFilter>? onSelect;
  const OrderCounts(this.rows, this.now, {this.onSelect, super.key});
  @override
  Widget build(BuildContext context) {
    final counts = orderCounts(rows, now);
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: Material(
        type: MaterialType.transparency,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (int i = 0; i < 3; i++)
              Expanded(
                child: InkWell(
                  onTap: onSelect == null
                      ? null
                      : () => onSelect!(
                          i == 0
                              ? OrderFilter()
                              : OrderFilter.period(now, year: i == 1),
                        ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      children: [
                        Text(
                          counts[i].toString(),
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          tr(['全部约稿', '本年约稿', '本月约稿'][i]),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
