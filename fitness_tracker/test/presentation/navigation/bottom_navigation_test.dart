import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:fitness_tracker/domain/entities/app_session.dart';
import 'package:fitness_tracker/domain/entities/app_user.dart';
import 'package:fitness_tracker/domain/entities/exercise.dart';
import 'package:fitness_tracker/domain/entities/meal.dart';
import 'package:fitness_tracker/features/history/history.dart';
import 'package:fitness_tracker/features/home/home.dart';
import 'package:fitness_tracker/features/library/application/exercise_bloc.dart';
import 'package:fitness_tracker/features/library/application/meal_bloc.dart';
import 'package:fitness_tracker/features/log/log.dart';
import 'package:fitness_tracker/features/profile/application/profile_cubit.dart';
import 'package:fitness_tracker/features/settings/application/app_settings_cubit.dart';
import 'package:fitness_tracker/features/settings/presentation/settings_scope.dart';
import 'package:fitness_tracker/presentation/navigation/bottom_navigation.dart';
import 'package:fitness_tracker/presentation/navigation/lift_bottom_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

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

  Widget buildSubject() {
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

  testWidgets('swiping left moves to the next page and loads its data', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    // Home → Log. The swipe is the primary way between the five pages, so it
    // has to run the same tab-entry loads the bar's own taps do.
    await tester.fling(find.byType(PageView), const Offset(-400, 0), 1000);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    verify(() => exerciseBloc.add(LoadExercisesEvent())).called(1);
    verify(() => mealBloc.add(LoadMealsEvent())).called(1);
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
    final BuildContext context = tester.element(find.byType(PageView));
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

  /// The slot the bar's row sits in. The test surface has no system inset,
  /// so the whole bar is the slot — see `LiftBottomNav.visibility`.
  double barHeight(WidgetTester tester) =>
      tester.getSize(find.byType(LiftBottomNav)).height;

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
    final BuildContext context = tester.element(find.byType(PageView));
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

    final double shown = barHeight(tester);
    expect(shown, greaterThan(0));

    userScroll(tester, delta: 40);
    await settleBar(tester);
    expect(barHeight(tester), 0);

    userScroll(tester, delta: -40);
    await settleBar(tester);
    expect(barHeight(tester), shown);
  });

  // The bar used to flip on every change of direction, so a finger that
  // wavered while reading flicked it in and out.
  testWidgets('a small wobble of the finger does not move the bar', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    final double shown = barHeight(tester);

    userScroll(tester, delta: 10);
    userScroll(tester, delta: -8);
    userScroll(tester, delta: 12);
    await settleBar(tester);

    expect(barHeight(tester), shown);
  });

  // A bar that slid out of a slot which only collapsed at the end left an
  // empty strip under the page while it moved, then filled it in one frame,
  // and on the way back cut the page's bottom off in one frame. The page
  // follows the bar instead.
  testWidgets('the page grows with the bar as it hides, not in one jump', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    final double pageHeight = tester.getSize(find.byType(PageView)).height;
    final double shown = barHeight(tester);

    userScroll(tester, delta: 40);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final double midway = tester.getSize(find.byType(PageView)).height;
    expect(midway, greaterThan(pageHeight));
    expect(midway, lessThan(pageHeight + shown));

    await settleBar(tester);
    expect(tester.getSize(find.byType(PageView)).height, pageHeight + shown);
  });

  testWidgets('a page with nothing to scroll cannot hide the bar', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    final double shown = barHeight(tester);

    // Home is exactly viewport-tall and keeps `AlwaysScrollableScrollPhysics`
    // for pull-to-refresh, so its refresh drag reports a scroll on a page
    // with a zero scroll extent.
    userScroll(tester, delta: 100, maxScrollExtent: 0);
    await settleBar(tester);

    expect(barHeight(tester), shown);
  });

  // Hiding would hand the page the bar's height, make everything fit, snap
  // it back to the top and leave nothing to scroll the bar back with.
  testWidgets('a page that would fit without the bar keeps it', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    final double shown = barHeight(tester);

    userScroll(
      tester,
      delta: 30,
      pixels: 30,
      maxScrollExtent: LiftBottomNav.rowHeight,
    );
    await settleBar(tester);

    expect(barHeight(tester), shown);
  });

  // Seen on the phone at the bottom of a long History day: hiding there
  // handed the page more height than it had content left for, so the page
  // was pulled back down against the finger still pushing it up.
  testWidgets('near the end of a page the bar stays', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    final double shown = barHeight(tester);

    // At 300 of the default 400, 100 is left below the screen: less than the
    // bar's height twice over.
    userScroll(tester, delta: 40, pixels: 300);
    await settleBar(tester);

    expect(barHeight(tester), shown);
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

    expect(barHeight(tester), 0);
  });

  // A fast flick reached the end of the page while the bar was still on its
  // way out; the height it handed over had nothing left to fill, so the page
  // was pulled back under the finger. Near the end the bar comes back, which
  // only ever takes height away.
  testWidgets('scrolling into the end of a page brings the bar back', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    final double shown = barHeight(tester);
    await dragFrames(tester, from: 100, step: 10);
    expect(barHeight(tester), 0);

    // From 1700 of 2000 to the end, the last frames inside the end room.
    await dragFrames(tester, from: 1700, step: 10);
    await settleBar(tester);

    expect(barHeight(tester), shown);
  });

  testWidgets('a long drag up shows the bar while the finger still moves', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    final double shown = barHeight(tester);
    await dragFrames(tester, from: 100, step: 10);
    expect(barHeight(tester), 0);

    await dragFrames(tester, from: 1000, step: -10);

    expect(barHeight(tester), shown);
  });

  testWidgets('reaching the top of the page brings the bar back', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    final double shown = barHeight(tester);
    userScroll(tester, delta: 40);
    await settleBar(tester);

    userScroll(tester, delta: -5, pixels: 0);
    await settleBar(tester);

    expect(barHeight(tester), shown);
  });

  testWidgets('a scroll the user did not make does not move the bar', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    final double shown = barHeight(tester);
    final BuildContext context = tester.element(find.byType(PageView));
    ScrollUpdateNotification(
      metrics: metricsFor(),
      context: context,
      scrollDelta: 200,
    ).dispatch(context);
    await settleBar(tester);

    expect(barHeight(tester), shown);
  });

  // Collapsing rows, or picking a lighter day, can leave the page with
  // nothing to scroll the hidden bar back with.
  testWidgets('a hidden bar returns when the page has nothing left to scroll', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    final double shown = barHeight(tester);
    userScroll(tester, delta: 40);
    await settleBar(tester);
    expect(barHeight(tester), 0);

    final BuildContext page = tester.element(find.byType(HomePage));
    ScrollMetricsNotification(
      metrics: metricsFor(maxScrollExtent: 0),
      context: page,
    ).dispatch(page);
    await settleBar(tester);

    expect(barHeight(tester), shown);
  });

  testWidgets(
    'a short page beside the active one does not bring the bar back',
    (WidgetTester tester) async {
      await tester.pumpWidget(buildSubject());
      await tester.pump();
      // Let the neighbours build, as they do while a page sits still.
      await tester.pump(const Duration(seconds: 1));

      userScroll(tester, delta: 40);
      await settleBar(tester);
      expect(barHeight(tester), 0);

      final BuildContext neighbour = tester.element(
        find.byType(LogPage, skipOffstage: false),
      );
      ScrollMetricsNotification(
        metrics: metricsFor(maxScrollExtent: 0),
        context: neighbour,
      ).dispatch(neighbour);
      await settleBar(tester);

      expect(barHeight(tester), 0);
    },
  );

  testWidgets('a horizontal swipe does not move the bar', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    final double shown = barHeight(tester);

    userScroll(tester, delta: 100, axis: Axis.horizontal);
    await settleBar(tester);

    expect(barHeight(tester), shown);
  });

  testWidgets('the pages either side are built while the page sits still', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();
    expect(find.byType(LogPage, skipOffstage: false), findsNothing);

    // Built off screen before the swipe that reveals it, so the swipe
    // doesn't pay for building it.
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(LogPage, skipOffstage: false), findsOneWidget);

    await tester.tap(find.text('LOG'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(HistoryPage, skipOffstage: false), findsOneWidget);
  });

  testWidgets('moving between pages leaves the pages already built alone', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await tester.pump();

    // Home → Log → History builds all three.
    for (int i = 0; i < 2; i++) {
      await tester.fling(find.byType(PageView), const Offset(-400, 0), 1000);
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
}
