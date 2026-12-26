import 'dart:async';

import 'package:dartz/dartz.dart';

import '../../core/config/app_sync_policy.dart';
import '../../core/constants/app_metadata_keys.dart';
import '../../core/errors/exceptions.dart';
import '../../core/errors/failures.dart';
import '../../core/errors/repository_guard.dart';
import '../../domain/entities/app_session.dart';
import '../../domain/entities/app_user.dart';
import '../../domain/entities/initial_cloud_migration_state.dart';
import '../../domain/repositories/app_session_repository.dart';
import '../datasources/local/app_metadata_local_datasource.dart';
import '../datasources/remote/auth_remote_datasource.dart';

class AppSessionRepositoryImpl implements AppSessionRepository {
  static const String _userKey = 'session.user';
  static const String _requiresInitialMigrationKey =
      'session.requires_initial_cloud_migration';
  static const String _lastCloudSyncAtKey = 'session.last_cloud_sync_at';

  final AppMetadataLocalDataSource localDataSource;
  final AuthRemoteDataSource authRemoteDataSource;
  final AppSyncPolicy _syncPolicy;

  /// App-lifetime singleton: created once and never closed, like
  /// SessionSyncServiceImpl's onSessionEstablished controller.
  final StreamController<void> _sessionChangesController =
      StreamController<void>.broadcast();

  /// Last resolved session. Every user-scoped query resolves its owner id
  /// through [getCurrentSession]; without this each one paid three
  /// app_metadata reads. Cleared by every session write and every auth
  /// change.
  AppSession? _cachedSession;

  /// Bumped on every invalidation, so a lookup that started before a write
  /// can't store its stale result after the write finished.
  int _cacheGeneration = 0;

  AppSessionRepositoryImpl({
    required this.localDataSource,
    required this.authRemoteDataSource,
    AppSyncPolicy syncPolicy = AppSyncPolicy.productionDefault,
  }) : _syncPolicy = syncPolicy {
    // Subscribed once for the app's lifetime. Any server-login change can
    // flip needsReauthentication, so drop the cached session and tell
    // listeners to re-read.
    authRemoteDataSource.onAuthStateChanged.listen((_) {
      _invalidateCache();
      _sessionChangesController.add(null);
    });
  }

  @override
  AppSyncPolicy get syncPolicy => _syncPolicy;

  @override
  Stream<void> watchSessionChanges() => _sessionChangesController.stream;

  @override
  Future<Either<Failure, AppSession>> getCurrentSession() async {
    final AppSession? cached = _cachedSession;
    if (cached != null) {
      return Right<Failure, AppSession>(cached);
    }

    final int generation = _cacheGeneration;
    final Either<Failure, AppSession> result = await RepositoryGuard.run(
      _readSession,
    );

    if (generation == _cacheGeneration) {
      _cachedSession = result.fold((_) => null, (session) => session);
    }

    return result;
  }

  @override
  Future<Either<Failure, void>> startAuthenticatedSession(
    AppUser user, {
    bool requiresInitialCloudMigration = true,
  }) {
    return _writeThenInvalidate(() async {
      await localDataSource.writeJsonObject(_userKey, <String, dynamic>{
        'id': user.id,
        'email': user.email,
        'displayName': user.displayName,
      });
      await localDataSource.writeBool(
        _requiresInitialMigrationKey,
        requiresInitialCloudMigration,
      );
      await localDataSource.writeString(
        AppMetadataKeys.currentAuthenticatedUserId,
        user.id,
      );

      if (requiresInitialCloudMigration) {
        await localDataSource.delete(
          AppMetadataKeys.initialCloudMigrationCompleted,
        );
        await localDataSource.delete(
          AppMetadataKeys.initialCloudMigrationCompletedAt,
        );
      } else {
        await clearInitialCloudMigrationState();
      }
    });
  }

  @override
  Future<Either<Failure, void>> completeInitialCloudMigration() {
    return _writeThenInvalidate(() async {
      await localDataSource.writeBool(_requiresInitialMigrationKey, false);
      await localDataSource.writeBool(
        AppMetadataKeys.initialCloudMigrationCompleted,
        true,
      );
      await localDataSource.writeDateTime(
        AppMetadataKeys.initialCloudMigrationCompletedAt,
        DateTime.now(),
      );
      await clearInitialCloudMigrationState();
    });
  }

