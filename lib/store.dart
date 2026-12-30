import 'package:sqflite/sqflite.dart';
part 'sync_store.dart';

const stages = ['计划中', '已排单', '草稿', '线稿', '上色', '待确认', '已完成', '已取消'];
typedef RowData = Map<String, Object?>;

String money(int cents) =>
    '¥${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';
int? cents(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return 0;
  if (!RegExp(r'^\d{1,9}(\.\d{1,2})?$').hasMatch(s)) return null;
  final parts = s.split('.');
  return int.parse(parts.first) * 100 +
      (parts.length == 1 ? 0 : int.parse(parts.last.padRight(2, '0')));
}

const addOrderedOn =
    "ALTER TABLE orders ADD COLUMN orderedOn TEXT NOT NULL DEFAULT ''";
const createUnitOrder =
    'CREATE TABLE currency_order(code TEXT PRIMARY KEY NOT NULL,rank INTEGER UNIQUE NOT NULL)';
Future<void> addOrderPreferences(Database db) async {
  await db.execute(addOrderedOn);
  await db.execute(createUnitOrder);
}

const exchangeDefaults = <String, Object>{
  'exchangeRate': '',
  'rateUpdatedAt': '',
  'rateSource': '',
  'manualAmount': 0,
};
Future<void> addExchange(Database db) async {
  for (final table in ['payments', 'refunds']) {
    for (final key in exchangeDefaults.keys) {
      final spec = key == 'manualAmount'
          ? 'INTEGER NOT NULL DEFAULT 0'
          : "TEXT NOT NULL DEFAULT ''";
      await db.execute('ALTER TABLE $table ADD COLUMN $key $spec');
    }
  }
  await db.execute(
    'CREATE TABLE fx_cache(base TEXT PRIMARY KEY, fetched INTEGER NOT NULL, payload TEXT NOT NULL)',
  );
}

bool autoExchange = true;
const exchangeIntervals = [1, 3, 6, 12, 24, 0];
int exchangeHours = 6;
Future<Database> openStore({String? testPath}) async {
  return openDatabase(
    testPath ?? '${await getDatabasesPath()}/hoshie.db',
    version: 17,
    onUpgrade: (db, old, next) async {
      if (old < 2) {
        await extend(db);
      } else if (old == 2) {
        await updatePlatforms(db);
      }
      if (old < 4) {
        await db.execute(addSchedule);
      }
      if (old < 5) {
        await db.execute(createProfile);
      }
      if (old < 6) {
        await db.execute(createArtists);
        await db.execute(seedArtists);
      }
      if (old < 7) {
        await db.execute(createLinks);
        await db.execute(migrateLinks);
        await db.execute('UPDATE orders SET characterId=NULL');
      }
      if (old < 8) {
        await createFinance(db);
      }
      if (old < 9) {
        await addOrderPreferences(db);
      }
      if (old < 10) {
        await db.execute(addArtistContact);
      }
      if (old < 11) {
        await db.execute(addCompletion);
        for (final row in await db.query(
          'options',
          where: 'category=?',
          whereArgs: ['platform'],
        )) {
          final tint = updatedPlatformTint(row);
          if (tint != null) {
            await db.update(
              'options',
              {'tint': tint},
              where: 'id=?',
              whereArgs: [row['id']],
            );
          }
        }
      }
      if (old < 12) {
        await db.execute(createOrderTags);
      }
      if (old < 13) {
        await addJournal(db);
      }
      if (old < 14) {
        await addEvents(db);
      }
      if (old < 15) {
        await addExchange(db);
      }
      if (old < 16) {
        await installLocalStore(db);
      }
      if (old < 17) {
        await db.execute(addArtistAlias);
        await db.execute(addArtistNote);
        // Publish both new fields in the same artist update.
        await db.execute(_touch('artists', 'localId IS NOT NULL'));
      }
    },
    onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
    onCreate: (db, version) async {
      await db.execute(
        'CREATE TABLE characters(id INTEGER PRIMARY KEY, name TEXT UNIQUE NOT NULL)',
      );
      await db.execute('''CREATE TABLE orders(
        id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL, artist TEXT NOT NULL,
        characterId INTEGER REFERENCES characters(id), stage TEXT NOT NULL,
        due TEXT NOT NULL, completedOn TEXT NOT NULL DEFAULT '', price INTEGER NOT NULL, paid INTEGER NOT NULL,
        note TEXT NOT NULL, photo TEXT NOT NULL)''');
      await db.execute(
        'CREATE TABLE settings(key TEXT PRIMARY KEY, value INTEGER NOT NULL)',
      );
      await extend(db);
      await db.execute(addSchedule);
      await db.execute(createProfile);
      await db.execute(createArtists);
      await db.execute(createLinks);
      await createFinance(db);
      await addOrderPreferences(db);
      await db.execute(addArtistContact);
      await db.execute(addArtistAlias);
      await db.execute(addArtistNote);
      await db.execute(createOrderTags);
      await addJournal(db);
      await addEvents(db);
      await addExchange(db);
      await installLocalStore(db);
    },
  );
}

