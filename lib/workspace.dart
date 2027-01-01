part of 'main.dart';

class DeadlineText extends StatelessWidget {
  // Share the Material reminder palette across all rows in a list.
  static ({int seed, ColorScheme colors})? _palette;
  static ColorScheme _reminderColors(ThemeData theme) {
    if (!monochrome) return theme.colorScheme;
    final cached = _palette;
    if (cached != null &&
        cached.seed == seed &&
        cached.colors.brightness == theme.brightness) {
      return cached.colors;
    }
    final colors = appearanceColors(theme.brightness, seed, false);
    _palette = (seed: seed, colors: colors);
    return colors;
  }

  final RowData order;
  final bool brief;
  const DeadlineText(this.order, {this.brief = false, super.key});
  @override
  Widget build(BuildContext context) {
    final n = daysLeft(order, DateTime.now());
    final theme = Theme.of(context);
    final urgent = n != null && n <= 7;
    final color = n == null || n > 7
        ? theme.colorScheme.onSurfaceVariant
        : n < 0
        ? _reminderColors(theme).error
        : n <= 3
        ? (theme.brightness == Brightness.dark
              ? const Color(0xffffbb72)
              : const Color(0xffa04700))
        : _reminderColors(theme).primary;
    final hint = n == null || n > 7
        ? ''
        : n < 0
        ? tr('已逾期 {} 天', -n)
        : n == 0
        ? tr('今天交稿')
        : tr('剩余 {} 天', n);
    final date = order['due'] as String? ?? '';
    return Text(
      [
        if (!brief) date.isEmpty ? tr('未定') : date,
        if (urgent) hint,
      ].join(' · '),
      style: theme.textTheme.bodySmall?.copyWith(
        color: color,
        fontWeight: urgent ? FontWeight.w600 : FontWeight.w400,
      ),
    );
  }
}

// Advanced filter only. The quick filter is limited to active orders.
const _overdueKind = '逾期稿件';

bool _isOverdueOrder(RowData order, String status, DateTime now) {
  switch (status) {
    case '已取消':
      return false;
    case '已完成':
      return completionDelay(order) > 0;
    default:
      final due = order['due'];
      return due is String && validDay(due) && due.compareTo(dateKey(now)) < 0;
  }
}

const _orderDateRanges = {
  'scheduled': '排单日期',
  'paid': '付款日期',
  'due': '交稿期限',
  'completed': '完成日期',
};

class OrderFilter {
  final Map<String, Set<Object>> groups;
  String from, to;
  int? low, high, paidMin, paidMax;
  String paidCode = unit;
  final ranges = <String, String>{};
  factory OrderFilter.period(
    DateTime d, {
    bool year = false,
    bool payment = false,
  }) {
    final start = dateKey(DateTime(d.year, year ? 1 : d.month, 1));
    final end = dateKey(DateTime(d.year, year ? 13 : d.month + 1, 0));
    final f = OrderFilter();
    if (payment) {
      f.ranges.addAll({'paidFrom': start, 'paidTo': end});
    } else {
      f.from = start;
      f.to = end;
    }
    return f;
  }
  bool inRange(String k, Object? value) {
    final a = ranges[k + 'From'] ?? '', b = ranges[k + 'To'] ?? '';
    if (a.isEmpty && b.isEmpty) {
      return true;
    }
    return value is String &&
        value.isNotEmpty &&
        value.compareTo(a) >= 0 &&
        (b.isEmpty || value.compareTo(b) <= 0);
  }

