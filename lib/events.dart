part of 'main.dart';

String clockText(int m) =>
    '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
Future<Map<String, List<OrderEvent>>> fullCalendar(
  Database db,
  List<RowData> orders,
) async {
  final extra = await db.rawQuery(
    '''SELECT e.*,a.name AS artist FROM artist_events e
    JOIN artists a ON a.id=e.artistId ORDER BY e.day,e.minutes,e.id''',
  );
  final events = calendarEvents(orders);
  for (final r in extra) {
    final day = r['day'] as String;
    (events[day] ??= []).add(OrderEvent(r, false, day, artistEvent: true));
  }
  return events;
}

Future<void> reschedule(Database db) async {
  if (Platform.isAndroid || _windows) {
    final orders = await readOrders(db);
    await syncEvents(await fullCalendar(db, orders), orders);
  }
}

class AlertDateField extends StatelessWidget {
  final String day, value, title;
  final ValueChanged<String> change;
  final bool defaults;
  const AlertDateField(
    this.day,
    this.value,
    this.change, {
    required this.title,
    this.defaults = true,
    super.key,
  });
  @override
  Widget build(BuildContext context) {
    final fixed = validDay(value);
    final end = DateTime.parse(day);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: const Icon(Icons.notifications_outlined),
      title: Text(title),
      subtitle: Text(
        fixed ? value : tr(defaults && value == '' ? '跟随提醒设置' : '不提醒'),
      ),
      trailing: PopupMenuButton<String>(
        tooltip: tr('提醒日期'),
        onSelected: change,
        itemBuilder: (_) => [
          if (defaults) PopupMenuItem(value: '', child: Text(tr('跟随提醒设置'))),
          PopupMenuItem(value: defaults ? 'off' : '', child: Text(tr('不提醒'))),
        ],
      ),
      onTap: () async {
        dismissEditorKeyboard();
        final initial = DateTime.tryParse(value) ?? end;
        final result = await showDatePicker(
          context: context,
          helpText: title,
          firstDate: DateTime(1900),
          lastDate: end,
          initialDate: initial.isAfter(end) ? end : initial,
        );
        if (result != null && context.mounted) {
          change(dateKey(result));
        }
      },
    );
  }
}

class ArtistEventEditor extends StatefulWidget {
  final Database db;
  final RowData artist;
  final RowData? item;
  const ArtistEventEditor(this.db, this.artist, [this.item]);
  @override
  State<ArtistEventEditor> createState() => _ArtistEventEditorState();
}

class _ArtistEventEditorState extends State<ArtistEventEditor> {
  late final RowData data = Map<String, Object?>.from(
    widget.item ??
        {
          'artistId': widget.artist['id'],
          'title': '',
          'note': '',
          'day': dateKey(DateTime.now()),
          'minutes': -1,
          'alert': '',
          'alertMinutes': -1,
        },
  )..remove('artist');
  bool busy = false;
  Future<void> save({bool remove = false}) async {
    if (busy) {
      return;
    }
    if (remove &&
        !await confirm(context, tr('删除记录？'), data['title'] as String)) {
      return;
    }
    if (!mounted) {
      return;
    }
    if (!remove &&
        data['alert'] == data['day'] &&
        (data['minutes'] as int) >= 0 &&
        (data['alertMinutes'] as int) > (data['minutes'] as int)) {
      message(context, tr('提醒时间不能晚于事件时间'));
      return;
    }
    if (!remove && (data['title'] as String).isEmpty) {
      message(context, tr('请输入名称'));
      return;
    }
    setState(() => busy = true);
    try {
      final args = [data['id']];
      if (remove) {
        await widget.db.delete('artist_events', where: 'id=?', whereArgs: args);
      } else if (widget.item == null) {
        await widget.db.insert('artist_events', data);
      } else {
        await widget.db.update(
          'artist_events',
          data,
          where: 'id=?',
          whereArgs: args,
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => busy = false);
        message(context, tr('保存失败'));
      }
      return;
    }
    try {
      await reschedule(widget.db);
    } catch (_) {
      if (mounted) {
        message(context, tr('提醒设置失败'));
      }
    }
    if (mounted) {
      Navigator.pop(context, true);
    }
  }

  Widget timeField(String key, String title) {
    final m = data[key] as int;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(tr(title)),
      leading: const Icon(Icons.schedule),
      subtitle: Text(
        m < 0 ? tr(key == 'minutes' ? '全天' : '跟随提醒设置') : clockText(m),
      ),
      trailing: m < 0
          ? null
          : IconButton(
              icon: const Icon(Icons.clear),
              onPressed: () => setState(() => data[key] = -1),
            ),
      onTap: () async {
        dismissEditorKeyboard();
        final t = await showTimePicker(
          context: context,
          initialTime: m < 0
              ? TimeOfDay.now()
              : TimeOfDay(hour: m ~/ 60, minute: m % 60),
        );
        if (t != null && mounted) {
          setState(() => data[key] = t.hour * 60 + t.minute);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) => _DraftGuard(
    values: data,
    busy: busy,
    child: Scaffold(
      appBar: AppBar(
        title: Text(tr('画师事件')),
        actions: [
          TextButton(
            onPressed: busy ? null : () => save(),
            child: Text(tr('保存')),
          ),
        ],
      ),
      body: AbsorbPointer(
        absorbing: busy,
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Text(
              widget.artist['name'] as String,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 20),
            TextFormField(
              initialValue: data['title'] as String,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: tr('事件名称'),
                hintText: tr('开放约稿'),
              ),
              onChanged: (s) => setState(() => data['title'] = s.trim()),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('事件日期')),
              subtitle: Text(data['day'] as String),
              leading: const Icon(Icons.event_outlined),
              onTap: () async {
                dismissEditorKeyboard();
                final d = await showDatePicker(
                  context: context,
                  initialDate: DateTime.parse(data['day'] as String),
                  firstDate: DateTime(1900),
                  lastDate: DateTime(2200, 12, 31),
                );
                if (mounted && d != null) {
                  setState(() {
                    data['day'] = dateKey(d);
                    if ((data['alert'] as String).compareTo(dateKey(d)) > 0) {
                      data['alert'] = '';
                    }
                  });
                }
              },
            ),
            timeField('minutes', '事件时间'),
            const Divider(),
            AlertDateField(
              data['day'] as String,
              data['alert'] as String,
              (v) => setState(() {
                data['alert'] = v;
                if (v == data['day'] && data['alertMinutes'] == -1) {
                  data['alertMinutes'] = data['minutes'];
                }
              }),
              defaults: false,
              title: tr('提醒日期'),
            ),
            if (data['alert'] != '') timeField('alertMinutes', '提醒时间'),
            Text(
              tr('请先开启约稿提醒总开关。'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 18),
            TextFormField(
              initialValue: data['note'] as String,
              maxLines: 3,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: tr('备注'),
              ),
              onChanged: (s) => setState(() => data['note'] = s.trim()),
            ),
            if (widget.item != null)
              TextButton(
                onPressed: busy ? null : () => save(remove: true),
                child: Text(tr('删除')),
              ),
          ],
        ),
      ),
    ),
  );
}
