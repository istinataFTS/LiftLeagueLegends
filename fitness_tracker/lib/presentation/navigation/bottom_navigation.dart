import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/constants/app_strings.dart';
import '../../domain/entities/app_settings.dart';
import '../../features/game/application/body_weight_cubit.dart';
import '../../features/game/application/career_cubit.dart';
import '../../features/game/game.dart';
import '../../features/history/history.dart';
import '../../features/home/home.dart';
import '../../features/library/application/exercise_bloc.dart';
import '../../features/library/application/meal_bloc.dart';
import '../../features/library/library.dart';
import '../../features/log/application/nutrition_log_bloc.dart';
import '../../features/log/presentation/pages/log_page.dart';
import '../../features/profile/profile.dart';
import '../../features/settings/presentation/settings_scope.dart';
import 'interface_indicator.dart';
import 'interface_shell.dart';
import 'shell_destinations.dart';

/// The app shell: two interfaces side by side, switched by a horizontal
/// swipe or the `TRAINING · GAME` row at the top.
///
/// - **Training** (left): Home, Log, History, Library, Profile, with the
///   data each page needs loaded as the bar opens it.
/// - **Game** (right): Play, Loadout, Leaderboards, Career. The Game pages
///   open once the body weight is fresh (`_BodyWeightGate`).
///
/// Each is an [InterfaceShell] with its own bar; inside an interface only
/// the bar changes page. Both stay alive while the other is shown, so each
/// comes back on the page it was left on. Back on Game returns to Training.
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

  /// Game pages.
  static const int _careerTabIndex = 3;

  static const int _trainingInterface = 0;
  static const int _gameInterface = 1;

  /// The same motion the bar used for a move between two pages.
  static const Duration _interfaceMotion = Duration(milliseconds: 260);

  final PageController _interfaceController = PageController();

  /// The interface a swipe last settled on.
  int _interface = _trainingInterface;

  /// The Training page open behind the bar.
  int _trainingPage = _homeTabIndex;

  /// The Game page open behind the bar. The Game pages start at Play, and
  /// again each time the weight gate closes and reopens them.
  int _gamePage = 0;

  /// The Game side came into view with Career open; its PRs are re-read
  /// once the swipe has settled, so the read never shares the swipe's
  /// frames.
  bool _careerReloadPending = false;

  /// The Training side came into view with Home open; its figure is
  /// refreshed after the swipe, for the same reason.
  bool _figureRefreshPending = false;

  bool _didRequestNutritionLogData = false;

  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _onResume);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _interfaceController.dispose();
    super.dispose();
  }

  /// The app can sit in the background for days: the weight behind the Game
  /// pages may have aged past the limit, and the fatigue on Home has fallen.
  void _onResume() {
    if (_interface == _gameInterface) {
      context.read<BodyWeightCubit>().recheckAge();
    } else {
      _refreshFigureIfOnHome();
    }
  }

  void _refreshFigureIfOnHome() {
    if (_interface != _trainingInterface || _trainingPage != _homeTabIndex) {
      return;
    }
    context.read<MuscleVisualBloc>().add(const RefreshIfStaleEvent());
  }

  void _showInterface(int index) {
    _releaseKeyboard();
    if (!_interfaceController.hasClients) return;
    _interfaceController.animateToPage(
      index,
      duration: _interfaceMotion,
      curve: Curves.easeInOutCubic,
    );
  }

  void _onInterfaceChanged(int index) {
    if (_interface == index) return;
    _releaseKeyboard();
    setState(() => _interface = index);
    if (index == _gameInterface) {
      _onGameShown();
    } else {
      _figureRefreshPending = true;
    }
  }

  /// Back on the Game side: the weight may have aged past the limit, and a
  /// set logged on the Training side may be a new PR on the Career open
  /// there.
  void _onGameShown() {
    context.read<BodyWeightCubit>().recheckAge();
    _careerReloadPending = _gamePage == _careerTabIndex;
  }

  /// The interfaces stopped moving (a swipe or the row's animation ended).
  bool _onInterfaceScrollEnd(ScrollEndNotification notification) {
    // Deeper notifications come from the pages' own lists.
    if (notification.depth != 0) return false;
    if (_figureRefreshPending) {
      _figureRefreshPending = false;
      _refreshFigureIfOnHome();
    }
    if (!_careerReloadPending) return false;
    _careerReloadPending = false;
    if (_interface == _gameInterface && _gamePage == _careerTabIndex) {
      unawaited(context.read<CareerCubit>().reloadRecords());
    }
    return false;
  }

  /// The interface left stays alive out of sight. A field still focused on
  /// it kept the keyboard up and took the typing, and each keystroke scrolled
  /// the interfaces part-way to bring its hidden caret into view.
  void _releaseKeyboard() => FocusManager.instance.primaryFocus?.unfocus();

  void _initializeTabIfNeeded(int index) {
    _trainingPage = index;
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
        _refreshFigureIfOnHome();
        break;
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

  /// Career's PRs come from the phone's sets; re-read them on each visit so
  /// a set logged since shows.
  void _onGamePageEntered(int index) {
    _gamePage = index;
    if (index == _careerTabIndex) {
      unawaited(context.read<CareerCubit>().reloadRecords());
    }
  }

  Widget _buildGamePage(BuildContext context, int index) {
    switch (index) {
      case 0:
        return const PlayPage();
      case 1:
        return const LoadoutPage();
      case 2:
        return const LeaderboardsPage();
      case _careerTabIndex:
        return const CareerPage();
      default:
        return const SizedBox.shrink();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: _interface == _trainingInterface,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (!didPop) _showInterface(_trainingInterface);
      },
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: <Widget>[
            SafeArea(
              bottom: false,
              child: InterfaceIndicator(
                controller: _interfaceController,
                labels: const <String>[
                  AppStrings.interfaceTraining,
                  AppStrings.interfaceGame,
                ],
                onSelected: _showInterface,
              ),
            ),
            Expanded(
              // The row above has taken the status bar's room.
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: NotificationListener<ScrollEndNotification>(
                  onNotification: _onInterfaceScrollEnd,
                  child: PageView(
                    controller: _interfaceController,
                    onPageChanged: _onInterfaceChanged,
                    children: <Widget>[
                      _KeepAlivePage(
                        child: InterfaceShell(
                          destinations: ShellDestinations.training,
                          pageBuilder: _buildTrainingPage,
                          onPageEntered: _initializeTabIfNeeded,
                        ),
                      ),
                      _KeepAlivePage(
                        // The game's own messenger: sharing the app's put a
                        // game page's message over Training as well, since a
                        // messenger shows its message in every top-level
                        // Scaffold it serves. Training keeps the app's, which
                        // dialogs and sheets pushed above the shell report to.
                        child: ScaffoldMessenger(
                          child: _BodyWeightGate(
                            onPagesClosed: () => _gamePage = 0,
                            child: InterfaceShell(
                              destinations: ShellDestinations.game,
                              pageBuilder: _buildGamePage,
                              onPageEntered: _onGamePageEntered,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Keeps an interface's `State` alive while the [PageView] shows the other.
class _KeepAlivePage extends StatefulWidget {
  const _KeepAlivePage({required this.child});

  final Widget child;

  @override
  State<_KeepAlivePage> createState() => _KeepAlivePageState();
}

class _KeepAlivePageState extends State<_KeepAlivePage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

/// The Game pages once the body weight is fresh; the weight form while it
/// is missing or too old; a spinner while it is being checked.
class _BodyWeightGate extends StatelessWidget {
  const _BodyWeightGate({required this.onPagesClosed, required this.child});

  /// The Game pages were taken down; they open at Play when they return.
  final VoidCallback onPagesClosed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<BodyWeightCubit, BodyWeightState>(
      listenWhen: (BodyWeightState a, BodyWeightState b) =>
          a.status == BodyWeightStatus.ready &&
          b.status != BodyWeightStatus.ready,
      listener: (BuildContext context, BodyWeightState state) =>
          onPagesClosed(),
      buildWhen: (BodyWeightState a, BodyWeightState b) => a.status != b.status,
      builder: (BuildContext context, BodyWeightState state) {
        switch (state.status) {
          case BodyWeightStatus.loading:
            return const Center(child: CircularProgressIndicator());
          case BodyWeightStatus.needed:
            return const BodyWeightGatePage();
          case BodyWeightStatus.ready:
            return child;
        }
      },
    );
  }
}
