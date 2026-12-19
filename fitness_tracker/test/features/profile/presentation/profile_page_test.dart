import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/auth/auth_session_service.dart';
import 'package:fitness_tracker/core/config/app_sync_policy.dart';
import 'package:fitness_tracker/core/errors/failures.dart';
import 'package:fitness_tracker/core/session/session_sync_service.dart';
import 'package:fitness_tracker/domain/entities/app_session.dart';
import 'package:fitness_tracker/domain/entities/app_user.dart';
import 'package:fitness_tracker/domain/repositories/app_session_repository.dart';
import 'package:fitness_tracker/domain/repositories/user_profile_repository.dart';
import 'package:fitness_tracker/features/profile/application/profile_cubit.dart';
import 'package:fitness_tracker/features/profile/presentation/profile_page.dart';
import 'package:fitness_tracker/features/profile/presentation/profile_page_keys.dart';
import 'package:fitness_tracker/domain/entities/user_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockAppSessionRepository extends Mock implements AppSessionRepository {}

class MockSessionSyncService extends Mock implements SessionSyncService {}

class MockAuthSessionService extends Mock implements AuthSessionService {}

class MockUserProfileRepository extends Mock implements UserProfileRepository {}

void main() {
  late MockAppSessionRepository repository;
  late MockSessionSyncService sessionSyncService;
  late MockAuthSessionService authSessionService;
  late MockUserProfileRepository userProfileRepository;
  late StreamController<void> sessionEstablishedController;

  setUp(() {
    repository = MockAppSessionRepository();
    sessionSyncService = MockSessionSyncService();
    authSessionService = MockAuthSessionService();
    userProfileRepository = MockUserProfileRepository();

    sessionEstablishedController = StreamController<void>.broadcast();
    when(
      () => sessionSyncService.onSessionEstablished,
    ).thenAnswer((_) => sessionEstablishedController.stream);

    when(
      () => repository.syncPolicy,
    ).thenReturn(AppSyncPolicy.productionDefault);

    when(() => sessionSyncService.runManualRefresh()).thenAnswer(
      (_) async => const SessionSyncActionResult(
        status: SessionSyncActionStatus.completed,
        message: 'manual refresh completed successfully',
      ),
    );

    // getProfile is called when the session is authenticated.
    // Return a Left so the cubit falls back to null profile — sufficient
    // for the presentation tests that only inspect session/user fields.
    when(
      () => userProfileRepository.getProfile(any()),
    ).thenAnswer((_) async => const Left(CacheFailure('no profile')));

    // ProfileCubit subscribes to session changes in its constructor and
    // reads the phone's profile copy before the server's.
    when(
      () => repository.watchSessionChanges(),
    ).thenAnswer((_) => const Stream<void>.empty());
    when(
      () => userProfileRepository.getCachedProfile(any()),
    ).thenAnswer((_) async => const Right(null));
    when(
      () => userProfileRepository.watchOwnProfile(),
    ).thenAnswer((_) => const Stream<UserProfile>.empty());
  });

  tearDown(() async {
    await sessionEstablishedController.close();
  });

  // ProfilePage reads ProfileCubit from its ancestor. Each test pumps a
  // fresh BlocProvider so the cubit starts from ProfileState.initial().
  Widget buildSubject({double barRoom = 0}) {
    return BlocProvider<ProfileCubit>(
      create: (_) => ProfileCubit(
        repository: repository,
        sessionSyncService: sessionSyncService,
        authSessionService: authSessionService,
        userProfileRepository: userProfileRepository,
      ),
      child: MaterialApp(
        builder: (BuildContext context, Widget? child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(padding: EdgeInsets.only(bottom: barRoom)),
          child: child!,
        ),
        home: const ProfilePage(),
      ),
    );
  }

  testWidgets('shows dedicated loading indicator before session resolves', (
    WidgetTester tester,
  ) async {
    when(() => repository.getCurrentSession()).thenAnswer((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      return const Right(
        AppSession(
          user: AppUser(id: '__test_guest__', email: 'guest@test.local'),
        ),
      );
    });

    await tester.pumpWidget(buildSubject());
    await tester
        .pump(); // process post-frame callbacks so loading state renders

    expect(find.byKey(ProfilePage.loadingIndicatorKey), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.byKey(ProfilePage.titleKey), findsOneWidget);
  });

  // "renders guest profile shell through stable keys" removed: the page
  // only renders above the auth gate.

  testWidgets('renders authenticated profile shell through stable keys', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    when(() => repository.getCurrentSession()).thenAnswer(
      (_) async => Right(
        AppSession(
          user: const AppUser(
            id: 'user-1',
            email: 'marin@test.com',
            displayName: 'Marin Dinchev',
          ),
          requiresInitialCloudMigration: true,
          lastCloudSyncAt: DateTime(2026, 3, 18, 14, 45),
        ),
      ),
    );

    await tester.pumpWidget(buildSubject());
    await tester.pumpAndSettle();

    expect(find.byKey(ProfilePage.titleKey), findsOneWidget);
    expect(find.byKey(ProfilePage.subtitleKey), findsOneWidget);
    expect(find.text('Marin Dinchev'), findsOneWidget);
    expect(find.text('marin@test.com'), findsOneWidget);
    expect(find.text('Cloud account'), findsWidgets);
  });

  testWidgets(
    'authenticated session without display name uses fallback title',
    (WidgetTester tester) async {
      when(() => repository.getCurrentSession()).thenAnswer(
        (_) async => Right(
          AppSession(
            user: const AppUser(
              id: 'user-1',
              email: 'marin@test.com',
              displayName: '',
            ),
            requiresInitialCloudMigration: false,
            lastCloudSyncAt: null,
          ),
        ),
      );

      await tester.pumpWidget(buildSubject());
      await tester.pumpAndSettle();

      expect(find.byKey(ProfilePage.titleKey), findsOneWidget);
      expect(find.text('Signed-in User'), findsOneWidget);
      expect(find.text('marin@test.com'), findsOneWidget);
    },
  );

  // The shell's bottom bar floats over the page, and the Scaffold hands its
  // height down as bottom padding.
  group('profile photo', () {
    Future<void> pumpWithProfile(WidgetTester tester, String? avatarUrl) async {
      when(() => repository.getCurrentSession()).thenAnswer(
        (_) async => const Right(
          AppSession(
            user: AppUser(id: 'user-1', email: 'marin@test.com'),
          ),
        ),
      );
      when(() => userProfileRepository.getProfile('user-1')).thenAnswer(
        (_) async => Right(
          UserProfile(
            id: 'user-1',
            username: 'marin',
            avatarUrl: avatarUrl,
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
          ),
        ),
      );
      await tester.pumpWidget(buildSubject());
      await tester.pumpAndSettle();
    }

    Finder inPhoto(Finder finder) => find.descendant(
      of: find.byKey(ProfilePageKeys.photoKey),
      matching: finder,
    );

    testWidgets('shows the person icon with no photo', (
      WidgetTester tester,
    ) async {
      await pumpWithProfile(tester, null);

      expect(inPhoto(find.byIcon(Icons.person)), findsOneWidget);
      expect(inPhoto(find.byType(Image)), findsNothing);
    });

    testWidgets('loads the photo when the profile has one', (
      WidgetTester tester,
    ) async {
      await pumpWithProfile(tester, 'https://example.com/a.jpg?v=1');

      final Image image = tester.widget<Image>(inPhoto(find.byType(Image)));
      expect(
        (image.image as ResizeImage).imageProvider,
        isA<NetworkImage>().having(
          (NetworkImage p) => p.url,
          'url',
          'https://example.com/a.jpg?v=1',
        ),
      );
    });
  });

  testWidgets('the list leaves the bottom bar its room at the end', (
    WidgetTester tester,
  ) async {
    const double barRoom = 100;
    when(() => repository.getCurrentSession()).thenAnswer(
      (_) async => const Right(
        AppSession(
          user: AppUser(id: 'user-1', email: 'marin@test.com'),
        ),
      ),
    );

    await tester.pumpWidget(buildSubject(barRoom: barRoom));
    await tester.pumpAndSettle();

    final ListView list = tester.widget<ListView>(
      find.byKey(ProfilePageKeys.refreshListKey),
    );
    expect(list.padding, const EdgeInsets.fromLTRB(20, 20, 20, 20 + barRoom));
  });

  testWidgets('authenticated session without email uses fallback subtitle', (
    WidgetTester tester,
  ) async {
    when(() => repository.getCurrentSession()).thenAnswer(
      (_) async => Right(
        AppSession(
          user: const AppUser(
            id: 'user-1',
            email: '',
            displayName: 'Marin Dinchev',
          ),
          requiresInitialCloudMigration: false,
          lastCloudSyncAt: null,
        ),
      ),
    );

    await tester.pumpWidget(buildSubject());
    await tester.pumpAndSettle();

    expect(find.byKey(ProfilePage.subtitleKey), findsOneWidget);
    expect(find.text('Authenticated session'), findsOneWidget);
  });

  testWidgets('session failure surfaces the error message', (
    WidgetTester tester,
  ) async {
    when(
      () => repository.getCurrentSession(),
    ).thenAnswer((_) async => const Left(CacheFailure('session unavailable')));

    await tester.pumpWidget(buildSubject());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('session unavailable'), findsOneWidget);
  });

  testWidgets('pull to refresh runs manual refresh and reloads session', (
    WidgetTester tester,
  ) async {
    when(() => repository.getCurrentSession()).thenAnswer(
      (_) async => const Right(
        AppSession(
          user: AppUser(id: '__test_guest__', email: 'guest@test.local'),
        ),
      ),
    );

    await tester.pumpWidget(buildSubject());
    await tester.pumpAndSettle();

    await tester.drag(
      find.byKey(ProfilePage.refreshListKey),
      const Offset(0, 300),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    verify(() => sessionSyncService.runManualRefresh()).called(1);
    verify(
      () => repository.getCurrentSession(),
    ).called(greaterThanOrEqualTo(2));
  });

  testWidgets('manual refresh failure is shown in snackbar', (
    WidgetTester tester,
  ) async {
    when(() => repository.getCurrentSession()).thenAnswer(
      (_) async => const Right(
        AppSession(
          user: AppUser(id: '__test_guest__', email: 'guest@test.local'),
        ),
      ),
    );

    when(() => sessionSyncService.runManualRefresh()).thenAnswer(
      (_) async => const SessionSyncActionResult(
        status: SessionSyncActionStatus.failed,
        message: 'manual refresh failed: session is not authenticated',
      ),
    );

    await tester.pumpWidget(buildSubject());
    await tester.pumpAndSettle();

    await tester.drag(
      find.byKey(ProfilePage.refreshListKey),
      const Offset(0, 300),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(
      find.text('manual refresh failed: session is not authenticated'),
      findsOneWidget,
    );
  });

  group('sign-out confirmation', () {
    setUp(() {
      when(() => repository.getCurrentSession()).thenAnswer(
        (_) async => const Right(
          AppSession(
            user: AppUser(id: 'user-1', email: 'marin@test.com'),
          ),
        ),
      );
      when(() => authSessionService.signOut()).thenAnswer(
        (_) async => const SessionSyncActionResult(
          status: SessionSyncActionStatus.completed,
          message: 'sign-out completed successfully',
        ),
      );
    });

    testWidgets('signs out directly when every change has synced', (
      WidgetTester tester,
    ) async {
      when(
        () => sessionSyncService.countUnsyncedChanges(),
      ).thenAnswer((_) async => 0);

      await tester.pumpWidget(buildSubject());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ProfilePage.signOutButtonKey));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      verify(() => authSessionService.signOut()).called(1);
    });

    testWidgets(
      'asks first when changes have not synced; Cancel keeps the user signed in',
      (WidgetTester tester) async {
        when(
          () => sessionSyncService.countUnsyncedChanges(),
        ).thenAnswer((_) async => 3);

        await tester.pumpWidget(buildSubject());
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ProfilePage.signOutButtonKey));
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsOneWidget);
        expect(
          find.text(
            "3 changes haven't synced and will be lost. Sign out anyway?",
          ),
          findsOneWidget,
        );
        verifyNever(() => authSessionService.signOut());

        await tester.tap(find.byKey(ProfilePage.signOutCancelButtonKey));
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);
        verifyNever(() => authSessionService.signOut());
      },
    );

    testWidgets(
      'signs out after the user confirms; one change reads singular',
      (WidgetTester tester) async {
        when(
          () => sessionSyncService.countUnsyncedChanges(),
        ).thenAnswer((_) async => 1);

        await tester.pumpWidget(buildSubject());
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ProfilePage.signOutButtonKey));
        await tester.pumpAndSettle();

        expect(
          find.text(
            "1 change hasn't synced and will be lost. Sign out anyway?",
          ),
          findsOneWidget,
        );

        await tester.tap(find.byKey(ProfilePage.signOutConfirmButtonKey));
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);
        verify(() => authSessionService.signOut()).called(1);
      },
    );
  });
}
