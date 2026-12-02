import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/bloc/bloc_effects_mixin.dart';
import '../../../../core/constants/app_strings.dart';
import '../../../../core/constants/legacy_muscle_group_map.dart';
import '../../../../core/constants/muscle_groups.dart';
import '../../../../core/logging/app_logger.dart';
import '../../../../core/utils/week_date_utils.dart';
import '../../../../domain/entities/exercise.dart';
import '../../../../domain/entities/muscle_visual_data.dart';
import '../../../../domain/entities/time_period.dart';
import '../../../../domain/entities/workout_set.dart';
import '../../../../domain/usecases/muscle_stimulus/calculate_muscle_stimulus.dart';
import '../../../../domain/usecases/muscle_stimulus/get_muscle_visual_data.dart';
import '../../../../domain/usecases/workout_sets/add_workout_set.dart';
import '../../../../domain/usecases/workout_sets/get_exercise_personal_record.dart';
import '../../../../domain/usecases/workout_sets/get_weekly_sets.dart';
import 'exercise_insight.dart';

abstract class WorkoutEvent extends Equatable {
  const WorkoutEvent();

  @override
  List<Object?> get props => [];
}

class AddWorkoutSetEvent extends WorkoutEvent {
  final WorkoutSet workoutSet;

  const AddWorkoutSetEvent(this.workoutSet);

  @override
  List<Object?> get props => [workoutSet];
}

class LoadWeeklySetsEvent extends WorkoutEvent {
  const LoadWeeklySetsEvent();
}

class RefreshWeeklySetsEvent extends WorkoutEvent {
  const RefreshWeeklySetsEvent();
}

class SelectExerciseForInsightEvent extends WorkoutEvent {
  final Exercise exercise;

  const SelectExerciseForInsightEvent(this.exercise);

  @override
  List<Object?> get props => [exercise];
}

class ClearExerciseInsightEvent extends WorkoutEvent {
  const ClearExerciseInsightEvent();
}

abstract class WorkoutState extends Equatable {
  const WorkoutState();

  @override
  List<Object?> get props => [];
}

class WorkoutInitial extends WorkoutState {}

class WorkoutLoading extends WorkoutState {}

class WorkoutLoaded extends WorkoutState {
  final List<WorkoutSet> weeklySets;
  final ExerciseInsight? selectedInsight;

  const WorkoutLoaded(this.weeklySets, {this.selectedInsight});

  @override
  List<Object?> get props => [weeklySets, selectedInsight];
}

class WorkoutError extends WorkoutState {
  final String message;

  const WorkoutError(this.message);

  @override
  List<Object?> get props => [message];
}

abstract class WorkoutUiEffect {
  const WorkoutUiEffect();
}

/// Emitted alongside [WorkoutError] state when [AddWorkoutSetEvent] fails.
/// Emitted when a workout mutation fails, so the UI can surface the error
/// separately from the state channel.
class WorkoutMutationFailedEffect extends WorkoutUiEffect {
  const WorkoutMutationFailedEffect(this.message);

  final String message;
}

class WorkoutLoggedEffect extends WorkoutUiEffect {
  final String message;
  final List<String> affectedMuscles;

  /// True when the set was persisted but no muscle-group mapping could be
  /// applied (e.g. the exercise has no muscle factors seeded).  The UI
  /// should surface this as a non-fatal warning so users know why the
  /// body map did not light up for this set.
  final bool hadNoMuscleMapping;

  const WorkoutLoggedEffect({
    required this.message,
    required this.affectedMuscles,
    this.hadNoMuscleMapping = false,
  });
}

