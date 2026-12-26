import 'package:fitness_tracker/domain/entities/fatigue_adjustment.dart';
import 'package:fitness_tracker/domain/fatigue/fatigue_constants.dart';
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
    // First set on 1 Oct: no longer a beginner from 30 Nov.
    // 100 × 5 Max → estimated max 116.7; 90 kg Hard → expected 6.89 reps.
    final List<FatigueSet> history = <FatigueSet>[
      bench(DateTime(2026, 10, 1, 10), weight: 100, reps: 5, intensity: 5),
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
          bench(DateTime(2026, 11, 20, 10), weight: weight),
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
      // (4.9 left) → 0.65, × 0.6 for 4 reps. Chest last worked 1 Oct, more
      // than 8 weeks before: new to it.
      const double dose = 0.65 * 0.6;
      expect(
        FatigueEngine.run(
          sets: sets,
          adjustments: const <FatigueAdjustment>[],
          now: day,
        ).muscles['chest']!.hoursUntilReady,
        closeTo(
          Recovery.hours(
            dose: dose,
            speed: 1.10,
            newToItFactor: FatigueConstants.newToItFactor,
          ),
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
        // Next day, still recovering. The best is now 90 × 8 Hard → 120,
        // so 90 kg Hard expects 8 reps: 8 done is a match.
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

    test('beginners (first set under 60 days ago) never get faster', () {
      final List<FatigueSet> sets = <FatigueSet>[
        bench(DateTime(2026, 11, 20, 10), weight: 100, reps: 5, intensity: 5),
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
        createdAt: day.subtract(const Duration(hours: 1)),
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
      // (The light set in November keeps chest from being new to it.)
      final DateTime before = day.subtract(const Duration(days: 1));
      final DateTime evening = day.add(const Duration(hours: 12));
      final List<FatigueSet> sets = <FatigueSet>[
        ...history,
        bench(DateTime(2026, 11, 20, 10), weight: 60, reps: 5, intensity: 3),
        bench(before, intensity: 5),
        bench(before, intensity: 5),
        bench(day, reps: 5, intensity: 3), // Moderate: not a check
        bench(evening, reps: 4),
      ];
      final FatigueAdjustment remove = FatigueAdjustment(
        id: 'a',
        muscle: 'chest',
        deltaPoints: -10,
        createdAt: day.add(const Duration(hours: 6)),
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
      final FatigueSet best = clean(
        DateTime(2026, 10, 1, 10),
        weight: 100,
        reps: 5,
        intensity: 5,
      );

      test('teaches once when it falls short', () {
        final List<FatigueSet> sets = <FatigueSet>[best, clean(day, reps: 4)];
        expect(speedAt(sets, day), closeTo(1.10, 1e-9));
      });

      test('teaches once when it matches', () {
        final DateTime next = day.add(const Duration(days: 1));
        final List<FatigueSet> sets = <FatigueSet>[
          best,
          for (int i = 0; i < 6; i++) clean(day.add(Duration(minutes: 5 * i))),
          clean(next),
        ];
        expect(speedAt(sets, next), closeTo(0.95, 1e-9));
      });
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
