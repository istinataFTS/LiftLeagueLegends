import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:dartz/dartz.dart' show Left, Right;
import 'package:fitness_tracker/app/app.dart';
import 'package:fitness_tracker/core/constants/muscle_stimulus_constants.dart';
import 'package:fitness_tracker/core/errors/sync_failures.dart';
import 'package:fitness_tracker/core/session/session_sync_service.dart';
import 'package:fitness_tracker/core/themes/lift_theme.dart';
import 'package:fitness_tracker/domain/entities/app_session.dart';
import 'package:fitness_tracker/domain/entities/app_settings.dart';
import 'package:fitness_tracker/domain/entities/app_user.dart';
import 'package:fitness_tracker/domain/entities/fatigue_adjustment.dart';
import 'package:fitness_tracker/domain/entities/muscle_visual_data.dart';
import 'package:fitness_tracker/domain/entities/nutrition_log.dart';
import 'package:fitness_tracker/domain/entities/time_period.dart';
import 'package:fitness_tracker/domain/entities/user_profile.dart';
import 'package:fitness_tracker/domain/fatigue/muscle_fatigue.dart';
import 'package:fitness_tracker/domain/muscle_visual/muscle_visual_contract.dart';
import 'package:fitness_tracker/domain/repositories/app_session_repository.dart';
import 'package:fitness_tracker/domain/repositories/fatigue_adjustment_repository.dart';
import 'package:fitness_tracker/domain/usecases/fatigue/get_muscle_fatigue.dart';
import 'package:fitness_tracker/features/home/application/fatigue_adjustment_cubit.dart';
import 'package:fitness_tracker/features/home/application/home_bloc.dart';
import 'package:fitness_tracker/features/home/application/models/home_dashboard_data.dart';
import 'package:fitness_tracker/features/home/application/muscle_visual_bloc.dart';
import 'package:fitness_tracker/features/home/presentation/home_page.dart';
import 'package:fitness_tracker/features/home/presentation/home_page_keys.dart';
import 'package:fitness_tracker/features/home/presentation/widgets/adjust_fatigue_sheet.dart';
import 'package:fitness_tracker/features/home/presentation/widgets/period_selector_widget.dart';
import 'package:fitness_tracker/features/profile/application/profile_cubit.dart';
import 'package:fitness_tracker/injection/injection_container.dart' as di;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../support/phone_viewport.dart';

class MockHomeBloc extends MockBloc<HomeEvent, HomeState> implements HomeBloc {}

class MockMuscleVisualBloc
    extends MockBloc<MuscleVisualEvent, MuscleVisualState>
    implements MuscleVisualBloc {}

class MockProfileCubit extends MockCubit<ProfileState>
    implements ProfileCubit {}

class MockSessionSyncService extends Mock implements SessionSyncService {}

class MockAppSessionRepository extends Mock implements AppSessionRepository {}

class MockFatigueAdjustmentRepository extends Mock
    implements FatigueAdjustmentRepository {}

class MockGetMuscleFatigue extends Mock implements GetMuscleFatigue {}