class WorkoutBloc extends Bloc<WorkoutEvent, WorkoutState>
    with BlocEffectsMixin<WorkoutState, WorkoutUiEffect> {
  final AddWorkoutSet addWorkoutSet;
  final GetWeeklySets getWeeklySets;
  final CalculateMuscleStimulus calculateMuscleStimulus;
  final GetMuscleVisualData getMuscleVisualData;
  final GetExercisePersonalRecord getExercisePersonalRecord;

  List<WorkoutSet> _cachedWeeklySets = [];
  Exercise? _selectedExercise;

  WorkoutBloc({
    required this.addWorkoutSet,
    required this.getWeeklySets,
    required this.calculateMuscleStimulus,
    required this.getMuscleVisualData,
    required this.getExercisePersonalRecord,
  }) : super(WorkoutInitial()) {
    on<AddWorkoutSetEvent>(_onAddWorkoutSet);
    on<LoadWeeklySetsEvent>(_onLoadWeeklySets);
    on<RefreshWeeklySetsEvent>(_onRefreshWeeklySets);
    on<SelectExerciseForInsightEvent>(_onSelectExerciseForInsight);
    on<ClearExerciseInsightEvent>(_onClearExerciseInsight);
  }

  Future<void> _onAddWorkoutSet(
    AddWorkoutSetEvent event,
    Emitter<WorkoutState> emit,
  ) async {
    final WorkoutSet newSet = event.workoutSet;
    final ExerciseInsight? insightBefore = _shownInsight;
    final WorkoutSet? recordBefore = insightBefore?.personalRecord;
    final bool isNewRecord =
        insightBefore != null &&
        insightBefore.exerciseId == newSet.exerciseId &&
        GetExercisePersonalRecord.beats(newSet, recordBefore);

    // Show the set straight away. No WorkoutLoading: the list, the count and
    // the PR badge stay on screen while the write runs behind them.
    // Only a set inside the loaded week joins the list; one logged to an
    // earlier day would appear and then vanish on the reload.
    if (_isInLoadedWeek(newSet)) {
      _cachedWeeklySets = <WorkoutSet>[newSet, ..._cachedWeeklySets];
    }
    emit(
      WorkoutLoaded(
        _cachedWeeklySets,
        selectedInsight: _withLocalTotals(
          insightBefore,
          personalRecord: isNewRecord ? newSet : recordBefore,
        ),
      ),
    );

    // addWorkoutSet saves the set and runs a full muscle-stimulus rebuild so
    // that every date's rolling weekly load (including today's) reflects the
    // newly-logged set, regardless of which date it was logged to.
    final addResult = await addWorkoutSet(newSet);

    await addResult.fold(
      (failure) async {
        // Take the set back out by id rather than restoring a snapshot, so a
        // set logged while this write ran stays on screen.
        final ExerciseInsight? shownInsight = _shownInsight;
        _cachedWeeklySets = _cachedWeeklySets
            .where((WorkoutSet set) => set.id != newSet.id)
            .toList();

        // WorkoutError surfaces the message (the Log tab shows it as a
        // snackbar); the reverted WorkoutLoaded right after puts the list
        // back on screen.
        emit(WorkoutError(failure.message));
        emitEffect(WorkoutMutationFailedEffect(failure.message));
        emit(
          WorkoutLoaded(
            _cachedWeeklySets,
            selectedInsight: _withLocalTotals(
              shownInsight,
              personalRecord: shownInsight?.personalRecord?.id == newSet.id
                  ? recordBefore
                  : shownInsight?.personalRecord,
            ),
          ),
        );
      },
      (_) async {
        // Derive which muscles the exercise targets for the UI notification.
        // The actual stimulus update is handled by the rebuild inside
        // AddWorkoutSet, so no separate DB write is needed here.
        final stimulusResult = await calculateMuscleStimulus.calculateForSet(
          exerciseId: newSet.exerciseId,
          sets: 1,
          intensity: newSet.intensity,
        );

        final affectedMuscles = stimulusResult.fold((failure) {
          AppLogger.warning(
            'calculateMuscleStimulus failed: ${failure.message}',
            category: 'workout',
          );
          return <String>[];
        }, (muscleStimuli) => muscleStimuli.keys.toList());

        final hadNoMuscleMapping = affectedMuscles.isEmpty;
        final message = hadNoMuscleMapping
            ? AppStrings.setLoggedNoMuscleMapping
            : AppStrings.setLogged;

        // The authoritative reload (no loading state). It is also the only
        // weekly reload after a log: AppDomainEffectsListener no longer
        // dispatches a second RefreshWeeklySetsEvent for WorkoutLoggedEffect.
        await _loadWeeklySetsData(emit);

        emitEffect(
          WorkoutLoggedEffect(
            message: message,
            affectedMuscles: affectedMuscles,
            hadNoMuscleMapping: hadNoMuscleMapping,
          ),
        );
      },
    );
  }

  Future<void> _onLoadWeeklySets(
    LoadWeeklySetsEvent event,
    Emitter<WorkoutState> emit,
  ) async {
    await _loadWeeklySetsData(emit, showLoading: true);
  }

  Future<void> _onRefreshWeeklySets(
    RefreshWeeklySetsEvent event,
    Emitter<WorkoutState> emit,
  ) async {
    await _loadWeeklySetsData(emit);
  }

  Future<void> _onSelectExerciseForInsight(
    SelectExerciseForInsightEvent event,
    Emitter<WorkoutState> emit,
  ) async {
    _selectedExercise = event.exercise;
    final requestedId = event.exercise.id;
    final insight = await _computeInsight(event.exercise, _cachedWeeklySets);
    // Another handler (clear, or a newer select) may have changed the
    // selection while we were awaiting; drop the stale insight if so.
    if (_selectedExercise?.id != requestedId) return;
    emit(WorkoutLoaded(_cachedWeeklySets, selectedInsight: insight));
  }

  Future<void> _onClearExerciseInsight(
    ClearExerciseInsightEvent event,
    Emitter<WorkoutState> emit,
  ) async {
    _selectedExercise = null;
    emit(WorkoutLoaded(_cachedWeeklySets));
  }

  Future<void> _loadWeeklySetsData(
    Emitter<WorkoutState> emit, {
    bool showLoading = false,
  }) async {
    if (showLoading) {
      emit(WorkoutLoading());
    }

    final result = await getWeeklySets();

    await result.fold((failure) async => emit(WorkoutError(failure.message)), (
      sets,
    ) async {
      _cachedWeeklySets = sets;
      final selected = _selectedExercise;
      if (selected != null) {
        final selectedId = selected.id;
        final insight = await _computeInsight(selected, sets);
        // If a clear or different selection raced in, do not re-emit a stale
        // insight tied to the previous exercise.
        if (_selectedExercise?.id != selectedId) {
          emit(WorkoutLoaded(sets));
        } else {
          emit(WorkoutLoaded(sets, selectedInsight: insight));
        }
      } else {
        emit(WorkoutLoaded(sets));
      }
    });
  }

  Future<ExerciseInsight> _computeInsight(
    Exercise exercise,
    List<WorkoutSet> weeklySets,
  ) async {
    final ({int sets, double volumeKg}) today = _todayTotals(
      exercise.id,
      weeklySets,
    );

    // The PR read and the fatigue-map read are independent — kick both off
    // before awaiting either so they run in parallel.
    final prFuture = getExercisePersonalRecord(exercise.id);
    final muscleFuture = getMuscleVisualData(TimePeriod.week);

    final prResult = await prFuture;
    final WorkoutSet? personalRecord = prResult.fold((failure) {
      AppLogger.warning(
        'getExercisePersonalRecord failed: ${failure.message}',
        category: 'workout',
      );
      return null;
    }, (set) => set);

    final muscleResult = await muscleFuture;
    final Map<String, MuscleVisualData> visualByMuscle = muscleResult.fold((
      failure,
    ) {
      AppLogger.warning(
        'getMuscleVisualData failed: ${failure.message}',
        category: 'workout',
      );
      return <String, MuscleVisualData>{};
    }, (map) => map);

    // Keys are now 1:1 with the canonical taxonomy on both sides, so each
    // selected muscle reads its visual data directly (legacy keys are
    // canonicalised defensively).
    final List<MuscleFatigue> muscles = <MuscleFatigue>[];
    final Set<String> seenCanonical = <String>{};
    for (final muscle in exercise.muscleGroups) {
      final String canonical = LegacyMuscleGroupMap.canonicalizeMuscleKey(
        muscle,
      );
      // Two legacy keys can fold to one canonical key — emit each muscle once.
      if (!seenCanonical.add(canonical)) continue;
      final data = visualByMuscle[canonical];
      if (data == null) continue;
      muscles.add(
        MuscleFatigue(
          coarseGroup: canonical,
          displayName: MuscleGroups.getDisplayName(canonical),
          percent: (data.visualIntensity * 100).round().clamp(0, 100),
          bucket: data.bucket,
          color: data.color,
        ),
      );
    }

    return ExerciseInsight(
      exerciseId: exercise.id,
      personalRecord: personalRecord,
      setsToday: today.sets,
      volumeTodayKg: today.volumeKg,
      muscles: muscles,
    );
  }

  /// Whether [set] falls inside the window [GetWeeklySets] loads: Monday of
  /// the current week onwards.
  static bool _isInLoadedWeek(WorkoutSet set) {
    final DateTime now = DateTime.now();
    final DateTime weekStart = DateTime(
      now.year,
      now.month,
      now.day - (now.weekday - DateTime.monday),
    );
    return !set.date.isBefore(weekStart);
  }

  /// The insight on screen right now, if any.
  ExerciseInsight? get _shownInsight {
    final WorkoutState current = state;
    return current is WorkoutLoaded ? current.selectedInsight : null;
  }

  /// [insight] with today's count and volume recomputed from
  /// [_cachedWeeklySets] and [personalRecord] as its record. The fatigue
  /// chips are kept: they only change after the stimulus rebuild, and the
  /// reload that follows it recomputes them.
  ExerciseInsight? _withLocalTotals(
    ExerciseInsight? insight, {
    required WorkoutSet? personalRecord,
  }) {
    if (insight == null) return null;

    final ({int sets, double volumeKg}) today = _todayTotals(
      insight.exerciseId,
      _cachedWeeklySets,
    );
    return ExerciseInsight(
      exerciseId: insight.exerciseId,
      personalRecord: personalRecord,
      setsToday: today.sets,
      volumeTodayKg: today.volumeKg,
      muscles: insight.muscles,
    );
  }

  /// Today's set count and kg volume for [exerciseId] within [sets].
  ({int sets, double volumeKg}) _todayTotals(
    String exerciseId,
    List<WorkoutSet> sets,
  ) {
    final DateTime now = DateTime.now();
    int count = 0;
    double volumeKg = 0;
    for (final WorkoutSet set in sets) {
      if (set.exerciseId != exerciseId) continue;
      if (!WeekDateUtils.isSameDay(set.date, now)) continue;
      count += 1;
      volumeKg += set.weight * set.reps;
    }
    return (sets: count, volumeKg: volumeKg);
  }

  List<WorkoutSet> get cachedWeeklySets => _cachedWeeklySets;
}
