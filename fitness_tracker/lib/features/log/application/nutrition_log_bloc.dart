import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/bloc/bloc_effects_mixin.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/time/clock.dart';
import '../../../core/time/system_clock.dart';
import '../../../core/utils/week_date_utils.dart';
import '../../../domain/entities/nutrition_log.dart';
import '../../../domain/usecases/nutrition_logs/add_nutrition_log.dart';
import '../../../domain/usecases/nutrition_logs/delete_nutrition_log.dart';
import '../../../domain/usecases/nutrition_logs/get_daily_macros.dart';
import '../../../domain/usecases/nutrition_logs/get_logs_for_date.dart';
import '../../../domain/usecases/nutrition_logs/update_nutrition_log.dart';

// ==================== Events ====================

abstract class NutritionLogEvent extends Equatable {
  const NutritionLogEvent();

  @override
  List<Object?> get props => [];
}

class LoadDailyLogsEvent extends NutritionLogEvent {
  final DateTime date;

  const LoadDailyLogsEvent(this.date);

  @override
  List<Object?> get props => [date];
}

class AddNutritionLogEvent extends NutritionLogEvent {
  final NutritionLog log;

  const AddNutritionLogEvent(this.log);

  @override
  List<Object?> get props => [log];
}

class UpdateNutritionLogEvent extends NutritionLogEvent {
  final NutritionLog log;

  const UpdateNutritionLogEvent(this.log);

  @override
  List<Object?> get props => [log];
}

class DeleteNutritionLogEvent extends NutritionLogEvent {
  final String id;

  const DeleteNutritionLogEvent(this.id);

  @override
  List<Object?> get props => [id];
}

class RefreshDailyLogsEvent extends NutritionLogEvent {
  final DateTime date;

  const RefreshDailyLogsEvent(this.date);

  @override
  List<Object?> get props => [date];
}

/// Re-reads the day already on screen, without a loading state. Dispatched
/// by the app's sync-completion listener after a sync. Ignored until a day
/// has been loaded and while one is loading; a failed read keeps what is
/// shown.
class RefreshCurrentDayLogsEvent extends NutritionLogEvent {
  const RefreshCurrentDayLogsEvent();
}

/// Loads today unless the bloc already holds it; otherwise does nothing,
/// without a read. Sent only by the screens that show today, while they are
/// on screen: the shell entering its Log tab, and the Macros and Meal tabs
/// rebuilt by their page. A tab kept alive across midnight catches up
/// without waiting for a sync, and a past day a History sheet loaded is
/// replaced once that sheet has closed and the Log tab is back. A sheet is
/// modal, so this never runs while one shows its day.
class CatchUpToTodayEvent extends NutritionLogEvent {
  const CatchUpToTodayEvent();
}

// ==================== States ====================

abstract class NutritionLogState extends Equatable {
  const NutritionLogState();

  @override
  List<Object?> get props => [];
}

class NutritionLogInitial extends NutritionLogState {}

class NutritionLogLoading extends NutritionLogState {}

class DailyLogsLoaded extends NutritionLogState {
  final DateTime date;
  final List<NutritionLog> logs;
  final Map<String, double> dailyMacros;

  const DailyLogsLoaded({
    required this.date,
    required this.logs,
    required this.dailyMacros,
  });

  double get totalProtein => dailyMacros['protein'] ?? 0.0;
  double get totalCarbs => dailyMacros['carbs'] ?? 0.0;
  double get totalFats => dailyMacros['fats'] ?? 0.0;
  double get totalCalories => dailyMacros['calories'] ?? 0.0;

  @override
  List<Object?> get props => [date, logs, dailyMacros];
}

class NutritionLogError extends NutritionLogState {
  final String message;

  const NutritionLogError(this.message);

  @override
  List<Object?> get props => [message];
}

// ==================== Effects ====================

abstract class NutritionLogUiEffect {
  const NutritionLogUiEffect();
}

class NutritionLogSuccessEffect extends NutritionLogUiEffect {
  final String message;

  const NutritionLogSuccessEffect(this.message);
}

/// Emitted alongside [NutritionLogError] state when a mutation fails.
/// Emitted when a nutrition mutation fails, so the UI can surface the error
/// separately from the state channel.
class NutritionMutationFailedEffect extends NutritionLogUiEffect {
  const NutritionMutationFailedEffect(this.message);

  final String message;
}

// ==================== BLoC ====================

