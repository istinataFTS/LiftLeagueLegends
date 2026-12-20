import 'package:fitness_tracker/domain/entities/career_records.dart';
import 'package:fitness_tracker/domain/entities/personal_record.dart';
import 'package:flutter_test/flutter_test.dart';

PersonalRecord record(String name, double weightKg, int reps, {int day = 1}) {
  return PersonalRecord(
    exerciseName: name,
    weightKg: weightKg,
    reps: reps,
    performedAt: DateTime.utc(2026, 12, day),
  );
}

void main() {
  group('PersonalRecord.beats', () {
    test('heavier wins, then more reps', () {
      expect(
        PersonalRecord.beats(record('Squat', 100, 1), record('Squat', 90, 9)),
        isTrue,
      );
      expect(
        PersonalRecord.beats(record('Squat', 100, 3), record('Squat', 100, 5)),
        isFalse,
      );
      expect(PersonalRecord.beats(record('Squat', 20, 1), null), isTrue);
    });
  });

  group('CareerRecords', () {
    test('matches squat and deadlift by name, ignoring case and spaces', () {
      final records = CareerRecords(<PersonalRecord>[
        record('  squat ', 140, 3),
        record('DEADLIFT', 180, 1),
      ]);

      expect(records.forLift(CareerLift.squat)?.weightKg, 140);
      expect(records.forLift(CareerLift.deadlift)?.weightKg, 180);
    });

    test('returns null for a lift never logged', () {
      final records = CareerRecords(<PersonalRecord>[record('Squat', 140, 3)]);

      expect(records.forLift(CareerLift.deadlift), isNull);
      expect(records.forLift(CareerLift.chest), isNull);
    });

    test('converts a dumbbell press with the 0.75 ratio', () {
      // A pair of 37.5 kg dumbbells is 75 kg, which counts as a 100 kg bench.
      expect(
        CareerRecords.benchEquivalentKg(
          record('Incline Dumbbell Press', 37.5, 8),
        ),
        closeTo(100, 1e-9),
      );
      expect(
        CareerRecords.benchEquivalentKg(record('Bench Press', 100, 5)),
        100,
      );
    });

    test('chest shows bench when it is worth more', () {
      final records = CareerRecords(<PersonalRecord>[
        record('Bench Press', 100, 5),
        record('Incline Dumbbell Press', 37, 8), // 98.7 kg bench-equivalent
      ]);

      expect(records.forLift(CareerLift.chest)?.exerciseName, 'Bench Press');
    });

    test('chest shows the dumbbell press when it is worth more', () {
      final records = CareerRecords(<PersonalRecord>[
        record('Bench Press', 100, 5),
        record('Incline Dumbbell Press', 40, 8), // 106.7 kg bench-equivalent
      ]);

      expect(
        records.forLift(CareerLift.chest)?.exerciseName,
        'Incline Dumbbell Press',
      );
    });

    test('a chest tie goes to bench press', () {
      final records = CareerRecords(<PersonalRecord>[
        record('Incline Dumbbell Press', 37.5, 12),
        record('Bench Press', 100, 1),
      ]);

      expect(records.forLift(CareerLift.chest)?.exerciseName, 'Bench Press');
    });

    test('chest falls back to the dumbbell press when bench is missing', () {
      final records = CareerRecords(<PersonalRecord>[
        record('incline dumbbell press', 30, 10),
      ]);

      expect(records.forLift(CareerLift.chest)?.weightKg, 30);
    });

    test('keeps the better record when two names match', () {
      final records = CareerRecords(<PersonalRecord>[
        record('Bench Press', 100, 5),
        record('bench press ', 100, 8),
        record('Bench  Press', 95, 10),
      ]);

      expect(records.forExercise('BENCH PRESS')?.reps, 8);
      expect(records.all, hasLength(1));
    });

    test('lists every record by exercise name', () {
      final records = CareerRecords(<PersonalRecord>[
        record('Squat', 140, 3),
        record('bench press', 100, 5),
        record('Deadlift', 180, 1),
      ]);

      expect(
        records.all.map((PersonalRecord r) => r.exerciseName).toList(),
        <String>['bench press', 'Deadlift', 'Squat'],
      );
    });

    test('is empty with no records', () {
      expect(CareerRecords.empty.all, isEmpty);
      expect(CareerRecords.empty.isEmpty, isTrue);
    });
  });
}
