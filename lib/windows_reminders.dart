part of 'main.dart';

bool get _windows => defaultTargetPlatform == TargetPlatform.windows;

Iterable<DateTime> windowsAlertTimes(
  OrderEvent event,
  Map<String, dynamic> config,
) sync* {
  if (config['enabled'] != true || event.alert == 'off') return;
  if (!event.artistEvent && config[event.start ? 'start' : 'due'] == false) {
    return;
  }
  final fixed = validDay(event.alert);
  if (event.artistEvent && !fixed) return;
  final day = DateTime.parse(fixed ? event.alert : event.date);
  final minutes = event.customMinutes;
  final time = minutes != null && minutes >= 0
      ? minutes
      : config['minutes'] as int? ?? 540;
  final leads = fixed
      ? [0]
      : selectedReminders(
          event.start && config['startLeads'] != null
              ? {'leads': config['startLeads']}
              : config,
        );
  for (final offset in leads) {
    yield DateTime(
      day.year,
      day.month,
      day.day - offset,
      time ~/ 60,
      time % 60,
    );
  }
}

Map<String, dynamic> windowsReminderSettings(String? raw) {
  final config = <String, dynamic>{
    'enabled': false,
    'allowed': true,
    'start': true,
    'due': true,
    'minutes': 540,
    if (raw != null) ...jsonDecode(raw) as Map<String, dynamic>,
  };
  // Snapshot legacy shared dates before either reminder is edited.
  config['startLeads'] ??= selectedReminders(config);
  config['startCustom'] ??= validDays(config['customLeads']);
  return config;
}

final _desktopReminders = _DesktopReminders();

class _DesktopReminders {
  static const key = 'hoshie.windows.reminders';
  Map<String, dynamic>? _config;
  Map<String, List<OrderEvent>> _events = {};
  Timer? _timer;
  Future<void> Function(Map<String, dynamic>)? navigate;
  bool initialized = false;
  final _delivered = <String>{};
  final _queue = <(DateTime, OrderEvent)>[];

  Future<Map<String, dynamic>> settings([
    Map<String, Object> changes = const {},
  ]) async {
    if (_config == null) {
      final raw = await _vault.read(key: key);
      _config = windowsReminderSettings(raw);
    }
    if (changes.isNotEmpty) {
      final next = {..._config!, ...changes};
      if (next['enabled'] == true) await _setup();
      await _vault.write(key: key, value: jsonEncode(next));
      _config = next;
      _schedule();
    }
    return _config!;
  }

  Future<void> _setup() async {
    if (initialized) return;
    // Register the shortcut and AUMID before posting native image toasts.
    await localNotifier.setup(appName: 'Hoshie');
    try {
      await _windowChannel.invokeMethod<void>(
        'notificationIcon',
        await _saveLogo(),
      );
    } on Exception {
      // Windows can still deliver text reminders if it cannot register the icon.
    }
    _windowChannel.setMethodCallHandler((call) async {
      if (call.method != 'toastTap') return;
      final args = (call.arguments as List).cast<int>();
      if (args.first == 0) return;
      final date = DateTime.parse(args.first.toString().padLeft(8, '0'));
      await navigate?.call({
        'day': date.toIso8601String().split('T').first,
        if (args.last > 0) 'orderId': args.last,
      });
    });
    initialized = true;
  }

  Future<void> refresh(Map<String, List<OrderEvent>> events) async {
    _events = events;
    final cfg = await settings();
    if (cfg['enabled'] == true) await _setup();
    _schedule();
  }

  void stop() {
    navigate = null;
    _timer?.cancel();
    _events = {};
    _queue.clear();
  }

  void _schedule() {
    _timer?.cancel();
    _queue.clear();
    if (_config?['enabled'] != true) return;
    final now = DateTime.now();
    for (final event in _events.values.expand((day) => day)) {
      for (final time in windowsAlertTimes(event, _config!)) {
        if (now.difference(time).inMinutes < 1) _queue.add((time, event));
      }
    }
    _queue.sort((a, b) => b.$1.compareTo(a.$1));
    _arm();
  }

  void _arm() {
    if (_queue.isEmpty) return;
    final wait = _queue.last.$1.difference(DateTime.now());
    _timer = Timer(
      wait > const Duration(minutes: 1) ? const Duration(minutes: 1) : wait,
      () {
        final now = DateTime.now();
        while (_queue.isNotEmpty && !_queue.last.$1.isAfter(now)) {
          final (time, event) = _queue.removeLast();
          final id =
              '$time/${event.artistEvent}/${event.start}/${event.order['id']}';
          if (_delivered.add(id)) {
            show('${event.date} · ${event.summary}', event).catchError((
              Object _,
            ) {
              final context = cloudRunner._owner?.context;
              if (context != null && context.mounted) {
                message(context, tr('提醒设置失败'));
              }
            });
          }
        }
        _arm();
      },
    );
  }

  Future<void> show(String text, [OrderEvent? event]) async {
    await _setup();
    try {
      await _windowChannel.invokeMethod<void>('showToast', [
        text,
        event == null ? 0 : int.parse(event.date.replaceAll('-', '')),
        event == null || event.artistEvent ? 0 : event.order['id'],
      ]);
    } on Exception {
      // Keep reminders usable if Windows cannot load the logo.
      final notification = LocalNotification(title: 'Hoshie', body: text);
      notification.onClick = () async {
        await _windowChannel.invokeMethod<void>('activate');
        if (event != null) {
          await navigate?.call({
            'day': event.date,
            if (!event.artistEvent) 'orderId': event.order['id'],
          });
        }
      };
      notification.onClose = (_) => notification.destroy();
      await notification.show();
    }
  }

  Future<String> _saveLogo() async {
    final bytes = await _windowIcon;
    if (bytes == null || bytes.isEmpty) {
      throw const FormatException('Missing app icon');
    }
    final root = await getApplicationSupportDirectory();
    final file = File('${root.path}/notification.png');
    await file.writeAsBytes(bytes, flush: true);
    return file.absolute.path.replaceAll('/', r'\');
  }
}