const createOrderTags = '''CREATE TABLE order_tags(
  orderId INTEGER NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
  tagId INTEGER NOT NULL REFERENCES options(id) ON DELETE CASCADE,
  PRIMARY KEY(orderId,tagId))''';
Set<int> orderTagIds(RowData row) =>
    row['tagIds'] as Set<int>? ?? const <int>{};
Iterable<RowData> orderTags(RowData row) =>
    options('tag').where((tag) => orderTagIds(row).contains(tag['id']));

const createLinks = '''CREATE TABLE order_characters(
  orderId INTEGER NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
  characterId INTEGER NOT NULL REFERENCES characters(id) ON DELETE CASCADE,
  PRIMARY KEY(orderId,characterId))''';
const migrateLinks = '''INSERT INTO order_characters(orderId,characterId)
  SELECT id,characterId FROM orders WHERE characterId IS NOT NULL''';

Set<int> characterIds(RowData row) =>
    row['characterIds'] as Set<int>? ?? const <int>{};
Future<List<RowData>> readOrders(Database db, {String? artist}) =>
    db.transaction((t) async {
      final where = artist == null ? '' : 'WHERE artist=?';
      final args = artist == null ? null : <Object?>[artist];
      final linked = artist == null
          ? ''
          : 'WHERE l.orderId IN (SELECT id FROM orders WHERE artist=?)';
      final rows = await t.rawQuery(
        "SELECT * FROM orders $where ORDER BY due='',due,id DESC",
        args,
      );
      final links = await t.rawQuery(
        '''SELECT l.orderId,l.characterId,c.name FROM order_characters l
    JOIN characters c ON c.id=l.characterId $linked ORDER BY c.name COLLATE NOCASE,c.id''',
        args,
      );
      final names = <int, Map<int, String>>{};
      for (final link in links) {
        final group = names.putIfAbsent(
          link['orderId'] as int,
          () => <int, String>{},
        );
        group[link['characterId'] as int] = link['name'] as String;
      }
      final tagIds = <int, Set<int>>{};
      final tagLinks = await t.query(
        'order_tags',
        where: artist == null
            ? null
            : 'orderId IN (SELECT id FROM orders WHERE artist=?)',
        whereArgs: args,
      );
      for (final link in tagLinks) {
        tagIds
            .putIfAbsent(link['orderId'] as int, () => <int>{})
            .add(link['tagId'] as int);
      }
      final payments = <int, List<RowData>>{};
      final paymentRows = await t.query(
        'payments',
        where: artist == null
            ? null
            : 'orderId IN (SELECT id FROM orders WHERE artist=?)',
        whereArgs: args,
        orderBy: 'id',
      );
      for (final entry in paymentRows) {
        payments
            .putIfAbsent(entry['orderId'] as int, () => <RowData>[])
            .add(entry);
      }
      final extra = <int, Map<String, List<RowData>>>{};
      for (final table in journalTables) {
        final records = await t.query(
          table,
          where: artist == null
              ? null
              : 'orderId IN (SELECT id FROM orders WHERE artist=?)',
          whereArgs: args,
          orderBy: 'id',
        );
        for (final r in records) {
          final map = extra.putIfAbsent(
            r['orderId'] as int,
            () => <String, List<RowData>>{},
          );
          map.putIfAbsent(table, () => <RowData>[]).add(r);
        }
      }
      return rows.map<RowData>((row) {
        final group = names[row['id']] ?? <int, String>{};
        return {
          ...row,
          ...?extra[row['id']],
          'tagIds': tagIds[row['id']] ?? <int>{},
          'payments': payments[row['id']] ?? <RowData>[],
          'characterIds': group.keys.toSet(),
          'oc': group.isEmpty ? null : group.values.join(' · '),
        };
      }).toList();
    });

