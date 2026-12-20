import 'package:dartz/dartz.dart';

import '../../core/constants/app_metadata_keys.dart';
import '../../core/errors/failures.dart';
import '../../core/errors/repository_guard.dart';
import '../../core/logging/app_logger.dart';
import '../../domain/entities/body_weight.dart';
import '../../domain/repositories/body_weight_repository.dart';
import '../datasources/local/app_metadata_local_datasource.dart';
import '../datasources/remote/body_weight_remote_datasource.dart';
import '../dtos/supabase/supabase_body_weight_dto.dart';

class BodyWeightRepositoryImpl implements BodyWeightRepository {
  BodyWeightRepositoryImpl({
    required this.remoteDataSource,
    required this.localDataSource,
  });

  final BodyWeightRemoteDataSource remoteDataSource;

  /// Holds the phone copy ([AppMetadataKeys.cachedBodyWeight]).
  final AppMetadataLocalDataSource localDataSource;

  /// The end of the last own-weight server call. [fetch], [save] and
  /// [setVisible] run one after another: the Game side refreshes the weight
  /// in the background as it opens, and a slow refresh answered before a
  /// save could otherwise land after it, putting the old weight back on the
  /// phone and on screen.
  Future<void> _lastCall = Future<void>.value();

  Future<T> _inTurn<T>(Future<T> Function() call) {
    final Future<T> result = _lastCall.then((_) => call());
    _lastCall = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  @override
  Future<Either<Failure, BodyWeight?>> getCached(String userId) {
    return RepositoryGuard.run(() async {
      final Map<String, dynamic>? json = await localDataSource.readJsonObject(
        AppMetadataKeys.cachedBodyWeight,
      );
      if (json == null) return null;

      final SupabaseBodyWeightDto dto = SupabaseBodyWeightDto.fromMap(json);
      // The copy holds one account only.
      if (dto.userId != userId) return null;

      return dto.toEntity();
    });
  }

  @override
  Future<Either<Failure, BodyWeight?>> fetch(String userId) {
    return _inTurn(
      () => RepositoryGuard.run(() async {
        final BodyWeight? weight = await remoteDataSource.fetchOwn(userId);
        if (weight != null) await _keepOnPhone(userId, weight);
        return weight;
      }),
    );
  }

  @override
  Future<Either<Failure, BodyWeight>> save(String userId, BodyWeight weight) {
    return _inTurn(
      () => RepositoryGuard.run(() async {
        final BodyWeight saved = await remoteDataSource.upsert(userId, weight);
        await _keepOnPhone(userId, saved);
        return saved;
      }),
    );
  }

  @override
  Future<Either<Failure, BodyWeight>> setVisible(
    String userId,
    bool isVisible,
  ) {
    return _inTurn(
      () => RepositoryGuard.run(() async {
        final BodyWeight saved = await remoteDataSource.updateVisibility(
          userId,
          isVisible,
        );
        await _keepOnPhone(userId, saved);
        return saved;
      }),
    );
  }

  @override
  Future<Either<Failure, double?>> fetchVisibleKgFor(String userId) {
    return RepositoryGuard.run(() => remoteDataSource.fetchVisibleKg(userId));
  }

  /// Writes the phone copy while [userId] is still the signed-in user: an
  /// answer that arrives after sign-out (which deletes the copy) must not
  /// put it back. A failed write is logged and ignored: the server call
  /// itself succeeded.
  Future<void> _keepOnPhone(String userId, BodyWeight weight) async {
    try {
      final String? signedInUserId = await localDataSource.readString(
        AppMetadataKeys.currentAuthenticatedUserId,
      );
      if (signedInUserId != userId) return;

      await localDataSource.writeJsonObject(
        AppMetadataKeys.cachedBodyWeight,
        SupabaseBodyWeightDto.fromEntity(userId, weight).toMap(),
      );
    } on Exception catch (error) {
      AppLogger.warning(
        'Could not keep the body weight on the phone: $error',
        category: 'game',
      );
    }
  }
}
