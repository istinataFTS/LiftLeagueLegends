import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:fitness_tracker/app/app.dart';
import 'package:fitness_tracker/core/session/session_sync_service.dart';
import 'package:fitness_tracker/domain/entities/exercise.dart';
import 'package:fitness_tracker/domain/entities/nutrition_log.dart';
import 'package:fitness_tracker/domain/entities/workout_set.dart';
import 'package:fitness_tracker/features/history/history.dart';
import 'package:fitness_tracker/features/history/presentation/widgets/history_calendar_widget.dart';
import 'package:fitness_tracker/features/history/presentation/widgets/history_day_content.dart';
import 'package:fitness_tracker/domain/entities/app_settings.dart';
import 'package:fitness_tracker/features/library/application/exercise_bloc.dart';
import 'package:fitness_tracker/injection/injection_container.dart' as di;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockHistoryBloc extends MockBloc<HistoryEvent, HistoryState>
    implements HistoryBloc {}

class MockExerciseBloc extends MockBloc<ExerciseEvent, ExerciseState>
    implements ExerciseBloc {}

class FakeHistoryEvent extends Fake implements HistoryEvent {}

class FakeHistoryState extends Fake implements HistoryState {}

class FakeExerciseEvent extends Fake implements ExerciseEvent {}

class FakeExerciseState extends Fake implements ExerciseState {}

class MockSessionSyncService extends Mock implements SessionSyncService {}

