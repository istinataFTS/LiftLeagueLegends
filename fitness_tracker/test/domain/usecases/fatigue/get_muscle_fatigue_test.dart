import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/errors/failures.dart';
import 'package:fitness_tracker/domain/entities/app_session.dart';
import 'package:fitness_tracker/domain/entities/app_user.dart';
import 'package:fitness_tracker/domain/entities/exercise.dart';
import 'package:fitness_tracker/domain/entities/fatigue_adjustment.dart';
import 'package:fitness_tracker/domain/entities/muscle_factor.dart';
import 'package:fitness_tracker/domain/entities/workout_set.dart';
import 'package:fitness_tracker/domain/fatigue/fatigue_constants.dart';
import 'package:fitness_tracker/domain/fatigue/muscle_fatigue.dart';
import 'package:fitness_tracker/domain/fatigue/recovery.dart';
import 'package:fitness_tracker/domain/repositories/app_session_repository.dart';
import 'package:fitness_tracker/domain/repositories/exercise_repository.dart';
import 'package:fitness_tracker/domain/repositories/fatigue_adjustment_repository.dart';
import 'package:fitness_tracker/domain/repositories/muscle_factor_repository.dart';
import 'package:fitness_tracker/domain/repositories/workout_set_repository.dart';
import 'package:fitness_tracker/domain/usecases/fatigue/get_muscle_fatigue.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../integration/support/fake_clock.dart';

class _Sets extends Mock implements WorkoutSetRepository {}

class _Exercises extends Mock implements ExerciseRepository {}

class _Factors extends Mock implements MuscleFactorRepository {}

class _Adjustments extends Mock implements FatigueAdjustmentRepository {}

class _Session extends Mock implements AppSessionRepository {}