List<RowData> byDate(
  Iterable<RowData> rows,
  bool newest, {
  bool ordered = false,
}) {
  final result = rows.toList();
  result.sort((a, b) {
    final key = ordered ? 'orderedOn' : 'due';
    final x = a[key] as String? ?? '', y = b[key] as String? ?? '';
    if (x.isEmpty != y.isEmpty) {
      return x.isEmpty ? 1 : -1;
    }
    final date = x.compareTo(y);
    final cmp = date == 0 ? (a['id'] as int).compareTo(b['id'] as int) : date;
    return newest ? -cmp : cmp;
  });
  return result;
}

const defaultSeed = 0xff45668b;
const builtinUnits = {
  'CNY': '人民币',
  'JPY': '日元',
  'USD': '美元',
  'EUR': '欧元',
  'HKD': '港币',
  'TWD': '新台币',
  'GBP': '英镑',
  'KRW': '韩元',
  'SGD': '新加坡元',
  'AUD': '澳元',
};
final units = <String, String>{...builtinUnits};
bool hasUnitOrder = false;
List<String> orderedCodes(Iterable<String> input) {
  final codes = input.toSet();
  if (hasUnitOrder) {
    return [
      ...units.keys.where(codes.contains),
      ...codes.where((code) => !units.containsKey(code)),
    ];
  }
  final result = codes.toList()..sort();
  if (result.remove(unit)) {
    result.insert(0, unit);
  }
  return result;
}

Future<void> loadUnits(Database db) async {
  final custom = await db.query('currencies', orderBy: 'code');
  final saved = await db.query('currency_order', orderBy: 'rank');
  final all = {
    ...builtinUnits,
    for (final row in custom) (row['code'] as String): row['name'] as String,
  };
  hasUnitOrder = saved.isNotEmpty;
  units.clear();
  for (final row in saved) {
    final code = row['code'] as String;
    if (all.containsKey(code)) {
      units[code] = all.remove(code)!;
    }
  }
  units.addAll(all);
}

const platforms = {
  '米画师': 0xfffe6c78,
  '画加': 0xff08bfd3,
  'Skeb': 0xff30b195,
  'pixiv Requests': 0xff0096fa,
  'VGen': 0xffc2f755,
  '哔哩哔哩工房': 0xfffb7299,
  '私下约稿': 0xff84909c,
};
int? updatedPlatformTint(RowData row) {
  if (row['category'] != 'platform') {
    return null;
  }
  const previous = {
    '米画师': 0xffe86c45,
    '画加': 0xff6a67e9,
    'Skeb': 0xff20b79d,
    'VGen': 0xff8bbc49,
  };
  const ids = {
    '米画师': [9],
    '画加': [10],
    'Skeb': [11, 12],
    'VGen': [13, 14],
  };
  final name = row['name'];
  if (ids[name]?.contains(row['id']) != true || previous[name] != row['tint']) {
    return null;
  }
  return platforms[name];
}

const classes = ['计划中', '进行中', '已完成', '已取消'];
const rights = ['买断', '商用', '非商用', '自定义备注'];

Future<void> extend(Database db) async {
  for (final sql in [
    'ALTER TABLE characters ADD COLUMN tint INTEGER NOT NULL DEFAULT 4282738315',
    "ALTER TABLE characters ADD COLUMN avatar TEXT NOT NULL DEFAULT ''",
    "ALTER TABLE orders ADD COLUMN currency TEXT NOT NULL DEFAULT 'CNY'",
    "ALTER TABLE orders ADD COLUMN base TEXT NOT NULL DEFAULT 'CNY'",
    'ALTER TABLE orders ADD COLUMN actual INTEGER NOT NULL DEFAULT 0',
    "ALTER TABLE orders ADD COLUMN platform TEXT NOT NULL DEFAULT ''",
    "ALTER TABLE orders ADD COLUMN license TEXT NOT NULL DEFAULT '未设置'",
    "ALTER TABLE orders ADD COLUMN terms TEXT NOT NULL DEFAULT ''",
    'UPDATE orders SET actual=paid',
    'CREATE TABLE prefs(id INTEGER PRIMARY KEY, unit TEXT NOT NULL, seed INTEGER NOT NULL)',
    'CREATE TABLE options(id INTEGER PRIMARY KEY AUTOINCREMENT, category TEXT NOT NULL, name TEXT NOT NULL, kind TEXT, tint INTEGER, rank INTEGER NOT NULL, UNIQUE(category,name))',
  ]) {
    await db.execute(sql);
  }
  int i = 0;
  for (final s in stages) {
    await db.insert('options', {
      'category': 'stage',
      'name': s,
      'rank': i++,
      'kind': classes.contains(s) ? s : '进行中',
    });
  }
  for (final e in platforms.entries) {
    await db.insert('options', {
      'category': 'platform',
      'name': e.key,
      'rank': i++,
      'tint': e.value,
    });
  }
}

