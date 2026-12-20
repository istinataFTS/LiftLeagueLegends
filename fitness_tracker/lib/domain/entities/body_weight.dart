import 'package:equatable/equatable.dart';

/// The player's body weight, used to match them with similar players.
///
/// One number, re-entered every couple of months: the Game side asks for it
/// again once it is older than [maxAge].
class BodyWeight extends Equatable {
  const BodyWeight({
    required this.weightKg,
    required this.weighedAt,
    this.isVisible = true,
  });

  /// After this long the Game side asks for the weight again.
  static const Duration maxAge = Duration(days: 60);

  static const double minKg = 30;
  static const double maxKg = 300;

  final double weightKg;

  /// When the player last entered it. Re-entering the same number counts.
  final DateTime weighedAt;

  /// Whether other players see it on this player's Career.
  final bool isVisible;

  static bool isAllowedKg(double kg) => kg >= minKg && kg <= maxKg;

  bool isStaleAt(DateTime now) => now.difference(weighedAt) > maxAge;

  BodyWeight copyWith({
    double? weightKg,
    DateTime? weighedAt,
    bool? isVisible,
  }) {
    return BodyWeight(
      weightKg: weightKg ?? this.weightKg,
      weighedAt: weighedAt ?? this.weighedAt,
      isVisible: isVisible ?? this.isVisible,
    );
  }

  @override
  List<Object?> get props => <Object?>[weightKg, weighedAt, isVisible];
}
