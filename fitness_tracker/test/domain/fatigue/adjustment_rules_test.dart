import 'package:fitness_tracker/domain/fatigue/adjustment_rules.dart';
import 'package:fitness_tracker/domain/fatigue/muscle_fatigue.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final DateTime now = DateTime(2026, 12, 20, 12);

  MuscleFatigue chest({
    double slow = 30,
    Duration? trainedAgo = const Duration(days: 2),
    Duration? adjustedAgo,
  }) => MuscleFatigue(
    muscle: 'chest',
    shownPercent: slow,
    slowPercent: slow,
    hoursUntilReady: 0,
    isOverreached: false,
    lastWorkedAt: trainedAgo == null ? null : now.subtract(trainedAgo),
    lastAdjustedAt: adjustedAgo == null ? null : now.subtract(adjustedAgo),
  );

  test('allowed: up to −10 / +20', () {
    final AdjustmentOption o = AdjustmentRules.optionFor(chest(), now);
    expect(o.isAllowed, isTrue);
    expect(o.maxRemove, 10);
    expect(o.maxAdd, 20);
    expect(o.allows(-10), isTrue);
    expect(o.allows(20), isTrue);
    expect(o.allows(-11), isFalse);
    expect(o.allows(21), isFalse);
    expect(o.allows(0), isFalse);
  });

  test('never below 0% or above 100%', () {
    expect(AdjustmentRules.optionFor(chest(slow: 3.4), now).maxRemove, 4);
    expect(AdjustmentRules.optionFor(chest(slow: 95), now).maxAdd, 5);
    expect(AdjustmentRules.optionFor(chest(slow: 0), now).maxRemove, 0);
  });

  test('only within 7 days of the last set', () {
    expect(
      AdjustmentRules.optionFor(
        chest(trainedAgo: const Duration(days: 7)),
        now,
      ).isAllowed,
      isTrue,
    );
    final AdjustmentOption o = AdjustmentRules.optionFor(
      chest(trainedAgo: const Duration(days: 7, minutes: 1)),
      now,
    );
    expect(o.block, AdjustmentBlock.notTrainedRecently);
    expect(
      AdjustmentRules.optionFor(chest(trainedAgo: null), now).block,
      AdjustmentBlock.notTrainedRecently,
    );
  });

  test('once every 7 days per muscle', () {
    final AdjustmentOption o = AdjustmentRules.optionFor(
      chest(adjustedAgo: const Duration(days: 3)),
      now,
    );
    expect(o.block, AdjustmentBlock.usedRecently);
    expect(o.nextAllowedAt, now.add(const Duration(days: 4)));
    expect(
      AdjustmentRules.optionFor(
        chest(adjustedAgo: const Duration(days: 7)),
        now,
      ).isAllowed,
      isTrue,
    );
  });
}
