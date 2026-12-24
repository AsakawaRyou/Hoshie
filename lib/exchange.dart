part of 'main.dart';

// Rates are stored in the direction the editor displays: order -> main.
final _scale = BigInt.from(10).pow(18);
BigInt _roundRatio(BigInt n, BigInt d) => (n + d ~/ BigInt.from(2)) ~/ d;
bool validRate(String s) =>
    RegExp(r'^[0-9]{1,18}(\.[0-9]{1,18})?$').hasMatch(s) &&
    BigInt.parse(s.replaceAll('.', '')) > BigInt.zero;
({BigInt n, BigInt d})? _reciprocal(num raw) {
  if (!raw.isFinite || raw <= 0) {
    return null;
  }
  final parts = raw.toString().toLowerCase().split('e');
  final decimal = parts.first.split('.');
  final power =
      (decimal.length == 2 ? decimal.last.length : 0) -
      (parts.length == 2 ? int.parse(parts.last) : 0);
  if (power.abs() > 45) {
    return null;
  }
  final digits = BigInt.parse(decimal.join());
  final factor = BigInt.from(10).pow(power.abs());
  return power >= 0
      ? (n: factor, d: digits)
      : (n: BigInt.one, d: digits * factor);
}

String? invertRate(num raw) {
  final ratio = _reciprocal(raw);
  if (ratio == null) {
    return null;
  }
  final value = _roundRatio(_scale * ratio.n, ratio.d);
  if (value == BigInt.zero) {
    return null;
  }
  final fraction = (value % _scale)
      .toString()
      .padLeft(18, '0')
      .replaceFirst(RegExp(r'0+$'), '');
  final result =
      (value ~/ _scale).toString() + (fraction.isEmpty ? '' : '.$fraction');
  return validRate(result) ? result : null;
}

int? exchangeCents(int paid, num raw) {
  final ratio = _reciprocal(raw);
  if (paid <= 0 || ratio == null) {
    return null;
  }
  final amount = _roundRatio(BigInt.from(paid) * ratio.n, ratio.d);
  return amount > BigInt.zero && amount <= BigInt.parse('99999999999')
      ? amount.toInt()
      : null;
}

class FxTable {
  final DateTime fetched;
  final Map<String, ({String rate, String date, num raw})> rates;
  final bool offline;
  FxTable(this.fetched, this.rates, {this.offline = false});
  bool fresh(DateTime now) {
    final age = now.difference(fetched);
    return !age.isNegative && age < Duration(hours: exchangeHours);
  }

  static FxTable parse(String base, String body, DateTime at) {
    final result = FxTable(at, {});
    for (final row in jsonDecode(body) as List) {
      if (row is! Map ||
          row['base'] != base ||
          row['quote'] is! String ||
          !validCode(row['quote'] as String) ||
          row['rate'] is! num ||
          !validDay(row['date'])) {
        continue;
      }
      final rate = invertRate(row['rate'] as num);
      if (rate != null) {
        result.rates[row['quote'] as String] = (
          rate: rate,
          date: row['date'] as String,
          raw: row['rate'] as num,
        );
      }
    }
    if (result.rates.isEmpty) {
      throw const FormatException('Empty rate table');
    }
    return result;
  }
}

Future<String> fetchRates(String base) async {
  if (!validCode(base)) {
    throw const FormatException('Currency');
  }
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  Future<String> read() async {
    final req = await client.getUrl(
      Uri.https('api.frankfurter.dev', '/v2/rates', {'base': base}),
    );
    req.followRedirects = false;
    final res = await req.close();
    if (res.statusCode != 200) {
      throw HttpException('HTTP ${res.statusCode}');
    }
    final bytes = <int>[];
    await for (final chunk in res) {
      if (bytes.length + chunk.length > 512 * 1024) {
        throw const FormatException('Rate table too large');
      }
      bytes.addAll(chunk);
    }
    return utf8.decode(bytes);
  }

  try {
    return await read().timeout(const Duration(seconds: 10));
  } finally {
    client.close(force: true);
  }
}

ExchangeService exchange = ExchangeService(null);

class ExchangeService {
  final Database? db;
  final Future<String> Function(String) fetch;
  final DateTime Function() now;
  ExchangeService(
    this.db, {
    this.fetch = fetchRates,
    DateTime Function()? clock,
  }) : now = clock ?? DateTime.now;
  final _memory = <String, FxTable>{};
  final _requests = <String, Future<FxTable>>{};
  int _generation = 0;
  Future<FxTable?> cached(String base) async {
    if (_memory.containsKey(base)) {
      return _memory[base];
    }
    final id = _generation;
    try {
      final rows = await db?.query(
        'fx_cache',
        where: 'base=?',
        whereArgs: [base],
      );
      if (rows == null || rows.isEmpty || id != _generation) {
        return null;
      }
      final r = rows.first;
      return _memory[base] ??= FxTable.parse(
        base,
        r['payload'] as String,
        DateTime.fromMillisecondsSinceEpoch(r['fetched'] as int),
      );
    } catch (_) {
      return null;
    }
  }

