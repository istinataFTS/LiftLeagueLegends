import 'package:equatable/equatable.dart';

/// A manual change to one muscle's fatigue (design rule 5).
class FatigueAdjustment extends Equatable {
  const FatigueAdjustment({
    required this.id,
    required this.muscle,
    required this.deltaPoints,
    required this.madeAt,
  });

  final String id;

  /// A canonical muscle key.
  final String muscle;

  /// −10 … +20, never 0: percentage points added to the slow part.
  final int deltaPoints;

  /// When the player made it, by the clock of the phone it was made on: the
  /// same clock its sets carry, so a phone that runs fast or slow still puts
  /// it after the training it was meant for.
  final DateTime madeAt;

  @override
  List<Object?> get props => <Object?>[id, muscle, deltaPoints, madeAt];
}
