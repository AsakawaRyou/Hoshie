import 'package:sqflite/sqflite.dart';

// Times are ordered, oldest first. A slot must satisfy BOTH sliding windows.
int cloudWaitMs(
  List<int> starts,
  int now, {
  CloudRate rate = const CloudRate(),
}) {
  if (!rate.valid) {
    throw ArgumentError('Invalid cloud rate');
  }
  if (!rate.enabled) {
    return 0;
  }
  var wait = 0;
  void window(int count, int span) {
    if (starts.length < count) {
      return;
    }
    final remaining = starts[starts.length - count] + span - now;
    if (remaining > wait) {
      wait = remaining;
    }
  }

  window(rate.one, 1000);
  window(rate.ten, 10000);
  return wait;
}

// Workmanager and the UI can run in different Dart engines. Independent
// connections to one local DB serialize reservations via SQLite write locks.
// No cloud credentials, file paths or user data are recorded here.
Future<Database>? _opening;
Future<Database> _openBudget() async {
  final dir = await getDatabasesPath();
  return openDatabase(
    '$dir/hoshie-request-budget.db',
    singleInstance: false,
    onConfigure: (db) async {
      await db.rawQuery('PRAGMA busy_timeout = 5000');
    },
    onOpen: (db) async {
      await db.execute(
        'CREATE TABLE IF NOT EXISTS starts (ms INTEGER NOT NULL)',
      );
      await db.execute(
        'CREATE TABLE IF NOT EXISTS sync_rate (id INTEGER PRIMARY KEY CHECK(id=1), enabled INTEGER NOT NULL CHECK(enabled IN (0,1)), short_limit INTEGER NOT NULL CHECK(short_limit BETWEEN 1 AND 30), long_limit INTEGER NOT NULL CHECK(long_limit BETWEEN 1 AND 250))',
      );
      // Older installations already have sync_rate. Serialize migration with
      // the background worker and preserve the user's rate limits.
      await db.transaction((txn) async {
        final columns = await txn.rawQuery('PRAGMA table_info(sync_rate)');
        if (!columns.any((column) => column['name'] == 'allow_http')) {
          await txn.execute(
            'ALTER TABLE sync_rate ADD COLUMN allow_http INTEGER NOT NULL '
            'DEFAULT 0 CHECK(allow_http IN (0,1))',
          );
        }
      }, exclusive: true);
    },
  );
}

class CloudRate {
  final bool enabled;
  final bool allowHttp;
  final int one, ten;
  const CloudRate({
    this.enabled = true,
    this.one = 10,
    this.ten = 90,
    this.allowHttp = false,
  });
  bool get valid => one >= 1 && one <= 30 && ten >= 1 && ten <= 250;
  static CloudRate fromRow(Map<String, Object?>? row) {
    if (row == null) {
      return const CloudRate();
    }
    final flag = row['enabled'], a = row['short_limit'], b = row['long_limit'];
    if (flag is! int || (flag != 0 && flag != 1) || a is! int || b is! int) {
      return const CloudRate();
    }
    final value = CloudRate(
      enabled: flag == 1,
      one: a,
      ten: b,
      allowHttp: row['allow_http'] == 1,
    );
    return value.valid ? value : const CloudRate();
  }
}

Future<Database> _budgetDb() async {
  try {
    return await (_opening ??= _openBudget());
  } catch (_) {
    _opening = null;
    rethrow;
  }
}

Future<CloudRate> _readRate(DatabaseExecutor db) async {
  final rows = await db.query('sync_rate', where: 'id=1', limit: 1);
  return CloudRate.fromRow(rows.isEmpty ? null : rows.single);
}

Future<CloudRate> loadCloudRate() async => _readRate(await _budgetDb());
Future<void> saveCloudRate(CloudRate rate) async {
  if (!rate.valid) {
    throw ArgumentError('Invalid cloud rate');
  }
  final db = await _budgetDb();
  await db.insert('sync_rate', {
    'id': 1,
    'enabled': rate.enabled ? 1 : 0,
    'short_limit': rate.one,
    'long_limit': rate.ten,
    'allow_http': rate.allowHttp ? 1 : 0,
  }, conflictAlgorithm: ConflictAlgorithm.replace);
}

Future<void> reserveCloudRequest({void Function()? checkCancelled}) async {
  final db = await _budgetDb();
  while (true) {
    checkCancelled?.call();
    final delay = await db.transaction<int>((txn) async {
      final rate = await _readRate(txn);
      if (!rate.enabled) {
        return 0;
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      final rows = await txn.rawQuery('SELECT ms FROM starts ORDER BY ms');
      final times = rows.map((row) => row['ms'] as int).toList();
      // Recover from a device clock set backwards without waiting hours.
      if (times.isNotEmpty && times.last > now) {
        await txn.rawUpdate('UPDATE starts SET ms=ms-?', [times.last - now]);
        return 1;
      }
      final wait = cloudWaitMs(times, now, rate: rate);
      if (wait > 0) {
        return wait;
      }
      await txn.delete('starts', where: 'ms <= ?', whereArgs: [now - 10000]);
      await txn.insert('starts', {'ms': now});
      return 0;
    }, exclusive: true);
    if (delay == 0) {
      return;
    }
    // Never hold a database transaction while waiting.
    await Future<void>.delayed(
      Duration(milliseconds: delay > 500 ? 500 : delay + 5),
    );
  }
}
