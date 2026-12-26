import 'package:fitness_tracker/domain/fatigue/muscle_track.dart';
import 'package:fitness_tracker/domain/fatigue/recovery.dart';
import 'package:flutter_test/flutter_test.dart';

Duration hours(double h) =>
    Duration(microseconds: (h * Duration.microsecondsPerHour).round());

void main() {
  final DateTime t0 = DateTime(2026, 12, 8, 10);

  test('the slow part lands on exactly 5% when recovery is due, then '
      'fades to 0% over 6 h', () {
    final MuscleTrack track = MuscleTrack()..addTraining(t0, 64);
    expect(track.slowAt(t0), closeTo(Recovery.slowPercentFor(64), 1e-9));
    expect(track.slowAt(t0.add(hours(63.9))), greaterThan(5));
    expect(track.slowAt(t0.add(hours(64))), closeTo(5, 1e-6));
    expect(track.slowAt(t0.add(hours(67))), closeTo(2.5, 1e-6));
    expect(track.slowAt(t0.add(hours(70))), 0);
  });

  test('training before recovery adds the new hours on top', () {
    final MuscleTrack track = MuscleTrack()
      ..addTraining(t0, 40)
      ..addTraining(t0.add(hours(24)), 40);
    expect(track.hoursLeftAt(t0.add(hours(24))), closeTo(56, 1e-6));
  });

  test('past 121 h it stops at 100% and is overreached until 0 h left', () {
    final MuscleTrack track = MuscleTrack()
      ..addTraining(t0, 100)
      ..addTraining(t0.add(hours(24)), 64);
    final DateTime second = t0.add(hours(24));
    expect(track.hoursLeftAt(second), closeTo(121, 1e-6));
    expect(track.slowAt(second), closeTo(100, 1e-6));
    expect(track.overreachedAt(second), isTrue);
    expect(track.overreachedAt(second.add(hours(120))), isTrue);
    expect(track.overreachedAt(second.add(hours(121))), isFalse);
  });

  test('the quick part is half the rise and gone after 12 h; it never '
      'touches the slow part', () {
    final MuscleTrack track = MuscleTrack()..addTraining(t0, 64);
    final double rise = Recovery.slowPercentFor(64);
    expect(track.quickAt(t0), closeTo(rise / 2, 1e-9));
    expect(track.quickAt(t0.add(hours(6))), closeTo(rise / 4, 1e-6));
    expect(track.quickAt(t0.add(hours(12))), 0);
    expect(track.reportAt('chest', t0).shownPercent, closeTo(rise * 1.5, 1e-9));
    expect(track.reportAt('chest', t0).slowPercent, closeTo(rise, 1e-9));
  });

  test('training a muscle that is still tired: the quick part is half of '
      'what this session added', () {
    final MuscleTrack track = MuscleTrack()..addTraining(t0, 64);
    final DateTime next = t0.add(hours(24));
    final double before = track.slowAt(next);
    track.addTraining(next, 20);
    expect(
      track.quickAt(next),
      closeTo((track.slowAt(next) - before) / 2, 1e-9),
    );
  });

  test('made ready by an adjustment, an overreached muscle no longer is, '
      'also after the next session', () {
    final MuscleTrack track = MuscleTrack()..addTraining(t0, 200);
    expect(track.overreachedAt(t0), isTrue);
    track
      ..setSlowPercent(t0.add(hours(1)), 0)
      ..addTraining(t0.add(hours(2)), 10);
    expect(track.overreachedAt(t0.add(hours(2))), isFalse);
  });

  test('the shown percent never passes 100', () {
    final MuscleTrack track = MuscleTrack()..addTraining(t0, 121);
    expect(track.reportAt('chest', t0).shownPercent, 100);
  });

  test('setting the slow part moves the hours left', () {
    final MuscleTrack track = MuscleTrack()..addTraining(t0, 64);
    final DateTime later = t0.add(hours(24));
    final double before = track.slowAt(later);
    track.setSlowPercent(later, before - 10);
    expect(track.slowAt(later), closeTo(before - 10, 1e-6));
    expect(track.lastAdjustedAt, later);
  });

  test('setting it to 5% or less makes the muscle ready at once and '
      'fades from there', () {
    final MuscleTrack track = MuscleTrack()..addTraining(t0, 10);
    final DateTime later = t0.add(hours(2));
    track.setSlowPercent(later, 3);
    final report = track.reportAt('chest', later);
    expect(report.isReady, isTrue);
    expect(report.hoursUntilReady, 0);
    expect(report.slowPercent, closeTo(3, 1e-9));
    // 3% fades at the normal 5%-per-6-h rate: gone after 3.6 h.
    expect(track.slowAt(later.add(hours(3.6))), closeTo(0, 1e-6));
  });

  test('an untouched muscle reports nothing', () {
    final report = MuscleTrack().reportAt('calves', t0);
    expect(report.shownPercent, 0);
    expect(report.isReady, isTrue);
    expect(report.lastWorkedAt, isNull);
  });
}
