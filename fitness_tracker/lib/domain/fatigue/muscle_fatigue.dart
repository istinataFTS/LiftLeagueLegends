import 'package:equatable/equatable.dart';

import 'fatigue_constants.dart';

/// One muscle's fatigue at a moment.
class MuscleFatigue extends Equatable {
  const MuscleFatigue({
    required this.muscle,
    required this.shownPercent,
    required this.slowPercent,
    required this.hoursUntilReady,
    required this.isOverreached,
    this.quickPercent = 0,
    this.lastWorkedAt,
    this.lastAdjustedAt,
  });

  final String muscle;

  /// What the figure shows: slow part plus quick part, at most 100.
  final double shownPercent;

  /// The repair still to do; readiness looks only at this.
  final double slowPercent;

  /// Tiredness straight after training, on top of [slowPercent].
  final double quickPercent;
  final double hoursUntilReady;
  final bool isOverreached;

  /// The last set that worked this muscle (warm-ups excluded).
  final DateTime? lastWorkedAt;
  final DateTime? lastAdjustedAt;

  bool get isReady => slowPercent <= FatigueConstants.readyPercent;

  @override
  List<Object?> get props => <Object?>[
    muscle,
    shownPercent,
    slowPercent,
    quickPercent,
    hoursUntilReady,
    isOverreached,
    lastWorkedAt,
    lastAdjustedAt,
  ];
}

/// Every muscle's fatigue and the player's recovery speed at [at].
class FatigueReport extends Equatable {
  const FatigueReport({
    required this.at,
    required this.muscles,
    required this.personalSpeed,
  });

  final DateTime at;

  /// One entry per canonical muscle.
  final Map<String, MuscleFatigue> muscles;

  /// 1.0 = the formula; 0.8 = 20% faster; 1.5 = 50% slower.
  final double personalSpeed;

  @override
  List<Object?> get props => <Object?>[at, muscles, personalSpeed];
}
