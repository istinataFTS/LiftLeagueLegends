import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/errors/failures.dart';
import '../../../core/errors/sync_failures.dart';
import '../../../domain/entities/career_records.dart';
import '../../../domain/entities/personal_record.dart';
import '../../../domain/entities/user_profile.dart';
import '../../../domain/repositories/body_weight_repository.dart';
import '../../../domain/repositories/player_records_repository.dart';
import '../../../domain/repositories/user_profile_repository.dart';
import '../../../domain/usecases/workout_sets/get_personal_records.dart';
import 'game_messages.dart';

enum PlayerCareerStatus { loading, ready, error }

class PlayerCareerState extends Equatable {
  const PlayerCareerState({
    this.status = PlayerCareerStatus.loading,
    this.profile,
    this.visibleWeightKg,
    this.theirs = CareerRecords.empty,
    this.mine = CareerRecords.empty,
    this.errorMessage,
  });

  final PlayerCareerStatus status;
  final UserProfile? profile;

  /// Null when they hide it (or never set it).
  final double? visibleWeightKg;
  final CareerRecords theirs;

  /// The signed-in user's own records, shown beside theirs.
  final CareerRecords mine;
  final String? errorMessage;

  @override
  List<Object?> get props => <Object?>[
    status,
    profile,
    visibleWeightKg,
    theirs,
    mine,
    errorMessage,
  ];
}

/// Another player's Career, with the signed-in user's PRs to compare.
class PlayerCareerCubit extends Cubit<PlayerCareerState> {
  PlayerCareerCubit({
    required UserProfileRepository userProfileRepository,
    required BodyWeightRepository bodyWeightRepository,
    required PlayerRecordsRepository playerRecordsRepository,
    required GetPersonalRecords getPersonalRecords,
  }) : _userProfileRepository = userProfileRepository,
       _bodyWeightRepository = bodyWeightRepository,
       _playerRecordsRepository = playerRecordsRepository,
       _getPersonalRecords = getPersonalRecords,
       super(const PlayerCareerState());

  final UserProfileRepository _userProfileRepository;
  final BodyWeightRepository _bodyWeightRepository;
  final PlayerRecordsRepository _playerRecordsRepository;
  final GetPersonalRecords _getPersonalRecords;

  Future<void> load(String userId) async {
    emit(const PlayerCareerState());

    final profileFuture = _userProfileRepository.getProfileById(userId);
    final weightFuture = _bodyWeightRepository.fetchVisibleKgFor(userId);
    final recordsFuture = _playerRecordsRepository.fetchFor(userId);
    final mineFuture = _getPersonalRecords();

    final profileResult = await profileFuture;
    final weightResult = await weightFuture;
    final recordsResult = await recordsFuture;
    final mineResult = await mineFuture;
    if (isClosed) return;

    final Failure? failure =
        profileResult.fold((Failure f) => f, (_) => null) ??
        recordsResult.fold((Failure f) => f, (_) => null);
    if (failure != null) {
      emit(
        PlayerCareerState(
          status: PlayerCareerStatus.error,
          errorMessage: failure is NetworkSyncFailure
              ? GameMessages.playerOffline
              : failure.message,
        ),
      );
      return;
    }

    final UserProfile? profile = profileResult.getOrElse(() => null);
    if (profile == null) {
      emit(
        const PlayerCareerState(
          status: PlayerCareerStatus.error,
          errorMessage: GameMessages.playerNotFound,
        ),
      );
      return;
    }

    emit(
      PlayerCareerState(
        status: PlayerCareerStatus.ready,
        profile: profile,
        visibleWeightKg: weightResult.getOrElse(() => null),
        theirs: CareerRecords(
          recordsResult.getOrElse(() => const <PersonalRecord>[]),
        ),
        mine: CareerRecords(
          mineResult.getOrElse(() => const <PersonalRecord>[]),
        ),
      ),
    );
  }
}
