import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/errors/failures.dart';
import 'package:fitness_tracker/domain/entities/app_session.dart';
import 'package:fitness_tracker/domain/entities/app_user.dart';
import 'package:fitness_tracker/domain/entities/muscle_visual_data.dart';
import 'package:fitness_tracker/domain/entities/time_period.dart';
import 'package:fitness_tracker/domain/muscle_visual/muscle_visual_contract.dart';
import 'package:fitness_tracker/domain/repositories/app_session_repository.dart';
import 'package:fitness_tracker/domain/usecases/muscle_stimulus/get_muscle_visual_data.dart';
import 'package:fitness_tracker/features/home/application/muscle_visual_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../integration/support/fake_clock.dart';

class MockGetMuscleVisualData extends Mock implements GetMuscleVisualData {}

class MockAppSessionRepository extends Mock implements AppSessionRepository {}

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

const String _testUserId = 'user-1';
const _authenticatedSession = AppSession(
  user: AppUser(id: _testUserId, email: 'user@test.com'),
);

const _chestData = MuscleVisualData(
  muscleGroup: 'chest',
  totalStimulus: 2.0,
  threshold: 5.0,
  visualIntensity: 0.4,
  bucket: MuscleVisualBucket.light,
  coverageState: MuscleVisualCoverageState.partial,
  aggregationMode: MuscleVisualAggregationMode.rollingWeeklyLoad,
  visibleSurfaces: {MuscleVisualSurface.front},
  overflowAmount: 0.0,
  hasTrained: true,
);

const _weekData = <String, MuscleVisualData>{'chest': _chestData};
const _dbFailure = DatabaseFailure('db error');

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

/// Matches a [MuscleVisualLoaded] by its observable fields, ignoring [loadedAt]
/// which is set internally via [DateTime.now()].
TypeMatcher<MuscleVisualLoaded> _isLoaded({
  required TimePeriod period,
  Map<String, MuscleVisualData> data = _weekData,
  MuscleMapMode mode = MuscleMapMode.volume,
}) => isA<MuscleVisualLoaded>()
    .having((s) => s.currentPeriod, 'currentPeriod', period)
    .having((s) => s.muscleData, 'muscleData', data)
    .having((s) => s.mode, 'mode', mode);

