import 'package:dartz/dartz.dart';

import '../../../core/errors/failures.dart';
import '../../entities/workout_set.dart';
import '../../repositories/workout_set_repository.dart';

/// Returns the user's personal-record set for the given exercise: the set
/// with the heaviest [WorkoutSet.weight] ever logged, tie-broken by higher
/// [WorkoutSet.reps]. Returns `Right(null)` if no sets exist for the exercise.
///
/// Reads the phone's copy only: one SQLite query for this exercise's sets
/// (`WHERE exercise_id = ?`, owner-scoped — the repository's default
/// `DataSourcePreference.localOnly`). It never loads the full history or
/// waits on the server.
class GetExercisePersonalRecord {
  final WorkoutSetRepository repository;

  const GetExercisePersonalRecord(this.repository);

  /// Whether [candidate] would replace [record] as the personal record:
  /// heavier wins; at the same weight, more reps win.
  static bool beats(WorkoutSet candidate, WorkoutSet? record) {
    if (record == null) return true;
    if (candidate.weight != record.weight) {
      return candidate.weight > record.weight;
    }
    return candidate.reps > record.reps;
  }

  Future<Either<Failure, WorkoutSet?>> call(String exerciseId) async {
    final result = await repository.getSetsByExerciseId(exerciseId);
    return result.map((sets) {
      WorkoutSet? best;
      for (final WorkoutSet set in sets) {
        if (beats(set, best)) best = set;
      }
      return best;
    });
  }
}
