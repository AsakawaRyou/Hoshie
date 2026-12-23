import 'package:sqflite/sqflite.dart';

// Times are ordered, oldest first. A slot must satisfy BOTH sliding windows.
int cloudWaitMs(List<int> starts, int now) {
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

  window(10, 1000);
  window(90, 10000);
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
    },
  );
}

Future<void> reserveCloudRequest() async {
  final Database db;
  try {
    db = await (_opening ??= _openBudget());
  } catch (_) {
    _opening = null;
    rethrow;
  }
  while (true) {
    final delay = await db.transaction<int>((txn) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final rows = await txn.rawQuery('SELECT ms FROM starts ORDER BY ms');
      final times = rows.map((row) => row['ms'] as int).toList();
      // Recover from a device clock set backwards without waiting hours.
      if (times.isNotEmpty && times.last > now) {
        await txn.rawUpdate('UPDATE starts SET ms=ms-?', [times.last - now]);
        return 1;
      }
      final wait = cloudWaitMs(times, now);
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
    await Future<void>.delayed(Duration(milliseconds: delay + 5));
  }
}
