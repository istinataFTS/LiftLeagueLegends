import 'dart:math' as math;

import 'fatigue_constants.dart';

/// How hard one set was and how much it counts (design rule 1).
class SetEffort {
  const SetEffort._();

  /// 0.7 × 90 is 62.99999999999999 in binary; far below any real plate.
  static const double _rounding = 1e-6;

  /// Reps left the picker's [intensity] (0 Warm-up … 5 Max) stands for.
  static int pickerRepsLeft(int intensity) =>
      FatigueConstants.pickerRepsLeft[intensity.clamp(0, 5)];

  /// What one set says you can do on its exercise: an estimated max for a
  /// weighted set (Epley), the most reps for a bodyweight set (weight 0).
  /// Credits at most [FatigueConstants.maxRepsLeftCredit] reps left.
  static double capacity({
    required double weight,
    required int reps,
    required int intensity,
  }) {
    final int credit = math.min(
      pickerRepsLeft(intensity),
      FatigueConstants.maxRepsLeftCredit,
    );
    final int repsInTank = reps + credit;
    return weight > 0 ? weight * (1 + repsInTank / 30) : repsInTank.toDouble();
  }

  /// Reps a set at [weight] could reach, given [capacity] from history.
  static double possibleReps({
    required double capacity,
    required double weight,
  }) => weight > 0 ? 30 * (capacity / weight - 1) : capacity;

  /// Reps left in a set: the harder (smaller) of the picker and the
  /// estimate. [capacity] is null when the exercise has no history;
  /// [dayTopWeight] is the day's heaviest set on the same exercise.
  static double repsLeft({
    required double weight,
    required int reps,
    required int intensity,
    required double? capacity,
    required double dayTopWeight,
  }) {
    final double picker = pickerRepsLeft(intensity).toDouble();
    final double reading;
    if (capacity != null) {
      reading = math.max(
        0.0,
        possibleReps(capacity: capacity, weight: weight) - reps,
      );
    } else if (weight > 0 &&
        weight <=
            FatigueConstants.warmUpShareOfTopSet * dayTopWeight + _rounding) {
      reading = FatigueConstants.pickerRepsLeft.first.toDouble();
    } else {
      reading = FatigueConstants.noHistoryRepsLeft.toDouble();
    }
    return math.min(picker, reading);
  }

  /// Effort weight for [repsLeft] (rounded to whole reps).
  static double effort(double repsLeft) {
    final int index = repsLeft.round();
    const List<double> table = FatigueConstants.effortByRepsLeft;
    return index < table.length ? table[index] : 0;
  }

  /// Heavy low-rep sets tire less, high-rep sets more (§3).
  static double repsFactor(int reps) {
    if (reps <= 5) return 0.6;
    if (reps <= 12) return 1.0;
    if (reps <= 20) return 1.15;
    return 1.3;
  }
}