String unit = 'CNY';
int seed = defaultSeed;
bool monochrome = false;
bool initialized = false;
List<RowData> choices = [];
Future<void> loadConfig(Database db) async {
  await loadUnits(db);
  final style = await db.query(
    'settings',
    where: 'key=?',
    whereArgs: ['monochrome'],
  );
  monochrome = style.isNotEmpty && style.first['value'] == 1;
  final fx = await db.query(
    'settings',
    where: 'key=?',
    whereArgs: ['autoExchange'],
  );
  autoExchange = fx.isEmpty || fx.first['value'] == 1;
  final interval = await db.query(
    'settings',
    where: 'key=?',
    whereArgs: ['exchangeHours'],
  );
  final hours = interval.isEmpty ? null : interval.first['value'];
  exchangeHours = exchangeIntervals.contains(hours) ? hours as int : 6;
  final profile = await db.query('profile', where: 'id=1');
  nickname = profile.isEmpty ? '' : profile.first['nickname'] as String;
  personalImage = profile.isEmpty ? '' : profile.first['avatar'] as String;
  final rows = await db.query('prefs');
  initialized = rows.isNotEmpty;
  if (initialized) {
    unit = rows.first['unit'] as String;
    seed = rows.first['seed'] as int;
  }
  choices = await db.query('options', orderBy: 'rank,id');
}

List<RowData> options(String group) =>
    choices.where((o) => o['category'] == group).toList();
String kind(RowData o) =>
    options('stage').firstWhere(
          (s) => s['name'] == o['stage'],
          orElse: () => {'kind': '进行中'},
        )['kind']
        as String;
String decimal(int n) => (n < 0 ? '-' : '') + money(n.abs()).substring(1);
String amount(Object? code, int n) => '$code ${decimal(n)}';
Map<String, int> currencyTotals(
  Iterable<RowData> rows, {
  bool pending = false,
}) {
  final sums = <String, int>{};
  for (final o in rows) {
    if (pending && kind(o) == '已取消') {
      continue;
    }
    final code = o[pending ? 'currency' : 'base'] as String;
    final value = pending ? unpaidAmount(o) : o['actual'] as int;
    if (value != 0) {
      sums[code] = (sums[code] ?? 0) + value;
    }
  }
  return sums;
}

String totals(Iterable<RowData> rows, {bool pending = false}) {
  final sums = currencyTotals(rows, pending: pending);
  if (sums.isEmpty) {
    return amount(unit, 0);
  }
  final codes = hasUnitOrder ? orderedCodes(sums.keys) : sums.keys;
  return codes.map((code) => amount(code, sums[code]!)).join('  ·  ');
}

// v2 seeded eight stages before platform IDs 9–19. Keep user-created entries.
Future<void> updatePlatforms(Database db) async {
  await db.execute('''DELETE FROM options WHERE category='platform'
AND ((id=11 AND name='约稿猫' AND tint=4292575896)
  OR (id=15 AND name='Artistree' AND tint=4283603311)
  OR (id=16 AND name='X' AND tint=4284966759)
  OR (id=17 AND name='微博' AND tint=4293749058))
AND NOT EXISTS (SELECT 1 FROM orders WHERE platform=options.name)''');
  final renamed = await db.rawUpdate(
    '''UPDATE options SET name='哔哩哔哩工房'
WHERE id=18 AND category='platform' AND name='哔哩哔哩'
AND NOT EXISTS (SELECT 1 FROM options WHERE category='platform' AND name='哔哩哔哩工房')''',
  );
  if (renamed == 1) {
    await db.rawUpdate('UPDATE orders SET platform = ? WHERE platform = ?', [
      '哔哩哔哩工房',
      '哔哩哔哩',
    ]);
  }
}

const addCompletion =
    "ALTER TABLE orders ADD COLUMN completedOn TEXT NOT NULL DEFAULT ''";
const addSchedule =
    "ALTER TABLE orders ADD COLUMN scheduled TEXT NOT NULL DEFAULT ''";

