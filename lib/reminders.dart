part of 'main.dart';

// The launcher needs only a short agenda and aggregate totals. Notification
// preferences (including disabled alerts) do not hide calendar entries here.
Map<String, Object> homeWidgetData(
  Map<String, List<OrderEvent>> events,
  List<RowData> orders,
  DateTime now,
) {
  final today = dateKey(now);
  final days = events.keys.toList()..sort();
  final agenda = <Map<String, Object>>[];
  const maxEntries = 64;
  for (final day in days) {
    // calendarEvents only includes ongoing orders. Retain their missed
    // deadlines, but never a past start date or an artist event.
    final past = day.compareTo(today) < 0;
    final entries = events[day]!.where(
      (e) => !e.artistEvent && (!past || !e.start),
    );
    for (final e in entries.take(maxEntries - agenda.length)) {
      final title = e.order['title'] as String;
      final artist = (e.order['artist'] as String?)?.trim() ?? '';
      agenda.add({
        'orderId': e.order['id'] as int,
        'date': day,
        'start': e.start,
        'title': String.fromCharCodes(title.runes.take(80)),
        if (artist.isNotEmpty) 'artist': String.fromCharCodes(artist.runes.take(80)),
      });
    }
    if (agenda.length == maxEntries) break;
  }
  return {
    'asOf': today,
    'locale': locales[language].toLanguageTag(),
    'agenda': agenda,
    'active': orders.where((o) => kind(o) == '进行中').length,
    'unpaid': orders.where((o) => unpaidAmount(o) > 0).length,
    'paidByMonth': widgetPaidTotals(orders, now),
  };
}

// Store only display totals, so the launcher can roll over at a month boundary
// without starting Flutter or receiving individual transactions.
Map<String, List<String>> widgetPaidTotals(List<RowData> orders, DateTime now) {
  String month(int offset) =>
      dateKey(DateTime(now.year, now.month + offset)).substring(0, 7);
  final months = [for (var i = -11; i < 12; i++) month(i)];
  final buckets = {for (final key in months) key: <String, int>{}};
  for (final entry in paymentEntries(orders)) {
    if (entry.date.length < 7) continue;
    final bucket = buckets[entry.date.substring(0, 7)];
    if (bucket == null) continue;
    bucket[entry.base] = (bucket[entry.base] ?? 0) + entry.actual;
  }
  final result = <String, List<String>>{};
  for (var i = 0; i < 12; i++) {
    final sums = <String, int>{};
    for (final key in months.skip(i).take(12)) {
      buckets[key]!.forEach((code, cents) {
        sums[code] = (sums[code] ?? 0) + cents;
      });
    }
    if (sums.isEmpty) sums[unit] = 0;
    result[months[i + 11]] = [
      for (final code in orderedCodes(sums.keys)) amount(code, sums[code]!),
    ];
  }
  return result;
}

Future<void> syncEvents(
  Map<String, List<OrderEvent>> events,
  List<RowData> orders,
) async {
  if (_windows) return _desktopReminders.refresh(events);
  if (!Platform.isAndroid) {
    return;
  }
  try {
    final data = homeWidgetData(events, orders, DateTime.now());
    await documents.invokeMethod<void>('widgets', jsonEncode(data));
  } catch (error) {
    debugPrint('Widget data unavailable: $error');
  }
  await documents.invokeMethod<void>('events', {
    'channel': tr('约稿提醒'),
    'events': jsonEncode([
      for (final day in events.values)
        for (final e in day)
          if (e.alert != 'off' && (!e.artistEvent || validDay(e.alert)))
            {
              'day': e.date,
              'id': e.order['id'],
              'start': e.start,
              'text': e.summary,
              'artistEvent': e.artistEvent,
              if (validDay(e.alert)) 'fixed': e.alert,
              if (e.customMinutes != null) 'minutes': e.customMinutes,
            },
    ]),
  });
}

const reminderDays = [0, 1, 3, 7];
const maxLeadDays = 3650;
List<int> validDays(Object? raw) {
  if (raw is! List) {
    return [];
  }
  return raw
      .whereType<int>()
      .where((d) => d >= 0 && d <= maxLeadDays)
      .toSet()
      .toList()
    ..sort();
}