  bool hasRange(String k) =>
      (ranges[k + 'From'] ?? '').isNotEmpty ||
      (ranges[k + 'To'] ?? '').isNotEmpty;
  OrderFilter() : groups = {}, from = '', to = '';
  OrderFilter.copy(OrderFilter source)
    : groups = {
        for (final e in source.groups.entries) e.key: {...e.value},
      },
      from = source.from,
      to = source.to,
      low = source.low,
      high = source.high {
    ranges.addAll(source.ranges);
    paidMin = source.paidMin;
    paidMax = source.paidMax;
    paidCode = (paidMin == null && paidMax == null) ? unit : source.paidCode;
  }
  int get count =>
      _orderDateRanges.keys.where(hasRange).length +
      (paidMin != null || paidMax != null ? 1 : 0) +
      groups.values.where((g) => g.isNotEmpty).length +
      (from.isNotEmpty || to.isNotEmpty ? 1 : 0) +
      (low != null || high != null ? 1 : 0);
  bool accepts(RowData o, {DateTime? now}) {
    for (final e in groups.entries) {
      if (e.value.isEmpty) {
        continue;
      }
      if (e.key == 'kind') {
        final status = kind(o);
        if (e.value.contains(status)) continue;
        if (e.value.contains(_overdueKind) &&
            _isOverdueOrder(o, status, now ?? DateTime.now())) {
          continue;
        }
        return false;
      }
      final Iterable<Object?> values = switch (e.key) {
        'characters' => characterIds(o),
        'tags' => orderTagIds(o),
        'payment' => <Object?>{payState(o)},
        _ => <Object?>{o[e.key]},
      };
      if (!values.any(e.value.contains)) {
        return false;
      }
    }
    final day = o['orderedOn'] as String? ?? '';
    if ((from.isNotEmpty || to.isNotEmpty) && day.isEmpty) {
      return false;
    }
    if (from.isNotEmpty && day.compareTo(from) < 0 ||
        to.isNotEmpty && day.compareTo(to) > 0) {
      return false;
    }
    if (!inRange('scheduled', o['scheduled']) ||
        !inRange('due', o['due']) ||
        !inRange('completed', o['completedOn'])) {
      return false;
    }
    if (hasRange('paid') &&
        !installments(o).any((p) => inRange('paid', p['paidOn']))) {
      return false;
    }
    if (paidMin != null || paidMax != null) {
      final value = grossBase(o);
      if (o['base'] != paidCode ||
          paidMin != null && value < paidMin! ||
          paidMax != null && value > paidMax!) {
        return false;
      }
    }
    final price = o['price'] as int? ?? 0;
    return (low == null || price >= low!) && (high == null || price <= high!);
  }
}

Widget _filterChoiceWrap(List<Widget> chips) => Padding(
  padding: const EdgeInsets.only(bottom: 6),
  child: Wrap(spacing: 6, runSpacing: 6, children: chips),
);

class _FilterChoices extends StatefulWidget {
  final String hint;
  final Map<Object, String> labels;
  final Widget Function(MapEntry<Object, String>) chip;
  const _FilterChoices(this.hint, this.labels, this.chip);

  @override
  State<_FilterChoices> createState() => _FilterChoicesState();
}

class _FilterChoicesState extends State<_FilterChoices> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final matches = widget.labels.entries
        .where((e) => e.value.toLowerCase().contains(query))
        .map(widget.chip)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SearchBox(
          widget.hint,
          (v) => setState(() => query = v),
          compact: true,
          // Keep the text scroll offset separate from the tile's expanded flag.
          key: const PageStorageKey('filter-search'),
        ),
        if (matches.isEmpty)
          Padding(padding: const EdgeInsets.all(8), child: Text(tr('没有匹配结果')))
        else
          _filterChoiceWrap(matches),
      ],
    );
  }
}

class FilterPage extends StatefulWidget {
  final OrderFilter filter;
  final List<RowData> people;
  final List<String> artists;
  const FilterPage(this.filter, this.people, this.artists, {super.key});
  @override
  State<FilterPage> createState() => _FilterPageState();
}

class _FilterPageState extends State<FilterPage> {
  late final f = OrderFilter.copy(widget.filter);
  late String lo = f.low == null ? '' : decimal(f.low!),
      hi = f.high == null ? '' : decimal(f.high!);
  late String pLo = f.paidMin == null ? '' : decimal(f.paidMin!),
      pHi = f.paidMax == null ? '' : decimal(f.paidMax!);
  void apply() {
    f.paidMin = pLo.isEmpty ? null : cents(pLo);
    f.paidMax = pHi.isEmpty ? null : cents(pHi);
    for (final key in _orderDateRanges.keys) {
      final a = f.ranges[key + 'From'] ?? '', b = f.ranges[key + 'To'] ?? '';
      if (b.isNotEmpty && a.compareTo(b) > 0) {
        message(context, tr('请检查日期或金额范围'));
        return;
      }
    }
    f.low = lo.isEmpty ? null : cents(lo);
    f.high = hi.isEmpty ? null : cents(hi);
    if (pLo.isNotEmpty && f.paidMin == null ||
        pHi.isNotEmpty && f.paidMax == null ||
        f.paidMin != null && f.paidMax != null && f.paidMin! > f.paidMax! ||
        lo.isNotEmpty && f.low == null ||
        hi.isNotEmpty && f.high == null ||
        f.low != null && f.high != null && f.low! > f.high! ||
        f.to.isNotEmpty && f.from.compareTo(f.to) > 0) {
      message(context, tr('请检查日期或金额范围'));
      return;
    }
    Navigator.pop(context, f);
  }