bool isBooked(RowData order) =>
    order['stage'] == '已排单' ||
    options('stage').any(
      (s) => s['id'] == 2 && s['name'] == order['stage'] && s['kind'] == '进行中',
    );

List<RowData> scheduledOrders(Iterable<RowData> rows) {
  final result = rows
      .where(
        (o) =>
            isBooked(o) &&
            kind(o) == '进行中' &&
            (o['scheduled'] as String? ?? '').isNotEmpty,
      )
      .toList();
  result.sort(
    (a, b) => (a['scheduled'] as String).compareTo(b['scheduled'] as String),
  );
  return result;
}

const createProfile =
    "CREATE TABLE profile(id INTEGER PRIMARY KEY CHECK(id=1),nickname TEXT NOT NULL DEFAULT '',avatar TEXT NOT NULL DEFAULT '')";
String nickname = '';
String personalImage = '';

const addArtistAlias =
    "ALTER TABLE artists ADD COLUMN alias TEXT NOT NULL DEFAULT ''";
const addArtistNote =
    "ALTER TABLE artists ADD COLUMN note TEXT NOT NULL DEFAULT ''";
const addArtistContact =
    "ALTER TABLE artists ADD COLUMN contact TEXT NOT NULL DEFAULT ''";
const createArtists =
    "CREATE TABLE artists(id INTEGER PRIMARY KEY AUTOINCREMENT,name TEXT NOT NULL UNIQUE,url TEXT NOT NULL DEFAULT '')";
const seedArtists =
    "INSERT OR IGNORE INTO artists(name) SELECT DISTINCT artist FROM orders WHERE trim(artist) <> ''";

const createPayments = '''CREATE TABLE payments(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  orderId INTEGER NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
  paid INTEGER NOT NULL CHECK(paid>0), actual INTEGER NOT NULL CHECK(actual>0),
  paidOn TEXT NOT NULL)''';
const createCurrencies =
    'CREATE TABLE currencies(code TEXT PRIMARY KEY NOT NULL,name TEXT NOT NULL)';
const migratePayments = """INSERT INTO payments(orderId,paid,actual,paidOn)
  SELECT id,paid,actual,'' FROM orders WHERE paid>0""";
const usedCodes =
    'SELECT unit AS code FROM prefs UNION SELECT currency FROM orders UNION SELECT base FROM orders';
bool validCode(String code) => RegExp(r'^[A-Z]{3}$').hasMatch(code);
Future<void> createFinance(Database db) async {
  await db.execute(createPayments);
  await db.execute(createCurrencies);
  await db.execute(migratePayments);
  for (final r in await db.rawQuery(usedCodes)) {
    final code = r['code'] as String;
    if (!builtinUnits.containsKey(code)) {
      await db.insert('currencies', {'code': code, 'name': code});
    }
  }
  await db.delete('settings', where: 'key=?', whereArgs: ['galleryNewest']);
}

List<RowData> installments(RowData o) =>
    o['payments'] as List<RowData>? ?? const <RowData>[];
String dateKey(DateTime d) => d.toIso8601String().substring(0, 10);
String periodTotal(
  Iterable<RowData> orders,
  DateTime now, {
  required bool monthly,
}) => totals(periodPayments(orders, now, monthly: monthly));

Iterable<({String date, String base, int actual})> paymentEntries(
  Iterable<RowData> orders,
) sync* {
  for (final order in orders) {
    for (final refund in [false, true]) {
      final entries = refund ? recordsOf(order, 'refunds') : installments(order);
      for (final entry in entries) {
        final date = entry['paidOn'] as String;
        if (date.isEmpty) continue;
        yield (
          date: date,
          base: order['base'] as String,
          actual: (refund ? -1 : 1) * (entry['actual'] as int),
        );
      }
    }
  }
}

List<RowData> periodPayments(
  Iterable<RowData> orders,
  DateTime now, {
  required bool monthly,
}) {
  final prefix = dateKey(now).substring(0, monthly ? 7 : 4);
  return [
    for (final entry in paymentEntries(orders))
      if (entry.date.startsWith(prefix))
        <String, Object?>{'base': entry.base, 'actual': entry.actual},
  ];
}

