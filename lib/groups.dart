part of 'main.dart';

enum GroupMode { none, platform, artist, character, license, tag }

String groupLabel(GroupMode mode) => tr(switch (mode) {
  GroupMode.none => '不分组',
  GroupMode.platform => '按平台',
  GroupMode.artist => '按画师',
  GroupMode.character => '按角色',
  GroupMode.license => '按授权',
  GroupMode.tag => '按标签',
});

IconData _groupIcon(GroupMode mode) => switch (mode) {
  GroupMode.none => Icons.view_agenda_outlined,
  GroupMode.platform => Icons.apps_rounded,
  GroupMode.artist => Icons.brush_outlined,
  GroupMode.character => Icons.people_outline_rounded,
  GroupMode.license => Icons.verified_user_outlined,
  GroupMode.tag => Icons.local_offer_outlined,
};

class OrderGroupMenu extends StatelessWidget {
  final GroupMode current;
  final ValueChanged<GroupMode> onSelected;
  const OrderGroupMenu({
    required this.current,
    required this.onSelected,
    super.key,
  });
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return PopupMenuButton<GroupMode>(
      tooltip: groupLabel(current),
      position: PopupMenuPosition.under,
      constraints: const BoxConstraints.tightFor(width: 228),
      color: colors.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      elevation: 4,
      borderRadius: appCorners(12),
      shape: RoundedRectangleBorder(
        borderRadius: appCorners(20),
        side: BorderSide(color: colors.outlineVariant.withAlpha(140)),
      ),
      clipBehavior: Clip.antiAlias,
      onSelected: onSelected,
      itemBuilder: (context) => [
        for (final mode in GroupMode.values) ...[
          if (mode == GroupMode.platform)
            const PopupMenuDivider(height: 12, indent: 18, endIndent: 18),
          _orderMenuItem(
            context,
            mode,
            groupLabel(mode),
            _groupIcon(mode),
            mode == current,
          ),
        ],
      ],
      child: SizedBox(
        height: 48,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(_groupIcon(current), size: 18, color: colors.primary),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                groupLabel(current),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelLarge
                    ?.copyWith(color: colors.primary),
              ),
            ),
            Icon(Icons.expand_more, size: 18, color: colors.primary),
          ],
        ),
      ),
    );
  }
}

class OrderGroup {
  final Object key;
  final String title;
  final List<RowData> rows = [];
  final int? tint;
  OrderGroup(this.key, this.title, {this.tint});
}

// Input is already filtered and date-sorted. Group membership never changes orders.
List<OrderGroup> orderGroups(
  List<RowData> sorted,
  GroupMode mode,
  List<RowData> people, {
  List<String> artists = const [],
}) {
  final groups = <Object, OrderGroup>{};
  final fallback = OrderGroup(
    '',
    tr(
      mode == GroupMode.tag
          ? '无标签'
          : mode == GroupMode.character
          ? '未关联角色'
          : '未指定',
    ),
  );
  if (mode == GroupMode.character || mode == GroupMode.tag) {
    for (final p in (mode == GroupMode.tag ? options('tag') : people)) {
      groups[p['id'] as int] = OrderGroup(
        p['id'] as int,
        p['name'] as String,
        tint: p['tint'] as int?,
      );
    }
  } else if (mode == GroupMode.license) {
    for (final name in [...rights, '未设置']) {
      groups[name] = OrderGroup(name, tr(name));
    }
  } else if (mode == GroupMode.artist) {
    for (final name in artists) {
      groups[name] = OrderGroup(name, name);
    }
  } else if (mode == GroupMode.platform) {
    for (final p in options('platform')) {
      final name = p['name'] as String;
      groups[name] = OrderGroup(name, choiceName(p), tint: p['tint'] as int?);
    }
  }
  for (final row in sorted) {
    if (mode == GroupMode.character || mode == GroupMode.tag) {
      var found = false;
      for (final id
          in (mode == GroupMode.tag ? orderTagIds(row) : characterIds(row))) {
        final group = groups[id];
        if (group != null) {
          group.rows.add(row);
          found = true;
        }
      }
      if (!found) {
        fallback.rows.add(row);
      }
    } else {
      final name = row[mode.name]?.toString().trim() ?? '';
      if (name.isEmpty && mode == GroupMode.license) {
        groups['未设置']!.rows.add(row);
        continue;
      }
      if (name.isEmpty) {
        fallback.rows.add(row);
        continue;
      }
      groups.putIfAbsent(name, () => OrderGroup(name, name)).rows.add(row);
    }
  }
  return [
    ...groups.values.where((g) => g.rows.isNotEmpty),
    if (fallback.rows.isNotEmpty) fallback,
  ];
}

String scheduleLabel(Object? date) {
  if (date is! String || date.length != 10) {
    return tr('未定');
  }
  return date.substring(5).replaceAll('-', '/');
}

class PendingSummary extends StatelessWidget {
  final List<RowData> orders;
  final bool expanded;
  final VoidCallback toggle;
  final FxTable? rates;
  const PendingSummary(
    this.orders,
    this.expanded,
    this.toggle, {
    super.key,
    this.rates,
  });
  @override
  Widget build(BuildContext context) {
    final sums = currencyTotals(orders, pending: true);
    final original = Map<String, int>.of(sums);
    final converted = <String, int>{};
    final estimated = mergePendingRates(
      sums,
      unit,
      rates,
      converted: converted,
    );
    final codes = orderedCodes(sums.keys);
    if (estimated) {
      codes.remove(unit);
      codes.insert(0, unit);
    }
    if (codes.isEmpty) {
      codes.add(unit);
    }
    final theme = Theme.of(context);
    final style = codes.length == 1
        ? theme.textTheme.titleLarge
        : theme.textTheme.bodyMedium;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr('待付'),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 5),
        for (final code in codes.take(expanded ? codes.length : 2))
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: _pendingValue(
              code,
              sums[code] ?? 0,
              style?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
              original,
              converted,
              estimated && code == unit,
            ),
          ),
        if (codes.length > 2)
          TextButton(
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(48, 36),
              alignment: Alignment.centerLeft,
              visualDensity: VisualDensity.compact,
            ),
            onPressed: toggle,
            child: Text(
              expanded ? tr('收起币种') : tr('展开其余 {} 项', codes.length - 2),
            ),
          ),
      ],
    );
  }
}
