import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/errors/failures.dart';
import '../../../core/logging/app_logger.dart';
import '../../../domain/entities/exercise.dart';
import '../../../domain/usecases/exercises/add_exercise.dart';
import '../../../domain/usecases/exercises/delete_exercise.dart';
import '../../../domain/usecases/exercises/ensure_default_exercises.dart';
import '../../../domain/usecases/exercises/get_all_exercises.dart';
import '../../../domain/usecases/exercises/get_exercise_by_id.dart';
import '../../../domain/usecases/exercises/get_exercises_for_muscle.dart';
import '../../../domain/usecases/exercises/update_exercise.dart';
import '../../../domain/usecases/muscle_factors/get_muscle_factors_for_exercise.dart';

// ---------------------------------------------------------------------------
// Events
// ---------------------------------------------------------------------------

abstract class ExerciseEvent extends Equatable {
  const ExerciseEvent();

  @override
  List<Object?> get props => <Object?>[];
}

class LoadExercisesEvent extends ExerciseEvent {}

/// Re-reads the exercise list without a loading state, so the list stays on
/// screen. Dispatched by the app's sync-completion listener after a sync.
/// Ignored until a first load has run and while a load is in flight; a
/// failed read keeps what is shown. Never runs the default-exercise seeding
/// — that belongs to [LoadExercisesEvent].
class RefreshExercisesEvent extends ExerciseEvent {
  const RefreshExercisesEvent();
}

class LoadExerciseByIdEvent extends ExerciseEvent {
  const LoadExerciseByIdEvent(this.id);

  final String id;

  @override
  List<Object?> get props => <Object?>[id];
}

class LoadExercisesForMuscleEvent extends ExerciseEvent {
  const LoadExercisesForMuscleEvent(this.muscleGroup);

  final String muscleGroup;

  @override
  List<Object?> get props => <Object?>[muscleGroup];
}

/// Dispatched by the exercise dialog when opened for editing.
/// The bloc responds with [ExerciseFactorsLoaded] so the dialog can populate
/// its per-muscle factor sliders with the previously saved weights.
class LoadExerciseFactorsEvent extends ExerciseEvent {
  const LoadExerciseFactorsEvent(this.exerciseId);

  final String exerciseId;

  @override
  List<Object?> get props => <Object?>[exerciseId];
}

class AddExerciseEvent extends ExerciseEvent {
  const AddExerciseEvent(this.exercise, {this.muscleFactors});

  final Exercise exercise;

  /// Optional per-muscle factor map (simple-key → factor ∈ [0,1]).
  /// When provided, the factors are persisted alongside the exercise.
  /// When null, every selected muscle receives factor 1.0 (default behaviour).
  final Map<String, double>? muscleFactors;

  @override
  List<Object?> get props => <Object?>[exercise, muscleFactors];
}

class UpdateExerciseEvent extends ExerciseEvent {
  const UpdateExerciseEvent(this.exercise, {this.muscleFactors});

  final Exercise exercise;

  /// Optional per-muscle factor map (simple-key → factor ∈ [0,1]).
  /// When provided, the factors are persisted alongside the exercise.
  /// When null, every selected muscle receives factor 1.0 (default behaviour).
  final Map<String, double>? muscleFactors;

  @override
  List<Object?> get props => <Object?>[exercise, muscleFactors];
}

class DeleteExerciseEvent extends ExerciseEvent {
  const DeleteExerciseEvent(this.id);

  final String id;

  @override
  List<Object?> get props => <Object?>[id];
}

// ---------------------------------------------------------------------------
// States
// ---------------------------------------------------------------------------

abstract class ExerciseState extends Equatable {
  const ExerciseState();

  /// The most recently loaded exercise list. Every state carries it, so the
  /// screens that only need the list (Log's picker, History's exercise names,
  /// the Library list) keep showing it while the bloc is reloading, has
  /// loaded one exercise's factors, or reports an operation result. Empty
  /// until the first successful load.
  List<Exercise> get exercises => const <Exercise>[];

  @override
  List<Object?> get props => <Object?>[];
}

class ExerciseInitial extends ExerciseState {}

class ExerciseLoading extends ExerciseState {
  const ExerciseLoading({this.exercises = const <Exercise>[]});

  /// The list already on screen; empty on the very first load.
  @override
  final List<Exercise> exercises;

  @override
  List<Object?> get props => <Object?>[exercises];
}

class ExercisesLoaded extends ExerciseState {
  const ExercisesLoaded(this.exercises);

  @override
  final List<Exercise> exercises;

  @override
  List<Object?> get props => <Object?>[exercises];
}

class ExerciseLoaded extends ExerciseState {
  const ExerciseLoaded(this.exercise, {this.exercises = const <Exercise>[]});

  final Exercise exercise;

  @override
  final List<Exercise> exercises;

  @override
  List<Object?> get props => <Object?>[exercise, exercises];
}