const journalTables = ['refunds', 'milestones', 'resources'];
const journalSql = [
  '''CREATE TABLE refunds(id INTEGER PRIMARY KEY AUTOINCREMENT,
    orderId INTEGER NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
    paid INTEGER NOT NULL CHECK(paid>0), actual INTEGER NOT NULL CHECK(actual>0), paidOn TEXT NOT NULL)''',
  '''CREATE TABLE milestones(id INTEGER PRIMARY KEY AUTOINCREMENT,
    orderId INTEGER NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
    day TEXT NOT NULL,stage TEXT NOT NULL,note TEXT NOT NULL)''',
  '''CREATE TABLE resources(id INTEGER PRIMARY KEY AUTOINCREMENT,
    orderId INTEGER NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
    name TEXT NOT NULL,url TEXT NOT NULL)''',
];
Future<void> addJournal(Database db) async {
  for (final sql in journalSql) {
    await db.execute(sql);
  }
}

List<RowData> recordsOf(RowData o, String key) =>
    o[key] as List<RowData>? ?? const <RowData>[];
int sumField(Iterable<RowData> rows, String key) =>
    rows.fold<int>(0, (n, r) => n + (r[key] as int));
bool validDay(Object? value) {
  if (value is! String) {
    return false;
  }
  final d = DateTime.tryParse(value);
  return d != null && d.year >= 1900 && d.year <= 2200 && dateKey(d) == value;
}

bool validRefunds(int paid, int actual, List<RowData> rows) =>
    rows.every((r) => (r['paid'] as int) > 0 && (r['actual'] as int) > 0) &&
    sumField(rows, 'paid') <= paid &&
    sumField(rows, 'actual') <= actual;
const payStates = ['未付款', '部分付款', '已付清', '已退款', '部分退款'];
String payState(RowData o) {
  final paid = o['paid'] as int? ?? 0;
  final returned = sumField(recordsOf(o, 'refunds'), 'paid');
  if (returned > 0) {
    return returned >= paid ? '已退款' : '部分退款';
  }
  if (o['price'] == 0) {
    return '已付清';
  }
  if (paid == 0) {
    return '未付款';
  }
  return paid >= (o['price'] as int) ? '已付清' : '部分付款';
}

int unpaidAmount(RowData o) {
  if (kind(o) == '已取消' || payState(o) == '已退款') {
    return 0;
  }
  // A refund does not create a new debt.
  return (o['price'] as int) - (o['paid'] as int);
}

int completionDelay(RowData row) {
  if (!validDay(row['due']) || !validDay(row['completedOn'])) return 0;
  final due = DateTime.parse("${row['due']}T00:00:00Z");
  final done = DateTime.parse("${row['completedOn']}T00:00:00Z");
  final days = done.difference(due).inDays;
  return days > 0 ? days : 0;
}

int? daysLeft(RowData o, DateTime now) {
  if (kind(o) != '进行中' || !validDay(o['due'])) {
    return null;
  }
  final d = DateTime.parse(o['due'] as String);
  return DateTime.utc(
    d.year,
    d.month,
    d.day,
  ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
}

bool validSequence(List<RowData> paid, List<RowData> refunds) {
  if (refunds.isEmpty) {
    return true;
  }
  final dates = <String, int>{};
  for (final negative in [false, true]) {
    for (final r in (negative ? refunds : paid)) {
      final key = r['paidOn'] as String;
      dates[key] = (dates[key] ?? 0) + (negative ? -1 : 1) * (r['paid'] as int);
    }
  }
  int balance = 0;
  for (final key in (dates.keys.toList()..sort())) {
    balance += dates[key]!;
    if (balance < 0) {
      return false;
    }
  }
  return true;
}

const createArtistEvents = '''CREATE TABLE artist_events(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  artistId INTEGER NOT NULL REFERENCES artists(id) ON DELETE CASCADE,
  title TEXT NOT NULL, day TEXT NOT NULL, minutes INTEGER NOT NULL,
  alert TEXT NOT NULL, alertMinutes INTEGER NOT NULL, note TEXT NOT NULL)''';
Future<void> addEvents(Database db) async {
  await db.execute(createArtistEvents);
  await db.execute(
    "ALTER TABLE orders ADD COLUMN scheduledAlert TEXT NOT NULL DEFAULT ''",
  );
  await db.execute(
    "ALTER TABLE orders ADD COLUMN dueAlert TEXT NOT NULL DEFAULT ''",
  );
}

int grossBase(RowData item) =>
    (item['actual'] as int? ?? 0) +
    sumField(recordsOf(item, 'refunds'), 'actual');
String pairedAmount(RowData item, int paid, int actual) {
  final original = amount(item['currency'], paid);
  return item['currency'] == item['base']
      ? original
      : '$original(${amount(item['base'], actual)})';
}
