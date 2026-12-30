import 'dart:math' as math;

import 'package:dartz/dartz.dart';

import '../../../core/constants/legacy_muscle_group_map.dart';
import '../../../core/errors/failures.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/time/clock.dart';
import '../../../core/time/system_clock.dart';
import '../../entities/exercise.dart';
import '../../entities/fatigue_adjustment.dart';
import '../../entities/muscle_factor.dart';
import '../../entities/workout_set.dart';
import '../../fatigue/fatigue_constants.dart';
import '../../fatigue/fatigue_engine.dart';
import '../../fatigue/fatigue_set.dart';
import '../../fatigue/muscle_fatigue.dart';
import '../../fatigue/stretch_exercises.dart';
import '../../fatigue/training_day.dart';
import '../../repositories/app_session_repository.dart';
import '../../repositories/exercise_repository.dart';
import '../../repositories/fatigue_adjustment_repository.dart';
import '../../repositories/muscle_factor_repository.dart';
import '../../repositories/workout_set_repository.dart';

/// Every muscle's fatigue now, from the phone's last 270 days of sets and
/// the phone copy of the player's adjustments. Nothing derived is stored.
class GetMuscleFatigue {
  GetMuscleFatigue({
    required this.workoutSetRepository,
    required this.exerciseRepository,
    required this.muscleFactorRepository,
    required this.adjustmentRepository,
    required this.appSessionRepository,
    Clock clock = const SystemClock(),
  }) : _clock = clock;

  final WorkoutSetRepository workoutSetRepository;
  final ExerciseRepository exerciseRepository;
  final MuscleFactorRepository muscleFactorRepository;
  final FatigueAdjustmentRepository adjustmentRepository;
  final AppSessionRepository appSessionRepository;
  final Clock _clock;

  Future<Either<Failure, FatigueReport>> call() async {
    final DateTime now = _clock.now();
    final DateTime readFrom = now.subtract(FatigueConstants.readWindow);

    final Either<Failure, List<WorkoutSet>> setsResult =
        await workoutSetRepository.getSetsByDateRange(readFrom, now);
    if (setsResult.isLeft()) return Left(_failureOf(setsResult));
    // One older set is enough to tell a comeback from a new player.
    final Either<Failure, List<WorkoutSet>> olderResult =
        await workoutSetRepository.getSetsByDateRange(
          DateTime(1970),
          readFrom,
          limit: 1,
        );
    if (olderResult.isLeft()) return Left(_failureOf(olderResult));
    final Either<Failure, List<Exercise>> exercisesResult =
        await exerciseRepository.getAllExercises();
    if (exercisesResult.isLeft()) return Left(_failureOf(exercisesResult));
    final Either<Failure, List<MuscleFactor>> factorsResult =
        await muscleFactorRepository.getAllFactors();
    if (factorsResult.isLeft()) return Left(_failureOf(factorsResult));

    final Map<String, String> names = <String, String>{
      for (final Exercise e in exercisesResult.getOrElse(() => <Exercise>[]))
        e.id: e.name,
    };
    final Map<String, Map<String, double>> shares =
        <String, Map<String, double>>{};
    for (final MuscleFactor f in factorsResult.getOrElse(
      () => <MuscleFactor>[],
    )) {
      final Map<String, double> byMuscle = shares.putIfAbsent(
        f.exerciseId,
        () => <String, double>{},
      );
      final String muscle = LegacyMuscleGroupMap.canonicalizeMuscleKey(
        f.muscleGroup,
      );
      byMuscle[muscle] = math.max(byMuscle[muscle] ?? 0.0, f.factor);
    }

    // Sets added for a past day all count at noon; the order they were
    // logged in says which came first.
    final List<WorkoutSet> sets =
        List<WorkoutSet>.of(setsResult.getOrElse(() => <WorkoutSet>[]))
          ..sort((WorkoutSet a, WorkoutSet b) {
            final int byLogged = a.createdAt.compareTo(b.createdAt);
            return byLogged != 0 ? byLogged : a.id.compareTo(b.id);
          });
    final List<FatigueSet> fatigueSets = <FatigueSet>[
      for (final WorkoutSet s in sets)
        if (shares[s.exerciseId]?.isNotEmpty ?? false)
          FatigueSet(
            exerciseId: s.exerciseId,
            performedAt: TrainingDay.performedAt(
              s.date,
              createdAt: s.createdAt,
            ),
            weight: s.weight,
            reps: s.reps,
            intensity: s.intensity,
            shares: shares[s.exerciseId]!,
            stretched: StretchExercises.musclesFor(names[s.exerciseId] ?? ''),
          ),
    ];

    return Right(
      FatigueEngine.run(
        sets: fatigueSets,
        adjustments: await _adjustments(),
        now: now,
        hasOlderSets: olderResult.getOrElse(() => <WorkoutSet>[]).isNotEmpty,
      ),
    );
  }

  Future<List<FatigueAdjustment>> _adjustments() async {
    final String? userId = (await appSessionRepository.getCurrentSession())
        .fold((_) => null, (session) => session.user.id);
    if (userId == null) return const <FatigueAdjustment>[];
    return (await adjustmentRepository.getCached(userId)).fold((
      Failure failure,
    ) {
      AppLogger.warning(
        'Fatigue adjustments unreadable, shown without them: '
        '${failure.message}',
        category: 'fatigue',
      );
      return const <FatigueAdjustment>[];
    }, (List<FatigueAdjustment> list) => list);
  }

  static Failure _failureOf<T>(Either<Failure, T> result) =>
      result.swap().getOrElse(() => const UnexpectedFailure('unknown'));
}
