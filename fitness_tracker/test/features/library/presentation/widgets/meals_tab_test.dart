import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/session/session_sync_service.dart';
import 'package:fitness_tracker/domain/entities/meal.dart';
import 'package:fitness_tracker/domain/usecases/meals/add_meal.dart';
import 'package:fitness_tracker/domain/usecases/meals/delete_meal.dart';
import 'package:fitness_tracker/domain/usecases/meals/ensure_default_meals.dart';
import 'package:fitness_tracker/domain/usecases/meals/get_all_meals.dart';
import 'package:fitness_tracker/domain/usecases/meals/get_meal_by_id.dart';
import 'package:fitness_tracker/domain/usecases/meals/get_meal_by_name.dart';
import 'package:fitness_tracker/domain/usecases/meals/update_meal.dart';
import 'package:fitness_tracker/features/library/application/meal_bloc.dart';
import 'package:fitness_tracker/features/library/presentation/widgets/meals_tab.dart';
import 'package:fitness_tracker/injection/injection_container.dart' as di;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockGetAllMeals extends Mock implements GetAllMeals {}

class MockGetMealById extends Mock implements GetMealById {}

class MockGetMealByName extends Mock implements GetMealByName {}

class MockAddMeal extends Mock implements AddMeal {}

class MockUpdateMeal extends Mock implements UpdateMeal {}

class MockDeleteMeal extends Mock implements DeleteMeal {}

class MockEnsureDefaultMeals extends Mock implements EnsureDefaultMeals {}

class MockSessionSyncService extends Mock implements SessionSyncService {}

final _meal = Meal(
  id: 'meal-1',
  name: 'Oats',
  servingSizeGrams: 100,
  carbsPer100g: 60,
  proteinPer100g: 13,
  fatPer100g: 7,
  caloriesPer100g: 380,
  createdAt: DateTime(2026),
);

void main() {
  late MockGetAllMeals mockGetAll;
  late MockSessionSyncService sessionSyncService;

  setUp(() async {
    mockGetAll = MockGetAllMeals();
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

  MealBloc makeBloc() => MealBloc(
    getAllMeals: mockGetAll,
    getMealById: MockGetMealById(),
    getMealByName: MockGetMealByName(),
    addMeal: MockAddMeal(),
    updateMeal: MockUpdateMeal(),
    deleteMeal: MockDeleteMeal(),
    ensureDefaultMeals: MockEnsureDefaultMeals(),
  );

  testWidgets('pull-to-refresh syncs with the server, then reloads meals', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final Completer<SessionSyncActionResult> sync =
        Completer<SessionSyncActionResult>();
    when(
      () => sessionSyncService.runManualRefresh(),
    ).thenAnswer((_) => sync.future);
    when(() => mockGetAll()).thenAnswer((_) async => Right(<Meal>[_meal]));

    final MealBloc bloc = makeBloc();
    addTearDown(bloc.close);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BlocProvider<MealBloc>.value(
            value: bloc,
            child: const MealsTab(),
          ),
        ),
      ),
    );
    bloc.emit(MealsLoaded(<Meal>[_meal]));
    await tester.pump();

    await tester.drag(find.text(_meal.name), const Offset(0, 400));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    verify(() => sessionSyncService.runManualRefresh()).called(1);
    verifyNever(() => mockGetAll());

    sync.complete(
      const SessionSyncActionResult(
        status: SessionSyncActionStatus.completed,
        message: 'manual refresh completed successfully',
      ),
    );
    await tester.pumpAndSettle();

    verify(() => mockGetAll()).called(1);
    expect(find.text(_meal.name), findsOneWidget);
  });

  Future<MealBloc> pumpLoaded(WidgetTester tester) async {
    final MealBloc bloc = makeBloc();
    addTearDown(bloc.close);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BlocProvider<MealBloc>.value(
            value: bloc,
            child: const MealsTab(),
          ),
        ),
      ),
    );
    bloc.emit(MealsLoaded(<Meal>[_meal]));
    await tester.pump();
    return bloc;
  }

  testWidgets('a reload keeps the list instead of a spinner', (
    WidgetTester tester,
  ) async {
    final MealBloc bloc = await pumpLoaded(tester);

    bloc.emit(MealLoading());
    await tester.pump();

    expect(find.text(_meal.name), findsOneWidget);
    expect(find.byKey(MealsTab.loadingIndicatorKey), findsNothing);
  });

  testWidgets('a failed reload keeps the list instead of the error page', (
    WidgetTester tester,
  ) async {
    final MealBloc bloc = await pumpLoaded(tester);

    bloc.emit(const MealError('db error'));
    await tester.pump();

    expect(find.text(_meal.name), findsOneWidget);
  });

  testWidgets('the first load still shows the spinner', (
    WidgetTester tester,
  ) async {
    final MealBloc bloc = makeBloc();
    addTearDown(bloc.close);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BlocProvider<MealBloc>.value(
            value: bloc,
            child: const MealsTab(),
          ),
        ),
      ),
    );
    bloc.emit(MealLoading());
    await tester.pump();

    expect(find.byKey(MealsTab.loadingIndicatorKey), findsOneWidget);
  });
}