  Widget section(String title, String key, Map<Object, String> labels) {
    if (labels.isEmpty) {
      return const SizedBox.shrink();
    }
    final chosen = f.groups.putIfAbsent(key, () => <Object>{});
    final hint = switch (key) {
      'artist' => '搜索画师',
      'characters' => '搜索角色',
      'tags' => '搜索标签',
      _ => null,
    };
    Widget chip(MapEntry<Object, String> e) => FilterChip(
      label: Text(e.value),
      selected: chosen.contains(e.key),
      onSelected: (yes) => setState(() {
        if (yes) {
          chosen.add(e.key);
        } else {
          chosen.remove(e.key);
        }
      }),
    );
    return ExpansionTile(
      key: PageStorageKey(key),
      tilePadding: EdgeInsets.zero,
      title: Text(tr(title)),
      trailing: chosen.isEmpty ? null : Text(chosen.length.toString()),
      expandedAlignment: Alignment.centerLeft,
      children: [
        if (hint != null && labels.length > 10)
          _FilterChoices(tr(hint), labels, chip)
        else
          _filterChoiceWrap(labels.entries.map(chip).toList()),
      ],
    );
  }

  Widget day(bool start, [String prefix = '']) {
    final key = prefix + (start ? 'From' : 'To');
    final value = prefix.isEmpty
        ? (start ? f.from : f.to)
        : f.ranges[key] ?? '';
    void chooseDay(String v) => setState(() {
      if (prefix.isNotEmpty) {
        f.ranges[key] = v;
      } else if (start) {
        f.from = v;
      } else {
        f.to = v;
      }
    });
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(tr(start ? '起始日' : '结束日')),
      subtitle: value.isEmpty ? null : Text(value),
      trailing: value.isEmpty
          ? const Icon(Icons.date_range)
          : IconButton(
              onPressed: () => chooseDay(''),
              icon: const Icon(Icons.clear),
            ),
      onTap: () async {
        final d = await showDatePicker(
          context: context,
          firstDate: DateTime(1900),
          lastDate: DateTime(2200),
          initialDate: DateTime.tryParse(value) ?? DateTime.now(),
        );
        if (mounted && d != null) {
          chooseDay(dateKey(d));
        }
      },
    );
  }

  Widget limit(bool min, {bool paid = false}) => Expanded(
    child: TextFormField(
      initialValue: paid ? (min ? pLo : pHi) : (min ? lo : hi),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: tr(min ? '最低金额' : '最高金额'),
        border: const OutlineInputBorder(),
      ),
      onChanged: (v) {
        if (paid) {
          if (min) {
            pLo = v.trim();
          } else {
            pHi = v.trim();
          }
        } else if (min) {
          lo = v.trim();
        } else {
          hi = v.trim();
        }
      },
    ),
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(tr('高级筛选')),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, OrderFilter()),
          child: Text(tr('重置')),
        ),
      ],
    ),
    bottomNavigationBar: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: FilledButton(onPressed: apply, child: Text(tr('应用筛选'))),
      ),
    ),
    body: ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Text(
          tr('同类任选其一，不同条件同时满足。'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        section('付款状态', 'payment', {for (final v in payStates) v: tr(v)}),
        section('阶段分类', 'kind', {
          for (final v in classes) v: tr(v),
          _overdueKind: tr(_overdueKind),
        }),
        section('绘制进度', 'stage', {
          for (final r in options('stage')) r['name']!: choiceName(r),
        }),
        section('约稿平台', 'platform', {
          '': tr('未指定'),
          for (final r in options('platform')) r['name']!: choiceName(r),
        }),
        section('画师', 'artist', {
          for (final v in widget.artists) v: v,
          for (final v in widget.filter.groups['artist'] ?? const <Object>{})
            if (v is String) v: v,
        }),
        section('角色', 'characters', {
          for (final r in widget.people) r['id']!: r['name'] as String,
        }),
        section('标签', 'tags', {
          for (final r in options('tag')) r['id']!: r['name'] as String,
        }),
        section('授权', 'license', {
          for (final v in [...rights, '未设置']) v: tr(v),
        }),
        section('约稿币种', 'currency', {
          for (final code in units.keys) code: code,
        }),
        ExpansionTile(
          key: const PageStorageKey('range-ordered'),
          tilePadding: EdgeInsets.zero,
          initiallyExpanded: f.from.isNotEmpty || f.to.isNotEmpty,
          title: Text(tr('下单日期')),
          children: [day(true), day(false)],
        ),
        for (final entry in _orderDateRanges.entries)
          ExpansionTile(
            key: PageStorageKey('range-${entry.key}'),
            tilePadding: EdgeInsets.zero,
            initiallyExpanded: f.hasRange(entry.key),
            title: Text(tr(entry.value)),
            children: [day(true, entry.key), day(false, entry.key)],
          ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(tr('总金额（原币种）')),
        ),
        Row(children: [limit(true), const SizedBox(width: 12), limit(false)]),
        menu<String>(tr('已支付（主币种）'), f.paidCode, {
          for (final code in units.keys) code: code,
        }, (code) => setState(() => f.paidCode = code)),
        Row(
          children: [
            limit(true, paid: true),
            const SizedBox(width: 12),
            limit(false, paid: true),
          ],
        ),
      ],
    ),
  );
}

