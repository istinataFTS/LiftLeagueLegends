import 'dart:math' as math;

import 'package:equatable/equatable.dart';

import 'fatigue_constants.dart';
import 'muscle_fatigue.dart';

enum AdjustmentBlock { notTrainedRecently, usedRecently, nothingToChange }

/// What a manual adjustment may do to one muscle now (design rule 5).
class AdjustmentOption extends Equatable {
  const AdjustmentOption.allowed({
    required this.maxRemove,
    required this.maxAdd,
  }) : block = null,
       nextAllowedAt = null;

  const AdjustmentOption.blocked(
    AdjustmentBlock this.block, {
    this.nextAllowedAt,
  }) : maxRemove = 0,
       maxAdd = 0;

  final int maxRemove;
  final int maxAdd;
  final AdjustmentBlock? block;

  /// When [AdjustmentBlock.usedRecently] lifts.
  final DateTime? nextAllowedAt;

  bool get isAllowed => block == null;

  bool allows(int delta) =>
      isAllowed && delta != 0 && delta >= -maxRemove && delta <= maxAdd;

  @override
  List<Object?> get props => <Object?>[maxRemove, maxAdd, block, nextAllowedAt];
}

class AdjustmentRules {
  const AdjustmentRules._();

  static AdjustmentOption optionFor(MuscleFatigue muscle, DateTime now) {
    final DateTime? worked = muscle.lastWorkedAt;
    if (worked == null ||
        now.difference(worked) > FatigueConstants.adjustableAfterTraining) {
      return const AdjustmentOption.blocked(AdjustmentBlock.notTrainedRecently);
    }
    final DateTime? adjusted = muscle.lastAdjustedAt;
    if (adjusted != null &&
        now.difference(adjusted) < FatigueConstants.adjustmentCooldown) {
      return AdjustmentOption.blocked(
        AdjustmentBlock.usedRecently,
        nextAllowedAt: adjusted.add(FatigueConstants.adjustmentCooldown),
      );
    }
    final int maxAdd = math.min(
      FatigueConstants.maxAddPoints,
      (100 - muscle.slowPercent).floor(),
    );
    final int maxRemove = math.min(
      FatigueConstants.maxRemovePoints,
      muscle.slowPercent.ceil(),
    );
    if (maxAdd <= 0 && maxRemove <= 0) {
      return const AdjustmentOption.blocked(AdjustmentBlock.nothingToChange);
    }
    return AdjustmentOption.allowed(maxRemove: maxRemove, maxAdd: maxAdd);
  }
}
