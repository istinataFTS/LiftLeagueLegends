import 'package:dartz/dartz.dart';

import '../../core/constants/app_metadata_keys.dart';
import '../../core/errors/failures.dart';
import '../../core/errors/repository_guard.dart';
import '../../core/logging/app_logger.dart';
import '../../core/time/clock.dart';
import '../../core/time/system_clock.dart';
import '../../domain/entities/fatigue_adjustment.dart';
import '../../domain/fatigue/fatigue_constants.dart';
import '../../domain/repositories/fatigue_adjustment_repository.dart';
import '../datasources/local/app_metadata_local_datasource.dart';
import '../datasources/remote/fatigue_adjustment_remote_datasource.dart';
import '../dtos/supabase/supabase_fatigue_adjustment_dto.dart';

class FatigueAdjustmentRepositoryImpl implements FatigueAdjustmentRepository {
  FatigueAdjustmentRepositoryImpl({
    required this.remoteDataSource,
    required this.localDataSource,
    Clock clock = const SystemClock(),
  }) : _clock = clock;

  final FatigueAdjustmentRemoteDataSource remoteDataSource;

  /// Holds the phone copy ([AppMetadataKeys.cachedFatigueAdjustments]).
  final AppMetadataLocalDataSource localDataSource;
  final Clock _clock;

  /// Server calls run one after another: a slow refresh answered after an
  /// add would otherwise put the old list back on the phone.
  Future<void> _lastCall = Future<void>.value();

  Future<T> _inTurn<T>(Future<T> Function() call) {
    final Future<T> result = _lastCall.then((_) => call());
    _lastCall = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  @override
  Future<Either<Failure, List<FatigueAdjustment>>> getCached(String userId) {
    return RepositoryGuard.run(() => _readCopy(userId));
  }

  @override
  Future<Either<Failure, List<FatigueAdjustment>>> fetch(String userId) {
    return _inTurn(
      () => RepositoryGuard.run(() async {
        final List<FatigueAdjustment> list = await remoteDataSource.fetchSince(
          userId,
          _clock.now().subtract(FatigueConstants.replayWindow),
        );
        await _keepOnPhone(userId, list);
        return list;
      }),
    );
  }

  @override
  Future<Either<Failure, FatigueAdjustment>> add(
    String userId, {
    required String muscle,
    required int deltaPoints,
  }) {
    // Now, not when its turn comes: a set logged meanwhile must stay after it.
    final DateTime madeAt = _clock.now();
    return _inTurn(
      () => RepositoryGuard.run(() async {
        final FatigueAdjustment saved = await remoteDataSource.insert(
          userId,
          muscle: muscle,
          deltaPoints: deltaPoints,
          madeAt: madeAt,
        );
        // The server has it now: an unreadable copy must not turn this into
        // "couldn't save". The next fetch brings the older ones back.
        final List<FatigueAdjustment> kept = (await getCached(
          userId,
        )).getOrElse(() => const <FatigueAdjustment>[]);
        await _keepOnPhone(userId, <FatigueAdjustment>[...kept, saved]);
        return saved;
      }),
    );
  }

  Future<List<FatigueAdjustment>> _readCopy(String userId) async {
    final Map<String, dynamic>? json = await localDataSource.readJsonObject(
      AppMetadataKeys.cachedFatigueAdjustments,
    );
    if (json == null || json['user_id'] != userId) {
      return const <FatigueAdjustment>[];
    }
    return <FatigueAdjustment>[
      for (final dynamic item in json['items'] as List<dynamic>)
        SupabaseFatigueAdjustmentDto.fromMap(
          Map<String, dynamic>.from(item as Map),
        ).toEntity(),
    ];
  }

  /// Writes the copy (last 180 days) while [userId] is still signed in; a
  /// failed write is logged and ignored — the server call succeeded.
  Future<void> _keepOnPhone(String userId, List<FatigueAdjustment> list) async {
    try {
      final String? signedIn = await localDataSource.readString(
        AppMetadataKeys.currentAuthenticatedUserId,
      );
      if (signedIn != userId) return;
      final DateTime from = _clock.now().subtract(
        FatigueConstants.replayWindow,
      );
      await localDataSource.writeJsonObject(
        AppMetadataKeys.cachedFatigueAdjustments,
        <String, dynamic>{
          'user_id': userId,
          'items': <Map<String, dynamic>>[
            for (final FatigueAdjustment a in list)
              if (!a.madeAt.isBefore(from))
                SupabaseFatigueAdjustmentDto.fromEntity(userId, a).toMap(),
          ],
        },
      );
    } on Exception catch (error) {
      AppLogger.warning(
        'Could not keep fatigue adjustments on the phone: $error',
        category: 'fatigue',
      );
    }
  }
}
