import 'dart:math' as math;

import 'package:fitness_tracker/domain/entities/fatigue_adjustment.dart';
import 'package:fitness_tracker/domain/fatigue/fatigue_engine.dart';
import 'package:fitness_tracker/domain/fatigue/fatigue_set.dart';
import 'package:fitness_tracker/domain/fatigue/personal_speed.dart';
import 'package:fitness_tracker/domain/fatigue/recovery.dart';
import 'package:flutter_test/flutter_test.dart';

FatigueSet bench(
  DateTime at, {
  double weight = 90,
  int reps = 8,
  int intensity = 4,
}) => FatigueSet(
  exerciseId: 'bench',
  performedAt: at,
  weight: weight,
  reps: reps,
  intensity: intensity,
  shares: const <String, double>{'chest': 1.0},
);

double speedAt(
  List<FatigueSet> sets,
  DateTime now, {
  List<FatigueAdjustment> adjustments = const <FatigueAdjustment>[],
}) => FatigueEngine.run(
  sets: sets,
  adjustments: adjustments,
  now: now,
).personalSpeed;

void main() {
  group('PersonalSpeed', () {
    final DateTime t = DateTime(2026, 12, 8);

    test('starts at the formula', () {
      expect(PersonalSpeed().valueAt(t), 1.0);
    });

    test('slower +0.10, faster −0.05', () {
      expect((PersonalSpeed()..slower(t)).valueAt(t), closeTo(1.10, 1e-9));
      expect((PersonalSpeed()..faster(t)).valueAt(t), closeTo(0.95, 1e-9));
    });

    test('stays between 0.8 and 1.5', () {
      final PersonalSpeed slow = PersonalSpeed();
      final PersonalSpeed fast = PersonalSpeed();
      for (int i = 0; i < 20; i++) {
        slow.slower(t);
        fast.faster(t);
      }
      expect(slow.valueAt(t), 1.5);
      expect(fast.valueAt(t), 0.8);
    });

    test('drifts back to 1.0, halving the distance every 14 days', () {
      final PersonalSpeed speed = PersonalSpeed()..slower(t);
      expect(
        speed.valueAt(t.add(const Duration(days: 14))),
        closeTo(1.05, 1e-9),
      );
      expect(
        speed.valueAt(t.add(const Duration(days: 28))),
        closeTo(1.025, 1e-9),
      );
    });
  });

  group('checks in the replay', () {
    /// Three training days in the 42 before [day]: what is usual.
    List<FatigueSet> usual({
      double weight = 90,
      int reps = 8,
      int intensity = 4,
    }) => <FatigueSet>[
      for (final int d in <int>[20, 24, 28])
        bench(
          DateTime(2026, 11, d, 10),
          weight: weight,
          reps: reps,
          intensity: intensity,
        ),
    ];

    // First set on 1 Oct: no longer a beginner from 30 Nov.
    // Usually 90 kg × 8 Hard, so 8 reps are expected.
    final List<FatigueSet> history = <FatigueSet>[
      bench(DateTime(2026, 10, 1, 10), weight: 60, reps: 8),
      ...usual(),
    ];
    final DateTime day = DateTime(2026, 12, 8, 10);

    test('ready and 2+ reps short: slower', () {
      final List<FatigueSet> sets = <FatigueSet>[
        ...history,
        bench(day, reps: 4),
      ];
      expect(speedAt(sets, day), closeTo(1.10, 1e-9));
    });

    test('exactly 2 reps short counts, whatever the rounding', () {
      for (double weight = 20; weight <= 200; weight += 2.5) {
        final List<FatigueSet> sets = <FatigueSet>[
          ...usual(weight: weight),
          bench(day, weight: weight, reps: 6),
        ];
        expect(speedAt(sets, day), closeTo(1.10, 1e-9), reason: '$weight kg');
      }
    });

    test('a slower speed lengthens that day\'s recovery', () {
      final List<FatigueSet> sets = <FatigueSet>[
        ...history,
        bench(day, reps: 4),
      ];
      // 90 × 4 Hard: the picker (2 left) is harder than the estimate
      // (6 left) → 0.65, × 0.6 for 4 reps.
      const double dose = 0.65 * 0.6;
      expect(
        FatigueEngine.run(
          sets: sets,
          adjustments: const <FatigueAdjustment>[],
          now: day,
        ).muscles['chest']!.hoursUntilReady,
        closeTo(
          Recovery.hours(dose: dose, speed: 1.10, newToItFactor: 1),
          1e-6,
        ),
      );
    });

    test('ready and matched: no change', () {
      final List<FatigueSet> sets = <FatigueSet>[...history, bench(day)];
      expect(speedAt(sets, day), 1.0);
    });

    test('not ready and matched: faster', () {
      final List<FatigueSet> sets = <FatigueSet>[
        ...history,
        for (int i = 0; i < 6; i++) bench(day.add(Duration(minutes: 5 * i))),
        // Next day, still recovering.
        bench(day.add(const Duration(days: 1))),
      ];
      expect(
        speedAt(sets, day.add(const Duration(days: 1))),
        closeTo(0.95, 1e-9),
      );
    });

    test('repeating the same set on an unready muscle is a match at any '
        'weight and reps', () {
      final DateTime next = day.add(const Duration(days: 1));
      for (double weight = 20; weight <= 200; weight += 2.5) {
        for (int reps = 3; reps <= 15; reps++) {
          final List<FatigueSet> sets = <FatigueSet>[
            bench(DateTime(2026, 9, 1, 10), weight: 20, reps: 5),
            ...usual(weight: weight, reps: reps),
            for (int i = 0; i < 6; i++)
              bench(
                day.add(Duration(minutes: 5 * i)),
                weight: weight,
                reps: reps,
              ),
            bench(next, weight: weight, reps: reps),
          ];
          expect(speedAt(sets, next), lessThan(1), reason: '$weight × $reps');
        }
      }
    });

    test('not ready and short: no change', () {
      final List<FatigueSet> sets = <FatigueSet>[
        ...history,
        for (int i = 0; i < 6; i++) bench(day.add(Duration(minutes: 5 * i))),
        bench(day.add(const Duration(days: 1)), reps: 5),
      ];
      expect(speedAt(sets, day.add(const Duration(days: 1))), 1.0);
    });

    test('not ready and one rep fewer: no change', () {
      final DateTime next = day.add(const Duration(days: 1));
      final List<FatigueSet> sets = <FatigueSet>[
        ...history,
        for (int i = 0; i < 6; i++) bench(day.add(Duration(minutes: 5 * i))),
        bench(next, reps: 7),
      ];
      expect(speedAt(sets, next), 1.0);
    });

    test('beginners (first set under 60 days ago) never get faster', () {
      final List<FatigueSet> sets = <FatigueSet>[
        ...usual(),
        for (int i = 0; i < 6; i++) bench(day.add(Duration(minutes: 5 * i))),
        bench(day.add(const Duration(days: 1))),
      ];
      expect(speedAt(sets, day.add(const Duration(days: 1))), 1.0);
    });

    test('warm-ups and sets without history are not checks', () {
      final List<FatigueSet> sets = <FatigueSet>[
        ...history,
        bench(day, reps: 4, intensity: 3), // Moderate: not a check
        bench(day.add(const Duration(minutes: 5)), reps: 4),
      ];
      // The Hard set is still the day's first check: slower.
      expect(
        speedAt(sets, day.add(const Duration(minutes: 5))),
        closeTo(1.10, 1e-9),
      );
      expect(speedAt(sets, day), 1.0); // only the Moderate set so far
      expect(speedAt(<FatigueSet>[bench(day, reps: 2)], day), 1.0);
    });

    test('an adjustment never teaches; a short set after it does', () {
      final FatigueAdjustment remove = FatigueAdjustment(
        id: 'a',
        muscle: 'chest',
        deltaPoints: -10,
        madeAt: day.subtract(const Duration(hours: 1)),
      );
      expect(
        speedAt(history, day, adjustments: <FatigueAdjustment>[remove]),
        1.0,
      );
      expect(
        speedAt(
          <FatigueSet>[...history, bench(day, reps: 4)],
          day,
          adjustments: <FatigueAdjustment>[remove],
        ),
        closeTo(1.10, 1e-9),
      );
    });

    test('declared ready between two sessions of one day, then short: '
        'slower', () {
      // Two Max sets the day before leave about 2 h at 22:00 — not ready.
      final DateTime before = day.subtract(const Duration(days: 1));
      final DateTime evening = day.add(const Duration(hours: 12));
      final List<FatigueSet> sets = <FatigueSet>[
        ...history,
        bench(before, intensity: 5),
        bench(before, intensity: 5),
        bench(day, reps: 5, intensity: 3), // Moderate: not a check
        bench(evening, reps: 4),
      ];
      final FatigueAdjustment remove = FatigueAdjustment(
        id: 'a',
        muscle: 'chest',
        deltaPoints: -10,
        madeAt: day.add(const Duration(hours: 6)),
      );
      expect(speedAt(sets, evening), 1.0);
      expect(
        speedAt(sets, evening, adjustments: <FatigueAdjustment>[remove]),
        closeTo(1.10, 1e-9),
      );
    });

    group('one set that works several muscles fully (a custom exercise '
        'gives every muscle a full share)', () {
      FatigueSet clean(
        DateTime at, {
        double weight = 90,
        int reps = 8,
        int intensity = 4,
      }) => FatigueSet(
        exerciseId: 'clean',
        performedAt: at,
        weight: weight,
        reps: reps,
        intensity: intensity,
        shares: const <String, double>{
          'quads': 1.0,
          'glutes': 1.0,
          'upper-traps': 1.0,
          'shoulders': 1.0,
          'hamstrings': 1.0,
        },
      );
      final List<FatigueSet> before = <FatigueSet>[
        clean(DateTime(2026, 10, 1, 10), weight: 60),
        for (final int d in <int>[20, 24, 28]) clean(DateTime(2026, 11, d, 10)),
      ];

      test('teaches once when it falls short', () {
        final List<FatigueSet> sets = <FatigueSet>[
          ...before,
          clean(day, reps: 4),
        ];
        expect(speedAt(sets, day), closeTo(1.10, 1e-9));
      });

      test('teaches once when it matches', () {
        final DateTime next = day.add(const Duration(days: 1));
        final List<FatigueSet> sets = <FatigueSet>[
          ...before,
          for (int i = 0; i < 6; i++) clean(day.add(Duration(minutes: 5 * i))),
          clean(next),
        ];
        expect(speedAt(sets, next), closeTo(0.95, 1e-9));
      });
    });

    group('compared with a usual day, not the best one', () {
      test('one great day does not make a normal day short', () {
        final List<FatigueSet> sets = <FatigueSet>[
          ...history,
          bench(DateTime(2026, 12, 2, 10), reps: 12),
          bench(day),
        ];
        expect(speedAt(sets, day), 1.0);
      });

      test('an even number of days: halfway between the middle two', () {
        final List<FatigueSet> sets = <FatigueSet>[
          for (final (int d, int reps) in <(int, int)>[
            (20, 6),
            (22, 10),
            (24, 6),
            (28, 10),
          ])
            bench(DateTime(2026, 11, d, 10), reps: reps),
          bench(day, reps: 7), // one short of 8
        ];
        expect(speedAt(sets, day), 1.0);
      });

      test('a usual day needs three training days in the last 42', () {
        FatigueSet daysBefore(int days) =>
            bench(DateTime(2026, 12, 8 - days, 10));
        final List<FatigueSet> older = <FatigueSet>[
          bench(DateTime(2026, 9, 1, 10)),
          bench(DateTime(2026, 9, 5, 10)),
        ];
        double shortAfter(List<int> days) => speedAt(<FatigueSet>[
          ...older,
          for (final int d in days) daysBefore(d),
          bench(day, reps: 4),
        ], day);
        expect(shortAfter(<int>[10, 5]), 1.0);
        expect(shortAfter(<int>[43, 10, 5]), 1.0);
        expect(shortAfter(<int>[42, 10, 5]), closeTo(1.10, 1e-9));
      });

      test('only the day\'s best hard set counts toward it', () {
        // Back-off sets and light days say little about what you can do.
        final List<FatigueSet> sets = <FatigueSet>[
          ...history,
          for (final int d in <int>[20, 24, 28])
            for (int i = 1; i < 4; i++)
              bench(DateTime(2026, 11, d, 10, 5 * i), reps: 4),
          for (final int d in <int>[1, 2, 3, 4, 5])
            bench(DateTime(2026, 12, d, 10), weight: 50, intensity: 3),
          bench(day, reps: 6),
        ];
        expect(speedAt(sets, day), closeTo(1.10, 1e-9));
      });

      test('bodyweight sets compare reps', () {
        double after(int reps) => speedAt(<FatigueSet>[
          ...usual(weight: 0, reps: 12),
          bench(day, weight: 0, reps: reps),
        ], day);
        expect(after(11), 1.0);
        expect(after(10), closeTo(1.10, 1e-9));
      });
    });

    group('Hard and Max are easily mixed up', () {
      test('the usual reps picked Max instead of Hard are not short', () {
        expect(
          speedAt(<FatigueSet>[...history, bench(day, intensity: 5)], day),
          1.0,
        );
      });

      test('stopping two reps earlier and saying so is not short', () {
        final List<FatigueSet> sets = <FatigueSet>[
          ...usual(reps: 10, intensity: 5),
          bench(day),
        ];
        expect(speedAt(sets, day), 1.0);
      });

      test('fewer reps count as short even when picked Max', () {
        expect(
          speedAt(<FatigueSet>[
            ...history,
            bench(day, reps: 6, intensity: 5),
          ], day),
          closeTo(1.10, 1e-9),
        );
      });

      test('a match on an unready muscle must be one either way', () {
        final DateTime next = day.add(const Duration(days: 1));
        final List<FatigueSet> sets = <FatigueSet>[
          ...history,
          for (int i = 0; i < 6; i++) bench(day.add(Duration(minutes: 5 * i))),
          bench(next, intensity: 5), // 8 to failure: two fewer than usual
        ];
        expect(speedAt(sets, next), 1.0);
      });
    });

    group('one training day moves the speed at most once', () {
      const List<String> muscles = <String>['chest', 'lats', 'quads'];
      FatigueSet lift(int muscle, DateTime at, {int reps = 8}) => FatigueSet(
        exerciseId: muscles[muscle],
        performedAt: at.add(Duration(minutes: 20 * muscle)),
        weight: 90,
        reps: reps,
        intensity: 4,
        shares: <String, double>{muscles[muscle]: 1.0},
      );
      final List<FatigueSet> before = <FatigueSet>[
        for (int m = 0; m < 3; m++) ...<FatigueSet>[
          lift(m, DateTime(2026, 10, 1, 10)),
          for (final int d in <int>[20, 24, 28])
            lift(m, DateTime(2026, 11, d, 10)),
        ],
      ];
      final DateTime after = day.add(const Duration(hours: 1));

      test('three muscles short: slower once', () {
        final List<FatigueSet> sets = <FatigueSet>[
          ...before,
          for (int m = 0; m < 3; m++) lift(m, day, reps: 5),
        ];
        expect(
          speedAt(sets, day.add(const Duration(minutes: 40))),
          closeTo(1.10, 1e-9),
        );
      });

      test('three unready muscles matched: faster once', () {
        final DateTime next = day.add(const Duration(days: 1));
        final List<FatigueSet> sets = <FatigueSet>[
          ...before,
          for (int m = 0; m < 3; m++)
            for (int i = 0; i < 6; i++)
              lift(m, day.add(Duration(minutes: 2 * i))),
          for (int m = 0; m < 3; m++) lift(m, next),
        ];
        expect(
          speedAt(sets, next.add(const Duration(minutes: 40))),
          closeTo(0.95, 1e-9),
        );
      });

      test('one bad lift among good ones is not bad recovery', () {
        final List<FatigueSet> sets = <FatigueSet>[
          ...before,
          lift(0, day, reps: 5),
          lift(1, day),
          lift(2, day),
        ];
        expect(speedAt(sets, day), closeTo(1.10, 1e-9)); // chest only so far
        expect(speedAt(sets, after), 1.0);
      });
    });

    test('simulated lifters: normal stays near the formula, slow recoverers '
        'end above fast ones', () {
      final double fast = _simulated(0.7);
      final double normal = _simulated(1.0);
      final double slow = _simulated(1.4);
      expect(normal, inInclusiveRange(0.95, 1.10));
      expect(fast, lessThan(normal - 0.03));
      expect(slow, greaterThan(normal + 0.01));
    });

    test('the report drifts the speed to now', () {
      final List<FatigueSet> sets = <FatigueSet>[
        ...history,
        bench(day, reps: 4),
      ];
      expect(
        speedAt(sets, day.add(const Duration(days: 14))),
        closeTo(1.05, 1e-9),
      );
    });
  });
}

