import 'dart:async';

import 'package:dartz/dartz.dart' show Either;
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/errors/failures.dart';
import '../../../core/time/clock.dart';
import '../../../domain/entities/app_session.dart';
import '../../../domain/entities/body_weight.dart';
import '../../../domain/repositories/app_session_repository.dart';
import '../../../domain/repositories/body_weight_repository.dart';
import 'game_messages.dart';

/// Whether the Game side can be used: it needs a body weight no older than
/// [BodyWeight.maxAge].
enum BodyWeightStatus {
  /// Checking the phone copy, then the server.
  loading,

  /// Missing or too old: the Game side shows the weight form.
  needed,

  /// Fresh: the Game pages are open.
  ready,
}

class BodyWeightState extends Equatable {
  const BodyWeightState({
    this.status = BodyWeightStatus.loading,
    this.weight,
    this.isSaving = false,
    this.errorMessage,
  });

  final BodyWeightStatus status;

  /// The last known weight, even when it is too old.
  final BodyWeight? weight;
  final bool isSaving;
  final String? errorMessage;

  BodyWeightState copyWith({
    BodyWeightStatus? status,
    BodyWeight? weight,
    bool? isSaving,
    String? errorMessage,
    bool clearErrorMessage = false,
  }) {
    return BodyWeightState(
      status: status ?? this.status,
      weight: weight ?? this.weight,
      isSaving: isSaving ?? this.isSaving,
      errorMessage: clearErrorMessage
          ? null
          : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  List<Object?> get props => <Object?>[status, weight, isSaving, errorMessage];
}

/// The signed-in player's body weight and the Game side's weight check.
class BodyWeightCubit extends Cubit<BodyWeightState> {
  BodyWeightCubit({
    required AppSessionRepository sessionRepository,
    required BodyWeightRepository repository,
    required Clock clock,
  }) : _sessionRepository = sessionRepository,
       _repository = repository,
       _clock = clock,
       super(const BodyWeightState());

  final AppSessionRepository _sessionRepository;
  final BodyWeightRepository _repository;
  final Clock _clock;

  /// Opens the Game side from the phone copy when it is fresh (and refreshes
  /// it from the server quietly); otherwise asks the server first.
  Future<void> load() async {
    final String? userId = await _userId();
    if (isClosed) return;
    if (userId == null) {
      emit(state.copyWith(status: BodyWeightStatus.needed));
      return;
    }

    final BodyWeight? cached = (await _repository.getCached(
      userId,
    )).fold((_) => null, (BodyWeight? weight) => weight);
    if (isClosed) return;

    if (cached != null && !cached.isStaleAt(_clock.now())) {
      emit(state.copyWith(status: BodyWeightStatus.ready, weight: cached));
      // Another phone may have changed it (or hidden it).
      final BodyWeight? remote = (await _repository.fetch(
        userId,
      )).fold((_) => null, (BodyWeight? weight) => weight);
      if (isClosed || remote == null) return;
      emit(state.copyWith(status: _statusFor(remote), weight: remote));
      return;
    }

    emit(state.copyWith(status: BodyWeightStatus.loading, weight: cached));
    final Either<Failure, BodyWeight?> result = await _repository.fetch(userId);
    if (isClosed) return;
    final BodyWeight? remote = result.fold((_) => null, (w) => w);
    emit(
      state.copyWith(
        status: remote == null ? BodyWeightStatus.needed : _statusFor(remote),
        weight: remote,
      ),
    );
  }

  /// Closes the Game pages again once the weight has passed
  /// [BodyWeight.maxAge]. [load] checks only when the cubit starts, and the
  /// app can stay open for days; this is called whenever the Game side comes
  /// back into view. Needs no connection.
  void recheckAge() {
    final BodyWeight? weight = state.weight;
    if (state.status != BodyWeightStatus.ready || weight == null) return;
    if (weight.isStaleAt(_clock.now())) {
      emit(state.copyWith(status: BodyWeightStatus.needed));
    }
  }

  /// Saves [weightKg] as weighed now, restarting the 60-day clock. Returns
  /// whether it was saved; otherwise [BodyWeightState.errorMessage] says why.
  Future<bool> save(double weightKg) async {
    if (!BodyWeight.isAllowedKg(weightKg)) return false;
    final String? userId = await _userId();
    if (isClosed || userId == null) return false;

    emit(state.copyWith(isSaving: true, clearErrorMessage: true));
    final result = await _repository.save(
      userId,
      BodyWeight(
        weightKg: weightKg,
        weighedAt: _clock.now().toUtc(),
        isVisible: state.weight?.isVisible ?? true,
      ),
    );
    if (isClosed) return false;

    return result.fold(
      (Failure failure) {
        emit(
          state.copyWith(
            isSaving: false,
            errorMessage: GameMessages.forEdit(failure),
          ),
        );
        return false;
      },
      (BodyWeight saved) {
        emit(
          state.copyWith(
            status: BodyWeightStatus.ready,
            weight: saved,
            isSaving: false,
          ),
        );
        return true;
      },
    );
  }

  /// Shows or hides the weight from other players.
  Future<void> setVisible(bool isVisible) async {
    final String? userId = await _userId();
    if (isClosed || userId == null || state.weight == null) return;

    emit(state.copyWith(isSaving: true, clearErrorMessage: true));
    final result = await _repository.setVisible(userId, isVisible);
    if (isClosed) return;

    result.fold(
      (Failure failure) => emit(
        state.copyWith(
          isSaving: false,
          errorMessage: GameMessages.forEdit(failure),
        ),
      ),
      (BodyWeight saved) =>
          emit(state.copyWith(weight: saved, isSaving: false)),
    );
  }

  void clearError() {
    if (state.errorMessage == null) return;
    emit(state.copyWith(clearErrorMessage: true));
  }

  BodyWeightStatus _statusFor(BodyWeight weight) =>
      weight.isStaleAt(_clock.now())
      ? BodyWeightStatus.needed
      : BodyWeightStatus.ready;

  Future<String?> _userId() async {
    final result = await _sessionRepository.getCurrentSession();
    return result.fold((_) => null, (AppSession session) => session.user.id);
  }
}
