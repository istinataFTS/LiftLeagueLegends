import 'package:fitness_tracker/domain/entities/fatigue_adjustment.dart';
import 'package:fitness_tracker/domain/fatigue/fatigue_constants.dart';
import 'package:fitness_tracker/domain/fatigue/fatigue_engine.dart';
import 'package:fitness_tracker/domain/fatigue/fatigue_set.dart';
import 'package:fitness_tracker/domain/fatigue/muscle_fatigue.dart';
import 'package:fitness_tracker/domain/fatigue/recovery.dart';
import 'package:flutter_test/flutter_test.dart';

Duration hours(double h) =>
    Duration(microseconds: (h * Duration.microsecondsPerHour).round());

FatigueSet bench(
  DateTime at, {
  double weight = 90,
  int reps = 8,
  int intensity = 4,
  Map<String, double> shares = const <String, double>{'chest': 1.0},
  Set<String> stretched = const <String>{},
  String exercise = 'bench',
}) => FatigueSet(
  exerciseId: exercise,
  performedAt: at,
  weight: weight,
  reps: reps,
  intensity: intensity,
  shares: shares,
  stretched: stretched,
);

/// One max-effort 100 × 5 on 1 Dec: an estimated max of 116.7 kg, so a
/// 90 × 8 later leaves 0.89 reps — one rep left, a hard set (1.0). Chest is
/// recovered from it long before 8 Dec, and 8 Dec is not "new to it".
List<FatigueSet> history() => <FatigueSet>[
  bench(DateTime(2026, 12, 1, 10), weight: 100, reps: 5, intensity: 5),
];

List<FatigueSet> setsAt(DateTime start, int count, {int intensity = 4}) =>
    <FatigueSet>[
      for (int i = 0; i < count; i++)
        bench(start.add(Duration(minutes: 5 * i)), intensity: intensity),
    ];

MuscleFatigue chestAt(
  List<FatigueSet> sets,
  DateTime now, {
  List<FatigueAdjustment> adjustments = const <FatigueAdjustment>[],
}) => FatigueEngine.run(
  sets: sets,
  adjustments: adjustments,
  now: now,
).muscles['chest']!;

