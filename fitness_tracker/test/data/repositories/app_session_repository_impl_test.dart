import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/config/app_sync_policy.dart';
import 'package:fitness_tracker/core/constants/app_metadata_keys.dart';
import 'package:fitness_tracker/core/errors/failures.dart';
import 'package:fitness_tracker/data/datasources/local/app_metadata_local_datasource.dart';
import 'package:fitness_tracker/data/datasources/remote/auth_remote_datasource.dart';
import 'package:fitness_tracker/data/repositories/app_session_repository_impl.dart';
import 'package:fitness_tracker/domain/entities/app_session.dart';
import 'package:fitness_tracker/domain/entities/app_user.dart';
import 'package:fitness_tracker/domain/entities/initial_cloud_migration_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockAppMetadataLocalDataSource extends Mock
    implements AppMetadataLocalDataSource {}

class MockAuthRemoteDataSource extends Mock implements AuthRemoteDataSource {}

void main() {
  late MockAppMetadataLocalDataSource localDataSource;
  late MockAuthRemoteDataSource authRemoteDataSource;
  late AppSessionRepositoryImpl repository;
  late StreamController<void> authStateController;

  const AppUser user = AppUser(
    id: 'user-1',
    email: 'user@test.com',
    displayName: 'Marin',
  );

  final DateTime baseDate = DateTime(2026, 3, 26, 10, 0);

  setUp(() {
    localDataSource = MockAppMetadataLocalDataSource();
    authRemoteDataSource = MockAuthRemoteDataSource();

    // The repository subscribes to auth changes in its constructor, so the
    // stream must be stubbed before it is built.
    authStateController = StreamController<void>.broadcast();
    when(
      () => authRemoteDataSource.onAuthStateChanged,
    ).thenAnswer((_) => authStateController.stream);

    repository = AppSessionRepositoryImpl(
      localDataSource: localDataSource,
      authRemoteDataSource: authRemoteDataSource,
      syncPolicy: AppSyncPolicy.productionDefault,
    );

    when(() => authRemoteDataSource.isConfigured).thenReturn(false);
    when(
      () => localDataSource.writeString(any(), any()),
    ).thenAnswer((_) async {});
    when(
      () => localDataSource.writeBool(any(), any()),
    ).thenAnswer((_) async {});
    when(
      () => localDataSource.writeDateTime(any(), any()),
    ).thenAnswer((_) async {});
    when(
      () => localDataSource.writeJsonObject(any(), any()),
    ).thenAnswer((_) async {});
    when(() => localDataSource.delete(any())).thenAnswer((_) async {});
  });

  tearDown(() async {
    await authStateController.close();
  });

  group('AppSessionRepositoryImpl.getCurrentSession', () {
    test('returns guest session from empty local metadata', () async {
      when(
        () => localDataSource.readString(any()),
      ).thenAnswer((_) async => null);
      when(
        () => localDataSource.readJsonObject(any()),
      ).thenAnswer((_) async => null);
      when(() => localDataSource.readBool(any())).thenAnswer((_) async => null);
      when(
        () => localDataSource.readDateTime(any()),
      ).thenAnswer((_) async => null);

      final Either<Failure, AppSession> result = await repository
          .getCurrentSession();

      // Post guest-removal: an empty local metadata snapshot yields a
      // SessionLookupFailure rather than a sentinel guest session.
      expect(result.isLeft(), isTrue);
    });

    test(
      'returns authenticated local session when remote auth is disabled',
      () async {
        when(
          () => localDataSource.readString('session.auth_mode'),
        ).thenAnswer((_) async => 'authenticated');
        when(() => localDataSource.readJsonObject('session.user')).thenAnswer(
          (_) async => <String, dynamic>{
            'id': user.id,
            'email': user.email,
            'displayName': user.displayName,
          },
        );
        when(
          () => localDataSource.readBool(
            'session.requires_initial_cloud_migration',
          ),
        ).thenAnswer((_) async => true);
        when(
          () => localDataSource.readDateTime('session.last_cloud_sync_at'),
        ).thenAnswer((_) async => baseDate);

        final Either<Failure, AppSession> result = await repository
            .getCurrentSession();

        expect(
          result,
          Right<Failure, AppSession>(
            AppSession(
              user: user,
              requiresInitialCloudMigration: true,
              lastCloudSyncAt: baseDate,
            ),
          ),
        );
      },
    );

    test(
      'prefers remote authenticated user when remote auth is configured',
      () async {
        when(() => authRemoteDataSource.isConfigured).thenReturn(true);
        when(
          () => authRemoteDataSource.getCurrentUser(),
        ).thenAnswer((_) async => user);
        when(
          () => localDataSource.readString('session.auth_mode'),
        ).thenAnswer((_) async => 'guest');
        when(
          () => localDataSource.readJsonObject('session.user'),
        ).thenAnswer((_) async => null);
        when(
          () => localDataSource.readBool(
            'session.requires_initial_cloud_migration',
          ),
        ).thenAnswer((_) async => true);
        when(
          () => localDataSource.readDateTime('session.last_cloud_sync_at'),
        ).thenAnswer((_) async => baseDate);

        final Either<Failure, AppSession> result = await repository
            .getCurrentSession();

        expect(
          result,
          Right<Failure, AppSession>(
            AppSession(
              user: user,
              requiresInitialCloudMigration: true,
              lastCloudSyncAt: baseDate,
            ),
          ),
        );
      },
    );

    test(
      'returns the phone session flagged needsReauthentication when the server login is gone',
      () async {
        when(() => authRemoteDataSource.isConfigured).thenReturn(true);
        when(
          () => authRemoteDataSource.getCurrentUser(),
        ).thenAnswer((_) async => null);
        when(
          () => localDataSource.readString(any()),
        ).thenAnswer((_) async => null);
        when(() => localDataSource.readJsonObject('session.user')).thenAnswer(
          (_) async => <String, dynamic>{'id': user.id, 'email': user.email},
        );
        when(
          () => localDataSource.readBool(any()),
        ).thenAnswer((_) async => false);
        when(
          () => localDataSource.readDateTime(any()),
        ).thenAnswer((_) async => null);

        final Either<Failure, AppSession> result = await repository
            .getCurrentSession();

        // gotrue dropped its session but the phone still has the user:
        // stay signed in on local data and ask for a re-sign-in.
        expect(
          result,
          Right<Failure, AppSession>(
            AppSession(
              user: AppUser(id: user.id, email: user.email),
              needsReauthentication: true,
            ),
          ),
        );
      },
    );

    test(
      'returns SessionLookupFailure when neither the server nor the phone has a user',
      () async {
        when(() => authRemoteDataSource.isConfigured).thenReturn(true);
        when(
          () => authRemoteDataSource.getCurrentUser(),
        ).thenAnswer((_) async => null);
        when(
          () => localDataSource.readJsonObject('session.user'),
        ).thenAnswer((_) async => null);
        when(
          () => localDataSource.readBool(any()),
        ).thenAnswer((_) async => false);
        when(
          () => localDataSource.readDateTime(any()),
        ).thenAnswer((_) async => null);

        final Either<Failure, AppSession> result = await repository
            .getCurrentSession();

        expect(
          result.fold((Failure failure) => failure, (_) => null),
          isA<SessionLookupFailure>(),
        );
      },
    );
  });

  group('AppSessionRepositoryImpl session transitions', () {
    // startGuestSession test removed: guest sessions no longer exist.

    test(
      'startAuthenticatedSession persists user and migration-required state',
      () async {
        final Either<Failure, void> result = await repository
            .startAuthenticatedSession(
              user,
              requiresInitialCloudMigration: true,
            );

        expect(result.isRight(), isTrue);
        verify(
          () =>
              localDataSource.writeJsonObject('session.user', <String, dynamic>{
                'id': user.id,
                'email': user.email,
                'displayName': user.displayName,
              }),
        ).called(1);
        verify(
          () => localDataSource.writeBool(
            'session.requires_initial_cloud_migration',
            true,
          ),
        ).called(1);
        verify(
          () => localDataSource.writeString(
            AppMetadataKeys.currentAuthenticatedUserId,
            user.id,
          ),
        ).called(1);
        verify(
          () => localDataSource.delete(
            AppMetadataKeys.initialCloudMigrationCompleted,
          ),
        ).called(1);
        verify(
          () => localDataSource.delete(
            AppMetadataKeys.initialCloudMigrationCompletedAt,
          ),
        ).called(1);
      },
    );

    test(
      'startAuthenticatedSession clears migration state when migration is not required',
      () async {
        final Either<Failure, void> result = await repository
            .startAuthenticatedSession(
              user,
              requiresInitialCloudMigration: false,
            );

        expect(result.isRight(), isTrue);
        verify(
          () => localDataSource.delete(
            AppMetadataKeys.initialCloudMigrationState,
          ),
        ).called(1);
      },
    );

    test(
      'completeInitialCloudMigration updates completion markers and clears state',
      () async {
        final Either<Failure, void> result = await repository
            .completeInitialCloudMigration();

        expect(result.isRight(), isTrue);
        verify(
          () => localDataSource.writeBool(
            'session.requires_initial_cloud_migration',
            false,
          ),
        ).called(1);
        verify(
          () => localDataSource.writeBool(
            AppMetadataKeys.initialCloudMigrationCompleted,
            true,
          ),
        ).called(1);
        verify(
          () => localDataSource.writeDateTime(
            AppMetadataKeys.initialCloudMigrationCompletedAt,
            any(),
          ),
        ).called(1);
        verify(
          () => localDataSource.delete(
            AppMetadataKeys.initialCloudMigrationState,
          ),
        ).called(1);
      },
    );

    test(
      'clearSession removes only local session state and does not call remote signOut',
      () async {
        final Either<Failure, void> result = await repository.clearSession();

        expect(result.isRight(), isTrue);
        verifyNever(() => authRemoteDataSource.signOut());
        verify(
          () => localDataSource.delete(AppMetadataKeys.cachedUserProfile),
        ).called(1);
        verify(
          () => localDataSource.delete(AppMetadataKeys.cachedBodyWeight),
        ).called(1);
        verify(
          () =>
              localDataSource.delete(AppMetadataKeys.cachedFatigueAdjustments),
        ).called(1);
        verify(() => localDataSource.delete('session.user')).called(1);
        verify(
          () => localDataSource.delete(
            'session.requires_initial_cloud_migration',
          ),
        ).called(1);
        verify(
          () => localDataSource.delete('session.last_cloud_sync_at'),
        ).called(1);
        verify(
          () => localDataSource.delete(
            AppMetadataKeys.currentAuthenticatedUserId,
          ),
        ).called(1);
        verify(
          () => localDataSource.delete(
            AppMetadataKeys.initialCloudMigrationCompleted,
          ),
        ).called(1);
        verify(
          () => localDataSource.delete(
            AppMetadataKeys.initialCloudMigrationCompletedAt,
          ),
        ).called(1);
        verify(
          () => localDataSource.delete(
            AppMetadataKeys.initialCloudMigrationState,
          ),
        ).called(1);
      },
    );
  });

  group('AppSessionRepositoryImpl migration state', () {
    test(
      'save and read initial cloud migration state round-trip through metadata',
      () async {
        final InitialCloudMigrationState state = InitialCloudMigrationState(
          userId: user.id,
          mealsCompleted: true,
          nutritionLogsCompleted: false,
          startedAt: baseDate,
          updatedAt: baseDate,
        );

        when(
          () => localDataSource.readJsonObject(
            AppMetadataKeys.initialCloudMigrationState,
          ),
        ).thenAnswer((_) async => state.toJson());

        final saveResult = await repository.saveInitialCloudMigrationState(
          state,
        );
        final readResult = await repository.getInitialCloudMigrationState();

        expect(saveResult.isRight(), isTrue);
        verify(
          () => localDataSource.writeJsonObject(
            AppMetadataKeys.initialCloudMigrationState,
            state.toJson(),
          ),
        ).called(1);

        expect(readResult, Right<Failure, InitialCloudMigrationState?>(state));
      },
    );

    test(
      'recordSuccessfulCloudSync stores last cloud sync timestamp',
      () async {
        final Either<Failure, void> result = await repository
            .recordSuccessfulCloudSync(baseDate);

        expect(result.isRight(), isTrue);
        verify(
          () => localDataSource.writeDateTime(
            'session.last_cloud_sync_at',
            baseDate,
          ),
        ).called(1);
      },
    );
  });

  group('AppSessionRepositoryImpl session cache and session changes', () {
    final Map<String, dynamic> userJson = <String, dynamic>{
      'id': user.id,
      'email': user.email,
      'displayName': user.displayName,
    };

    setUp(() {
      when(() => authRemoteDataSource.isConfigured).thenReturn(true);
      when(
        () => authRemoteDataSource.getCurrentUser(),
      ).thenAnswer((_) async => user);
      when(
        () => localDataSource.readJsonObject('session.user'),
      ).thenAnswer((_) async => userJson);
      when(
        () => localDataSource.readBool(any()),
      ).thenAnswer((_) async => false);
      when(
        () => localDataSource.readDateTime(any()),
      ).thenAnswer((_) async => null);
    });

    test('serves a repeated lookup from memory', () async {
      final Either<Failure, AppSession> first = await repository
          .getCurrentSession();
      final Either<Failure, AppSession> second = await repository
          .getCurrentSession();

      expect(first, const Right<Failure, AppSession>(AppSession(user: user)));
      expect(second, first);
      verify(() => localDataSource.readJsonObject('session.user')).called(1);
      verify(() => authRemoteDataSource.getCurrentUser()).called(1);
    });

    test('does not cache a failed lookup', () async {
      when(
        () => authRemoteDataSource.getCurrentUser(),
      ).thenAnswer((_) async => null);
      when(
        () => localDataSource.readJsonObject('session.user'),
      ).thenAnswer((_) async => null);

      await repository.getCurrentSession();
      await repository.getCurrentSession();

      verify(() => localDataSource.readJsonObject('session.user')).called(2);
    });

    test('startAuthenticatedSession clears the cached session', () async {
      await repository.getCurrentSession();
      await repository.startAuthenticatedSession(user);
      await repository.getCurrentSession();

      verify(() => localDataSource.readJsonObject('session.user')).called(2);
    });

    test('completeInitialCloudMigration clears the cached session', () async {
      await repository.getCurrentSession();
      await repository.completeInitialCloudMigration();
      await repository.getCurrentSession();

      verify(() => localDataSource.readJsonObject('session.user')).called(2);
    });

    test('recordSuccessfulCloudSync clears the cached session', () async {
      await repository.getCurrentSession();
      await repository.recordSuccessfulCloudSync(baseDate);
      await repository.getCurrentSession();

      verify(() => localDataSource.readJsonObject('session.user')).called(2);
    });

    test('clearSession clears the cached session', () async {
      await repository.getCurrentSession();
      await repository.clearSession();
      await repository.getCurrentSession();

      verify(() => localDataSource.readJsonObject('session.user')).called(2);
    });

    test(
      'an auth state change clears the cache and is re-emitted by watchSessionChanges',
      () async {
        final List<void> events = <void>[];
        final StreamSubscription<void> sub = repository
            .watchSessionChanges()
            .listen(events.add);

        await repository.getCurrentSession();
        authStateController.add(null);
        await pumpEventQueue();
        await repository.getCurrentSession();

        expect(events, hasLength(1));
        verify(() => localDataSource.readJsonObject('session.user')).called(2);
        await sub.cancel();
      },
    );

    test(
      'a lookup that started before a write does not cache its stale result',
      () async {
        final Completer<Map<String, dynamic>?> userRead =
            Completer<Map<String, dynamic>?>();
        when(
          () => localDataSource.readJsonObject('session.user'),
        ).thenAnswer((_) => userRead.future);

        final Future<Either<Failure, AppSession>> inFlight = repository
            .getCurrentSession();
        await repository.recordSuccessfulCloudSync(baseDate);
        userRead.complete(userJson);
        await inFlight;

        when(
          () => localDataSource.readJsonObject('session.user'),
        ).thenAnswer((_) async => userJson);
        await repository.getCurrentSession();

        verify(() => localDataSource.readJsonObject('session.user')).called(2);
      },
    );
  });
}