class NutritionLogBloc extends Bloc<NutritionLogEvent, NutritionLogState>
    with BlocEffectsMixin<NutritionLogState, NutritionLogUiEffect> {
  final GetLogsForDate getLogsForDate;
  final AddNutritionLog addNutritionLog;
  final UpdateNutritionLog updateNutritionLog;
  final DeleteNutritionLog deleteNutritionLog;
  final GetDailyMacros getDailyMacros;

  final Clock _clock;

  DateTime _currentDate = DateTime.now();

  /// Whether the day shown was today when it was loaded. The shell keeps the
  /// Log tabs alive, so the bloc can still hold yesterday after midnight; a
  /// refresh then moves on to the new today. A day asked for explicitly (a
  /// Log page opened for a past day) stays put.
  bool _showsToday = false;

  NutritionLogBloc({
    required this.getLogsForDate,
    required this.addNutritionLog,
    required this.updateNutritionLog,
    required this.deleteNutritionLog,
    required this.getDailyMacros,
    Clock clock = const SystemClock(),
  }) : _clock = clock,
       super(NutritionLogInitial()) {
    on<LoadDailyLogsEvent>(_onLoadDailyLogs);
    on<AddNutritionLogEvent>(_onAddNutritionLog);
    on<UpdateNutritionLogEvent>(_onUpdateNutritionLog);
    on<DeleteNutritionLogEvent>(_onDeleteNutritionLog);
    on<RefreshDailyLogsEvent>(_onRefreshDailyLogs);
    on<RefreshCurrentDayLogsEvent>(_onRefreshCurrentDayLogs);
    on<CatchUpToTodayEvent>(_onCatchUpToToday);
  }

  Future<void> _onLoadDailyLogs(
    LoadDailyLogsEvent event,
    Emitter<NutritionLogState> emit,
  ) async {
    emit(NutritionLogLoading());
    _setShownDay(event.date);
    await _loadDay(event.date, emit);
  }

  /// Reloads the day the entry was logged to, not the day loaded last. They
  /// differ when a Log tab that opened before midnight logs after it: the
  /// entry lands on the new day, and that day is the one to show. A failed
  /// write leaves the shown day as it was.
  Future<void> _onAddNutritionLog(
    AddNutritionLogEvent event,
    Emitter<NutritionLogState> emit,
  ) async {
    await _performNutritionMutation(
      emit,
      action: () => addNutritionLog(event.log),
      successMessage: 'Nutrition log added successfully',
      reloadDate: event.log.loggedAt,
    );
  }

  Future<void> _onUpdateNutritionLog(
    UpdateNutritionLogEvent event,
    Emitter<NutritionLogState> emit,
  ) async {
    await _performNutritionMutation(
      emit,
      action: () => updateNutritionLog(event.log),
      successMessage: 'Nutrition log updated successfully',
    );
  }

  Future<void> _onDeleteNutritionLog(
    DeleteNutritionLogEvent event,
    Emitter<NutritionLogState> emit,
  ) async {
    await _performNutritionMutation(
      emit,
      action: () => deleteNutritionLog(event.id),
      successMessage: 'Nutrition log deleted successfully',
    );
  }

  Future<void> _onRefreshDailyLogs(
    RefreshDailyLogsEvent event,
    Emitter<NutritionLogState> emit,
  ) async {
    _setShownDay(event.date);
    await _loadDay(event.date, emit);
  }

  Future<void> _onRefreshCurrentDayLogs(
    RefreshCurrentDayLogsEvent event,
    Emitter<NutritionLogState> emit,
  ) async {
    if (state is NutritionLogInitial || state is NutritionLogLoading) {
      return;
    }

    final DateTime now = _clock.now();
    if (_dayHasTurned(now)) _currentDate = now;
    await _loadDay(_currentDate, emit, keepContentOnFailure: true);
  }

  Future<void> _onCatchUpToToday(
    CatchUpToTodayEvent event,
    Emitter<NutritionLogState> emit,
  ) async {
    if (state is NutritionLogInitial || state is NutritionLogLoading) {
      return;
    }

    final DateTime now = _clock.now();
    if (WeekDateUtils.isSameDay(_currentDate, now)) return;
    _setShownDay(now);
    await _loadDay(_currentDate, emit, keepContentOnFailure: true);
  }

  bool _dayHasTurned(DateTime now) =>
      _showsToday && !WeekDateUtils.isSameDay(_currentDate, now);

  void _setShownDay(DateTime date) {
    _currentDate = date;
    _showsToday = WeekDateUtils.isSameDay(date, _clock.now());
  }

  Future<void> _performNutritionMutation(
    Emitter<NutritionLogState> emit, {
    required Future<dynamic> Function() action,
    required String successMessage,
    DateTime? reloadDate,
  }) async {
    final result = await action();

    await result.fold(
      (failure) async {
        emit(NutritionLogError(failure.message));
        emitEffect(NutritionMutationFailedEffect(failure.message));
      },
      (_) async {
        if (reloadDate != null) _setShownDay(reloadDate);
        await _loadDay(_currentDate, emit);
        emitEffect(NutritionLogSuccessEffect(successMessage));
      },
    );
  }

  Future<void> _loadDay(
    DateTime date,
    Emitter<NutritionLogState> emit, {
    bool keepContentOnFailure = false,
  }) async {
    final logsResult = await getLogsForDate(date);

    await logsResult.fold(
      (failure) async =>
          _onLoadFailure(failure.message, emit, keepContentOnFailure),
      (logs) async {
        final macrosResult = await getDailyMacros(date);

        macrosResult.fold(
          (failure) =>
              _onLoadFailure(failure.message, emit, keepContentOnFailure),
          (macros) => emit(
            DailyLogsLoaded(date: date, logs: logs, dailyMacros: macros),
          ),
        );
      },
    );
  }

  void _onLoadFailure(
    String message,
    Emitter<NutritionLogState> emit,
    bool keepContentOnFailure,
  ) {
    if (keepContentOnFailure) {
      AppLogger.warning(
        'Refreshing the shown day failed — $message; keeping it on screen',
        category: 'nutrition_log_bloc',
      );
      return;
    }

    emit(NutritionLogError(message));
  }
}
