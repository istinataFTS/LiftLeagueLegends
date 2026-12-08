import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/config/app_sync_policy.dart';
import 'package:fitness_tracker/core/enums/conflict_resolution_strategy.dart';
import 'package:fitness_tracker/core/enums/sync_trigger.dart';
import 'package:fitness_tracker/core/errors/failures.dart';
import 'package:fitness_tracker/core/errors/sync_exceptions.dart';
import 'package:fitness_tracker/core/network/network_status_service.dart';
import 'package:fitness_tracker/core/sync/initial_cloud_migration_coordinator.dart';
import 'package:fitness_tracker/core/sync/remote_sync_availability.dart';
import 'package:fitness_tracker/core/sync/remote_sync_runtime_policy.dart';
import 'package:fitness_tracker/core/sync/post_sync_hook.dart';
import 'package:fitness_tracker/core/sync/sync_feature.dart';
import 'package:fitness_tracker/core/sync/sync_orchestrator.dart';
import 'package:fitness_tracker/core/sync/sync_orchestrator_impl.dart';
import 'package:fitness_tracker/core/time/clock.dart';
import 'package:fitness_tracker/core/time/system_clock.dart';
import 'package:fitness_tracker/data/sync/entity_sync_batch_failure.dart';
import 'package:fitness_tracker/domain/entities/app_session.dart';
import 'package:fitness_tracker/domain/entities/app_user.dart';
import 'package:fitness_tracker/domain/repositories/app_session_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockAppSessionRepository extends Mock implements AppSessionRepository {}

class MockNetworkStatusService extends Mock implements NetworkStatusService {}

class MockInitialCloudMigrationCoordinator extends Mock
    implements InitialCloudMigrationCoordinator {}

/// Always-run hook that records each invocation so tests can assert it ran
/// even when a feature push failed.
class RecordingPostSyncHook implements PostSyncHook {
  RecordingPostSyncHook(this._log);

  final List<String> _log;

  @override
  String get name => 'recording_hook';

  @override
  Set<String> get triggeringFeatures => const <String>{};

  @override
  Future<void> run(PostSyncContext context) async => _log.add('hook');
}

/// Clock the test moves by hand.
class _TestClock extends Clock {
  _TestClock(this.current);

  DateTime current;

  @override
  DateTime now() => current;

  void advance(Duration by) => current = current.add(by);
}

