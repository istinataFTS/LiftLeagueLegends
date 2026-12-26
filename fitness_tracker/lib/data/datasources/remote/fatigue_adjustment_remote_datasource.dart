import '../../../domain/entities/fatigue_adjustment.dart';

abstract class FatigueAdjustmentRemoteDataSource {
  bool get isConfigured;

  /// The user's adjustments made at or after [since], oldest first.
  Future<List<FatigueAdjustment>> fetchSince(String userId, DateTime since);

  /// Inserts one adjustment; the server sets its time.
  Future<FatigueAdjustment> insert(
    String userId, {
    required String muscle,
    required int deltaPoints,
  });
}
