import 'package:fitness_tracker/domain/fatigue/set_effort.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('pickerRepsLeft', () {
    test('Max 0, Hard 2, Moderate 3, Light 4, Very light 5, Warm-up 6', () {
      expect(
        <int>[for (int i = 5; i >= 0; i--) SetEffort.pickerRepsLeft(i)],
        <int>[0, 2, 3, 4, 5, 6],
      );
    });
  });

  group('capacity', () {
    test('a weighted set gives an estimated max', () {
      // 100 × 5 at Max: 100 × (1 + 5/30).
      expect(
        SetEffort.capacity(weight: 100, reps: 5, intensity: 5),
        closeTo(116.67, 0.01),
      );
    });

    test('reps left are credited at most 2, however easy the label', () {
      final double hard = SetEffort.capacity(
        weight: 100,
        reps: 5,
        intensity: 4,
      );
      final double veryLight = SetEffort.capacity(
        weight: 100,
        reps: 5,
        intensity: 1,
      );
      expect(hard, closeTo(123.33, 0.01));
      expect(veryLight, hard);
    });

    test('a bodyweight set gives its most reps', () {
      expect(SetEffort.capacity(weight: 0, reps: 12, intensity: 5), 12);
    });
  });

  group('repsLeft', () {
    test('a heavy set picked Warm-up still counts by its estimate', () {
      // Max 116.67: 90 kg allows 8.89 reps; 8 done leaves 0.89.
      final double left = SetEffort.repsLeft(
        weight: 90,
        reps: 8,
        intensity: 0,
        capacity: 116.67,
        dayTopWeight: 90,
      );
      expect(left, closeTo(0.89, 0.01));
    });

    test('the picker wins when it is harder than the estimate', () {
      final double left = SetEffort.repsLeft(
        weight: 60,
        reps: 8,
        intensity: 5,
        capacity: 116.67,
        dayTopWeight: 90,
      );
      expect(left, 0);
    });

    test('a set above the estimated max counts as failure', () {
      expect(
        SetEffort.repsLeft(
          weight: 120,
          reps: 3,
          intensity: 3,
          capacity: 116.67,
          dayTopWeight: 120,
        ),
        0,
      );
    });

    test('no history: 2 reps left by default', () {
      expect(
        SetEffort.repsLeft(
          weight: 90,
          reps: 8,
          intensity: 2,
          capacity: null,
          dayTopWeight: 100,
        ),
        2,
      );
    });

    test('no history: 70% of the day\'s heaviest or less is a warm-up', () {
      expect(
        SetEffort.repsLeft(
          weight: 70,
          reps: 8,
          intensity: 2,
          capacity: null,
          dayTopWeight: 100,
        ),
        4, // the picker (Light, 4 left) is harder than "warm-up" (6)
      );
      expect(
        SetEffort.repsLeft(
          weight: 70,
          reps: 8,
          intensity: 0,
          capacity: null,
          dayTopWeight: 100,
        ),
        6,
      );
    });

    test('no history: a bodyweight set is never taken for a warm-up', () {
      expect(
        SetEffort.repsLeft(
          weight: 0,
          reps: 8,
          intensity: 0,
          capacity: null,
          dayTopWeight: 0,
        ),
        2,
      );
    });

    test('63 kg is exactly 70% of 90 kg: a warm-up, whatever the '
        'rounding', () {
      expect(
        SetEffort.repsLeft(
          weight: 63,
          reps: 8,
          intensity: 0,
          capacity: null,
          dayTopWeight: 90,
        ),
        6,
      );
    });

    test('bodyweight with history compares reps', () {
      expect(
        SetEffort.repsLeft(
          weight: 0,
          reps: 10,
          intensity: 3,
          capacity: 12,
          dayTopWeight: 0,
        ),
        2,
      );
    });
  });

  group('effort', () {
    test('steep by reps left; 6+ counts nothing', () {
      expect(SetEffort.effort(0), 1.5);
      expect(SetEffort.effort(0.89), 1.0);
      expect(SetEffort.effort(2), 0.65);
      expect(SetEffort.effort(3), 0.35);
      expect(SetEffort.effort(4), 0.15);
      expect(SetEffort.effort(5), 0.05);
      expect(SetEffort.effort(6), 0);
      expect(SetEffort.effort(11), 0);
    });
  });

  group('repsFactor', () {
    test('1–5 × 0.6, 6–12 × 1.0, 13–20 × 1.15, 21+ × 1.3', () {
      expect(
        <double>[
          for (final int r in <int>[1, 5, 6, 12, 13, 20, 21])
            SetEffort.repsFactor(r),
        ],
        <double>[0.6, 0.6, 1.0, 1.0, 1.15, 1.15, 1.3],
      );
    });
  });
}