void main() {
  late MockAppSessionRepository repository;
  late MockNetworkStatusService networkStatusService;
  late MockInitialCloudMigrationCoordinator initialCloudMigrationCoordinator;
  late SyncOrchestrator orchestrator;
  late List<String> executionLog;

  const runtimePolicy = RemoteSyncRuntimePolicy(
    isSupabaseEnabled: true,
    supabaseUrl: 'https://example.supabase.co',
    supabaseAnonKey: 'anon-key',
  );

  AppSession authenticatedSession({
    bool requiresInitialCloudMigration = false,
    bool needsReauthentication = false,
  }) {
    return AppSession(
      user: const AppUser(id: 'user-1', email: 'user@test.com'),
      requiresInitialCloudMigration: requiresInitialCloudMigration,
      needsReauthentication: needsReauthentication,
    );
  }

  SyncOrchestratorImpl buildOrchestrator({
    AppSyncPolicy? policy,
    List<SyncFeature>? features,
    Clock? clock,
  }) {
    return SyncOrchestratorImpl(
      clock: clock ?? const SystemClock(),
      appSessionRepository: repository,
      syncPolicy: policy ?? AppSyncPolicy.productionDefault,
      remoteSyncAvailability: RemoteSyncAvailability(
        runtimePolicy: runtimePolicy,
        networkStatusService: networkStatusService,
      ),
      initialCloudMigrationCoordinator: initialCloudMigrationCoordinator,
      features:
          features ??
          [
            SyncFeature(
              name: 'targets',
              syncPendingChanges: () async => executionLog.add('targets'),
              pullRemoteChanges: (_, __) async {},
            ),
            SyncFeature(
              name: 'workout_sets',
              syncPendingChanges: () async => executionLog.add('workout_sets'),
              pullRemoteChanges: (_, __) async {},
            ),
          ],
    );
  }

  setUp(() {
    repository = MockAppSessionRepository();
    networkStatusService = MockNetworkStatusService();
    initialCloudMigrationCoordinator = MockInitialCloudMigrationCoordinator();
    executionLog = <String>[];

    when(
      () => repository.syncPolicy,
    ).thenReturn(AppSyncPolicy.productionDefault);

    when(
      () => repository.recordSuccessfulCloudSync(any()),
    ).thenAnswer((_) async => const Right(null));

    when(
      () => networkStatusService.isNetworkAvailable(),
    ).thenAnswer((_) async => true);

    when(() => initialCloudMigrationCoordinator.runIfRequired()).thenAnswer(
      (_) async => const InitialCloudMigrationResult(
        status: InitialCloudMigrationStatus.completed,
        message: 'initial cloud migration completed successfully',
      ),
    );

    orchestrator = buildOrchestrator();
  });

  // "skips when session is guest" test removed: every reachable session is
  // authenticated. The session-lookup-failure path is still covered below.

  test(
    'runs feature sync in registration order for authenticated session',
    () async {
      when(
        () => repository.getCurrentSession(),
      ).thenAnswer((_) async => Right(authenticatedSession()));

      final result = await orchestrator.run(SyncTrigger.appLaunch);

      expect(result.status, SyncRunStatus.completed);
      expect(executionLog, <String>['targets', 'workout_sets']);
      verify(() => repository.recordSuccessfulCloudSync(any())).called(1);
      verifyNever(() => initialCloudMigrationCoordinator.runIfRequired());
    },
  );

  test('fails when session lookup fails', () async {
    when(
      () => repository.getCurrentSession(),
    ).thenAnswer((_) async => const Left(CacheFailure('session unavailable')));

    final result = await orchestrator.run(SyncTrigger.appLaunch);

    expect(result.status, SyncRunStatus.failed);
    expect(result.message, contains('session lookup failed'));
    expect(executionLog, isEmpty);
  });

  test(
    'fails when one feature sync throws and does not record sync time',
    () async {
      orchestrator = buildOrchestrator(
        features: [
          SyncFeature(
            name: 'targets',
            syncPendingChanges: () async => executionLog.add('targets'),
            pullRemoteChanges: (_, __) async {},
          ),
          SyncFeature(
            name: 'workout_sets',
            syncPendingChanges: () async => throw StateError('boom'),
            pullRemoteChanges: (_, __) async {},
          ),
        ],
      );

      when(
        () => repository.getCurrentSession(),
      ).thenAnswer((_) async => Right(authenticatedSession()));

      final result = await orchestrator.run(SyncTrigger.appLaunch);

      expect(result.status, SyncRunStatus.failed);
      expect(result.featureResults, hasLength(2));
      expect(result.featureResults.first.isSuccess, isTrue);
      expect(result.featureResults.last.isSuccess, isFalse);
      verifyNever(() => repository.recordSuccessfulCloudSync(any()));
      verifyNever(() => initialCloudMigrationCoordinator.runIfRequired());
    },
  );

  test(
    'preserves structured sync batch failure message for feature result',
    () async {
      orchestrator = buildOrchestrator(
        features: [
          SyncFeature(
            name: 'targets',
            syncPendingChanges: () async => throw const EntitySyncBatchFailure(
              entityLabel: 'target',
              failedUpsertEntityIds: <String>['target-1'],
              failedDeleteEntityIds: <String>['target-7'],
            ),
            pullRemoteChanges: (_, __) async {},
          ),
        ],
      );

      when(
        () => repository.getCurrentSession(),
      ).thenAnswer((_) async => Right(authenticatedSession()));

      final result = await orchestrator.run(SyncTrigger.appLaunch);

      expect(result.status, SyncRunStatus.failed);
      expect(result.featureResults, hasLength(1));
      expect(result.featureResults.single.isSuccess, isFalse);
      expect(
        result.featureResults.single.errorMessage,
        'failed to upsert 1 target entry (target-1); '
        'failed to delete 1 target entry (target-7)',
      );
      verifyNever(() => repository.recordSuccessfulCloudSync(any()));
    },
  );

  test('skips app resume while initial migration is pending', () async {
    when(() => repository.getCurrentSession()).thenAnswer(
      (_) async =>
          Right(authenticatedSession(requiresInitialCloudMigration: true)),
    );

    final result = await orchestrator.run(SyncTrigger.appResume);

    expect(result.status, SyncRunStatus.skipped);
    expect(result.message, 'initial cloud migration is pending');
    expect(executionLog, isEmpty);
    verifyNever(() => initialCloudMigrationCoordinator.runIfRequired());
  });

  test(
    'runs initial migration on initial sign-in while migration is pending',
    () async {
      when(() => repository.getCurrentSession()).thenAnswer(
        (_) async =>
            Right(authenticatedSession(requiresInitialCloudMigration: true)),
      );

      final result = await orchestrator.run(SyncTrigger.initialSignIn);

      expect(result.status, SyncRunStatus.completed);
      expect(result.message, 'initial cloud migration completed successfully');
      expect(executionLog, isEmpty);
      verify(() => initialCloudMigrationCoordinator.runIfRequired()).called(1);
      verify(() => repository.recordSuccessfulCloudSync(any())).called(1);
    },
  );

  test('fails when initial migration fails during initial sign-in', () async {
    when(() => repository.getCurrentSession()).thenAnswer(
      (_) async =>
          Right(authenticatedSession(requiresInitialCloudMigration: true)),
    );
    when(() => initialCloudMigrationCoordinator.runIfRequired()).thenAnswer(
      (_) async => const InitialCloudMigrationResult(
        status: InitialCloudMigrationStatus.failed,
        message: 'step nutrition_logs failed',
      ),
    );

    final result = await orchestrator.run(SyncTrigger.initialSignIn);

    expect(result.status, SyncRunStatus.failed);
    expect(result.message, 'step nutrition_logs failed');
    expect(executionLog, isEmpty);
    verifyNever(() => repository.recordSuccessfulCloudSync(any()));
  });

  test('completedWithErrors establishes the session but does not record '
      'a successful cloud sync (so it retries)', () async {
    when(() => repository.getCurrentSession()).thenAnswer(
      (_) async =>
          Right(authenticatedSession(requiresInitialCloudMigration: true)),
    );
    when(() => initialCloudMigrationCoordinator.runIfRequired()).thenAnswer(
      (_) async => const InitialCloudMigrationResult(
        status: InitialCloudMigrationStatus.completedWithErrors,
        message:
            'initial migration completed with errors; will retry: exercises',
      ),
    );

    final result = await orchestrator.run(SyncTrigger.initialSignIn);

    // Not a failure → the session is established and the user is not
    // locked out of their own account.
    expect(result.status, SyncRunStatus.completed);
    expect(result.message, contains('will retry: exercises'));
    verify(() => initialCloudMigrationCoordinator.runIfRequired()).called(1);
    // Migration is incomplete: must NOT advance the cloud-sync watermark.
    verifyNever(() => repository.recordSuccessfulCloudSync(any()));
  });

  test('skips when network is unavailable', () async {
    when(
      () => repository.getCurrentSession(),
    ).thenAnswer((_) async => Right(authenticatedSession()));
    when(
      () => networkStatusService.isNetworkAvailable(),
    ).thenAnswer((_) async => false);

    final result = await orchestrator.run(SyncTrigger.appLaunch);

    expect(result.status, SyncRunStatus.skipped);
    expect(result.message, 'network unavailable');
    expect(executionLog, isEmpty);
    verifyNever(() => repository.recordSuccessfulCloudSync(any()));
    verifyNever(() => initialCloudMigrationCoordinator.runIfRequired());
  });

  test('skips when trigger is disabled by sync policy', () async {
    orchestrator = buildOrchestrator(
      policy: const AppSyncPolicy(
        offlineFirst: true,
        localStoreAcceptsWrites: true,
        remoteIsSourceOfTruthWhenAuthenticated: true,
        conflictResolutionStrategy: ConflictResolutionStrategy.serverWins,
        syncTriggers: <SyncTrigger>[],
      ),
    );

    final result = await orchestrator.run(SyncTrigger.appLaunch);

    expect(result.status, SyncRunStatus.skipped);
    expect(result.message, 'trigger is disabled by sync policy');
    verifyNever(() => repository.getCurrentSession());
  });

  test('returns skipped immediately when sync is already in progress', () async {
    when(
      () => repository.getCurrentSession(),
    ).thenAnswer((_) async => Right(authenticatedSession()));

    // Start first run but do not await — it yields inside getCurrentSession.
    final firstRun = orchestrator.run(SyncTrigger.appLaunch);

    // Second run starts while first is suspended at the getCurrentSession await.
    final secondResult = await orchestrator.run(SyncTrigger.manualRefresh);

    expect(secondResult.status, SyncRunStatus.skipped);
    expect(secondResult.message, 'sync already in progress');

    await firstRun;
  });

  test(
    'releases sync lock after successful run so next run can proceed',
    () async {
      when(
        () => repository.getCurrentSession(),
      ).thenAnswer((_) async => Right(authenticatedSession()));

      await orchestrator.run(SyncTrigger.appLaunch);
      final secondResult = await orchestrator.run(SyncTrigger.manualRefresh);

      expect(secondResult.status, SyncRunStatus.completed);
      expect(secondResult.message, isNot('sync already in progress'));
    },
  );

  test(
    'releases sync lock after unexpected exception so next run can proceed',
    () async {
      when(
        () => repository.getCurrentSession(),
      ).thenThrow(StateError('unexpected db crash'));

      try {
        await orchestrator.run(SyncTrigger.appLaunch);
      } catch (_) {}

      when(
        () => repository.getCurrentSession(),
      ).thenAnswer((_) async => Right(authenticatedSession()));

      final secondResult = await orchestrator.run(SyncTrigger.manualRefresh);

      expect(secondResult.status, SyncRunStatus.completed);
    },
  );

  test('resolves NetworkSyncException feature error message', () async {
    orchestrator = buildOrchestrator(
      features: [
        SyncFeature(
          name: 'targets',
          syncPendingChanges: () async =>
              throw const NetworkSyncException('connection refused'),
          pullRemoteChanges: (_, __) async {},
        ),
      ],
    );

    when(
      () => repository.getCurrentSession(),
    ).thenAnswer((_) async => Right(authenticatedSession()));

    final result = await orchestrator.run(SyncTrigger.appLaunch);

    expect(result.featureResults.single.isSuccess, isFalse);
    expect(
      result.featureResults.single.errorMessage,
      'network error: connection refused',
    );
  });

  test('resolves AuthSyncException feature error message', () async {
    orchestrator = buildOrchestrator(
      features: [
        SyncFeature(
          name: 'targets',
          syncPendingChanges: () async =>
              throw const AuthSyncException('token expired'),
          pullRemoteChanges: (_, __) async {},
        ),
      ],
    );

    when(
      () => repository.getCurrentSession(),
    ).thenAnswer((_) async => Right(authenticatedSession()));

    final result = await orchestrator.run(SyncTrigger.appLaunch);

    expect(result.featureResults.single.isSuccess, isFalse);
    expect(
      result.featureResults.single.errorMessage,
      'auth error: token expired',
    );
  });

  test('resolves RemoteSyncException feature error message', () async {
    orchestrator = buildOrchestrator(
      features: [
        SyncFeature(
          name: 'targets',
          syncPendingChanges: () async =>
              throw const RemoteSyncException('constraint violation'),
          pullRemoteChanges: (_, __) async {},
        ),
      ],
    );

    when(
      () => repository.getCurrentSession(),
    ).thenAnswer((_) async => Right(authenticatedSession()));

    final result = await orchestrator.run(SyncTrigger.appLaunch);

    expect(result.featureResults.single.isSuccess, isFalse);
    expect(
      result.featureResults.single.errorMessage,
      'remote error: constraint violation',
    );
  });

  test(
    'runs always-run post-sync hooks even when a feature push fails',
    () async {
      final hookLog = <String>[];
      orchestrator = SyncOrchestratorImpl(
        appSessionRepository: repository,
        syncPolicy: AppSyncPolicy.productionDefault,
        remoteSyncAvailability: RemoteSyncAvailability(
          runtimePolicy: runtimePolicy,
          networkStatusService: networkStatusService,
        ),
        initialCloudMigrationCoordinator: initialCloudMigrationCoordinator,
        features: [
          SyncFeature(
            name: 'workout_sets',
            syncPendingChanges: () async => throw const EntitySyncBatchFailure(
              entityLabel: 'workout set',
              failedUpsertEntityIds: <String>['set-1'],
            ),
            pullRemoteChanges: (_, __) async {},
          ),
        ],
        postSyncHooks: [RecordingPostSyncHook(hookLog)],
      );

      when(
        () => repository.getCurrentSession(),
      ).thenAnswer((_) async => Right(authenticatedSession()));

      final result = await orchestrator.run(SyncTrigger.appLaunch);

      expect(result.status, SyncRunStatus.failed);
      // The always-run hook still ran despite the push failure, so the local
      // muscle-stimulus projection is rebuilt instead of left stale.
      expect(hookLog, <String>['hook']);
      // lastCloudSyncAt must NOT advance on a failed run.
      verifyNever(() => repository.recordSuccessfulCloudSync(any()));
    },
  );

  test('broadcasts onSyncCompleted for completed and failed runs', () async {
    when(
      () => repository.getCurrentSession(),
    ).thenAnswer((_) async => Right(authenticatedSession()));

    final emitted = <SyncRunStatus>[];
    final sub = orchestrator.onSyncCompleted.listen(
      (result) => emitted.add(result.status),
    );

    await orchestrator.run(SyncTrigger.appLaunch);
    await pumpEventQueue();

    orchestrator = buildOrchestrator(
      features: [
        SyncFeature(
          name: 'workout_sets',
          syncPendingChanges: () async => throw const EntitySyncBatchFailure(
            entityLabel: 'workout set',
            failedUpsertEntityIds: <String>['set-1'],
          ),
          pullRemoteChanges: (_, __) async {},
        ),
      ],
    );
    final failedEmitted = <SyncRunStatus>[];
    final failedSub = orchestrator.onSyncCompleted.listen(
      (result) => failedEmitted.add(result.status),
    );

    await orchestrator.run(SyncTrigger.appLaunch);
    await pumpEventQueue();

    expect(emitted, <SyncRunStatus>[SyncRunStatus.completed]);
    expect(failedEmitted, <SyncRunStatus>[SyncRunStatus.failed]);

    await sub.cancel();
    await failedSub.cancel();
  });

  group('session needs re-authentication', () {
    test(
      'skips with "sign in again to sync" before any network or feature call',
      () async {
        when(() => repository.getCurrentSession()).thenAnswer(
          (_) async => Right(authenticatedSession(needsReauthentication: true)),
        );

        final result = await orchestrator.run(SyncTrigger.appLaunch);

        expect(result.status, SyncRunStatus.skipped);
        expect(result.message, 'sign in again to sync');
        expect(executionLog, isEmpty);
        verifyNever(() => networkStatusService.isNetworkAvailable());
        verifyNever(() => repository.recordSuccessfulCloudSync(any()));
        verifyNever(() => initialCloudMigrationCoordinator.runIfRequired());
      },
    );

    test('does not broadcast onSyncCompleted for the skipped run', () async {
      when(() => repository.getCurrentSession()).thenAnswer(
        (_) async => Right(authenticatedSession(needsReauthentication: true)),
      );
      final emitted = <SyncRunResult>[];
      final sub = orchestrator.onSyncCompleted.listen(emitted.add);

      await orchestrator.run(SyncTrigger.appLaunch);
      await pumpEventQueue();

      expect(emitted, isEmpty);
      await sub.cancel();
    });
  });

  group('watermark', () {
    test('records sync start minus 5 minutes as lastCloudSyncAt', () async {
      final clock = _TestClock(DateTime(2026, 12, 2, 10));
      orchestrator = buildOrchestrator(
        clock: clock,
        features: [
          SyncFeature(
            name: 'workout_sets',
            // The sync itself takes time; the watermark must not move with it.
            pullRemoteChanges: (_, __) async =>
                clock.advance(const Duration(seconds: 40)),
            syncPendingChanges: () async {},
          ),
        ],
      );
      when(
        () => repository.getCurrentSession(),
      ).thenAnswer((_) async => Right(authenticatedSession()));

      await orchestrator.run(SyncTrigger.appLaunch);

      expect(SyncOrchestratorImpl.watermarkMargin, const Duration(minutes: 5));
      verify(
        () =>
            repository.recordSuccessfulCloudSync(DateTime(2026, 12, 2, 9, 55)),
      ).called(1);
    });

    test('the initial cloud migration records the same watermark', () async {
      final clock = _TestClock(DateTime(2026, 12, 2, 10));
      orchestrator = buildOrchestrator(clock: clock);
      when(() => repository.getCurrentSession()).thenAnswer(
        (_) async =>
            Right(authenticatedSession(requiresInitialCloudMigration: true)),
      );
      when(() => initialCloudMigrationCoordinator.runIfRequired()).thenAnswer((
        _,
      ) async {
        clock.advance(const Duration(minutes: 1));
        return const InitialCloudMigrationResult(
          status: InitialCloudMigrationStatus.completed,
          message: 'initial cloud migration completed successfully',
        );
      });

      await orchestrator.run(SyncTrigger.initialSignIn);

      verify(
        () =>
            repository.recordSuccessfulCloudSync(DateTime(2026, 12, 2, 9, 55)),
      ).called(1);
    });
  });

  group('resume debounce', () {
    late _TestClock clock;

    setUp(() {
      clock = _TestClock(DateTime(2026, 12, 2, 10));
      orchestrator = buildOrchestrator(clock: clock);
      when(
        () => repository.getCurrentSession(),
      ).thenAnswer((_) async => Right(authenticatedSession()));
    });

    test(
      'skips an app-resume sync within 2 minutes of the last success, without reading the session',
      () async {
        await orchestrator.run(SyncTrigger.appLaunch);
        clock.advance(const Duration(minutes: 1, seconds: 59));
        clearInteractions(repository);

        final result = await orchestrator.run(SyncTrigger.appResume);

        expect(SyncOrchestratorImpl.resumeDebounce, const Duration(minutes: 2));
        expect(result.status, SyncRunStatus.skipped);
        expect(result.message, SyncOrchestratorImpl.resumeDebouncedMessage);
        verifyNever(() => repository.getCurrentSession());
      },
    );

    test('runs an app-resume sync once 2 minutes have passed', () async {
      await orchestrator.run(SyncTrigger.appLaunch);
      clock.advance(const Duration(minutes: 2));

      final result = await orchestrator.run(SyncTrigger.appResume);

      expect(result.status, SyncRunStatus.completed);
    });

    test(
      'launch, manual refresh and connectivity-restored syncs are not debounced',
      () async {
        await orchestrator.run(SyncTrigger.appLaunch);

        expect(
          (await orchestrator.run(SyncTrigger.manualRefresh)).status,
          SyncRunStatus.completed,
        );
        expect(
          (await orchestrator.run(SyncTrigger.connectivityRestored)).status,
          SyncRunStatus.completed,
        );
        expect(
          (await orchestrator.run(SyncTrigger.appLaunch)).status,
          SyncRunStatus.completed,
        );
      },
    );

    test('a failed sync does not start the debounce window', () async {
      when(() => repository.getCurrentSession()).thenAnswer(
        (_) async => const Left(CacheFailure('session unavailable')),
      );
      await orchestrator.run(SyncTrigger.appLaunch);

      when(
        () => repository.getCurrentSession(),
      ).thenAnswer((_) async => Right(authenticatedSession()));
      final result = await orchestrator.run(SyncTrigger.appResume);

      expect(result.status, SyncRunStatus.completed);
    });
  });
}
