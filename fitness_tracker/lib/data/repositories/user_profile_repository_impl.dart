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

  /// Profile saves the server has answered. A read that was on its way
  /// while one landed may carry the profile from before it, so it must not
  /// replace the saved phone copy. Counted as soon as the server answers:
  /// counting after the save's own phone write left a gap in which the
  /// read could still write after it.
  int _saves = 0;

  @override
  Future<Either<Failure, UserProfile?>> getProfile(String userId) {
    return RepositoryGuard.run(() async {
      final int savesBefore = _saves;
      final UserProfile? profile = await remoteDataSource.getProfile(userId);
      if (profile != null) {
        await _cacheIfSignedInUser(profile, unlessSavedSince: savesBefore);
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
      _saves++;
      await _announceIfOwn(saved);
      return saved;
    });
  }

  @override
  Future<Either<Failure, UserProfile>> updateAvatarUrl(
    String userId,
    String? avatarUrl,
  ) {
    return RepositoryGuard.run(() async {
      final UserProfile saved = await remoteDataSource.updateAvatarUrl(
        userId,
        avatarUrl,
      );
      _saves++;
      await _announceIfOwn(saved);
      return saved;
    });
  }

  /// Keeps [saved] on the phone and tells [watchOwnProfile] listeners when
  /// it is the signed-in user's own profile.
  Future<void> _announceIfOwn(UserProfile saved) async {
    if (await _cacheIfSignedInUser(saved)) _ownProfileSaved.add(saved);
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
  ///
  /// With [unlessSavedSince] (a read's count of [_saves] when it set out)
  /// the copy is left alone if a save has landed since.
  Future<bool> _cacheIfSignedInUser(
    UserProfile profile, {
    int? unlessSavedSince,
  }) async {
    bool isOwn = false;
    try {
      final String? signedInUserId = await localDataSource.readString(
        AppMetadataKeys.currentAuthenticatedUserId,
      );
      isOwn = signedInUserId == profile.id;
      if (!isOwn) {
        return false;
      }
      // Checked with no wait before the write, so no save can land between.
      if (unlessSavedSince != null && _saves != unlessSavedSince) return true;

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
