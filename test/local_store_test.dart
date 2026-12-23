import 'package:flutter_test/flutter_test.dart';
import 'package:hoshie/store.dart';
import 'package:hoshie/main.dart' show backupTables;

void main() {
  test('local sync state stays out of ZIP backups', () {
    expect(backupTables, isNot(contains('local_changes')));
    expect(backupTables, isNot(contains('local_dataset')));
    final statements = localStoreMigration().toList();
    expect(statements, isNot(contains(startsWith('DELETE FROM'))));
    expect(statements.join(' '), isNot(contains('fx_cache')));
    final reset = datasetStatements(true).toList();
    expect(reset.first, 'DELETE FROM local_changes');
    expect(reset[2], contains('randomblob(16)'));
    expect(reset[2], endsWith(',1)'));
  });

  test('all local triggers have distinct names and cover order details', () {
    final triggers = localStoreMigration()
        .where((sql) => sql.startsWith('CREATE TRIGGER'))
        .toList();
    expect(triggers.length, 45);
    expect(
      triggers.map((sql) => sql.split(' ')[2]).toSet().length,
      triggers.length,
    );
    for (final table in [
      'payments',
      'refunds',
      'milestones',
      'resources',
      'order_tags',
      'order_characters',
    ]) {
      final details = triggers
          .where((s) => s.contains(' ON $table BEGIN'))
          .toList();
      expect(details.length, 3);
      for (final sql in details) {
        expect(sql, contains("entity='orders'"));
        expect(sql, contains('revision=revision+1'));
      }
    }
  });
}
