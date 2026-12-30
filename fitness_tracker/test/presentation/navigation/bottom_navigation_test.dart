import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:dartz/dartz.dart' show Left, Right;
import 'package:fitness_tracker/core/errors/sync_failures.dart';
import 'package:fitness_tracker/domain/entities/app_session.dart';
import 'package:fitness_tracker/domain/entities/app_user.dart';
import 'package:fitness_tracker/domain/entities/exercise.dart';
import 'package:fitness_tracker/domain/entities/meal.dart';
import 'package:fitness_tracker/domain/entities/body_weight.dart';
import 'package:fitness_tracker/domain/entities/user_profile.dart';
import 'package:fitness_tracker/domain/repositories/app_session_repository.dart';
import 'package:fitness_tracker/domain/repositories/body_weight_repository.dart';
import 'package:fitness_tracker/features/game/application/body_weight_cubit.dart';
import 'package:fitness_tracker/features/game/application/career_cubit.dart';
import 'package:fitness_tracker/features/game/application/player_search_cubit.dart';
import 'package:fitness_tracker/features/game/game.dart';
import 'package:fitness_tracker/features/history/history.dart';
import 'package:fitness_tracker/features/home/home.dart';
import 'package:fitness_tracker/features/library/application/exercise_bloc.dart';
import 'package:fitness_tracker/features/library/application/meal_bloc.dart';
import 'package:fitness_tracker/features/library/library.dart';
import 'package:fitness_tracker/features/log/log.dart';
import 'package:fitness_tracker/features/profile/application/profile_cubit.dart';
import 'package:fitness_tracker/features/settings/application/app_settings_cubit.dart';
import 'package:fitness_tracker/features/settings/presentation/settings_scope.dart';
import 'package:fitness_tracker/presentation/navigation/bottom_navigation.dart';
import 'package:fitness_tracker/presentation/navigation/interface_shell.dart';
import 'package:fitness_tracker/presentation/navigation/lift_bottom_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../integration/support/fake_clock.dart';

// ---------------------------------------------------------------------------
// Mocks
// ---------------------------------------------------------------------------

class MockAppSettingsCubit extends MockCubit<AppSettingsState>
    implements AppSettingsCubit {}

class MockProfileCubit extends MockCubit<ProfileState>
    implements ProfileCubit {}

class MockHomeBloc extends MockBloc<HomeEvent, HomeState> implements HomeBloc {}

class MockMuscleVisualBloc
    extends MockBloc<MuscleVisualEvent, MuscleVisualState>
    implements MuscleVisualBloc {}

class MockExerciseBloc extends MockBloc<ExerciseEvent, ExerciseState>
    implements ExerciseBloc {}

class MockMealBloc extends MockBloc<MealEvent, MealState> implements MealBloc {}

class MockWorkoutBloc extends MockBloc<WorkoutEvent, WorkoutState>
    implements WorkoutBloc {}

class MockHistoryBloc extends MockBloc<HistoryEvent, HistoryState>
    implements HistoryBloc {}

class MockNutritionLogBloc
    extends MockBloc<NutritionLogEvent, NutritionLogState>
    implements NutritionLogBloc {}

class MockBodyWeightCubit extends MockCubit<BodyWeightState>
    implements BodyWeightCubit {}

class MockCareerCubit extends MockCubit<CareerState> implements CareerCubit {}

class MockAppSessionRepository extends Mock implements AppSessionRepository {}

class MockBodyWeightRepository extends Mock implements BodyWeightRepository {}

class MockPlayerSearchCubit extends MockCubit<PlayerSearchState>
    implements PlayerSearchCubit {}

// ---------------------------------------------------------------------------
// Fakes (for registerFallbackValue)
// ---------------------------------------------------------------------------

class FakeHomeEvent extends Fake implements HomeEvent {}

class FakeHomeState extends Fake implements HomeState {}

class FakeMuscleVisualEvent extends Fake implements MuscleVisualEvent {}

class FakeMuscleVisualState extends Fake implements MuscleVisualState {}

class FakeExerciseEvent extends Fake implements ExerciseEvent {}

class FakeExerciseState extends Fake implements ExerciseState {}

class FakeMealEvent extends Fake implements MealEvent {}

class FakeMealState extends Fake implements MealState {}

class FakeWorkoutEvent extends Fake implements WorkoutEvent {}

class FakeWorkoutState extends Fake implements WorkoutState {}

class FakeHistoryEvent extends Fake implements HistoryEvent {}

class FakeHistoryState extends Fake implements HistoryState {}

class FakeNutritionLogEvent extends Fake implements NutritionLogEvent {}

