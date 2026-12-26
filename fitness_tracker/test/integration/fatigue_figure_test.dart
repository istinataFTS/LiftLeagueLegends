import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/session/current_user_id_resolver.dart';
import 'package:fitness_tracker/data/datasources/local/exercise_local_datasource.dart';
import 'package:fitness_tracker/data/datasources/local/muscle_factor_local_datasource.dart';
import 'package:fitness_tracker/data/datasources/local/workout_set_local_datasource_impl.dart';
import 'package:fitness_tracker/data/datasources/remote/exercise_remote_datasource.dart';
import 'package:fitness_tracker/data/datasources/remote/workout_set_remote_datasource.dart';
import 'package:fitness_tracker/data/models/exercise_model.dart';
import 'package:fitness_tracker/data/models/muscle_factor_model.dart';
import 'package:fitness_tracker/data/repositories/exercise_repository_impl.dart';
import 'package:fitness_tracker/data/repositories/muscle_factor_repository_impl.dart';
import 'package:fitness_tracker/data/repositories/workout_set_repository_impl.dart';
import 'package:fitness_tracker/data/sync/exercise_sync_coordinator.dart';
import 'package:fitness_tracker/data/sync/workout_set_sync_coordinator.dart';
import 'package:fitness_tracker/domain/entities/app_session.dart';
import 'package:fitness_tracker/domain/entities/app_user.dart';
import 'package:fitness_tracker/domain/entities/fatigue_adjustment.dart';
import 'package:fitness_tracker/domain/entities/muscle_visual_data.dart';
import 'package:fitness_tracker/domain/entities/time_period.dart';
import 'package:fitness_tracker/domain/entities/workout_set.dart';
import 'package:fitness_tracker/domain/muscle_visual/muscle_visual_contract.dart';
import 'package:fitness_tracker/domain/repositories/app_session_repository.dart';
import 'package:fitness_tracker/domain/repositories/fatigue_adjustment_repository.dart';
import 'package:fitness_tracker/domain/repositories/muscle_stimulus_repository.dart';
import 'package:fitness_tracker/domain/usecases/fatigue/get_muscle_fatigue.dart';
import 'package:fitness_tracker/domain/usecases/muscle_stimulus/get_muscle_visual_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'support/fake_clock.dart';
import 'support/in_memory_db_harness.dart';

class _Resolver extends Mock implements CurrentUserIdResolver {}

class _SetRemote extends Mock implements WorkoutSetRemoteDataSource {}

class _SetSync extends Mock implements WorkoutSetSyncCoordinator {}

class _ExerciseRemote extends Mock implements ExerciseRemoteDataSource {}

class _ExerciseSync extends Mock implements ExerciseSyncCoordinator {}

class _Session extends Mock implements AppSessionRepository {}

class _Adjustments extends Mock implements FatigueAdjustmentRepository {}

class _Stimulus extends Mock implements MuscleStimulusRepository {}

void main() {
  late InMemoryDbHarness db;
  late GetMuscleFatigue getFatigue;
  late GetMuscleVisualData visual;
  final DateTime now = DateTime(2026, 12, 21, 15);

  setUp(() async {
    db = await InMemoryDbHarness.open();
    final _Resolver resolver = _Resolver();
    when(() => resolver.resolve()).thenAnswer((_) async => 'u1');
    final WorkoutSetLocalDataSourceImpl setsLocal =
        WorkoutSetLocalDataSourceImpl(
          databaseHelper: db.helper,
          currentUserIdResolver: resolver,
        );
    final ExerciseLocalDataSourceImpl exercisesLocal =
        ExerciseLocalDataSourceImpl(
          databaseHelper: db.helper,
          currentUserIdResolver: resolver,
        );
    final MuscleFactorLocalDataSource factorsLocal =
        MuscleFactorLocalDataSource(databaseHelper: db.helper);

    await exercisesLocal.insertExercise(
      ExerciseModel(
        id: 'bench',
        ownerUserId: 'u1',
        name: 'Bench Press',
        muscleGroups: const <String>['chest'],
        createdAt: DateTime(2026),
      ),
    );
    await factorsLocal.addFactor(
      const MuscleFactorModel(
        id: 'f1',
        exerciseId: 'bench',
        muscleGroup: 'chest',
        factor: 1.0,
      ),
    );
    final DateTime at = DateTime(2026, 12, 20, 12);
    await setsLocal.addSet(
      WorkoutSet(
        id: 's1',
        ownerUserId: 'u1',
        exerciseId: 'bench',
        reps: 8,
        weight: 90,
        intensity: 5,
        date: at,
        createdAt: at,
      ),
    );

    final _Session session = _Session();
    when(() => session.getCurrentSession()).thenAnswer(
      (_) async => Right(
        AppSession(
          user: const AppUser(id: 'u1', email: 'a@b.c'),
          requiresInitialCloudMigration: false,
          lastCloudSyncAt: null,
        ),
      ),
    );
    final _Adjustments adjustments = _Adjustments();
    when(
      () => adjustments.getCached('u1'),
    ).thenAnswer((_) async => const Right(<FatigueAdjustment>[]));

    getFatigue = GetMuscleFatigue(
      workoutSetRepository: WorkoutSetRepositoryImpl(
        localDataSource: setsLocal,
        remoteDataSource: _SetRemote(),
        syncCoordinator: _SetSync(),
      ),
      exerciseRepository: ExerciseRepositoryImpl(
        localDataSource: exercisesLocal,
        remoteDataSource: _ExerciseRemote(),
        syncCoordinator: _ExerciseSync(),
      ),
      muscleFactorRepository: MuscleFactorRepositoryImpl(
        localDataSource: factorsLocal,
      ),
      adjustmentRepository: adjustments,
      appSessionRepository: session,
      clock: FakeClock(now),
    );
    visual = GetMuscleVisualData(
      _Stimulus(),
      getMuscleFatigue: getFatigue,
      clock: FakeClock(now),
    );
  });

  tearDown(() => db.close());

  test('a chest between 5% and 20% shows coloured on the figure, not '
      'grey', () async {
    // One Max 90 × 8, the first chest set: new to it, 31 h of repair.
    // 27 h later about 4 h are left — roughly 8%, so not ready.
    final double shown = (await getFatigue())
        .getOrElse(() => throw StateError('no report'))
        .muscles['chest']!
        .shownPercent;
    expect(shown, inInclusiveRange(5.5, 20));

    final Map<String, MuscleVisualData> figure = (await visual(
      TimePeriod.week,
    )).getOrElse(() => throw StateError('no figure'));
    expect(figure['chest']!.hasTrained, isTrue);
    expect(figure['chest']!.bucket, MuscleVisualBucket.light);
  });
}
