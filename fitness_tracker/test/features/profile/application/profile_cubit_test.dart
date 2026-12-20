import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/auth/auth_session_service.dart';
import 'package:fitness_tracker/core/errors/failures.dart';
import 'package:fitness_tracker/core/errors/sync_failures.dart';
import 'package:fitness_tracker/core/session/session_sync_service.dart';
import 'package:fitness_tracker/domain/entities/app_session.dart';
import 'package:fitness_tracker/domain/entities/app_user.dart';
import 'package:fitness_tracker/domain/entities/user_profile.dart';
import 'package:fitness_tracker/domain/repositories/app_session_repository.dart';
import 'package:fitness_tracker/domain/repositories/user_profile_repository.dart';
import 'package:fitness_tracker/features/profile/application/profile_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockAppSessionRepository extends Mock implements AppSessionRepository {}

class _MockSessionSyncService extends Mock implements SessionSyncService {}

class _MockAuthSessionService extends Mock implements AuthSessionService {}

class _MockUserProfileRepository extends Mock
    implements UserProfileRepository {}

void main() {
  setUpAll(() {
    registerFallbackValue(
      UserProfile(
        id: '',
        username: '',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
  });

  late _MockAppSessionRepository mockSessionRepo;
  late _MockSessionSyncService mockSyncService;
  late _MockAuthSessionService mockAuthService;
  late _MockUserProfileRepository mockProfileRepo;
  late ProfileCubit sut;
  late StreamController<void> sessionEstablishedController;
  late StreamController<void> sessionChangesController;
  late StreamController<UserProfile> ownProfileController;

  final AppUser testUser = AppUser(
    id: 'user-1',
    email: 'alice@example.com',
    displayName: 'Alice',
  );

  final AppSession authenticatedSession = AppSession(
    user: testUser,
    requiresInitialCloudMigration: false,
    lastCloudSyncAt: null,
  );

  final UserProfile testProfile = UserProfile(
    id: 'user-1',
    username: 'alice',
    displayName: 'Alice',
    createdAt: DateTime(2025, 1, 1),
    updatedAt: DateTime(2025, 1, 1),
  );

  setUp(() {
    mockSessionRepo = _MockAppSessionRepository();
    mockSyncService = _MockSessionSyncService();
    mockAuthService = _MockAuthSessionService();
    mockProfileRepo = _MockUserProfileRepository();

    sessionEstablishedController = StreamController<void>.broadcast();
    when(
      () => mockSyncService.onSessionEstablished,
    ).thenAnswer((_) => sessionEstablishedController.stream);

    sessionChangesController = StreamController<void>.broadcast();
    when(
      () => mockSessionRepo.watchSessionChanges(),
    ).thenAnswer((_) => sessionChangesController.stream);

    when(
      () => mockProfileRepo.getCachedProfile(any()),
    ).thenAnswer((_) async => const Right(null));

    ownProfileController = StreamController<UserProfile>.broadcast();
    when(
      () => mockProfileRepo.watchOwnProfile(),
    ).thenAnswer((_) => ownProfileController.stream);

    sut = ProfileCubit(
      repository: mockSessionRepo,
      sessionSyncService: mockSyncService,
      authSessionService: mockAuthService,
      userProfileRepository: mockProfileRepo,
    );
  });

  tearDown(() async {
    await sut.close();
    await sessionEstablishedController.close();
    await sessionChangesController.close();
    await ownProfileController.close();
  });

  // ---------------------------------------------------------------------------
  // Initial state
  // ---------------------------------------------------------------------------
  test('initial state is guest, not loaded, no profile', () {
    expect(sut.state.session, isNull);
    expect(sut.state.hasLoaded, isFalse);
    expect(sut.state.userProfile, isNull);
    expect(sut.state.errorMessage, isNull);
  });

  // ---------------------------------------------------------------------------
  // ensureLoaded — skips when already loaded
  // ---------------------------------------------------------------------------
  test('ensureLoaded does nothing when already hasLoaded', () async {
    when(
      () => mockSessionRepo.getCurrentSession(),
    ).thenAnswer((_) async => Right(authenticatedSession));
    when(
      () => mockProfileRepo.getProfile('user-1'),
    ).thenAnswer((_) async => Right(testProfile));

    await sut.loadProfile();
    clearInteractions(mockSessionRepo);

    await sut.ensureLoaded();

    verifyNever(() => mockSessionRepo.getCurrentSession());
  });

  // ---------------------------------------------------------------------------
  // loadProfile — authenticated with profile
  // ---------------------------------------------------------------------------
  test('loadProfile emits session + userProfile on success', () async {
    when(
      () => mockSessionRepo.getCurrentSession(),
    ).thenAnswer((_) async => Right(authenticatedSession));
    when(
      () => mockProfileRepo.getProfile('user-1'),
    ).thenAnswer((_) async => Right(testProfile));

    await sut.loadProfile();

    expect(sut.state.session, authenticatedSession);
    expect(sut.state.userProfile, testProfile);
    expect(sut.state.hasLoaded, isTrue);
    expect(sut.state.isLoading, isFalse);
    expect(sut.state.errorMessage, isNull);
  });

  // ---------------------------------------------------------------------------
  // loadProfile — authenticated but no profile row yet
  // ---------------------------------------------------------------------------
  test(
    'loadProfile emits null userProfile when no profile row exists',
    () async {
      when(
        () => mockSessionRepo.getCurrentSession(),
      ).thenAnswer((_) async => Right(authenticatedSession));
      when(
        () => mockProfileRepo.getProfile('user-1'),
      ).thenAnswer((_) async => const Right(null));

      await sut.loadProfile();

      expect(sut.state.userProfile, isNull);
      expect(sut.state.session, isNotNull);
      expect(sut.state.hasLoaded, isTrue);
    },
  );

  // ---------------------------------------------------------------------------
  // loadProfile — guest session (no profile fetch attempted)
  // ---------------------------------------------------------------------------
  test('loadProfile does not fetch profile for guest session', () async {
    when(
      () => mockSessionRepo.getCurrentSession(),
    ).thenAnswer((_) async => Left(DatabaseFailure('no session')));

    await sut.loadProfile();

    verifyNever(() => mockProfileRepo.getProfile(any()));
    expect(sut.state.userProfile, isNull);
    expect(sut.state.hasLoaded, isTrue);
  });

  // ---------------------------------------------------------------------------
  // loadProfile — session repository failure
  // ---------------------------------------------------------------------------
  test('loadProfile emits error when session repository fails', () async {
    when(
      () => mockSessionRepo.getCurrentSession(),
    ).thenAnswer((_) async => Left(DatabaseFailure('db error')));

    await sut.loadProfile();

    expect(sut.state.errorMessage, isNotNull);
    expect(sut.state.session, isNull);
    expect(sut.state.userProfile, isNull);
  });

  // ---------------------------------------------------------------------------
  // updateProfile — success
  // ---------------------------------------------------------------------------
  test('updateProfile emits updated profile on success', () async {
    // Pre-load so hasLoaded = true
    when(
      () => mockSessionRepo.getCurrentSession(),
    ).thenAnswer((_) async => Right(authenticatedSession));
    when(
      () => mockProfileRepo.getProfile('user-1'),
    ).thenAnswer((_) async => Right(testProfile));
    await sut.loadProfile();

    final updated = testProfile.copyWith(displayName: 'Alice B');
    when(
      () => mockProfileRepo.upsertProfile(updated),
    ).thenAnswer((_) async => Right(updated));

    await sut.updateProfile(updated);

    expect(sut.state.userProfile, updated);
    expect(sut.state.isLoading, isFalse);
    expect(sut.state.errorMessage, isNull);
  });

  // ---------------------------------------------------------------------------
  // updateProfile — failure
  // ---------------------------------------------------------------------------
  test('updateProfile emits error on repository failure', () async {
    when(
      () => mockSessionRepo.getCurrentSession(),
    ).thenAnswer((_) async => Right(authenticatedSession));
    when(
      () => mockProfileRepo.getProfile('user-1'),
    ).thenAnswer((_) async => Right(testProfile));
    await sut.loadProfile();

    when(
      () => mockProfileRepo.upsertProfile(any()),
    ).thenAnswer((_) async => Left(UnexpectedFailure('network error')));

    await sut.updateProfile(testProfile);

    expect(sut.state.errorMessage, isNotNull);
    expect(sut.state.userProfile, testProfile); // unchanged
  });

  // ---------------------------------------------------------------------------
  // updateUsername
  // ---------------------------------------------------------------------------
  Future<void> preloadAuthenticated() async {
    when(
      () => mockSessionRepo.getCurrentSession(),
    ).thenAnswer((_) async => Right(authenticatedSession));
    when(
      () => mockProfileRepo.getProfile('user-1'),
    ).thenAnswer((_) async => Right(testProfile));
    await sut.loadProfile();
  }

  test('updateUsername fails for a guest with no loaded profile', () async {
    final bool result = await sut.updateUsername('newhandle');

    expect(result, isFalse);
    expect(sut.state.errorMessage, isNotNull);
    verifyNever(() => mockProfileRepo.upsertProfile(any()));
  });

  test(
    'updateUsername rejects an invalid username without calling remote',
    () async {
      await preloadAuthenticated();

      final bool result = await sut.updateUsername('ab!');

      expect(result, isFalse);
      expect(
        sut.state.errorMessage,
        'Username may only contain letters, numbers, and underscores.',
      );
      verifyNever(() => mockProfileRepo.upsertProfile(any()));
    },
  );

  test('updateUsername is a no-op success when unchanged', () async {
    await preloadAuthenticated();

    final bool result = await sut.updateUsername(testProfile.username);

    expect(result, isTrue);
    verifyNever(() => mockProfileRepo.upsertProfile(any()));
  });

  test('updateUsername persists and updates state on success', () async {
    await preloadAuthenticated();

    final UserProfile renamed = testProfile.copyWith(username: 'alice_2');
    when(
      () => mockProfileRepo.upsertProfile(any()),
    ).thenAnswer((_) async => Right(renamed));

    final bool result = await sut.updateUsername('alice_2');

    expect(result, isTrue);
    expect(sut.state.userProfile?.username, 'alice_2');
    expect(sut.state.errorMessage, isNull);
  });

  test('updateUsername surfaces repository failure message', () async {
    await preloadAuthenticated();

    when(() => mockProfileRepo.upsertProfile(any())).thenAnswer(
      (_) async => const Left(
        UnexpectedFailure(
          'That username is already taken. '
          'Please choose another.',
        ),
      ),
    );

    final bool result = await sut.updateUsername('takenname');

    expect(result, isFalse);
    expect(
      sut.state.errorMessage,
      'That username is already taken. Please choose another.',
    );
    expect(sut.state.userProfile, testProfile);
  });

  // ---------------------------------------------------------------------------
  // signOut — clears userProfile
  // ---------------------------------------------------------------------------
  test('signOut clears userProfile', () async {
    // Pre-load with profile
    when(
      () => mockSessionRepo.getCurrentSession(),
    ).thenAnswer((_) async => Right(authenticatedSession));
    when(
      () => mockProfileRepo.getProfile('user-1'),
    ).thenAnswer((_) async => Right(testProfile));
    await sut.loadProfile();
    expect(sut.state.userProfile, testProfile);

    when(() => mockAuthService.signOut()).thenAnswer(
      (_) async => const SessionSyncActionResult(
        status: SessionSyncActionStatus.completed,
        message: 'signed out',
      ),
    );
    when(
      () => mockSessionRepo.getCurrentSession(),
    ).thenAnswer((_) async => Left(DatabaseFailure('no session')));

    await sut.signOut();

    expect(sut.state.userProfile, isNull);
    expect(sut.state.session, isNull);
  });

  // ---------------------------------------------------------------------------
  // clearError
  // ---------------------------------------------------------------------------
  test('clearError clears the error message', () async {
    when(
      () => mockSessionRepo.getCurrentSession(),
    ).thenAnswer((_) async => Left(DatabaseFailure('db error')));
    await sut.loadProfile();
    expect(sut.state.errorMessage, isNotNull);

    sut.clearError();

    expect(sut.state.errorMessage, isNull);
  });

  test('clearError is a no-op when there is no error', () {
    final stateBefore = sut.state;
    sut.clearError();
    expect(sut.state, stateBefore);
  });

  // ---------------------------------------------------------------------------
  // Reactive session reload
  // ---------------------------------------------------------------------------
  group('reactive session reload', () {
    test('reloads when onSessionEstablished fires', () async {
      when(
        () => mockSessionRepo.getCurrentSession(),
      ).thenAnswer((_) async => Right(authenticatedSession));
      when(
        () => mockProfileRepo.getProfile('user-1'),
      ).thenAnswer((_) async => Right(testProfile));

      sessionEstablishedController.add(null);
      await Future<void>.delayed(Duration.zero);

      expect(sut.state.session, authenticatedSession);
      expect(sut.state.userProfile, testProfile);
    });

    test('does not react after close', () async {
      await sut.close();
      // Cancelled subscription and isClosed guard prevent any emit-after-close.
      sessionEstablishedController.add(null);
      await Future<void>.delayed(Duration.zero);
      // Reaching here without a StateError is the assertion.
    });
  });

  // ---------------------------------------------------------------------------
  // Fast start: the phone's session opens the app; the profile follows
  // ---------------------------------------------------------------------------
  group('fast start', () {
    final UserProfile cachedProfile = testProfile.copyWith(
      displayName: 'Alice (cached)',
    );

    test(
      'loadProfile emits session and hasLoaded before the remote profile returns',
      () async {
        final Completer<Either<Failure, UserProfile?>> remote =
            Completer<Either<Failure, UserProfile?>>();
        when(
          () => mockSessionRepo.getCurrentSession(),
        ).thenAnswer((_) async => Right(authenticatedSession));
        when(
          () => mockProfileRepo.getProfile('user-1'),
        ).thenAnswer((_) => remote.future);

        final Future<void> loading = sut.loadProfile();
        await pumpEventQueue();

        expect(sut.state.session, authenticatedSession);
        expect(sut.state.hasLoaded, isTrue);
        expect(sut.state.isLoading, isFalse);
        expect(sut.state.userProfile, isNull);

        remote.complete(Right(testProfile));
        await loading;

        expect(sut.state.userProfile, testProfile);
      },
    );

    test('shows the cached profile, then the fresh remote profile', () async {
      final Completer<Either<Failure, UserProfile?>> remote =
          Completer<Either<Failure, UserProfile?>>();
      when(
        () => mockSessionRepo.getCurrentSession(),
      ).thenAnswer((_) async => Right(authenticatedSession));
      when(
        () => mockProfileRepo.getCachedProfile('user-1'),
      ).thenAnswer((_) async => Right(cachedProfile));
      when(
        () => mockProfileRepo.getProfile('user-1'),
      ).thenAnswer((_) => remote.future);

      final Future<void> loading = sut.loadProfile();
      await pumpEventQueue();

      expect(sut.state.userProfile, cachedProfile);

      remote.complete(Right(testProfile));
      await loading;

      expect(sut.state.userProfile, testProfile);
    });

    test(
      'keeps the cached profile when the server cannot be reached',
      () async {
        when(
          () => mockSessionRepo.getCurrentSession(),
        ).thenAnswer((_) async => Right(authenticatedSession));
        when(
          () => mockProfileRepo.getCachedProfile('user-1'),
        ).thenAnswer((_) async => Right(cachedProfile));
        when(
          () => mockProfileRepo.getProfile('user-1'),
        ).thenAnswer((_) async => const Left(NetworkSyncFailure('offline')));

        await sut.loadProfile();

        expect(sut.state.userProfile, cachedProfile);
        expect(sut.state.session, authenticatedSession);
        expect(sut.state.errorMessage, isNull);
      },
    );

    test('ignores a late remote profile after sign-out', () async {
      final Completer<Either<Failure, UserProfile?>> remote =
          Completer<Either<Failure, UserProfile?>>();
      when(
        () => mockSessionRepo.getCurrentSession(),
      ).thenAnswer((_) async => Right(authenticatedSession));
      when(
        () => mockProfileRepo.getProfile('user-1'),
      ).thenAnswer((_) => remote.future);

      final Future<void> loading = sut.loadProfile();
      await pumpEventQueue();

      when(() => mockAuthService.signOut()).thenAnswer(
        (_) async => const SessionSyncActionResult(
          status: SessionSyncActionStatus.completed,
          message: 'sign-out completed successfully',
        ),
      );
      when(
        () => mockSessionRepo.getCurrentSession(),
      ).thenAnswer((_) async => const Left(SessionLookupFailure()));
      await sut.signOut();
      expect(sut.state.session, isNull);

      remote.complete(Right(testProfile));
      await loading;

      expect(sut.state.session, isNull);
      expect(sut.state.userProfile, isNull);
    });

    test('ignores a late remote profile for a different user', () async {
      const AppUser otherUser = AppUser(id: 'user-2', email: 'bob@example.com');
      final Completer<Either<Failure, UserProfile?>> remote =
          Completer<Either<Failure, UserProfile?>>();
      when(
        () => mockSessionRepo.getCurrentSession(),
      ).thenAnswer((_) async => Right(authenticatedSession));
      when(
        () => mockProfileRepo.getProfile('user-1'),
      ).thenAnswer((_) => remote.future);
      when(
        () => mockProfileRepo.getProfile('user-2'),
      ).thenAnswer((_) async => const Right(null));

      final Future<void> loading = sut.loadProfile();
      await pumpEventQueue();

      when(
        () => mockSessionRepo.getCurrentSession(),
      ).thenAnswer((_) async => const Right(AppSession(user: otherUser)));
      sessionChangesController.add(null);
      await pumpEventQueue();
      expect(sut.state.session?.user.id, 'user-2');

      remote.complete(Right(testProfile));
      await loading;

      expect(sut.state.session?.user.id, 'user-2');
      expect(sut.state.userProfile, isNull);
    });
  });

  // ---------------------------------------------------------------------------
  // Live session changes (lost / restored server login)
  // ---------------------------------------------------------------------------
  group('own profile saved elsewhere', () {
    test('shows the profile saved from the Career tab', () async {
      await preloadAuthenticated();
      final UserProfile withPhoto = testProfile.copyWith(
        avatarUrl: 'https://example.com/a.jpg?v=1',
      );

      ownProfileController.add(withPhoto);
      await pumpEventQueue();

      expect(sut.state.userProfile, withPhoto);
    });

    test('ignores a saved profile that is not the session user', () async {
      await preloadAuthenticated();
      final UserProfile someoneElse = UserProfile(
        id: 'user-2',
        username: 'bob',
        createdAt: DateTime(2025),
        updatedAt: DateTime(2025),
      );

      ownProfileController.add(someoneElse);
      await pumpEventQueue();

      expect(sut.state.userProfile, testProfile);
    });

    test('a load on its way when the save lands keeps the saved one', () async {
      when(
        () => mockSessionRepo.getCurrentSession(),
      ).thenAnswer((_) async => Right(authenticatedSession));
      final Completer<Either<Failure, UserProfile?>> slowRead =
          Completer<Either<Failure, UserProfile?>>();
      when(
        () => mockProfileRepo.getProfile('user-1'),
      ).thenAnswer((_) => slowRead.future);
      final UserProfile withPhoto = testProfile.copyWith(
        avatarUrl: 'https://example.com/a.jpg?v=2',
      );

      final Future<void> loading = sut.loadProfile();
      await pumpEventQueue();
      ownProfileController.add(withPhoto);
      await pumpEventQueue();
      slowRead.complete(Right(testProfile));
      await loading;

      expect(sut.state.userProfile, withPhoto);
    });
  });

  group('session changes', () {
    test('re-reads the phone session when watchSessionChanges fires', () async {
      await preloadAuthenticated();
      final AppSession reauthSession = authenticatedSession.copyWith(
        needsReauthentication: true,
      );
      when(
        () => mockSessionRepo.getCurrentSession(),
      ).thenAnswer((_) async => Right(reauthSession));

      sessionChangesController.add(null);
      await pumpEventQueue();

      expect(sut.state.session, reauthSession);
      expect(sut.state.session!.needsReauthentication, isTrue);
      // Same user: the profile stays and is not fetched again.
      expect(sut.state.userProfile, testProfile);
      verify(() => mockProfileRepo.getProfile('user-1')).called(1);
    });

    test('ignores session changes while signOut is in progress', () async {
      await preloadAuthenticated();
      final Completer<SessionSyncActionResult> signOutResult =
          Completer<SessionSyncActionResult>();
      when(
        () => mockAuthService.signOut(),
      ).thenAnswer((_) => signOutResult.future);

      final Future<void> signingOut = sut.signOut();
      clearInteractions(mockSessionRepo);

      // The user's own sign-out also makes gotrue emit signedOut.
      sessionChangesController.add(null);
      await pumpEventQueue();

      verifyNever(() => mockSessionRepo.getCurrentSession());

      when(
        () => mockSessionRepo.getCurrentSession(),
      ).thenAnswer((_) async => const Left(SessionLookupFailure()));
      signOutResult.complete(
        const SessionSyncActionResult(
          status: SessionSyncActionStatus.completed,
          message: 'sign-out completed successfully',
        ),
      );
      await signingOut;

      expect(sut.state.session, isNull);
    });

    test('keeps the current session when the re-read fails', () async {
      await preloadAuthenticated();
      when(
        () => mockSessionRepo.getCurrentSession(),
      ).thenAnswer((_) async => const Left(DatabaseFailure('locked')));

      sessionChangesController.add(null);
      await pumpEventQueue();

      expect(sut.state.session, authenticatedSession);
      expect(sut.state.userProfile, testProfile);
      expect(sut.state.errorMessage, isNull);
    });
  });

  // ---------------------------------------------------------------------------
  // refreshProfile
  // ---------------------------------------------------------------------------
  group('refreshProfile', () {
    setUp(() {
      when(() => mockSyncService.runManualRefresh()).thenAnswer(
        (_) async => const SessionSyncActionResult(
          status: SessionSyncActionStatus.completed,
          message: 'manual refresh completed successfully',
        ),
      );
    });

    test(
      'keeps the session when the session lookup fails for a non-auth reason',
      () async {
        await preloadAuthenticated();
        when(
          () => mockSessionRepo.getCurrentSession(),
        ).thenAnswer((_) async => const Left(DatabaseFailure('db locked')));

        await sut.refreshProfile();

        expect(sut.state.session, authenticatedSession);
        expect(sut.state.userProfile, testProfile);
        expect(sut.state.isLoading, isFalse);
        expect(sut.state.errorMessage, 'db locked');
      },
    );

    test('clears the session when no user is signed in', () async {
      await preloadAuthenticated();
      when(
        () => mockSessionRepo.getCurrentSession(),
      ).thenAnswer((_) async => const Left(SessionLookupFailure()));

      await sut.refreshProfile();

      expect(sut.state.session, isNull);
      expect(sut.state.userProfile, isNull);
    });
  });

  // ---------------------------------------------------------------------------
  // Offline profile edits
  // ---------------------------------------------------------------------------
  group('offline profile edits', () {
    test(
      'updateProfile shows the offline message on a network failure',
      () async {
        await preloadAuthenticated();
        when(() => mockProfileRepo.upsertProfile(any())).thenAnswer(
          (_) async =>
              const Left(NetworkSyncFailure('remote request timed out')),
        );

        await sut.updateProfile(testProfile.copyWith(displayName: 'Alice B'));

        expect(sut.state.errorMessage, ProfileCubit.offlineEditMessage);
        expect(
          sut.state.errorMessage,
          "You're offline — connect to edit your profile.",
        );
        expect(sut.state.userProfile, testProfile);
        expect(sut.state.isLoading, isFalse);
      },
    );

    test(
      'updateUsername shows the offline message on a network failure',
      () async {
        await preloadAuthenticated();
        when(
          () => mockProfileRepo.upsertProfile(any()),
        ).thenAnswer((_) async => const Left(NetworkSyncFailure('offline')));

        final bool result = await sut.updateUsername('alice_2');

        expect(result, isFalse);
        expect(sut.state.errorMessage, ProfileCubit.offlineEditMessage);
      },
    );
  });

  // ---------------------------------------------------------------------------
  // countUnsyncedChanges
  // ---------------------------------------------------------------------------
  test('countUnsyncedChanges delegates to the session sync service', () async {
    when(
      () => mockSyncService.countUnsyncedChanges(),
    ).thenAnswer((_) async => 3);

    expect(await sut.countUnsyncedChanges(), 3);
    verify(() => mockSyncService.countUnsyncedChanges()).called(1);
  });
}