/// Emitted in response to [LoadExerciseFactorsEvent].
///
/// Intentionally a separate state from [ExercisesLoaded]; it carries the
/// current [exercises] so the list stays visible while the dialog populates
/// its sliders.
class ExerciseFactorsLoaded extends ExerciseState {
  const ExerciseFactorsLoaded({
    required this.exerciseId,
    required this.factors,
    this.exercises = const <Exercise>[],
  });

  final String exerciseId;

  /// Muscle-group key → factor value as stored in the database.
  /// Keys may be granular (seed data) or simple (user-created exercises).
  final Map<String, double> factors;

  @override
  final List<Exercise> exercises;

  @override
  List<Object?> get props => <Object?>[exerciseId, factors, exercises];
}

class ExerciseError extends ExerciseState {
  const ExerciseError(this.message, {this.exercises = const <Exercise>[]});

  final String message;

  @override
  final List<Exercise> exercises;

  @override
  List<Object?> get props => <Object?>[message, exercises];
}

class ExerciseOperationSuccess extends ExerciseState {
  const ExerciseOperationSuccess(
    this.message, {
    this.exercises = const <Exercise>[],
  });

  final String message;

  @override
  final List<Exercise> exercises;

  @override
  List<Object?> get props => <Object?>[message, exercises];
}

// ---------------------------------------------------------------------------
// Bloc
// ---------------------------------------------------------------------------

class ExerciseBloc extends Bloc<ExerciseEvent, ExerciseState> {
  ExerciseBloc({
    required this.getAllExercises,
    required this.getExerciseById,
    required this.getExercisesForMuscle,
    required this.addExercise,
    required this.updateExercise,
    required this.deleteExercise,
    required this.ensureDefaultExercises,
    required this.getMuscleFactorsForExercise,
  }) : super(ExerciseInitial()) {
    on<LoadExercisesEvent>(_onLoadExercises);
    on<RefreshExercisesEvent>(_onRefreshExercises);
    on<LoadExerciseByIdEvent>(_onLoadExerciseById);
    on<LoadExercisesForMuscleEvent>(_onLoadExercisesForMuscle);
    on<LoadExerciseFactorsEvent>(_onLoadExerciseFactors);
    on<AddExerciseEvent>(_onAddExercise);
    on<UpdateExerciseEvent>(_onUpdateExercise);
    on<DeleteExerciseEvent>(_onDeleteExercise);
  }

  final GetAllExercises getAllExercises;
  final GetExerciseById getExerciseById;
  final GetExercisesForMuscle getExercisesForMuscle;
  final AddExercise addExercise;
  final UpdateExercise updateExercise;
  final DeleteExercise deleteExercise;
  final EnsureDefaultExercises ensureDefaultExercises;
  final GetMuscleFactorsForExercise getMuscleFactorsForExercise;

  /// Guards against running the default-exercise seeding more than once per
  /// bloc instance (= per user session, since [AuthSessionShell] recreates
  /// the bloc on every user switch).
  bool _hasEnsuredDefaults = false;

  Future<void> _onLoadExercises(
    LoadExercisesEvent event,
    Emitter<ExerciseState> emit,
  ) async {
    emit(ExerciseLoading(exercises: state.exercises));
    final result = await getAllExercises();

    await result.fold(
      (failure) async {
        _logFailure('LoadExercisesEvent', failure);
        emit(ExerciseError(failure.message, exercises: state.exercises));
      },
      (exercises) async {
        // If the user has no exercises and we haven't seeded yet this session,
        // run the per-user default-exercise seeding as a safety-net fallback
        // (e.g. fresh device, second user on a shared device, cloud account
        // with no exercises). The flag prevents an infinite re-seed loop.
        if (exercises.isEmpty && !_hasEnsuredDefaults) {
          AppLogger.info(
            'LoadExercisesEvent: empty result — running default-exercise '
            'reseed (first time this session)',
            category: 'exercise_bloc',
          );
          _hasEnsuredDefaults = true;
          await ensureDefaultExercises();

          // Reload after seeding so the UI shows the freshly inserted exercises.
          final reloadResult = await getAllExercises();
          reloadResult.fold(
            (failure) {
              _logFailure('LoadExercisesEvent (post-seed reload)', failure);
              emit(ExerciseError(failure.message, exercises: state.exercises));
            },
            (seeded) {
              AppLogger.info(
                'LoadExercisesEvent: post-seed reload returned '
                '${seeded.length} exercise(s)',
                category: 'exercise_bloc',
              );
              emit(ExercisesLoaded(seeded));
            },
          );
          return;
        }

        if (exercises.isEmpty) {
          AppLogger.warning(
            'LoadExercisesEvent: getAllExercises returned 0 rows '
            '(reseed already ran this session — skipping)',
            category: 'exercise_bloc',
          );
        } else {
          AppLogger.info(
            'LoadExercisesEvent: loaded ${exercises.length} exercise(s)',
            category: 'exercise_bloc',
          );
        }
        emit(ExercisesLoaded(exercises));
      },
    );
  }

