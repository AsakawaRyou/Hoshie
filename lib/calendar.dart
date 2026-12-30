part of 'main.dart';

class OrderEvent {
  final RowData order;
  final bool start;
  final String date;
  final bool artistEvent;
  OrderEvent(this.order, this.start, this.date, {this.artistEvent = false});
  String get _storedAlert =>
      (order[artistEvent
              ? 'alert'
              : start
              ? 'scheduledAlert'
              : 'dueAlert']
          as String?) ??
      '';
  String get alert => artistEvent ? _storedAlert : orderAlarmDate(_storedAlert);
  int? get customMinutes => artistEvent
      ? (order['alertMinutes'] as int?)
      : orderAlarmMinutes(_storedAlert);
  String get time => artistEvent && (order['minutes'] as int) >= 0
      ? clockText(order['minutes'] as int)
      : '';
  String get label => tr(
    artistEvent
        ? '画师事件'
        : start
        ? '排单日期'
        : '交稿期限',
  );
  String get summary => artistEvent
      ? <Object?>[
          label,
          order['artist'],
          order['title'],
          if (time.isNotEmpty) time,
        ].join(' · ')
      : "$label · ${order['title']}";
}

Map<String, List<OrderEvent>> calendarEvents(Iterable<RowData> rows) {
  final events = <String, List<OrderEvent>>{};
  for (final row in rows) {
    if (kind(row) != '进行中') {
      continue;
    }
    for (final start in [true, false]) {
      if (start && !isBooked(row)) {
        continue;
      }
      final key = row[start ? 'scheduled' : 'due'];
      if (key is! String || key.length != 10) {
        continue;
      }
      final day = DateTime.tryParse(key);
      if (day == null || dateKey(day) != key) {
        continue;
      }
      (events[key] ??= []).add(OrderEvent(row, start, key));
    }
  }
  return events;
}

DateTime changeMonth(DateTime day, int delta) {
  final last = DateTime(day.year, day.month + delta + 1, 0);
  return DateTime(
    last.year,
    last.month,
    day.day > last.day ? last.day : day.day,
  );
}

