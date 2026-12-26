part of 'main.dart';

// A date alone inherits the device's reminder clock. A local HH:mm suffix
// overrides that clock only for this specific scheduled or due reminder.
final _alarmPattern = RegExp(r'^\d{4}-\d{2}-\d{2}T(?:[01]\d|2[0-3]):[0-5]\d$');

int? orderAlarmMinutes(String value) {
  if (value.length != 16 ||
      !_alarmPattern.hasMatch(value) ||
      !validDay(value.substring(0, 10))) {
    return null;
  }
  return int.parse(value.substring(11, 13)) * 60 +
      int.parse(value.substring(14, 16));
}

String orderAlarmDate(String value) =>
    orderAlarmMinutes(value) == null ? value : value.substring(0, 10);
bool validOrderAlarm(Object? value) =>
    value is String &&
    (value.isEmpty ||
        value == 'off' ||
        validDay(value) ||
        orderAlarmMinutes(value) != null);
String setOrderClock(String day, int? minutes) {
  if (!validDay(day) || minutes == null) {
    return day;
  }
  if (minutes < 0 || minutes >= 1440) {
    throw RangeError.range(minutes, 0, 1439);
  }
  return '${day}T${clockText(minutes)}';
}

String adjustOrderAlarm(String value, String limit) {
  final day = orderAlarmDate(value);
  return validDay(day) && (limit.isEmpty || day.compareTo(limit) > 0)
      ? ''
      : value;
}

String homeArtistLine(RowData row) {
  final artist = row['artist']?.toString().trim() ?? '';
  final platform = displayOption('platform', row['platform']).trim();
  return [
    if (artist.isNotEmpty) artist,
    if (platform.isNotEmpty) platform,
  ].join(' · ');
}

class OrderAlarmField extends StatelessWidget {
  final String day, value, title;
  final ValueChanged<String> change;
  const OrderAlarmField({
    super.key,
    required this.day,
    required this.value,
    required this.title,
    required this.change,
  });

  Future<void> pick(BuildContext context) async {
    dismissEditorKeyboard();
    var initial = orderAlarmMinutes(value);
    if (initial == null && _windows) {
      initial = (await _desktopReminders.settings())['minutes'] as int?;
    }
    if (initial == null && Platform.isAndroid) {
      try {
        final config = await documents.invokeMapMethod<String, dynamic>(
          'reminders',
          <String, Object>{},
        );
        initial = config?['minutes'] as int?;
      } catch (_) {
        initial = null;
      }
    }
    if (!context.mounted) {
      return;
    }
    final m = initial != null && initial >= 0 && initial < 1440 ? initial : 540;
    final result = await showTimePicker(
      context: context,
      helpText: '$title · ${tr("提醒时间")}',
      initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60),
    );
    if (result != null && context.mounted) {
      change(
        setOrderClock(orderAlarmDate(value), result.hour * 60 + result.minute),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final fixed = orderAlarmDate(value);
    final time = orderAlarmMinutes(value);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AlertDateField(
          day,
          fixed,
          (date) => change(setOrderClock(date, time)),
          title: title,
        ),
        if (validDay(fixed))
          ListTile(
            key: const ValueKey('order-alarm-clock'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: const Icon(Icons.schedule_outlined),
            title: Text(tr('提醒时间')),
            subtitle: Text(time == null ? tr('跟随提醒设置') : clockText(time)),
            onTap: () => pick(context),
            trailing: time == null
                ? null
                : IconButton(
                    key: const ValueKey('order-alarm-reset'),
                    tooltip: tr('跟随提醒设置'),
                    icon: const Icon(Icons.restore),
                    onPressed: () => change(fixed),
                  ),
          ),
      ],
    );
  }
}
