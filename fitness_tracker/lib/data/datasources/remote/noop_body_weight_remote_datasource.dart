import '../../../domain/entities/body_weight.dart';
import 'body_weight_remote_datasource.dart';

class NoopBodyWeightRemoteDataSource implements BodyWeightRemoteDataSource {
  const NoopBodyWeightRemoteDataSource();

  @override
  bool get isConfigured => false;

  @override
  Future<BodyWeight?> fetchOwn(String userId) async => null;

  @override
  Future<BodyWeight> upsert(String userId, BodyWeight weight) {
    throw UnsupportedError(
      'NoopBodyWeightRemoteDataSource does not support upsert.',
    );
  }

  @override
  Future<BodyWeight> updateVisibility(String userId, bool isVisible) {
    throw UnsupportedError(
      'NoopBodyWeightRemoteDataSource does not support updateVisibility.',
    );
  }

  @override
  Future<double?> fetchVisibleKg(String userId) async => null;
}
