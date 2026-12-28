import 'package:fitness_tracker/domain/fatigue/training_day.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TrainingDay.of', () {
    test('a set at 01:00 belongs to the previous day', () {
      expect(TrainingDay.of(DateTime(2026, 12, 20, 1)), DateTime(2026, 12, 19));
    });

    test('a set at 04:00 starts the new day', () {
      expect(TrainingDay.of(DateTime(2026, 12, 20, 4)), DateTime(2026, 12, 20));
    });

    test('the first of the month at 02:00 belongs to the last of the '
        'month before', () {
      expect(TrainingDay.of(DateTime(2026, 12, 1, 2)), DateTime(2026, 11, 30));
    });
  });

  group('TrainingDay.performedAt', () {
    final DateTime midnight = DateTime(2026, 12, 20);

    test('a set added later for a past day (stored at midnight) counts at '
        'noon of that day', () {
      final DateTime at = TrainingDay.performedAt(
        midnight,
        createdAt: DateTime(2026, 12, 22, 9),
      );
      expect(at, DateTime(2026, 12, 20, 12));
      expect(TrainingDay.of(at), midnight);
    });

    test('a set added from History for today counts when it was logged, '
        'never later than now', () {
      final DateTime loggedAt = DateTime(2026, 12, 20, 9, 30);
      expect(TrainingDay.performedAt(midnight, createdAt: loggedAt), loggedAt);
    });

    test('any other time is kept', () {
      final DateTime at = DateTime(2026, 12, 20, 0, 0, 1);
      expect(
        TrainingDay.performedAt(at, createdAt: DateTime(2026, 12, 20, 9)),
        at,
      );
    });
  });
}
