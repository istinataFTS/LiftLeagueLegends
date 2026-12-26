import 'package:fitness_tracker/domain/fatigue/fatigue_constants.dart';
import 'package:fitness_tracker/domain/fatigue/recovery.dart';
import 'package:fitness_tracker/domain/fatigue/set_effort.dart';
import 'package:flutter_test/flutter_test.dart';

double studyHours(double dose) =>
    Recovery.hours(dose: dose) / FatigueConstants.baseline;

void main() {
  group('matches the studies (research §13)', () {
    test('3 × 8 to failure: about 48 h (González-Badillo 2016)', () {
      final double dose = 3 * SetEffort.effort(0) * SetEffort.repsFactor(8);
      expect(studyHours(dose), closeTo(48, 1.5));
    });

    test('3 × 4 with an 8-rep weight: recovered by the 6 h check', () {
      final double dose = 3 * SetEffort.effort(4) * SetEffort.repsFactor(4);
      expect(studyHours(dose), lessThanOrEqualTo(6));
    });
  });

  test('game hours with the 10% baseline (spec rule 3)', () {
    expect(Recovery.hours(dose: 1), closeTo(14.2, 0.1));
    expect(Recovery.hours(dose: 3), closeTo(37.8, 0.1));
    expect(Recovery.hours(dose: 4.5), closeTo(52.1, 0.1));
    expect(Recovery.hours(dose: 6), closeTo(63.8, 0.1));
    expect(Recovery.hours(dose: 10), closeTo(86.3, 0.1));
    expect(Recovery.hours(dose: 15), closeTo(102.4, 0.1));
  });

  test('speed and new-to-it multiply the hours', () {
    expect(
      Recovery.hours(dose: 6, speed: 0.8, newToItFactor: 1.5),
      closeTo(Recovery.hours(dose: 6) * 0.8 * 1.5, 1e-9),
    );
  });

  test('no dose, no hours', () {
    expect(Recovery.hours(dose: 0), 0);
  });

  test('percent and hours left convert both ways', () {
    expect(Recovery.slowPercentFor(121), 100);
    expect(Recovery.slowPercentFor(0), 5);
    expect(Recovery.hoursLeftFor(100), closeTo(121, 1e-9));
    expect(Recovery.hoursLeftFor(5), 0);
    expect(Recovery.hoursLeftFor(3), 0);
  });
}
