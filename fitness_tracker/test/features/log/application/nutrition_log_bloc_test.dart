import 'package:bloc_test/bloc_test.dart';
import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/errors/failures.dart';
import 'package:fitness_tracker/core/time/clock.dart';
import 'package:fitness_tracker/core/time/system_clock.dart';
import 'package:fitness_tracker/domain/entities/nutrition_log.dart';
import 'package:fitness_tracker/domain/usecases/nutrition_logs/add_nutrition_log.dart';
import 'package:fitness_tracker/domain/usecases/nutrition_logs/delete_nutrition_log.dart';
import 'package:fitness_tracker/domain/usecases/nutrition_logs/get_daily_macros.dart';
import 'package:fitness_tracker/domain/usecases/nutrition_logs/get_logs_for_date.dart';
import 'package:fitness_tracker/domain/usecases/nutrition_logs/update_nutrition_log.dart';
import 'package:fitness_tracker/features/log/application/nutrition_log_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../integration/support/fake_clock.dart';

class MockGetLogsForDate extends Mock implements GetLogsForDate {}

class MockAddNutritionLog extends Mock implements AddNutritionLog {}

class MockUpdateNutritionLog extends Mock implements UpdateNutritionLog {}

class MockDeleteNutritionLog extends Mock implements DeleteNutritionLog {}

class MockGetDailyMacros extends Mock implements GetDailyMacros {}

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

final _logDate = DateTime(2026, 4, 7);

final _logFixture = NutritionLog(
  id: 'log-1',
  mealName: 'Oats',
  proteinGrams: 10,
  carbsGrams: 40,
  fatGrams: 5,
  calories: 245,
  loggedAt: _logDate,
  createdAt: _logDate,
);

const _macros = <String, double>{
  'protein': 10.0,
  'carbs': 40.0,
  'fats': 5.0,
  'calories': 245.0,
};

const _dbFailure = DatabaseFailure('db error');

