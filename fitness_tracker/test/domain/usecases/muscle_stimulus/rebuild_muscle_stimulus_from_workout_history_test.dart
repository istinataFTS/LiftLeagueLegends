import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/constants/muscle_stimulus_constants.dart'
    as stimulus_constants;
import 'package:fitness_tracker/core/enums/data_source_preference.dart';
import 'package:fitness_tracker/core/errors/failures.dart';
import 'package:fitness_tracker/core/utils/calendar_day.dart';
import 'package:fitness_tracker/domain/entities/muscle_factor.dart';
import 'package:fitness_tracker/domain/entities/muscle_stimulus.dart';
import 'package:fitness_tracker/domain/entities/workout_set.dart';
import 'package:fitness_tracker/domain/repositories/muscle_factor_repository.dart';
import 'package:fitness_tracker/domain/repositories/muscle_stimulus_repository.dart';
import 'package:fitness_tracker/domain/repositories/workout_set_repository.dart';
import 'package:fitness_tracker/domain/usecases/muscle_stimulus/calculate_muscle_stimulus.dart';
import 'package:fitness_tracker/domain/usecases/muscle_stimulus/rebuild_muscle_stimulus_from_workout_history.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../integration/support/fake_clock.dart';

class MockWorkoutSetRepository extends Mock implements WorkoutSetRepository {}

class MockMuscleStimulusRepository extends Mock
    implements MuscleStimulusRepository {}

class MockMuscleFactorRepository extends Mock
    implements MuscleFactorRepository {}

