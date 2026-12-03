import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/enums/data_source_preference.dart';
import 'package:fitness_tracker/core/errors/failures.dart';
import 'package:fitness_tracker/domain/entities/workout_set.dart';
import 'package:fitness_tracker/domain/repositories/workout_set_repository.dart';
import 'package:fitness_tracker/domain/usecases/workout_sets/get_exercise_personal_record.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockWorkoutSetRepository extends Mock implements WorkoutSetRepository {}

void main() {
  late _MockWorkoutSetRepository repository;
  late GetExercisePersonalRecord usecase;

  WorkoutSet set({
    required String id,
    required double weight,
    required int reps,
  }) {
    return WorkoutSet(
      id: id,
      exerciseId: 'ex-1',
      reps: reps,
      weight: weight,
      intensity: 3,
      date: DateTime(2026, 1, 1),
      createdAt: DateTime(2026, 1, 1),
    );
  }

  void stubSets(Either<Failure, List<WorkoutSet>> result) {
    when(
      () => repository.getSetsByExerciseId(
        'ex-1',
        sourcePreference: DataSourcePreference.localOnly,
      ),
    ).thenAnswer((_) async => result);
  }

  setUp(() {
    repository = _MockWorkoutSetRepository();
    usecase = GetExercisePersonalRecord(repository);
  });

  test('returns null when no sets exist for exercise', () async {
    stubSets(const Right<Failure, List<WorkoutSet>>([]));

    final result = await usecase('ex-1');

    expect(result, const Right<Failure, WorkoutSet?>(null));
  });

  test('picks set with the heaviest weight', () async {
    stubSets(
      Right(<WorkoutSet>[
        set(id: 's1', weight: 80, reps: 10),
        set(id: 's2', weight: 100, reps: 5),
        set(id: 's3', weight: 90, reps: 12),
      ]),
    );

    final result = await usecase('ex-1');

    expect(result.getOrElse(() => null)?.id, 's2');
  });

  test('breaks weight tie by higher reps', () async {
    stubSets(
      Right(<WorkoutSet>[
        set(id: 's1', weight: 100, reps: 5),
        set(id: 's2', weight: 100, reps: 8),
        set(id: 's3', weight: 100, reps: 6),
      ]),
    );

    final result = await usecase('ex-1');

    expect(result.getOrElse(() => null)?.id, 's2');
  });

  test('propagates repository failure', () async {
    stubSets(const Left(DatabaseFailure('boom')));

    final result = await usecase('ex-1');

    expect(result.isLeft(), isTrue);
    expect(result.fold((f) => f.message, (_) => null), 'boom');
  });

  test("reads only this exercise's sets, from the phone", () async {
    stubSets(const Right<Failure, List<WorkoutSet>>([]));

    await usecase('ex-1');

    verify(
      () => repository.getSetsByExerciseId(
        'ex-1',
        sourcePreference: DataSourcePreference.localOnly,
      ),
    ).called(1);
    verifyNoMoreInteractions(repository);
  });

  group('beats', () {
    test('any set beats no record', () {
      expect(
        GetExercisePersonalRecord.beats(
          set(id: 'a', weight: 20, reps: 1),
          null,
        ),
        isTrue,
      );
    });

    test('a heavier set wins whatever the reps', () {
      expect(
        GetExercisePersonalRecord.beats(
          set(id: 'a', weight: 101, reps: 1),
          set(id: 'b', weight: 100, reps: 12),
        ),
        isTrue,
      );
      expect(
        GetExercisePersonalRecord.beats(
          set(id: 'a', weight: 99, reps: 20),
          set(id: 'b', weight: 100, reps: 1),
        ),
        isFalse,
      );
    });

    test('at the same weight only more reps win', () {
      final WorkoutSet record = set(id: 'b', weight: 100, reps: 5);

      expect(
        GetExercisePersonalRecord.beats(
          set(id: 'a', weight: 100, reps: 6),
          record,
        ),
        isTrue,
      );
      expect(
        GetExercisePersonalRecord.beats(
          set(id: 'a', weight: 100, reps: 5),
          record,
        ),
        isFalse,
      );
    });
  });
}