void main() {
  late MockGetLogsForDate mockGetLogs;
  late MockAddNutritionLog mockAdd;
  late MockUpdateNutritionLog mockUpdate;
  late MockDeleteNutritionLog mockDelete;
  late MockGetDailyMacros mockGetMacros;

  NutritionLogBloc buildBloc({Clock clock = const SystemClock()}) =>
      NutritionLogBloc(
        getLogsForDate: mockGetLogs,
        addNutritionLog: mockAdd,
        updateNutritionLog: mockUpdate,
        deleteNutritionLog: mockDelete,
        getDailyMacros: mockGetMacros,
        clock: clock,
      );

  setUpAll(() {
    registerFallbackValue(_logFixture);
  });

  setUp(() {
    mockGetLogs = MockGetLogsForDate();
    mockAdd = MockAddNutritionLog();
    mockUpdate = MockUpdateNutritionLog();
    mockDelete = MockDeleteNutritionLog();
    mockGetMacros = MockGetDailyMacros();
  });

  group('NutritionLogBloc', () {
    group('LoadDailyLogsEvent', () {
      blocTest<NutritionLogBloc, NutritionLogState>(
        'emits [Loading, DailyLogsLoaded] on success',
        build: buildBloc,
        setUp: () {
          when(
            () => mockGetLogs(_logDate),
          ).thenAnswer((_) async => Right([_logFixture]));
          when(
            () => mockGetMacros(_logDate),
          ).thenAnswer((_) async => const Right(_macros));
        },
        act: (bloc) => bloc.add(LoadDailyLogsEvent(_logDate)),
        expect: () => [
          isA<NutritionLogLoading>(),
          DailyLogsLoaded(
            date: _logDate,
            logs: [_logFixture],
            dailyMacros: _macros,
          ),
        ],
      );

      blocTest<NutritionLogBloc, NutritionLogState>(
        'emits [Loading, NutritionLogError] when logs fetch fails',
        build: buildBloc,
        setUp: () {
          when(
            () => mockGetLogs(_logDate),
          ).thenAnswer((_) async => const Left(_dbFailure));
        },
        act: (bloc) => bloc.add(LoadDailyLogsEvent(_logDate)),
        expect: () => [
          isA<NutritionLogLoading>(),
          const NutritionLogError('db error'),
        ],
      );

      blocTest<NutritionLogBloc, NutritionLogState>(
        'emits [Loading, NutritionLogError] when macros fetch fails',
        build: buildBloc,
        setUp: () {
          when(
            () => mockGetLogs(_logDate),
          ).thenAnswer((_) async => Right([_logFixture]));
          when(
            () => mockGetMacros(_logDate),
          ).thenAnswer((_) async => const Left(_dbFailure));
        },
        act: (bloc) => bloc.add(LoadDailyLogsEvent(_logDate)),
        expect: () => [
          isA<NutritionLogLoading>(),
          const NutritionLogError('db error'),
        ],
      );
    });

    group('AddNutritionLogEvent', () {
      blocTest<NutritionLogBloc, NutritionLogState>(
        'reloads the day and emits DailyLogsLoaded on success',
        build: buildBloc,
        setUp: () {
          when(
            () => mockAdd(_logFixture),
          ).thenAnswer((_) async => const Right(null));
          when(
            () => mockGetLogs(any()),
          ).thenAnswer((_) async => Right([_logFixture]));
          when(
            () => mockGetMacros(any()),
          ).thenAnswer((_) async => const Right(_macros));
        },
        act: (bloc) => bloc.add(AddNutritionLogEvent(_logFixture)),
        expect: () => [isA<DailyLogsLoaded>()],
      );

      blocTest<NutritionLogBloc, NutritionLogState>(
        'emits NutritionLogError on failure',
        build: buildBloc,
        setUp: () {
          when(
            () => mockAdd(_logFixture),
          ).thenAnswer((_) async => const Left(_dbFailure));
        },
        act: (bloc) => bloc.add(AddNutritionLogEvent(_logFixture)),
        expect: () => [const NutritionLogError('db error')],
      );

      test('emits NutritionLogSuccessEffect on success', () async {
        when(
          () => mockAdd(_logFixture),
        ).thenAnswer((_) async => const Right(null));
        when(
          () => mockGetLogs(any()),
        ).thenAnswer((_) async => Right([_logFixture]));
        when(
          () => mockGetMacros(any()),
        ).thenAnswer((_) async => const Right(_macros));

        final bloc = buildBloc();
        final effects = <NutritionLogUiEffect>[];
        final subscription = bloc.effects.listen(effects.add);

        bloc.add(AddNutritionLogEvent(_logFixture));
        await Future<void>.delayed(Duration.zero);

        expect(effects, hasLength(1));
        expect(effects.first, isA<NutritionLogSuccessEffect>());
        expect(
          (effects.first as NutritionLogSuccessEffect).message,
          'Nutrition log added successfully',
        );

        await subscription.cancel();
        await bloc.close();
      });

      test(
        'emits NutritionMutationFailedEffect alongside error state on failure',
        () async {
          when(
            () => mockAdd(_logFixture),
          ).thenAnswer((_) async => const Left(_dbFailure));

          final bloc = buildBloc();
          final effectFuture = bloc.effects.first;

          bloc.add(AddNutritionLogEvent(_logFixture));
          await Future<void>.delayed(Duration.zero);

          final effect = await effectFuture;
          expect(effect, isA<NutritionMutationFailedEffect>());
          expect((effect as NutritionMutationFailedEffect).message, 'db error');
          expect(bloc.state, const NutritionLogError('db error'));

          await bloc.close();
        },
      );

      // A Log tab that opened before midnight and logs after it: the entry
      // lands on the new day, so the reload must show the new day too.
      blocTest<NutritionLogBloc, NutritionLogState>(
        'reloads the day the entry was logged to, not the day loaded before',
        build: buildBloc,
        setUp: () {
          when(() => mockAdd(any())).thenAnswer((_) async => const Right(null));
          when(
            () => mockGetLogs(any()),
          ).thenAnswer((_) async => const Right(<NutritionLog>[]));
          when(
            () => mockGetMacros(any()),
          ).thenAnswer((_) async => const Right(_macros));
        },
        act: (bloc) async {
          bloc.add(LoadDailyLogsEvent(DateTime(2026, 12, 4, 23, 59)));
          await Future<void>.delayed(Duration.zero);
          bloc.add(
            AddNutritionLogEvent(
              _logFixture.copyWith(loggedAt: DateTime(2026, 12, 5, 0, 5)),
            ),
          );
        },
        verify: (bloc) {
          expect(
            bloc.state,
            isA<DailyLogsLoaded>().having(
              (DailyLogsLoaded s) => s.date,
              'date',
              DateTime(2026, 12, 5, 0, 5),
            ),
          );
          verify(() => mockGetLogs(DateTime(2026, 12, 5, 0, 5))).called(1);
        },
      );

      // A failed write leaves the day to refresh where it was.
      blocTest<NutritionLogBloc, NutritionLogState>(
        'a failed add does not move the day a later refresh reloads',
        build: buildBloc,
        setUp: () {
          when(
            () => mockAdd(any()),
          ).thenAnswer((_) async => const Left(_dbFailure));
          when(
            () => mockGetLogs(any()),
          ).thenAnswer((_) async => const Right(<NutritionLog>[]));
          when(
            () => mockGetMacros(any()),
          ).thenAnswer((_) async => const Right(_macros));
        },
        act: (bloc) async {
          bloc.add(LoadDailyLogsEvent(DateTime(2026, 12, 4)));
          await Future<void>.delayed(Duration.zero);
          bloc.add(
            AddNutritionLogEvent(
              _logFixture.copyWith(loggedAt: DateTime(2026, 12, 5, 0, 5)),
            ),
          );
          await Future<void>.delayed(Duration.zero);
          bloc.add(const RefreshCurrentDayLogsEvent());
        },
        verify: (bloc) {
          verify(() => mockGetLogs(DateTime(2026, 12, 4))).called(2);
          verifyNever(() => mockGetLogs(DateTime(2026, 12, 5, 0, 5)));
        },
      );
    });

    group('UpdateNutritionLogEvent', () {
      blocTest<NutritionLogBloc, NutritionLogState>(
        'reloads the day and emits DailyLogsLoaded on success',
        build: buildBloc,
        setUp: () {
          when(
            () => mockUpdate(_logFixture),
          ).thenAnswer((_) async => const Right(null));
          when(
            () => mockGetLogs(any()),
          ).thenAnswer((_) async => Right([_logFixture]));
          when(
            () => mockGetMacros(any()),
          ).thenAnswer((_) async => const Right(_macros));
        },
        act: (bloc) => bloc.add(UpdateNutritionLogEvent(_logFixture)),
        expect: () => [isA<DailyLogsLoaded>()],
      );

      blocTest<NutritionLogBloc, NutritionLogState>(
        'emits NutritionLogError on failure',
        build: buildBloc,
        setUp: () {
          when(
            () => mockUpdate(_logFixture),
          ).thenAnswer((_) async => const Left(_dbFailure));
        },
        act: (bloc) => bloc.add(UpdateNutritionLogEvent(_logFixture)),
        expect: () => [const NutritionLogError('db error')],
      );

      test('emits NutritionLogSuccessEffect on success', () async {
        when(
          () => mockUpdate(_logFixture),
        ).thenAnswer((_) async => const Right(null));
        when(
          () => mockGetLogs(any()),
        ).thenAnswer((_) async => Right([_logFixture]));
        when(
          () => mockGetMacros(any()),
        ).thenAnswer((_) async => const Right(_macros));

        final bloc = buildBloc();
        final effects = <NutritionLogUiEffect>[];
        final subscription = bloc.effects.listen(effects.add);

        bloc.add(UpdateNutritionLogEvent(_logFixture));
        await Future<void>.delayed(Duration.zero);

        expect(effects, hasLength(1));
        expect(
          (effects.first as NutritionLogSuccessEffect).message,
          'Nutrition log updated successfully',
        );

        await subscription.cancel();
        await bloc.close();
      });
    });

    group('DeleteNutritionLogEvent', () {
      blocTest<NutritionLogBloc, NutritionLogState>(
        'reloads the day and emits DailyLogsLoaded on success',
        build: buildBloc,
        setUp: () {
          when(
            () => mockDelete('log-1'),
          ).thenAnswer((_) async => const Right(null));
          when(
            () => mockGetLogs(any()),
          ).thenAnswer((_) async => const Right([]));
          when(() => mockGetMacros(any())).thenAnswer(
            (_) async => const Right({
              'protein': 0.0,
              'carbs': 0.0,
              'fats': 0.0,
              'calories': 0.0,
            }),
          );
        },
        act: (bloc) => bloc.add(const DeleteNutritionLogEvent('log-1')),
        expect: () => [isA<DailyLogsLoaded>()],
      );

      blocTest<NutritionLogBloc, NutritionLogState>(
        'emits NutritionLogError on failure',
        build: buildBloc,
        setUp: () {
          when(
            () => mockDelete('log-1'),
          ).thenAnswer((_) async => const Left(_dbFailure));
        },
        act: (bloc) => bloc.add(const DeleteNutritionLogEvent('log-1')),
        expect: () => [const NutritionLogError('db error')],
      );

      test('emits NutritionLogSuccessEffect on success', () async {
        when(
          () => mockDelete('log-1'),
        ).thenAnswer((_) async => const Right(null));
        when(() => mockGetLogs(any())).thenAnswer((_) async => const Right([]));
        when(() => mockGetMacros(any())).thenAnswer(
          (_) async => const Right({
            'protein': 0.0,
            'carbs': 0.0,
            'fats': 0.0,
            'calories': 0.0,
          }),
        );

        final bloc = buildBloc();
        final effects = <NutritionLogUiEffect>[];
        final subscription = bloc.effects.listen(effects.add);

        bloc.add(const DeleteNutritionLogEvent('log-1'));
        await Future<void>.delayed(Duration.zero);

        expect(effects, hasLength(1));
        expect(
          (effects.first as NutritionLogSuccessEffect).message,
          'Nutrition log deleted successfully',
        );

        await subscription.cancel();
        await bloc.close();
      });
    });

    group('RefreshDailyLogsEvent', () {
      blocTest<NutritionLogBloc, NutritionLogState>(
        'reloads the specified date without emitting Loading',
        build: buildBloc,
        setUp: () {
          when(
            () => mockGetLogs(_logDate),
          ).thenAnswer((_) async => Right([_logFixture]));
          when(
            () => mockGetMacros(_logDate),
          ).thenAnswer((_) async => const Right(_macros));
        },
        act: (bloc) => bloc.add(RefreshDailyLogsEvent(_logDate)),
        expect: () => [
          DailyLogsLoaded(
            date: _logDate,
            logs: [_logFixture],
            dailyMacros: _macros,
          ),
        ],
      );
    });
  });

  group('RefreshCurrentDayLogsEvent', () {
    final NutritionLog secondLog = NutritionLog(
      id: 'log-2',
      mealName: 'Rice',
      proteinGrams: 4,
      carbsGrams: 45,
      fatGrams: 1,
      calories: 205,
      loggedAt: _logDate,
      createdAt: _logDate,
    );

    blocTest<NutritionLogBloc, NutritionLogState>(
      're-reads the shown day without a loading state',
      build: buildBloc,
      setUp: () {
        when(
          () => mockGetMacros(_logDate),
        ).thenAnswer((_) async => const Right(_macros));
      },
      act: (bloc) async {
        when(
          () => mockGetLogs(_logDate),
        ).thenAnswer((_) async => Right([_logFixture]));
        bloc.add(LoadDailyLogsEvent(_logDate));
        await Future<void>.delayed(Duration.zero);

        when(
          () => mockGetLogs(_logDate),
        ).thenAnswer((_) async => Right([_logFixture, secondLog]));
        bloc.add(const RefreshCurrentDayLogsEvent());
      },
      expect: () => [
        isA<NutritionLogLoading>(),
        DailyLogsLoaded(
          date: _logDate,
          logs: [_logFixture],
          dailyMacros: _macros,
        ),
        DailyLogsLoaded(
          date: _logDate,
          logs: [_logFixture, secondLog],
          dailyMacros: _macros,
        ),
      ],
    );

    blocTest<NutritionLogBloc, NutritionLogState>(
      'keeps the shown day when the re-read fails',
      build: buildBloc,
      setUp: () {
        when(
          () => mockGetMacros(_logDate),
        ).thenAnswer((_) async => const Right(_macros));
      },
      act: (bloc) async {
        when(
          () => mockGetLogs(_logDate),
        ).thenAnswer((_) async => Right([_logFixture]));
        bloc.add(LoadDailyLogsEvent(_logDate));
        await Future<void>.delayed(Duration.zero);

        when(
          () => mockGetLogs(_logDate),
        ).thenAnswer((_) async => const Left(_dbFailure));
        bloc.add(const RefreshCurrentDayLogsEvent());
      },
      expect: () => [
        isA<NutritionLogLoading>(),
        DailyLogsLoaded(
          date: _logDate,
          logs: [_logFixture],
          dailyMacros: _macros,
        ),
      ],
    );

    blocTest<NutritionLogBloc, NutritionLogState>(
      'does nothing before the first load',
      build: buildBloc,
      act: (bloc) => bloc.add(const RefreshCurrentDayLogsEvent()),
      expect: () => <NutritionLogState>[],
      verify: (_) {
        verifyZeroInteractions(mockGetLogs);
        verifyZeroInteractions(mockGetMacros);
      },
    );
  });

  // The shell keeps the Log tabs alive, so the bloc can still hold yesterday
  // after midnight; sync refreshes then reloaded yesterday and "Today so far"
  // stayed hidden until the next entry.
  group('RefreshCurrentDayLogsEvent across midnight', () {
    void stubReads() {
      when(
        () => mockGetLogs(any()),
      ).thenAnswer((_) async => const Right(<NutritionLog>[]));
      when(
        () => mockGetMacros(any()),
      ).thenAnswer((_) async => const Right(_macros));
    }

    test('moves on to the new day when the shown day was today', () async {
      stubReads();
      final FakeClock clock = FakeClock(DateTime(2026, 12, 4, 23, 50));
      final NutritionLogBloc bloc = buildBloc(clock: clock);

      bloc.add(LoadDailyLogsEvent(clock.now()));
      await Future<void>.delayed(Duration.zero);
      clock.advance(const Duration(minutes: 20));
      bloc.add(const RefreshCurrentDayLogsEvent());
      await Future<void>.delayed(Duration.zero);

      verify(() => mockGetLogs(DateTime(2026, 12, 5, 0, 10))).called(1);
      expect(
        bloc.state,
        isA<DailyLogsLoaded>().having(
          (DailyLogsLoaded s) => s.date,
          'date',
          DateTime(2026, 12, 5, 0, 10),
        ),
      );
      await bloc.close();
    });

    test('keeps a past day it was asked for', () async {
      stubReads();
      final FakeClock clock = FakeClock(DateTime(2026, 12, 5, 10));
      final NutritionLogBloc bloc = buildBloc(clock: clock);

      bloc.add(LoadDailyLogsEvent(DateTime(2026, 12, 2)));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const RefreshCurrentDayLogsEvent());
      await Future<void>.delayed(Duration.zero);

      verify(() => mockGetLogs(DateTime(2026, 12, 2))).called(2);
      await bloc.close();
    });
  });

  // Sent when the Log tab is entered or rebuilt: a tab kept alive across
  // midnight catches up without waiting for a sync.
  group('CatchUpToTodayEvent', () {
    void stubReads() {
      when(
        () => mockGetLogs(any()),
      ).thenAnswer((_) async => const Right(<NutritionLog>[]));
      when(
        () => mockGetMacros(any()),
      ).thenAnswer((_) async => const Right(_macros));
    }

    test('loads the new day once the shown day, today when loaded, has '
        'passed', () async {
      stubReads();
      final FakeClock clock = FakeClock(DateTime(2026, 12, 4, 23, 50));
      final NutritionLogBloc bloc = buildBloc(clock: clock);

      bloc.add(LoadDailyLogsEvent(clock.now()));
      await Future<void>.delayed(Duration.zero);
      clock.advance(const Duration(minutes: 20));
      bloc.add(const CatchUpToTodayEvent());
      await Future<void>.delayed(Duration.zero);

      verify(() => mockGetLogs(DateTime(2026, 12, 5, 0, 10))).called(1);
      expect(
        bloc.state,
        isA<DailyLogsLoaded>().having(
          (DailyLogsLoaded s) => s.date,
          'date',
          DateTime(2026, 12, 5, 0, 10),
        ),
      );
      await bloc.close();
    });

    test('does nothing on the same day', () async {
      stubReads();
      final FakeClock clock = FakeClock(DateTime(2026, 12, 4, 9));
      final NutritionLogBloc bloc = buildBloc(clock: clock);

      bloc.add(LoadDailyLogsEvent(clock.now()));
      await Future<void>.delayed(Duration.zero);
      clock.advance(const Duration(hours: 1));
      bloc.add(const CatchUpToTodayEvent());
      await Future<void>.delayed(Duration.zero);

      verify(() => mockGetLogs(any())).called(1);
      await bloc.close();
    });

    // A History sheet loaded a past day into the shared bloc; it has closed
    // and the Log tab, which shows today, is back.
    test('replaces a past day a History sheet left behind', () async {
      stubReads();
      final FakeClock clock = FakeClock(DateTime(2026, 12, 5, 10));
      final NutritionLogBloc bloc = buildBloc(clock: clock);

      bloc.add(LoadDailyLogsEvent(DateTime(2026, 12, 2)));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const CatchUpToTodayEvent());
      await Future<void>.delayed(Duration.zero);

      verify(() => mockGetLogs(DateTime(2026, 12, 5, 10))).called(1);
      expect(
        bloc.state,
        isA<DailyLogsLoaded>().having(
          (DailyLogsLoaded s) => s.date,
          'date',
          DateTime(2026, 12, 5, 10),
        ),
      );
      await bloc.close();
    });
  });
}
