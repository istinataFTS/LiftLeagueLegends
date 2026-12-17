import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../domain/entities/app_settings.dart';
import '../../features/history/history.dart';
import '../../features/home/home.dart';
import '../../features/library/application/exercise_bloc.dart';
import '../../features/library/application/meal_bloc.dart';
import '../../features/library/library.dart';
import '../../features/log/application/nutrition_log_bloc.dart';
import '../../features/log/presentation/pages/log_page.dart';
import '../../features/profile/profile.dart';
import '../../features/settings/presentation/settings_scope.dart';
import 'interface_shell.dart';
import 'shell_destinations.dart';

/// The app shell: the training interface — Home, Log, History, Library,
/// Profile — in an [InterfaceShell], with the data each page needs loaded
/// as the bar opens it.
class BottomNavigation extends StatefulWidget {
  const BottomNavigation({super.key});

  @override
  State<BottomNavigation> createState() => _BottomNavigationState();
}

class _BottomNavigationState extends State<BottomNavigation> {
  static const int _homeTabIndex = 0;
  static const int _logTabIndex = 1;
  static const int _historyTabIndex = 2;
  static const int _libraryTabIndex = 3;
  static const int _profileTabIndex = 4;

  bool _didRequestNutritionLogData = false;

  void _initializeTabIfNeeded(int index) {
    switch (index) {
      case _logTabIndex:
        _ensureExerciseDataLoaded();
        _ensureMealDataLoaded();
        _ensureNutritionLogDataLoaded();
        break;
      case _historyTabIndex:
      case _libraryTabIndex:
        _ensureExerciseDataLoaded();
        _ensureMealDataLoaded();
        break;
      case _homeTabIndex:
      case _profileTabIndex:
        break;
    }
  }

  /// Dispatches [LoadExercisesEvent] unless the bloc already holds a healthy
  /// (non-empty, non-error) state. Every [ExerciseState] carries the last
  /// loaded list, so a factors load or a save result counts as healthy.
  /// Guarding on state rather than a one-shot bool means a transient empty
  /// or error result is re-queried on the next tab entry without requiring
  /// an app restart.
  void _ensureExerciseDataLoaded() {
    final state = context.read<ExerciseBloc>().state;
    if (state is ExerciseLoading) {
      return;
    }
    if (state is! ExerciseError && state.exercises.isNotEmpty) {
      return;
    }
    context.read<ExerciseBloc>().add(LoadExercisesEvent());
  }

  /// Dispatches [LoadMealsEvent] unless the bloc already holds a healthy
  /// (non-empty) loaded state.
  void _ensureMealDataLoaded() {
    final state = context.read<MealBloc>().state;
    if (state is MealLoading) {
      return;
    }
    if (state is MealsLoaded && state.meals.isNotEmpty) {
      return;
    }
    context.read<MealBloc>().add(LoadMealsEvent());
  }

  void _ensureNutritionLogDataLoaded() {
    final NutritionLogBloc nutritionLogBloc = context.read<NutritionLogBloc>();
    if (_didRequestNutritionLogData) {
      // The Log tabs are kept alive, and the bloc they share may hold another
      // day by now: yesterday after midnight, or a past day a History sheet
      // loaded. Entering the tab brings it back to today.
      nutritionLogBloc.add(const CatchUpToTodayEvent());
      return;
    }

    _didRequestNutritionLogData = true;
    nutritionLogBloc.add(LoadDailyLogsEvent(DateTime.now()));
  }

  /// Each page's widget, built once per settings value. The shell rebuilds
  /// whenever the selected page changes; handing it the same
  /// instances lets Flutter skip every page whose widget didn't change. A new
  /// `HomePage(settings:)` on each rebuild redrew Home and History in full on
  /// every swipe, and cost a dropped frame each time.
  final Map<int, Widget> _pages = <int, Widget>{};
  AppSettings? _pagesSettings;

  Widget _buildTrainingPage(BuildContext context, int index) {
    final AppSettings settings = SettingsScope.of(context);
    if (settings != _pagesSettings) {
      _pages.clear();
      _pagesSettings = settings;
    }
    return _pages.putIfAbsent(index, () => _createPage(index, settings));
  }

  Widget _createPage(int index, AppSettings settings) {
    switch (index) {
      case _homeTabIndex:
        return HomePage(settings: settings);
      case _logTabIndex:
        return const LogPage();
      case _historyTabIndex:
        return HistoryPage(settings: settings);
      case _libraryTabIndex:
        return const LibraryPage();
      case _profileTabIndex:
        return const ProfilePage();
      default:
        return const SizedBox.shrink();
    }
  }

  @override
  Widget build(BuildContext context) {
    return InterfaceShell(
      destinations: ShellDestinations.training,
      pageBuilder: _buildTrainingPage,
      onPageEntered: _initializeTabIfNeeded,
    );
  }
}
