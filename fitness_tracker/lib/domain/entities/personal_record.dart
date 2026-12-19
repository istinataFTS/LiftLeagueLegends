import 'package:equatable/equatable.dart';

/// A player's best set for one exercise: the heaviest weight lifted in a
/// single set, any reps.
class PersonalRecord extends Equatable {
  const PersonalRecord({
    required this.exerciseName,
    required this.weightKg,
    required this.reps,
    required this.performedAt,
  });

  final String exerciseName;
  final double weightKg;
  final int reps;
  final DateTime performedAt;

  /// Whether [candidate] would replace [record]: heavier wins; at the same
  /// weight, more reps win. The Log page uses the same rule.
  static bool beats(PersonalRecord candidate, PersonalRecord? record) {
    if (record == null) return true;
    if (candidate.weightKg != record.weightKg) {
      return candidate.weightKg > record.weightKg;
    }
    return candidate.reps > record.reps;
  }

  @override
  List<Object?> get props => <Object?>[
    exerciseName,
    weightKg,
    reps,
    performedAt,
  ];
}
