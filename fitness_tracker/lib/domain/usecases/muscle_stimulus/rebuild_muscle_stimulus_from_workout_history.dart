import 'package:dartz/dartz.dart';
import 'package:uuid/data.dart';
import 'package:uuid/rng.dart';
import 'package:uuid/uuid.dart';

import '../../../core/enums/data_source_preference.dart';
import '../../../core/errors/failures.dart';
import '../../../core/time/clock.dart';
import '../../../core/time/system_clock.dart';
import '../../../core/utils/calendar_day.dart';
import '../../entities/muscle_stimulus.dart';
import '../../entities/stimulus_calculation_rules.dart';
import '../../entities/workout_set.dart';
import '../../repositories/muscle_stimulus_repository.dart';
import '../../repositories/workout_set_repository.dart';
import 'calculate_muscle_stimulus.dart';

class RebuildMuscleStimulusFromWorkoutHistory {
  RebuildMuscleStimulusFromWorkoutHistory({
    required this.workoutSetRepository,
    required this.muscleStimulusRepository,
    required this.calculateMuscleStimulus,
    Clock clock = const SystemClock(),
  }) : _clock = clock;

  final WorkoutSetRepository workoutSetRepository;
  final MuscleStimulusRepository muscleStimulusRepository;
  final CalculateMuscleStimulus calculateMuscleStimulus;
  final Clock _clock;

  /// Ids for derived rows that are thrown away and rebuilt on every sync,
  /// one per muscle per day of history — thousands of them. The default
  /// generator makes four reads of the system's secure random source per id,
  /// and that cost about 30 ms on the UI thread on a Galaxy S22 Ultra: a
  /// freeze at the end of every sync, felt as a scroll hitch. These ids have
  /// to be unique, not unguessable.
  final Uuid _uuid = Uuid(goptions: GlobalOptions(MathRNG()));

  /// Rebuilds all muscle stimulus records for [userId] from their full workout
  /// history.  Only the records belonging to [userId] are cleared and
  /// re-generated — other users' data is never touched.
  Future<Either<Failure, void>> call(String userId) async {
    final workoutSetsResult = await workoutSetRepository.getAllSets(
      sourcePreference: DataSourcePreference.localOnly,
    );

    return workoutSetsResult.fold((failure) async => Left(failure), (
      workoutSets,
    ) async {
      final recordsResult = await _buildRecords(userId, workoutSets);

      return recordsResult.fold(
        (failure) async => Left(failure),
        // One transaction: clears only this user's rows (other profiles stay
        // intact) and writes the rebuilt ones. A year of history is one
        // write instead of thousands of awaited single-row inserts, and a
        // reader never sees a half-rebuilt table.
        (records) async =>
            muscleStimulusRepository.replaceStimulusForUser(userId, records),
      );
    });
  }

