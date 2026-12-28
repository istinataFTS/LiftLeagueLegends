import '../../../domain/entities/fatigue_adjustment.dart';
import 'fatigue_adjustment_remote_datasource.dart';

class NoopFatigueAdjustmentRemoteDataSource
    implements FatigueAdjustmentRemoteDataSource {
  const NoopFatigueAdjustmentRemoteDataSource();

  @override
  bool get isConfigured => false;

  @override
  Future<List<FatigueAdjustment>> fetchSince(
    String userId,
    DateTime since,
  ) async => const <FatigueAdjustment>[];

  @override
  Future<FatigueAdjustment> insert(
    String userId, {
    required String muscle,
    required int deltaPoints,
    required DateTime madeAt,
  }) {
    throw UnsupportedError(
      'NoopFatigueAdjustmentRemoteDataSource does not support insert.',
    );
  }
}
