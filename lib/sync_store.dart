part of 'store.dart';

// Local state only. No remote IDs, account credentials or transport decisions.
// Revisions are per entity, not wall-clock timestamps or a global cursor.
const _entities = [
  'orders',
  'characters',
  'artists',
  'options',
  'artist_events',
];
const _details = [
  'payments',
  'refunds',
  'resources',
  'milestones',
  'order_characters',
  'order_tags',
];
const _indexes = {
  'orders': 'artist',
  'payments': 'orderId',
  'refunds': 'orderId',
  'resources': 'orderId',
  'milestones': 'orderId',
  'order_characters': 'characterId',
  'order_tags': 'tagId',
  'artist_events': 'artistId',
};
const _schema = [
  '''CREATE TABLE local_dataset(
    id INTEGER PRIMARY KEY CHECK(id=1),
    generation TEXT NOT NULL,
    restored INTEGER NOT NULL CHECK(restored IN (0,1)))''',
  '''CREATE TABLE local_changes(
    uid TEXT PRIMARY KEY NOT NULL,
    entity TEXT NOT NULL,
    localId INTEGER,
    revision INTEGER NOT NULL DEFAULT 1 CHECK(revision>0),
    dirty INTEGER NOT NULL DEFAULT 1 CHECK(dirty IN (0,1)),
    changedAt INTEGER NOT NULL DEFAULT (CAST(strftime('%s','now') AS INTEGER)),
    deletedAt INTEGER,
    UNIQUE(entity,localId),
    CHECK((localId IS NULL) = (deletedAt IS NOT NULL)))''',
  '''CREATE INDEX ix_pending_changes ON local_changes(entity,changedAt) WHERE dirty=1''',
];
const _nowSql = "CAST(strftime('%s','now') AS INTEGER)";
const _uidSql = 'lower(hex(randomblob(16)))';

String _touch(String entity, String condition) =>
    '''UPDATE local_changes SET revision=revision+1,dirty=1,changedAt=$_nowSql
       WHERE entity='$entity' AND $condition;''';

// The same statements are used by the migration and the SQL regression test.
Iterable<String> localStoreMigration() sync* {
  yield* _schema;
  for (final entry in _indexes.entries) {
    final table = entry.key;
    final column = entry.value;
    yield 'CREATE INDEX ix_${table}_$column ON $table($column)';
  }
  yield* datasetStatements(false);
  for (final table in _entities) {
    yield '''CREATE TRIGGER lc_${table}_insert AFTER INSERT ON $table BEGIN
      INSERT INTO local_changes(uid,entity,localId) VALUES($_uidSql,'$table',NEW.id);
    END''';
    final update = _touch(table, 'localId=NEW.id');
    yield '''CREATE TRIGGER lc_${table}_update AFTER UPDATE ON $table BEGIN
      $update
    END''';
    // Detach the old key so SQLite can reuse an integer ID without reviving it.
    yield '''CREATE TRIGGER lc_${table}_delete AFTER DELETE ON $table BEGIN
      UPDATE local_changes SET revision=revision+1,dirty=1,localId=NULL,
        deletedAt=$_nowSql,changedAt=$_nowSql
        WHERE entity='$table' AND localId=OLD.id;
    END''';
  }
  for (final table in _details) {
    for (final op in ['INSERT', 'UPDATE', 'DELETE']) {
      final condition = op == 'UPDATE'
          ? 'localId IN (OLD.orderId,NEW.orderId)'
          : op == 'INSERT'
          ? 'localId=NEW.orderId'
          : 'localId=OLD.orderId';
      final update = _touch('orders', condition);
      yield '''CREATE TRIGGER lc_${table}_$op AFTER $op ON $table BEGIN
        $update
      END''';
    }
  }
  // These tables are rewritten with REPLACE or delete + insert. Track their
  // logical contents, never row IDs. Device settings and FX cache stay local.
  for (final table in ['currencies', 'currency_order', 'prefs', 'profile']) {
    final group = table == 'profile' ? 'profile' : 'preferences';
    final update = _touch(group, 'localId=1');
    for (final op in ['INSERT', 'UPDATE', 'DELETE']) {
      yield '''CREATE TRIGGER lc_${table}_$op AFTER $op ON $table BEGIN
        $update
      END''';
    }
  }
}

// A ZIP has no cross-device identities. Treat restoration as a new local
// dataset requiring reconciliation, never as a batch of remote deletions.
Iterable<String> datasetStatements(bool restored) sync* {
  if (restored) {
    yield 'DELETE FROM local_changes';
    yield 'DELETE FROM local_dataset';
  }
  final flag = restored ? 1 : 0;
  yield 'INSERT INTO local_dataset(id,generation,restored) VALUES(1,$_uidSql,$flag)';
  for (final group in ['profile', 'preferences']) {
    yield "INSERT INTO local_changes(uid,entity,localId) VALUES($_uidSql,'$group',1)";
  }
  for (final table in _entities) {
    yield "INSERT INTO local_changes(uid,entity,localId) SELECT $_uidSql,'$table',id FROM $table";
  }
}

Future<void> installLocalStore(DatabaseExecutor db) async {
  for (final sql in localStoreMigration()) {
    await db.execute(sql);
  }
}

Future<void> resetAfterZipRestore(DatabaseExecutor db) async {
  for (final sql in datasetStatements(true)) {
    await db.execute(sql);
  }
}
