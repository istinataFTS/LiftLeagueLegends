import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/constants/muscle_stimulus_constants.dart'
    as stimulus_constants;
import 'package:fitness_tracker/core/errors/failures.dart';
import 'package:fitness_tracker/domain/entities/muscle_stimulus.dart'
    as stimulus_entity;
import 'package:fitness_tracker/domain/entities/time_period.dart';
import 'package:fitness_tracker/domain/muscle_visual/muscle_visual_contract.dart';
import 'package:fitness_tracker/domain/repositories/muscle_stimulus_repository.dart';
import 'package:fitness_tracker/domain/usecases/muscle_stimulus/get_muscle_visual_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../integration/support/fake_clock.dart';

class MockMuscleStimulusRepository extends Mock
    implements MuscleStimulusRepository {}

void main() {
  late MockMuscleStimulusRepository repository;
  late GetMuscleVisualData usecase;

  const String testUserId = 'user-1';

  // Fixed clock: 2026-06-15 10:00. Month window: [2026-06-01, 2026-06-15].
  final DateTime fixedNow = DateTime(2026, 6, 15, 10);
  final DateTime todayStart = DateTime(2026, 6, 15);
  final DateTime monthStart = DateTime(2026, 6, 1);

  const List<String> allMuscles =
      stimulus_constants.MuscleStimulus.allMuscleGroups;

  setUp(() {
    repository = MockMuscleStimulusRepository();
    usecase = GetMuscleVisualData(repository, clock: FakeClock(fixedNow));
  });

  stimulus_entity.MuscleStimulus todayRow({
    required String muscleGroup,
    double dailyStimulus = 0.0,
    double fatigueScore = 0.0,
    int? fatigueAnchorTimestamp,
    int? lastSetTimestamp,
  }) {
    return stimulus_entity.MuscleStimulus(
      id: '$muscleGroup-today',
      ownerUserId: testUserId,
      muscleGroup: muscleGroup,
      date: todayStart,
      dailyStimulus: dailyStimulus,
      rollingWeeklyLoad: dailyStimulus,
      lastSetTimestamp: lastSetTimestamp,
      fatigueAnchorTimestamp: fatigueAnchorTimestamp,
      fatigueScore: fatigueScore,
      createdAt: todayStart,
      updatedAt: todayStart,
    );
  }

  void stubTodayRows(List<stimulus_entity.MuscleStimulus> rows) {
    when(
      () => repository.getAllStimulusForDate(todayStart),
    ).thenAnswer((_) async => Right(rows));
  }

  // ---------------------------------------------------------------------------
  // One repository call per period instead of one per muscle
  // ---------------------------------------------------------------------------

  group('one query for every muscle', () {
    void verifyNoPerMuscleReads() {
      verifyNever(
        () => repository.getStimulusByMuscleAndDate(
          muscleGroup: any(named: 'muscleGroup'),
          date: any(named: 'date'),
        ),
      );
      verifyNever(
        () => repository.getTotalVolumeForMuscle(
          any(),
          startDate: any(named: 'startDate'),
          endDate: any(named: 'endDate'),
        ),
      );
    }

    test('today makes a single getAllStimulusForDate call', () async {
      stubTodayRows(<stimulus_entity.MuscleStimulus>[]);

      await usecase(TimePeriod.today);

      verify(() => repository.getAllStimulusForDate(todayStart)).called(1);
      verifyNoPerMuscleReads();
    });

    test('fatigue (week) makes a single getAllStimulusForDate call', () async {
      stubTodayRows(<stimulus_entity.MuscleStimulus>[]);

      await usecase(TimePeriod.week);

      verify(() => repository.getAllStimulusForDate(todayStart)).called(1);
      verifyNoPerMuscleReads();
    });

    test('month makes a single getTotalVolumeByMuscle call over the '
        'calendar month', () async {
      when(
        () => repository.getTotalVolumeByMuscle(
          startDate: monthStart,
          endDate: todayStart,
        ),
      ).thenAnswer((_) async => const Right(<String, double>{}));

      await usecase(TimePeriod.month);

      verify(
        () => repository.getTotalVolumeByMuscle(
          startDate: monthStart,
          endDate: todayStart,
        ),
      ).called(1);
      verifyNoPerMuscleReads();
    });

    test(
      'all-time makes a single unbounded getTotalVolumeByMuscle call',
      () async {
        when(
          () => repository.getTotalVolumeByMuscle(),
        ).thenAnswer((_) async => const Right(<String, double>{}));

        await usecase(TimePeriod.allTime);

        verify(() => repository.getTotalVolumeByMuscle()).called(1);
        verifyNoPerMuscleReads();
      },
    );
  });

  // ---------------------------------------------------------------------------
  // Today: daily stimulus
  // ---------------------------------------------------------------------------

  group('Today', () {
    test(
      'today visuals use daily stimulus instead of decayed last-set stimulus',
      () async {
        stubTodayRows(<stimulus_entity.MuscleStimulus>[
          todayRow(
            muscleGroup: stimulus_constants.MuscleStimulus.quads,
            dailyStimulus: 8.0,
            lastSetTimestamp: fixedNow
                .subtract(const Duration(hours: 6))
                .millisecondsSinceEpoch,
          ),
        ]);

        final result = await usecase(TimePeriod.today);
        final visualData = result.getOrElse(
          () => throw StateError('expected data'),
        );
        final quads = visualData[stimulus_constants.MuscleStimulus.quads]!;

        expect(quads.totalStimulus, 8.0);
        expect(quads.bucket, MuscleVisualBucket.maximum);
        expect(quads.coverageState, MuscleVisualCoverageState.full);
      },
    );

    test(
      'returns untrained data for all muscles when user has no stimulus records',
      () async {
        stubTodayRows(<stimulus_entity.MuscleStimulus>[]);

        final result = await usecase(TimePeriod.today);
        final visualData = result.getOrElse(
          () => throw StateError('expected data'),
        );

        expect(visualData.keys, unorderedEquals(allMuscles));
        expect(
          visualData.values.every((data) => !data.hasTrained),
          isTrue,
          reason: 'a profile with no workouts should show no muscle activity',
        );
      },
    );

    test('a read failure renders every muscle untrained', () async {
      when(
        () => repository.getAllStimulusForDate(todayStart),
      ).thenAnswer((_) async => const Left(DatabaseFailure('db error')));

      final result = await usecase(TimePeriod.today);
      final visualData = result.getOrElse(
        () => throw StateError('expected data'),
      );

      expect(visualData.keys, unorderedEquals(allMuscles));
      expect(visualData.values.every((data) => !data.hasTrained), isTrue);
    });
  });

  // ---------------------------------------------------------------------------
  // Fatigue path (TimePeriod.week → 0–100 fatigue model)
  // ---------------------------------------------------------------------------
  //
  // The rebuild guarantees a today row for every ever-trained muscle, so
  // getAllStimulusForDate(today) is the only repository call this path makes.

  group('Fatigue path (TimePeriod.week)', () {
    test(
      'fatigue_score=70, fatigueAnchorTimestamp=today → current≈70 → heavy bucket (orange)',
      () async {
        const targetMuscle = stimulus_constants.MuscleStimulus.quads;
        stubTodayRows(<stimulus_entity.MuscleStimulus>[
          todayRow(
            muscleGroup: targetMuscle,
            lastSetTimestamp: todayStart.millisecondsSinceEpoch,
            fatigueAnchorTimestamp: todayStart.millisecondsSinceEpoch,
            fatigueScore: 70.0,
          ),
        ]);

        final result = await usecase(TimePeriod.week);
        final data = result.getOrElse(() => throw StateError('expected data'));
        final quads = data[targetMuscle]!;

        // daysSince = 0 → decayFatigue(70, 0) = 70 → 70/100 = 0.7 → [0.6,0.8) → heavy
        expect(quads.hasTrained, isTrue);
        expect(quads.bucket, MuscleVisualBucket.heavy);
      },
    );

    test(
      'fatigue_score=70, fatigueAnchorTimestamp=2 days ago → decayed to ~33 → light bucket (green)',
      () async {
        const targetMuscle = stimulus_constants.MuscleStimulus.lats;
        final twoDaysAgo = DateTime(2026, 6, 13);
        stubTodayRows(<stimulus_entity.MuscleStimulus>[
          todayRow(
            muscleGroup: targetMuscle,
            lastSetTimestamp: twoDaysAgo.millisecondsSinceEpoch,
            fatigueAnchorTimestamp: twoDaysAgo.millisecondsSinceEpoch,
            fatigueScore: 70.0,
          ),
        ]);

        final result = await usecase(TimePeriod.week);
        final data = result.getOrElse(() => throw StateError('expected data'));
        final lats = data[targetMuscle]!;

        // daysSince = 2 → 70 * exp(-(0.25*2 + 0.06*4)) = 70 * exp(-0.74) ≈ 33.4
        // 33.4/100 = 0.334 → [0.2, 0.4) → light
        expect(lats.hasTrained, isTrue);
        expect(lats.bucket, MuscleVisualBucket.light);
      },
    );

    // Regression: lastSetTimestamp (2026-06-13) can sit ahead of the fatigue
    // anchor (2026-06-09) — e.g. a later set that added no fatigue gain. The
    // read must decay from the anchor (6 days), not lastSetTimestamp (2 days).
    test(
      'anchor decoupling: fatigueScore=60, anchor=2026-06-09, lastSetTimestamp=2026-06-13, '
      'today=2026-06-15 → decays from anchor (6 days), not lastSetTimestamp (2 days)',
      () async {
        const targetMuscle = stimulus_constants.MuscleStimulus.chest;
        final anchorDay = DateTime(2026, 6, 9);
        final lastSetDay = DateTime(2026, 6, 13);
        stubTodayRows(<stimulus_entity.MuscleStimulus>[
          todayRow(
            muscleGroup: targetMuscle,
            lastSetTimestamp: lastSetDay.millisecondsSinceEpoch,
            fatigueAnchorTimestamp: anchorDay.millisecondsSinceEpoch,
            fatigueScore: 60.0,
          ),
        ]);

        final result = await usecase(TimePeriod.week);
        final data = result.getOrElse(() => throw StateError('expected data'));

        // decayFatigue(60, 6) ≈ 3.2 → below mild → untrained (recovered).
        // decayFatigue(60, 2) ≈ 28.6 would wrongly show the muscle trained.
        expect(
          data[targetMuscle]!.hasTrained,
          isFalse,
          reason:
              'decay from anchor (6 days) must yield near-zero fatigue → '
              'recovered/gray; decaying from lastSetTimestamp (2 days) would '
              'incorrectly show the muscle as trained',
        );
      },
    );

    test(
      'fatigue_score=10 (below 20 band) → hasTrained false (recovered/gray)',
      () async {
        const targetMuscle = stimulus_constants.MuscleStimulus.biceps;
        stubTodayRows(<stimulus_entity.MuscleStimulus>[
          todayRow(
            muscleGroup: targetMuscle,
            lastSetTimestamp: todayStart.millisecondsSinceEpoch,
            fatigueAnchorTimestamp: todayStart.millisecondsSinceEpoch,
            fatigueScore: 10.0,
          ),
        ]);

        final result = await usecase(TimePeriod.week);
        final data = result.getOrElse(() => throw StateError('expected data'));

        // 10/100 = 0.10 < 0.20 (fatigueBandMild) → hasTrained = false
        expect(data[targetMuscle]!.hasTrained, isFalse);
      },
    );

    test('no rows today → every muscle untrained/gray', () async {
      stubTodayRows(<stimulus_entity.MuscleStimulus>[]);

      final result = await usecase(TimePeriod.week);
      final data = result.getOrElse(() => throw StateError('expected data'));

      expect(data.keys, unorderedEquals(allMuscles));
      expect(
        data.values.every((d) => !d.hasTrained),
        isTrue,
        reason: 'no rows → every muscle untrained',
      );
    });

    test('row with fatigueScore=0 → short-circuits to untrained', () async {
      const targetMuscle = stimulus_constants.MuscleStimulus.triceps;
      stubTodayRows(<stimulus_entity.MuscleStimulus>[
        todayRow(
          muscleGroup: targetMuscle,
          lastSetTimestamp: todayStart.millisecondsSinceEpoch,
          fatigueAnchorTimestamp: todayStart.millisecondsSinceEpoch,
        ),
      ]);

      final result = await usecase(TimePeriod.week);
      final data = result.getOrElse(() => throw StateError('expected data'));

      expect(data[targetMuscle]!.hasTrained, isFalse);
    });

    test(
      'row with fatigueAnchorTimestamp=null → short-circuits to untrained '
      '(even with non-zero fatigueScore and non-null lastSetTimestamp)',
      () async {
        const targetMuscle = stimulus_constants.MuscleStimulus.triceps;
        stubTodayRows(<stimulus_entity.MuscleStimulus>[
          todayRow(
            muscleGroup: targetMuscle,
            lastSetTimestamp: todayStart.millisecondsSinceEpoch,
            fatigueScore: 40.0,
          ),
        ]);

        final result = await usecase(TimePeriod.week);
        final data = result.getOrElse(() => throw StateError('expected data'));

        // fatigueAnchorTimestamp == null → no accumulated fatigue → untrained
        expect(data[targetMuscle]!.hasTrained, isFalse);
      },
    );

    test('a read failure is reported, not hidden as untrained', () async {
      when(
        () => repository.getAllStimulusForDate(todayStart),
      ).thenAnswer((_) async => const Left(DatabaseFailure('db error')));

      final result = await usecase(TimePeriod.week);

      expect(result.isLeft(), isTrue);
      expect(
        result.fold((Failure failure) => failure.message, (_) => null),
        'db error',
      );
    });
  });

  // ---------------------------------------------------------------------------
  // All-time: relative total-volume ranking
  // ---------------------------------------------------------------------------
  //
  // Scenario: quads has 10 000 total volume (the maximum), chest has 2 000,
  // and every other muscle has no rows. Expected outcome:
  //   quads  → maximum bucket (ratio 1.0 → red)
  //   chest  → some trained bucket (ratio 0.2 → green)
  //   others → untrained (gray)

  group('All-time relative total-volume ranking', () {
    setUp(() {
      when(() => repository.getTotalVolumeByMuscle()).thenAnswer(
        (_) async => const Right(<String, double>{
          stimulus_constants.MuscleStimulus.quads: 10000.0,
          stimulus_constants.MuscleStimulus.chest: 2000.0,
        }),
      );
    });

    test('most-trained muscle (quads) reaches maximum bucket', () async {
      final result = await usecase(TimePeriod.allTime);
      final data = result.getOrElse(() => throw StateError('expected data'));

      expect(
        data[stimulus_constants.MuscleStimulus.quads]!.bucket,
        MuscleVisualBucket.maximum,
        reason: 'the muscle with the highest total volume must be maximum/red',
      );
      expect(data[stimulus_constants.MuscleStimulus.quads]!.hasTrained, isTrue);
    });

    test(
      'lightly-trained muscle (chest, 20 % of max) is trained/green',
      () async {
        final result = await usecase(TimePeriod.allTime);
        final data = result.getOrElse(() => throw StateError('expected data'));

        final chest = data[stimulus_constants.MuscleStimulus.chest]!;
        expect(
          chest.hasTrained,
          isTrue,
          reason: 'a muscle with non-zero total volume must be trained',
        );
        expect(
          chest.bucket,
          isNot(MuscleVisualBucket.maximum),
          reason: '20 %% of max must not be the maximum bucket',
        );
      },
    );

    test('muscles with no rows render as untrained (gray)', () async {
      final result = await usecase(TimePeriod.allTime);
      final data = result.getOrElse(() => throw StateError('expected data'));

      expect(data.keys, unorderedEquals(allMuscles));
      for (final m in allMuscles.where(
        (m) =>
            m != stimulus_constants.MuscleStimulus.quads &&
            m != stimulus_constants.MuscleStimulus.chest,
      )) {
        expect(
          data[m]!.hasTrained,
          isFalse,
          reason: '$m has 0 volume and must render as untrained',
        );
      }
    });

    test('no history at all → every muscle untrained', () async {
      when(
        () => repository.getTotalVolumeByMuscle(),
      ).thenAnswer((_) async => const Right(<String, double>{}));

      final result = await usecase(TimePeriod.allTime);
      final data = result.getOrElse(() => throw StateError('expected data'));

      expect(
        data.values.every((d) => !d.hasTrained),
        isTrue,
        reason: 'with no workout history, every muscle must be untrained/gray',
      );
    });

    test('a read failure renders every muscle untrained', () async {
      when(
        () => repository.getTotalVolumeByMuscle(),
      ).thenAnswer((_) async => const Left(DatabaseFailure('db error')));

      final result = await usecase(TimePeriod.allTime);
      final data = result.getOrElse(() => throw StateError('expected data'));

      expect(data.keys, unorderedEquals(allMuscles));
      expect(data.values.every((d) => !d.hasTrained), isTrue);
    });
  });

  // ---------------------------------------------------------------------------
  // Month: current calendar month, relative total-volume ranking
  // ---------------------------------------------------------------------------
  //
  // Scenario: quads has 8 000 in-month volume (maximum), lats has 1 600 (20 %),
  // all others have no rows.

  group('Month relative total-volume ranking', () {
    void stubMonthTotals(Map<String, double> totals) {
      when(
        () => repository.getTotalVolumeByMuscle(
          startDate: monthStart,
          endDate: todayStart,
        ),
      ).thenAnswer((_) async => Right(totals));
    }

    setUp(() {
      stubMonthTotals(const <String, double>{
        stimulus_constants.MuscleStimulus.quads: 8000.0,
        stimulus_constants.MuscleStimulus.lats: 1600.0,
      });
    });

    test('most-trained muscle (quads) reaches maximum bucket', () async {
      final result = await usecase(TimePeriod.month);
      final data = result.getOrElse(() => throw StateError('expected data'));

      expect(
        data[stimulus_constants.MuscleStimulus.quads]!.bucket,
        MuscleVisualBucket.maximum,
        reason: 'highest in-month volume must be maximum/red',
      );
      expect(data[stimulus_constants.MuscleStimulus.quads]!.hasTrained, isTrue);
    });

    test(
      'lightly-trained muscle (lats, 20 % of max) is trained and not maximum',
      () async {
        final result = await usecase(TimePeriod.month);
        final data = result.getOrElse(() => throw StateError('expected data'));

        final lats = data[stimulus_constants.MuscleStimulus.lats]!;
        expect(lats.hasTrained, isTrue);
        expect(
          lats.bucket,
          isNot(MuscleVisualBucket.maximum),
          reason: '20 %% of max must not be the maximum bucket',
        );
      },
    );

    test('muscles with no in-month rows render as untrained (gray)', () async {
      final result = await usecase(TimePeriod.month);
      final data = result.getOrElse(() => throw StateError('expected data'));

      for (final m in allMuscles.where(
        (m) =>
            m != stimulus_constants.MuscleStimulus.quads &&
            m != stimulus_constants.MuscleStimulus.lats,
      )) {
        expect(
          data[m]!.hasTrained,
          isFalse,
          reason: '$m has 0 in-month volume and must render as untrained',
        );
      }
    });

    test(
      'a key outside the 18 canonical muscles does not change the ranking',
      () async {
        stubMonthTotals(const <String, double>{
          stimulus_constants.MuscleStimulus.quads: 8000.0,
          'upper-chest': 99999.0,
        });

        final result = await usecase(TimePeriod.month);
        final data = result.getOrElse(() => throw StateError('expected data'));

        expect(data.keys, unorderedEquals(allMuscles));
        expect(
          data[stimulus_constants.MuscleStimulus.quads]!.bucket,
          MuscleVisualBucket.maximum,
        );
      },
    );

    test('empty month → all muscles untrained', () async {
      stubMonthTotals(const <String, double>{});

      final result = await usecase(TimePeriod.month);
      final data = result.getOrElse(() => throw StateError('expected data'));

      expect(
        data.values.every((d) => !d.hasTrained),
        isTrue,
        reason: 'no in-month sets → every muscle untrained/gray',
      );
    });
  });
}