void main() {
  final DateTime day = DateTime(2026, 12, 8, 10);

  group('one training day', () {
    final List<FatigueSet> sets = <FatigueSet>[...history(), ...setsAt(day, 6)];
    final DateTime last = day.add(const Duration(minutes: 25));
    final double due = Recovery.hours(dose: 6);

    test('six hard sets need 64 h and land on 5% exactly then', () {
      expect(chestAt(sets, last).hoursUntilReady, closeTo(due, 1e-6));
      expect(chestAt(sets, last.add(hours(due))).slowPercent, closeTo(5, 1e-3));
      // The due moment isn't a whole microsecond; one later is past it.
      final DateTime past = last
          .add(hours(due))
          .add(const Duration(microseconds: 1));
      expect(chestAt(sets, past).isReady, isTrue);
      expect(chestAt(sets, last.add(hours(due - 0.5))).isReady, isFalse);
    });

    test('a heavy set picked Warm-up still counts by its estimate', () {
      final List<FatigueSet> warmUps = <FatigueSet>[
        ...history(),
        ...setsAt(day, 6, intensity: 0),
      ];
      expect(chestAt(warmUps, last).hoursUntilReady, closeTo(due, 1e-6));
    });

    test('sets after now are ignored', () {
      expect(
        chestAt(sets, day.subtract(const Duration(minutes: 1))).hoursUntilReady,
        0,
      );
    });

    test('a muscle nothing worked reports 0', () {
      final MuscleFatigue calves = FatigueEngine.run(
        sets: sets,
        adjustments: const <FatigueAdjustment>[],
        now: last,
      ).muscles['calves']!;
      expect(calves.shownPercent, 0);
      expect(calves.lastWorkedAt, isNull);
    });
  });

  test('a 01:00 set belongs to the day before', () {
    final List<FatigueSet> sets = <FatigueSet>[
      ...history(),
      bench(DateTime(2026, 12, 8, 22)),
      bench(DateTime(2026, 12, 9, 1)),
    ];
    expect(
      chestAt(sets, DateTime(2026, 12, 9, 1)).hoursUntilReady,
      closeTo(Recovery.hours(dose: 2), 1e-6),
    );
  });

  group('several days (Max sets: 1.5 each, whatever the history)', () {
    List<FatigueSet> daily(int days, int setsPerDay) => <FatigueSet>[
      ...history(),
      for (int d = 0; d < days; d++)
        ...setsAt(day.add(Duration(days: d)), setsPerDay, intensity: 5),
    ];
    DateTime lastOf(int dayIndex, int setsPerDay) => day
        .add(Duration(days: dayIndex))
        .add(Duration(minutes: 5 * (setsPerDay - 1)));

    test('training before recovery adds the new hours on top', () {
      final double h = Recovery.hours(dose: 6);
      expect(
        chestAt(daily(2, 4), lastOf(1, 4)).hoursUntilReady,
        closeTo(h - 24 + h, 1e-6),
      );
    });

    test('a day that recovers within 24 h never piles up', () {
      final double h = Recovery.hours(dose: 1.5);
      expect(h, lessThan(24));
      expect(
        chestAt(daily(30, 1), lastOf(29, 1)).hoursUntilReady,
        closeTo(h, 1e-6),
      );
    });

    test('four Max sets a day reach overreached on day 3 and stay', () {
      expect(chestAt(daily(2, 4), lastOf(1, 4)).isOverreached, isFalse);
      expect(chestAt(daily(3, 4), lastOf(2, 4)).isOverreached, isTrue);
      expect(chestAt(daily(3, 4), lastOf(2, 4)).shownPercent, 100);
      final MuscleFatigue day4 = chestAt(daily(4, 4), lastOf(3, 4));
      expect(day4.isOverreached, isTrue);
      expect(day4.hoursUntilReady, closeTo(121, 1e-6));
      expect(
        chestAt(daily(4, 4), lastOf(3, 4).add(hours(120))).isOverreached,
        isTrue,
      );
      expect(
        chestAt(daily(4, 4), lastOf(3, 4).add(hours(121))).isOverreached,
        isFalse,
      );
    });
  });

  group('new to it', () {
    FatigueSet squat(int daysBefore) => bench(
      day.subtract(Duration(days: daysBefore)),
      exercise: 'squat',
      shares: const <String, double>{'quads': 1.0},
    );

    test('a player new to the app: × 1.25, their past is unknown', () {
      expect(
        chestAt(<FatigueSet>[bench(day, intensity: 5)], day).hoursUntilReady,
        closeTo(Recovery.hours(dose: 1.5) * 1.25, 1e-6),
      );
      // Logging for less than 8 weeks says nothing about the time before.
      expect(
        chestAt(<FatigueSet>[
          squat(55),
          bench(day, intensity: 5),
        ], day).hoursUntilReady,
        closeTo(Recovery.hours(dose: 1.5) * 1.25, 1e-6),
      );
    });

    test('8 weeks of logging without the muscle: × 1.5', () {
      expect(
        chestAt(<FatigueSet>[
          squat(57),
          bench(day, intensity: 5),
        ], day).hoursUntilReady,
        closeTo(Recovery.hours(dose: 1.5) * 1.5, 1e-6),
      );
    });

    test('back after a break longer than the sets read: × 1.5', () {
      expect(
        FatigueEngine.run(
          sets: <FatigueSet>[bench(day, intensity: 5)],
          hasOlderSets: true,
          adjustments: const <FatigueAdjustment>[],
          now: day,
        ).muscles['chest']!.hoursUntilReady,
        closeTo(Recovery.hours(dose: 1.5) * 1.5, 1e-6),
      );
    });

    test('a chest day 30 days before: × 1', () {
      final List<FatigueSet> sets = <FatigueSet>[
        bench(day.subtract(const Duration(days: 30)), intensity: 5),
        bench(day, intensity: 5),
      ];
      expect(
        chestAt(sets, day).hoursUntilReady,
        closeTo(Recovery.hours(dose: 1.5), 1e-6),
      );
    });

    test('a chest day 60 days before: × 1.5 again', () {
      final List<FatigueSet> sets = <FatigueSet>[
        bench(day.subtract(const Duration(days: 60)), intensity: 5),
        bench(day, intensity: 5),
      ];
      expect(
        chestAt(sets, day).hoursUntilReady,
        closeTo(Recovery.hours(dose: 1.5) * 1.5, 1e-6),
      );
    });
  });

  test('a deep-stretch exercise counts × 1.3 for its muscle', () {
    final FatigueSet rdl = FatigueSet(
      exerciseId: 'rdl',
      performedAt: day,
      weight: 100,
      reps: 8,
      intensity: 5,
      shares: const <String, double>{'hamstrings': 1.0, 'glutes': 0.5},
      stretched: const <String>{'hamstrings'},
    );
    final FatigueReport report = FatigueEngine.run(
      sets: <FatigueSet>[rdl],
      adjustments: const <FatigueAdjustment>[],
      now: day,
    );
    expect(
      report.muscles['hamstrings']!.hoursUntilReady,
      closeTo(
        Recovery.hours(
          dose: 1.5 * 1.3,
          newToItFactor: FatigueConstants.unknownPastFactor,
        ),
        1e-6,
      ),
    );
    expect(
      report.muscles['glutes']!.hoursUntilReady,
      closeTo(
        Recovery.hours(
          dose: 0.75,
          newToItFactor: FatigueConstants.unknownPastFactor,
        ),
        1e-6,
      ),
    );
  });

  group('manual adjustments', () {
    final List<FatigueSet> sets = <FatigueSet>[
      ...history(),
      ...setsAt(day, 4, intensity: 5),
    ];
    final DateTime last = day.add(const Duration(minutes: 15));
    final DateTime later = last.add(const Duration(hours: 24));

    FatigueAdjustment adjust(int delta, DateTime at) => FatigueAdjustment(
      id: 'a-$delta',
      muscle: 'chest',
      deltaPoints: delta,
      madeAt: at,
    );

    test('removing 10 points lowers the slow part by 10 at that moment', () {
      final double before = chestAt(sets, later).slowPercent;
      final MuscleFatigue after = chestAt(
        sets,
        later,
        adjustments: <FatigueAdjustment>[adjust(-10, later)],
      );
      expect(after.slowPercent, closeTo(before - 10, 1e-6));
      expect(after.lastAdjustedAt, later);
    });

    test('adding 20 to a recovered muscle makes it not ready', () {
      final DateTime rested = last.add(const Duration(days: 4));
      expect(chestAt(sets, rested).isReady, isTrue);
      final MuscleFatigue after = chestAt(
        sets,
        rested,
        adjustments: <FatigueAdjustment>[adjust(20, rested)],
      );
      expect(after.slowPercent, closeTo(20, 1e-6));
      expect(after.isReady, isFalse);
    });

    test('made at the same moment as the last set, it acts on that set '
        'too', () {
      final double before = chestAt(sets, last).slowPercent;
      final MuscleFatigue after = chestAt(
        sets,
        last,
        adjustments: <FatigueAdjustment>[adjust(-10, last)],
      );
      expect(after.slowPercent, closeTo(before - 10, 1e-6));
    });

    group('between two chest sessions of one training day', () {
      final List<FatigueSet> morning = <FatigueSet>[
        ...history(),
        ...setsAt(day, 4, intensity: 5),
      ];
      final DateTime noon = day.add(const Duration(hours: 2));
      final DateTime evening = day.add(const Duration(hours: 8));
      final List<FatigueSet> both = <FatigueSet>[
        ...morning,
        bench(evening, intensity: 5),
      ];

      test('removing 10 points still counts after the evening set', () {
        final double without = chestAt(both, evening).slowPercent;
        final MuscleFatigue after = chestAt(
          both,
          evening,
          adjustments: <FatigueAdjustment>[adjust(-10, noon)],
        );
        expect(after.slowPercent, closeTo(without - 10, 1e-6));
        expect(after.lastAdjustedAt, noon);
      });

      test('adding 20 points still counts after the evening set', () {
        final double without = chestAt(both, evening).slowPercent;
        final MuscleFatigue after = chestAt(
          both,
          evening,
          adjustments: <FatigueAdjustment>[adjust(20, noon)],
        );
        expect(after.slowPercent, closeTo(without + 20, 1e-6));
      });

      test('declared ready at noon, the evening set adds only its own '
          'share', () {
        // Little chest work in the morning, so −10 reaches the ready line.
        final List<FatigueSet> light = <FatigueSet>[
          ...history(),
          bench(
            day,
            intensity: 5,
            shares: const <String, double>{'chest': 0.3},
          ),
        ];
        expect(
          chestAt(
            light,
            noon,
            adjustments: <FatigueAdjustment>[adjust(-10, noon)],
          ).isReady,
          isTrue,
        );
        final double hoursLeft = chestAt(
          <FatigueSet>[...light, bench(evening, intensity: 5)],
          evening,
          adjustments: <FatigueAdjustment>[adjust(-10, noon)],
        ).hoursUntilReady;
        expect(hoursLeft, lessThan(Recovery.hours(dose: 1.95)));
        expect(
          hoursLeft,
          greaterThanOrEqualTo(
            Recovery.hours(dose: 1.95) - Recovery.hours(dose: 0.45),
          ),
        );
      });
    });

    test('made on a phone whose clock runs ahead of this one: the same as '
        'made now', () {
      MuscleFatigue madeAt(DateTime at) => chestAt(
        sets,
        later,
        adjustments: <FatigueAdjustment>[adjust(20, at)],
      );
      final MuscleFatigue ahead = madeAt(
        later.add(const Duration(minutes: 30)),
      );
      final MuscleFatigue asNow = madeAt(later);
      expect(ahead.slowPercent, closeTo(asNow.slowPercent, 1e-6));
      expect(ahead.lastAdjustedAt, later);
    });

    test('made ahead of a phone whose clock runs behind, it still shows '
        'at once', () {
      final double before = chestAt(sets, later).slowPercent;
      final MuscleFatigue after = chestAt(
        sets,
        later,
        adjustments: <FatigueAdjustment>[
          adjust(-10, later.add(const Duration(seconds: 30))),
        ],
      );
      expect(after.slowPercent, closeTo(before - 10, 1e-6));
      expect(after.lastAdjustedAt, isNotNull);
    });

    test('adjustments before the 180-day window are ignored', () {
      final MuscleFatigue after = chestAt(
        sets,
        later,
        adjustments: <FatigueAdjustment>[
          adjust(20, later.subtract(const Duration(days: 181))),
        ],
      );
      expect(after.lastAdjustedAt, isNull);
    });
  });

  test('the order the sets come in makes no difference', () {
    final List<FatigueSet> sets = <FatigueSet>[
      ...history(),
      ...setsAt(day, 4),
      ...setsAt(day.add(const Duration(days: 2)), 3),
    ];
    final DateTime now = day.add(const Duration(days: 3));
    expect(chestAt(sets.reversed.toList(), now), chestAt(sets, now));
  });

  test('first day on an exercise: a light Warm-up set before the heavy one '
      'counts nothing', () {
    final FatigueSet heavy = bench(day, weight: 100);
    final FatigueSet light = bench(
      day.subtract(const Duration(minutes: 5)),
      weight: 40,
      intensity: 0,
    );
    expect(
      chestAt(<FatigueSet>[light, heavy], day),
      chestAt(<FatigueSet>[heavy], day),
    );
  });

  test('a weighted best says nothing about bodyweight sets', () {
    final FatigueSet bodyweight = bench(day, weight: 0, intensity: 0);
    // Without its own history the bodyweight set counts as 2 reps left. Read
    // against the 100 kg best it would have 100+ left and count nothing.
    expect(
      chestAt(<FatigueSet>[...history(), bodyweight], day).hoursUntilReady,
      closeTo(Recovery.hours(dose: 0.65), 1e-6),
    );
  });

  test('a muscle with a share of 0 was not worked', () {
    final FatigueReport report = FatigueEngine.run(
      sets: <FatigueSet>[
        bench(day, shares: const <String, double>{'chest': 1.0, 'triceps': 0}),
      ],
      adjustments: const <FatigueAdjustment>[],
      now: day,
    );
    expect(report.muscles['triceps']!.lastWorkedAt, isNull);
  });

  test('a muscle trained only before the 180-day window reports nothing', () {
    final DateTime now = day.add(const Duration(days: 200));
    final MuscleFatigue chest = chestAt(<FatigueSet>[bench(day)], now);
    expect(chest.lastWorkedAt, isNull);
    expect(chest.shownPercent, 0);
  });
}
