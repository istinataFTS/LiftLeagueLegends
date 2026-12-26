import 'package:equatable/equatable.dart';

/// A manual change to one muscle's fatigue (design rule 5). The server
/// stamps [createdAt].
class FatigueAdjustment extends Equatable {
  const FatigueAdjustment({
    required this.id,
    required this.muscle,
    required this.deltaPoints,
    required this.createdAt,
  });

  final String id;

  /// A canonical muscle key.
  final String muscle;

  /// −10 … +20, never 0: percentage points added to the slow part.
  final int deltaPoints;
  final DateTime createdAt;

  @override
  List<Object?> get props => <Object?>[id, muscle, deltaPoints, createdAt];
}
