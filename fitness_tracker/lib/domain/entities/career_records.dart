import 'package:equatable/equatable.dart';

import '../../core/utils/deterministic_catalog_id.dart';
import 'personal_record.dart';

/// The three lifts shown up front on a Career.
enum CareerLift { chest, squat, deadlift }

/// A player's personal records, one per exercise, matched by name.
///
/// Names are compared ignoring case and spacing, so `Squat` logged by one
/// player matches `squat ` logged by another.
class CareerRecords extends Equatable {
  CareerRecords(Iterable<PersonalRecord> records)
    : _byName = _bestByName(records);

  const CareerRecords._(this._byName);

  static const CareerRecords empty = CareerRecords._(
    <String, PersonalRecord>{},
  );

  static const String benchPress = 'Bench Press';
  static const String inclineDumbbellPress = 'Incline Dumbbell Press';
  static const String squat = 'Squat';
  static const String deadlift = 'Deadlift';

  /// An incline dumbbell press moves this share of a flat bench press: a pair
  /// of 37.5 kg dumbbells (75 kg) counts as a 100 kg bench.
  static const double inclineDumbbellRatio = 0.75;

  final Map<String, PersonalRecord> _byName;

  bool get isEmpty => _byName.isEmpty;

  /// Every record, by exercise name.
  List<PersonalRecord> get all {
    final List<String> names = _byName.keys.toList()..sort();
    return <PersonalRecord>[for (final String name in names) _byName[name]!];
  }

  PersonalRecord? forExercise(String name) => _byName[_key(name)];

  /// The record shown on [lift]'s card. Chest is whichever of bench press
  /// and incline dumbbell press is worth more as a bench press; a tie goes
  /// to bench press.
  PersonalRecord? forLift(CareerLift lift) {
    switch (lift) {
      case CareerLift.squat:
        return forExercise(squat);
      case CareerLift.deadlift:
        return forExercise(deadlift);
      case CareerLift.chest:
        final PersonalRecord? bench = forExercise(benchPress);
        final PersonalRecord? dumbbell = forExercise(inclineDumbbellPress);
        if (bench == null) return dumbbell;
        if (dumbbell == null) return bench;
        return benchEquivalentKg(dumbbell) > benchEquivalentKg(bench)
            ? dumbbell
            : bench;
    }
  }

  static bool isDumbbellPress(PersonalRecord record) =>
      _key(record.exerciseName) == _key(inclineDumbbellPress);

  /// [record]'s weight as a flat bench press. Dumbbell weight is logged per
  /// dumbbell, so the pair is twice it.
  static double benchEquivalentKg(PersonalRecord record) {
    if (!isDumbbellPress(record)) return record.weightKg;
    return 2 * record.weightKg / inclineDumbbellRatio;
  }

  static String _key(String name) => DeterministicCatalogId.canonicalName(name);

  static Map<String, PersonalRecord> _bestByName(
    Iterable<PersonalRecord> records,
  ) {
    final Map<String, PersonalRecord> best = <String, PersonalRecord>{};
    for (final PersonalRecord record in records) {
      final String key = _key(record.exerciseName);
      if (PersonalRecord.beats(record, best[key])) best[key] = record;
    }
    return best;
  }

  @override
  List<Object?> get props => <Object?>[_byName];
}
