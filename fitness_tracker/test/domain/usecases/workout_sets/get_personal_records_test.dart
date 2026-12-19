import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/errors/failures.dart';
import 'package:fitness_tracker/domain/entities/exercise.dart';
import 'package:fitness_tracker/domain/entities/personal_record.dart';
import 'package:fitness_tracker/domain/entities/workout_set.dart';
import 'package:fitness_tracker/domain/repositories/exercise_repository.dart';
import 'package:fitness_tracker/domain/repositories/workout_set_repository.dart';
import 'package:fitness_tracker/domain/usecases/workout_sets/get_personal_records.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockWorkoutSetRepository extends Mock implements WorkoutSetRepository {}

class _MockExerciseRepository extends Mock implements ExerciseRepository {}

void main() {
  late _MockWorkoutSetRepository workoutSets;
  late _MockExerciseRepository exercises;
  late GetPersonalRecords usecase;

  Exercise exercise(String id, String name) => Exercise(
    id: id,
    name: name,
    muscleGroups: const <String>[],
    createdAt: DateTime(2026),
  );

  WorkoutSet set(String exerciseId, double weight, int reps, {int day = 1}) {
    return WorkoutSet(
      id: '$exerciseId-$weight-$reps-$day',
      exerciseId: exerciseId,
      reps: reps,
      weight: weight,
      date: DateTime(2026, 12, day),
      createdAt: DateTime(2026, 12, day),
    );
  }

  void stub({
    required Either<Failure, List<WorkoutSet>> sets,
    required Either<Failure, List<Exercise>> catalog,
  }) {
    when(() => workoutSets.getAllSets()).thenAnswer((_) async => sets);
    when(() => exercises.getAllExercises()).thenAnswer((_) async => catalog);
  }

  setUp(() {
    workoutSets = _MockWorkoutSetRepository();
    exercises = _MockExerciseRepository();
    usecase = GetPersonalRecords(
      workoutSetRepository: workoutSets,
      exerciseRepository: exercises,
    );
  });

  test('returns the best set of every exercise, named', () async {
    stub(
      sets: Right(<WorkoutSet>[
        set('bench', 90, 10),
        set('bench', 100, 3, day: 2),
        set('bench', 100, 5, day: 3),
        set('squat', 140, 2),
      ]),
      catalog: Right(<Exercise>[
        exercise('bench', 'Bench Press'),
        exercise('squat', 'Squat'),
        exercise('row', 'Barbell Row'),
      ]),
    );

    final result = await usecase();

    final records = result.getOrElse(() => throw StateError('failed'));
    expect(records, hasLength(2));
    expect(
      records,
      containsAll(<PersonalRecord>[
        PersonalRecord(
          exerciseName: 'Bench Press',
          weightKg: 100,
          reps: 5,
          performedAt: DateTime(2026, 12, 3),
        ),
        PersonalRecord(
          exerciseName: 'Squat',
          weightKg: 140,
          reps: 2,
          performedAt: DateTime(2026, 12),
        ),
      ]),
    );
  });

  test('skips sets whose exercise is not in the catalog', () async {
    stub(
      sets: Right(<WorkoutSet>[set('gone', 50, 5)]),
      catalog: const Right(<Exercise>[]),
    );

    final result = await usecase();

    expect(result.getOrElse(() => throw StateError('failed')), isEmpty);
  });

  test('passes on a failure to read the sets', () async {
    stub(
      sets: const Left(DatabaseFailure('disk')),
      catalog: const Right(<Exercise>[]),
    );

    expect(
      await usecase(),
      const Left<Failure, List<PersonalRecord>>(DatabaseFailure('disk')),
    );
  });

  test('passes on a failure to read the exercises', () async {
    stub(
      sets: const Right(<WorkoutSet>[]),
      catalog: const Left(DatabaseFailure('disk')),
    );

    expect(
      await usecase(),
      const Left<Failure, List<PersonalRecord>>(DatabaseFailure('disk')),
    );
  });
}
