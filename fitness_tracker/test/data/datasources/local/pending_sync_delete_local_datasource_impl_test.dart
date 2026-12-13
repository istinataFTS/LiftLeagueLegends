import 'package:fitness_tracker/core/constants/database_tables.dart';
import 'package:fitness_tracker/core/enums/sync_entity_type.dart';
import 'package:fitness_tracker/data/datasources/local/database_helper.dart';
import 'package:fitness_tracker/data/datasources/local/pending_sync_delete_local_datasource_impl.dart';
import 'package:fitness_tracker/domain/entities/pending_sync_delete.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _MockDatabaseHelper extends Mock implements DatabaseHelper {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database database;
  late PendingSyncDeleteLocalDataSourceImpl dataSource;

  PendingSyncDelete operation(String id) => PendingSyncDelete(
    id: id,
    entityType: SyncEntityType.workoutSet,
    localEntityId: 'set-$id',
    createdAt: DateTime(2026, 12, 2),
  );

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;

    database = await databaseFactory.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          // Same shape as DatabaseHelper's pending_sync_deletes table.
          await db.execute('''
            CREATE TABLE ${DatabaseTables.pendingSyncDeletes} (
              ${DatabaseTables.pendingDeleteId} TEXT PRIMARY KEY,
              ${DatabaseTables.pendingDeleteEntityType} TEXT NOT NULL,
              ${DatabaseTables.pendingDeleteLocalEntityId} TEXT NOT NULL,
              ${DatabaseTables.pendingDeleteServerEntityId} TEXT,
              ${DatabaseTables.pendingDeleteCreatedAt} TEXT NOT NULL,
              ${DatabaseTables.pendingDeleteLastAttemptAt} TEXT,
              ${DatabaseTables.pendingDeleteErrorMessage} TEXT
            )
          ''');
        },
      ),
    );

    final _MockDatabaseHelper databaseHelper = _MockDatabaseHelper();
    when(() => databaseHelper.database).thenAnswer((_) async => database);

    dataSource = PendingSyncDeleteLocalDataSourceImpl(
      databaseHelper: databaseHelper,
    );
  });

  tearDown(() async {
    await database.close();
  });

  group('PendingSyncDeleteLocalDataSourceImpl.countAll', () {
    test('returns 0 for an empty queue', () async {
      expect(await dataSource.countAll(), 0);
    });

    test('counts every queued delete', () async {
      await dataSource.enqueue(operation('a'));
      await dataSource.enqueue(operation('b'));
      await dataSource.enqueue(operation('c'));

      expect(await dataSource.countAll(), 3);
    });

    test('is 0 again after clearAll', () async {
      await dataSource.enqueue(operation('a'));
      await dataSource.clearAll();

      expect(await dataSource.countAll(), 0);
    });
  });
}
