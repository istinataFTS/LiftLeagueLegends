import '../../../domain/entities/fatigue_adjustment.dart';

abstract class FatigueAdjustmentRemoteDataSource {
  bool get isConfigured;

  /// The user's adjustments made at or after [since], oldest first.
  Future<List<FatigueAdjustment>> fetchSince(String userId, DateTime since);

  /// Inserts one adjustment made at [madeAt] by this phone's clock.
  Future<FatigueAdjustment> insert(
    String userId, {
    required String muscle,
    required int deltaPoints,
    required DateTime madeAt,
  });
}
