part of 'main.dart';

const _homeFxKey = 'hoshie.home.pending.convert';
bool homePendingFx = true;
Future<void> _readHomeFxPreference() async {
  try {
    homePendingFx = (await _vault.read(key: _homeFxKey)) != '0';
  } catch (_) {
    homePendingFx = false;
  }
}

// Only the temporary totals map is changed. Round once per source currency.
bool mergePendingRates(
  Map<String, int> sums,
  String base,
  FxTable? table, {
  Map<String, int>? converted,
}) {
  if (table == null) {
    return false;
  }
  var estimated = false;
  for (final code in sums.keys.toList()) {
    if (code == base) {
      continue;
    }
    final quote = table.rates[code];
    if (quote == null) {
      continue;
    }
    final value = exchangeCents(sums[code]!, quote.raw);
    if (value == null) {
      continue;
    }
    final previous = sums[base] ?? 0;
    if (previous > 0x7fffffffffffffff - value) {
      continue;
    }
    if (converted != null) {
      converted[code] = value;
    }
    sums[base] = previous + value;
    sums.remove(code);
    estimated = true;
  }
  return estimated;
}

class HomePendingSummary extends StatefulWidget {
  final List<RowData> source, unpaid;
  final bool visible, expanded;
  final VoidCallback toggle;
  final String base;
  final int interval;
  final ExchangeService? service;
  HomePendingSummary(
    this.source,
    this.visible,
    this.unpaid,
    this.expanded,
    this.toggle, {
    super.key,
  }) : base = unit,
       interval = exchangeHours,
       service = autoExchange && homePendingFx ? exchange : null;
  @override
  State<HomePendingSummary> createState() => _HomePendingSummaryState();
}

class _HomePendingSummaryState extends State<HomePendingSummary>
    with WidgetsBindingObserver {
  FxTable? rates;
  int generation = 0;
  bool resolved = false;
  bool previouslyNeeded = false;
  bool get needed =>
      widget.service != null &&
      widget.unpaid.any((o) => o['currency'] != widget.base);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        mounted &&
        widget.visible &&
        needed) {
      setState(refresh);
    }
  }

  @override
  void didUpdateWidget(HomePendingSummary old) {
    super.didUpdateWidget(old);
    if (old.base != widget.base ||
        old.service != widget.service ||
        previouslyNeeded != needed) {
      rates = null;
      resolved = false;
      refresh();
    } else if (old.interval != widget.interval ||
        old.source != widget.source ||
        old.visible != widget.visible) {
      refresh();
    }
  }

  void refresh() {
    previouslyNeeded = needed;
    final token = ++generation;
    if (!needed || !widget.visible) {
      return;
    }
    final service = widget.service!;
    final cached = service._memory[widget.base];
    if (cached != null &&
        (widget.interval == 0 || cached.fresh(service.now()))) {
      rates = cached;
      resolved = true;
      return;
    }
    if (cached == null || rates == null) {
      resolved = false;
      rates = null;
    }
    resolve(service, widget.base, token);
  }

  Future<void> resolve(ExchangeService service, String base, int token) async {
    FxTable? result;
    try {
      result = await service.load(base);
    } catch (_) {
      result = null;
    }
    if (!mounted || generation != token) {
      return;
    }
    setState(() {
      rates = result;
      resolved = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (needed && !resolved) {
      final theme = Theme.of(context);
      return Column(
        key: const ValueKey('pending-fx-loading'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('待付'),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 5),
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: ExcludeSemantics(
              child: Text(' ', style: theme.textTheme.titleLarge),
            ),
          ),
        ],
      );
    }
    return PendingSummary(
      widget.unpaid,
      widget.expanded,
      widget.toggle,
      rates: needed ? rates : null,
    );
  }
}