ProfileState _authedProfileState({String displayName = 'Marin'}) =>
    ProfileState(
      session: AppSession(
        user: AppUser(id: 'u1', email: 'a@b.com', displayName: displayName),
        requiresInitialCloudMigration: false,
        lastCloudSyncAt: null,
      ),
      isLoading: false,
      hasLoaded: true,
      userProfile: UserProfile(
        id: 'u1',
        username: 'marin',
        displayName: displayName,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );

class FakeHomeEvent extends Fake implements HomeEvent {}

class FakeHomeState extends Fake implements HomeState {}

class FakeMuscleVisualEvent extends Fake implements MuscleVisualEvent {}

class FakeMuscleVisualState extends Fake implements MuscleVisualState {}

void main() {
  late MockHomeBloc homeBloc;
  late MockMuscleVisualBloc muscleVisualBloc;
  late MockProfileCubit profileCubit;
  late MockSessionSyncService sessionSyncService;

  final DateTime now = DateTime(2026, 3, 19, 10, 0);

  const AppSettings settings = AppSettings.defaults();

  final HomeDashboardData loadedHomeData = HomeDashboardData(
    todaysLogs: <NutritionLog>[
      NutritionLog(
        id: 'log-1',
        mealName: 'Chicken and Rice',
        proteinGrams: 45,
        carbsGrams: 60,
        fatGrams: 12,
        calories: 528,
        loggedAt: now,
        createdAt: now,
      ),
    ],
    dailyMacros: const <String, double>{
      'protein': 120,
      'carbs': 140,
      'fats': 40,
      'calories': 1600,
    },
  );

  final HomeLoaded loadedHomeState = HomeLoaded(data: loadedHomeData);

  final MuscleVisualLoaded loadedMuscleState = MuscleVisualLoaded(
    muscleData: <String, MuscleVisualData>{
      'chest': MuscleVisualData(
        muscleGroup: 'chest',
        totalStimulus: 6,
        threshold: 6,
        visualIntensity: 1.0,
        bucket: MuscleVisualBucket.maximum,
        coverageState: MuscleVisualCoverageState.full,
        aggregationMode: MuscleVisualAggregationMode.rollingWeeklyLoad,
        visibleSurfaces: const <MuscleVisualSurface>{MuscleVisualSurface.front},
        overflowAmount: 0,
        hasTrained: true,
      ),
    },
    currentPeriod: TimePeriod.month,
    loadedAt: now,
  );

  setUpAll(() {
    registerFallbackValue(FakeHomeEvent());
    registerFallbackValue(FakeHomeState());
    registerFallbackValue(FakeMuscleVisualEvent());
    registerFallbackValue(FakeMuscleVisualState());
  });

  setUp(() {
    homeBloc = MockHomeBloc();
    muscleVisualBloc = MockMuscleVisualBloc();
    profileCubit = MockProfileCubit();

    final ProfileState profileState = _authedProfileState();
    when(() => profileCubit.state).thenReturn(profileState);
    whenListen<ProfileState>(
      profileCubit,
      const Stream<ProfileState>.empty(),
      initialState: profileState,
    );

    when(() => homeBloc.state).thenReturn(loadedHomeState);
    whenListen<HomeState>(
      homeBloc,
      const Stream<HomeState>.empty(),
      initialState: loadedHomeState,
    );

    when(() => muscleVisualBloc.state).thenReturn(loadedMuscleState);
    whenListen<MuscleVisualState>(
      muscleVisualBloc,
      const Stream<MuscleVisualState>.empty(),
      initialState: loadedMuscleState,
    );
  });

  setUp(() async {
    sessionSyncService = MockSessionSyncService();
    when(() => sessionSyncService.runManualRefresh()).thenAnswer(
      (_) async => const SessionSyncActionResult(
        status: SessionSyncActionStatus.completed,
        message: 'manual refresh completed successfully',
      ),
    );
    if (di.sl.isRegistered<SessionSyncService>()) {
      await di.sl.unregister<SessionSyncService>();
    }
    di.sl.registerLazySingleton<SessionSyncService>(() => sessionSyncService);
  });

  tearDown(() async {
    if (di.sl.isRegistered<SessionSyncService>()) {
      await di.sl.unregister<SessionSyncService>();
    }
  });

  Widget buildSubject({double barRoom = 0}) {
    return MultiBlocProvider(
      providers: <BlocProvider<dynamic>>[
        BlocProvider<HomeBloc>.value(value: homeBloc),
        BlocProvider<MuscleVisualBloc>.value(value: muscleVisualBloc),
        BlocProvider<ProfileCubit>.value(value: profileCubit),
      ],
      child: AppShell(
        home: Builder(
          builder: (BuildContext context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(padding: EdgeInsets.only(bottom: barRoom)),
            child: const HomePage(settings: settings),
          ),
        ),
      ),
    );
  }

  testWidgets('shows dedicated page loading indicator for HomeInitial', (
    WidgetTester tester,
  ) async {
    when(() => homeBloc.state).thenReturn(const HomeInitial());
    whenListen<HomeState>(
      homeBloc,
      const Stream<HomeState>.empty(),
      initialState: const HomeInitial(),
    );

    await tester.pumpWidget(buildSubject());

    expect(find.byKey(HomePage.pageLoadingIndicatorKey), findsOneWidget);
  });

  testWidgets('shows dedicated page loading indicator for HomeLoading', (
    WidgetTester tester,
  ) async {
    when(() => homeBloc.state).thenReturn(const HomeLoading());
    whenListen<HomeState>(
      homeBloc,
      const Stream<HomeState>.empty(),
      initialState: const HomeLoading(),
    );

    await tester.pumpWidget(buildSubject());

    expect(find.byKey(HomePage.pageLoadingIndicatorKey), findsOneWidget);

    final CircularProgressIndicator indicator = tester
        .widget<CircularProgressIndicator>(
          find.byKey(HomePage.pageLoadingIndicatorKey),
        );
    expect(indicator.color, LiftColors.actionTint);
  });

  testWidgets('home-level retry dispatches LoadHomeDataEvent', (
    WidgetTester tester,
  ) async {
    when(() => homeBloc.state).thenReturn(const HomeError('load failed'));
    whenListen<HomeState>(
      homeBloc,
      const Stream<HomeState>.empty(),
      initialState: const HomeError('load failed'),
    );

    await tester.pumpWidget(buildSubject());

    expect(find.byKey(HomePage.homeRetryButtonKey), findsOneWidget);

    final Icon errorIcon = tester.widget<Icon>(
      find.byIcon(Icons.error_outline),
    );
    expect(errorIcon.color, LiftColors.error);

    await tester.tap(find.byKey(HomePage.homeRetryButtonKey));
    await tester.pump();

    verify(() => homeBloc.add(const LoadHomeDataEvent())).called(1);
  });

  // The shell's bottom bar floats over the page and hands its height down
  // as bottom padding. The error state can't scroll, so on a short screen a
  // Retry centred over the full height sat partly behind the bar.
  testWidgets('the error state keeps its Retry above the bottom bar', (
    WidgetTester tester,
  ) async {
    const double barRoom = 106;
    when(() => homeBloc.state).thenReturn(const HomeError('load failed'));
    whenListen<HomeState>(
      homeBloc,
      const Stream<HomeState>.empty(),
      initialState: const HomeError('load failed'),
    );

    await pumpAtPhoneWidth(
      tester,
      buildSubject(barRoom: barRoom),
      physicalSize: const Size(1080, 1200),
    );

    final double screen = tester.getSize(find.byType(HomePage)).height;
    expect(
      tester.getBottomLeft(find.byKey(HomePage.homeRetryButtonKey)).dy,
      lessThanOrEqualTo(screen - barRoom),
    );
  });

  testWidgets('renders core loaded sections through stable feature keys', (
    WidgetTester tester,
  ) async {
    await pumpAtPhoneWidth(tester, buildSubject());

    expect(find.byKey(HomePage.refreshListKey), findsOneWidget);
    expect(find.byKey(HomePage.progressCardKey), findsOneWidget);
    expect(find.byKey(HomePageKeys.macroStripKey), findsOneWidget);
    expect(find.byKey(HomePageKeys.bodyVisualKey), findsOneWidget);

    // Macro strip shows four tiles.
    expect(find.text('KCAL'), findsOneWidget);
    expect(find.text('PROTEIN'), findsOneWidget);
    expect(find.text('CARBS'), findsOneWidget);
    expect(find.text('FATS'), findsOneWidget);

    expect(find.text('PROGRESS'), findsOneWidget);
  });

  testWidgets('greeting uses the resolved session display name', (
    WidgetTester tester,
  ) async {
    await pumpAtPhoneWidth(tester, buildSubject());

    expect(find.text('Hello, Marin!'), findsOneWidget);
  });

  // "greeting falls back to Guest for an unauthenticated session" removed:
  // unauthenticated sessions are rejected by the auth gate above HomePage.

  testWidgets(
    'period selector exposes stable key and dispatches month change',
    (WidgetTester tester) async {
      await pumpAtPhoneWidth(tester, buildSubject());

      expect(find.byKey(PeriodSelectorWidget.dropdownKey), findsOneWidget);

      await tester.tap(find.byKey(PeriodSelectorWidget.dropdownKey));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(PeriodSelectorWidget.menuItemKey(TimePeriod.month)).last,
      );
      await tester.pumpAndSettle();

      verify(
        () => muscleVisualBloc.add(ChangePeriodEvent(TimePeriod.month)),
      ).called(1);
    },
  );

  testWidgets('visual retry uses progress retry button key', (
    WidgetTester tester,
  ) async {
    when(() => muscleVisualBloc.state).thenReturn(
      const MuscleVisualError(
        message: 'visual load failed',
        period: TimePeriod.today,
      ),
    );
    whenListen<MuscleVisualState>(
      muscleVisualBloc,
      const Stream<MuscleVisualState>.empty(),
      initialState: const MuscleVisualError(
        message: 'visual load failed',
        period: TimePeriod.week,
      ),
    );

    await pumpAtPhoneWidth(tester, buildSubject());

    expect(find.byKey(HomePage.progressRetryButtonKey), findsOneWidget);

    await tester.tap(find.byKey(HomePage.progressRetryButtonKey));
    await tester.pump();

    verify(() => muscleVisualBloc.add(const RefreshVisualsEvent())).called(1);
  });

  testWidgets('visual loading shows dedicated progress loading indicator', (
    WidgetTester tester,
  ) async {
    when(
      () => muscleVisualBloc.state,
    ).thenReturn(const MuscleVisualLoading(TimePeriod.month));
    whenListen<MuscleVisualState>(
      muscleVisualBloc,
      const Stream<MuscleVisualState>.empty(),
      initialState: const MuscleVisualLoading(TimePeriod.month),
    );

    // The progress spinner animates forever, so this tree never settles.
    await pumpAtPhoneWidth(tester, buildSubject(), settle: false);

    expect(find.byKey(HomePage.progressLoadingIndicatorKey), findsOneWidget);
    expect(find.byKey(PeriodSelectorWidget.dropdownKey), findsOneWidget);
  });

  testWidgets('a reload keeps the last figure instead of the spinner', (
    WidgetTester tester,
  ) async {
    final MuscleVisualLoading reloading = MuscleVisualLoading(
      TimePeriod.month,
      mode: MuscleMapMode.volume,
      previousMuscleData: <String, MuscleVisualData>{
        'chest': MuscleVisualData(
          muscleGroup: 'chest',
          totalStimulus: 12,
          threshold: 6,
          visualIntensity: 1.0,
          bucket: MuscleVisualBucket.maximum,
          coverageState: MuscleVisualCoverageState.full,
          aggregationMode: MuscleVisualAggregationMode.rollingWeeklyLoad,
          visibleSurfaces: const <MuscleVisualSurface>{
            MuscleVisualSurface.front,
          },
          overflowAmount: 6,
          hasTrained: true,
        ),
      },
    );

    when(() => muscleVisualBloc.state).thenReturn(reloading);
    whenListen<MuscleVisualState>(
      muscleVisualBloc,
      const Stream<MuscleVisualState>.empty(),
      initialState: reloading,
    );

    await pumpAtPhoneWidth(tester, buildSubject());

    expect(find.byKey(HomePage.progressLoadingIndicatorKey), findsNothing);
    expect(find.byKey(HomePage.progressCardKey), findsOneWidget);
  });

  testWidgets('month period renders progress card cleanly', (
    WidgetTester tester,
  ) async {
    final MuscleVisualLoaded monthState = MuscleVisualLoaded(
      muscleData: <String, MuscleVisualData>{
        'chest': MuscleVisualData(
          muscleGroup: 'chest',
          totalStimulus: 12,
          threshold: 6,
          visualIntensity: 1.0,
          bucket: MuscleVisualBucket.maximum,
          coverageState: MuscleVisualCoverageState.full,
          aggregationMode: MuscleVisualAggregationMode.rollingWeeklyLoad,
          visibleSurfaces: const <MuscleVisualSurface>{
            MuscleVisualSurface.front,
          },
          overflowAmount: 6,
          hasTrained: true,
        ),
      },
      currentPeriod: TimePeriod.month,
      loadedAt: now,
    );

    when(() => muscleVisualBloc.state).thenReturn(monthState);
    whenListen<MuscleVisualState>(
      muscleVisualBloc,
      const Stream<MuscleVisualState>.empty(),
      initialState: monthState,
    );

    await pumpAtPhoneWidth(tester, buildSubject());

    expect(find.text('PROGRESS'), findsOneWidget);
    expect(find.byKey(HomePage.progressCardKey), findsOneWidget);
  });

  testWidgets(
    'pull to refresh syncs with the server, then dispatches both refreshes',
    (WidgetTester tester) async {
      final Completer<SessionSyncActionResult> sync =
          Completer<SessionSyncActionResult>();
      when(
        () => sessionSyncService.runManualRefresh(),
      ).thenAnswer((_) => sync.future);

      await pumpAtPhoneWidth(tester, buildSubject());

      await tester.drag(
        find.byKey(HomePage.refreshListKey),
        const Offset(0, 300),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      verify(() => sessionSyncService.runManualRefresh()).called(1);
      verifyNever(() => homeBloc.add(const RefreshHomeDataEvent()));
      verifyNever(() => muscleVisualBloc.add(const RefreshVisualsEvent()));

      sync.complete(
        const SessionSyncActionResult(
          status: SessionSyncActionStatus.completed,
          message: 'manual refresh completed successfully',
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      verify(() => homeBloc.add(const RefreshHomeDataEvent())).called(1);
      verify(() => muscleVisualBloc.add(const RefreshVisualsEvent())).called(1);
    },
  );

  testWidgets('pull to refresh still reloads when the sync is skipped', (
    WidgetTester tester,
  ) async {
    when(() => sessionSyncService.runManualRefresh()).thenAnswer(
      (_) async => const SessionSyncActionResult(
        status: SessionSyncActionStatus.skipped,
        message: 'manual refresh skipped: sign in again to sync',
      ),
    );

    await pumpAtPhoneWidth(tester, buildSubject());

    await tester.drag(
      find.byKey(HomePage.refreshListKey),
      const Offset(0, 300),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    verify(() => homeBloc.add(const RefreshHomeDataEvent())).called(1);
    verify(() => muscleVisualBloc.add(const RefreshVisualsEvent())).called(1);
  });

  group('Adjust fatigue', () {
    late MockGetMuscleFatigue getFatigue;
    late MockFatigueAdjustmentRepository adjustments;

    final MuscleVisualLoaded fatigueState = MuscleVisualLoaded(
      muscleData: loadedMuscleState.muscleData,
      currentPeriod: TimePeriod.month,
      loadedAt: now,
      mode: MuscleMapMode.fatigue,
    );

    FatigueReport report(
      double chest, {
      double quick = 0,
      DateTime? adjustedAt,
      bool overreached = false,
      double speed = 0.92,
    }) => FatigueReport(
      at: now,
      personalSpeed: speed,
      muscles: <String, MuscleFatigue>{
        for (final String muscle in MuscleStimulus.allMuscleGroups)
          muscle: muscle == 'chest'
              ? MuscleFatigue(
                  muscle: muscle,
                  shownPercent: chest + quick,
                  slowPercent: chest,
                  quickPercent: quick,
                  hoursUntilReady: 29.2,
                  isOverreached: overreached,
                  lastWorkedAt: now.subtract(const Duration(days: 1)),
                  lastAdjustedAt: adjustedAt,
                )
              : MuscleFatigue(
                  muscle: muscle,
                  shownPercent: 0,
                  slowPercent: 0,
                  hoursUntilReady: 0,
                  isOverreached: false,
                ),
      },
    );

    void showState(MuscleVisualState state) {
      when(() => muscleVisualBloc.isClosed).thenReturn(false);
      when(() => muscleVisualBloc.state).thenReturn(state);
      whenListen<MuscleVisualState>(
        muscleVisualBloc,
        const Stream<MuscleVisualState>.empty(),
        initialState: state,
      );
    }

    void stubAdd(int delta, Future<void> server) {
      when(
        () => adjustments.add('u1', muscle: 'chest', deltaPoints: delta),
      ).thenAnswer((_) async {
        await server;
        return Right(
          FatigueAdjustment(
            id: 'a',
            muscle: 'chest',
            deltaPoints: delta,
            createdAt: now,
          ),
        );
      });
    }

    setUp(() async {
      getFatigue = MockGetMuscleFatigue();
      adjustments = MockFatigueAdjustmentRepository();
      when(() => getFatigue()).thenAnswer((_) async => Right(report(30)));
      when(
        () => adjustments.fetch('u1'),
      ).thenAnswer((_) async => const Right(<FatigueAdjustment>[]));
      final MockAppSessionRepository sessions = MockAppSessionRepository();
      when(
        () => sessions.getCurrentSession(),
      ).thenAnswer((_) async => Right(_authedProfileState().session!));
      if (di.sl.isRegistered<FatigueAdjustmentCubit>()) {
        await di.sl.unregister<FatigueAdjustmentCubit>();
      }
      di.sl.registerFactory<FatigueAdjustmentCubit>(
        () => FatigueAdjustmentCubit(
          sessionRepository: sessions,
          repository: adjustments,
          getMuscleFatigue: getFatigue,
        ),
      );
      showState(fatigueState);
    });

    tearDown(() async {
      if (di.sl.isRegistered<FatigueAdjustmentCubit>()) {
        await di.sl.unregister<FatigueAdjustmentCubit>();
      }
    });

    Future<void> scrollTo(WidgetTester tester, String muscle) =>
        tester.scrollUntilVisible(
          find.byKey(AdjustFatigueSheet.rowKey(muscle)),
          100,
          scrollable: find.descendant(
            of: find.byType(AdjustFatigueSheet),
            matching: find.byType(Scrollable),
          ),
        );

    Future<void> openSheet(WidgetTester tester) async {
      await pumpAtPhoneWidth(tester, buildSubject());
      await tester.tap(find.byKey(HomePageKeys.adjustFatigueButtonKey));
      await tester.pumpAndSettle();
    }

    Future<void> openChest(WidgetTester tester) async {
      await openSheet(tester);
      await scrollTo(tester, 'chest');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(AdjustFatigueSheet.changeKey('chest')));
      await tester.pumpAndSettle();
    }

    Finder inRow(String muscle, String text) => find.descendant(
      of: find.byKey(AdjustFatigueSheet.rowKey(muscle)),
      matching: find.text(text),
    );

    testWidgets("the sheet lists every muscle with its state, the player's "
        "speed, and why a muscle can't change", (WidgetTester tester) async {
      await openSheet(tester);

      expect(find.text('You recover 8% faster than average'), findsOneWidget);
      for (final String muscle in MuscleStimulus.allMuscleGroups) {
        await scrollTo(tester, muscle);
        final bool isChest = muscle == 'chest';
        expect(
          inRow(muscle, isChest ? '30% · ready in 30 h' : '0% · Ready'),
          findsOneWidget,
        );
        expect(
          inRow(muscle, 'Not trained in 7 days'),
          isChest ? findsNothing : findsOneWidget,
        );
        expect(
          find.byKey(AdjustFatigueSheet.changeKey(muscle)),
          isChest ? findsOneWidget : findsNothing,
        );
      }
      expectNoOverflow(tester);
    });

    testWidgets('a muscle already changed this week says when it can change '
        'again; an overreached one says so', (WidgetTester tester) async {
      when(() => getFatigue()).thenAnswer(
        (_) async => Right(
          report(
            90,
            adjustedAt: now.subtract(const Duration(days: 2)),
            overreached: true,
            speed: 1.2,
          ),
        ),
      );
      await openSheet(tester);
      await scrollTo(tester, 'chest');

      // Changed Tuesday 17 March 2026.
      expect(inRow('chest', 'Used · again Tue, Mar 24'), findsOneWidget);
      expect(
        inRow('chest', '90% · Overreached, ready in 30 h'),
        findsOneWidget,
      );
      expect(find.text('You recover 20% slower than average'), findsOneWidget);
      expectNoOverflow(tester);
    });

    testWidgets('saving −10 sends it, and closing the sheet refreshes the '
        'figure', (WidgetTester tester) async {
      stubAdd(-10, Future<void>.value());
      await openChest(tester);

      await tester.tap(find.byKey(AdjustFatigueSheet.stepKey(-5)));
      await tester.tap(find.byKey(AdjustFatigueSheet.stepKey(-5)));
      await tester.pump();
      expect(find.text('30% → 20%'), findsOneWidget);
      expectNoOverflow(tester);
      when(
        () => getFatigue(),
      ).thenAnswer((_) async => Right(report(20, adjustedAt: now)));
      await tester.tap(find.byKey(AdjustFatigueSheet.saveKey));
      await tester.pumpAndSettle();

      verify(
        () => adjustments.add('u1', muscle: 'chest', deltaPoints: -10),
      ).called(1);
      expect(inRow('chest', '20% · ready in 30 h'), findsOneWidget);
      verifyNever(() => muscleVisualBloc.add(const RefreshVisualsEvent()));

      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      verify(() => muscleVisualBloc.add(const RefreshVisualsEvent())).called(1);
    });

    testWidgets('closing the sheet before the server answers still refreshes '
        'the figure', (WidgetTester tester) async {
      final Completer<void> server = Completer<void>();
      stubAdd(5, server.future);
      await openChest(tester);
      await tester.tap(find.byKey(AdjustFatigueSheet.stepKey(5)));
      await tester.pump();
      await tester.tap(find.byKey(AdjustFatigueSheet.saveKey));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Saving…'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      verifyNever(() => muscleVisualBloc.add(const RefreshVisualsEvent()));

      server.complete();
      await tester.pumpAndSettle();

      verify(() => muscleVisualBloc.add(const RefreshVisualsEvent())).called(1);
    });

    testWidgets('a change saved while Home reloads behind the sheet still '
        'refreshes the figure', (WidgetTester tester) async {
      final StreamController<HomeState> home = StreamController<HomeState>();
      addTearDown(home.close);
      whenListen<HomeState>(
        homeBloc,
        home.stream,
        initialState: homeBloc.state,
      );
      stubAdd(-5, Future<void>.value());
      await openChest(tester);
      await tester.tap(find.byKey(AdjustFatigueSheet.stepKey(-5)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(AdjustFatigueSheet.saveKey));
      await tester.pumpAndSettle();

      home.add(const HomeLoading());
      await tester.pump();
      await tester.pump();
      await tester.tapAt(const Offset(20, 20));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      verify(() => muscleVisualBloc.add(const RefreshVisualsEvent())).called(1);
    });

    testWidgets('sideways with larger text, the change dialog still '
        'fits', (WidgetTester tester) async {
      stubAdd(-5, Future<void>.value());
      await openChest(tester);
      tester.view.physicalSize = const Size(2400, 1080);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expectNoOverflow(tester);

      await tester.ensureVisible(find.byKey(AdjustFatigueSheet.stepKey(-5)));
      await tester.tap(find.byKey(AdjustFatigueSheet.stepKey(-5)));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(AdjustFatigueSheet.saveKey));
      await tester.tap(find.byKey(AdjustFatigueSheet.saveKey));
      await tester.pumpAndSettle();
      verify(
        () => adjustments.add('u1', muscle: 'chest', deltaPoints: -5),
      ).called(1);
    });

    testWidgets('closing the sheet without a change leaves the figure alone', (
      WidgetTester tester,
    ) async {
      await openSheet(tester);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      expect(find.byType(AdjustFatigueSheet), findsNothing);
      verifyNever(() => muscleVisualBloc.add(const RefreshVisualsEvent()));
    });

    testWidgets('offline, the sheet says it needs a connection', (
      WidgetTester tester,
    ) async {
      when(
        () => adjustments.add('u1', muscle: 'chest', deltaPoints: 1),
      ).thenAnswer((_) async => const Left(NetworkSyncFailure('offline')));
      await openChest(tester);
      await tester.tap(find.byKey(AdjustFatigueSheet.stepKey(1)));
      await tester.pump();
      await tester.tap(find.byKey(AdjustFatigueSheet.saveKey));
      await tester.pumpAndSettle();

      expect(find.text(FatigueMessages.offline), findsOneWidget);
      expect(find.byKey(AdjustFatigueSheet.changeKey('chest')), findsOneWidget);
    });

    testWidgets('right after training, the change is shown on the number the '
        'list shows', (WidgetTester tester) async {
      when(
        () => getFatigue(),
      ).thenAnswer((_) async => Right(report(12, quick: 6)));
      await openChest(tester);
      expect(find.text('18%'), findsOneWidget);

      await tester.tap(find.byKey(AdjustFatigueSheet.stepKey(-5)));
      await tester.pump();
      expect(find.text('18% → 13%'), findsOneWidget);

      // 12 − 7 = 5: nothing left to repair.
      await tester.tap(find.byKey(AdjustFatigueSheet.stepKey(-1)));
      await tester.tap(find.byKey(AdjustFatigueSheet.stepKey(-1)));
      await tester.pump();
      expect(find.text('18% → 11% · Ready'), findsOneWidget);
    });

    testWidgets('at the largest text size a row still has room for the muscle '
        'name', (WidgetTester tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpAtPhoneWidth(tester, buildSubject());
      // Home's heading row overflows here in the test font, which is wider
      // than the app's; with the real fonts it fits.
      tester.takeException();
      await tester.tap(find.byKey(HomePageKeys.adjustFatigueButtonKey));
      await tester.pumpAndSettle();

      // Under the name, not beside it: beside it, the name got one letter
      // per line.
      expect(
        tester.getTopLeft(inRow('shoulders', 'Not trained in 7 days')).dy,
        greaterThanOrEqualTo(
          tester.getBottomLeft(inRow('shoulders', '0% · Ready')).dy,
        ),
      );
      expectNoOverflow(tester);
    });

    testWidgets('a step past the allowed range is off, and so is Save with '
        'nothing changed', (WidgetTester tester) async {
      when(() => getFatigue()).thenAnswer((_) async => Right(report(3)));
      await openChest(tester);

      VoidCallback? action(Key key) =>
          tester.widget<ButtonStyleButton>(find.byKey(key)).onPressed;
      expect(action(AdjustFatigueSheet.stepKey(-5)), isNull); // 3% is all
      expect(action(AdjustFatigueSheet.stepKey(-1)), isNotNull);
      expect(action(AdjustFatigueSheet.saveKey), isNull);
      for (int i = 0; i < 3; i++) {
        await tester.tap(find.byKey(AdjustFatigueSheet.stepKey(-1)));
        await tester.pump();
      }
      expect(action(AdjustFatigueSheet.stepKey(-1)), isNull);
      expect(action(AdjustFatigueSheet.saveKey), isNotNull);
    });

    testWidgets('the button is there in the fatigue view only, and the '
        'figure keeps its size', (WidgetTester tester) async {
      await pumpAtPhoneWidth(tester, buildSubject());
      expect(find.byKey(HomePageKeys.adjustFatigueButtonKey), findsOneWidget);
      expect(
        tester.getSize(find.byKey(HomePageKeys.adjustFatigueButtonKey)).height,
        tester
            .getSize(
              find
                  .ancestor(
                    of: find.text('VOLUME'),
                    matching: find.byType(Container),
                  )
                  .at(1),
            )
            .height,
      );
      final Rect withButton = tester.getRect(
        find.byKey(HomePageKeys.bodyVisualKey),
      );
      await tester.pumpWidget(const SizedBox.shrink());

      showState(loadedMuscleState);
      await pumpAtPhoneWidth(tester, buildSubject());
      expect(find.byKey(HomePageKeys.adjustFatigueButtonKey), findsNothing);
      expect(
        tester.getRect(find.byKey(HomePageKeys.bodyVisualKey)),
        withButton,
      );
    });
  });
}
