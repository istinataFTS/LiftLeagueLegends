import 'dart:math' as math;

import 'fatigue_constants.dart';

/// Recovery time and the slow part's percent (design rules 3–4).
class Recovery {
  const Recovery._();

  /// Hours until a muscle is ready after a training day with total [dose].
  static double hours({
    required double dose,
    double speed = 1.0,
    bool newToIt = false,
  }) {
    if (dose <= 0) return 0;
    return FatigueConstants.baseline *
        speed *
        (newToIt ? FatigueConstants.newToItFactor : 1) *
        FatigueConstants.studyHoursCeiling *
        (1 - math.exp(-dose / FatigueConstants.doseScale));
  }

  /// The slow part's percent while [hoursLeft] hours of repair are left.
  static double slowPercentFor(double hoursLeft) =>
      FatigueConstants.readyPercent +
      (100 - FatigueConstants.readyPercent) *
          hoursLeft /
          FatigueConstants.hoursAtFull;

  /// Hours of repair left at [percent]; none at or below the ready line.
  static double hoursLeftFor(double percent) {
    if (percent <= FatigueConstants.readyPercent) return 0;
    return (percent - FatigueConstants.readyPercent) /
        (100 - FatigueConstants.readyPercent) *
        FatigueConstants.hoursAtFull;
  }
}