void main() {
  late MockHistoryBloc historyBloc;
  late MockExerciseBloc exerciseBloc;
  late MockSessionSyncService sessionSyncService;

  final DateTime januaryMonth = DateTime(2024, 1, 1);
  final DateTime selectedDate = DateTime(2024, 1, 15);

  final Exercise benchPress = Exercise(
    id: 'exercise-1',
    name: 'Bench Press',
    muscleGroups: const <String>['chest'],
    createdAt: DateTime(2024, 1, 1),
  );

  final WorkoutSet workoutSet = WorkoutSet(
    id: 'set-1',
    exerciseId: 'exercise-1',
    reps: 10,
    weight: 80,
    date: selectedDate,
    createdAt: selectedDate.add(const Duration(hours: 1)),
  );

  final NutritionLog nutritionLog = NutritionLog(
    id: 'log-1',
    mealName: 'Chicken Bowl',
    proteinGrams: 40,
    carbsGrams: 55,
    fatGrams: 12,
    calories: 488,
    loggedAt: selectedDate,
    createdAt: selectedDate.add(const Duration(minutes: 20)),
  );

  setUpAll(() {
    registerFallbackValue(FakeHistoryEvent());
    registerFallbackValue(FakeHistoryState());
    registerFallbackValue(FakeExerciseEvent());
    registerFallbackValue(FakeExerciseState());
  });

  setUp(() {
    historyBloc = MockHistoryBloc();
    exerciseBloc = MockExerciseBloc();

    when(
      () => historyBloc.effects,
    ).thenAnswer((_) => const Stream<HistoryUiEffect>.empty());
    when(() => historyBloc.add(any())).thenReturn(null);
    when(() => exerciseBloc.add(any())).thenReturn(null);

    when(
      () => exerciseBloc.state,
    ).thenReturn(ExercisesLoaded(<Exercise>[benchPress]));
    whenListen(
      exerciseBloc,
      const Stream<ExerciseState>.empty(),
      initialState: ExercisesLoaded(<Exercise>[benchPress]),
    );
  });

  setUp(() async {
    sessionSyncService = MockSessionSyncService();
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

  Widget buildSubject(HistoryState historyState, {double barRoom = 0}) {
    when(() => historyBloc.state).thenReturn(historyState);
    whenListen(
      historyBloc,
      const Stream<HistoryState>.empty(),
      initialState: historyState,
    );

    return AppShell(
      home: MultiBlocProvider(
        providers: <BlocProvider<dynamic>>[
          BlocProvider<HistoryBloc>.value(value: historyBloc),
          BlocProvider<ExerciseBloc>.value(value: exerciseBloc),
        ],
        child: Builder(
          builder: (BuildContext context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(padding: EdgeInsets.only(bottom: barRoom)),
            child: const HistoryPage(settings: AppSettings.defaults()),
          ),
        ),
      ),
    );
  }

  group('HistoryPage', () {
    testWidgets('shows loading state', (tester) async {
      await tester.pumpWidget(buildSubject(const HistoryLoading()));

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('shows loaded state', (tester) async {
      final HistoryLoaded state = HistoryLoaded(
        currentMonth: januaryMonth,
        monthSets: <DateTime, List<WorkoutSet>>{
          selectedDate: <WorkoutSet>[workoutSet],
        },
        monthNutritionLogs: <DateTime, List<NutritionLog>>{
          selectedDate: <NutritionLog>[nutritionLog],
        },
        selectedDate: selectedDate,
        selectedDateSets: <WorkoutSet>[workoutSet],
        selectedDateNutritionLogs: <NutritionLog>[nutritionLog],
      );

      await tester.pumpWidget(buildSubject(state));
      await tester.pumpAndSettle();

      expect(find.text('History'), findsOneWidget);
      expect(find.text('Workout history'), findsOneWidget);
      expect(find.text('Nutrition history'), findsOneWidget);
      expect(find.text('Bench Press'), findsOneWidget);
      expect(find.text('Chicken Bowl'), findsOneWidget);
    });

    // The shell's bottom bar floats over the page, and the Scaffold hands
    // its height down as bottom padding.
    testWidgets('the end of the day sits above the bottom bar', (tester) async {
      const double barRoom = 100;
      tester.view.physicalSize = const Size(1080, 1200);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final HistoryLoaded state = HistoryLoaded(
        currentMonth: januaryMonth,
        monthSets: <DateTime, List<WorkoutSet>>{
          selectedDate: <WorkoutSet>[workoutSet],
        },
        monthNutritionLogs: <DateTime, List<NutritionLog>>{
          selectedDate: <NutritionLog>[nutritionLog],
        },
        selectedDate: selectedDate,
        selectedDateSets: <WorkoutSet>[workoutSet],
        selectedDateNutritionLogs: <NutritionLog>[nutritionLog],
      );

      await tester.pumpWidget(buildSubject(state, barRoom: barRoom));
      await tester.pumpAndSettle();

      final ScrollPosition position = tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byType(SingleChildScrollView),
              matching: find.byType(Scrollable),
            ),
          )
          .position;
      expect(position.maxScrollExtent, greaterThan(0));
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();

      expect(
        tester.getBottomLeft(find.byType(HistoryDayContent)).dy,
        400 - barRoom,
      );
    });

    testWidgets('shows error state and retry action dispatches load event', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildSubject(const HistoryError('Something went wrong')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      reset(historyBloc);
      when(
        () => historyBloc.effects,
      ).thenAnswer((_) => const Stream<HistoryUiEffect>.empty());
      when(() => historyBloc.add(any())).thenReturn(null);
      when(
        () => historyBloc.state,
      ).thenReturn(const HistoryError('Something went wrong'));

      await tester.tap(find.text('Retry'));
      await tester.pump();

      verify(
        () => historyBloc.add(any(that: isA<LoadMonthSetsEvent>())),
      ).called(1);
    });

    testWidgets('tapping a calendar date dispatches SelectDateEvent', (
      tester,
    ) async {
      final HistoryLoaded state = HistoryLoaded(
        currentMonth: januaryMonth,
        monthSets: <DateTime, List<WorkoutSet>>{
          selectedDate: <WorkoutSet>[workoutSet],
        },
        monthNutritionLogs: const <DateTime, List<NutritionLog>>{},
        selectedDate: null,
        selectedDateSets: const <WorkoutSet>[],
        selectedDateNutritionLogs: const <NutritionLog>[],
      );

      await tester.pumpWidget(buildSubject(state));
      await tester.pumpAndSettle();

      await tester.tap(find.text('15'));
      await tester.pump();

      verify(
        () => historyBloc.add(SelectDateEvent(DateTime(2024, 1, 15))),
      ).called(1);
    });

    testWidgets('the month header carries a chevron on each side', (
      tester,
    ) async {
      final HistoryLoaded state = HistoryLoaded(
        currentMonth: januaryMonth,
        monthSets: const <DateTime, List<WorkoutSet>>{},
        monthNutritionLogs: const <DateTime, List<NutritionLog>>{},
      );

      await tester.pumpWidget(buildSubject(state));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.chevron_left), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
      expect(find.text('JANUARY 2024'), findsOneWidget);
    });

    testWidgets('tapping the left chevron dispatches NavigateToMonthEvent', (
      tester,
    ) async {
      final HistoryLoaded state = HistoryLoaded(
        currentMonth: januaryMonth,
        monthSets: const <DateTime, List<WorkoutSet>>{},
        monthNutritionLogs: const <DateTime, List<NutritionLog>>{},
      );

      await tester.pumpWidget(buildSubject(state));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('calendar-previous-month')),
      );
      await tester.pump();

      verify(
        () => historyBloc.add(NavigateToMonthEvent(DateTime(2023, 12, 1))),
      ).called(1);
    });

    testWidgets('the next chevron is disabled on the current month', (
      tester,
    ) async {
      final DateTime now = DateTime.now();
      final HistoryLoaded state = HistoryLoaded(
        currentMonth: DateTime(now.year, now.month, 1),
        monthSets: const <DateTime, List<WorkoutSet>>{},
        monthNutritionLogs: const <DateTime, List<NutritionLog>>{},
      );

      await tester.pumpWidget(buildSubject(state));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('calendar-next-month')),
      );
      await tester.pumpAndSettle();

      verifyNever(
        () => historyBloc.add(any(that: isA<NavigateToMonthEvent>())),
      );
    });

    testWidgets('swiping right dispatches NavigateToMonthEvent', (
      tester,
    ) async {
      final HistoryLoaded state = HistoryLoaded(
        currentMonth: januaryMonth,
        monthSets: const <DateTime, List<WorkoutSet>>{},
        monthNutritionLogs: const <DateTime, List<NutritionLog>>{},
      );

      await tester.pumpWidget(buildSubject(state));
      await tester.pumpAndSettle();

      // The chevrons are the visible path; the swipe is kept as a second one.
      // Fling right, hard enough to clear `swipeThreshold`.
      await tester.fling(
        find.byType(HistoryCalendarWidget),
        const Offset(300, 0),
        1200,
      );
      await tester.pump();

      verify(
        () => historyBloc.add(NavigateToMonthEvent(DateTime(2023, 12, 1))),
      ).called(1);
    });

    testWidgets('swiping to a future month is blocked', (tester) async {
      final DateTime now = DateTime.now();
      final DateTime currentMonth = DateTime(now.year, now.month, 1);

      final HistoryLoaded state = HistoryLoaded(
        currentMonth: currentMonth,
        monthSets: const <DateTime, List<WorkoutSet>>{},
        monthNutritionLogs: const <DateTime, List<NutritionLog>>{},
      );

      await tester.pumpWidget(buildSubject(state));
      await tester.pumpAndSettle();

      await tester.fling(
        find.byType(HistoryCalendarWidget),
        const Offset(-300, 0),
        1200,
      );
      await tester.pumpAndSettle();

      expect(find.text('Cannot view future months'), findsOneWidget);

      verifyNever(
        () => historyBloc.add(
          NavigateToMonthEvent(DateTime(now.year, now.month + 1, 1)),
        ),
      );
    });

    testWidgets('re-tapping the selected day clears the selection', (
      tester,
    ) async {
      final HistoryLoaded state = HistoryLoaded(
        currentMonth: januaryMonth,
        monthSets: <DateTime, List<WorkoutSet>>{
          selectedDate: <WorkoutSet>[workoutSet],
        },
        monthNutritionLogs: const <DateTime, List<NutritionLog>>{},
        selectedDate: selectedDate,
        selectedDateSets: <WorkoutSet>[workoutSet],
        selectedDateNutritionLogs: const <NutritionLog>[],
      );

      await tester.pumpWidget(buildSubject(state));
      await tester.pumpAndSettle();

      await tester.tap(find.text('15'));
      await tester.pump();

      verify(() => historyBloc.add(const ClearDateSelectionEvent())).called(1);
    });

    testWidgets('pull to refresh syncs with the server before reloading', (
      tester,
    ) async {
      final HistoryLoaded state = HistoryLoaded(
        currentMonth: januaryMonth,
        monthSets: const <DateTime, List<WorkoutSet>>{},
        monthNutritionLogs: const <DateTime, List<NutritionLog>>{},
      );
      final Completer<SessionSyncActionResult> sync =
          Completer<SessionSyncActionResult>();
      when(
        () => sessionSyncService.runManualRefresh(),
      ).thenAnswer((_) => sync.future);

      await tester.pumpWidget(buildSubject(state));
      await tester.pumpAndSettle();

      await tester.drag(
        find.byType(HistoryCalendarWidget),
        const Offset(0, 300),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      verify(() => sessionSyncService.runManualRefresh()).called(1);
      verifyNever(() => historyBloc.add(const RefreshCurrentMonthEvent()));

      sync.complete(
        const SessionSyncActionResult(
          status: SessionSyncActionStatus.completed,
          message: 'manual refresh completed successfully',
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      verify(() => historyBloc.add(const RefreshCurrentMonthEvent())).called(1);
    });
  });
}
