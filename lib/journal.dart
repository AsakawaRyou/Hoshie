part of 'main.dart';

class MilestoneEditor extends StatefulWidget {
  final Database db;
  final RowData order;
  final RowData? entry;
  const MilestoneEditor(this.db, this.order, this.entry, {super.key});
  @override
  State<MilestoneEditor> createState() => _MilestoneEditorState();
}

class _MilestoneEditorState extends State<MilestoneEditor> {
  late String day = widget.entry?['day'] as String? ?? dateKey(DateTime.now());
  late String stage =
      (widget.entry?['stage'] ?? widget.order['stage']) as String;
  late String note = widget.entry?['note'] as String? ?? '';
  bool busy = false;
  Future<void> save({bool remove = false}) async {
    if (busy) {
      return;
    }
    if (remove && !await confirm(context, tr('删除记录？'), tr('仅修改历史，不改变当前进度。'))) {
      return;
    }
    if (!mounted) {
      return;
    }
    setState(() => busy = true);
    try {
      final args = [widget.entry?['id']];
      final values = {
        'stage': stage,
        'day': day,
        'note': note,
        'orderId': widget.order['id'],
      };
      if (remove) {
        await widget.db.delete('milestones', where: 'id=?', whereArgs: args);
      } else if (widget.entry == null) {
        await widget.db.insert('milestones', values);
      } else {
        await widget.db.update(
          'milestones',
          values,
          where: 'id=?',
          whereArgs: args,
        );
      }
      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (_) {
      if (mounted) {
        setState(() => busy = false);
        message(context, tr('保存失败'));
      }
    }
  }

  @override
  Widget build(BuildContext context) => _DraftGuard(
    values: [stage, day, note],
    busy: busy,
    child: Scaffold(
      appBar: AppBar(
        title: Text(tr('进度历史')),
        actions: [
          TextButton(
            onPressed: busy ? null : () => save(),
            child: Text(tr('保存')),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Text(
            tr('仅修改历史，不改变当前进度。'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          menu<String>(tr('绘制进度'), stage, {
            stage: displayOption('stage', stage),
            for (final s in options('stage'))
              s['name'] as String: choiceName(s),
          }, (s) => setState(() => stage = s)),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event_outlined),
            title: Text(day),
            onTap: () async {
              final chosen = await showDatePicker(
                context: context,
                initialDate: DateTime.parse(day),
                firstDate: DateTime(1900),
                lastDate: DateTime(2200, 12, 31),
              );
              if (mounted && chosen != null) {
                setState(() => day = dateKey(chosen));
              }
            },
          ),
          TextFormField(
            initialValue: note,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: tr('备注'),
              border: const OutlineInputBorder(),
            ),
            onChanged: (v) => setState(() => note = v.trim()),
          ),
          if (widget.entry != null)
            TextButton(
              onPressed: busy ? null : () => save(remove: true),
              child: Text(tr('删除')),
            ),
        ],
      ),
    ),
  );
}

class Journal extends StatelessWidget {
  final RowData item;
  final ValueChanged<RowData?> edit;
  const Journal(this.item, this.edit, {super.key});
  @override
  Widget build(BuildContext context) {
    final events = <(String, String, RowData?)>[];
    if (validDay(item['orderedOn'])) {
      events.add((item['orderedOn'] as String, tr('下单'), null));
    }
    for (final r in recordsOf(item, 'milestones')) {
      events.add((r['day'] as String, displayOption('stage', r['stage']), r));
    }
    for (final key in ['payments', 'refunds']) {
      for (final r in recordsOf(item, key)) {
        if (validDay(r['paidOn'])) {
          events.add((
            r['paidOn'] as String,
            '${tr(key == 'refunds' ? '退款' : '付款')} · ${pairedAmount(item, r['paid'] as int, r['actual'] as int)}',
            null,
          ));
        }
      }
    }
    final indices = List.generate(events.length, (i) => i)
      ..sort((a, b) {
        final cmp = events[b].$1.compareTo(events[a].$1);
        return cmp == 0 ? b.compareTo(a) : cmp;
      });
    return Column(
      children: [
        for (final (pos, index) in indices.indexed)
          _TimelineEntry(
            events[index],
            pos == 0,
            pos == indices.length - 1,
            edit,
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => edit(null),
            icon: const Icon(Icons.add),
            label: Text(tr('补录进度')),
          ),
        ),
      ],
    );
  }
}

class _TimelineEntry extends StatelessWidget {
  final (String, String, RowData?) event;
  final bool first, last;
  final ValueChanged<RowData?> edit;
  const _TimelineEntry(this.event, this.first, this.last, this.edit);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final note = event.$3?['note'] as String? ?? '';
    return InkWell(
      borderRadius: _windows ? BorderRadius.circular(12) : null,
      onTap: event.$3 == null ? null : () => edit(event.$3),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 94,
              child: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  event.$1,
                  textAlign: TextAlign.end,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            SizedBox(
              width: 32,
              child: Column(
                children: [
                  Container(
                    height: 16,
                    width: 2,
                    color: first ? null : colors.outlineVariant,
                  ),
                  Icon(Icons.circle, size: 10, color: colors.primary),
                  Expanded(
                    child: Container(
                      width: 2,
                      color: last ? null : colors.outlineVariant,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 11),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(event.$2, style: theme.textTheme.titleSmall),
                    if (note.isNotEmpty)
                      Text(note, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
            ),
            if (event.$3 != null)
              const Padding(
                padding: EdgeInsets.only(top: 12, left: 8),
                child: Icon(Icons.edit_outlined, size: 16),
              ),
          ],
        ),
      ),
    );
  }
}

class _LinkedOrders extends StatefulWidget {
  final Database db;
  final Directory folder;
  final RowData option;
  const _LinkedOrders(this.db, this.folder, this.option);

  @override
  State<_LinkedOrders> createState() => _LinkedOrdersState();
}

class _LinkedOrdersState extends State<_LinkedOrders>
    with CloudSyncSurface<_LinkedOrders> {
  @override
  bool get allowsCloudPull => false;
  @override
  bool get allowsCloudUpload => true;

  late Future<List<RowData>> orders = readOrders(widget.db);
  bool opening = false;

  Future<void> open(RowData order) async {
    if (opening) return;
    opening = true;
    try {
      final people = await alphabetical(await widget.db.query('characters'));
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      final route = MaterialPageRoute<void>(
        builder: (_) => Details(widget.db, widget.folder, people, order),
      );
      await Navigator.push<void>(context, route);
      if (!mounted) return;
      final updated = readOrders(widget.db);
      setState(() => orders = updated);
      final rows = await updated;
      try {
        await syncEvents(await fullCalendar(widget.db, rows), rows);
      } catch (_) {
        if (mounted) message(context, tr('提醒设置失败'));
      }
    } catch (_) {
      if (mounted) message(context, tr('读取失败'));
    } finally {
      opening = false;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(choiceName(widget.option))),
    body: FutureBuilder<List<RowData>>(
      future: orders,
      builder: (_, s) {
        if (s.hasError) return Center(child: Text(tr('读取失败')));
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final option = widget.option;
        final rows = s.data!.where((row) {
          if (option['category'] == 'platform') {
            return row['platform'] == option['name'];
          }
          return orderTagIds(row).contains(option['id']);
        }).toList();
        if (rows.isEmpty) return Center(child: Text(tr('暂无关联稿件')));
        return ListView.builder(
          itemCount: rows.length,
          itemBuilder: (_, i) => OrderListRow(
            rows[i],
            sortOrdered: false,
            onTap: () => open(rows[i]),
          ),
        );
      },
    ),
  );
}
