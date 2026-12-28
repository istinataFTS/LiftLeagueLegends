import '../../core/constants/exercise_muscle_factors_data.dart';
import '../../core/constants/muscle_stimulus_constants.dart';

/// Exercises that load a muscle hard in a deep stretch (research §5):
/// more soreness and longer recovery for that muscle. Matched by name the
/// same way the muscle factors are; custom exercises get none.
class StretchExercises {
  const StretchExercises._();

  static final Map<String, Set<String>> _byName = <String, Set<String>>{
    for (final MapEntry<String, Set<String>> e in <String, Set<String>>{
      'Dumbbell Flyes': <String>{MuscleStimulus.chest},
      'Cable Crossover': <String>{MuscleStimulus.chest},
      'Romanian Deadlift': <String>{
        MuscleStimulus.hamstrings,
        MuscleStimulus.glutes,
      },
      'Nordic Curls': <String>{MuscleStimulus.hamstrings},
      'Overhead Tricep Extension': <String>{MuscleStimulus.triceps},
      'Preacher Curl': <String>{MuscleStimulus.biceps},
      'Bulgarian Split Squat': <String>{MuscleStimulus.glutes},
      'Lunges': <String>{MuscleStimulus.glutes},
    }.entries)
      ExerciseMuscleFactorsData.normalizeName(e.key): e.value,
  };

  /// The muscles [exerciseName] loads in a deep stretch.
  static Set<String> musclesFor(String exerciseName) =>
      _byName[ExerciseMuscleFactorsData.normalizeName(exerciseName)] ??
      const <String>{};
}
