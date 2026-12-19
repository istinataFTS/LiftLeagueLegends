import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/errors/failures.dart';
import 'package:fitness_tracker/core/errors/sync_failures.dart';
import 'package:fitness_tracker/domain/entities/app_session.dart';
import 'package:fitness_tracker/domain/entities/app_user.dart';
import 'package:fitness_tracker/domain/entities/user_profile_summary.dart';
import 'package:fitness_tracker/domain/repositories/app_session_repository.dart';
import 'package:fitness_tracker/domain/repositories/user_profile_repository.dart';
import 'package:fitness_tracker/features/game/application/player_search_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockSessionRepository extends Mock implements AppSessionRepository {}

class _MockUserProfileRepository extends Mock
    implements UserProfileRepository {}

void main() {
  late _MockSessionRepository sessions;
  late _MockUserProfileRepository profiles;

  const UserProfileSummary me = UserProfileSummary(
    id: 'user-1',
    username: 'marin',
  );
  const UserProfileSummary bob = UserProfileSummary(
    id: 'user-2',
    username: 'mario',
  );

  PlayerSearchCubit build() => PlayerSearchCubit(
    sessionRepository: sessions,
    userProfileRepository: profiles,
    debounce: const Duration(milliseconds: 20),
  );

  setUp(() {
    sessions = _MockSessionRepository();
    profiles = _MockUserProfileRepository();
    when(() => sessions.getCurrentSession()).thenAnswer(
      (_) async => const Right(
        AppSession(
          user: AppUser(id: 'user-1', email: 'a@b.c'),
        ),
      ),
    );
    when(
      () => profiles.searchByUsername(any()),
    ).thenAnswer((_) async => const Right(<UserProfileSummary>[me, bob]));
  });

  blocTest<PlayerSearchCubit, PlayerSearchState>(
    'one letter is too short and asks nothing',
    build: build,
    act: (PlayerSearchCubit cubit) => cubit.queryChanged('m'),
    wait: const Duration(milliseconds: 50),
    expect: () => <PlayerSearchState>[
      const PlayerSearchState(query: 'm', status: PlayerSearchStatus.tooShort),
    ],
    verify: (_) => verifyNever(() => profiles.searchByUsername(any())),
  );

  blocTest<PlayerSearchCubit, PlayerSearchState>(
    'searches once after typing pauses and leaves the user out',
    build: build,
    act: (PlayerSearchCubit cubit) {
      cubit
        ..queryChanged('ma')
        ..queryChanged('mar');
    },
    wait: const Duration(milliseconds: 50),
    expect: () => <PlayerSearchState>[
      const PlayerSearchState(
        query: 'ma',
        status: PlayerSearchStatus.searching,
      ),
      const PlayerSearchState(
        query: 'mar',
        status: PlayerSearchStatus.searching,
      ),
      const PlayerSearchState(
        query: 'mar',
        status: PlayerSearchStatus.results,
        results: <UserProfileSummary>[bob],
      ),
    ],
    verify: (_) {
      verify(() => profiles.searchByUsername('mar')).called(1);
      verifyNever(() => profiles.searchByUsername('ma'));
    },
  );

  blocTest<PlayerSearchCubit, PlayerSearchState>(
    'only the user themselves found is no results',
    setUp: () {
      when(
        () => profiles.searchByUsername(any()),
      ).thenAnswer((_) async => const Right(<UserProfileSummary>[me]));
    },
    build: build,
    act: (PlayerSearchCubit cubit) => cubit.queryChanged('marin'),
    wait: const Duration(milliseconds: 50),
    expect: () => <PlayerSearchState>[
      const PlayerSearchState(
        query: 'marin',
        status: PlayerSearchStatus.searching,
      ),
      const PlayerSearchState(query: 'marin', status: PlayerSearchStatus.empty),
    ],
  );

  group('an answer for an older query', () {
    late Completer<Either<Failure, List<UserProfileSummary>>> slow;

    blocTest<PlayerSearchCubit, PlayerSearchState>(
      'is dropped when it arrives after the newer one',
      setUp: () {
        slow = Completer<Either<Failure, List<UserProfileSummary>>>();
        when(
          () => profiles.searchByUsername('ma'),
        ).thenAnswer((_) => slow.future);
        when(
          () => profiles.searchByUsername('mar'),
        ).thenAnswer((_) async => const Right(<UserProfileSummary>[bob]));
      },
      build: build,
      act: (PlayerSearchCubit cubit) async {
        cubit.queryChanged('ma');
        await Future<void>.delayed(const Duration(milliseconds: 30));
        cubit.queryChanged('mar');
        await Future<void>.delayed(const Duration(milliseconds: 30));
        slow.complete(const Right(<UserProfileSummary>[]));
      },
      wait: const Duration(milliseconds: 20),
      verify: (PlayerSearchCubit cubit) {
        expect(cubit.state.query, 'mar');
        expect(cubit.state.status, PlayerSearchStatus.results);
        expect(cubit.state.results, <UserProfileSummary>[bob]);
      },
    );
  });

  blocTest<PlayerSearchCubit, PlayerSearchState>(
    'offline says so',
    setUp: () {
      when(
        () => profiles.searchByUsername(any()),
      ).thenAnswer((_) async => const Left(NetworkSyncFailure('no route')));
    },
    build: build,
    act: (PlayerSearchCubit cubit) => cubit.queryChanged('mar'),
    wait: const Duration(milliseconds: 50),
    expect: () => <PlayerSearchState>[
      const PlayerSearchState(
        query: 'mar',
        status: PlayerSearchStatus.searching,
      ),
      const PlayerSearchState(query: 'mar', status: PlayerSearchStatus.offline),
    ],
  );

  blocTest<PlayerSearchCubit, PlayerSearchState>(
    'clearing the field goes back to idle and cancels the search',
    build: build,
    act: (PlayerSearchCubit cubit) {
      cubit
        ..queryChanged('mar')
        ..clear();
    },
    wait: const Duration(milliseconds: 50),
    expect: () => <PlayerSearchState>[
      const PlayerSearchState(
        query: 'mar',
        status: PlayerSearchStatus.searching,
      ),
      const PlayerSearchState(),
    ],
    verify: (_) => verifyNever(() => profiles.searchByUsername(any())),
  );
}
