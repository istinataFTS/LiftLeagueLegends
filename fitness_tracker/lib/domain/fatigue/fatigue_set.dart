/// One logged set as the fatigue model needs it.
class FatigueSet {
  const FatigueSet({
    required this.exerciseId,
    required this.performedAt,
    required this.weight,
    required this.reps,
    required this.intensity,
    required this.shares,
    this.stretched = const <String>{},
  });

  final String exerciseId;

  /// When it was done ([TrainingDay.performedAt] already applied).
  final DateTime performedAt;
  final double weight;
  final int reps;

  /// The effort picker, 0 (Warm-up) … 5 (Max).
  final int intensity;

  /// Canonical muscle → share 0..1 (the exercise's muscle factors).
  final Map<String, double> shares;

  /// Muscles this exercise loads in a deep stretch.
  final Set<String> stretched;
}