  @override
  Future<Either<Failure, InitialCloudMigrationState?>>
  getInitialCloudMigrationState() {
    return RepositoryGuard.run(() async {
      final json = await localDataSource.readJsonObject(
        AppMetadataKeys.initialCloudMigrationState,
      );

      if (json == null) {
        return null;
      }

      return InitialCloudMigrationState.fromJson(json);
    });
  }

  @override
  Future<Either<Failure, void>> saveInitialCloudMigrationState(
    InitialCloudMigrationState state,
  ) {
    return RepositoryGuard.run(() async {
      await localDataSource.writeJsonObject(
        AppMetadataKeys.initialCloudMigrationState,
        state.toJson(),
      );
    });
  }

  @override
  Future<Either<Failure, void>> clearInitialCloudMigrationState() {
    return RepositoryGuard.run(() async {
      await localDataSource.delete(AppMetadataKeys.initialCloudMigrationState);
    });
  }

  @override
  Future<Either<Failure, void>> recordSuccessfulCloudSync(DateTime syncedAt) {
    return _writeThenInvalidate(() async {
      await localDataSource.writeDateTime(_lastCloudSyncAtKey, syncedAt);
    });
  }

  @override
  Future<Either<Failure, void>> clearSession() {
    return _writeThenInvalidate(() async {
      await localDataSource.delete(_userKey);
      await localDataSource.delete(AppMetadataKeys.cachedUserProfile);
      await localDataSource.delete(AppMetadataKeys.cachedBodyWeight);
      await localDataSource.delete(AppMetadataKeys.cachedFatigueAdjustments);
      await localDataSource.delete(_requiresInitialMigrationKey);
      await localDataSource.delete(_lastCloudSyncAtKey);
      await localDataSource.delete(AppMetadataKeys.currentAuthenticatedUserId);
      await localDataSource.delete(
        AppMetadataKeys.initialCloudMigrationCompleted,
      );
      await localDataSource.delete(
        AppMetadataKeys.initialCloudMigrationCompletedAt,
      );
      await clearInitialCloudMigrationState();
    });
  }

  /// Identity comes from the phone. gotrue's user wins when present; when
  /// gotrue has lost its session, the phone's persisted user keeps the app
  /// open with [AppSession.needsReauthentication] set.
  Future<AppSession> _readSession() async {
    final userJson = await localDataSource.readJsonObject(_userKey);
    final requiresInitialMigration =
        await localDataSource.readBool(_requiresInitialMigrationKey) ?? false;
    final lastCloudSyncAt = await localDataSource.readDateTime(
      _lastCloudSyncAtKey,
    );

    AppUser? localUser;
    if (userJson != null) {
      localUser = AppUser(
        id: userJson['id'] as String,
        email: userJson['email'] as String,
        displayName: userJson['displayName'] as String?,
      );
    }

    if (authRemoteDataSource.isConfigured) {
      final remoteUser = await authRemoteDataSource.getCurrentUser();

      if (remoteUser != null) {
        return AppSession(
          user: remoteUser,
          requiresInitialCloudMigration: requiresInitialMigration,
          lastCloudSyncAt: lastCloudSyncAt,
        );
      }

      if (localUser != null) {
        // gotrue dropped its session (refresh token revoked, project
        // paused, signed out elsewhere) but the phone still holds this
        // user's session. Only the user's own sign-out removes it, so the
        // app stays open on local data and sync waits for a re-sign-in.
        return AppSession(
          user: localUser,
          requiresInitialCloudMigration: requiresInitialMigration,
          lastCloudSyncAt: lastCloudSyncAt,
          needsReauthentication: true,
        );
      }

      throw const MissingUserContextException(
        operation:
            'getCurrentSession (no remote user and no local user persisted)',
      );
    }

    if (localUser == null) {
      throw const MissingUserContextException(
        operation:
            'getCurrentSession (no local user persisted and remote auth is not configured)',
      );
    }

    return AppSession(
      user: localUser,
      requiresInitialCloudMigration: requiresInitialMigration,
      lastCloudSyncAt: lastCloudSyncAt,
    );
  }

  /// Runs a session write, then drops the cached session so the next
  /// lookup sees the new values. Invalidates even when the write failed:
  /// a partial write must not leave a stale session in memory.
  Future<Either<Failure, void>> _writeThenInvalidate(
    Future<void> Function() write,
  ) async {
    final Either<Failure, void> result = await RepositoryGuard.run(write);
    _invalidateCache();
    return result;
  }

  void _invalidateCache() {
    _cachedSession = null;
    _cacheGeneration++;
  }
}