class FakeNutritionLogState extends Fake implements NutritionLogState {}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  late MockAppSettingsCubit appSettingsCubit;
  late MockProfileCubit profileCubit;
  late MockHomeBloc homeBloc;
  late MockMuscleVisualBloc muscleVisualBloc;
  late MockExerciseBloc exerciseBloc;
  late MockMealBloc mealBloc;
  late MockWorkoutBloc workoutBloc;
  late MockHistoryBloc historyBloc;
  late MockNutritionLogBloc nutritionLogBloc;
  late MockBodyWeightCubit bodyWeightCubit;
  late MockCareerCubit careerCubit;
  late MockPlayerSearchCubit playerSearchCubit;

  void stubBodyWeight(BodyWeightState state) {
    when(() => bodyWeightCubit.state).thenReturn(state);
    whenListen<BodyWeightState>(
      bodyWeightCubit,
      const Stream<BodyWeightState>.empty(),
      initialState: state,
    );
  }

  setUpAll(() {
    registerFallbackValue(FakeHomeEvent());
    registerFallbackValue(FakeHomeState());
    registerFallbackValue(FakeMuscleVisualEvent());
    registerFallbackValue(FakeMuscleVisualState());
    registerFallbackValue(FakeExerciseEvent());
    registerFallbackValue(FakeExerciseState());
    registerFallbackValue(FakeMealEvent());
    registerFallbackValue(FakeMealState());
    registerFallbackValue(FakeWorkoutEvent());
    registerFallbackValue(FakeWorkoutState());
    registerFallbackValue(FakeHistoryEvent());
    registerFallbackValue(FakeHistoryState());
    registerFallbackValue(FakeNutritionLogEvent());
    registerFallbackValue(FakeNutritionLogState());
  });

  setUp(() {
    appSettingsCubit = MockAppSettingsCubit();
    profileCubit = MockProfileCubit();
    homeBloc = MockHomeBloc();
    muscleVisualBloc = MockMuscleVisualBloc();
    exerciseBloc = MockExerciseBloc();
    mealBloc = MockMealBloc();
    workoutBloc = MockWorkoutBloc();
    historyBloc = MockHistoryBloc();
    nutritionLogBloc = MockNutritionLogBloc();
    bodyWeightCubit = MockBodyWeightCubit();
    careerCubit = MockCareerCubit();
    playerSearchCubit = MockPlayerSearchCubit();

    stubBodyWeight(
      BodyWeightState(
        status: BodyWeightStatus.ready,
        weight: BodyWeight(weightKg: 80, weighedAt: DateTime(2026, 12, 18)),
      ),
    );
    final CareerState career = CareerState(
      profile: UserProfile(
        id: 'user-1',
        username: 'marin',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
    when(() => careerCubit.state).thenReturn(career);
    whenListen<CareerState>(
      careerCubit,
      const Stream<CareerState>.empty(),
      initialState: career,
    );
    when(() => careerCubit.reloadRecords()).thenAnswer((_) async {});
    when(() => playerSearchCubit.state).thenReturn(const PlayerSearchState());
    whenListen<PlayerSearchState>(
      playerSearchCubit,
      const Stream<PlayerSearchState>.empty(),
      initialState: const PlayerSearchState(),
    );

    when(
      () => appSettingsCubit.state,
    ).thenReturn(AppSettingsState.initial().copyWith(hasLoaded: true));
    whenListen<AppSettingsState>(
      appSettingsCubit,
      const Stream<AppSettingsState>.empty(),
      initialState: AppSettingsState.initial().copyWith(hasLoaded: true),
    );

    const authedState = ProfileState(
      session: AppSession(
        user: AppUser(id: 'user-1', email: 'user@test.com'),
      ),
      isLoading: false,
      hasLoaded: true,
    );
    when(() => profileCubit.state).thenReturn(authedState);
    whenListen<ProfileState>(
      profileCubit,
      const Stream<ProfileState>.empty(),
      initialState: authedState,
    );

    when(() => homeBloc.state).thenReturn(const HomeInitial());
    whenListen<HomeState>(
      homeBloc,
      const Stream<HomeState>.empty(),
      initialState: const HomeInitial(),
    );

    when(() => muscleVisualBloc.state).thenReturn(const MuscleVisualInitial());
    whenListen<MuscleVisualState>(
      muscleVisualBloc,
      const Stream<MuscleVisualState>.empty(),
      initialState: const MuscleVisualInitial(),
    );

    when(() => exerciseBloc.state).thenReturn(ExerciseInitial());
    whenListen<ExerciseState>(
      exerciseBloc,
      const Stream<ExerciseState>.empty(),
      initialState: ExerciseInitial(),
    );

    when(() => mealBloc.state).thenReturn(MealInitial());
    whenListen<MealState>(
      mealBloc,
      const Stream<MealState>.empty(),
      initialState: MealInitial(),
    );

    // The Profile page is built as soon as navigation reaches it, and it
    // calls this from its first frame.
    when(() => profileCubit.ensureLoaded()).thenAnswer((_) async {});

    when(() => workoutBloc.state).thenReturn(WorkoutInitial());
    // The Log page is built as soon as a swipe reaches it, and its exercise
    // tab subscribes to this in `initState`.
    when(
      () => workoutBloc.effects,
    ).thenAnswer((_) => const Stream<WorkoutUiEffect>.empty());
    whenListen<WorkoutState>(
      workoutBloc,
      const Stream<WorkoutState>.empty(),
      initialState: WorkoutInitial(),
    );

    when(() => historyBloc.state).thenReturn(const HistoryInitial());
    whenListen<HistoryState>(
      historyBloc,
      const Stream<HistoryState>.empty(),
      initialState: const HistoryInitial(),
    );
    when(
      () => historyBloc.effects,
    ).thenAnswer((_) => const Stream<HistoryUiEffect>.empty());

    when(() => nutritionLogBloc.state).thenReturn(NutritionLogInitial());
    whenListen<NutritionLogState>(
      nutritionLogBloc,
      const Stream<NutritionLogState>.empty(),
      initialState: NutritionLogInitial(),
    );
    when(
      () => nutritionLogBloc.effects,
    ).thenAnswer((_) => const Stream<NutritionLogUiEffect>.empty());

    when(() => exerciseBloc.add(any())).thenReturn(null);
    when(() => mealBloc.add(any())).thenReturn(null);
    when(() => historyBloc.add(any())).thenReturn(null);
  });

  Widget buildSubject({BodyWeightCubit? bodyWeight}) {
    return MultiBlocProvider(
      providers: <BlocProvider<dynamic>>[
        BlocProvider<AppSettingsCubit>.value(value: appSettingsCubit),
        BlocProvider<ProfileCubit>.value(value: profileCubit),
        BlocProvider<HomeBloc>.value(value: homeBloc),
        BlocProvider<MuscleVisualBloc>.value(value: muscleVisualBloc),
        BlocProvider<ExerciseBloc>.value(value: exerciseBloc),
        BlocProvider<MealBloc>.value(value: mealBloc),
        BlocProvider<WorkoutBloc>.value(value: workoutBloc),
        BlocProvider<HistoryBloc>.value(value: historyBloc),
        BlocProvider<NutritionLogBloc>.value(value: nutritionLogBloc),
        BlocProvider<BodyWeightCubit>.value(
          value: bodyWeight ?? bodyWeightCubit,
        ),
        BlocProvider<CareerCubit>.value(value: careerCubit),
        BlocProvider<PlayerSearchCubit>.value(value: playerSearchCubit),
      ],
      child: SettingsScope(child: MaterialApp(home: const BottomNavigation())),
    );
  }

  testWidgets('renders no floating action button', (WidgetTester tester) async {
    await tester.pumpWidget(buildSubject());
    // Not pumpAndSettle(): HomePage shows an indeterminate
    // CircularProgressIndicator while HomeBloc is HomeInitial (this file's
    // fixture state), which never settles — same reason every other test in
    // this file uses a single pump().
    await tester.pump();

    expect(find.byType(FloatingActionButton), findsNothing);
  });

  testWidgets('a nav tab is activatable from assistive technology', (
    WidgetTester tester,
  ) async {
    // `excludeSemantics: true` on the tab drops the GestureDetector's own tap
    // action, so the wrapping node has to publish one or the whole bar is
    // unreachable from a screen reader.
    final SemanticsHandle handle = tester.ensureSemantics();

    await tester.pumpWidget(buildSubject());
    await tester.pump();

    final SemanticsNode node = tester.getSemantics(find.text('HISTORY'));
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);

    tester.binding.pipelineOwner.semanticsOwner!.performAction(
      node.id,
      SemanticsAction.tap,
    );
    await tester.pump();

    verify(() => exerciseBloc.add(LoadExercisesEvent())).called(1);
    handle.dispose();
  });

  testWidgets('a swipe does not move between training pages', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    // Pages inside an interface are reached from the bar only; a sideways
    // swipe belongs to switching interface.
    await tester.fling(find.byType(HomePage), const Offset(-400, 0), 1000);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    verifyNever(() => exerciseBloc.add(LoadExercisesEvent()));
    expect(find.byType(LogPage, skipOffstage: false), findsNothing);
  });

  FixedScrollMetrics metricsFor({
    double pixels = 200,
    double maxScrollExtent = 400,
    Axis axis = Axis.vertical,
  }) => FixedScrollMetrics(
    minScrollExtent: 0,
    maxScrollExtent: maxScrollExtent,
    pixels: pixels,
    viewportDimension: 600,
    axisDirection: axis == Axis.vertical
        ? AxisDirection.down
        : AxisDirection.right,
    devicePixelRatio: 1,
  );

  /// The user drags the active page by [delta] (positive is down the page),
  /// as a scrollable reports it: the direction first, then the movement,
  /// then idle once the finger lifts.
  void userScroll(
    WidgetTester tester, {
    required double delta,
    double pixels = 200,
    double maxScrollExtent = 400,
    Axis axis = Axis.vertical,
  }) {
    final BuildContext context = tester.element(find.byType(HomePage));
    final FixedScrollMetrics metrics = metricsFor(
      pixels: pixels,
      maxScrollExtent: maxScrollExtent,
      axis: axis,
    );
    UserScrollNotification(
      metrics: metrics,
      context: context,
      direction: delta > 0 ? ScrollDirection.reverse : ScrollDirection.forward,
    ).dispatch(context);
    ScrollUpdateNotification(
      metrics: metrics,
      context: context,
      scrollDelta: delta,
    ).dispatch(context);
    UserScrollNotification(
      metrics: metrics,
      context: context,
      direction: ScrollDirection.idle,
    ).dispatch(context);
  }

  /// How much of the bar's row is in its slot: 1 shown, 0 slid out of view.
  double barShown(WidgetTester tester) {
    final SlideTransition slide = tester.widget<SlideTransition>(
      find.descendant(
        of: find.byType(LiftBottomNav),
        matching: find.byType(SlideTransition),
      ),
    );
    return 1 - slide.position.value.dy;
  }

  /// The page comes to rest — after the finger lifts, or a fling lands.
  void scrollEnd(
    WidgetTester tester, {
    double pixels = 200,
    double maxScrollExtent = 400,
  }) {
    final BuildContext context = tester.element(find.byType(HomePage));
    ScrollEndNotification(
      metrics: metricsFor(pixels: pixels, maxScrollExtent: maxScrollExtent),
      context: context,
    ).dispatch(context);
  }

  /// `pumpAndSettle` never returns here — HomePage holds an indeterminate
  /// `CircularProgressIndicator` in this file's fixture state — so the bar's
  /// own 200ms animation is pumped out by hand.
  Future<void> settleBar(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// A drag as a real scrollable reports it: one update per frame, each
  /// moving the page by [step], from [from] for [frames] frames. Single
  /// updates hid a bug where the bar was asked to move again on every frame
  /// and, restarting each time, never got anywhere.
  Future<void> dragFrames(
    WidgetTester tester, {
    required double from,
    required double step,
    int frames = 30,
    double maxScrollExtent = 2000,
  }) async {
    final BuildContext context = tester.element(find.byType(HomePage));
    UserScrollNotification(
      metrics: metricsFor(pixels: from, maxScrollExtent: maxScrollExtent),
      context: context,
      direction: step > 0 ? ScrollDirection.reverse : ScrollDirection.forward,
    ).dispatch(context);
    double pixels = from;
    for (int i = 0; i < frames; i++) {
      pixels = (pixels + step).clamp(0, maxScrollExtent);
      ScrollUpdateNotification(
        metrics: metricsFor(pixels: pixels, maxScrollExtent: maxScrollExtent),
        context: context,
        scrollDelta: step,
      ).dispatch(context);
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  testWidgets('a tap across several pages does not enter the ones between', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    // Home (0) → Profile (4). `animateToPage` would scroll through Log,
    // History and Library, firing `onPageChanged` for each and running their
    // tab-entry loads, so a move this far jumps instead.
    await tester.tap(find.text('PROFILE'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    verifyNever(() => exerciseBloc.add(LoadExercisesEvent()));
    verifyNever(() => mealBloc.add(LoadMealsEvent()));
  });

  testWidgets('the bar hides on a downward scroll and returns on an upward '
      'one', (WidgetTester tester) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    userScroll(tester, delta: 40);
    await settleBar(tester);
    expect(barShown(tester), 0);

    userScroll(tester, delta: -40);
    await settleBar(tester);
    expect(barShown(tester), 1);
  });

  // The bar used to flip on every change of direction, so a finger that
  // wavered while reading flicked it in and out.
  testWidgets('a small wobble of the finger does not move the bar', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    userScroll(tester, delta: 10);
    userScroll(tester, delta: -8);
    userScroll(tester, delta: 12);
    await settleBar(tester);

    expect(barShown(tester), 1);
  });

  // The page used to grow and shrink with the bar: a layout of the whole page
  // on every frame of the animation, and near the end of a page the content
  // was pulled back under the finger. The bar floats over the page instead,
  // and the page runs under it.
  testWidgets('the page keeps its size while the bar hides', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    // The page fills its interface, bar area included.
    final Size shell = tester.getSize(find.byType(InterfaceShell));
    expect(tester.getSize(find.byType(HomePage)), shell);

    userScroll(tester, delta: 40);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(barShown(tester), inExclusiveRange(0, 1));
    expect(tester.getSize(find.byType(HomePage)), shell);

    await settleBar(tester);
    expect(barShown(tester), 0);
    expect(tester.getSize(find.byType(HomePage)), shell);
  });

  testWidgets('the pages are told how much room the bar takes', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    final double bar = tester.getSize(find.byType(LiftBottomNav)).height;
    expect(bar, LiftBottomNav.rowHeight);
    expect(
      MediaQuery.paddingOf(tester.element(find.byType(HomePage))).bottom,
      bar,
    );
  });

  testWidgets('a page with nothing to scroll cannot hide the bar', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    // Home is exactly viewport-tall and keeps `AlwaysScrollableScrollPhysics`
    // for pull-to-refresh, so its refresh drag reports a scroll on a page
    // with a zero scroll extent.
    userScroll(tester, delta: 100, maxScrollExtent: 0);
    await settleBar(tester);

    expect(barShown(tester), 1);
  });

  // The last rows sit in the room the page leaves for the bar; a bar that
  // left there would only come straight back once the page stopped.
  testWidgets('within a bar\'s height of the end the bar does not start to '
      'hide', (WidgetTester tester) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    // At 350 of the default 400, 50 is left below the screen.
    userScroll(tester, delta: 40, pixels: 350);
    await settleBar(tester);

    expect(barShown(tester), 1);
  });

  testWidgets('with more than a bar\'s height left the bar hides', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    // At 300 of 400, 100 is left: hiding no longer moves the page, so the
    // old margin of three bar heights is gone.
    userScroll(tester, delta: 40, pixels: 300);
    await settleBar(tester);

    expect(barShown(tester), 0);
  });

  // Seen in the phone's log: past the threshold the bar was asked to hide on
  // every frame of the drag, each ask restarted its animation, and it sat
  // part-way out — with the page creeping under it — until the finger
  // stopped.
  testWidgets('a long drag down hides the bar while the finger still moves', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    // 30 frames of 10 is under half a second, far from the end of the page.
    await dragFrames(tester, from: 100, step: 10);

    expect(barShown(tester), 0);
  });

  testWidgets('a page that comes to rest at its end brings the bar back', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    await dragFrames(tester, from: 100, step: 10);
    expect(barShown(tester), 0);

    // From 1700 of 2000 into the end: the finger is still down, so the bar
    // stays out of the way.
    await dragFrames(tester, from: 1700, step: 10);
    await settleBar(tester);
    expect(barShown(tester), 0);

    scrollEnd(tester, pixels: 2000, maxScrollExtent: 2000);
    await settleBar(tester);
    expect(barShown(tester), 1);
  });

  testWidgets('a page that comes to rest short of its end leaves the bar '
      'hidden', (WidgetTester tester) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    await dragFrames(tester, from: 100, step: 10);
    scrollEnd(tester, pixels: 400, maxScrollExtent: 2000);
    await settleBar(tester);

    expect(barShown(tester), 0);
  });

  // Seen on the phone: a flick reached the end of History while the bar was
  // still on its way out, the bar turned round half-way, and the slow frame
  // of the page landing came at the same moment — a stutter.
  testWidgets('a flick that lands at the end lets the bar finish leaving, '
      'then brings it back', (WidgetTester tester) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    userScroll(tester, delta: 40);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final double partWay = barShown(tester);
    expect(partWay, inExclusiveRange(0, 1));

    scrollEnd(tester, pixels: 400);
    await tester.pump(const Duration(milliseconds: 50));
    expect(barShown(tester), lessThan(partWay));

    await settleBar(tester);
    expect(barShown(tester), 0);
    await settleBar(tester);
    expect(barShown(tester), 1);
  });

  testWidgets('scrolling down again cancels the bar coming back', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    userScroll(tester, delta: 40);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    scrollEnd(tester, pixels: 400);
    userScroll(tester, delta: 40);

    await settleBar(tester);
    await settleBar(tester);
    expect(barShown(tester), 0);
  });

  testWidgets('a long drag up shows the bar while the finger still moves', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    await dragFrames(tester, from: 100, step: 10);
    expect(barShown(tester), 0);

    await dragFrames(tester, from: 1000, step: -10);

    expect(barShown(tester), 1);
  });

  testWidgets('reaching the top of the page brings the bar back', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    userScroll(tester, delta: 40);
    await settleBar(tester);

    userScroll(tester, delta: -5, pixels: 0);
    await settleBar(tester);

    expect(barShown(tester), 1);
  });

  testWidgets('a scroll the user did not make does not move the bar', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    final BuildContext context = tester.element(find.byType(HomePage));
    ScrollUpdateNotification(
      metrics: metricsFor(),
      context: context,
      scrollDelta: 200,
    ).dispatch(context);
    await settleBar(tester);

    expect(barShown(tester), 1);
  });

  // Collapsing rows, or picking a lighter day, can leave the page with
  // nothing to scroll the hidden bar back with.
  testWidgets('a hidden bar returns when the page has nothing left to scroll', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    userScroll(tester, delta: 40);
    await settleBar(tester);
    expect(barShown(tester), 0);

    final BuildContext page = tester.element(find.byType(HomePage));
    ScrollMetricsNotification(
      metrics: metricsFor(maxScrollExtent: 0),
      context: page,
    ).dispatch(page);
    await settleBar(tester);

    expect(barShown(tester), 1);
  });

  testWidgets('a short page that is not shown does not bring the bar back', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();
    // Visit Log so it is built and kept, then come back to Home.
    await tester.tap(find.text('LOG'));
    await tester.pump();
    await tester.tap(find.text('HOME'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    userScroll(tester, delta: 40);
    await settleBar(tester);
    expect(barShown(tester), 0);

    final BuildContext neighbour = tester.element(
      find.byType(LogPage, skipOffstage: false),
    );
    ScrollMetricsNotification(
      metrics: metricsFor(maxScrollExtent: 0),
      context: neighbour,
    ).dispatch(neighbour);
    await settleBar(tester);

    expect(barShown(tester), 0);
  });

  testWidgets('a horizontal swipe does not move the bar', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    userScroll(tester, delta: 100, axis: Axis.horizontal);
    await settleBar(tester);

    expect(barShown(tester), 1);
  });

  // A second finger tapping LOG while the first still drags History: the
  // History drag's later updates must not hide the bar over Log.
  testWidgets('a drag still running on the page left behind does not move '
      'the bar', (WidgetTester tester) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    final BuildContext context = tester.element(find.byType(HomePage));
    UserScrollNotification(
      metrics: metricsFor(),
      context: context,
      direction: ScrollDirection.reverse,
    ).dispatch(context);

    await tester.tap(find.text('LOG'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    ScrollUpdateNotification(
      metrics: metricsFor(),
      context: context,
      scrollDelta: 40,
    ).dispatch(context);
    await settleBar(tester);

    expect(barShown(tester), 1);
  });

  // Only the page on screen steers the bar: the page left behind can start a
  // fresh drag in either direction while a second finger is on the new one.
  testWidgets('scrolling on a page that is not shown does not move the bar', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();
    await tester.tap(find.text('LOG'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final BuildContext home = tester.element(
      find.byType(HomePage, skipOffstage: false),
    );
    UserScrollNotification(
      metrics: metricsFor(),
      context: home,
      direction: ScrollDirection.reverse,
    ).dispatch(home);
    ScrollUpdateNotification(
      metrics: metricsFor(),
      context: home,
      scrollDelta: 40,
    ).dispatch(home);
    await settleBar(tester);

    expect(barShown(tester), 1);
  });

  // Log docks its own action bar on the shell's bar; hiding the shell's bar
  // would leave that dock stranded above an empty strip.
  testWidgets('scrolling the Log page does not move the bar', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();
    await tester.tap(find.text('LOG'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final BuildContext content = tester.element(find.byType(LogExerciseTab));
    final FixedScrollMetrics metrics = metricsFor();
    UserScrollNotification(
      metrics: metrics,
      context: content,
      direction: ScrollDirection.reverse,
    ).dispatch(content);
    ScrollUpdateNotification(
      metrics: metrics,
      context: content,
      scrollDelta: 40,
    ).dispatch(content);
    await settleBar(tester);

    expect(barShown(tester), 1);
  });

  testWidgets('a page is built the first time it is opened', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(LogPage, skipOffstage: false), findsNothing);

    await tester.tap(find.text('LOG'));
    await tester.pump();
    expect(find.byType(LogPage), findsOneWidget);
  });

  testWidgets('a page keeps its state when the bar leaves it and comes back', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    await tester.tap(find.text('LIBRARY'));
    await tester.pump();
    final State<StatefulWidget> library = tester.state(
      find.byType(LibraryPage),
    );

    await tester.tap(find.text('HOME'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('LIBRARY'));
    await tester.pump();

    expect(tester.state(find.byType(LibraryPage)), same(library));
  });

  testWidgets('moving between pages leaves the pages already built alone', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    // Home → Log → History builds all three.
    for (final String label in <String>['LOG', 'HISTORY']) {
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }
    T page<T extends Widget>() =>
        tester.widget<T>(find.byType(T, skipOffstage: false));
    final HomePage home = page<HomePage>();
    final HistoryPage history = page<HistoryPage>();

    // History → Log. Handing Home or History a new widget here rebuilds
    // the whole page on every move, which costs a dropped frame or more.
    await tester.tap(find.text('LOG'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(
      tester.widget<LiftBottomNav>(find.byType(LiftBottomNav)).selectedIndex,
      1,
    );
    expect(page<HomePage>(), same(home));
    expect(page<HistoryPage>(), same(history));
  });

  // The Log tabs are kept alive, so after midnight they would show yesterday
  // until a sync; coming back to the tab catches up.
  testWidgets('coming back to Log asks the nutrition log to catch up to '
      'today', (WidgetTester tester) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    await tester.tap(find.text('LOG'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    verifyNever(() => nutritionLogBloc.add(const CatchUpToTodayEvent()));

    await tester.tap(find.text('HOME'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('LOG'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    verify(() => nutritionLogBloc.add(const CatchUpToTodayEvent())).called(1);
  });

  testWidgets('opening History eagerly loads exercise and meal library data', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    await tester.tap(find.text('HISTORY'));
    await tester.pump();

    verify(() => exerciseBloc.add(LoadExercisesEvent())).called(1);
    verify(() => mealBloc.add(LoadMealsEvent())).called(1);
  });

  testWidgets(
    're-entering Library re-dispatches LoadExercisesEvent when state is empty',
    (WidgetTester tester) async {
      // Start with non-initial (empty) state so the guard sees it.
      when(
        () => exerciseBloc.state,
      ).thenReturn(ExercisesLoaded(const <Exercise>[]));
      whenListen<ExerciseState>(
        exerciseBloc,
        const Stream<ExerciseState>.empty(),
        initialState: ExercisesLoaded(const <Exercise>[]),
      );
      when(() => mealBloc.state).thenReturn(MealsLoaded(const <Meal>[]));
      whenListen<MealState>(
        mealBloc,
        const Stream<MealState>.empty(),
        initialState: MealsLoaded(const <Meal>[]),
      );

      await tester.pumpWidget(buildSubject());
      await tester.pump();

      // First visit to Library.
      await tester.tap(find.text('LIBRARY'));
      await tester.pump();
      // Navigate away.
      await tester.tap(find.text('HOME'));
      await tester.pump();
      // Re-enter Library — state is still empty, so another dispatch expected.
      await tester.tap(find.text('LIBRARY'));
      await tester.pump();

      verify(() => exerciseBloc.add(LoadExercisesEvent())).called(2);
    },
  );

  testWidgets(
    're-entering Library does NOT re-dispatch when state is healthy',
    (WidgetTester tester) async {
      final exercise = Exercise(
        id: 'ex-1',
        name: 'Bench Press',
        muscleGroups: const <String>['chest'],
        createdAt: DateTime(2026),
      );
      when(() => exerciseBloc.state).thenReturn(ExercisesLoaded([exercise]));
      whenListen<ExerciseState>(
        exerciseBloc,
        const Stream<ExerciseState>.empty(),
        initialState: ExercisesLoaded([exercise]),
      );

      await tester.pumpWidget(buildSubject());
      await tester.pump();

      await tester.tap(find.text('LIBRARY'));
      await tester.pump();
      await tester.tap(find.text('HOME'));
      await tester.pump();
      await tester.tap(find.text('LIBRARY'));
      await tester.pump();

      // Healthy state: state-gate skips dispatch on every visit.
      verifyNever(() => exerciseBloc.add(LoadExercisesEvent()));
    },
  );

  testWidgets(
    're-entering Library does NOT re-dispatch when a non-list state carries '
    'exercises',
    (WidgetTester tester) async {
      final exercise = Exercise(
        id: 'ex-1',
        name: 'Bench Press',
        muscleGroups: const <String>['chest'],
        createdAt: DateTime(2026),
      );
      final ExerciseFactorsLoaded factorsLoaded = ExerciseFactorsLoaded(
        exerciseId: 'ex-1',
        factors: const <String, double>{'chest': 1.0},
        exercises: [exercise],
      );
      when(() => exerciseBloc.state).thenReturn(factorsLoaded);
      whenListen<ExerciseState>(
        exerciseBloc,
        const Stream<ExerciseState>.empty(),
        initialState: factorsLoaded,
      );

      await tester.pumpWidget(buildSubject());
      await tester.pump();

      await tester.tap(find.text('LIBRARY'));
      await tester.pump();
      await tester.tap(find.text('HOME'));
      await tester.pump();
      await tester.tap(find.text('LIBRARY'));
      await tester.pump();

      verifyNever(() => exerciseBloc.add(LoadExercisesEvent()));
    },
  );

  testWidgets(
    're-entering Library does NOT re-dispatch while a load is in flight',
    (WidgetTester tester) async {
      when(() => exerciseBloc.state).thenReturn(ExerciseLoading());
      whenListen<ExerciseState>(
        exerciseBloc,
        const Stream<ExerciseState>.empty(),
        initialState: ExerciseLoading(),
      );

      await tester.pumpWidget(buildSubject());
      await tester.pump();

      await tester.tap(find.text('LIBRARY'));
      await tester.pump();
      await tester.tap(find.text('HOME'));
      await tester.pump();
      await tester.tap(find.text('LIBRARY'));
      await tester.pump();

      verifyNever(() => exerciseBloc.add(LoadExercisesEvent()));
    },
  );

  testWidgets(
    're-entering Library re-dispatches LoadExercisesEvent when state is error',
    (WidgetTester tester) async {
      when(
        () => exerciseBloc.state,
      ).thenReturn(const ExerciseError('db error'));
      whenListen<ExerciseState>(
        exerciseBloc,
        const Stream<ExerciseState>.empty(),
        initialState: const ExerciseError('db error'),
      );

      await tester.pumpWidget(buildSubject());
      await tester.pump();

      await tester.tap(find.text('LIBRARY'));
      await tester.pump();
      await tester.tap(find.text('HOME'));
      await tester.pump();
      await tester.tap(find.text('LIBRARY'));
      await tester.pump();

      verify(() => exerciseBloc.add(LoadExercisesEvent())).called(2);
    },
  );

  group('two interfaces', () {
    Future<void> swipe(WidgetTester tester, double dx) async {
      await tester.fling(find.byType(PageView), Offset(dx, 0), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    int selectedTab(WidgetTester tester) =>
        tester.widget<LiftBottomNav>(find.byType(LiftBottomNav)).selectedIndex;

    testWidgets('swiping left opens the game on Play', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(buildSubject());
      await tester.pump();

      await swipe(tester, -400);

      expect(find.byType(PlayPage), findsOneWidget);
      expect(find.text('PLAY'), findsOneWidget);
      expect(find.text('HOME'), findsNothing);
    });

    testWidgets('swiping right returns to training on the page it was on', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(buildSubject());
      await tester.pump();
      await tester.tap(find.text('HISTORY'));
      await tester.pump();

      await swipe(tester, -400);
      await swipe(tester, 400);

      expect(find.byType(HistoryPage), findsOneWidget);
      expect(selectedTab(tester), 2);
    });

    testWidgets('the game remembers its page', (WidgetTester tester) async {
      await tester.pumpWidget(buildSubject());
      await tester.pump();

      await swipe(tester, -400);
      await tester.tap(find.text('CAREER'));
      await tester.pump();
      await swipe(tester, 400);
      await swipe(tester, -400);

      expect(find.byType(CareerPage), findsOneWidget);
      expect(selectedTab(tester), 3);
    });

    testWidgets('tapping GAME and TRAINING at the top switches interface', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(buildSubject());
      await tester.pump();

      await tester.tap(find.text('GAME'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(PlayPage), findsOneWidget);

      await tester.tap(find.text('TRAINING'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(HomePage), findsOneWidget);
    });

    testWidgets('back on the game returns to training', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(buildSubject());
      await tester.pump();
      await swipe(tester, -400);

      final bool handled = await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(handled, isTrue);
      expect(find.byType(HomePage), findsOneWidget);
      expect(find.byType(BottomNavigation), findsOneWidget);
    });

    testWidgets('back on training is left to the app', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(buildSubject());
      await tester.pump();

      final PopScope<Object?> scope = tester.widget<PopScope<Object?>>(
        find.descendant(
          of: find.byType(BottomNavigation),
          matching: find.byType(PopScope<Object?>),
        ),
      );
      expect(scope.canPop, isTrue);
    });

    // A field left focused on the side swiped away kept the keyboard up and
    // took the typing; each keystroke then scrolled the interfaces part-way
    // to bring its hidden caret into view.
    testWidgets('switching interface lets go of the keyboard', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(buildSubject());
      await tester.pump();
      await swipe(tester, -400);
      await tester.tap(find.text('CAREER'));
      await tester.pump();
      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(tester.testTextInput.isVisible, isTrue);

      await tester.tap(find.text('TRAINING'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(tester.testTextInput.isVisible, isFalse);
      expect(
        tester.binding.focusManager.primaryFocus?.context?.widget,
        isNot(isA<EditableText>()),
      );
    });

    testWidgets('changing page from the bar lets go of the keyboard', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(buildSubject());
      await tester.pump();
      await swipe(tester, -400);
      await tester.tap(find.text('CAREER'));
      await tester.pump();
      await tester.tap(find.byType(TextField));
      await tester.pump();

      await tester.tap(find.text('PLAY'));
      await tester.pump();

      expect(tester.testTextInput.isVisible, isFalse);
    });

    // Both interfaces' Scaffolds used to share the app's messenger, so a
    // game page's "Coming soon" also showed over Home.
    testWidgets('a game message does not show on training', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(buildSubject());
      await tester.pump();
      await swipe(tester, -400);
      await tester.tap(find.text('SOLO MATCH'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 750));
      expect(find.text('Coming soon'), findsOneWidget);

      await tester.tap(find.text('TRAINING'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.byType(HomePage), findsOneWidget);
      expect(find.text('Coming soon'), findsNothing);
    });

    testWidgets('a loadout pick survives a trip to training', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(buildSubject());
      await tester.pump();
      await swipe(tester, -400);
      await tester.tap(find.text('LOADOUT'));
      await tester.pump();
      await tester.tap(find.text('Mike Mentzer'));
      await tester.pump();

      await swipe(tester, 400);
      await swipe(tester, -400);

      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('loadout-Mike Mentzer')),
          matching: find.byIcon(Icons.check),
        ),
        findsOneWidget,
      );
    });

    // Each interface has its own bar: hiding one must not hide the other.
    testWidgets('scrolling a game page hides only the game bar', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(buildSubject());
      await tester.pump();
      await swipe(tester, -400);

      final BuildContext play = tester.element(find.byType(PlayPage));
      final FixedScrollMetrics metrics = metricsFor();
      UserScrollNotification(
        metrics: metrics,
        context: play,
        direction: ScrollDirection.reverse,
      ).dispatch(play);
      ScrollUpdateNotification(
        metrics: metrics,
        context: play,
        scrollDelta: 40,
      ).dispatch(play);
      await settleBar(tester);
      expect(barShown(tester), 0);

      await swipe(tester, 400);
      expect(barShown(tester), 1);
    });
  });

  group('body weight gate', () {
    Future<void> openGame(WidgetTester tester) async {
      await tester.pumpWidget(buildSubject());
      await tester.pump();
      await tester.fling(find.byType(PageView), const Offset(-400, 0), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('asks for the weight instead of showing the game pages', (
      WidgetTester tester,
    ) async {
      stubBodyWeight(const BodyWeightState(status: BodyWeightStatus.needed));

      await openGame(tester);

      expect(find.byType(BodyWeightGatePage), findsOneWidget);
      expect(find.byType(PlayPage), findsNothing);
      expect(find.text('LOADOUT'), findsNothing);
    });

    testWidgets('shows a spinner while the weight is being checked', (
      WidgetTester tester,
    ) async {
      stubBodyWeight(const BodyWeightState());

      await openGame(tester);

      expect(find.byType(BodyWeightGatePage), findsNothing);
      expect(find.byType(PlayPage), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsWidgets);
    });

    testWidgets('training stays a swipe away', (WidgetTester tester) async {
      stubBodyWeight(const BodyWeightState(status: BodyWeightStatus.needed));
      await openGame(tester);

      await tester.fling(find.byType(PageView), const Offset(400, 0), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('HOME'), findsOneWidget);
      expect(find.byType(HomePage), findsOneWidget);
    });

    testWidgets('a saved weight opens the game pages', (
      WidgetTester tester,
    ) async {
      final StreamController<BodyWeightState> states =
          StreamController<BodyWeightState>();
      addTearDown(states.close);
      const BodyWeightState needed = BodyWeightState(
        status: BodyWeightStatus.needed,
      );
      when(() => bodyWeightCubit.state).thenReturn(needed);
      whenListen<BodyWeightState>(
        bodyWeightCubit,
        states.stream,
        initialState: needed,
      );
      await openGame(tester);

      final BodyWeightState ready = BodyWeightState(
        status: BodyWeightStatus.ready,
        weight: BodyWeight(weightKg: 80, weighedAt: DateTime(2026, 12, 19)),
      );
      when(() => bodyWeightCubit.state).thenReturn(ready);
      states.add(ready);
      await tester.pump();

      expect(find.byType(BodyWeightGatePage), findsNothing);
      expect(find.byType(PlayPage), findsOneWidget);
    });

    testWidgets('opening Career re-reads the PRs', (WidgetTester tester) async {
      await openGame(tester);

      await tester.tap(find.text('CAREER'));
      await tester.pump();

      verify(() => careerCubit.reloadRecords()).called(1);
    });

    Future<void> swipeTo(WidgetTester tester, double dx) async {
      await tester.fling(find.byType(PageView), Offset(dx, 0), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('coming back to an open Career re-reads the PRs', (
      WidgetTester tester,
    ) async {
      await openGame(tester);
      await tester.tap(find.text('CAREER'));
      await tester.pump();
      clearInteractions(careerCubit);

      await swipeTo(tester, 400);
      await tester.fling(find.byType(PageView), const Offset(-400, 0), 1000);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      // Still moving: the read waits for the swipe to settle.
      verifyNever(() => careerCubit.reloadRecords());
      await tester.pump(const Duration(seconds: 1));

      expect(find.byType(CareerPage), findsOneWidget);
      verify(() => careerCubit.reloadRecords()).called(1);
    });

    testWidgets('after the gate reopens the pages at Play, coming back '
        'leaves the PRs alone', (WidgetTester tester) async {
      final StreamController<BodyWeightState> states =
          StreamController<BodyWeightState>();
      addTearDown(states.close);
      final BodyWeightState ready = BodyWeightState(
        status: BodyWeightStatus.ready,
        weight: BodyWeight(weightKg: 80, weighedAt: DateTime(2026, 12, 18)),
      );
      when(() => bodyWeightCubit.state).thenReturn(ready);
      whenListen<BodyWeightState>(
        bodyWeightCubit,
        states.stream,
        initialState: ready,
      );
      await openGame(tester);
      await tester.tap(find.text('CAREER'));
      await tester.pump();

      final BodyWeightState needed = ready.copyWith(
        status: BodyWeightStatus.needed,
      );
      when(() => bodyWeightCubit.state).thenReturn(needed);
      states.add(needed);
      await tester.pump();
      when(() => bodyWeightCubit.state).thenReturn(ready);
      states.add(ready);
      await tester.pump();
      expect(find.byType(PlayPage), findsOneWidget);
      clearInteractions(careerCubit);

      await swipeTo(tester, 400);
      await swipeTo(tester, -400);

      verifyNever(() => careerCubit.reloadRecords());
    });

    testWidgets('coming back to another Game page leaves the PRs alone', (
      WidgetTester tester,
    ) async {
      await openGame(tester);

      await swipeTo(tester, 400);
      await swipeTo(tester, -400);

      expect(find.byType(PlayPage), findsOneWidget);
      verifyNever(() => careerCubit.reloadRecords());
    });
  });

  group('the figure is refreshed if stale', () {
    void verifyAsked(int times) => times == 0
        ? verifyNever(() => muscleVisualBloc.add(const RefreshIfStaleEvent()))
        : verify(
            () => muscleVisualBloc.add(const RefreshIfStaleEvent()),
          ).called(times);

    Future<void> swipeTo(WidgetTester tester, double dx) async {
      await tester.fling(find.byType(PageView), Offset(dx, 0), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    Future<void> leaveAndReopenApp(WidgetTester tester) async {
      for (final AppLifecycleState state in <AppLifecycleState>[
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
    }

    testWidgets('when Home is opened from the bar', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(buildSubject());
      await tester.pump();
      await tester.tap(find.text('HISTORY'));
      await tester.pump();
      verifyAsked(0);

      await tester.tap(find.text('HOME'));
      await tester.pump();

      verifyAsked(1);
    });

    testWidgets('when the app comes back on Home', (WidgetTester tester) async {
      await tester.pumpWidget(buildSubject());
      await tester.pump();

      await leaveAndReopenApp(tester);

      verifyAsked(1);
    });

    testWidgets('not when the app comes back on another page', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(buildSubject());
      await tester.pump();
      await tester.tap(find.text('HISTORY'));
      await tester.pump();

      await leaveAndReopenApp(tester);

      verifyAsked(0);
    });

    testWidgets('when a swipe back from the Game settles on Home', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(buildSubject());
      await tester.pump();
      await swipeTo(tester, -400);
      await leaveAndReopenApp(tester);
      verifyAsked(0);

      await tester.fling(find.byType(PageView), const Offset(400, 0), 1000);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      // Still moving: the reload waits for the swipe to settle.
      verifyAsked(0);
      await tester.pump(const Duration(seconds: 1));

      verifyAsked(1);
    });
  });

  group('body weight gate with the real weight check', () {
    final DateTime start = DateTime.utc(2026, 12, 19, 10);
    late FakeClock clock;
    late MockAppSessionRepository sessions;
    late MockBodyWeightRepository weights;
    late BodyWeightCubit cubit;

    BodyWeight weighedDaysAgo(int days) => BodyWeight(
      weightKg: 82,
      weighedAt: start.subtract(Duration(days: days)),
    );

    setUp(() {
      clock = FakeClock(start);
      weights = MockBodyWeightRepository();
      sessions = MockAppSessionRepository();
      when(() => sessions.getCurrentSession()).thenAnswer(
        (_) async => const Right(
          AppSession(
            user: AppUser(id: 'user-1', email: 'a@b.c'),
          ),
        ),
      );
      cubit = BodyWeightCubit(
        sessionRepository: sessions,
        repository: weights,
        clock: clock,
      );
    });

    tearDown(() => cubit.close());

    void phoneHas(BodyWeight? weight, {BodyWeight? server}) {
      when(
        () => weights.getCached('user-1'),
      ).thenAnswer((_) async => Right(weight));
      when(() => weights.fetch('user-1')).thenAnswer(
        (_) async => server == null
            ? const Left(NetworkSyncFailure('offline'))
            : Right(server),
      );
    }

    Future<void> openGame(WidgetTester tester) async {
      await tester.pumpWidget(buildSubject(bodyWeight: cubit));
      await tester.pump();
      await tester.fling(find.byType(PageView), const Offset(-400, 0), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    Future<void> swipeTo(WidgetTester tester, double dx) async {
      await tester.fling(find.byType(PageView), Offset(dx, 0), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('a weight over 60 days old shows the form, offline too', (
      WidgetTester tester,
    ) async {
      phoneHas(weighedDaysAgo(61));
      await cubit.load();

      await openGame(tester);

      expect(find.byType(BodyWeightGatePage), findsOneWidget);
      expect(find.byType(PlayPage), findsNothing);
    });

    testWidgets('a weight from the last 60 days opens the Game pages', (
      WidgetTester tester,
    ) async {
      phoneHas(weighedDaysAgo(60), server: weighedDaysAgo(60));
      await cubit.load();

      await openGame(tester);

      expect(find.byType(PlayPage), findsOneWidget);
    });

    testWidgets('a weight that ages past 60 days with the app open closes '
        'the Game pages on the way back to them', (WidgetTester tester) async {
      phoneHas(weighedDaysAgo(59), server: weighedDaysAgo(59));
      await cubit.load();
      await openGame(tester);
      expect(find.byType(PlayPage), findsOneWidget);

      await swipeTo(tester, 400);
      clock.advance(const Duration(days: 2));
      await swipeTo(tester, -400);

      expect(find.byType(BodyWeightGatePage), findsOneWidget);
      expect(find.byType(PlayPage), findsNothing);
    });

    testWidgets('reopening the app on the Game side checks the age again', (
      WidgetTester tester,
    ) async {
      phoneHas(weighedDaysAgo(59), server: weighedDaysAgo(59));
      await cubit.load();
      await openGame(tester);
      expect(find.byType(PlayPage), findsOneWidget);

      for (final AppLifecycleState state in <AppLifecycleState>[
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      clock.advance(const Duration(days: 2));
      for (final AppLifecycleState state in <AppLifecycleState>[
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();

      expect(find.byType(BodyWeightGatePage), findsOneWidget);
    });
  });
}