List<int> selectedReminders(Map<String, dynamic>? config) {
  final days = validDays(config?['leads']);
  if (days.isNotEmpty) {
    return days;
  }
  final legacy = validDays([config?['lead']]);
  return legacy.isEmpty ? [0] : legacy;
}

List<int> customReminders(Map<String, dynamic>? config) => validDays([
  ...validDays(config?['customLeads']),
  ...selectedReminders(config),
]).where((d) => !reminderDays.contains(d)).toList();

class ReminderPage extends StatefulWidget {
  const ReminderPage({super.key});
  @override
  State<ReminderPage> createState() => _ReminderPageState();
}

class _ReminderPageState extends State<ReminderPage>
    with WidgetsBindingObserver {
  Map<String, dynamic>? config;
  bool busy = false, adding = false, forStart = false;
  Map<String, dynamic>? target(bool forStart) {
    final c = config;
    if (c == null || !forStart) {
      return c;
    }
    return {
      'leads': c['startLeads'] ?? c['leads'],
      'customLeads': c['startCustom'] ?? c['customLeads'],
      'lead': c['lead'],
    };
  }

  final input = TextEditingController();
  String? error;
  Future<void> changeDay(
    bool forStart,
    int day,
    bool checked, {
    bool remove = false,
  }) async {
    if (busy) {
      return;
    }
    final next = selectedReminders(target(forStart)).toSet();
    final custom = customReminders(target(forStart)).toSet();
    if (checked) {
      next.add(day);
    } else {
      next.remove(day);
    }
    if (next.isEmpty) {
      message(context, tr('请至少选择一个提醒日期'));
      return;
    }
    if (remove) {
      custom.remove(day);
    } else if (!reminderDays.contains(day)) {
      custom.add(day);
    }
    await update({
      (forStart ? 'startLeads' : 'leads'): next.toList()..sort(),
      (forStart ? 'startCustom' : 'customLeads'): custom.toList()..sort(),
    });
  }

  Future<void> addDay() async {
    if (busy) {
      return;
    }
    final raw = input.text.trim();
    final day = RegExp(r'^[0-9]+$').hasMatch(raw) ? int.tryParse(raw) : null;
    if (day == null || day < 1 || day > maxLeadDays) {
      setState(() => error = tr('请输入 1 至 3650 的整数'));
      return;
    }
    if (selectedReminders(target(forStart)).contains(day)) {
      setState(() => error = tr('该提醒已选中'));
      return;
    }
    dismissEditorKeyboard();
    await changeDay(forStart, day, true);
    if (mounted && selectedReminders(target(forStart)).contains(day)) {
      closeInput();
    }
  }

  void closeInput() {
    input.clear();
    setState(() {
      adding = false;
      error = null;
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    update();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    input.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      update();
    }
  }

  Future<void> update([Map<String, Object> changes = const {}]) async {
    if (busy) {
      return;
    }
    setState(() => busy = true);
    try {
      config = _windows
          ? await _desktopReminders.settings(changes)
          : await documents.invokeMapMethod<String, dynamic>(
              'reminders',
              changes,
            );
    } catch (_) {
      if (mounted) {
        message(context, tr('提醒设置失败'));
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  Future<void> testNotice() async {
    try {
      if (_windows) {
        await _desktopReminders.show(tr('测试通知已送达'));
      } else {
        await documents.invokeMethod<void>('testNotice', {
          'text': tr('测试通知已送达'),
        });
      }
    } catch (_) {
      if (mounted) {
        message(context, tr('提醒设置失败'));
      }
    }
  }

  Widget optionsFor(bool start) {
    final prefix = start ? 'start-' : '';
    final editing = adding && forStart == start;
    final selected = selectedReminders(target(start));
    final custom = customReminders(target(start));
    return Column(
      key: ValueKey(start),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text(
            tr('提醒日期（可多选）'),
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final days in validDays([...reminderDays, ...custom]))
                InputChip(
                  key: ValueKey('${prefix}lead-$days'),
                  label: Text(
                    days == 0
                        ? tr('当天')
                        : days == 1
                        ? tr('提前 1 天')
                        : tr('提前 {} 天', days),
                  ),
                  showCheckmark: true,
                  checkmarkColor: monochrome
                      ? Theme.of(context).colorScheme.onSecondaryContainer
                      : null,
                  selected: selected.contains(days),
                  onSelected: (checked) => changeDay(start, days, checked),
                  deleteButtonTooltipMessage: custom.contains(days)
                      ? tr('删除')
                      : null,
                  onDeleted: custom.contains(days)
                      ? () => changeDay(start, days, false, remove: true)
                      : null,
                ),
              if (!editing)
                ActionChip(
                  key: ValueKey('${prefix}add-lead'),
                  avatar: const Icon(Icons.add, size: 18),
                  label: Text(tr('自定义提醒')),
                  onPressed: () {
                    closeInput();
                    setState(() {
                      adding = true;
                      forStart = start;
                    });
                  },
                ),
            ],
          ),
        ),
        if (editing)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: ValueKey('${prefix}lead-input'),
                  controller: input,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    labelText: tr('提前天数'),
                    hintText: '1–3650',
                    errorText: error,
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (_) {
                    if (error != null) {
                      setState(() => error = null);
                    }
                  },
                  onSubmitted: (_) => addDay(),
                ),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  children: [
                    TextButton(onPressed: closeInput, child: Text(tr('取消'))),
                    FilledButton(
                      key: ValueKey('${prefix}save-lead'),
                      onPressed: addDay,
                      child: Text(tr('添加')),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = config;
    final enabled = data?['enabled'] == true;
    final minutes = data?['minutes'] as int? ?? 540;
    final time = TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60);
    return Scaffold(
      appBar: AppBar(title: Text(tr('约稿提醒'))),
      body: data == null
          ? Center(
              child: busy
                  ? const CircularProgressIndicator()
                  : TextButton(
                      onPressed: () => update(),
                      child: Text(tr('重试')),
                    ),
            )
          : AbsorbPointer(
              absorbing: busy,
              child: ListView(
                children: [
                  SwitchListTile(
                    title: Text(tr('开启提醒')),
                    value: enabled,
                    onChanged: (v) => update({'enabled': v}),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Text(
                      _windows
                          ? const [
                              '请允许 Windows 通知。最小化窗口后仍会提醒，退出应用后停止提醒。',
                              '請允許 Windows 通知。最小化視窗後仍會提醒，結束應用程式後停止提醒。',
                              'Allow Windows notifications. Reminders work while minimized and stop when you exit.',
                              'Windows の通知を許可してください。最小化中も通知されますが、終了すると停止します。',
                            ][language]
                          : tr(
                              '为减少提醒延迟，建议在系统设置中允许 Hoshie 后台运行和自启动。不同手机的设置名称可能有所不同。',
                            ),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  if (enabled && data['allowed'] != true)
                    ListTile(
                      title: Text(tr('请在系统设置中允许通知')),
                      trailing: const Icon(Icons.open_in_new),
                      onTap: () => update({'settings': true}),
                    ),
                  if (enabled) ...[
                    ListTile(
                      title: Text(tr('提醒时间')),
                      trailing: Text(time.format(context)),
                      onTap: () async {
                        final chosen = await showTimePicker(
                          context: context,
                          initialTime: time,
                        );
                        if (chosen != null && mounted) {
                          await update({
                            'minutes': chosen.hour * 60 + chosen.minute,
                          });
                        }
                      },
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final start in [true, false]) ...[
                          SwitchListTile(
                            title: Text(tr(start ? '排单提醒' : '交稿提醒')),
                            value: data[start ? 'start' : 'due'] == true,
                            onChanged: (v) {
                              if (adding && forStart == start) {
                                closeInput();
                              }
                              update({(start ? 'start' : 'due'): v});
                            },
                          ),
                          if (data[start ? 'start' : 'due'] == true)
                            optionsFor(start),
                        ],
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        tr('约稿仅提醒进行中的稿件，画师事件按指定日期提醒。省电模式可能延迟通知。'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    if (data['allowed'] == true)
                      ListTile(
                        leading: const Icon(
                          Icons.notifications_active_outlined,
                        ),
                        title: Text(tr('发送测试通知')),
                        onTap: testNotice,
                      ),
                  ],
                ],
              ),
            ),
    );
  }
}
