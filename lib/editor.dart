part of 'main.dart';

void dismissEditorKeyboard() {
  FocusManager.instance.primaryFocus?.unfocus();
}

class Editor extends StatefulWidget {
  final Database db;
  final Directory folder;
  final List<RowData> people;
  final RowData? item;
  final int? section;
  const Editor(
    this.db,
    this.folder,
    this.people,
    this.item, {
    this.section,
    super.key,
  });
  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  // A picker or dialog may cover an editor opened from Home or Details.
  static final _open = <_EditorState>{};
  static bool isEditing(Database db, int? orderId) => _open.any(
    (state) =>
        identical(state.widget.db, db) &&
        (orderId == null || state.widget.item?['id'] == orderId),
  );

  static bool hasPendingChanges(Database db) => _open.any((state) {
    if (!state.mounted || !identical(state.widget.db, db)) return false;
    final route = ModalRoute.of(state.context);
    return route != null &&
        route.isActive &&
        route.popDisposition == RoutePopDisposition.doNotPop;
  });

  late final RowData data =
      Map<String, Object?>.from(
          widget.item ??
              {
                'title': '',
                'artist': '',
                'stage': options('stage').firstWhere(
                  (o) => o['kind'] == '进行中',
                  orElse: () => options('stage').first,
                )['name'],
                'currency': unit,
                'base': unit,
                'actual': 0,
                'platform': '',
                'license': '未设置',
                'terms': '',
                'note': '',
                'orderedOn': dateKey(DateTime.now()),
                'scheduled': '',
                'due': '',
                'photo': '',
                'price': 0,
                'paid': 0,
              },
        )
        ..remove('oc')
        ..remove('characterIds')
        ..remove('tagIds')
        ..remove('payments')
        ..remove('refunds')
        ..remove('milestones')
        ..remove('resources');
  late final refunds = recordsOf(
    widget.item ?? <String, Object?>{},
    'refunds',
  ).map((r) => PaymentDraft(r)).toList();
  late final links = recordsOf(
    widget.item ?? <String, Object?>{},
    'resources',
  ).map<RowData>((r) => {'name': r['name'], 'url': r['url']}).toList();
  final sections = List.generate(4, (_) => GlobalKey());
  final closed = <int>{};
  void warn(int index, String text) {
    setState(() => closed.remove(index));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final target = sections[index].currentContext;
      if (target != null) {
        Scrollable.ensureVisible(
          target,
          duration: const Duration(milliseconds: 240),
        );
      }
    });
    message(context, tr(text));
  }

  Widget section(int index, String title, List<Widget> children) {
    if (widget.section != null && widget.section != index) {
      return const SizedBox.shrink();
    }
    if (widget.section == index) {
      return Column(
        key: sections[index],
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      );
    }
    final hidden = closed.contains(index);
    final theme = Theme.of(context);
    return Column(
      key: sections[index],
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (index != 0 && widget.section == null) const Divider(height: 24),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            tr(title),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.primary,
            ),
          ),
          trailing: Icon(hidden ? Icons.expand_more : Icons.expand_less),
          onTap: () {
            dismissEditorKeyboard();
            setState(() {
              if (!closed.add(index)) {
                closed.remove(index);
              }
            });
          },
        ),
        Offstage(
          offstage: hidden,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: children,
          ),
        ),
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    data.putIfAbsent('scheduledAlert', () => '');
    data.putIfAbsent('dueAlert', () => '');
    data.putIfAbsent(
      'completedOn',
      () => widget.item == null && kind(data) == '已完成'
          ? dateKey(DateTime.now())
          : '',
    );
    _open.add(this);
  }

  RowData? get latestStage {
    final rows = recordsOf(widget.item ?? <String, Object?>{}, 'milestones');
    for (final r in rows.reversed) {
      if (r['stage'] == widget.item?['stage']) {
        return r;
      }
    }
    return null;
  }

  late final originalDay = latestStage?['day'] as String? ?? '';
  late String stageDay = widget.item == null
      ? dateKey(DateTime.now())
      : originalDay;
  Widget stageDate() => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: const Icon(Icons.event_outlined),
    title: Text(tr('进度日期')),
    subtitle: Text(stageDay.isEmpty ? tr('未设置') : stageDay),
    onTap: () async {
      dismissEditorKeyboard();
      final day = await showDatePicker(
        context: context,
        initialDate: DateTime.tryParse(stageDay) ?? DateTime.now(),
        firstDate: DateTime(1900),
        lastDate: DateTime(2200, 12, 31),
      );
      if (mounted && day != null) {
        setState(() => stageDay = dateKey(day));
      }
    },
  );
  void selectStage(String stage) {
    if (stage == data['stage']) {
      return;
    }
    setState(() {
      data['stage'] = stage;
      stageDay = stage == (widget.item?['stage'])
          ? originalDay
          : dateKey(DateTime.now());
      if (kind(data) == '已完成' && data['completedOn'] == '') {
        data['completedOn'] = dateKey(DateTime.now());
      }
    });
  }

  late List<RowData> people = widget.people;
  Future<void> newCharacter() async {
    dismissEditorKeyboard();
    final added = await Navigator.push<RowData>(
      context,
      MaterialPageRoute<RowData>(
        builder: (_) => CharacterPage(
          widget.db,
          widget.folder,
          null,
          paletteIndex: people.length,
        ),
      ),
    );
    if (!mounted || added == null) {
      return;
    }
    final sorted = await alphabetical([...people, added]);
    if (mounted) {
      setState(() {
        people = sorted;
        tags.add(added['id'] as int);
      });
    }
  }

  late final Set<int> tags = {
    ...characterIds(widget.item ?? <String, Object?>{}),
  };
  late final selectedLabels = {
    ...orderTagIds(widget.item ?? <String, Object?>{}),
  };
  Future<void> newTag() async {
    dismissEditorKeyboard();
    final id = await Navigator.push<int>(
      context,
      MaterialPageRoute<int>(
        builder: (_) => OptionEditor(widget.db, 'tag', null),
      ),
    );
    if (id == null || !mounted) {
      return;
    }
    try {
      final rows = await widget.db.query('options', orderBy: 'rank,id');
      if (mounted) {
        setState(() {
          choices = rows;
          selectedLabels.add(id);
        });
      }
    } catch (_) {
      if (mounted) {
        message(context, tr('读取失败'));
      }
    }
  }

  late final artistText = TextEditingController(
    text: data['artist'] as String? ?? '',
  );
  late final artistRows = widget.db.query('artists').then(alphabetical);
  @override
  void dispose() {
    _open.remove(this);
    artistText.dispose();
    super.dispose();
  }

  late final List<PaymentDraft> entries =
      widget.item == null || installments(widget.item!).isEmpty
      ? [PaymentDraft()]
      : installments(widget.item!).map((v) => PaymentDraft(v)).toList();
  bool get oneComplete =>
      entries.length == 1 &&
      (entries.first.paid ?? 0) > 0 &&
      entries.first.paid == data['price'];
  late bool single = oneComplete;
  late bool full = widget.item == null || single;
  final remainder = PaymentDraft();
  PaymentDraft get finalPayment => single ? entries.first : remainder;
  List<PaymentDraft> get history => single ? const <PaymentDraft>[] : entries;
  int get outstanding => paymentRemainder(data['price'] as int?, history);
  void paymentMode(bool value) {
    if (value == full) {
      return;
    }
    setState(() {
      if (value) {
        single = oneComplete;
      }
      full = value;
      if (full) {
        finalPayment.sourceChanged(outstanding);
      }
    });
  }

  bool get foreign => data['currency'] != data['base'];
  Future<void> changeCurrency(String value) async {
    if (value == '+') {
      final added = await Navigator.push<String>(
        context,
        MaterialPageRoute<String>(builder: (_) => CustomUnitPage(widget.db)),
      );
      if (added == null || added.isEmpty || !mounted) {
        return;
      }
      value = added;
    }
    if (value == data['currency']) {
      return;
    }
    if (foreign &&
        [...entries, ...refunds, remainder].any((p) => (p.actual ?? 0) > 0)) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(tr('约稿币种')),
          content: Text(tr('切换币种会清空原折合金额，继续吗？')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(tr('取消')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(tr('确认切换')),
            ),
          ],
        ),
      );
      if (!mounted || ok != true) {
        return;
      }
    }
    setState(() {
      data['currency'] = value;
      for (final p in [...entries, ...refunds, remainder]) {
        p.resetFx();
      }
      if (full && !single && history.any((p) => (p.paid ?? 0) > 0)) {
        full = false;
      }
    });
  }

  bool busy = false;
  Future<void> recordStage(Transaction t, int orderId) async {
    final complete = kind(data) == '已完成';
    final day = complete ? data['completedOn'] as String : stageDay;
    if (widget.item != null && widget.item!['stage'] == data['stage']) {
      if (day == (complete ? widget.item!['completedOn'] : originalDay) ||
          day.isEmpty) {
        return;
      }
      if (latestStage != null) {
        await t.update(
          'milestones',
          {'day': day},
          where: 'id=?',
          whereArgs: [latestStage!['id']],
        );
        return;
      }
    }
    await t.insert('milestones', {
      'orderId': orderId,
      'stage': data['stage'],
      'note': '',
      'day': validDay(day) ? day : dateKey(DateTime.now()),
    });
  }

  void addRefund() {
    final drafts = full ? history : entries;
    final paid = full
        ? (data['price'] as int? ?? 0)
        : drafts.fold<int>(0, (v, p) => v + (p.paid ?? 0));
    final base = foreign
        ? drafts.fold<int>(0, (v, p) => v + (p.actual ?? 0)) +
              (full && outstanding > 0 ? (finalPayment.actual ?? 0) : 0)
        : paid;
    final left = paid - refunds.fold<int>(0, (v, p) => v + (p.paid ?? 0));
    final actual = base - refunds.fold<int>(0, (v, p) => v + (p.actual ?? 0));
    if (left <= 0 || actual <= 0) {
      message(context, tr('暂无可退款金额'));
      return;
    }
    setState(() => refunds.add(PaymentDraft.refund(left, actual)));
  }

  Future<void> save() async {
    if (busy) {
      return;
    }
    if (widget.section == 1) {
      setState(() => busy = true);
      try {
        final id = data['id'] as int;
        await widget.db.transaction((t) async {
          await t.update(
            'orders',
            {
              for (final k in [
                'stage',
                'scheduled',
                'due',
                'orderedOn',
                'scheduledAlert',
                'dueAlert',
              ])
                k: data[k],
              'completedOn': kind(data) == '已完成' ? data['completedOn'] : '',
            },
            where: 'id=?',
            whereArgs: [id],
          );
          await recordStage(t, id);
        });
        if (mounted) {
          Navigator.pop(context, true);
        }
      } catch (_) {
        if (mounted) {
          setState(() => busy = false);
          message(context, tr('保存失败'));
        }
      }
      return;
    }
    if ([
      'title',
      'artist',
    ].any((k) => (data[k] ?? '').toString().trim().isEmpty)) {
      warn(0, '请填写稿件名称和画师');
      return;
    }
    final total = data['price'] as int?;
    int paid = 0, actual = 0;
    final payments = <RowData>[];
    if (full && (total == null || total < 0)) {
      warn(2, '请填写总金额');
      return;
    }
    final drafts = full
        ? <PaymentDraft>[...history, if (outstanding > 0) finalPayment]
        : entries;
    for (final p in drafts) {
      final part = full && identical(p, finalPayment) ? outstanding : p.paid;
      final cost = foreign ? p.actual : part;
      if (part == 0 && cost == 0) {
        continue;
      }
      if (part == null || part <= 0 || cost == null || cost <= 0) {
        warn(2, '请检查每笔付款及折合金额');
        return;
      }
      paid += part;
      actual += cost;
      payments.add({
        'paid': part,
        'actual': cost,
        'paidOn': p.day,
        ...(foreign ? p.snapshot : exchangeDefaults),
      });
    }
    if (total == null || paid > total) {
      warn(2, '金额最多两位小数，已付不能超过总金额');
      return;
    }
    if (widget.section == null &&
        data['license'] == '自定义备注' &&
        data['terms'].toString().trim().isEmpty) {
      warn(3, '请填写授权备注');
      return;
    }
    final returned = <RowData>[];
    for (final p in refunds) {
      final value = p.paid, converted = foreign ? p.actual : value;
      if (value == null ||
          converted == null ||
          value <= 0 ||
          converted <= 0 ||
          !validDay(p.day)) {
        warn(2, '请检查退款金额和日期');
        return;
      }
      returned.add({
        'paid': value,
        'actual': converted,
        'paidOn': p.day,
        ...(foreign ? p.snapshot : exchangeDefaults),
      });
    }
    if (!validRefunds(paid, actual, returned) ||
        !validSequence(payments, returned)) {
      warn(2, '退款不能超过已付金额，请核对日期');
      return;
    }
    if (widget.section == null &&
        links.any((r) => homepage(r['url'] as String) == null)) {
      warn(3, '请填写有效的主页链接');
      return;
    }
    data['paid'] = paid;
    data['actual'] = actual - sumField(returned, 'actual');
    if (data['license'] != '自定义备注') {
      data['terms'] = '';
    }
    setState(() => busy = true);
    try {
      await widget.db.transaction((t) async {
        if (widget.section == 2) {
          final id = data['id'] as int;
          await t.update(
            'orders',
            {
              for (final k in ['price', 'currency', 'actual', 'paid'])
                k: data[k],
            },
            where: 'id=?',
            whereArgs: [id],
          );
          for (final entry in {
            'refunds': returned,
            'payments': payments,
          }.entries) {
            await t.delete(entry.key, where: 'orderId=?', whereArgs: [id]);
            for (final row in entry.value) {
              await t.insert(entry.key, {...row, 'orderId': id});
            }
          }
          return;
        }
        if (widget.item == null || widget.item!['artist'] != data['artist']) {
          await t.insert('artists', {
            'name': data['artist'],
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
        }
        final int orderId;
        data['characterId'] = null;
        if (kind(data) != '已完成') {
          data['completedOn'] = '';
        }
        if (widget.item == null) {
          orderId = await t.insert('orders', data);
        } else {
          orderId = data['id'] as int;
          await t.update('orders', data, where: 'id=?', whereArgs: [orderId]);
          await t.delete(
            'order_characters',
            where: 'orderId=?',
            whereArgs: [orderId],
          );
        }
        await recordStage(t, orderId);
        for (final entry in {'refunds': returned, 'resources': links}.entries) {
          await t.delete(entry.key, where: 'orderId=?', whereArgs: [orderId]);
          for (final row in entry.value) {
            await t.insert(entry.key, {...row, 'orderId': orderId});
          }
        }
        await t.delete('order_tags', where: 'orderId=?', whereArgs: [orderId]);
        for (final tagId in selectedLabels) {
          await t.insert('order_tags', {'orderId': orderId, 'tagId': tagId});
        }
        await t.delete('payments', where: 'orderId=?', whereArgs: [orderId]);
        for (final payment in payments) {
          await t.insert('payments', {...payment, 'orderId': orderId});
        }
        for (final id in tags) {
          await t.insert('order_characters', {
            'orderId': orderId,
            'characterId': id,
          });
        }
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => busy = false);
        message(context, '${tr('保存失败')} $e');
      }
    }
  }

  Widget field(String key, String label, {bool amount = false}) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: TextFormField(
      key: ValueKey(key),
      onTapOutside: (_) => dismissEditorKeyboard(),
      initialValue: amount
          ? (widget.item == null ? '' : decimal(data[key] as int? ?? 0))
          : '${data[key] ?? ''}',
      keyboardType: amount
          ? const TextInputType.numberWithOptions(decimal: true)
          : null,
      maxLines: key == 'note' || key == 'terms' ? 3 : 1,
      decoration: InputDecoration(
        labelText: key == 'title' ? '$label *' : label,
        border: const OutlineInputBorder(),
      ),
      onChanged: (v) => setState(() {
        data[key] = amount ? cents(v) : v.trim();
        if (amount && full && single && !oneComplete) {
          full = false;
          single = false;
        }
        if (amount && full) {
          finalPayment.sourceChanged(outstanding);
        }
      }),
    ),
  );
  Widget alertField(String key) {
    final field = key + 'Alert';
    return OrderAlarmField(
      key: ValueKey(field),
      day: data[key] as String,
      value: data[field] as String,
      change: (v) => setState(() => data[field] = v),
      title: tr(key == 'scheduled' ? '排单提醒' : '交稿提醒'),
    );
  }

  void setDate(String key, String value) {
    data[key] = value;
    if (key == 'due' || key == 'scheduled') {
      final k = key + 'Alert';
      data[k] = adjustOrderAlarm(data[k] as String? ?? '', value);
    }
  }

  Widget dateField(String key, String label) {
    final value = data[key] as String;
    return ListTile(
      key: ValueKey(key),
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        key == 'orderedOn'
            ? Icons.receipt_long_outlined
            : key == 'scheduled'
            ? Icons.date_range_outlined
            : Icons.event_outlined,
      ),
      title: Text(label),
      subtitle: Text(
        value.isNotEmpty
            ? value
            : key == 'scheduled'
            ? tr('选择预计开工日期')
            : tr('未设置'),
      ),
      trailing: value.isEmpty
          ? const Icon(Icons.chevron_right)
          : IconButton(
              tooltip: '${tr('清除')} · $label',
              icon: const Icon(Icons.clear),
              onPressed: () => setState(() => setDate(key, '')),
            ),
      onTap: () async {
        dismissEditorKeyboard();
        final day = await showDatePicker(
          context: context,
          helpText: label,
          initialDate: DateTime.tryParse(value) ?? DateTime.now(),
          firstDate: DateTime(1900),
          lastDate: DateTime(2200),
        );
        if (mounted && day != null) {
          setState(() => setDate(key, dateKey(day)));
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) => _DraftGuard(
    values: [
      {...data, if (kind(data) != '已完成') 'completedOn': ''},
      if (kind(data) != '已完成') stageDay,
      tags.toList()..sort(),
      selectedLabels.toList()..sort(),
      full,
      links,
      [
        for (final p in refunds) [p.paid, p.actual, p.day, p.snapshot],
      ],
      for (final p in [...entries, remainder])
        [p.paid, p.actual, p.day, p.snapshot],
    ],
    busy: busy,
    child: Scaffold(
      appBar: AppBar(
        title: Text(
          tr(
            widget.section == 1
                ? '更新进度'
                : widget.section == 2
                ? '付款与退款'
                : widget.item == null
                ? '添加约稿'
                : '编辑约稿',
          ),
        ),
        actions: [
          TextButton(onPressed: busy ? null : save, child: Text(tr('保存'))),
        ],
      ),
      body: AbsorbPointer(
        absorbing: busy,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              section(0, '基本信息', [
                field('title', tr('稿件名称')),
                Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: TextField(
                    controller: artistText,
                    onTapOutside: (_) => dismissEditorKeyboard(),
                    onChanged: (v) => setState(() => data['artist'] = v.trim()),
                    decoration: InputDecoration(
                      labelText: tr('画师') + ' *',
                      border: const OutlineInputBorder(),
                      suffixIcon: FutureBuilder<List<RowData>>(
                        future: artistRows,
                        builder: (_, snap) {
                          final list = snap.data;
                          if (list == null || list.isEmpty) {
                            return const SizedBox.shrink();
                          }
                          if (list.length > 10) {
                            return IconButton(
                              tooltip: tr('选择画师'),
                              icon: const Icon(Icons.search),
                              onPressed: () async {
                                dismissEditorKeyboard();
                                final v = await Navigator.push<String>(
                                  context,
                                  MaterialPageRoute<String>(
                                    builder: (_) => ArtistPicker(list),
                                  ),
                                );
                                if (mounted && v != null) {
                                  artistText.text = v;
                                  setState(() => data['artist'] = v);
                                }
                              },
                            );
                          }
                          return PopupMenuButton<String>(
                            onOpened: dismissEditorKeyboard,
                            requestFocus: false,
                            tooltip: tr('选择画师'),
                            icon: const Icon(Icons.arrow_drop_down),
                            constraints: const BoxConstraints(
                              maxWidth: 232,
                              maxHeight: 320,
                            ),
                            onSelected: (v) {
                              artistText.text = v;
                              setState(() => data['artist'] = v);
                            },
                            itemBuilder: (_) => [
                              for (final o in list)
                                PopupMenuItem<String>(
                                  value: o['name'] as String,
                                  child: Text(o['name'] as String),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
                menu<String>(
                  tr('约稿平台'),
                  data['platform'] as String,
                  {
                    '': tr('未指定'),
                    for (final s in options('platform'))
                      s['name'] as String: choiceName(s),
                  },
                  (v) => setState(() => data['platform'] = v),
                  colors: {
                    for (final s in options('platform'))
                      s['name'] as String: s['tint'] as int,
                  },
                ),
                TagSelector(
                  people: people,
                  onCreate: newCharacter,
                  selected: tags,
                  onToggle: (id) {
                    setState(() {
                      if (!tags.add(id)) {
                        tags.remove(id);
                      }
                    });
                  },
                ),
                OrderTagPicker(
                  selectedLabels,
                  newTag,
                  (id) => setState(() {
                    if (!selectedLabels.add(id)) {
                      selectedLabels.remove(id);
                    }
                  }),
                ),
              ]),
              section(1, '进度与日期', [
                menu<String>(tr('绘制进度'), data['stage'] as String, {
                  for (final s in options('stage'))
                    s['name'] as String: choiceName(s),
                }, selectStage),
                if (kind(data) == '已完成')
                  dateField('completedOn', tr('完成日期'))
                else
                  stageDate(),
                dateField('orderedOn', tr('下单日期')),
                if (isBooked(data) || data['scheduled'] != '')
                  dateField('scheduled', tr('排单日期')),
                if (isBooked(data) && validDay(data['scheduled']))
                  alertField('scheduled'),
                dateField('due', tr('交稿期限')),
                if (validDay(data['due'])) alertField('due'),
              ]),
              section(2, '付款信息', [
                menu<String>(tr('约稿币种'), data['currency'] as String, {
                  ...unitNames,
                  '+': tr('自定义币种'),
                }, changeCurrency),
                const SizedBox(height: 8),
                field(
                  'price',
                  '${tr('总金额')} (${data['currency']})',
                  amount: true,
                ),
                Semantics(
                  label: tr('付款方式'),
                  child: Wrap(
                    spacing: 8,
                    children: [
                      for (final mode in [true, false])
                        ChoiceChip(
                          label: Text(tr(mode ? '全额付款' : '分次付款')),
                          selected: full == mode,
                          onSelected: (_) => paymentMode(mode),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                if (full) ...[
                  if (history.any((p) => (p.paid ?? 0) > 0))
                    Text(
                      tr('保留已有付款记录'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  if (outstanding > 0) ...[
                    Text(
                      "${tr(history.any((p) => (p.paid ?? 0) > 0) ? '本次补齐余款' : '本次已付')}  ${amount(data['currency'], outstanding)}",
                    ),
                    PaymentFields(
                      finalPayment,
                      data['currency'] as String,
                      data['base'] as String,
                      () {},
                      () => setState(() {}),
                      automatic: true,
                      automaticAmount: outstanding,
                      key: ValueKey(('full', finalPayment, data['currency'])),
                    ),
                  ] else if (data['price'] == null)
                    Text(tr('请填写总金额'))
                  else if (outstanding < 0)
                    Text(tr('金额最多两位小数，已付不能超过总金额'))
                  else
                    Text(
                      "${tr('已支付')}  ${amount(data['currency'], data['price'] as int)}",
                    ),
                ] else ...[
                  for (final p in entries)
                    PaymentFields(
                      p,
                      data['currency'] as String,
                      data['base'] as String,
                      () => setState(() => entries.remove(p)),
                      () => setState(() {}),
                      key: ValueKey((p, data['currency'])),
                    ),
                  TextButton.icon(
                    onPressed: () =>
                        setState(() => entries.add(PaymentDraft())),
                    icon: const Icon(Icons.add),
                    label: Text(tr('添加付款')),
                  ),
                ],
                for (final r in refunds)
                  PaymentFields(
                    r,
                    data['currency'] as String,
                    data['base'] as String,
                    () => setState(() => refunds.remove(r)),
                    () => setState(() {}),
                    refund: true,
                    key: ValueKey((r, data['currency'])),
                  ),
                TextButton.icon(
                  onPressed: addRefund,
                  icon: const Icon(Icons.undo),
                  label: Text(tr('添加退款')),
                ),
              ]),
              section(3, '授权与备注', [
                menu<String>(tr('授权'), data['license'] as String, {
                  for (final s in rights) s: tr(s),
                }, (v) => setState(() => data['license'] = v)),
                if (data['license'] == '自定义备注') field('terms', tr('授权备注')),
                const SizedBox(height: 12),
                field('note', tr('备注')),
                for (final link in links)
                  Column(
                    key: ObjectKey(link),
                    children: [
                      TextFormField(
                        initialValue: link['name'] as String,
                        decoration: InputDecoration(labelText: tr('链接名称')),
                        onChanged: (v) =>
                            setState(() => link['name'] = v.trim()),
                      ),
                      TextFormField(
                        initialValue: link['url'] as String,
                        keyboardType: TextInputType.url,
                        decoration: InputDecoration(
                          labelText: 'URL',
                          suffixIcon: IconButton(
                            icon: const Icon(Icons.remove_circle_outline),
                            tooltip: tr('删除'),
                            onPressed: () => setState(() => links.remove(link)),
                          ),
                        ),
                        onChanged: (v) =>
                            setState(() => link['url'] = v.trim()),
                      ),
                    ],
                  ),
                TextButton.icon(
                  onPressed: () =>
                      setState(() => links.add({'name': '', 'url': ''})),
                  icon: const Icon(Icons.link),
                  label: Text(tr('添加链接')),
                ),
              ]),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<void> discard(Directory folder, Object file) async {
  try {
    await File('${folder.path}/$file').delete();
  } on FileSystemException catch (_) {}
}

class Details extends StatefulWidget {
  final Database db;
  final Directory folder;
  final List<RowData> people;
  final RowData item;
  const Details(this.db, this.folder, this.people, this.item, {super.key});
  @override
  State<Details> createState() => _DetailsState();
}

class _DetailsState extends State<Details> with CloudSyncSurface<Details> {
  @override
  bool get allowsCloudPull => false;
  @override
  bool get allowsCloudUpload => true;

  late RowData item = widget.item;
  late List<RowData> people = widget.people;
  Database get db => widget.db;
  Directory get folder => widget.folder;
  bool busy = false;
  Future<void> refresh() async {
    final all = await readOrders(db);
    final rows = all.where((r) => r['id'] == item['id']);
    if (!mounted) {
      return;
    }
    if (rows.isEmpty) {
      if (ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context);
      return;
    }
    final current = await alphabetical(await db.query('characters'));
    if (!mounted) {
      return;
    }
    setState(() {
      item = rows.first;
      people = current;
    });
    try {
      await syncEvents(await fullCalendar(db, all), all);
    } catch (_) {
      if (mounted) {
        message(context, tr('提醒设置失败'));
      }
    }
  }

  Future<void> visit(Widget page) async {
    if (busy) {
      return;
    }
    busy = true;
    try {
      final saved = await Navigator.push<Object?>(
        context,
        MaterialPageRoute<Object?>(builder: (_) => page),
      );
      if (mounted) {
        if (saved == true) cloudRunner.requestUpload();
        await refresh();
      }
    } catch (_) {
      if (mounted) {
        message(context, tr('读取失败'));
      }
    } finally {
      busy = false;
    }
  }

  Future<void> edit([int? section]) async {
    if (busy) {
      return;
    }
    try {
      final current = await alphabetical(await db.query('characters'));
      if (mounted) {
        await visit(Editor(db, folder, current, item, section: section));
      }
    } catch (_) {
      if (mounted) {
        message(context, tr('读取失败'));
      }
    }
  }

  Future<void> artist() async {
    try {
      final found = await db.query(
        'artists',
        where: 'name=?',
        whereArgs: [item['artist']],
      );
      if (!mounted) {
        return;
      }
      if (found.isEmpty) {
        message(context, tr('暂无画师'));
        return;
      }
      await visit(ArtistOverview(db, folder, found.first));
    } catch (_) {
      if (mounted) {
        message(context, tr('读取失败'));
      }
    }
  }

  Future<void> remove() async {
    if (!await _confirmRemoval(context, _ItemKind.order, item) || !mounted) {
      return;
    }
    try {
      await _deleteOrder(db, folder, item);
      if (mounted) {
        Navigator.pop(context);
      }
    } catch (_) {
      if (mounted) {
        message(context, tr('保存失败'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme;
    final linked = people.where((p) => characterIds(item).contains(p['id']));
    Widget heading(String title) => Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 8),
      child: Text(
        tr(title),
        style: theme.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w600,
          color: color.primary,
        ),
      ),
    );
    Widget line(
      String title,
      String value, {
      VoidCallback? tap,
      String? suffix,
    }) => ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text([tr(title), ?suffix].join(' · ')),
      subtitle: Text(value.isEmpty ? tr('未定') : value),
      trailing: tap == null ? null : const Icon(Icons.chevron_right),
      onTap: tap,
    );
    final refunds = recordsOf(item, 'refunds');
    final delay = completionDelay(item);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('约稿详情')),
        actions: [TextButton(onPressed: () => edit(), child: Text(tr('编辑')))],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 6, 20, 40),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  item['title'] as String,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * .45,
                ),
                child: Text(
                  amount(item['currency'], item['price'] as int),
                  textAlign: TextAlign.end,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: color.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${displayOption('stage', item['stage'])}   ·   ${tr(payState(item))}',
            style: theme.textTheme.titleSmall,
          ),
          Wrap(
            spacing: 6,
            children: [
              for (final tag in orderTags(item))
                InkWell(
                  borderRadius: _windows ? BorderRadius.circular(12) : null,
                  onTap: () => visit(_LinkedOrders(db, folder, tag)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: OrderTagChip(tag),
                  ),
                ),
            ],
          ),
          LayoutBuilder(
            builder: (_, box) {
              final vertical =
                  box.maxWidth < 320 ||
                  MediaQuery.textScalerOf(context).scale(14) > 17;
              final width = vertical ? box.maxWidth : (box.maxWidth - 10) / 2;
              return Wrap(
                spacing: 10,
                runSpacing: 6,
                children: [
                  for (final i in [1, 2])
                    SizedBox(
                      width: width,
                      child: FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: const Size(0, 46),
                        ),
                        onPressed: () => edit(i),
                        icon: Icon(
                          i == 1 ? Icons.timeline : Icons.payments_outlined,
                          size: 18,
                        ),
                        label: Text(
                          tr(i == 1 ? '更新进度' : '付款与退款'),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          line('画师', item['artist'] as String, tap: artist),
          if (linked.isEmpty)
            line('角色', item['oc'] as String? ?? tr('未关联角色'))
          else ...[
            Text(tr('角色'), style: theme.textTheme.bodyMedium),
            Wrap(
              spacing: 8,
              runSpacing: 2,
              children: [
                for (final c in linked)
                  LinkedCharacter(
                    folder,
                    c,
                    () => visit(CharacterPage.overview(db, folder, c)),
                  ),
              ],
            ),
          ],
          if (item['platform'] != '')
            line('约稿平台', displayOption('platform', item['platform'])),
          const Divider(),
          heading('进度与日期'),
          line('下单日期', item['orderedOn'] as String),
          if (isBooked(item) || item['scheduled'] != '')
            line('排单日期', item['scheduled'] as String),
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(tr('交稿期限')),
            subtitle: DeadlineText(item),
          ),
          if (kind(item) == '已完成' && validDay(item['completedOn']))
            line(
              '完成日期',
              item['completedOn'] as String,
              suffix: delay > 0 ? tr('逾期 {} 天', delay) : null,
            ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(tr('进度历史')),
            children: [
              Journal(item, (entry) => visit(MilestoneEditor(db, item, entry))),
            ],
          ),
          heading('付款信息'),
          line('总金额', amount(item['currency'], item['price'] as int)),
          line('已支付', pairedAmount(item, item['paid'] as int, grossBase(item))),
          if (refunds.isNotEmpty)
            line(
              '退款金额',
              pairedAmount(
                item,
                sumField(refunds, 'paid'),
                sumField(refunds, 'actual'),
              ),
            ),
          if (unpaidAmount(item) > 0)
            line('待付', amount(item['currency'], unpaidAmount(item))),
          if (payState(item) == '部分退款')
            line(
              '净实付',
              pairedAmount(
                item,
                (item['paid'] as int) - sumField(refunds, 'paid'),
                item['actual'] as int,
              ),
            ),
          for (final key in ['payments', 'refunds'])
            for (final p in recordsOf(item, key))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                visualDensity: VisualDensity.compact,
                title: Text(
                  '${tr(key == 'payments' ? '付款' : '退款')} · ${p['paidOn'] == '' ? tr('未填写付款日期') : p['paidOn']}',
                  style: theme.textTheme.bodySmall,
                ),
                subtitle: Text(
                  pairedAmount(item, p['paid'] as int, p['actual'] as int),
                ),
              ),
          const Divider(),
          heading('授权与备注'),
          line(
            '授权',
            item['license'] == '自定义备注'
                ? item['terms'] as String
                : tr(item['license'] as String),
          ),
          if (item['note'] != '') line('备注', item['note'] as String),
          for (final link in recordsOf(item, 'resources'))
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                link['name'] == ''
                    ? link['url'] as String
                    : link['name'] as String,
              ),
              subtitle: link['name'] == ''
                  ? null
                  : Text(
                      link['url'] as String,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
              onTap: () => openLink(context, link['url'] as String),
              trailing: IconButton(
                icon: const Icon(Icons.copy),
                tooltip: tr('复制链接'),
                onPressed: () => Clipboard.setData(
                  ClipboardData(text: link['url'] as String),
                ),
              ),
            ),
          TextButton(
            onPressed: remove,
            child: Text(tr('删除约稿'), style: TextStyle(color: color.error)),
          ),
        ],
      ),
    );
  }
}
