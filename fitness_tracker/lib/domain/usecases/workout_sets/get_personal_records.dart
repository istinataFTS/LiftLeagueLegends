import 'package:dartz/dartz.dart';

import '../../../core/errors/failures.dart';
import '../../entities/exercise.dart';
import '../../entities/personal_record.dart';
import '../../entities/workout_set.dart';
import '../../repositories/exercise_repository.dart';
import '../../repositories/workout_set_repository.dart';

/// The signed-in user's best set for every exercise they have logged, named
/// by the exercise. Reads the phone's copy only, so the Career tab works
/// offline and shows a set the moment it is logged.
///
/// The best set is the one [PersonalRecord.beats] picks: heaviest, then
/// most reps. Sets whose exercise is no longer in the catalog are skipped.
class GetPersonalRecords {
  const GetPersonalRecords({
    required this.workoutSetRepository,
    required this.exerciseRepository,
  });

  final WorkoutSetRepository workoutSetRepository;
  final ExerciseRepository exerciseRepository;

  Future<Either<Failure, List<PersonalRecord>>> call() async {
    final setsResult = await workoutSetRepository.getAllSets();
    final exercisesResult = await exerciseRepository.getAllExercises();

    return setsResult.flatMap(
      (List<WorkoutSet> sets) => exercisesResult.map((List<Exercise> catalog) {
        final Map<String, String> names = <String, String>{
          for (final Exercise exercise in catalog) exercise.id: exercise.name,
        };
        final Map<String, PersonalRecord> best = <String, PersonalRecord>{};
        for (final WorkoutSet set in sets) {
          final String? name = names[set.exerciseId];
          if (name == null) continue;
          final PersonalRecord candidate = PersonalRecord(
            exerciseName: name,
            weightKg: set.weight,
            reps: set.reps,
            performedAt: set.date,
          );
          if (PersonalRecord.beats(candidate, best[set.exerciseId])) {
            best[set.exerciseId] = candidate;
          }
        }
        return best.values.toList();
      }),
    );
  }
}
