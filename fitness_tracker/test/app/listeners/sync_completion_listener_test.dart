import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:fitness_tracker/app/listeners/sync_completion_listener.dart';
import 'package:fitness_tracker/core/enums/sync_trigger.dart';
import 'package:fitness_tracker/core/sync/sync_orchestrator.dart';
import 'package:fitness_tracker/features/history/history.dart';
import 'package:fitness_tracker/features/home/application/home_bloc.dart';
import 'package:fitness_tracker/features/home/application/muscle_visual_bloc.dart';
import 'package:fitness_tracker/features/library/application/exercise_bloc.dart';
import 'package:fitness_tracker/features/library/application/meal_bloc.dart';
import 'package:fitness_tracker/features/log/log.dart';
import 'package:fitness_tracker/injection/injection_container.dart' as di;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockSyncOrchestrator extends Mock implements SyncOrchestrator {}

class MockMuscleVisualBloc
    extends MockBloc<MuscleVisualEvent, MuscleVisualState>
    implements MuscleVisualBloc {}

class MockHomeBloc extends MockBloc<HomeEvent, HomeState> implements HomeBloc {}

class MockHistoryBloc extends MockBloc<HistoryEvent, HistoryState>
    implements HistoryBloc {}

class MockWorkoutBloc extends MockBloc<WorkoutEvent, WorkoutState>
    implements WorkoutBloc {}

class MockNutritionLogBloc
    extends MockBloc<NutritionLogEvent, NutritionLogState>
    implements NutritionLogBloc {}

class MockExerciseBloc extends MockBloc<ExerciseEvent, ExerciseState>
    implements ExerciseBloc {}

class MockMealBloc extends MockBloc<MealEvent, MealState> implements MealBloc {}

void main() {
  late StreamController<SyncRunResult> syncCompleted;
  late MockMuscleVisualBloc muscleVisualBloc;
  late MockHomeBloc homeBloc;
  late MockHistoryBloc historyBloc;
  late MockWorkoutBloc workoutBloc;
  late MockNutritionLogBloc nutritionLogBloc;
  late MockExerciseBloc exerciseBloc;
  late MockMealBloc mealBloc;

  setUp(() async {
    syncCompleted = StreamController<SyncRunResult>.broadcast();
    final MockSyncOrchestrator orchestrator = MockSyncOrchestrator();
    when(
      () => orchestrator.onSyncCompleted,
    ).thenAnswer((_) => syncCompleted.stream);

    if (di.sl.isRegistered<SyncOrchestrator>()) {
      await di.sl.unregister<SyncOrchestrator>();
    }
    di.sl.registerLazySingleton<SyncOrchestrator>(() => orchestrator);

    muscleVisualBloc = MockMuscleVisualBloc();
    homeBloc = MockHomeBloc();
    historyBloc = MockHistoryBloc();
    workoutBloc = MockWorkoutBloc();
    nutritionLogBloc = MockNutritionLogBloc();
    exerciseBloc = MockExerciseBloc();
    mealBloc = MockMealBloc();
  });

  tearDown(() async {
    await syncCompleted.close();
    if (di.sl.isRegistered<SyncOrchestrator>()) {
      await di.sl.unregister<SyncOrchestrator>();
    }
  });

  Widget buildSubject() {
    return MaterialApp(
      home: MultiBlocProvider(
        providers: <BlocProvider<dynamic>>[
          BlocProvider<MuscleVisualBloc>.value(value: muscleVisualBloc),
          BlocProvider<HomeBloc>.value(value: homeBloc),
          BlocProvider<HistoryBloc>.value(value: historyBloc),
          BlocProvider<WorkoutBloc>.value(value: workoutBloc),
          BlocProvider<NutritionLogBloc>.value(value: nutritionLogBloc),
          BlocProvider<ExerciseBloc>.value(value: exerciseBloc),
          BlocProvider<MealBloc>.value(value: mealBloc),
        ],
        child: const SyncCompletionListener(child: SizedBox.shrink()),
      ),
    );
  }

  testWidgets('a finished sync refreshes every bloc that shows user data', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());

    syncCompleted.add(
      const SyncRunResult(
        status: SyncRunStatus.completed,
        trigger: SyncTrigger.appLaunch,
        message: 'sync completed',
      ),
    );
    await tester.pump();

    verify(() => muscleVisualBloc.add(const ClearCacheEvent())).called(1);
    verify(() => homeBloc.add(const RefreshHomeDataEvent())).called(1);
    verify(() => historyBloc.add(const RefreshCurrentMonthEvent())).called(1);
    verify(() => workoutBloc.add(const RefreshWeeklySetsEvent())).called(1);
    verify(
      () => nutritionLogBloc.add(const RefreshCurrentDayLogsEvent()),
    ).called(1);
    verify(() => exerciseBloc.add(const RefreshExercisesEvent())).called(1);
    verify(() => mealBloc.add(const RefreshMealsEvent())).called(1);
  });
}