  Future<FxTable> load(String base, {bool force = false}) async {
    final id = _generation;
    final old = await cached(base);
    if (id != _generation) {
      throw StateError('Cache cleared');
    }
    if (!force && exchangeHours == 0) {
      if (old == null) {
        throw const NoCachedRates();
      }
      return old;
    }
    if (!force && old != null && old.fresh(now())) {
      return old;
    }
    return _requests.putIfAbsent(
      base,
      () => _update(base, old, id).whenComplete(() {
        if (id == _generation) {
          _requests.remove(base);
        }
      }),
    );
  }

  Future<FxTable> _update(String base, FxTable? old, int id) async {
    try {
      final payload = await fetch(base);
      final result = FxTable.parse(base, payload, now());
      if (id != _generation) {
        throw StateError('Cache cleared');
      }
      _memory[base] = result;
      try {
        await db?.insert('fx_cache', {
          'base': base,
          'payload': payload,
          'fetched': result.fetched.millisecondsSinceEpoch,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      } catch (_) {
        /* The in-memory cache remains usable. */
      }
      return result;
    } catch (_) {
      if (old == null || id != _generation) {
        rethrow;
      }
      return FxTable(old.fetched, old.rates, offline: true);
    }
  }

  Future<void> clear() async {
    _generation++;
    _memory.clear();
    _requests.clear();
    await db?.delete('fx_cache');
  }
}

class NoCachedRates implements Exception {
  const NoCachedRates();
}

class IntervalOptions extends StatelessWidget {
  final int hours;
  final ValueChanged<int> change;
  const IntervalOptions(this.hours, this.change, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(tr('自动刷新间隔'), style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final h in exchangeIntervals)
              ChoiceChip(
                key: ValueKey('fx-hours-$h'),
                label: Text(
                  h == 0
                      ? tr('不自动刷新')
                      : h == 1
                      ? tr('1 小时')
                      : tr('{} 小时', h),
                ),
                selected: hours == h,
                onSelected: (_) {
                  if (hours != h) {
                    change(h);
                  }
                },
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          tr(hours == 0 ? '仅使用缓存，需手动更新汇率。' : '间隔到期后，在下次换算时刷新。'),
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    ),
  );
}

class ExchangeSetup extends StatefulWidget {
  final bool? initial;
  final VoidCallback back;
  final void Function(bool, int) next;
  const ExchangeSetup({
    required this.initial,
    required this.back,
    required this.next,
    super.key,
  });
  @override
  State<ExchangeSetup> createState() => _ExchangeSetupState();
}

class _ExchangeSetupState extends State<ExchangeSetup> {
  late bool? enabled = widget.initial;
  bool pendingChoice = homePendingFx;
  bool savingChoice = false;
  Future<void> continueSetup() async {
    if (savingChoice || enabled == null) {
      return;
    }
    final active = enabled!;
    final interval = hours;
    final chosen = pendingChoice;
    if (active && chosen != homePendingFx) {
      setState(() => savingChoice = true);
      try {
        await _vault.write(key: _homeFxKey, value: chosen ? '1' : '0');
        homePendingFx = chosen;
      } catch (_) {
        if (mounted) {
          setState(() => savingChoice = false);
          message(context, tr('操作失败'));
        }
        return;
      }
    }
    if (mounted) {
      widget.next(active, interval);
    }
  }

  int hours = exchangeHours;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: BackButton(onPressed: widget.back),
      title: Text(tr('汇率换算')),
    ),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: ListView(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
                  child: Text(
                    tr('是否开启自动换算？'),
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(tr('跨币种付款时自动填写折合金额，可手动修改。')),
                ),
                const SizedBox(height: 16),
                for (final v in [true, false])
                  ListTile(
                    key: ValueKey('fx-enable-$v'),
                    title: Text(tr(v ? '开启自动换算' : '暂不开启')),
                    selected: enabled == v,
                    trailing: Icon(
                      enabled == v
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                    ),
                    onTap: () => setState(() => enabled = v),
                  ),
                if (enabled == true)
                  SwitchListTile(
                    key: const ValueKey('setup-home-pending-fx'),
                    title: Text(
                      (const [
                        '首页待付换算为主币种',
                        '首頁待付換算為主要幣別',
                        'Show pending total in main currency',
                        'ホームの未払額をメイン通貨に換算',
                      ])[language],
                    ),
                    subtitle: Text(
                      (const [
                        '仅影响首页顶部合计，缺少汇率的币种单独显示。',
                        '僅影響首頁頂部合計，缺少匯率的幣別單獨顯示。',
                        'Only affects the home total. Currencies without a rate are shown separately.',
                        'ホーム上部の合計にのみ適用します。レートがない通貨は個別に表示します。',
                      ])[language],
                    ),

                    value: pendingChoice,
                    onChanged: savingChoice
                        ? null
                        : (v) => setState(() => pendingChoice = v),
                  ),
                if (enabled == true)
                  IntervalOptions(hours, (v) => setState(() => hours = v)),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    tr('汇率由 Frankfurter 提供，可随时在约稿设置中更改。'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: enabled == null || savingChoice
                    ? null
                    : continueSetup,
                child: Text(tr('下一步')),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class ExchangePage extends StatefulWidget {
  final Database db;
  const ExchangePage(this.db, {super.key});
  @override
  State<ExchangePage> createState() => _ExchangePageState();
}

class _ExchangePageState extends State<ExchangePage> {
  bool busy = true;
  FxTable? table;
  @override
  void initState() {
    super.initState();
    run(() async {
      table = await exchange.cached(unit);
    });
  }

  Future<void> run(Future<void> Function() work) async {
    setState(() => busy = true);
    try {
      await work();
    } catch (_) {
      if (mounted) {
        message(context, tr('操作失败'));
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('汇率换算'))),
    body: AbsorbPointer(
      absorbing: busy,
      child: ListView(
        children: [
          if (busy) const LinearProgressIndicator(),
          SwitchListTile(
            title: Text(tr('自动换算')),
            subtitle: Text(tr('跨币种付款时自动填写折合金额，可手动修改。')),
            value: autoExchange,
            onChanged: (v) => run(() async {
              await widget.db.insert('settings', {
                'key': 'autoExchange',
                'value': v ? 1 : 0,
              }, conflictAlgorithm: ConflictAlgorithm.replace);
              autoExchange = v;
            }),
          ),
          SwitchListTile(
            key: const ValueKey('home-pending-fx'),
            title: Text(
              (const [
                '首页待付换算为主币种',
                '首頁待付換算為主要幣別',
                'Show pending total in main currency',
                'ホームの未払額をメイン通貨に換算',
              ])[language],
            ),
            subtitle: Text(
              (const [
                '仅影响首页顶部合计，缺少汇率的币种单独显示。',
                '僅影響首頁頂部合計，缺少匯率的幣別單獨顯示。',
                'Only affects the home total. Currencies without a rate are shown separately.',
                'ホーム上部の合計にのみ適用します。レートがない通貨は個別に表示します。',
              ])[language],
            ),
            value: autoExchange && homePendingFx,
            onChanged: !autoExchange
                ? null
                : (v) => run(() async {
                    await _vault.write(key: _homeFxKey, value: v ? '1' : '0');
                    homePendingFx = v;
                  }),
          ),
          if (autoExchange)
            IntervalOptions(
              exchangeHours,
              (v) => run(() async {
                await widget.db.insert('settings', {
                  'key': 'exchangeHours',
                  'value': v,
                }, conflictAlgorithm: ConflictAlgorithm.replace);
                exchangeHours = v;
              }),
            ),
          ListTile(
            title: Text(tr('汇率来源')),
            subtitle: const Text('Frankfurter v2'),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => openLink(context, 'https://frankfurter.dev/'),
          ),
          ListTile(
            title: Text("${tr('上次更新')} · $unit"),
            subtitle: Text(
              table == null
                  ? tr('暂无缓存')
                  : table!.fetched.toLocal().toString().substring(0, 16),
            ),
          ),
          ListTile(
            title: Text(tr('立即更新汇率')),
            trailing: const Icon(Icons.refresh),
            onTap: () => run(() async {
              try {
                table = await exchange.load(unit, force: true);
                if (mounted) {
                  message(context, tr(table!.offline ? '更新失败，使用缓存' : '汇率已更新'));
                }
              } catch (_) {
                if (mounted) {
                  message(context, tr('未获取到汇率，请手动输入'));
                }
              }
            }),
          ),
          ListTile(
            title: Text(tr('清除汇率缓存')),
            onTap: () => run(() async {
              await exchange.clear();
              table = null;
            }),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              tr('更新和清除缓存均不会改变已保存的金额。'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    ),
  );
}

class ExchangeInput extends StatefulWidget {
  final PaymentDraft draft;
  final String currency, base;
  final int? amount;
  final VoidCallback changed;
  final bool refund;
  const ExchangeInput(
    this.draft,
    this.currency,
    this.base,
    this.amount,
    this.changed, {
    this.refund = false,
    super.key,
  });
  @override
  State<ExchangeInput> createState() => _ExchangeInputState();
}

class _ExchangeInputState extends State<ExchangeInput> {
  final controller = TextEditingController();
  int ticket = 0;
  bool loading = false;
  String status = '';
  PaymentDraft get draft => widget.draft;
  void sync() {
    final value = draft.actual;
    controller.text = value == null || value == 0 ? '' : decimal(value);
  }

  @override
  void initState() {
    super.initState();
    prepare();
  }

  @override
  void didUpdateWidget(ExchangeInput old) {
    super.didUpdateWidget(old);
    if (old.amount != widget.amount ||
        old.draft != draft ||
        old.currency != widget.currency ||
        old.base != widget.base) {
      prepare();
    }
  }

  @override
  void dispose() {
    ticket++;
    controller.dispose();
    super.dispose();
  }

  void prepare() {
    ticket++;
    loading = false;
    status = '';
    final value = widget.amount;
    if (draft.manual || draft.locked) {
      sync();
      return;
    }
    draft.sourceChanged(value);
    sync();
    if (value == null ||
        value <= 0 ||
        draft.ratio != null ||
        !autoExchange ||
        draft.rate.isNotEmpty) {
      return;
    }
    loading = true;
    final id = ticket;
    Future<void>.delayed(const Duration(milliseconds: 300), () {
      if (mounted && id == ticket) {
        convert(false);
      }
    });
  }

  Future<void> refresh() async {
    dismissEditorKeyboard();
    if (draft.locked || draft.manual || draft.ratio != null) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(tr('重新换算')),
          content: Text(tr('使用最新参考汇率替换当前折合金额？')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(tr('取消')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(tr('重新换算')),
            ),
          ],
        ),
      );
      if (!mounted || ok != true) {
        return;
      }
    }
    setState(() {
      loading = true;
      status = '';
    });
    await convert(true);
  }

  Future<void> convert(bool force) async {
    final id = ++ticket;
    final value = widget.amount!;
    final target = draft;
    final priced = target.priced;
    try {
      final table = await exchange.load(widget.base, force: force);
      if (!mounted ||
          id != ticket ||
          ModalRoute.of(context)?.isActive == false ||
          target != draft ||
          target.priced != priced ||
          widget.amount != value) {
        return;
      }
      if (!force && (draft.manual || draft.locked || draft.ratio != null)) {
        return;
      }
      if (force && table.offline && (draft.actual ?? 0) > 0) {
        status = tr('更新失败，保留原金额');
        return;
      }
      final quote = table.rates[widget.currency];
      if (quote == null) {
        status = tr('未获取到汇率，请手动输入');
        return;
      }
      final converted = exchangeCents(value, quote.raw);
      if (converted == null) {
        status = tr('换算金额超出范围，请手动输入');
        return;
      }
      draft
        ..actual = converted
        ..priced = value
        ..manual = false
        ..locked = false
        ..ratio = null
        ..rate = quote.rate
        ..rateDate = quote.date;
      sync();
      if (table.offline) {
        status = tr('更新失败，使用缓存');
      }
      widget.changed();
    } on NoCachedRates {
      if (mounted && ticket == id) {
        status = tr('暂无缓存，点刷新获取汇率或手动输入');
      }
    } catch (_) {
      if (mounted && ticket == id) {
        status = tr(force ? '更新失败，保留原金额' : '未获取到汇率，请手动输入');
      }
    } finally {
      if (mounted && ticket == id) {
        setState(() => loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final note = [
      if (draft.manual)
        tr('手动输入')
      else if (draft.ratio != null)
        tr('按剩余可退金额比例折算'),
      if (draft.rate.isNotEmpty)
        '1 ${widget.currency} ≈ ${double.parse(draft.rate).toStringAsPrecision(7)} ${widget.base} · ${draft.rateDate}',
      if (!autoExchange &&
          !draft.manual &&
          !draft.locked &&
          draft.rate.isEmpty &&
          draft.ratio == null)
        tr('手动输入'),
      if (status.isNotEmpty) status,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextFormField(
            controller: controller,
            onTapOutside: (_) => dismissEditorKeyboard(),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText:
                  "${tr(widget.refund ? '折合退款' : '折合实付')} (${widget.base})",
              border: const OutlineInputBorder(),
              suffixIcon: loading
                  ? const Center(
                      widthFactor: 1,
                      heightFactor: 1,
                      child: SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : IconButton(
                      tooltip: tr('重新换算'),
                      onPressed: (widget.amount ?? 0) > 0 ? refresh : null,
                      icon: const Icon(Icons.refresh),
                    ),
            ),
            onChanged: (s) {
              ticket++;
              draft.inputActual(cents(s));
              setState(() {
                loading = false;
                status = '';
              });
              widget.changed();
            },
          ),
          if (note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4),
              child: Text(
                note,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
