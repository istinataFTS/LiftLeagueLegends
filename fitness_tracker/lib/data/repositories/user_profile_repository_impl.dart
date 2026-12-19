import 'dart:async';

import 'package:dartz/dartz.dart';

import '../../core/constants/app_metadata_keys.dart';
import '../../core/errors/failures.dart';
import '../../core/errors/repository_guard.dart';
import '../../core/logging/app_logger.dart';
import '../../domain/entities/user_profile.dart';
import '../../domain/entities/user_profile_summary.dart';
import '../../domain/repositories/user_profile_repository.dart';
import '../datasources/local/app_metadata_local_datasource.dart';
import '../datasources/remote/user_profile_remote_datasource.dart';
import '../dtos/supabase/supabase_user_profile_dto.dart';

class UserProfileRepositoryImpl implements UserProfileRepository {
  UserProfileRepositoryImpl({
    required this.remoteDataSource,
    required this.localDataSource,
  });

  final UserProfileRemoteDataSource remoteDataSource;

  /// Holds the phone copy of the signed-in user's own profile
  /// ([AppMetadataKeys.cachedUserProfile]) so the profile renders offline.
  final AppMetadataLocalDataSource localDataSource;

  /// Lives as long as the app: the repository is a lazy singleton.
  final StreamController<UserProfile> _ownProfileSaved =
      StreamController<UserProfile>.broadcast();

  @override
  Future<Either<Failure, UserProfile?>> getProfile(String userId) {
    return RepositoryGuard.run(() async {
      final UserProfile? profile = await remoteDataSource.getProfile(userId);
      if (profile != null) {
        await _cacheIfSignedInUser(profile);
      }
      return profile;
    });
  }

  /// Delegates to [getProfile] — exists for call-site clarity when looking up
  /// another user's profile in a social context.
  @override
  Future<Either<Failure, UserProfile?>> getProfileById(String userId) =>
      getProfile(userId);

  @override
  Future<Either<Failure, UserProfile>> upsertProfile(UserProfile profile) {
    return RepositoryGuard.run(() async {
      final UserProfile saved = await remoteDataSource.upsertProfile(profile);
      if (await _cacheIfSignedInUser(saved)) _ownProfileSaved.add(saved);
      return saved;
    });
  }

  @override
  Future<Either<Failure, UserProfile?>> getCachedProfile(String userId) {
    return RepositoryGuard.run(() async {
      final Map<String, dynamic>? json = await localDataSource.readJsonObject(
        AppMetadataKeys.cachedUserProfile,
      );
      if (json == null) {
        return null;
      }

      final SupabaseUserProfileDto dto = SupabaseUserProfileDto.fromMap(json);
      // The cache holds one account only. A different id means the copy is
      // someone else's and must not be shown.
      if (dto.id != userId) {
        return null;
      }

      return dto.toEntity();
    });
  }

  @override
  Stream<UserProfile> watchOwnProfile() => _ownProfileSaved.stream;

  @override
  Future<Either<Failure, List<UserProfileSummary>>> searchByUsername(
    String query, {
    int limit = 20,
  }) {
    return RepositoryGuard.run(
      () => remoteDataSource.searchByUsername(query, limit: limit),
    );
  }

  /// Writes [profile] to the phone copy when it belongs to the signed-in
  /// user, and says whether it does. Lookups of other users are never
  /// cached. A failed write is logged and ignored: the server call itself
  /// succeeded.
  Future<bool> _cacheIfSignedInUser(UserProfile profile) async {
    bool isOwn = false;
    try {
      final String? signedInUserId = await localDataSource.readString(
        AppMetadataKeys.currentAuthenticatedUserId,
      );
      isOwn = signedInUserId == profile.id;
      if (!isOwn) {
        return false;
      }

      await localDataSource.writeJsonObject(
        AppMetadataKeys.cachedUserProfile,
        SupabaseUserProfileDto.fromEntity(profile).toMap(),
      );
    } on Exception catch (error) {
      AppLogger.warning(
        'Could not cache the signed-in user profile: $error',
        category: 'profile',
      );
    }
    return isOwn;
  }
}
