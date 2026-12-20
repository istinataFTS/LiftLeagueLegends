import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/errors/failures.dart';
import '../../../core/errors/sync_failures.dart';
import '../../../domain/entities/app_session.dart';
import '../../../domain/entities/user_profile_summary.dart';
import '../../../domain/repositories/app_session_repository.dart';
import '../../../domain/repositories/user_profile_repository.dart';

enum PlayerSearchStatus {
  /// Nothing typed: the Career shows its usual content.
  idle,

  /// One character: not searched yet.
  tooShort,
  searching,
  results,
  empty,
  offline,
  error,
}

class PlayerSearchState extends Equatable {
  const PlayerSearchState({
    this.query = '',
    this.status = PlayerSearchStatus.idle,
    this.results = const <UserProfileSummary>[],
  });

  final String query;
  final PlayerSearchStatus status;
  final List<UserProfileSummary> results;

  @override
  List<Object?> get props => <Object?>[query, status, results];
}

/// Finds other players by username as the user types.
class PlayerSearchCubit extends Cubit<PlayerSearchState> {
  PlayerSearchCubit({
    required AppSessionRepository sessionRepository,
    required UserProfileRepository userProfileRepository,
    this.debounce = const Duration(milliseconds: 300),
  }) : _sessionRepository = sessionRepository,
       _userProfileRepository = userProfileRepository,
       super(const PlayerSearchState());

  static const int minLength = 2;

  /// Typing pause before searching, so each keystroke is not a request.
  final Duration debounce;

  final AppSessionRepository _sessionRepository;
  final UserProfileRepository _userProfileRepository;
  Timer? _timer;

  @override
  Future<void> close() {
    _timer?.cancel();
    return super.close();
  }

  void queryChanged(String text) {
    _timer?.cancel();
    final String query = text.trim();
    if (query.isEmpty) {
      emit(const PlayerSearchState());
      return;
    }
    if (query.length < minLength) {
      emit(
        PlayerSearchState(query: query, status: PlayerSearchStatus.tooShort),
      );
      return;
    }

    emit(PlayerSearchState(query: query, status: PlayerSearchStatus.searching));
    _timer = Timer(debounce, () => unawaited(_search(query)));
  }

  void clear() => queryChanged('');

  Future<void> _search(String query) async {
    final String? ownId = (await _sessionRepository.getCurrentSession()).fold(
      (_) => null,
      (AppSession session) => session.user.id,
    );
    final result = await _userProfileRepository.searchByUsername(query);
    // A newer query has taken over while this one was in flight.
    if (isClosed || state.query != query) return;

    result.fold(
      (Failure failure) => emit(
        PlayerSearchState(
          query: query,
          status: failure is NetworkSyncFailure
              ? PlayerSearchStatus.offline
              : PlayerSearchStatus.error,
        ),
      ),
      (List<UserProfileSummary> found) {
        final List<UserProfileSummary> others = found
            .where((UserProfileSummary player) => player.id != ownId)
            .toList();
        emit(
          PlayerSearchState(
            query: query,
            status: others.isEmpty
                ? PlayerSearchStatus.empty
                : PlayerSearchStatus.results,
            results: others,
          ),
        );
      },
    );
  }
}