/// The average speed the app learns for lifters who really recover at
/// [realSpeed]: six muscles, each trained every 1–5 days, 3 hard sets at the
/// same weight, about ±1 rep of luck, up to 6 reps lost when not recovered.
double _simulated(double realSpeed) {
  const List<String> muscles = <String>[
    'chest',
    'lats',
    'quads',
    'shoulders',
    'hamstrings',
    'triceps',
  ];
  final double needHours = Recovery.hours(
    dose: 3,
    speed: realSpeed,
    newToItFactor: 1,
  );
  double total = 0;
  int count = 0;
  for (int seed = 0; seed < 25; seed++) {
    final math.Random random = math.Random(seed);
    double luck() =>
        math.sqrt(-2 * math.log(1 - random.nextDouble())) *
        math.cos(2 * math.pi * random.nextDouble());
    final List<FatigueSet> sets = <FatigueSet>[];
    for (int m = 0; m < muscles.length; m++) {
      int restDays = 99;
      for (int d = m % 3; d < 176; d += restDays) {
        final double unready = math.max(0, 1 - restDays * 24 / needHours);
        final double form = luck() - 6 * unready;
        for (int s = 0; s < 3; s++) {
          sets.add(
            bench(
              DateTime(2026, 1, 5 + d, 18, 5 * m + s),
              weight: 75,
              reps: math.max(1, (8 + form - 0.6 * s).round()),
            ).as('lift-$m', muscles[m]),
          );
        }
        restDays = 1 + random.nextInt(5);
      }
    }
    for (int d = 90; d < 176; d += 9) {
      total += speedAt(sets, DateTime(2026, 1, 5 + d, 22));
      count++;
    }
  }
  return total / count;
}

extension on FatigueSet {
  FatigueSet as(String exerciseId, String muscle) => FatigueSet(
    exerciseId: exerciseId,
    performedAt: performedAt,
    weight: weight,
    reps: reps,
    intensity: intensity,
    shares: <String, double>{muscle: 1.0},
  );
}
