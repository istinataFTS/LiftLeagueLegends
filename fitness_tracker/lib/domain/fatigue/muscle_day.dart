import 'dart:math' as math;

import 'fatigue_constants.dart';
import 'fatigue_set.dart';
import 'set_effort.dart';
import 'training_day.dart';

/// One muscle's work on one training day (design rules 1–2).
class MuscleDay {
  MuscleDay({required this.muscle, required this.day});

  final String muscle;

  /// The training day, as its local midnight.
  final DateTime day;
  final List<_SetDose> _doses = <_SetDose>[];

  DateTime get firstAt => _doses.first.at;
  DateTime get lastAt => _doses.last.at;
  double get dose => _sum(_doses);

  /// The day's work done by [t], when more of it came later; null when the
  /// day had not started or was already over at [t].
  ({DateTime lastAt, double dose})? partBefore(DateTime t) {
    if (firstAt.isAfter(t) || !lastAt.isAfter(t)) return null;
    final Iterable<_SetDose> done = _doses.takeWhile(
      (_SetDose d) => !d.at.isAfter(t),
    );
    return (lastAt: done.last.at, dose: _sum(done));
  }

  static double _sum(Iterable<_SetDose> doses) =>
      doses.fold(0, (double sum, _SetDose d) => sum + d.dose);

  /// How much longer this day's recovery takes because the muscle had no
  /// sets in the 8 weeks before [day]; 1 when it had some.
  double newToItFactor = 1;

  /// The day's first set that can check recovery (design rule 6).
  RecoveryCheck? check;
}

class _SetDose {
  const _SetDose(this.at, this.dose);

  final DateTime at;
  final double dose;
}

/// A set that checks whether its muscle had recovered.
class RecoveryCheck {
  const RecoveryCheck({required this.set, required this.capacity});

  final FatigueSet set;

  /// The best from the 90 days before the set's training day.
  final double capacity;

  /// Reps the set should reach at its weight and picked effort.
  double get expectedReps =>
      SetEffort.possibleReps(capacity: capacity, weight: set.weight) -
      SetEffort.pickerRepsLeft(set.intensity);
}

class MuscleDays {
  const MuscleDays._();

  /// Groups [sets] (sorted by `performedAt`) into muscle-days. A set's
  /// effort is judged against the exercise's history from earlier days.
  /// [hasOlderSets]: the player also has sets from before [sets].
  static List<MuscleDay> build(
    List<FatigueSet> sets, {
    bool hasOlderSets = false,
  }) {
    final Map<String, List<_Capacity>> history = <String, List<_Capacity>>{};
    final Map<String, DateTime> lastDayByMuscle = <String, DateTime>{};
    final List<MuscleDay> result = <MuscleDay>[];

    final List<DateTime> days = <DateTime>[
      for (final FatigueSet s in sets) TrainingDay.of(s.performedAt),
    ];

    int start = 0;
    while (start < sets.length) {
      final DateTime day = days[start];
      int end = start;
      while (end < sets.length && days[end] == day) {
        end++;
      }
      final List<FatigueSet> daySets = sets.sublist(start, end);
      start = end;

      final Map<String, double> topWeight = <String, double>{};
      for (final FatigueSet s in daySets) {
        topWeight[s.exerciseId] = math.max(
          topWeight[s.exerciseId] ?? 0.0,
          s.weight,
        );
      }

      final Map<String, double?> bestBefore = <String, double?>{};
      final Map<String, MuscleDay> today = <String, MuscleDay>{};
      for (final FatigueSet s in daySets) {
        final double? capacity = bestBefore.putIfAbsent(
          _key(s),
          () => _best(history[_key(s)], day),
        );
        final double repsLeft = SetEffort.repsLeft(
          weight: s.weight,
          reps: s.reps,
          intensity: s.intensity,
          capacity: capacity,
          dayTopWeight: topWeight[s.exerciseId]!,
        );
        final double base =
            SetEffort.effort(repsLeft) * SetEffort.repsFactor(s.reps);
        if (base <= 0) continue;
        for (final MapEntry<String, double> share in s.shares.entries) {
          if (share.value <= 0) continue;
          final double stretch = s.stretched.contains(share.key)
              ? FatigueConstants.stretchFactor
              : 1;
          final MuscleDay muscleDay = today.putIfAbsent(
            share.key,
            () => MuscleDay(muscle: share.key, day: day),
          );
          muscleDay._doses.add(
            _SetDose(s.performedAt, share.value * base * stretch),
          );
          if (muscleDay.check == null &&
              share.value >= 1.0 &&
              s.intensity >= FatigueConstants.checkMinIntensity &&
              capacity != null) {
            muscleDay.check = RecoveryCheck(set: s, capacity: capacity);
          }
        }
      }

      final DateTime gapStart = _daysBefore(
        day,
        FatigueConstants.newToItGap.inDays,
      );
      final bool isPastKnown = hasOlderSets || days.first.isBefore(gapStart);
      for (final MuscleDay muscleDay in today.values) {
        final DateTime? previous = lastDayByMuscle[muscleDay.muscle];
        final bool recentlyTrained =
            previous != null && !previous.isBefore(gapStart);
        muscleDay.newToItFactor = recentlyTrained
            ? 1
            : isPastKnown
            ? FatigueConstants.newToItFactor
            : FatigueConstants.unknownPastFactor;
        lastDayByMuscle[muscleDay.muscle] = day;
        result.add(muscleDay);
      }

      for (final FatigueSet s in daySets) {
        (history[_key(s)] ??= <_Capacity>[]).add(
          _Capacity(
            day,
            SetEffort.capacity(
              weight: s.weight,
              reps: s.reps,
              intensity: s.intensity,
            ),
          ),
        );
      }
    }
    return result;
  }

  /// Weighted and bodyweight sets of one exercise keep separate bests.
  static String _key(FatigueSet s) =>
      '${s.exerciseId}|${s.weight > 0 ? 'weighted' : 'bodyweight'}';

  static DateTime _daysBefore(DateTime day, int days) =>
      DateTime(day.year, day.month, day.day - days);

  static double? _best(List<_Capacity>? entries, DateTime day) {
    if (entries == null) return null;
    final DateTime from = _daysBefore(
      day,
      FatigueConstants.historyWindow.inDays,
    );
    double? best;
    for (final _Capacity c in entries) {
      if (c.day.isBefore(from)) continue;
      if (best == null || c.value > best) best = c.value;
    }
    return best;
  }
}

class _Capacity {
  const _Capacity(this.day, this.value);

  final DateTime day;
  final double value;
}
