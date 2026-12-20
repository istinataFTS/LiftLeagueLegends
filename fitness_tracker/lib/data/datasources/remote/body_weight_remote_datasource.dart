import '../../../domain/entities/body_weight.dart';

abstract class BodyWeightRemoteDataSource {
  bool get isConfigured;

  /// The signed-in user's own row, or null when they have never set one.
  Future<BodyWeight?> fetchOwn(String userId);

  /// Inserts or replaces the signed-in user's weight and weighing date,
  /// leaving an existing row's visibility as it is.
  Future<BodyWeight> upsert(String userId, BodyWeight weight);

  /// Shows or hides the signed-in user's weight from other players.
  Future<BodyWeight> updateVisibility(String userId, bool isVisible);

  /// Another player's weight when they show it, else null
  /// (`player_body_weight` on the server).
  Future<double?> fetchVisibleKg(String userId);
}
