import 'dart:async';

import 'package:dartz/dartz.dart' show Either;
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/errors/failures.dart';
import '../../../core/errors/sync_failures.dart';
import '../../../domain/entities/fatigue_adjustment.dart';
import '../../../domain/fatigue/adjustment_rules.dart';
import '../../../domain/fatigue/muscle_fatigue.dart';
import '../../../domain/repositories/app_session_repository.dart';
import '../../../domain/repositories/fatigue_adjustment_repository.dart';
import '../../../domain/usecases/fatigue/get_muscle_fatigue.dart';

/// What the Adjust sheet says when a change isn't saved.
class FatigueMessages {
  const FatigueMessages._();

  static const String offline = "You're offline — connect to change fatigue.";
  static const String saveFailed = "Couldn't save the change. Try again.";
  static const String usedThisWeek =
      'Not saved: this muscle was already changed this week.';
}

class FatigueAdjustmentState extends Equatable {
  const FatigueAdjustmentState({
    this.isLoading = true,
    this.report,
    this.options = const <String, AdjustmentOption>{},
    this.isSaving = false,
    this.errorMessage,
    this.changed = false,
  });

  final bool isLoading;
  final FatigueReport? report;
  final Map<String, AdjustmentOption> options;
  final bool isSaving;
  final String? errorMessage;

  /// An adjustment was saved, or one from another phone came in, while the
  /// sheet was open: the figure behind it is out of date.
  final bool changed;

  FatigueAdjustmentState copyWith({
    bool? isLoading,
    FatigueReport? report,
    Map<String, AdjustmentOption>? options,
    bool? isSaving,
    String? errorMessage,
    bool clearErrorMessage = false,
    bool? changed,
  }) {
    return FatigueAdjustmentState(
      isLoading: isLoading ?? this.isLoading,
      report: report ?? this.report,
      options: options ?? this.options,
      isSaving: isSaving ?? this.isSaving,
      errorMessage: clearErrorMessage
          ? null
          : (errorMessage ?? this.errorMessage),
      changed: changed ?? this.changed,
    );
  }

  @override
  List<Object?> get props => <Object?>[
    isLoading,
    report,
    options,
    isSaving,
    errorMessage,
    changed,
  ];
}

/// The Adjust sheet behind the Home figure (design rule 5).
class FatigueAdjustmentCubit extends Cubit<FatigueAdjustmentState> {
  FatigueAdjustmentCubit({
    required AppSessionRepository sessionRepository,
    required FatigueAdjustmentRepository repository,
    required GetMuscleFatigue getMuscleFatigue,
  }) : _sessionRepository = sessionRepository,
       _repository = repository,
       _getMuscleFatigue = getMuscleFatigue,
       super(const FatigueAdjustmentState());

  final AppSessionRepository _sessionRepository;
  final FatigueAdjustmentRepository _repository;
  final GetMuscleFatigue _getMuscleFatigue;

  Future<bool>? _saving;

  /// Shows the phone's numbers at once, then fetches adjustments made on
  /// another phone and shows them too.
  Future<void> load() async {
    await _reload();
    final String? userId = await _userId();
    if (isClosed || userId == null) return;
    await _fetchAndReload(userId);
  }

  /// Saves [deltaPoints] for [muscle]. Returns whether it was saved;
  /// otherwise [FatigueAdjustmentState.errorMessage] says why.
  Future<bool> adjust(String muscle, int deltaPoints) async {
    final AdjustmentOption? option = state.options[muscle];
    if (isClosed || state.isSaving || option == null) return false;
    if (!option.allows(deltaPoints)) {
      // The range moved while the player was picking: another phone's change
      // arrived.
      emit(state.copyWith(errorMessage: _refusal(muscle)));
      return false;
    }
    emit(state.copyWith(isSaving: true, clearErrorMessage: true));
    final Future<bool> saving = _save(muscle, deltaPoints);
    _saving = saving;
    return saving;
  }

  /// The sheet closed: waits for a change still being saved, closes the
  /// cubit, and returns [FatigueAdjustmentState.changed].
  Future<bool> finish() async {
    await _saving;
    final bool changed = state.changed;
    await close();
    return changed;
  }

  Future<bool> _save(String muscle, int deltaPoints) async {
    final String? userId = await _userId();
    if (isClosed) return false;
    if (userId == null) {
      emit(
        state.copyWith(
          isSaving: false,
          errorMessage: FatigueMessages.saveFailed,
        ),
      );
      return false;
    }
    final Either<Failure, FatigueAdjustment> result = await _repository.add(
      userId,
      muscle: muscle,
      deltaPoints: deltaPoints,
    );
    if (isClosed) return result.isRight();

    final Failure? failure = result.fold((Failure f) => f, (_) => null);
    if (failure == null) {
      emit(state.copyWith(changed: true));
      await _reload();
      if (!isClosed) emit(state.copyWith(isSaving: false));
      return true;
    }

    // The server allows one change a week, and another phone may have made
    // it. Or it saved this one and only the answer was lost on the way.
    await _fetchAndReload(userId);
    if (isClosed) return false;
    final bool answerLost = failure is NetworkSyncFailure;
    if (answerLost && _isUsed(muscle)) {
      emit(state.copyWith(isSaving: false));
      return true;
    }
    emit(
      state.copyWith(
        isSaving: false,
        errorMessage: answerLost ? FatigueMessages.offline : _refusal(muscle),
      ),
    );
    return false;
  }

  bool _isUsed(String muscle) =>
      state.options[muscle]?.block == AdjustmentBlock.usedRecently;

  String _refusal(String muscle) => _isUsed(muscle)
      ? FatigueMessages.usedThisWeek
      : FatigueMessages.saveFailed;

  Future<void> _fetchAndReload(String userId) async {
    final Either<Failure, List<FatigueAdjustment>> fetched = await _repository
        .fetch(userId);
    if (isClosed || fetched.isLeft()) return;
    final Map<String, DateTime?> before = _lastAdjusted;
    await _reload();
    if (isClosed || before.isEmpty) return;
    if (!mapEquals(before, _lastAdjusted)) emit(state.copyWith(changed: true));
  }

  Map<String, DateTime?> get _lastAdjusted => <String, DateTime?>{
    for (final MuscleFatigue m
        in state.report?.muscles.values ?? const <MuscleFatigue>[])
      m.muscle: m.lastAdjustedAt,
  };

  Future<void> _reload() async {
    final Either<Failure, FatigueReport> result = await _getMuscleFatigue();
    if (isClosed) return;
    result.fold(
      (Failure failure) =>
          emit(state.copyWith(isLoading: false, errorMessage: failure.message)),
      (FatigueReport report) => emit(
        state.copyWith(
          isLoading: false,
          // Only a failed first read leaves a message with no report.
          clearErrorMessage: state.report == null,
          report: report,
          options: <String, AdjustmentOption>{
            for (final MapEntry<String, MuscleFatigue> e
                in report.muscles.entries)
              e.key: AdjustmentRules.optionFor(e.value, report.at),
          },
        ),
      ),
    );
  }

  Future<String?> _userId() async =>
      (await _sessionRepository.getCurrentSession()).fold(
        (_) => null,
        (session) => session.user.id,
      );
}
