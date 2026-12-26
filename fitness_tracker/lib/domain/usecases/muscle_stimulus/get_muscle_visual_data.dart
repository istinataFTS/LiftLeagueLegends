import 'package:dartz/dartz.dart';

import '../../../core/constants/muscle_stimulus_constants.dart';
import '../../../core/errors/failures.dart';
import '../../../core/time/clock.dart';
import '../../../core/time/system_clock.dart';
import '../../../core/utils/calendar_day.dart';
import '../../entities/muscle_stimulus.dart' as stimulus_entity;
import '../../entities/muscle_visual_data.dart';
import '../../entities/time_period.dart';
import '../../fatigue/muscle_fatigue.dart';
import '../../muscle_visual/muscle_visual_contract.dart';
import '../../repositories/muscle_stimulus_repository.dart';
import '../fatigue/get_muscle_fatigue.dart';

class GetMuscleVisualData {
  final MuscleStimulusRepository muscleStimulusRepository;

  /// The fatigue view ([TimePeriod.week]); volume reads the repository.
  final GetMuscleFatigue getMuscleFatigue;
  final Clock _clock;

  const GetMuscleVisualData(
    this.muscleStimulusRepository, {
    required this.getMuscleFatigue,
    Clock clock = const SystemClock(),
  }) : _clock = clock;

  Future<Either<Failure, Map<String, MuscleVisualData>>> call(
    TimePeriod period,
  ) async {
    try {
      switch (period) {
        case TimePeriod.today:
          return _getTodayVisualData();
        case TimePeriod.week:
          return _getWeekVisualData();
        case TimePeriod.month:
          return _getMonthVisualData();
        case TimePeriod.allTime:
          return _getAllTimeVisualData();
      }
    } catch (e) {
      return Left(UnexpectedFailure('Failed to get visual data: $e'));
    }
  }

  Future<Either<Failure, Map<String, MuscleVisualData>>>
  _getTodayVisualData() async {
    try {
      final today = _clock.now();
      final todayStart = DateTime(today.year, today.month, today.day);
      final aggregationMode = MuscleVisualContract.aggregationModeForPeriod(
        TimePeriod.today,
      );

      // One query for every muscle's row today. A read failure renders every
      // muscle untrained, as the old per-muscle reads did.
      final rowsResult = await muscleStimulusRepository.getAllStimulusForDate(
        todayStart,
      );
      final rowsByMuscle = rowsResult.fold(
        (_) => const <String, stimulus_entity.MuscleStimulus>{},
        _indexByMuscle,
      );

      final visualData = <String, MuscleVisualData>{};
      for (final muscleGroup in MuscleStimulus.allMuscleGroups) {
        final stimulus = rowsByMuscle[muscleGroup];
        visualData[muscleGroup] = stimulus == null
            ? MuscleVisualData.untrained(
                muscleGroup,
                aggregationMode: aggregationMode,
              )
            : _buildVisualData(
                muscleGroup: muscleGroup,
                stimulus: stimulus.dailyStimulus,
                threshold: MuscleStimulus.dailyThreshold,
                aggregationMode: aggregationMode,
              );
      }

      return Right(visualData);
    } catch (e) {
      return Left(UnexpectedFailure('Failed to get today visual data: $e'));
    }
  }

  Future<Either<Failure, Map<String, MuscleVisualData>>>
  _getWeekVisualData() async {
    try {
      final MuscleVisualAggregationMode mode =
          MuscleVisualContract.aggregationModeForPeriod(TimePeriod.week);
      final Either<Failure, FatigueReport> result = await getMuscleFatigue();
      return result.map(
        (FatigueReport report) => <String, MuscleVisualData>{
          for (final String muscle in MuscleStimulus.allMuscleGroups)
            muscle: _fatigueVisual(
              muscle,
              report.muscles[muscle]?.shownPercent ?? 0,
              mode,
            ),
        },
      );
    } catch (e) {
      return Left(UnexpectedFailure('Failed to get fatigue visual data: $e'));
    }
  }

  static MuscleVisualData _fatigueVisual(
    String muscle,
    double percent,
    MuscleVisualAggregationMode mode,
  ) => percent <= 0
      ? MuscleVisualData.untrained(muscle, aggregationMode: mode)
      : MuscleVisualData.fromFatigue(
          muscleGroup: muscle,
          fatigue: percent,
          aggregationMode: mode,
        );

