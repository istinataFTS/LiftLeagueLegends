import 'package:fitness_tracker/core/constants/exercise_muscle_factors_data.dart';
import 'package:fitness_tracker/core/constants/muscle_stimulus_constants.dart';
import 'package:fitness_tracker/domain/fatigue/stretch_exercises.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const Map<String, Set<String>> expected = <String, Set<String>>{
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
  };

  test('the built-in list, matched however the name is spelled', () {
    for (final MapEntry<String, Set<String>> e in expected.entries) {
      expect(StretchExercises.musclesFor(e.key), e.value, reason: e.key);
      expect(
        StretchExercises.musclesFor(e.key.toLowerCase().replaceAll(' ', '-')),
        e.value,
      );
    }
  });

  test('every listed exercise exists in the built-in catalogue', () {
    final Set<String> seeded = ExerciseMuscleFactorsData.getAllFactors().keys
        .map(ExerciseMuscleFactorsData.normalizeName)
        .toSet();
    for (final String name in expected.keys) {
      expect(seeded, contains(ExerciseMuscleFactorsData.normalizeName(name)));
    }
  });

  test('other exercises and custom names get none', () {
    expect(StretchExercises.musclesFor('Bench Press'), isEmpty);
    expect(StretchExercises.musclesFor('My Cable Thing'), isEmpty);
  });
}
