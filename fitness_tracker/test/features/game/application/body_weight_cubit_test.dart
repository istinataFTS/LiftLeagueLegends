import 'package:bloc_test/bloc_test.dart';
import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/errors/failures.dart';
import 'package:fitness_tracker/core/errors/sync_failures.dart';
import 'package:fitness_tracker/core/time/clock.dart';
import 'package:fitness_tracker/domain/entities/app_session.dart';
import 'package:fitness_tracker/domain/entities/app_user.dart';
import 'package:fitness_tracker/domain/entities/body_weight.dart';
import 'package:fitness_tracker/domain/repositories/app_session_repository.dart';
import 'package:fitness_tracker/domain/repositories/body_weight_repository.dart';
import 'package:fitness_tracker/features/game/application/body_weight_cubit.dart';
import 'package:fitness_tracker/features/game/application/game_messages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockSessionRepository extends Mock implements AppSessionRepository {}

class _MockBodyWeightRepository extends Mock implements BodyWeightRepository {}

class _FixedClock extends Clock {
  const _FixedClock(this.value);

  final DateTime value;

  @override
  DateTime now() => value;
}

void main() {
  late _MockSessionRepository sessions;
  late _MockBodyWeightRepository weights;
  final DateTime now = DateTime.utc(2026, 12, 19, 10);
  final BodyWeight fresh = BodyWeight(
    weightKg: 82.5,
    weighedAt: now.subtract(const Duration(days: 10)),
  );
  final BodyWeight stale = BodyWeight(
    weightKg: 80,
    weighedAt: now.subtract(const Duration(days: 61)),
  );

  BodyWeightCubit build() => BodyWeightCubit(
    sessionRepository: sessions,
    repository: weights,
    clock: _FixedClock(now),
  );

  setUpAll(() => registerFallbackValue(fresh));

  setUp(() {
    sessions = _MockSessionRepository();
    weights = _MockBodyWeightRepository();
    when(() => sessions.getCurrentSession()).thenAnswer(
      (_) async => const Right(
        AppSession(
          user: AppUser(id: 'user-1', email: 'a@b.c'),
        ),
      ),
    );
    when(
      () => weights.getCached('user-1'),
    ).thenAnswer((_) async => const Right(null));
    when(
      () => weights.fetch('user-1'),
    ).thenAnswer((_) async => const Right(null));
  });

  group('load', () {
    blocTest<BodyWeightCubit, BodyWeightState>(
      'a fresh phone copy opens the Game side at once',
      setUp: () {
        when(
          () => weights.getCached('user-1'),
        ).thenAnswer((_) async => Right(fresh));
        when(
          () => weights.fetch('user-1'),
        ).thenAnswer((_) async => Right(fresh));
      },
      build: build,
      act: (BodyWeightCubit cubit) => cubit.load(),
      expect: () => <BodyWeightState>[
        BodyWeightState(status: BodyWeightStatus.ready, weight: fresh),
      ],
    );

    blocTest<BodyWeightCubit, BodyWeightState>(
      'a stale phone copy asks the server, which has a fresh one',
      setUp: () {
        when(
          () => weights.getCached('user-1'),
        ).thenAnswer((_) async => Right(stale));
        when(
          () => weights.fetch('user-1'),
        ).thenAnswer((_) async => Right(fresh));
      },
      build: build,
      act: (BodyWeightCubit cubit) => cubit.load(),
      expect: () => <BodyWeightState>[
        BodyWeightState(weight: stale),
        BodyWeightState(status: BodyWeightStatus.ready, weight: fresh),
      ],
    );

    blocTest<BodyWeightCubit, BodyWeightState>(
      'a stale weight everywhere asks for a new one',
      setUp: () {
        when(
          () => weights.fetch('user-1'),
        ).thenAnswer((_) async => Right(stale));
      },
      build: build,
      act: (BodyWeightCubit cubit) => cubit.load(),
      expect: () => <BodyWeightState>[
        const BodyWeightState(),
        BodyWeightState(status: BodyWeightStatus.needed, weight: stale),
      ],
    );

    blocTest<BodyWeightCubit, BodyWeightState>(
      'no weight and offline asks for one',
      setUp: () {
        when(
          () => weights.fetch('user-1'),
        ).thenAnswer((_) async => const Left(NetworkSyncFailure('no route')));
      },
      build: build,
      act: (BodyWeightCubit cubit) => cubit.load(),
      expect: () => <BodyWeightState>[
        const BodyWeightState(),
        const BodyWeightState(status: BodyWeightStatus.needed),
      ],
    );
  });

  group('recheckAge', () {
    blocTest<BodyWeightCubit, BodyWeightState>(
      'closes the Game side once the weight passes 60 days',
      build: build,
      seed: () =>
          BodyWeightState(status: BodyWeightStatus.ready, weight: stale),
      act: (BodyWeightCubit cubit) => cubit.recheckAge(),
      expect: () => <BodyWeightState>[
        BodyWeightState(status: BodyWeightStatus.needed, weight: stale),
      ],
      verify: (_) => verifyZeroInteractions(weights),
    );

    blocTest<BodyWeightCubit, BodyWeightState>(
      'leaves a fresh weight open',
      build: build,
      seed: () =>
          BodyWeightState(status: BodyWeightStatus.ready, weight: fresh),
      act: (BodyWeightCubit cubit) => cubit.recheckAge(),
      expect: () => <BodyWeightState>[],
    );

    blocTest<BodyWeightCubit, BodyWeightState>(
      'does nothing while the weight is still being checked',
      build: build,
      seed: () => BodyWeightState(weight: stale),
      act: (BodyWeightCubit cubit) => cubit.recheckAge(),
      expect: () => <BodyWeightState>[],
    );
  });

  group('save', () {
    blocTest<BodyWeightCubit, BodyWeightState>(
      'saves the weight as weighed now and opens the Game side',
      setUp: () {
        when(
          () => weights.save('user-1', any()),
        ).thenAnswer((_) async => Right(fresh));
      },
      build: build,
      seed: () => const BodyWeightState(status: BodyWeightStatus.needed),
      act: (BodyWeightCubit cubit) => cubit.save(82.5),
      expect: () => <BodyWeightState>[
        const BodyWeightState(status: BodyWeightStatus.needed, isSaving: true),
        BodyWeightState(status: BodyWeightStatus.ready, weight: fresh),
      ],
      verify: (_) {
        verify(
          () => weights.save(
            'user-1',
            BodyWeight(weightKg: 82.5, weighedAt: now),
          ),
        ).called(1);
      },
    );

    blocTest<BodyWeightCubit, BodyWeightState>(
      'keeps the hidden setting when the weight is re-entered',
      setUp: () {
        when(
          () => weights.save('user-1', any()),
        ).thenAnswer((_) async => Right(fresh));
      },
      build: build,
      seed: () => BodyWeightState(
        status: BodyWeightStatus.needed,
        weight: stale.copyWith(isVisible: false),
      ),
      act: (BodyWeightCubit cubit) => cubit.save(81),
      verify: (_) {
        verify(
          () => weights.save(
            'user-1',
            BodyWeight(weightKg: 81, weighedAt: now, isVisible: false),
          ),
        ).called(1);
      },
    );

    blocTest<BodyWeightCubit, BodyWeightState>(
      'offline: says so and stays where it was',
      setUp: () {
        when(
          () => weights.save('user-1', any()),
        ).thenAnswer((_) async => const Left(NetworkSyncFailure('no route')));
      },
      build: build,
      seed: () => const BodyWeightState(status: BodyWeightStatus.needed),
      act: (BodyWeightCubit cubit) => cubit.save(82.5),
      expect: () => <BodyWeightState>[
        const BodyWeightState(status: BodyWeightStatus.needed, isSaving: true),
        const BodyWeightState(
          status: BodyWeightStatus.needed,
          errorMessage: GameMessages.offlineEdit,
        ),
      ],
    );

    blocTest<BodyWeightCubit, BodyWeightState>(
      'refuses a weight outside 30-300 kg without asking the server',
      build: build,
      act: (BodyWeightCubit cubit) async {
        expect(await cubit.save(20), isFalse);
      },
      expect: () => <BodyWeightState>[],
      verify: (_) => verifyNever(() => weights.save(any(), any())),
    );
  });

  blocTest<BodyWeightCubit, BodyWeightState>(
    'setVisible hides the weight',
    setUp: () {
      when(
        () => weights.setVisible('user-1', false),
      ).thenAnswer((_) async => Right(fresh.copyWith(isVisible: false)));
    },
    build: build,
    seed: () => BodyWeightState(status: BodyWeightStatus.ready, weight: fresh),
    act: (BodyWeightCubit cubit) => cubit.setVisible(false),
    expect: () => <BodyWeightState>[
      BodyWeightState(
        status: BodyWeightStatus.ready,
        weight: fresh,
        isSaving: true,
      ),
      BodyWeightState(
        status: BodyWeightStatus.ready,
        weight: fresh.copyWith(isVisible: false),
      ),
    ],
  );

  test('a failure other than offline shows its own message', () {
    expect(
      GameMessages.forEdit(const ServerFailure('Weight too high')),
      'Weight too high',
    );
  });
}
