import 'dart:async';

import '../../core/logging/app_logger.dart';
import '../../data/datasources/local/exercise_local_datasource.dart';
import '../../data/datasources/local/meal_local_datasource.dart';
import '../../data/datasources/local/muscle_stimulus_local_datasource.dart';
import '../../data/datasources/local/nutrition_log_local_datasource.dart';
import '../../data/datasources/local/pending_sync_delete_local_datasource.dart';
import '../../data/datasources/local/workout_set_local_datasource.dart';
import '../../data/datasources/remote/auth_remote_datasource.dart';
import '../enums/sync_trigger.dart';
import '../sync/sync_orchestrator.dart';
import 'session_sync_service.dart';
import '../../domain/entities/app_user.dart';
import '../../domain/repositories/app_session_repository.dart';
import '../../domain/usecases/muscle_stimulus/rebuild_muscle_stimulus_from_workout_history.dart';

class SessionSyncServiceImpl implements SessionSyncService {
  final AppSessionRepository appSessionRepository;
  final AuthRemoteDataSource authRemoteDataSource;
  final SyncOrchestrator syncOrchestrator;
  final RebuildMuscleStimulusFromWorkoutHistory rebuildMuscleStimulus;
  final ExerciseLocalDataSource exerciseLocalDataSource;
  final MealLocalDataSource mealLocalDataSource;
  final MuscleStimulusLocalDataSource muscleStimulusLocalDataSource;
  final NutritionLogLocalDataSource nutritionLogLocalDataSource;
  final WorkoutSetLocalDataSource workoutSetLocalDataSource;
  final PendingSyncDeleteLocalDataSource pendingSyncDeleteLocalDataSource;

  // App-lifetime singleton: the controller is created once and never closed,
  // matching AppSettingsRepositoryImpl's broadcast controller.
  final StreamController<void> _onSessionEstablishedController =
      StreamController<void>.broadcast();

  @override
  Stream<void> get onSessionEstablished =>
      _onSessionEstablishedController.stream;

  SessionSyncServiceImpl({
    required this.appSessionRepository,
    required this.authRemoteDataSource,
    required this.syncOrchestrator,
    required this.rebuildMuscleStimulus,
    required this.exerciseLocalDataSource,
    required this.mealLocalDataSource,
    required this.muscleStimulusLocalDataSource,
    required this.nutritionLogLocalDataSource,
    required this.workoutSetLocalDataSource,
    required this.pendingSyncDeleteLocalDataSource,
  });

  @override
  Future<SessionSyncActionResult> establishAuthenticatedSession(
    AppUser user,
  ) async {
    final startSessionResult = await appSessionRepository
        .startAuthenticatedSession(user);

    return await startSessionResult.fold(
      (failure) async {
        AppLogger.error(
          'Failed to persist authenticated session',
          category: 'session',
          error: failure,
        );

        return SessionSyncActionResult(
          status: SessionSyncActionStatus.failed,
          message:
              'failed to persist authenticated session: ${failure.message}',
        );
      },
      (_) async {
        AppLogger.info(
          'Authenticated session persisted; starting authenticated session synchronization',
          category: 'session',
        );

        final syncResult = await syncOrchestrator.run(
          SyncTrigger.initialSignIn,
        );

        if (syncResult.isFailure) {
          return SessionSyncActionResult(
            status: SessionSyncActionStatus.failed,
            message: 'initial sign-in sync failed: ${syncResult.message}',
            syncResult: syncResult,
          );
        }

        if (syncResult.isSkipped) {
          return SessionSyncActionResult(
            status: SessionSyncActionStatus.skipped,
            message: 'initial sign-in sync skipped: ${syncResult.message}',
            syncResult: syncResult,
          );
        }

        // After a successful pull, the workout_sets table is repopulated from
        // Supabase.  Rebuild the muscle_stimulus projection so the body map
        // and fatigue views immediately reflect the restored training history.
        // muscle_stimulus is derived data — it is never synced remotely.
        await _rebuildMuscleStimulus(user.id);

        // Announce the fully-established session so reactive listeners
        // (ProfileCubit) swap the auth gate to the app. Completed path
        // only — never skipped/failed.
        _onSessionEstablishedController.add(null);

        return SessionSyncActionResult(
          status: SessionSyncActionStatus.completed,
          message: 'authenticated session established',
          syncResult: syncResult,
        );
      },
    );
  }

  @override
  Future<SessionSyncActionResult> runManualRefresh() async {
    final syncResult = await syncOrchestrator.run(SyncTrigger.manualRefresh);

    switch (syncResult.status) {
      case SyncRunStatus.completed:
        return SessionSyncActionResult(
          status: SessionSyncActionStatus.completed,
          message: 'manual refresh completed successfully',
          syncResult: syncResult,
        );
      case SyncRunStatus.skipped:
        return SessionSyncActionResult(
          status: SessionSyncActionStatus.skipped,
          message: 'manual refresh skipped: ${syncResult.message}',
          syncResult: syncResult,
        );
      case SyncRunStatus.failed:
        return SessionSyncActionResult(
          status: SessionSyncActionStatus.failed,
          message: 'manual refresh failed: ${syncResult.message}',
          syncResult: syncResult,
        );
    }
  }