class StatsPage extends StatelessWidget {
  final List<RowData> orders;
  const StatsPage(this.orders, {super.key});
  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final theme = Theme.of(context);
    Widget breakdown(String field, String title) {
      final groups = <String, List<RowData>>{};
      for (final o in orders) {
        final key = o[field] as String;
        groups.putIfAbsent(key, () => <RowData>[]).add(o);
      }
      final keys = groups.keys.toList()
        ..sort((a, b) => groups[b]!.length.compareTo(groups[a]!.length));
      return ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: Text(tr(title)),
        children: [
          for (final k in keys)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                "${k.isEmpty ? tr('未指定') : displayOption(field, k)} · ${orderCount(groups[k]!.length)}",
              ),
              subtitle: Text(totals(groups[k]!)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                final f = OrderFilter();
                f.groups[field] = {k};
                Navigator.pop(context, f);
              },
            ),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(tr('数据统计'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        children: [
          Text(tr('按下单日统计数量，按付款和退款日期统计净实付。'), style: theme.textTheme.bodySmall),
          if (orders.any((o) => installments(o).any((p) => p['paidOn'] == '')))
            Text(tr('未填写付款日期的金额仅计入累计实付。')),
          OrderCounts(orders, now, onSelect: (f) => Navigator.pop(context, f)),
          SpendingTrend(orders, now),
          ExpansionTile(
            title: Text(tr('每月明细')),
            tilePadding: EdgeInsets.zero,
            children: [
              for (int i = 0; i < 12; i++)
                Builder(
                  builder: (_) {
                    final month = DateTime(now.year, now.month - i);
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        '${dateKey(month).substring(0, 7)}   ·   ${orderCount(orderCounts(orders, month)[2])}',
                      ),
                      subtitle: Text(periodTotal(orders, month, monthly: true)),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () =>
                          Navigator.pop(context, OrderFilter.period(month)),
                    );
                  },
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 4),
            child: Text(
              tr('以下各项统计全部约稿，不限于近十二个月。'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          breakdown('artist', '按画师'),
          breakdown('platform', '按平台'),
          breakdown('currency', '约稿币种'),
          breakdown('stage', '绘制进度'),
        ],
      ),
    );
  }
}

class CharacterSummary extends StatelessWidget {
  final List<RowData> rows;
  final ValueChanged<OrderFilter> onSelect;
  const CharacterSummary(this.rows, {required this.onSelect, super.key});
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final shortcuts = _orderShortcuts(
      rows,
      now,
      includeMonth: false,
      includeActive: true,
    );
    Widget cell(String name, String value, {VoidCallback? onTap}) {
      final content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr(name), style: theme.textTheme.bodySmall),
          const SizedBox(height: 4),
          Text(
            value,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      );
      return Expanded(
        child: onTap == null
            ? content
            : Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: onTap,
                  borderRadius: appCorners(8),
                  child: content,
                ),
              ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(16),
      margin: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: appCorners(18),
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (label, count, filter) in shortcuts)
                cell(label, count.toString(), onTap: () => onSelect(filter())),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              cell('累计实付', totals(rows)),
              cell('本年实付', periodTotal(rows, now, monthly: false)),
            ],
          ),
          if (rows.any((o) => characterIds(o).length > 1))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                tr('多角色约稿按整份金额计入。'),
                style: theme.textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }
}