void main() {
  late _Sets sets;
  late _Exercises exercises;
  late _Factors factors;
  late _Adjustments adjustments;
  late _Session session;
  final DateTime now = DateTime(2026, 12, 20, 13);

  WorkoutSet set(
    String exerciseId,
    DateTime date, {
    int intensity = 5,
    int reps = 8,
    double weight = 90,
    DateTime? createdAt,
    String? id,
  }) => WorkoutSet(
    id: id ?? '$exerciseId-$date-${createdAt ?? date}',
    exerciseId: exerciseId,
    reps: reps,
    weight: weight,
    intensity: intensity,
    date: date,
    createdAt: createdAt ?? date,
  );

  Exercise exercise(String id, String name) => Exercise(
    id: id,
    name: name,
    muscleGroups: const <String>[],
    createdAt: DateTime(2026),
  );

  GetMuscleFatigue build() => GetMuscleFatigue(
    workoutSetRepository: sets,
    exerciseRepository: exercises,
    muscleFactorRepository: factors,
    adjustmentRepository: adjustments,
    appSessionRepository: session,
    clock: FakeClock(now),
  );

  /// The sets from before the 270 days.
  void stubOlder(List<WorkoutSet> list) => when(
    () => sets.getSetsByDateRange(any(), any(), limit: 1),
  ).thenAnswer((_) async => Right(list));

  setUp(() {
    sets = _Sets();
    exercises = _Exercises();
    factors = _Factors();
    adjustments = _Adjustments();
    session = _Session();
    registerFallbackValue(DateTime(2026));
    stubOlder(<WorkoutSet>[]);
    when(() => session.getCurrentSession()).thenAnswer(
      (_) async => Right(
        AppSession(
          user: const AppUser(id: 'u1', email: 'a@b.c'),
          requiresInitialCloudMigration: false,
          lastCloudSyncAt: null,
        ),
      ),
    );
    when(
      () => adjustments.getCached('u1'),
    ).thenAnswer((_) async => const Right(<FatigueAdjustment>[]));
    when(() => exercises.getAllExercises()).thenAnswer(
      (_) async => Right(<Exercise>[
        exercise('bench', 'Bench Press'),
        exercise('rdl', 'Romanian Deadlift'),
      ]),
    );
    when(() => factors.getAllFactors()).thenAnswer(
      (_) async => const Right(<MuscleFactor>[
        MuscleFactor(
          id: 'f1',
          exerciseId: 'bench',
          muscleGroup: 'mid-chest',
          factor: 1.0,
        ),
        MuscleFactor(
          id: 'f2',
          exerciseId: 'bench',
          muscleGroup: 'upper-chest',
          factor: 0.4,
        ),
        MuscleFactor(
          id: 'f3',
          exerciseId: 'rdl',
          muscleGroup: 'hamstrings',
          factor: 1.0,
        ),
      ]),
    );
  });

  void stubSets(List<WorkoutSet> list) => when(
    () => sets.getSetsByDateRange(any(), any()),
  ).thenAnswer((_) async => Right(list));

  test('reads the last 270 days of sets', () async {
    stubSets(<WorkoutSet>[]);
    await build()();
    verify(
      () =>
          sets.getSetsByDateRange(now.subtract(const Duration(days: 270)), now),
    ).called(1);
  });

  test(
    'folds legacy muscle keys onto canonical ones (largest share wins)',
    () async {
      stubSets(<WorkoutSet>[set('bench', DateTime(2026, 12, 20, 12))]);
      final MuscleFatigue chest = (await build()())
          .getOrElse(() => throw 'failed')
          .muscles['chest']!;
      expect(
        chest.hoursUntilReady,
        closeTo(
          Recovery.hours(
                dose: 1.5,
                newToItFactor: FatigueConstants.unknownPastFactor,
              ) -
              1,
          1e-6,
        ),
      );
    },
  );

  test(
    'a set added from History for today counts when it was logged',
    () async {
      stubSets(<WorkoutSet>[
        set(
          'bench',
          DateTime(2026, 12, 20),
          createdAt: DateTime(2026, 12, 20, 12, 30),
        ),
      ]);
      final MuscleFatigue chest = (await build()())
          .getOrElse(() => throw 'failed')
          .muscles['chest']!;
      expect(chest.lastWorkedAt, DateTime(2026, 12, 20, 12, 30));
      expect(
        chest.hoursUntilReady,
        closeTo(
          Recovery.hours(
                dose: 1.5,
                newToItFactor: FatigueConstants.unknownPastFactor,
              ) -
              0.5,
          1e-6,
        ),
      );
    },
  );

  test('sets added for a past day count at noon, in the order they were '
      'logged', () async {
    final DateTime day = DateTime(2026, 12, 19);
    // As the database returns them: newest first. The first one logged fell
    // short on a rested chest, so the player recovers slower.
    stubSets(<WorkoutSet>[
      // Ids are random: here the later set's id sorts first.
      set(
        'bench',
        day,
        intensity: 4,
        createdAt: DateTime(2026, 12, 20, 9, 5),
        id: 'a',
      ),
      set(
        'bench',
        day,
        intensity: 4,
        reps: 4,
        createdAt: DateTime(2026, 12, 20, 9),
        id: 'b',
      ),
      for (final int d in <int>[1, 5, 9])
        set('bench', DateTime(2026, 12, d, 10), intensity: 4),
    ]);
    final FatigueReport report = (await build()()).getOrElse(
      () => throw 'failed',
    );
    expect(report.muscles['chest']!.lastWorkedAt, DateTime(2026, 12, 19, 12));
    expect(report.personalSpeed, greaterThan(1.09));
  });

  test('back after more than 270 days off is a comeback, not a new '
      'player', () async {
    stubSets(<WorkoutSet>[set('bench', DateTime(2026, 12, 20, 12))]);
    stubOlder(<WorkoutSet>[set('rdl', DateTime(2026, 1, 10, 12))]);
    final MuscleFatigue chest = (await build()())
        .getOrElse(() => throw 'failed')
        .muscles['chest']!;
    expect(
      chest.hoursUntilReady,
      closeTo(Recovery.hours(dose: 1.5) * 1.5 - 1, 1e-6),
    );
    verify(
      () => sets.getSetsByDateRange(
        any(),
        now.subtract(const Duration(days: 270)),
        limit: 1,
      ),
    ).called(1);
  });

  test('deep-stretch exercises come from the exercise name', () async {
    stubSets(<WorkoutSet>[set('rdl', DateTime(2026, 12, 20, 12))]);
    final MuscleFatigue hamstrings = (await build()())
        .getOrElse(() => throw 'failed')
        .muscles['hamstrings']!;
    expect(
      hamstrings.hoursUntilReady,
      closeTo(
        Recovery.hours(
              dose: 1.5 * 1.3,
              newToItFactor: FatigueConstants.unknownPastFactor,
            ) -
            1,
        1e-6,
      ),
    );
  });

  test('applies the phone copy of adjustments', () async {
    stubSets(<WorkoutSet>[set('bench', DateTime(2026, 12, 20, 12))]);
    final double before = (await build()())
        .getOrElse(() => throw 'failed')
        .muscles['chest']!
        .slowPercent;
    when(() => adjustments.getCached('u1')).thenAnswer(
      (_) async => Right(<FatigueAdjustment>[
        FatigueAdjustment(
          id: 'a',
          muscle: 'chest',
          deltaPoints: 10,
          madeAt: DateTime(2026, 12, 20, 12, 30),
        ),
      ]),
    );
    final double after = (await build()())
        .getOrElse(() => throw 'failed')
        .muscles['chest']!
        .slowPercent;
    expect(after, greaterThan(before));
  });

  test('no session: no adjustments read, still a report', () async {
    when(
      () => session.getCurrentSession(),
    ).thenAnswer((_) async => const Left(SessionLookupFailure()));
    stubSets(<WorkoutSet>[]);
    expect((await build()()).isRight(), isTrue);
    verifyNever(() => adjustments.getCached(any()));
  });

  test('a failed set read is reported', () async {
    when(
      () => sets.getSetsByDateRange(any(), any()),
    ).thenAnswer((_) async => const Left(DatabaseFailure('db')));
    expect((await build()()).isLeft(), isTrue);
  });
}