  Future<Either<Failure, List<MuscleStimulus>>> _buildRecords(
    String userId,
    List<WorkoutSet> workoutSets,
  ) async {
    if (workoutSets.isEmpty) {
      return const Right(<MuscleStimulus>[]);
    }

    final sortedSets = [...workoutSets]
      ..sort((a, b) {
        final dateCompare = a.date.compareTo(b.date);
        if (dateCompare != 0) {
          return dateCompare;
        }
        return a.createdAt.compareTo(b.createdAt);
      });

    final dailyStimulusByDate = <DateTime, Map<String, double>>{};
    final lastSetByDate = <DateTime, Map<String, _StimulusSetMeta>>{};
    final dailyVolumeByDate = <DateTime, Map<String, double>>{};
    final dailyFatigueGainByDate = <DateTime, Map<String, double>>{};

    // Memoised factors: at most one DB round-trip per distinct exerciseId.
    // The same factor map is used to compute both daily_stimulus and
    // daily_volume so we never fetch factors twice for the same exercise.
    final factorCache = <String, Map<String, double>>{};

    for (final workoutSet in sortedSets) {
      // Fetch and cache factors the first time we see each exerciseId.
      if (!factorCache.containsKey(workoutSet.exerciseId)) {
        final factorResult = await calculateMuscleStimulus.factorsForExercise(
          workoutSet.exerciseId,
        );
        if (factorResult.isLeft()) {
          return Left(
            factorResult.swap().getOrElse(
              () => const UnexpectedFailure('Failed to get muscle factors'),
            ),
          );
        }
        factorCache[workoutSet.exerciseId] = factorResult.getOrElse(
          () => const {},
        );
      }
      final factors = factorCache[workoutSet.exerciseId]!;

      final day = CalendarDay.startOfDay(workoutSet.date);
      final dayStimulus = dailyStimulusByDate.putIfAbsent(
        day,
        () => <String, double>{},
      );
      final dayLastSet = lastSetByDate.putIfAbsent(
        day,
        () => <String, _StimulusSetMeta>{},
      );
      final dayVolume = dailyVolumeByDate.putIfAbsent(
        day,
        () => <String, double>{},
      );
      final dayFatigueGain = dailyFatigueGainByDate.putIfAbsent(
        day,
        () => <String, double>{},
      );

      for (final entry in factors.entries) {
        // Stimulus: identical math to CalculateMuscleStimulus.calculateForSet.
        final stimulus = StimulusCalculationRules.calculateSetStimulus(
          sets: 1,
          intensity: workoutSet.intensity,
          exerciseFactor: entry.value,
        );
        dayStimulus[entry.key] = (dayStimulus[entry.key] ?? 0.0) + stimulus;

        final existingMeta = dayLastSet[entry.key];
        if (existingMeta == null ||
            workoutSet.date.millisecondsSinceEpoch >= existingMeta.timestamp) {
          dayLastSet[entry.key] = _StimulusSetMeta(
            timestamp: workoutSet.date.millisecondsSinceEpoch,
            stimulus: stimulus,
          );
        }

        // Volume: Σ effectiveLoad × reps × factor (intensity not part of
        // volume). effectiveLoad adds the bodyweight floor so bodyweight sets
        // count toward Month/All-time volume, consistent with fatigue.
        dayVolume[entry.key] =
            (dayVolume[entry.key] ?? 0.0) +
            StimulusCalculationRules.effectiveLoad(workoutSet.weight) *
                workoutSet.reps *
                entry.value;

        // Fatigue: per-set gain accumulated into daily total.
        dayFatigueGain[entry.key] =
            (dayFatigueGain[entry.key] ?? 0.0) +
            StimulusCalculationRules.fatigueGain(
              weight: workoutSet.weight,
              reps: workoutSet.reps,
              intensity: workoutSet.intensity,
              muscleFactor: entry.value,
            );
      }
    }

    final earliestDay = CalendarDay.startOfDay(sortedSets.first.date);
    final latestWorkoutDay = CalendarDay.startOfDay(sortedSets.last.date);
    final today = CalendarDay.startOfDay(_clock.now());
    final finalDay = latestWorkoutDay.isAfter(today) ? latestWorkoutDay : today;

    final records = <MuscleStimulus>[];
    final previousRollingLoad = <String, double>{};
    final latestSetMeta = <String, _StimulusSetMeta>{};
    final runningFatigue = <String, double>{};
    final fatigueLastSetDay = <String, DateTime>{};

    // Step with CalendarDay.nextDay (component-based) rather than
    // `day.add(const Duration(days: 1))` (elapsed-time-based).  Across a
    // DST spring-forward a calendar day is only 23 h long, so the 24-h
    // Duration would land the loop variable at 01:00 instead of midnight.
    // The per-day aggregation maps are keyed by local midnight, so a 01:00
    // key never matches and every post-transition day's stimulus silently
    // collapses to 0.  Component arithmetic always re-normalises to midnight.
    // See KNOWN_ISSUES.md #muscle-stimulus-rebuild-dst-day-iteration.
    for (
      DateTime day = earliestDay;
      !day.isAfter(finalDay);
      day = CalendarDay.nextDay(day)
    ) {
      final dayStimulus = dailyStimulusByDate[day] ?? const <String, double>{};
      final dayLastSet =
          lastSetByDate[day] ?? const <String, _StimulusSetMeta>{};
      final dayVolume = dailyVolumeByDate[day] ?? const <String, double>{};
      final dayFatigueGain =
          dailyFatigueGainByDate[day] ?? const <String, double>{};

      final musclesForDay = <String>{
        ...previousRollingLoad.keys,
        ...dayStimulus.keys,
        ...dayLastSet.keys,
      };

      for (final muscleGroup in musclesForDay) {
        final stimulus = dayStimulus[muscleGroup] ?? 0.0;
        final rollingWeeklyLoad =
            StimulusCalculationRules.calculateRollingWeeklyLoad(
              previousWeeklyLoad: previousRollingLoad[muscleGroup] ?? 0.0,
              dailyStimulus: stimulus,
            );

        final latestForDay = dayLastSet[muscleGroup];
        if (latestForDay != null) {
          latestSetMeta[muscleGroup] = latestForDay;
        }

        final carriedMeta = latestSetMeta[muscleGroup];

        // Fatigue accumulation: decay from last-set day then add today's gain.
        final gain = dayFatigueGain[muscleGroup] ?? 0.0;
        if (gain > 0) {
          final lastDay = fatigueLastSetDay[muscleGroup];
          final decayed = lastDay == null
              ? 0.0
              : StimulusCalculationRules.decayFatigue(
                  runningFatigue[muscleGroup] ?? 0.0,
                  CalendarDay.calendarDaysBetween(lastDay, day),
                );
          runningFatigue[muscleGroup] =
              StimulusCalculationRules.accumulateFatigue(decayed, gain);
          fatigueLastSetDay[muscleGroup] = day;
        }
        // Carry-forward days store the at-last-set value (decay applied at read).
        final fatigueForRow = runningFatigue[muscleGroup] ?? 0.0;

        records.add(
          MuscleStimulus(
            id: _uuid.v4(),
            ownerUserId: userId,
            muscleGroup: muscleGroup,
            date: day,
            dailyStimulus: stimulus,
            rollingWeeklyLoad: rollingWeeklyLoad,
            lastSetTimestamp: carriedMeta?.timestamp,
            lastSetStimulus: carriedMeta?.stimulus,
            // Carry-forward (gap) days have no workout — volume stays 0.0.
            dailyVolume: dayVolume[muscleGroup] ?? 0.0,
            fatigueScore: fatigueForRow,
            fatigueAnchorTimestamp:
                fatigueLastSetDay[muscleGroup]?.millisecondsSinceEpoch,
            createdAt: day,
            updatedAt: day,
          ),
        );

        previousRollingLoad[muscleGroup] = rollingWeeklyLoad;
      }
    }

    return Right(records);
  }
}

class _StimulusSetMeta {
  const _StimulusSetMeta({required this.timestamp, required this.stimulus});

  final int timestamp;
  final double stimulus;
}