  Future<void> _onRefreshExercises(
    RefreshExercisesEvent event,
    Emitter<ExerciseState> emit,
  ) async {
    if (state is ExerciseInitial || state is ExerciseLoading) {
      return;
    }

    final result = await getAllExercises();
    result.fold(
      (failure) => AppLogger.warning(
        'RefreshExercisesEvent failed — ${failure.message}; '
        'keeping the list on screen',
        category: 'exercise_bloc',
      ),
      (exercises) => emit(ExercisesLoaded(exercises)),
    );
  }

  Future<void> _onLoadExerciseById(
    LoadExerciseByIdEvent event,
    Emitter<ExerciseState> emit,
  ) async {
    emit(ExerciseLoading(exercises: state.exercises));
    final result = await getExerciseById(event.id);
    result.fold(
      (failure) {
        _logFailure('LoadExerciseByIdEvent(${event.id})', failure);
        emit(ExerciseError(failure.message, exercises: state.exercises));
      },
      (exercise) {
        if (exercise == null) {
          AppLogger.warning(
            'LoadExerciseByIdEvent(${event.id}): exercise not found',
            category: 'exercise_bloc',
          );
          emit(ExerciseError('Exercise not found', exercises: state.exercises));
        } else {
          emit(ExerciseLoaded(exercise, exercises: state.exercises));
        }
      },
    );
  }

  Future<void> _onLoadExercisesForMuscle(
    LoadExercisesForMuscleEvent event,
    Emitter<ExerciseState> emit,
  ) async {
    emit(ExerciseLoading(exercises: state.exercises));
    final result = await getExercisesForMuscle(event.muscleGroup);
    result.fold((failure) {
      _logFailure('LoadExercisesForMuscleEvent(${event.muscleGroup})', failure);
      emit(ExerciseError(failure.message, exercises: state.exercises));
    }, (exercises) => emit(ExercisesLoaded(exercises)));
  }

  /// Loads the saved [MuscleFactor] rows for an exercise and emits
  /// [ExerciseFactorsLoaded].  Failures are logged but do not change state —
  /// the dialog gracefully falls back to default 1.0 weights.
  Future<void> _onLoadExerciseFactors(
    LoadExerciseFactorsEvent event,
    Emitter<ExerciseState> emit,
  ) async {
    final result = await getMuscleFactorsForExercise(event.exerciseId);
    result.fold(
      (failure) {
        AppLogger.warning(
          'LoadExerciseFactorsEvent(${event.exerciseId}) failed — '
          '${failure.message}',
          category: 'exercise_bloc',
        );
        // Fail silently: the dialog retains default 1.0 weights.
      },
      (factors) {
        final factorMap = <String, double>{
          for (final f in factors) f.muscleGroup: f.factor,
        };
        emit(
          ExerciseFactorsLoaded(
            exerciseId: event.exerciseId,
            factors: factorMap,
            exercises: state.exercises,
          ),
        );
      },
    );
  }

  Future<void> _onAddExercise(
    AddExerciseEvent event,
    Emitter<ExerciseState> emit,
  ) async {
    final result = await addExercise(
      event.exercise,
      muscleFactors: event.muscleFactors,
    );
    await result.fold(
      (failure) async {
        _logFailure('AddExerciseEvent(${event.exercise.name})', failure);
        emit(ExerciseError(failure.message, exercises: state.exercises));
      },
      (_) async {
        emit(
          ExerciseOperationSuccess(
            'Exercise added successfully',
            exercises: state.exercises,
          ),
        );
        add(LoadExercisesEvent());
      },
    );
  }

  Future<void> _onUpdateExercise(
    UpdateExerciseEvent event,
    Emitter<ExerciseState> emit,
  ) async {
    final result = await updateExercise(
      event.exercise,
      muscleFactors: event.muscleFactors,
    );
    await result.fold(
      (failure) async {
        _logFailure('UpdateExerciseEvent(${event.exercise.name})', failure);
        emit(ExerciseError(failure.message, exercises: state.exercises));
      },
      (_) async {
        emit(
          ExerciseOperationSuccess(
            'Exercise updated successfully',
            exercises: state.exercises,
          ),
        );
        add(LoadExercisesEvent());
      },
    );
  }

  Future<void> _onDeleteExercise(
    DeleteExerciseEvent event,
    Emitter<ExerciseState> emit,
  ) async {
    final result = await deleteExercise(event.id);
    await result.fold(
      (failure) async {
        _logFailure('DeleteExerciseEvent(${event.id})', failure);
        emit(ExerciseError(failure.message, exercises: state.exercises));
      },
      (_) async {
        emit(
          ExerciseOperationSuccess(
            'Exercise deleted successfully',
            exercises: state.exercises,
          ),
        );
        add(LoadExercisesEvent());
      },
    );
  }

  void _logFailure(String operation, Failure failure) {
    AppLogger.error(
      '$operation failed — ${failure.runtimeType}: ${failure.message}',
      category: 'exercise_bloc',
    );
  }
}