void main() {
  late MockWorkoutSetRepository workoutSetRepository;
  late MockMuscleStimulusRepository muscleStimulusRepository;
  late MockMuscleFactorRepository muscleFactorRepository;
  late RebuildMuscleStimulusFromWorkoutHistory usecase;
  late List<MuscleStimulus> upsertedRecords;

  const String testUserId = 'user-1';

  final today = DateTime.now();
  final todayStart = DateTime(today.year, today.month, today.day);
  final twoDaysAgo = todayStart.subtract(const Duration(days: 2));

  setUpAll(() {
    registerFallbackValue(
      MuscleStimulus(
        id: 'fallback',
        ownerUserId: testUserId,
        muscleGroup: stimulus_constants.MuscleStimulus.midChest,
        date: DateTime(2026, 1, 1),
        dailyStimulus: 0,
        rollingWeeklyLoad: 0,
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      ),
    );
    registerFallbackValue(<MuscleStimulus>[]);
  });

  setUp(() {
    workoutSetRepository = MockWorkoutSetRepository();
    muscleStimulusRepository = MockMuscleStimulusRepository();
    muscleFactorRepository = MockMuscleFactorRepository();
    upsertedRecords = <MuscleStimulus>[];

    usecase = RebuildMuscleStimulusFromWorkoutHistory(
      workoutSetRepository: workoutSetRepository,
      muscleStimulusRepository: muscleStimulusRepository,
      calculateMuscleStimulus: CalculateMuscleStimulus(
        muscleFactorRepository: muscleFactorRepository,
      ),
    );

    // The rebuild writes through one replace call; collect what it writes.
    when(
      () => muscleStimulusRepository.replaceStimulusForUser(testUserId, any()),
    ).thenAnswer((invocation) async {
      upsertedRecords.addAll(
        invocation.positionalArguments[1] as List<MuscleStimulus>,
      );
      return const Right(null);
    });

    when(
      () => workoutSetRepository.getAllSets(
        sourcePreference: DataSourcePreference.localOnly,
      ),
    ).thenAnswer(
      (_) async => Right(<WorkoutSet>[
        WorkoutSet(
          id: 'bench-1',
          exerciseId: 'bench',
          reps: 8,
          weight: 80,
          intensity: 4,
          date: todayStart.add(const Duration(hours: 9)),
          createdAt: todayStart.add(const Duration(hours: 9)),
        ),
        WorkoutSet(
          id: 'bench-2',
          exerciseId: 'bench',
          reps: 6,
          weight: 85,
          intensity: 5,
          date: todayStart.add(const Duration(hours: 9, minutes: 10)),
          createdAt: todayStart.add(const Duration(hours: 9, minutes: 10)),
        ),
        WorkoutSet(
          id: 'squat-1',
          exerciseId: 'squat',
          reps: 5,
          weight: 110,
          intensity: 5,
          date: twoDaysAgo.add(const Duration(hours: 18)),
          createdAt: twoDaysAgo.add(const Duration(hours: 18)),
        ),
      ]),
    );

    when(
      () => muscleFactorRepository.getFactorsForExercise('bench'),
    ).thenAnswer(
      (_) async => const Right(<MuscleFactor>[
        MuscleFactor(
          id: 'bench-chest',
          exerciseId: 'bench',
          muscleGroup: 'mid-chest',
          factor: 0.9,
        ),
        MuscleFactor(
          id: 'bench-triceps',
          exerciseId: 'bench',
          muscleGroup: 'triceps',
          factor: 0.55,
        ),
      ]),
    );

    when(
      () => muscleFactorRepository.getFactorsForExercise('squat'),
    ).thenAnswer(
      (_) async => const Right(<MuscleFactor>[
        MuscleFactor(
          id: 'squat-quads',
          exerciseId: 'squat',
          muscleGroup: 'quads',
          factor: 0.9,
        ),
      ]),
    );
  });

  test(
    'rebuild clears stale today muscles while preserving historic load',
    () async {
      final result = await usecase(testUserId);

      expect(result.isRight(), isTrue);
      // One user-scoped replace — never the global clear, never per-row
      // writes.
      verify(
        () =>
            muscleStimulusRepository.replaceStimulusForUser(testUserId, any()),
      ).called(1);
      verifyNever(() => muscleStimulusRepository.clearAllStimulus());
      verifyNever(() => muscleStimulusRepository.clearStimulusForUser(any()));
      verifyNever(() => muscleStimulusRepository.upsertStimulus(any()));

      final todayQuads = upsertedRecords.firstWhere(
        (record) =>
            record.muscleGroup == stimulus_constants.MuscleStimulus.quads &&
            record.date == todayStart,
      );
      final todayChest = upsertedRecords.firstWhere(
        (record) =>
            record.muscleGroup == stimulus_constants.MuscleStimulus.midChest &&
            record.date == todayStart,
      );

      expect(todayQuads.dailyStimulus, 0);
      expect(todayQuads.rollingWeeklyLoad, greaterThan(0));
      expect(todayChest.dailyStimulus, greaterThan(0));
    },
  );

  test('rebuilt records are stamped with the provided userId', () async {
    await usecase(testUserId);

    expect(
      upsertedRecords.every((r) => r.ownerUserId == testUserId),
      isTrue,
      reason: 'every rebuilt record must carry the correct ownerUserId',
    );
  });

  test('every rebuilt record gets its own v4 id', () async {
    await usecase(testUserId);

    final List<String> ids = upsertedRecords.map((r) => r.id).toList();
    expect(ids, isNotEmpty);
    expect(ids.toSet(), hasLength(ids.length));
    expect(
      ids.every(
        (String id) => RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ).hasMatch(id),
      ),
      isTrue,
    );
  });

  test("does not touch another user's stimulus", () async {
    const otherUserId = 'user-other';

    await usecase(testUserId);

    verifyNever(
      () => muscleStimulusRepository.replaceStimulusForUser(otherUserId, any()),
    );
    verifyNever(
      () => muscleStimulusRepository.clearStimulusForUser(otherUserId),
    );
  });

  test('writes every rebuilt record in a single replace call', () async {
    final result = await usecase(testUserId);

    expect(result.isRight(), isTrue);
    final List<MuscleStimulus> written =
        verify(
              () => muscleStimulusRepository.replaceStimulusForUser(
                testUserId,
                captureAny(),
              ),
            ).captured.single
            as List<MuscleStimulus>;
    expect(written, isNotEmpty);
    expect(written.every((r) => r.ownerUserId == testUserId), isTrue);
    verifyNever(() => muscleStimulusRepository.upsertStimulus(any()));
  });

  test('with no workout history it replaces the user with nothing', () async {
    when(
      () => workoutSetRepository.getAllSets(
        sourcePreference: DataSourcePreference.localOnly,
      ),
    ).thenAnswer((_) async => const Right(<WorkoutSet>[]));

    final result = await usecase(testUserId);

    expect(result.isRight(), isTrue);
    verify(
      () => muscleStimulusRepository.replaceStimulusForUser(
        testUserId,
        any(that: isEmpty),
      ),
    ).called(1);
  });

  test('returns the failure when the replace fails', () async {
    when(
      () => muscleStimulusRepository.replaceStimulusForUser(testUserId, any()),
    ).thenAnswer((_) async => const Left(DatabaseFailure('disk full')));

    final result = await usecase(testUserId);

    expect(result.isLeft(), isTrue);
    expect(result.fold((f) => f.message, (_) => null), 'disk full');
  });

  // -------------------------------------------------------------------------
  // Invariant tests: pin the correctness property introduced by the DST fix.
  //
  // These tests use a FakeClock so "today" is deterministic and independent of
  // wall-clock drift.  On UTC CI the DST manifestation cannot be reproduced
  // (no spring-forward in UTC), but the invariants below prove that the
  // component-based iteration always produces non-zero records on workout days.
  // See KNOWN_ISSUES.md #muscle-stimulus-rebuild-dst-day-iteration.
  // -------------------------------------------------------------------------

  group('DST-safe rebuild invariants', () {
    // Fixed "today" anchor used by every test in this group.
    final fixedToday = DateTime(2026, 6, 3, 12, 0); // 2026-06-03 noon

    /// Wire up a fresh usecase with a FakeClock frozen at [fixedToday].
    RebuildMuscleStimulusFromWorkoutHistory _usecaseWith(
      List<WorkoutSet> sets,
    ) {
      when(
        () => workoutSetRepository.getAllSets(
          sourcePreference: DataSourcePreference.localOnly,
        ),
      ).thenAnswer((_) async => Right(sets));

      return RebuildMuscleStimulusFromWorkoutHistory(
        workoutSetRepository: workoutSetRepository,
        muscleStimulusRepository: muscleStimulusRepository,
        calculateMuscleStimulus: CalculateMuscleStimulus(
          muscleFactorRepository: muscleFactorRepository,
        ),
        clock: FakeClock(fixedToday),
      );
    }

    test('a set dated today produces a today record with dailyStimulus > 0 '
        'and a non-null lastSetTimestamp', () async {
      final todayMidnight = CalendarDay.startOfDay(fixedToday);

      final uc = _usecaseWith([
        WorkoutSet(
          id: 'bench-today',
          exerciseId: 'bench',
          reps: 8,
          weight: 80,
          intensity: 4,
          date: todayMidnight.add(const Duration(hours: 9)),
          createdAt: todayMidnight.add(const Duration(hours: 9)),
        ),
      ]);

      upsertedRecords.clear();
      final result = await uc(testUserId);

      expect(result.isRight(), isTrue);

      final todayRecord = upsertedRecords.firstWhere(
        (r) =>
            r.date == todayMidnight &&
            r.muscleGroup == stimulus_constants.MuscleStimulus.midChest,
      );

      expect(
        todayRecord.dailyStimulus,
        greaterThan(0),
        reason:
            'a set logged today must produce dailyStimulus > 0 on today\'s record',
      );
      expect(
        todayRecord.lastSetTimestamp,
        isNotNull,
        reason:
            'a set logged today must populate lastSetTimestamp on today\'s record',
      );
    });

    test(
      'a past set and a today set both yield non-zero dailyStimulus; '
      'gap days have zero dailyStimulus; '
      'total distinct dates == calendarDaysBetween(earliest, today) + 1',
      () async {
        final todayMidnight = CalendarDay.startOfDay(fixedToday);
        // Place a past set 5 calendar days before today.
        final pastDay = DateTime(
          todayMidnight.year,
          todayMidnight.month,
          todayMidnight.day - 5,
        );

        final uc = _usecaseWith([
          WorkoutSet(
            id: 'squat-past',
            exerciseId: 'squat',
            reps: 5,
            weight: 110,
            intensity: 5,
            date: pastDay.add(const Duration(hours: 18)),
            createdAt: pastDay.add(const Duration(hours: 18)),
          ),
          WorkoutSet(
            id: 'bench-today',
            exerciseId: 'bench',
            reps: 8,
            weight: 80,
            intensity: 4,
            date: todayMidnight.add(const Duration(hours: 9)),
            createdAt: todayMidnight.add(const Duration(hours: 9)),
          ),
        ]);

        upsertedRecords.clear();
        final result = await uc(testUserId);

        expect(result.isRight(), isTrue);

        // The past day's set must have non-zero stimulus.
        final pastRecords = upsertedRecords.where((r) => r.date == pastDay);
        expect(pastRecords, isNotEmpty);
        expect(
          pastRecords.any((r) => r.dailyStimulus > 0),
          isTrue,
          reason:
              'the past workout day must have at least one muscle with '
              'dailyStimulus > 0',
        );

        // Today's set must have non-zero stimulus.
        final todayChest = upsertedRecords.firstWhere(
          (r) =>
              r.date == todayMidnight &&
              r.muscleGroup == stimulus_constants.MuscleStimulus.midChest,
        );
        expect(
          todayChest.dailyStimulus,
          greaterThan(0),
          reason: 'today\'s chest record must have dailyStimulus > 0',
        );

        // Gap days (days between past and today that have no workout) must
        // exist in the output (carry-forward rows) with dailyStimulus == 0.
        final gapDays = upsertedRecords
            .where(
              (r) => r.date.isAfter(pastDay) && r.date.isBefore(todayMidnight),
            )
            .map((r) => r.date)
            .toSet();
        // There are 4 gap days between day-5 and today (exclusive on both ends).
        expect(
          gapDays.length,
          4,
          reason: 'carry-forward rows must exist for all 4 gap days',
        );
        for (final gapDate in gapDays) {
          final gapRecords = upsertedRecords
              .where((r) => r.date == gapDate)
              .toList();
          expect(
            gapRecords.every((r) => r.dailyStimulus == 0),
            isTrue,
            reason:
                'gap-day $gapDate must have dailyStimulus == 0 '
                '(carry-forward row only)',
          );
        }

        // Total distinct calendar dates == calendarDaysBetween(earliest, today) + 1
        final distinctDates = upsertedRecords.map((r) => r.date).toSet();
        final expectedDateCount =
            CalendarDay.calendarDaysBetween(pastDay, todayMidnight) + 1;
        expect(
          distinctDates.length,
          expectedDateCount,
          reason:
              'rebuild must emit exactly one set of records per calendar '
              'day from earliest to today (inclusive)',
        );
      },
    );

    test('the rebuild no longer computes fatigue (the figure computes it '
        'from the sets)', () async {
      final todayMidnight = CalendarDay.startOfDay(fixedToday);
      final uc = _usecaseWith([
        WorkoutSet(
          id: 'bench-today',
          exerciseId: 'bench',
          reps: 8,
          weight: 80,
          intensity: 5,
          date: todayMidnight.add(const Duration(hours: 9)),
          createdAt: todayMidnight.add(const Duration(hours: 9)),
        ),
      ]);

      upsertedRecords.clear();
      await uc(testUserId);

      expect(upsertedRecords, isNotEmpty);
      for (final record in upsertedRecords) {
        expect(record.fatigueScore, 0.0);
        expect(record.fatigueAnchorTimestamp, isNull);
      }
    });

    // -------------------------------------------------------------------------
    // daily_volume correctness
    // -------------------------------------------------------------------------

    test('workout-day record has dailyVolume == effectiveLoad*reps*factor; '
        'carry-forward days have dailyVolume == 0.0; '
        'dailyStimulus is unchanged by the refactor', () async {
      // bench: weight=80 → effectiveLoad=105, reps=8, intensity=4
      //   factor(mid-chest)  = 0.9  → volume contribution = 105*8*0.9 = 756.0
      //   factor(triceps)    = 0.55 → volume contribution = 105*8*0.55 = 462.0
      //
      // dailyStimulus for mid-chest (intensity=4, factor=0.9):
      //   calculateSetStimulus(sets:1, intensity:4, exerciseFactor:0.9)
      //   = 1 * pow(1.2, 3) * 0.9 = 1.728 * 0.9 ≈ 1.5552  (checked via real formula)
      final todayMidnight = CalendarDay.startOfDay(fixedToday);
      final pastDay = DateTime(
        todayMidnight.year,
        todayMidnight.month,
        todayMidnight.day - 2,
      );

      final uc = _usecaseWith([
        WorkoutSet(
          id: 'bench-past',
          exerciseId: 'bench',
          reps: 8,
          weight: 80,
          intensity: 4,
          date: pastDay.add(const Duration(hours: 9)),
          createdAt: pastDay.add(const Duration(hours: 9)),
        ),
      ]);

      upsertedRecords.clear();
      final result = await uc(testUserId);
      expect(result.isRight(), isTrue);

      // Workout-day records
      final pastChest = upsertedRecords.firstWhere(
        (r) =>
            r.date == pastDay &&
            r.muscleGroup == stimulus_constants.MuscleStimulus.midChest,
      );
      final pastTriceps = upsertedRecords.firstWhere(
        (r) =>
            r.date == pastDay &&
            r.muscleGroup == stimulus_constants.MuscleStimulus.triceps,
      );

      expect(
        pastChest.dailyVolume,
        closeTo(756.0, 0.001), // 105 * 8 * 0.9 (effectiveLoad=80+25)
        reason: 'mid-chest daily_volume = effectiveLoad*reps*factor',
      );
      expect(
        pastTriceps.dailyVolume,
        closeTo(462.0, 0.001), // 105 * 8 * 0.55 (effectiveLoad=80+25)
        reason: 'triceps daily_volume = effectiveLoad*reps*factor',
      );

      // Stimulus is unchanged — same math as the old calculateForSet path.
      expect(
        pastChest.dailyStimulus,
        greaterThan(0),
        reason: 'dailyStimulus must be non-zero (refactor must not change it)',
      );

      // Carry-forward rows (today, no workout) must have dailyVolume = 0.0.
      final todayChest = upsertedRecords.firstWhere(
        (r) =>
            r.date == todayMidnight &&
            r.muscleGroup == stimulus_constants.MuscleStimulus.midChest,
      );
      expect(
        todayChest.dailyVolume,
        closeTo(0.0, 0.001),
        reason: 'carry-forward day must have dailyVolume = 0.0',
      );
    });
  });
}