  Future<Either<Failure, Map<String, MuscleVisualData>>>
  _getMonthVisualData() async {
    try {
      final now = _clock.now();
      // Calendar-month window: 1st of month (local midnight) → today (inclusive).
      final monthStart = DateTime(now.year, now.month, 1);
      final todayStart = CalendarDay.startOfDay(now);

      // One GROUP BY query for every muscle's in-month total.
      final totalsResult = await muscleStimulusRepository
          .getTotalVolumeByMuscle(startDate: monthStart, endDate: todayStart);

      return Right(
        _buildRelativeVolumeData(
          _canonicalTotals(totalsResult),
          MuscleVisualContract.aggregationModeForPeriod(TimePeriod.month),
        ),
      );
    } catch (e) {
      return Left(UnexpectedFailure('Failed to get month visual data: $e'));
    }
  }

  Future<Either<Failure, Map<String, MuscleVisualData>>>
  _getAllTimeVisualData() async {
    try {
      // All-time: each muscle ranked by its lifetime total volume (Σ
      // daily_volume) relative to the most-trained muscle.  Previously used
      // peak single-day daily_stimulus; now uses total volume so heavier,
      // higher-rep muscles correctly outrank lower-volume muscles.
      // One GROUP BY query for every muscle's lifetime total.
      final totalsResult = await muscleStimulusRepository
          .getTotalVolumeByMuscle();

      return Right(
        _buildRelativeVolumeData(
          _canonicalTotals(totalsResult),
          MuscleVisualContract.aggregationModeForPeriod(TimePeriod.allTime),
        ),
      );
    } catch (e) {
      return Left(UnexpectedFailure('Failed to get all time visual data: $e'));
    }
  }

  /// Indexes one day's rows by muscle group. The table is unique on
  /// (owner, muscle, date), so no row is dropped.
  static Map<String, stimulus_entity.MuscleStimulus> _indexByMuscle(
    List<stimulus_entity.MuscleStimulus> rows,
  ) {
    return <String, stimulus_entity.MuscleStimulus>{
      for (final row in rows) row.muscleGroup: row,
    };
  }

  /// One total per canonical muscle group: a muscle with no rows counts as 0,
  /// keys outside [MuscleStimulus.allMuscleGroups] are ignored, and a read
  /// failure counts as no volume anywhere (every muscle renders untrained),
  /// as the old per-muscle reads did.
  static Map<String, double> _canonicalTotals(
    Either<Failure, Map<String, double>> totalsResult,
  ) {
    final totals = totalsResult.getOrElse(() => const <String, double>{});
    return <String, double>{
      for (final muscle in MuscleStimulus.allMuscleGroups)
        muscle: totals[muscle] ?? 0.0,
    };
  }

  /// Builds a relative-volume map: the muscle with the highest total is
  /// normalised to 1.0 (red); all others scale proportionally; 0-volume
  /// muscles render as [MuscleVisualData.untrained] (gray).
  ///
  /// Shared by All-time (full history) and Month (calendar-month window).
  Map<String, MuscleVisualData> _buildRelativeVolumeData(
    Map<String, double> totalsByMuscle,
    MuscleVisualAggregationMode mode,
  ) {
    final maxTotal = totalsByMuscle.values.fold<double>(
      0.0,
      (a, b) => b > a ? b : a,
    );
    // Avoid division by zero when no sets have ever been logged.
    final threshold = maxTotal > 0 ? maxTotal : 1.0;

    return {
      for (final entry in totalsByMuscle.entries)
        entry.key: entry.value <= 0
            ? MuscleVisualData.untrained(entry.key, aggregationMode: mode)
            : MuscleVisualData.fromStimulus(
                muscleGroup: entry.key,
                stimulus: entry.value,
                threshold: threshold,
                aggregationMode: mode,
              ),
    };
  }

  MuscleVisualData _buildVisualData({
    required String muscleGroup,
    required double stimulus,
    required double threshold,
    required MuscleVisualAggregationMode aggregationMode,
  }) {
    return MuscleVisualData.fromStimulus(
      muscleGroup: muscleGroup,
      stimulus: stimulus,
      threshold: threshold,
      aggregationMode: aggregationMode,
    );
  }

  Future<Either<Failure, Map<String, MuscleVisualData>>>
  getVisualDataForMuscles(TimePeriod period, List<String> muscleGroups) async {
    final allDataResult = await call(period);

    return allDataResult.fold((failure) => Left(failure), (allData) {
      final filteredData = <String, MuscleVisualData>{};

      for (final muscleGroup in muscleGroups) {
        if (allData.containsKey(muscleGroup)) {
          filteredData[muscleGroup] = allData[muscleGroup]!;
        }
      }

      return Right(filteredData);
    });
  }
}
