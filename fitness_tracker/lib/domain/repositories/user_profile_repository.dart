import 'package:dartz/dartz.dart';

import '../../core/errors/failures.dart';
import '../entities/user_profile.dart';
import '../entities/user_profile_summary.dart';

abstract class UserProfileRepository {
  /// Returns the full profile for [userId], or `null` if the row doesn't exist.
  /// Works for both the signed-in user and any other user (social lookups).
  Future<Either<Failure, UserProfile?>> getProfile(String userId);

  /// Semantic alias for [getProfile] — use this when looking up another user's
  /// profile to make the calling intent obvious.
  Future<Either<Failure, UserProfile?>> getProfileById(String userId);

  /// Inserts or updates the profile row for [profile.id].
  Future<Either<Failure, UserProfile>> upsertProfile(UserProfile profile);

  /// The signed-in user's own profile as last fetched from the server and
  /// kept on the phone. Returns `null` when nothing is cached or the cached
  /// copy belongs to a different user. Never touches the network.
  Future<Either<Failure, UserProfile?>> getCachedProfile(String userId);

  /// Sets only the signed-in user's photo link ([avatarUrl] null clears
  /// it). The rest of the profile stays as the server has it, so a rename
  /// made meanwhile (on Training's Profile, or another phone) is kept.
  Future<Either<Failure, UserProfile>> updateAvatarUrl(
    String userId,
    String? avatarUrl,
  );

  /// The signed-in user's own profile each time it is saved, so every
  /// screen showing it (Training's Profile, the Game's Career) stays in step
  /// when one of them changes it.
  Stream<UserProfile> watchOwnProfile();

  /// Returns profiles whose username contains [query] (case-insensitive).
  /// Results are limited to [limit] entries (default 20).
  Future<Either<Failure, List<UserProfileSummary>>> searchByUsername(
    String query, {
    int limit = 20,
  });
}