  @override
  Future<int> countUnsyncedChanges() async {
    final List<int> counts = await Future.wait<int>(<Future<int>>[
      workoutSetLocalDataSource.getPendingSyncSets().then(
        (rows) => rows.length,
      ),
      mealLocalDataSource.getPendingSyncMeals().then((rows) => rows.length),
      nutritionLogLocalDataSource.getPendingSyncLogs().then(
        (rows) => rows.length,
      ),
      exerciseLocalDataSource.getPendingSyncExercises().then(
        (rows) => rows.length,
      ),
      pendingSyncDeleteLocalDataSource.countAll(),
    ]);

    return counts.fold<int>(0, (int sum, int count) => sum + count);
  }

  @override
  Future<SessionSyncActionResult> signOut() async {
    // Capture the owner id now, before the session is cleared. A failed
    // lookup (no authenticated user in context) yields null and we skip
    // the per-owner clear — there is no longer a guest bucket to fall back
    // to. The pending-delete queue is still drained below.
    final sessionResult = await appSessionRepository.getCurrentSession();
    final ownerId = sessionResult.fold((_) => null, (s) => s.user.id);

    // gotrue removes its own session before the network call, so a failure
    // here (offline, timeout) only means the refresh token wasn't revoked
    // on the server. The user asked to sign out: finish it on the phone.
    try {
      await authRemoteDataSource.signOut();
    } catch (error) {
      AppLogger.warning(
        'Remote sign-out failed; continuing with local sign-out: $error',
        category: 'session',
      );
    }

    final clearSessionResult = await appSessionRepository.clearSession();

    return await clearSessionResult.fold(
      (failure) async {
        AppLogger.error(
          'Remote sign-out succeeded but local session clear failed',
          category: 'session',
          error: failure,
        );

        // Best-effort data cleanup even when the session clear failed.
        // The AuthSessionShell key change is the primary safeguard, but a
        // clean database is still important for fresh installs or edge cases.
        await _clearAllLocalUserData(ownerId);

        return SessionSyncActionResult(
          status: SessionSyncActionStatus.failed,
          message:
              'sign-out succeeded remotely but local session reset failed: ${failure.message}',
        );
      },
      (_) async {
        await _clearAllLocalUserData(ownerId);

        AppLogger.info(
          'Session signed out, local session reset, and local user data cleared',
          category: 'session',
        );

        return const SessionSyncActionResult(
          status: SessionSyncActionStatus.completed,
          message: 'sign-out completed successfully',
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Private helpers
  // ---------------------------------------------------------------------------

  /// Rebuilds [muscle_stimulus] rows from [workout_sets] for [userId].
  ///
  /// Called after the initial sign-in pull so that the body map and fatigue
  /// views immediately reflect training history restored from Supabase.
  /// Failures are non-fatal — the user can still use the app; the map will
  /// self-heal on the next workout log.
  Future<void> _rebuildMuscleStimulus(String userId) async {
    AppLogger.info(
      'Rebuilding muscle stimulus from restored workout history...',
      category: 'session',
    );

    final rebuildStart = DateTime.now();
    final result = await rebuildMuscleStimulus(userId);
    final elapsed = DateTime.now().difference(rebuildStart);

    result.fold(
      (failure) {
        AppLogger.warning(
          'Muscle stimulus rebuild failed after sign-in: ${failure.message}',
          category: 'session',
        );
      },
      (_) {
        AppLogger.info(
          'Muscle stimulus rebuilt in ${elapsed.inMilliseconds}ms',
          category: 'session',
        );
      },
    );
  }

  /// Clears local data belonging to [ownerId].
  ///
  /// If [ownerId] is null the session lookup failed and nothing is cleared.
  /// Ordering matters for FK integrity: meals before nutrition_logs.
  Future<void> _clearAllLocalUserData(String? ownerId) async {
    if (ownerId == null) return;

    try {
      // meals first — nutrition_logs.meal_id → meals.id FK
      await mealLocalDataSource.clearMealsForOwner(ownerId);
      await nutritionLogLocalDataSource.clearLogsForOwner(ownerId);
      await workoutSetLocalDataSource.clearSetsForOwner(ownerId);
      await Future.wait(<Future<void>>[
        exerciseLocalDataSource.clearUserOwnedExercises(ownerId),
        muscleStimulusLocalDataSource.clearStimulusForUser(ownerId),
      ]);

      // Clear the pending-delete queue regardless. The table has no owner
      // column, so all entries belong to whichever user was active. Leaving
      // them in causes the next session's sync to attempt the old user's
      // server deletes with the new user's auth token (Supabase RLS would
      // block them, but they'd keep retrying and polluting logs).
      await pendingSyncDeleteLocalDataSource.clearAll();
    } catch (error) {
      AppLogger.warning(
        'Failed to fully clear local user data on sign-out: $error',
        category: 'session',
      );
    }
  }
}
