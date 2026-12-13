import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/session/session_sync_service.dart';
import 'package:fitness_tracker/domain/entities/exercise.dart';
import 'package:fitness_tracker/domain/usecases/exercises/add_exercise.dart';
import 'package:fitness_tracker/domain/usecases/exercises/delete_exercise.dart';
import 'package:fitness_tracker/domain/usecases/exercises/ensure_default_exercises.dart';
import 'package:fitness_tracker/domain/usecases/exercises/get_all_exercises.dart';
import 'package:fitness_tracker/domain/usecases/exercises/get_exercise_by_id.dart';
import 'package:fitness_tracker/domain/usecases/exercises/get_exercises_for_muscle.dart';
import 'package:fitness_tracker/domain/usecases/exercises/update_exercise.dart';
import 'package:fitness_tracker/domain/usecases/muscle_factors/get_muscle_factors_for_exercise.dart';
import 'package:fitness_tracker/features/library/application/exercise_bloc.dart';
import 'package:fitness_tracker/features/library/presentation/widgets/exercises_tab.dart';
import 'package:fitness_tracker/injection/injection_container.dart' as di;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

// ---------------------------------------------------------------------------
// Mocks
// ---------------------------------------------------------------------------

class MockGetAllExercises extends Mock implements GetAllExercises {}

class MockGetExerciseById extends Mock implements GetExerciseById {}

class MockGetExercisesForMuscle extends Mock implements GetExercisesForMuscle {}

class MockAddExercise extends Mock implements AddExercise {}

class MockUpdateExercise extends Mock implements UpdateExercise {}

class MockDeleteExercise extends Mock implements DeleteExercise {}

class MockEnsureDefaultExercises extends Mock
    implements EnsureDefaultExercises {}

class MockGetMuscleFactorsForExercise extends Mock
    implements GetMuscleFactorsForExercise {}

class MockSessionSyncService extends Mock implements SessionSyncService {}

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

final _exercise = Exercise(
  id: 'ex-1',
  name: 'Bench Press',
  muscleGroups: const <String>['chest'],
  createdAt: DateTime(2026),
);

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

Widget _buildHarness(ExerciseBloc bloc) {
  return MaterialApp(
    home: Scaffold(
      body: BlocProvider<ExerciseBloc>.value(
        value: bloc,
        child: const ExercisesTab(),
      ),
    ),
  );
}

ExerciseBloc _makeBloc({required MockGetAllExercises mockGetAll}) {
  return ExerciseBloc(
    getAllExercises: mockGetAll,
    getExerciseById: MockGetExerciseById(),
    getExercisesForMuscle: MockGetExercisesForMuscle(),
    addExercise: MockAddExercise(),
    updateExercise: MockUpdateExercise(),
    deleteExercise: MockDeleteExercise(),
    ensureDefaultExercises: MockEnsureDefaultExercises(),
    getMuscleFactorsForExercise: MockGetMuscleFactorsForExercise(),
  );
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  late MockGetAllExercises mockGetAll;
  late MockSessionSyncService sessionSyncService;

  setUpAll(() {
    registerFallbackValue(_exercise);
  });

  setUp(() async {
    mockGetAll = MockGetAllExercises();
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

  group('ExercisesTab', () {
    group('empty state', () {
      testWidgets('Reload button appears when exercises list is empty', (
        WidgetTester tester,
      ) async {
        await tester.binding.setSurfaceSize(const Size(800, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final bloc = _makeBloc(mockGetAll: mockGetAll);

        await tester.pumpWidget(_buildHarness(bloc));
        bloc.emit(ExercisesLoaded(const <Exercise>[]));
        await tester.pump();

        expect(find.byKey(ExercisesTab.reloadButtonKey), findsOneWidget);
      });

      testWidgets('tapping Reload button dispatches LoadExercisesEvent', (
        WidgetTester tester,
      ) async {
        await tester.binding.setSurfaceSize(const Size(800, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        // Reload triggers getAllExercises; return data so the bloc transitions.
        when(() => mockGetAll()).thenAnswer((_) async => Right([_exercise]));

        final bloc = _makeBloc(mockGetAll: mockGetAll);

        await tester.pumpWidget(_buildHarness(bloc));
        bloc.emit(ExercisesLoaded(const <Exercise>[]));
        await tester.pump();

        await tester.tap(find.byKey(ExercisesTab.reloadButtonKey));
        await tester.pumpAndSettle();

        // After reload the bloc receives data and transitions to loaded list.
        expect(find.text(_exercise.name), findsOneWidget);
        expect(find.byKey(ExercisesTab.reloadButtonKey), findsNothing);
      });

      testWidgets('Reload button absent when exercises are present', (
        WidgetTester tester,
      ) async {
        await tester.binding.setSurfaceSize(const Size(800, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final bloc = _makeBloc(mockGetAll: mockGetAll);

        await tester.pumpWidget(_buildHarness(bloc));
        bloc.emit(ExercisesLoaded([_exercise]));
        await tester.pump();

        expect(find.byKey(ExercisesTab.reloadButtonKey), findsNothing);
      });
    });

    group('keeps the list while the bloc is busy', () {
      testWidgets('a refresh in flight keeps the list instead of a spinner', (
        WidgetTester tester,
      ) async {
        await tester.binding.setSurfaceSize(const Size(800, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final bloc = _makeBloc(mockGetAll: mockGetAll);

        await tester.pumpWidget(_buildHarness(bloc));
        bloc.emit(ExerciseLoading(exercises: [_exercise]));
        await tester.pump();

        expect(find.text(_exercise.name), findsOneWidget);
        expect(find.byKey(ExercisesTab.loadingIndicatorKey), findsNothing);
      });

      testWidgets('a failed save keeps the list instead of the error page', (
        WidgetTester tester,
      ) async {
        await tester.binding.setSurfaceSize(const Size(800, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final bloc = _makeBloc(mockGetAll: mockGetAll);

        await tester.pumpWidget(_buildHarness(bloc));
        bloc.emit(ExerciseError('db error', exercises: [_exercise]));
        await tester.pump();

        expect(find.text(_exercise.name), findsOneWidget);
        expect(find.byKey(ExercisesTab.retryButtonKey), findsNothing);
      });
    });

    group('pull-to-refresh', () {
      testWidgets('syncs with the server, then reloads the list', (
        WidgetTester tester,
      ) async {
        await tester.binding.setSurfaceSize(const Size(800, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final Completer<SessionSyncActionResult> sync =
            Completer<SessionSyncActionResult>();
        when(
          () => sessionSyncService.runManualRefresh(),
        ).thenAnswer((_) => sync.future);
        when(() => mockGetAll()).thenAnswer((_) async => Right([_exercise]));

        final bloc = _makeBloc(mockGetAll: mockGetAll);

        await tester.pumpWidget(_buildHarness(bloc));
        bloc.emit(ExercisesLoaded([_exercise]));
        await tester.pump();

        // `RefreshIndicator` arms at a quarter of its scroll view's height,
        // and that scroll view is the whole page — at this 1200dp surface a
        // 300dp drag lands exactly on the threshold, so drag 400.
        await tester.drag(find.text(_exercise.name), const Offset(0, 400));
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
        expect(find.text(_exercise.name), findsOneWidget);
      });
    });
  });
}
