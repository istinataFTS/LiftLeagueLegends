import 'package:bloc_test/bloc_test.dart';
import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/errors/sync_failures.dart';
import 'package:fitness_tracker/domain/entities/career_records.dart';
import 'package:fitness_tracker/domain/entities/personal_record.dart';
import 'package:fitness_tracker/domain/entities/user_profile.dart';
import 'package:fitness_tracker/domain/repositories/body_weight_repository.dart';
import 'package:fitness_tracker/domain/repositories/player_records_repository.dart';
import 'package:fitness_tracker/domain/repositories/user_profile_repository.dart';
import 'package:fitness_tracker/domain/usecases/workout_sets/get_personal_records.dart';
import 'package:fitness_tracker/features/game/application/game_messages.dart';
import 'package:fitness_tracker/features/game/application/player_career_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockUserProfileRepository extends Mock
    implements UserProfileRepository {}

class _MockBodyWeightRepository extends Mock implements BodyWeightRepository {}

class _MockPlayerRecordsRepository extends Mock
    implements PlayerRecordsRepository {}

class _MockGetPersonalRecords extends Mock implements GetPersonalRecords {}

void main() {
  late _MockUserProfileRepository profiles;
  late _MockBodyWeightRepository weights;
  late _MockPlayerRecordsRepository records;
  late _MockGetPersonalRecords mine;

  final UserProfile bob = UserProfile(
    id: 'user-2',
    username: 'bob',
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );
  PersonalRecord record(String name, double kg, int reps) => PersonalRecord(
    exerciseName: name,
    weightKg: kg,
    reps: reps,
    performedAt: DateTime(2026, 12),
  );

  PlayerCareerCubit build() => PlayerCareerCubit(
    userProfileRepository: profiles,
    bodyWeightRepository: weights,
    playerRecordsRepository: records,
    getPersonalRecords: mine,
  );

  setUp(() {
    profiles = _MockUserProfileRepository();
    weights = _MockBodyWeightRepository();
    records = _MockPlayerRecordsRepository();
    mine = _MockGetPersonalRecords();
    when(
      () => profiles.getProfileById('user-2'),
    ).thenAnswer((_) async => Right(bob));
    when(
      () => weights.fetchVisibleKgFor('user-2'),
    ).thenAnswer((_) async => const Right(90.0));
    when(
      () => records.fetchFor('user-2'),
    ).thenAnswer((_) async => Right(<PersonalRecord>[record('Squat', 160, 3)]));
    when(
      () => mine(),
    ).thenAnswer((_) async => Right(<PersonalRecord>[record('squat', 140, 5)]));
  });

  blocTest<PlayerCareerCubit, PlayerCareerState>(
    'loads their profile, weight and PRs, with the user\'s beside them',
    build: build,
    act: (PlayerCareerCubit cubit) => cubit.load('user-2'),
    expect: () => <PlayerCareerState>[
      const PlayerCareerState(),
      PlayerCareerState(
        status: PlayerCareerStatus.ready,
        profile: bob,
        visibleWeightKg: 90,
        theirs: CareerRecords(<PersonalRecord>[record('Squat', 160, 3)]),
        mine: CareerRecords(<PersonalRecord>[record('squat', 140, 5)]),
      ),
    ],
  );

  blocTest<PlayerCareerCubit, PlayerCareerState>(
    'a hidden weight is just missing',
    setUp: () {
      when(
        () => weights.fetchVisibleKgFor('user-2'),
      ).thenAnswer((_) async => const Right(null));
    },
    build: build,
    act: (PlayerCareerCubit cubit) => cubit.load('user-2'),
    verify: (PlayerCareerCubit cubit) {
      expect(cubit.state.status, PlayerCareerStatus.ready);
      expect(cubit.state.visibleWeightKg, isNull);
    },
  );

  blocTest<PlayerCareerCubit, PlayerCareerState>(
    'offline says so',
    setUp: () {
      when(
        () => records.fetchFor('user-2'),
      ).thenAnswer((_) async => const Left(NetworkSyncFailure('no route')));
    },
    build: build,
    act: (PlayerCareerCubit cubit) => cubit.load('user-2'),
    expect: () => <PlayerCareerState>[
      const PlayerCareerState(),
      const PlayerCareerState(
        status: PlayerCareerStatus.error,
        errorMessage: GameMessages.playerOffline,
      ),
    ],
  );

  blocTest<PlayerCareerCubit, PlayerCareerState>(
    'a player who no longer exists',
    setUp: () {
      when(
        () => profiles.getProfileById('user-2'),
      ).thenAnswer((_) async => const Right(null));
    },
    build: build,
    act: (PlayerCareerCubit cubit) => cubit.load('user-2'),
    expect: () => <PlayerCareerState>[
      const PlayerCareerState(),
      const PlayerCareerState(
        status: PlayerCareerStatus.error,
        errorMessage: GameMessages.playerNotFound,
      ),
    ],
  );
}
