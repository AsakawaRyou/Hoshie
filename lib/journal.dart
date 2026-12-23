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
        for (final i in indices)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              Icons.circle,
              size: 9,
              color: Theme.of(context).colorScheme.primary,
            ),
            minLeadingWidth: 12,
            title: Text(events[i].$2),
            subtitle: Text(
              [
                events[i].$1,
                if ((events[i].$3?['note'] ?? '') != '') events[i].$3!['note'],
              ].join(' · '),
            ),
            trailing: events[i].$3 == null
                ? null
                : const Icon(Icons.edit_outlined, size: 16),
            onTap: events[i].$3 == null ? null : () => edit(events[i].$3),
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

class TagOrders extends StatelessWidget {
  final Database db;
  final Directory folder;
  final RowData tag;
  const TagOrders(this.db, this.folder, this.tag, {super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tag['name'] as String)),
    body: FutureBuilder<List<RowData>>(
      future: readOrders(db),
      builder: (_, s) {
        if (s.hasError) {
          return Center(child: Text(tr('读取失败')));
        }
        if (!s.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        return ListView(
          children: [
            for (final row in s.data!.where(
              (r) => orderTagIds(r).contains(tag['id']),
            ))
              OrderListRow(
                row,
                sortOrdered: false,
                onTap: () async {
                  try {
                    final people = await alphabetical(
                      await db.query('characters'),
                    );
                    if (context.mounted &&
                        ModalRoute.of(context)?.isCurrent == true) {
                      await Navigator.pushReplacement<void, Object?>(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => Details(db, folder, people, row),
                        ),
                      );
                    }
                  } catch (_) {
                    if (context.mounted) {
                      message(context, tr('读取失败'));
                    }
                  }
                },
              ),
          ],
        );
      },
    ),
  );
}