void main() {
  late MockGetMuscleVisualData mockGet;
  late MockAppSessionRepository mockSession;
  late FakeClock clock;

  MuscleVisualBloc buildBloc() => MuscleVisualBloc(
    getMuscleVisualData: mockGet,
    appSessionRepository: mockSession,
    clock: clock,
  );

  setUpAll(() => registerFallbackValue(TimePeriod.week));

  setUp(() {
    clock = FakeClock(DateTime(2026, 12, 25, 12));
    mockGet = MockGetMuscleVisualData();
    mockSession = MockAppSessionRepository();

    // Default: return authenticated session with testUserId
    when(
      () => mockSession.getCurrentSession(),
    ).thenAnswer((_) async => const Right(_authenticatedSession));
  });

  group('MuscleVisualBloc', () {
    group('LoadMuscleVisualsEvent', () {
      blocTest<MuscleVisualBloc, MuscleVisualState>(
        'emits [Loading(fatigue), Loaded(fatigue)] on success — default mode is fatigue',
        build: buildBloc,
        setUp: () {
          when(
            () => mockGet(TimePeriod.week),
          ).thenAnswer((_) async => const Right(_weekData));
        },
        act: (bloc) => bloc.add(const LoadMuscleVisualsEvent(TimePeriod.week)),
        expect: () => [
          const MuscleVisualLoading(
            TimePeriod.week,
            mode: MuscleMapMode.fatigue,
          ),
          _isLoaded(period: TimePeriod.week, mode: MuscleMapMode.fatigue),
        ],
      );

      blocTest<MuscleVisualBloc, MuscleVisualState>(
        'emits [Loading(fatigue), Error(fatigue)] on use case failure',
        build: buildBloc,
        setUp: () {
          when(
            () => mockGet(TimePeriod.week),
          ).thenAnswer((_) async => const Left(_dbFailure));
        },
        act: (bloc) => bloc.add(const LoadMuscleVisualsEvent(TimePeriod.week)),
        expect: () => [
          const MuscleVisualLoading(
            TimePeriod.week,
            mode: MuscleMapMode.fatigue,
          ),
          const MuscleVisualError(
            message: 'db error',
            period: TimePeriod.week,
            mode: MuscleMapMode.fatigue,
          ),
        ],
      );

      blocTest<MuscleVisualBloc, MuscleVisualState>(
        'serves second load from cache without a second use-case call',
        build: buildBloc,
        setUp: () {
          when(
            () => mockGet(TimePeriod.week),
          ).thenAnswer((_) async => const Right(_weekData));
        },
        act: (bloc) async {
          bloc.add(const LoadMuscleVisualsEvent(TimePeriod.week));
          await Future<void>.delayed(Duration.zero);
          // Second load: cache hit emits same state, BLoC deduplicates it
          bloc.add(const LoadMuscleVisualsEvent(TimePeriod.week));
        },
        expect: () => [
          const MuscleVisualLoading(
            TimePeriod.week,
            mode: MuscleMapMode.fatigue,
          ),
          _isLoaded(period: TimePeriod.week, mode: MuscleMapMode.fatigue),
        ],
        // The use case must only be called once despite two load events
        verify: (_) => verify(() => mockGet(TimePeriod.week)).called(1),
      );

      blocTest<MuscleVisualBloc, MuscleVisualState>(
        'resolves userId from session and forwards it to use case',
        build: buildBloc,
        setUp: () {
          when(
            () => mockGet(TimePeriod.week),
          ).thenAnswer((_) async => const Right(_weekData));
        },
        act: (bloc) => bloc.add(const LoadMuscleVisualsEvent(TimePeriod.week)),
        verify: (_) {
          verify(() => mockSession.getCurrentSession()).called(greaterThan(0));
          verify(() => mockGet(TimePeriod.week)).called(1);
        },
      );

      // "uses empty userId when session resolves to guest" removed:
      // guest sessions no longer exist.
    });

    group('ChangePeriodEvent', () {
      blocTest<MuscleVisualBloc, MuscleVisualState>(
        'loads data for the new period',
        build: buildBloc,
        setUp: () {
          when(
            () => mockGet(TimePeriod.today),
          ).thenAnswer((_) async => const Right(_weekData));
        },
        act: (bloc) => bloc.add(const ChangePeriodEvent(TimePeriod.today)),
        expect: () => [
          const MuscleVisualLoading(TimePeriod.today),
          _isLoaded(period: TimePeriod.today),
        ],
      );

      blocTest<MuscleVisualBloc, MuscleVisualState>(
        'is a no-op when the same period is already loaded',
        build: buildBloc,
        seed: () => MuscleVisualLoaded(
          muscleData: _weekData,
          currentPeriod: TimePeriod.month,
          loadedAt: DateTime(2026, 4, 7),
        ),
        // _currentPeriod defaults to month; state is Loaded → no-op
        act: (bloc) => bloc.add(const ChangePeriodEvent(TimePeriod.month)),
        expect: () => <MuscleVisualState>[],
      );

      blocTest<MuscleVisualBloc, MuscleVisualState>(
        'switches to volume mode when period is changed while in fatigue mode',
        build: buildBloc,
        setUp: () {
          when(
            () => mockGet(TimePeriod.week),
          ).thenAnswer((_) async => const Right(_weekData));
          when(
            () => mockGet(TimePeriod.today),
          ).thenAnswer((_) async => const Right(_weekData));
        },
        act: (bloc) async {
          // Default mode is fatigue. Load week to populate cache.
          bloc.add(const LoadMuscleVisualsEvent(TimePeriod.week));
          await Future<void>.delayed(Duration.zero);
          // Change period → must flip back to volume and load today.
          bloc.add(const ChangePeriodEvent(TimePeriod.today));
        },
        expect: () => [
          const MuscleVisualLoading(
            TimePeriod.week,
            mode: MuscleMapMode.fatigue,
          ),
          _isLoaded(period: TimePeriod.week, mode: MuscleMapMode.fatigue),
          // after period change, volume is restored; the fatigue figure
          // stays on screen until the new period is ready
          const MuscleVisualLoading(
            TimePeriod.today,
            mode: MuscleMapMode.volume,
            previousMuscleData: _weekData,
          ),
          _isLoaded(period: TimePeriod.today, mode: MuscleMapMode.volume),
        ],
      );
    });

    group('ChangeModeEvent', () {
      blocTest<MuscleVisualBloc, MuscleVisualState>(
        'from Initial, ChangeModeEvent(fatigue) fetches week data and '
        'emits Loaded(mode:fatigue, currentPeriod:month)',
        build: buildBloc,
        setUp: () {
          when(
            () => mockGet(TimePeriod.week),
          ).thenAnswer((_) async => const Right(_weekData));
        },
        // Default mode is already fatigue, but state is Initial → not a no-op.
        act: (bloc) => bloc.add(const ChangeModeEvent(MuscleMapMode.fatigue)),
        expect: () => [
          const MuscleVisualLoading(
            TimePeriod.month,
            mode: MuscleMapMode.fatigue,
          ),
          _isLoaded(period: TimePeriod.month, mode: MuscleMapMode.fatigue),
        ],
        verify: (_) => verify(() => mockGet(TimePeriod.week)).called(1),
      );

      blocTest<MuscleVisualBloc, MuscleVisualState>(
        'toggling to volume after fatigue loads the current period (month)',
        build: buildBloc,
        setUp: () {
          when(
            () => mockGet(TimePeriod.week),
          ).thenAnswer((_) async => const Right(_weekData));
          when(
            () => mockGet(TimePeriod.month),
          ).thenAnswer((_) async => const Right(_weekData));
        },
        act: (bloc) async {
          // Startup path: load fatigue (week)
          bloc.add(const ChangeModeEvent(MuscleMapMode.fatigue));
          await Future<void>.delayed(Duration.zero);
          // Toggle to volume → loads month (the fallback _currentPeriod)
          bloc.add(const ChangeModeEvent(MuscleMapMode.volume));
        },
        expect: () => [
          const MuscleVisualLoading(
            TimePeriod.month,
            mode: MuscleMapMode.fatigue,
          ),
          _isLoaded(period: TimePeriod.month, mode: MuscleMapMode.fatigue),
          const MuscleVisualLoading(
            TimePeriod.month,
            mode: MuscleMapMode.volume,
            previousMuscleData: _weekData,
          ),
          _isLoaded(period: TimePeriod.month, mode: MuscleMapMode.volume),
        ],
      );

      blocTest<MuscleVisualBloc, MuscleVisualState>(
        'fatigue mode fetches week data regardless of current period',
        build: buildBloc,
        setUp: () {
          when(
            () => mockGet(TimePeriod.week),
          ).thenAnswer((_) async => const Right(_weekData));
          when(
            () => mockGet(TimePeriod.month),
          ).thenAnswer((_) async => const Right(_weekData));
        },
        act: (bloc) async {
          // First: switch to volume (default is fatigue) → loads month
          bloc.add(const ChangeModeEvent(MuscleMapMode.volume));
          await Future<void>.delayed(Duration.zero);
          // Switch back to fatigue → must fetch week, not month
          bloc.add(const ChangeModeEvent(MuscleMapMode.fatigue));
        },
        expect: () => [
          const MuscleVisualLoading(
            TimePeriod.month,
            mode: MuscleMapMode.volume,
          ),
          _isLoaded(period: TimePeriod.month, mode: MuscleMapMode.volume),
          const MuscleVisualLoading(
            TimePeriod.month,
            mode: MuscleMapMode.fatigue,
            previousMuscleData: _weekData,
          ),
          _isLoaded(period: TimePeriod.month, mode: MuscleMapMode.fatigue),
        ],
        verify: (_) {
          verify(() => mockGet(TimePeriod.week)).called(1);
          verify(() => mockGet(TimePeriod.month)).called(1);
        },
      );

      blocTest<MuscleVisualBloc, MuscleVisualState>(
        'serves from cache when week data is already cached for fatigue mode',
        build: buildBloc,
        setUp: () {
          when(
            () => mockGet(TimePeriod.week),
          ).thenAnswer((_) async => const Right(_weekData));
          when(
            () => mockGet(TimePeriod.month),
          ).thenAnswer((_) async => const Right(_weekData));
        },
        act: (bloc) async {
          // Load fatigue (week) → caches week data
          bloc.add(const ChangeModeEvent(MuscleMapMode.fatigue));
          await Future<void>.delayed(Duration.zero);
          // Toggle to volume
          bloc.add(const ChangeModeEvent(MuscleMapMode.volume));
          await Future<void>.delayed(Duration.zero);
          // Back to fatigue → week cache is valid, no second fetch
          bloc.add(const ChangeModeEvent(MuscleMapMode.fatigue));
        },
        expect: () => [
          const MuscleVisualLoading(
            TimePeriod.month,
            mode: MuscleMapMode.fatigue,
          ),
          _isLoaded(period: TimePeriod.month, mode: MuscleMapMode.fatigue),
          const MuscleVisualLoading(
            TimePeriod.month,
            mode: MuscleMapMode.volume,
            previousMuscleData: _weekData,
          ),
          _isLoaded(period: TimePeriod.month, mode: MuscleMapMode.volume),
          _isLoaded(period: TimePeriod.month, mode: MuscleMapMode.fatigue),
        ],
        verify: (_) {
          verify(() => mockGet(TimePeriod.week)).called(1);
          verify(() => mockGet(TimePeriod.month)).called(1);
        },
      );

      blocTest<MuscleVisualBloc, MuscleVisualState>(
        'is a no-op when already in fatigue mode and loaded',
        build: buildBloc,
        setUp: () {
          when(
            () => mockGet(TimePeriod.week),
          ).thenAnswer((_) async => const Right(_weekData));
        },
        act: (bloc) async {
          // First dispatch loads fatigue
          bloc.add(const ChangeModeEvent(MuscleMapMode.fatigue));
          await Future<void>.delayed(Duration.zero);
          // Same mode + Loaded → no-op
          bloc.add(const ChangeModeEvent(MuscleMapMode.fatigue));
        },
        expect: () => [
          const MuscleVisualLoading(
            TimePeriod.month,
            mode: MuscleMapMode.fatigue,
          ),
          _isLoaded(period: TimePeriod.month, mode: MuscleMapMode.fatigue),
        ],
        verify: (_) => verify(() => mockGet(TimePeriod.week)).called(1),
      );
    });

    group('RefreshVisualsEvent', () {
      blocTest<MuscleVisualBloc, MuscleVisualState>(
        'bypasses cache and reloads — in fatigue mode fetches week',
        build: buildBloc,
        setUp: () {
          when(
            () => mockGet(TimePeriod.week),
          ).thenAnswer((_) async => const Right(_weekData));
        },
        act: (bloc) async {
          // Load once to populate cache (fatigue = week)
          bloc.add(const LoadMuscleVisualsEvent(TimePeriod.week));
          await Future<void>.delayed(Duration.zero);
          // Refresh clears cache and reloads; the loaded figure stays on
          // screen while it does
          bloc.add(const RefreshVisualsEvent());
        },
        expect: () => [
          const MuscleVisualLoading(
            TimePeriod.week,
            mode: MuscleMapMode.fatigue,
          ),
          _isLoaded(period: TimePeriod.week, mode: MuscleMapMode.fatigue),
          const MuscleVisualLoading(
            TimePeriod.week,
            mode: MuscleMapMode.fatigue,
            previousMuscleData: _weekData,
          ),
          _isLoaded(period: TimePeriod.week, mode: MuscleMapMode.fatigue),
        ],
        verify: (_) => verify(() => mockGet(TimePeriod.week)).called(2),
      );
    });

    group('the fatigue view goes stale after 5 minutes', () {
      Future<void> openThenWait(MuscleVisualBloc bloc, Duration wait) async {
        bloc.add(const ChangeModeEvent(MuscleMapMode.fatigue));
        await pumpEventQueue();
        clock.advance(wait);
      }

      setUp(() {
        when(
          () => mockGet(any()),
        ).thenAnswer((_) async => const Right(_weekData));
      });

      blocTest<MuscleVisualBloc, MuscleVisualState>(
        'RefreshIfStaleEvent reloads it from 5 minutes on, keeping the '
        'figure on screen',
        build: buildBloc,
        act: (MuscleVisualBloc bloc) async {
          await openThenWait(bloc, const Duration(minutes: 5));
          bloc.add(const RefreshIfStaleEvent());
        },
        expect: () => <dynamic>[
          const MuscleVisualLoading(
            TimePeriod.month,
            mode: MuscleMapMode.fatigue,
          ),
          _isLoaded(period: TimePeriod.month, mode: MuscleMapMode.fatigue),
          isA<MuscleVisualLoading>().having(
            (MuscleVisualLoading s) => s.previousMuscleData,
            'previousMuscleData',
            _weekData,
          ),
          isA<MuscleVisualLoaded>().having(
            (MuscleVisualLoaded s) => s.loadedAt,
            'loadedAt',
            DateTime(2026, 12, 25, 12, 5),
          ),
        ],
        verify: (_) => verify(() => mockGet(TimePeriod.week)).called(2),
      );

      blocTest<MuscleVisualBloc, MuscleVisualState>(
        'RefreshIfStaleEvent does nothing before that',
        build: buildBloc,
        act: (MuscleVisualBloc bloc) async {
          await openThenWait(bloc, const Duration(minutes: 4, seconds: 59));
          bloc.add(const RefreshIfStaleEvent());
        },
        verify: (_) => verify(() => mockGet(TimePeriod.week)).called(1),
      );

      blocTest<MuscleVisualBloc, MuscleVisualState>(
        'RefreshIfStaleEvent does nothing in the volume view',
        build: buildBloc,
        act: (MuscleVisualBloc bloc) async {
          bloc.add(const ChangePeriodEvent(TimePeriod.month));
          await pumpEventQueue();
          clock.advance(const Duration(hours: 1));
          bloc.add(const RefreshIfStaleEvent());
        },
        verify: (_) {
          verify(() => mockGet(TimePeriod.month)).called(1);
          verifyNever(() => mockGet(TimePeriod.week));
        },
      );

      blocTest<MuscleVisualBloc, MuscleVisualState>(
        'RefreshIfStaleEvent does not start a second load over one running',
        build: buildBloc,
        act: (MuscleVisualBloc bloc) async {
          final Completer<void> gate = Completer<void>();
          when(() => mockGet(TimePeriod.week)).thenAnswer((_) async {
            await gate.future;
            return const Right(_weekData);
          });
          bloc.add(const ChangeModeEvent(MuscleMapMode.fatigue));
          await pumpEventQueue();
          bloc.add(const RefreshIfStaleEvent());
          await pumpEventQueue();
          gate.complete();
        },
        verify: (_) => verify(() => mockGet(TimePeriod.week)).called(1),
      );

      blocTest<MuscleVisualBloc, MuscleVisualState>(
        'switching back to it from volume reloads it too',
        build: buildBloc,
        act: (MuscleVisualBloc bloc) async {
          await openThenWait(bloc, Duration.zero);
          bloc.add(const ChangeModeEvent(MuscleMapMode.volume));
          await pumpEventQueue();
          clock.advance(const Duration(hours: 3));
          bloc.add(const ChangeModeEvent(MuscleMapMode.fatigue));
        },
        verify: (_) => verify(() => mockGet(TimePeriod.week)).called(2),
      );

      blocTest<MuscleVisualBloc, MuscleVisualState>(
        'the volume view keeps its figure however old it is',
        build: buildBloc,
        act: (MuscleVisualBloc bloc) async {
          bloc.add(const ChangeModeEvent(MuscleMapMode.volume));
          await pumpEventQueue();
          clock.advance(const Duration(hours: 3));
          bloc.add(const ChangeModeEvent(MuscleMapMode.fatigue));
          await pumpEventQueue();
          bloc.add(const ChangeModeEvent(MuscleMapMode.volume));
        },
        verify: (_) => verify(() => mockGet(TimePeriod.month)).called(1),
      );
    });

    group('keeps the last figure on screen while reloading', () {
      const MuscleVisualData refreshedQuads = MuscleVisualData(
        muscleGroup: 'quads',
        totalStimulus: 4.0,
        threshold: 5.0,
        visualIntensity: 0.8,
        bucket: MuscleVisualBucket.heavy,
        coverageState: MuscleVisualCoverageState.partial,
        aggregationMode: MuscleVisualAggregationMode.rollingWeeklyLoad,
        visibleSurfaces: {MuscleVisualSurface.front},
        overflowAmount: 0.0,
        hasTrained: true,
      );
      const Map<String, MuscleVisualData> refreshedData =
          <String, MuscleVisualData>{'quads': refreshedQuads};

      void stubWeekThenRefreshed() {
        var calls = 0;
        when(() => mockGet(TimePeriod.week)).thenAnswer((_) async {
          calls++;
          return Right(calls == 1 ? _weekData : refreshedData);
        });
      }

      blocTest<MuscleVisualBloc, MuscleVisualState>(
        'RefreshVisualsEvent carries the figure on screen into Loading',
        build: buildBloc,
        setUp: stubWeekThenRefreshed,
        act: (bloc) async {
          bloc.add(const LoadMuscleVisualsEvent(TimePeriod.week));
          await Future<void>.delayed(Duration.zero);
          bloc.add(const RefreshVisualsEvent());
        },
        expect: () => [
          const MuscleVisualLoading(
            TimePeriod.week,
            mode: MuscleMapMode.fatigue,
          ),
          _isLoaded(period: TimePeriod.week, mode: MuscleMapMode.fatigue),
          const MuscleVisualLoading(
            TimePeriod.week,
            mode: MuscleMapMode.fatigue,
            previousMuscleData: _weekData,
          ),
          _isLoaded(
            period: TimePeriod.week,
            data: refreshedData,
            mode: MuscleMapMode.fatigue,
          ),
        ],
      );

      blocTest<MuscleVisualBloc, MuscleVisualState>(
        'ClearCacheEvent (post-sync) carries the figure on screen into Loading',
        build: buildBloc,
        setUp: stubWeekThenRefreshed,
        act: (bloc) async {
          bloc.add(const LoadMuscleVisualsEvent(TimePeriod.week));
          await Future<void>.delayed(Duration.zero);
          bloc.add(const ClearCacheEvent());
        },
        expect: () => [
          const MuscleVisualLoading(
            TimePeriod.week,
            mode: MuscleMapMode.fatigue,
          ),
          _isLoaded(period: TimePeriod.week, mode: MuscleMapMode.fatigue),
          const MuscleVisualLoading(
            TimePeriod.week,
            mode: MuscleMapMode.fatigue,
            previousMuscleData: _weekData,
          ),
          _isLoaded(
            period: TimePeriod.week,
            data: refreshedData,
            mode: MuscleMapMode.fatigue,
          ),
        ],
      );

      blocTest<MuscleVisualBloc, MuscleVisualState>(
        'the very first load has no previous figure',
        build: buildBloc,
        setUp: stubWeekThenRefreshed,
        act: (bloc) => bloc.add(const LoadMuscleVisualsEvent(TimePeriod.week)),
        expect: () => [
          isA<MuscleVisualLoading>().having(
            (s) => s.previousMuscleData,
            'previousMuscleData',
            isNull,
          ),
          _isLoaded(period: TimePeriod.week, mode: MuscleMapMode.fatigue),
        ],
      );
    });

    group('ClearCacheEvent', () {
      blocTest<MuscleVisualBloc, MuscleVisualState>(
        'clears cache and reloads via RefreshVisualsEvent — '
        'in fatigue mode fetches week, not month',
        build: buildBloc,
        setUp: () {
          // ClearCacheEvent now dispatches RefreshVisualsEvent, which is
          // mode-aware: fatigue → fetches TimePeriod.week.
          when(
            () => mockGet(TimePeriod.week),
          ).thenAnswer((_) async => const Right(_weekData));
        },
        act: (bloc) => bloc.add(const ClearCacheEvent()),
        expect: () => [
          const MuscleVisualLoading(
            TimePeriod.month,
            mode: MuscleMapMode.fatigue,
          ),
          _isLoaded(period: TimePeriod.month, mode: MuscleMapMode.fatigue),
        ],
        verify: (_) => verify(() => mockGet(TimePeriod.week)).called(1),
      );
    });

    test('a slow fatigue reload that ends after a switch to volume does not '
        'paint fatigue over it', () async {
      final Completer<Either<Failure, Map<String, MuscleVisualData>>> slow =
          Completer<Either<Failure, Map<String, MuscleVisualData>>>();
      const Map<String, MuscleVisualData> volume = <String, MuscleVisualData>{};
      when(() => mockGet(TimePeriod.week)).thenAnswer((_) => slow.future);
      when(
        () => mockGet(TimePeriod.month),
      ).thenAnswer((_) async => const Right(volume));
      final MuscleVisualBloc bloc = buildBloc();
      addTearDown(bloc.close);

      bloc.add(const RefreshVisualsEvent());
      await pumpEventQueue();
      bloc.add(const ChangeModeEvent(MuscleMapMode.volume));
      await pumpEventQueue();
      slow.complete(const Right(_weekData));
      await pumpEventQueue();

      expect(bloc.state, _isLoaded(period: TimePeriod.month, data: volume));
    });

    test('a set logged in one view shows in the other one too', () async {
      when(
        () => mockGet(any()),
      ).thenAnswer((_) async => const Right(_weekData));
      final MuscleVisualBloc bloc = buildBloc();
      addTearDown(bloc.close);
      Future<void> send(MuscleVisualEvent event) async {
        bloc.add(event);
        await pumpEventQueue();
      }

      await send(const RefreshVisualsEvent());
      await send(const ChangeModeEvent(MuscleMapMode.volume));
      clearInteractions(mockGet);

      // Logged in the volume view; then on to fatigue and back.
      await send(const RefreshVisualsEvent());
      await send(const ChangeModeEvent(MuscleMapMode.fatigue));
      verify(() => mockGet(TimePeriod.week)).called(1);

      // Logged in the fatigue view.
      await send(const RefreshVisualsEvent());
      clearInteractions(mockGet);
      await send(const ChangeModeEvent(MuscleMapMode.volume));
      verify(() => mockGet(TimePeriod.month)).called(1);
    });
  });
}
