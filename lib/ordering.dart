part of 'main.dart';

class OrderSortMenu extends StatelessWidget {
  final int current;
  final ValueChanged<int> onSelected;
  const OrderSortMenu({
    super.key,
    required this.current,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    const labels = ['交稿期限 · 从旧到新', '交稿期限 · 从新到旧', '下单日期 · 从旧到新', '下单日期 · 从新到旧'];
    PopupMenuItem<int> option(int index) => _orderMenuItem(
      context,
      index,
      tr(labels[index]),
      index.isOdd ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
      index == current,
    );

    return PopupMenuButton<int>(
      icon: const Icon(Icons.sort),
      tooltip: tr('日期排序'),
      position: PopupMenuPosition.under,
      constraints: const BoxConstraints.tightFor(width: 288),
      color: colors.surfaceContainerLow,
      surfaceTintColor: Colors.transparent,
      elevation: 4,
      shape: RoundedRectangleBorder(
        borderRadius: appCorners(20),
        side: BorderSide(color: colors.outlineVariant.withAlpha(140)),
      ),
      clipBehavior: Clip.antiAlias,
      onSelected: onSelected,
      itemBuilder: (_) => [
        option(1),
        option(0),
        const PopupMenuDivider(height: 12, indent: 18, endIndent: 18),
        option(3),
        option(2),
      ],
    );
  }
}

PopupMenuItem<T> _orderMenuItem<T>(
  BuildContext context,
  T value,
  String label,
  IconData icon,
  bool selected,
) {
  final theme = Theme.of(context);
  final colors = theme.colorScheme;
  final ink = selected ? colors.primary : colors.onSurfaceVariant;
  return PopupMenuItem<T>(
    value: value,
    padding: const EdgeInsets.symmetric(horizontal: 6),
    child: Semantics(
      selected: selected,
      child: Ink(
        decoration: BoxDecoration(
          color: selected ? colors.primary.withAlpha(24) : null,
          borderRadius: appCorners(14),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: [
              Icon(icon, size: 18, color: ink),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: selected ? ink : colors.onSurface,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (selected)
                Icon(Icons.check_rounded, size: 20, color: ink)
              else
                const SizedBox(width: 20),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<List<RowData>> alphabetical(List<RowData> input) async {
  final rows = input.toList();
  final names = [
    for (final row in rows) (row['name'] as String).trim().toLowerCase(),
  ];
  var keys = names;
  if (names.any((n) => RegExp(r'[\u3400-\u9fff]').hasMatch(n))) {
    try {
      final native = Platform.isWindows
          ? [
              for (final name in names)
                PinyinHelper.getPinyinE(name, separator: ''),
            ]
          : await documents.invokeListMethod<String>('sortKeys', {
              'names': names,
            });
      if (native != null && native.length == names.length) {
        keys = native;
      }
    } on PlatformException catch (_) {
    } on MissingPluginException catch (_) {}
  }
  final indices = List<int>.generate(names.length, (i) => i);
  indices.sort((a, b) {
    final cmp = keys[a].compareTo(keys[b]);
    if (cmp != 0) {
      return cmp;
    }
    final tie = names[a].compareTo(names[b]);
    if (tie != 0) {
      return tie;
    }
    return (rows[a]['id'] as int).compareTo(rows[b]['id'] as int);
  });
  return [for (final i in indices) rows[i]];
}

class SearchBox extends StatefulWidget {
  final String hint;
  final ValueChanged<String> onQuery;
  final bool compact;
  const SearchBox(this.hint, this.onQuery, {this.compact = false, super.key});
  @override
  State<SearchBox> createState() => _SearchBoxState();
}

class _SearchBoxState extends State<SearchBox>
    with AutomaticKeepAliveClientMixin<SearchBox> {
  @override
  bool get wantKeepAlive => true;
  final controller = TextEditingController();
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void update(String s) {
    setState(() {});
    widget.onQuery(s.trim().toLowerCase());
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Padding(
      padding: widget.compact
          ? const EdgeInsets.symmetric(vertical: 4)
          : const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: TextField(
        controller: controller,
        onTapOutside: (_) => dismissEditorKeyboard(),
        onChanged: update,
        style: widget.compact ? Theme.of(context).textTheme.bodySmall : null,
        decoration: InputDecoration(
          hintText: widget.hint,
          isDense: widget.compact,
          contentPadding: widget.compact
              ? const EdgeInsets.symmetric(vertical: 9, horizontal: 10)
              : null,
          prefixIconConstraints: widget.compact
              ? const BoxConstraints(minWidth: 36, minHeight: 36)
              : null,
          suffixIconConstraints: widget.compact
              ? const BoxConstraints.tightFor(width: 36, height: 36)
              : null,
          prefixIcon: Icon(Icons.search, size: widget.compact ? 18 : 24),
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: tr('清空搜索'),
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    controller.clear();
                    update('');
                  },
                ),
          filled: true,
          fillColor: Theme.of(context).colorScheme.surfaceContainerLow,
          border: OutlineInputBorder(
            borderRadius: appCorners(28),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: appCorners(28),
            borderSide: BorderSide(
              color: Theme.of(context).colorScheme.primary,
              width: 1.5,
            ),
          ),
        ),
      ),
    );
  }
}

class TagSelector extends StatelessWidget {
  final List<RowData> people;
  final Set<int> selected;
  final ValueChanged<int> onToggle;
  final VoidCallback? onCreate;
  const TagSelector({
    required this.people,
    required this.selected,
    required this.onToggle,
    this.onCreate,
    super.key,
  });
  @override
  Widget build(BuildContext context) => _ChoiceSection(
    rows: people,
    selected: selected,
    toggle: onToggle,
    create: onCreate,
    isTag: false,
  );
}

class _ChoiceSection extends StatefulWidget {
  final List<RowData> rows;
  final Set<int> selected;
  final ValueChanged<int> toggle;
  final VoidCallback? create;
  final bool isTag;
  const _ChoiceSection({
    required this.rows,
    required this.selected,
    required this.toggle,
    required this.create,
    required this.isTag,
  });
  @override
  State<_ChoiceSection> createState() => _ChoiceSectionState();
}

class _ChoiceSectionState extends State<_ChoiceSection> {
  String query = '';
  late bool expanded = !widget.isTag;
  Widget characterChip(BuildContext context, RowData row) {
    final id = row['id'] as int;
    final selected = widget.selected.contains(id);
    final (surface, ink) = tagColors(
      row['tint'] as int? ?? seed,
      Theme.of(context).brightness,
    );
    return FilterChip(
      key: ValueKey(id),
      selected: selected,
      selectedColor: surface,
      checkmarkColor: ink,
      side: selected ? BorderSide(color: ink.withAlpha(160), width: 1.3) : null,
      label: Text(
        row['name'] as String,
        overflow: TextOverflow.ellipsis,
        style: selected
            ? TextStyle(color: ink, fontWeight: FontWeight.w600)
            : null,
      ),
      onSelected: (_) => widget.toggle(id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tag = widget.isTag;
    final large = widget.rows.length > 10;
    final open = !large || expanded;
    final label = tr(tag ? '标签' : '关联角色');
    final matches = widget.rows.where(
      (row) =>
          widget.selected.contains(row['id']) ||
          (open &&
              (!large ||
                  (row['name'] as String).toLowerCase().contains(query))),
    );
    final title = Text(label, style: Theme.of(context).textTheme.titleSmall);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (large)
              Tooltip(
                message: tr(open ? '收起' : '展开'),
                child: TextButton(
                  key: ValueKey(tag ? 'toggle-tags' : 'toggle-characters'),
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 44),
                  ),
                  onPressed: () {
                    dismissEditorKeyboard();
                    setState(() {
                      expanded = !expanded;
                      query = '';
                    });
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(child: title),
                      const SizedBox(width: 6),
                      Text(
                        '${widget.selected.length}/${widget.rows.length}',
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                      Icon(
                        open ? Icons.expand_less : Icons.expand_more,
                        size: 20,
                      ),
                    ],
                  ),
                ),
              )
            else
              title,
            if (widget.create != null)
              TextButton.icon(
                onPressed: widget.create,
                icon: const Icon(Icons.add, size: 18),
                label: Text(tr(tag ? '新建标签' : '新建角色')),
              ),
          ],
        ),
        if (large && open)
          SearchBox(
            tr(tag ? '搜索标签' : '搜索角色'),
            (v) => setState(() => query = v),
            compact: true,
          ),
        if (open && large && matches.isEmpty)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(tr(tag ? '没有匹配的标签' : '没有匹配的角色')),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 2,
          children: [
            for (final row in matches)
              if (tag)
                OrderTagChip(
                  row,
                  key: ValueKey('tag-${row['id']}'),
                  selected: widget.selected.contains(row['id']),
                  onTap: () => widget.toggle(row['id'] as int),
                )
              else
                characterChip(context, row),
          ],
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}
