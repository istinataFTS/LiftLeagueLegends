import 'package:equatable/equatable.dart';

import '../../../domain/entities/workout_set.dart';

/// Read model exposing the values the Exercise tab needs once an exercise has
/// been selected: best historical set, today's set count and total kg volume.
class ExerciseInsight extends Equatable {
  final String exerciseId;
  final WorkoutSet? personalRecord;
  final int setsToday;
  final double volumeTodayKg;

  const ExerciseInsight({
    required this.exerciseId,
    required this.personalRecord,
    required this.setsToday,
    required this.volumeTodayKg,
  });

  @override
  List<Object?> get props => <Object?>[
    exerciseId,
    personalRecord,
    setsToday,
    volumeTodayKg,
  ];
}
