part of 'main.dart';

String unitLabel(String code) => builtinUnits.containsKey(code)
    ? tr(builtinUnits[code]!)
    : units[code] ?? code;

class CustomUnitPage extends StatefulWidget {
  final Database db;
  final String? code;
  const CustomUnitPage(this.db, {this.code, super.key});
  @override
  State<CustomUnitPage> createState() => _CustomUnitPageState();
}

class _CustomUnitPageState extends State<CustomUnitPage> {
  late String code = widget.code ?? '';
  late String name = units[code] ?? '';
  bool busy = false;
  Future<void> save({bool remove = false}) async {
    if (busy) {
      return;
    }
    if (!validCode(code)) {
      message(context, tr('请输入三位英文字母代码'));
      return;
    }
    if (widget.code == null && units.containsKey(code)) {
      message(context, tr('币种已存在'));
      return;
    }
    if (remove &&
        !await confirm(context, tr('删除“{}”？', code), tr('使用中的币种无法删除'))) {
      return;
    }
    if (!mounted) {
      return;
    }
    setState(() => busy = true);
    try {
      if (remove) {
        final used = await widget.db.rawQuery(
          'SELECT code FROM ($usedCodes) WHERE code=?',
          [code],
        );
        if (used.isNotEmpty || code == unit) {
          if (mounted) {
            message(context, tr('使用中的币种无法删除'));
            setState(() => busy = false);
          }
          return;
        }
        await widget.db.transaction((t) async {
          await t.delete('currency_order', where: 'code=?', whereArgs: [code]);
          await t.delete('currencies', where: 'code=?', whereArgs: [code]);
        });
      } else {
        await widget.db.insert('currencies', {
          'code': code,
          'name': name.isEmpty ? code : name,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await loadUnits(widget.db);
      if (mounted) {
        Navigator.pop(context, remove ? '' : code);
      }
    } catch (e) {
      if (mounted) {
        setState(() => busy = false);
        message(context, tr('保存失败'));
      }
    }
  }

  @override
  Widget build(BuildContext context) => _DraftGuard(
    values: [code, name],
    busy: busy,
    child: Scaffold(
      appBar: AppBar(
        title: Text(tr('自定义币种')),
        actions: [
          TextButton(
            onPressed: busy ? null : () => save(),
            child: Text(tr('保存')),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextFormField(
            initialValue: code,
            readOnly: widget.code != null,
            textCapitalization: TextCapitalization.characters,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp('[a-zA-Z]')),
            ],
            maxLength: 3,
            decoration: InputDecoration(
              labelText: tr('币种代码'),
              hintText: 'CAD',
              border: const OutlineInputBorder(),
            ),
            onChanged: (v) => setState(() => code = v.toUpperCase()),
          ),
          TextFormField(
            initialValue: name,
            onChanged: (v) => setState(() => name = v.trim()),
            maxLength: 32,
            decoration: InputDecoration(
              labelText: tr('显示名称（选填）'),
              border: const OutlineInputBorder(),
            ),
          ),
          if (widget.code != null)
            TextButton(
              onPressed: busy ? null : () => save(remove: true),
              child: Text(tr('删除')),
            ),
        ],
      ),
    ),
  );
}

class PaymentDraft {
  PaymentDraft([RowData? row])
    : paid = row?['paid'] as int? ?? 0,
      actual = row?['actual'] as int? ?? 0,
      day = row?['paidOn'] as String? ?? dateKey(DateTime.now()),
      locked = row != null,
      manual = row?['manualAmount'] == 1,
      rate = row?['exchangeRate'] as String? ?? '',
      rateDate = row?['rateUpdatedAt'] as String? ?? '';
  factory PaymentDraft.refund(int original, int converted) {
    return PaymentDraft()
      ..paid = original
      ..actual = converted
      ..ratio = (paid: original, actual: converted);
  }
  int? paid, actual, priced;
  String day, rate, rateDate;
  bool locked, manual;
  ({int paid, int actual})? ratio;
  RowData get snapshot => {
    'exchangeRate': rate,
    'rateUpdatedAt': rateDate,
    'rateSource': rate.isEmpty ? '' : 'Frankfurter v2',
    'manualAmount': manual ? 1 : 0,
  };
  void resetFx() {
    actual = 0;
    locked = false;
    manual = false;
    rate = '';
    rateDate = '';
    priced = null;
    ratio = null;
  }

  void inputActual(int? amount) {
    actual = amount;
    manual = true;
    locked = false;
    ratio = null;
    rate = '';
    rateDate = '';
  }

  void sourceChanged(int? value) {
    if (locked || manual || value == priced) {
      return;
    }
    priced = value;
    rate = '';
    rateDate = '';
    actual = 0;
    final r = ratio;
    if (r != null && value != null && value > 0 && value <= r.paid) {
      actual = _roundRatio(
        BigInt.from(value) * BigInt.from(r.actual),
        BigInt.from(r.paid),
      ).toInt();
    }
  }
}

class PaymentFields extends StatelessWidget {
  final PaymentDraft draft;
  final String currency, base;
  final VoidCallback remove, changed;
  final bool automatic, refund;
  final int? automaticAmount;
  const PaymentFields(
    this.draft,
    this.currency,
    this.base,
    this.remove,
    this.changed, {
    this.automatic = false,
    this.refund = false,
    this.automaticAmount,
    super.key,
  });
  Widget input(String label, int? value, ValueChanged<int?> onChanged) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          onTapOutside: (_) => dismissEditorKeyboard(),
          initialValue: value == null || value == 0 ? '' : decimal(value),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
          ),
          onChanged: (s) {
            onChanged(cents(s));
            changed();
          },
        ),
      );
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Row(
        children: [
          Expanded(
            child: TextButton.icon(
              style: TextButton.styleFrom(
                alignment: Alignment.centerLeft,
                padding: EdgeInsets.zero,
              ),
              icon: const Icon(Icons.event_outlined),
              label: Text(
                draft.day.isEmpty
                    ? tr('补填付款日期')
                    : '${tr(refund ? '退款日期' : '付款日期')}  ${draft.day}',
              ),
              onPressed: () async {
                dismissEditorKeyboard();
                final now = DateUtils.dateOnly(DateTime.now());
                final selected = DateTime.tryParse(draft.day) ?? now;
                final day = await showDatePicker(
                  context: context,
                  helpText: tr(refund ? '退款日期' : '付款日期'),
                  firstDate: DateTime(1900),
                  lastDate: selected.isAfter(now) ? selected : now,
                  initialDate: selected,
                );
                if (day != null && context.mounted) {
                  draft.day = dateKey(day);
                  changed();
                }
              },
            ),
          ),
          if (!automatic)
            IconButton(
              tooltip: tr('删除'),
              icon: const Icon(Icons.remove_circle_outline),
              onPressed: remove,
            ),
        ],
      ),
      if (!automatic)
        input('${tr(refund ? '退款金额' : '本次已付')} ($currency)', draft.paid, (v) {
          draft.paid = v;
          draft.sourceChanged(v);
        }),
      if (currency != base)
        ExchangeInput(
          draft,
          currency,
          base,
          automatic ? automaticAmount : draft.paid,
          changed,
          refund: refund,
        ),
    ],
  );
}

int paymentRemainder(int? price, Iterable<PaymentDraft> history) =>
    (price ?? 0) - history.fold<int>(0, (sum, d) => sum + (d.paid ?? 0));