class OrderCalendar extends StatelessWidget {
  final DateTime selected;
  final Map<String, List<OrderEvent>> events;
  final ValueChanged<DateTime> select;
  final ValueChanged<RowData> open;
  final VoidCallback reminders;
  const OrderCalendar(
    this.selected,
    this.events,
    this.select,
    this.open,
    this.reminders, {
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = theme.colorScheme;
    final loc = MaterialLocalizations.of(context);
    final now = DateTime.now();
    final first = DateTime(selected.year, selected.month);
    final VoidCallback? previous = selected.year == 1900 && selected.month == 1
        ? null
        : () => select(changeMonth(selected, -1));
    final VoidCallback? next = selected.year == 2200 && selected.month == 12
        ? null
        : () => select(changeMonth(selected, 1));
    final chosen = events[dateKey(selected)] ?? const <OrderEvent>[];
    Widget mark(bool start, {bool selected = false}) => Container(
      width: 6,
      height: 6,
      margin: const EdgeInsets.symmetric(horizontal: 2),
      decoration: BoxDecoration(
        color: selected
            ? c.onPrimary
            : start
            ? c.tertiary
            : c.primary,
        shape: start ? BoxShape.rectangle : BoxShape.circle,
      ),
    );
    Widget dateCell(DateTime month, int count, int n) {
      if (n < 1 || n > count) {
        return const SizedBox.shrink();
      }
      final day = DateTime(month.year, month.month, n);
      final active = DateUtils.isSameDay(day, month);
      final today = DateUtils.isSameDay(now, day);
      final items = events[dateKey(day)] ?? const <OrderEvent>[];
      return Semantics(
        button: true,
        selected: active,
        label: [
          loc.formatFullDate(day),
          if (today) tr('今天'),
          ...items.map((e) => e.summary),
        ].join(', '),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 2),
          child: Material(
            color: active ? c.primary : Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: appCorners(16),
              side: today && !active
                  ? BorderSide(color: c.primary)
                  : BorderSide.none,
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: ValueKey('calendar-day-${dateKey(day)}'),
              onTap: () => select(day),
              child: ExcludeSemantics(
                child: Column(
                  children: [
                    const SizedBox(height: 4),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 26),
                      child: Center(
                        child: Text(
                          '$n',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: active
                                ? c.onPrimary
                                : today
                                ? c.primary
                                : c.onSurface,
                            fontWeight: today || active
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      height: 9,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (items.any((e) => e.start))
                            mark(true, selected: active),
                          if (items.any((e) => !e.start && !e.artistEvent))
                            mark(false, selected: active),
                          if (items.any((e) => e.artistEvent))
                            Icon(
                              Icons.star,
                              size: 9,
                              color: active ? c.onPrimary : c.primary,
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 3),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget grid(DateTime month) {
      final start = DateTime(month.year, month.month);
      final offset = (start.weekday - loc.firstDayOfWeekIndex) % 7;
      final count = DateUtils.getDaysInMonth(month.year, month.month);
      return Column(
        children: [
          for (int week = 0; week < count + offset; week += 7)
            Row(
              children: [
                for (int i = 0; i < 7; i++)
                  Expanded(
                    child: dateCell(month, count, week + i - offset + 1),
                  ),
              ],
            ),
        ],
      );
    }

    Widget calendar(Widget dates, [bool Function()? transitioning]) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    key: const ValueKey('choose-month'),
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: () async {
                      final picked = await Navigator.push<DateTime>(
                        context,
                        MaterialPageRoute<DateTime>(
                          builder: (_) => MonthPage(selected),
                        ),
                      );
                      if (context.mounted && picked != null) {
                        select(picked);
                      }
                    },
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            loc.formatMonthYear(first),
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        const Icon(Icons.expand_more, size: 20),
                      ],
                    ),
                  ),
                ),
              ),
              TextButton(onPressed: () => select(now), child: Text(tr('今天'))),
              IconButton(
                tooltip: tr('约稿提醒'),
                onPressed: reminders,
                icon: const Icon(Icons.notifications_outlined),
              ),
            ],
          ),
          Row(
            children: [
              IconButton(
                tooltip: loc.previousMonthTooltip,
                onPressed: previous,
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 14,
                  children: [
                    if (events.values.any(
                      (items) => items.any((e) => e.artistEvent),
                    ))
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.star, size: 12, color: c.primary),
                          Flexible(
                            child: Text(
                              tr('画师事件'),
                              style: theme.textTheme.labelMedium,
                            ),
                          ),
                        ],
                      ),
                    for (final start in [true, false])
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          mark(start),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              tr(start ? '排单日期' : '交稿期限'),
                              style: theme.textTheme.labelMedium,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: loc.nextMonthTooltip,
                onPressed: next,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          Row(
            children: [
              for (int i = 0; i < 7; i++)
                Expanded(
                  child: Center(
                    child: Text(
                      loc.narrowWeekdays[(i + loc.firstDayOfWeekIndex) % 7],
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: c.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          dates,
          const SizedBox(height: 8),
          Material(
            color: c.surfaceContainerLow,
            borderRadius: appCorners(18),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    loc.formatMediumDate(selected),
                    style: theme.textTheme.titleSmall,
                  ),
                  if (chosen.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        tr('当天暂无安排'),
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  for (final e in chosen)
                    ListTile(
                      key: e.artistEvent
                          ? ValueKey('artist-event-${e.order['id']}')
                          : ValueKey(
                              'calendar-event-${e.order["id"]}-${e.start}',
                            ),
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        "${e.order['title']}",
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        [
                          e.label,
                          if (e.artistEvent)
                            e.order['artist']
                          else
                            homeArtistLine(e.order),
                          if (e.time.isNotEmpty) e.time,
                        ].where((s) => s != null && s != '').join(' · '),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        if (transitioning?.call() != true) open(e.order);
                      },
                    ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: defaultTargetPlatform == TargetPlatform.android
          ? _CalendarSwipe(
              selected: selected,
              previous: previous,
              next: next,
              calendar: calendar,
              grid: grid,
            )
          : calendar(grid(selected)),
    );
  }
}

class _CalendarSwipe extends StatefulWidget {
  final VoidCallback? previous, next;
  final DateTime selected;
  final Widget Function(Widget, bool Function()) calendar;
  final Widget Function(DateTime) grid;
  const _CalendarSwipe({
    required this.selected,
    required this.previous,
    required this.next,
    required this.calendar,
    required this.grid,
  });

  @override
  State<_CalendarSwipe> createState() => _CalendarSwipeState();
}

class _CalendarSwipeState extends State<_CalendarSwipe>
    with SingleTickerProviderStateMixin {
  late final slide = AnimationController(
    vsync: this,
    lowerBound: -1,
    upperBound: 1,
    value: 0,
  );
  double? startX;

  @override
  void didUpdateWidget(_CalendarSwipe oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected != oldWidget.selected) {
      startX = null;
      slide.value = 0;
    }
  }

  @override
  void dispose() {
    slide.dispose();
    super.dispose();
  }

  void track(double x) {
    final start = startX;
    if (start == null || slide.isAnimating) return;
    slide.value = ((x - start) / context.size!.width).clamp(
      widget.next == null ? 0.0 : -1.0,
      widget.previous == null ? 0.0 : 1.0,
    );
  }

  void settle({bool cancel = false}) {
    startX = null;
    if (slide.isAnimating || slide.value == 0) return;
    final change = !cancel && slide.value.abs() * context.size!.width >= 48;
    final target = change ? slide.value.sign : 0.0;
    slide
        .animateTo(
          target,
          duration: Duration(milliseconds: change ? 220 : 160),
          curve: Curves.easeOutCubic,
        )
        .then((_) {
          if (!mounted) return;
          slide.value = 0;
          if (change) (target < 0 ? widget.next : widget.previous)?.call();
        });
  }

  @override
  Widget build(BuildContext context) {
    late final before = widget.grid(changeMonth(widget.selected, -1));
    late final after = widget.grid(changeMonth(widget.selected, 1));
    final dates = AnimatedBuilder(
      animation: slide,
      child: widget.grid(widget.selected),
      builder: (context, child) {
        final dx = slide.value;
        return IgnorePointer(
          ignoring: dx != 0,
          child: ClipRect(
            child: AnimatedSize(
              alignment: Alignment.topCenter,
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOut,
              child: Stack(
                children: [
                  FractionalTranslation(
                    translation: Offset(dx, 0),
                    child: child,
                  ),
                  if (dx != 0)
                    ExcludeSemantics(
                      child: FractionalTranslation(
                        translation: Offset(dx - dx.sign, 0),
                        child: dx < 0 ? after : before,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onHorizontalDragDown: (details) =>
          startX = slide.isAnimating ? null : details.globalPosition.dx,
      onHorizontalDragStart: (details) => track(details.globalPosition.dx),
      onHorizontalDragUpdate: (details) => track(details.globalPosition.dx),
      onHorizontalDragEnd: (_) => settle(),
      onHorizontalDragCancel: () => settle(cancel: true),
      // An accepted drag can still report an end on pointer cancellation.
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerCancel: (_) => settle(cancel: true),
        child: widget.calendar(dates, () => slide.isAnimating || slide.value != 0),
      ),
    );
  }
}

class MonthPage extends StatefulWidget {
  final DateTime initial;
  const MonthPage(this.initial, {super.key});
  @override
  State<MonthPage> createState() => _MonthPageState();
}

class _MonthPageState extends State<MonthPage> {
  late int year = widget.initial.year;
  bool years = false;
  @override
  Widget build(BuildContext context) {
    const english = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final theme = Theme.of(context);
    final loc = MaterialLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr('选择年月'))),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: _windows ? 520 : double.infinity,
            ),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: loc.previousPageTooltip,
                        onPressed: year == 1900
                            ? null
                            : () => setState(() {
                                year--;
                                years = false;
                              }),
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Expanded(
                        child: Center(
                          child: Tooltip(
                            message: tr('选择年份'),
                            child: TextButton.icon(
                              key: const ValueKey('choose-year'),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                              ),
                              onPressed: () => setState(() => years = !years),
                              label: Text(
                                loc.formatYear(DateTime(year)),
                                style: theme.textTheme.titleLarge,
                              ),
                              icon: Icon(
                                years ? Icons.expand_less : Icons.expand_more,
                              ),
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: loc.nextPageTooltip,
                        onPressed: year == 2200
                            ? null
                            : () => setState(() {
                                year++;
                                years = false;
                              }),
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: years
                      ? YearPicker(
                          firstDate: DateTime(1900),
                          lastDate: DateTime(2200, 12, 31),
                          selectedDate: DateTime(year, widget.initial.month),
                          onChanged: (day) => setState(() {
                            year = day.year;
                            years = false;
                          }),
                        )
                      : GridView.count(
                          padding: const EdgeInsets.all(16),
                          crossAxisCount: 3,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          childAspectRatio: _windows ? 2.35 : 1.6,
                          children: [
                            for (int m = 1; m <= 12; m++)
                              Builder(
                                builder: (context) {
                                  final active =
                                      year == widget.initial.year &&
                                      m == widget.initial.month;
                                  final colors = theme.colorScheme;
                                  return Semantics(
                                    selected: active,
                                    child: Material(
                                      color: active
                                          ? colors.primary
                                          : colors.surfaceContainerLow,
                                      borderRadius: appCorners(18),
                                      clipBehavior: Clip.antiAlias,
                                      child: InkWell(
                                        key: ValueKey('pick-month-$m'),
                                        onTap: () {
                                          final delta =
                                              (year - widget.initial.year) *
                                                  12 +
                                              m -
                                              widget.initial.month;
                                          Navigator.pop(
                                            context,
                                            changeMonth(widget.initial, delta),
                                          );
                                        },
                                        child: Center(
                                          child: Text(
                                            language == 2
                                                ? english[m - 1]
                                                : '${m}月',
                                            style: theme.textTheme.titleMedium
                                                ?.copyWith(
                                                  color: active
                                                      ? colors.onPrimary
                                                      : colors.onSurface,
                                                ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
