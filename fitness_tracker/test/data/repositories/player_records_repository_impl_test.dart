import 'package:fitness_tracker/core/errors/sync_exceptions.dart';
import 'package:fitness_tracker/core/errors/sync_failures.dart';
import 'package:fitness_tracker/data/datasources/remote/player_records_remote_datasource.dart';
import 'package:fitness_tracker/data/datasources/remote/supabase_player_records_remote_datasource.dart';
import 'package:fitness_tracker/data/repositories/player_records_repository_impl.dart';
import 'package:fitness_tracker/domain/entities/personal_record.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockRemote extends Mock implements PlayerRecordsRemoteDataSource {}

void main() {
  late _MockRemote remote;
  late PlayerRecordsRepositoryImpl sut;

  setUp(() {
    remote = _MockRemote();
    sut = PlayerRecordsRepositoryImpl(remoteDataSource: remote);
  });

  test('returns the player records from the server', () async {
    final PersonalRecord squat = PersonalRecord(
      exerciseName: 'Squat',
      weightKg: 140,
      reps: 3,
      performedAt: DateTime(2026, 12, 3),
    );
    when(
      () => remote.fetchFor('user-2'),
    ).thenAnswer((_) async => <PersonalRecord>[squat]);

    final result = await sut.fetchFor('user-2');

    expect(result.getOrElse(() => const <PersonalRecord>[]), <PersonalRecord>[
      squat,
    ]);
  });

  test('offline becomes a network failure', () async {
    when(
      () => remote.fetchFor('user-2'),
    ).thenThrow(const NetworkSyncException('no route'));

    final result = await sut.fetchFor('user-2');

    expect(result.fold((f) => f, (_) => null), isA<NetworkSyncFailure>());
  });

  test('reads a server row, whole-number weight included', () {
    final PersonalRecord record = personalRecordFromRow(<String, dynamic>{
      'exercise_name': 'Bench Press',
      'weight': 100,
      'reps': 5,
      'performed_at': '2026-12-02T00:00:00+00:00',
    });

    expect(record.exerciseName, 'Bench Press');
    expect(record.weightKg, 100.0);
    expect(record.reps, 5);
    expect(
      record.performedAt.isAtSameMomentAs(DateTime.utc(2026, 12, 2)),
      isTrue,
    );
  });
}
