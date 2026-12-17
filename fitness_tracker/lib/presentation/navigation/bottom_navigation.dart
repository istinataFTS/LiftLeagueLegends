import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
import 'lift_bottom_nav.dart';
import 'shell_destinations.dart';

/// The five-destination app shell.
///
/// Pages are a [PageView], not an [IndexedStack]: a horizontal swipe is the
/// primary way to move between them and the bar is the secondary one. Each
/// page keeps its state across swipes via [_KeepAlivePage] — losing a Library
/// search or a Log tab selection every time the user swipes past a page would
/// make the gesture unusable.
///
/// The bar hides while the active page is scrolled down and comes back on the
/// first upward scroll, so a long list gets the whole screen.
class BottomNavigation extends StatefulWidget {
  const BottomNavigation({super.key});

  @override
  State<BottomNavigation> createState() => _BottomNavigationState();
}

class _BottomNavigationState extends State<BottomNavigation>
    with SingleTickerProviderStateMixin {
  static const int _homeTabIndex = 0;
  static const int _logTabIndex = 1;
  static const int _historyTabIndex = 2;
  static const int _libraryTabIndex = 3;
  static const int _profileTabIndex = 4;
  static const int _tabCount = 5;

  /// Long enough to read as a move between two pages, short enough that a tap
  /// on the bar still feels immediate.
  static const Duration _pageMotion = Duration(milliseconds: 260);
  static const Duration _barMotion = Duration(milliseconds: 200);

  int _selectedIndex = _homeTabIndex;

  final Set<int> _visitedTabs = <int>{_homeTabIndex};

  bool _didRequestNutritionLogData = false;

  /// Opens on Home, which is index 0 — the controller's own default.
  late final PageController _pageController = PageController();

  /// How long a page has to sit still before the pages either side of it
  /// are built: long enough to stay clear of the move that just landed.
  static const Duration _warmUpDelay = Duration(milliseconds: 400);
  Timer? _warmUpTimer;

  /// 1 = bar fully shown, 0 = fully collapsed below the bottom edge.
  late final AnimationController _barController = AnimationController(
    duration: _barMotion,
    vsync: this,
    value: 1,
  );

  /// How far a scroll has to run one way before the bar follows it, so the
  /// small back-and-forth of a finger on the glass can't flick it in and out.
  static const double _barToggleDistance = 24;

  /// Within this much of the end of the page the bar does not start to hide,
  /// and a page that comes to rest there brings it back: the last rows sit
  /// above the bar, in the room the page leaves for it.
  static const double _barEndRoom = LiftBottomNav.rowHeight;

  /// Which way the user is scrolling the active page; idle while the page
  /// moves on its own (a programmatic jump, a settle after a resize), which
  /// must not move the bar.
  ScrollDirection _userScroll = ScrollDirection.idle;

  /// Distance scrolled since the direction last changed; positive is further
  /// down the page.
  double _scrollRun = 0;

  /// The page came to rest at its end while the bar was still on its way
  /// out. It finishes leaving, then comes back, rather than turning round
  /// part-way — which read as a stutter at the bottom of a flick.
  bool _showWhenHidden = false;

  @override
  void initState() {
    super.initState();
    _barController.addStatusListener(_onBarStatus);
    _scheduleNeighbourWarmUp();
  }

  @override
  void dispose() {
    _warmUpTimer?.cancel();
    _pageController.dispose();
    _barController.dispose();
    super.dispose();
  }

  void _onItemTapped(int index) {
    if (_selectedIndex == index) {
      return;
    }

    // Dispatched here rather than from `onPageChanged` so a tap loads the
    // destination's data on the same frame, before the page animation runs.
    _initializeTabIfNeeded(index);

    final int from = _selectedIndex;

    setState(() {
      _selectedIndex = index;
      _visitedTabs.add(index);
    });
    _forgetUserScroll();
    _showBar();
    _scheduleNeighbourWarmUp();

    if (!_pageController.hasClients) return;

    // `animateToPage` scrolls *through* every page in between, and each one
    // that centres fires `onPageChanged` — so a tap from Home to Profile
    // would build and run the tab-entry loads for Log, History and Library on
    // the way past. Only an adjacent move has nothing in between; anything
    // further jumps.
    if ((index - from).abs() == 1) {
      _pageController.animateToPage(
        index,
        duration: _pageMotion,
        curve: Curves.easeInOutCubic,
      );
    } else {
      _pageController.jumpToPage(index);
    }
  }

  /// Fires when a swipe settles on a new page, and part-way through the
  /// animation a tap starts. Both paths are idempotent.
  void _onPageChanged(int index) {
    if (_selectedIndex != index) {
      _initializeTabIfNeeded(index);
      setState(() {
        _selectedIndex = index;
        _visitedTabs.add(index);
      });
    }
    _forgetUserScroll();
    // A page arriving under a hidden bar would leave no visible way back out
    // of it.
    _showBar();
    _scheduleNeighbourWarmUp();
  }

  /// Builds the pages either side of the current one once it has sat still
  /// for [_warmUpDelay], while the user is reading it. Building a page for
  /// the first time takes 20-50 ms, which the next swipe would otherwise pay
  /// in dropped frames. The [PageView] keeps one page either side laid out
  /// (`allowImplicitScrolling`), so a page marked visited here is built off
  /// screen straight away.
  void _scheduleNeighbourWarmUp() {
    _warmUpTimer?.cancel();
    _warmUpTimer = Timer(_warmUpDelay, () {
      if (!mounted) return;
      final bool moving =
          _pageController.hasClients &&
          _pageController.position.isScrollingNotifier.value;
      if (moving) {
        _scheduleNeighbourWarmUp();
        return;
      }
      _prepareNeighbours();
    });
  }

  /// Builds the pages either side of the current one, so a swipe reveals the
  /// destination rather than the blank placeholder an unvisited index
  /// renders. Normally [_scheduleNeighbourWarmUp] has done this already; a
  /// drag that starts sooner does it here. No data is dispatched here — that
  /// waits until the swipe settles on the page.
  void _prepareNeighbours() {
    final Set<int> neighbours = <int>{
      _selectedIndex - 1,
      _selectedIndex + 1,
    }.where((int i) => i >= 0 && i < _tabCount).toSet();
    if (neighbours.every(_visitedTabs.contains)) return;
    setState(() => _visitedTabs.addAll(neighbours));
  }

  /// Starts the bar on its way only if it isn't already heading there.
  /// [_onScroll] asks on every frame of a scroll, and each `forward` or
  /// `reverse` restarts the animation from where it stands, with its first
  /// tick at zero elapsed time — so asking again every frame froze the bar
  /// part-way for as long as the finger kept moving, and the page under it
  /// crept along with it.
  void _showBar() {
    _showWhenHidden = false;
    final AnimationStatus status = _barController.status;
    if (status == AnimationStatus.forward ||
        status == AnimationStatus.completed) {
      return;
    }
    _barController.forward();
  }

  void _hideBar() {
    _showWhenHidden = false;
    final AnimationStatus status = _barController.status;
    if (status == AnimationStatus.reverse ||
        status == AnimationStatus.dismissed) {
      return;
    }
    _barController.reverse();
  }

  /// A drag can still be running on the page just left — a second finger
  /// tapped a tab — and its later updates must not move the bar over the
  /// new page.
  void _forgetUserScroll() {
    _userScroll = ScrollDirection.idle;
    _scrollRun = 0;
  }

  void _showBarAtRest() {
    if (_barController.status == AnimationStatus.reverse) {
      _showWhenHidden = true;
      return;
    }
    _showBar();
  }

  void _onBarStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && _showWhenHidden) {
      _showBar();
    }
  }

  /// Hide-on-scroll, driven by whichever scrollable the active page owns.
  ///
  /// Only vertical scrolls count — the [PageView]'s own horizontal drags
  /// surface here too, and a swipe between pages must not move the bar. Only
  /// the user's own scrolling counts, and only once it has run
  /// [_barToggleDistance] one way: flipping on every change of direction
  /// made the bar flicker in and out under a finger that wavered.
  ///
  /// The bar floats over the page, so hiding it never moves the content and
  /// it can leave wherever there is page left to read. It does not start to
  /// within [_barEndRoom] of the end — that covers Home, exactly
  /// viewport-tall but kept scrollable for pull-to-refresh — and it comes
  /// back once the page comes to rest there, after any fling has landed. It
  /// used to come back while the page was still moving, so a fast flick
  /// turned it round half-way out.
  bool _onScroll(ScrollNotification notification) {
    if (notification.metrics.axis == Axis.horizontal) {
      if (notification is ScrollStartNotification) _prepareNeighbours();
      return false;
    }

    // Only the page on screen steers the bar. A page left behind can still be
    // scrolling — a finger still on it while another taps a tab.
    final int? page = notification.context
        ?.getInheritedWidgetOfExactType<_PageIndex>()
        ?.index;
    if (page != null && page != _selectedIndex) return false;

    if (notification is UserScrollNotification) {
      _userScroll = notification.direction;
      _scrollRun = 0;
      return false;
    }

    if (notification is ScrollEndNotification) {
      if (notification.metrics.extentAfter < _barEndRoom) _showBarAtRest();
      return false;
    }

    if (notification is! ScrollUpdateNotification) return false;
    if (_userScroll == ScrollDirection.idle) return false;

    final ScrollMetrics metrics = notification.metrics;
    if (metrics.pixels <= metrics.minScrollExtent) {
      _scrollRun = 0;
      _showBar();
      return false;
    }

    final double delta = notification.scrollDelta ?? 0;
    if (delta == 0) return false;
    if (_scrollRun != 0 && (delta > 0) != (_scrollRun > 0)) _scrollRun = 0;
    _scrollRun += delta;

    if (_scrollRun >= _barToggleDistance) {
      if (metrics.extentAfter >= _barEndRoom) _hideBar();
    } else if (_scrollRun <= -_barToggleDistance) {
      _showBar();
    }
    return false;
  }

  /// A page whose content shrinks under a hidden bar — rows collapsed, a
  /// lighter day picked — can be left with nothing to scroll, and so with no
  /// way to scroll the bar back. Show it then.
  ///
  /// Wired per page and checked against the active one: the pages kept alive
  /// either side report their own metrics too, for instance when the bar
  /// hands its height back, and a short neighbour must not pull the bar up
  /// over the page being read.
  bool _onPageScrollMetrics(int index, ScrollMetricsNotification notification) {
    if (index != _selectedIndex || notification.depth != 0) return false;
    if (notification.metrics.axis == Axis.horizontal) return false;
    if (notification.metrics.maxScrollExtent <= 0) _showBar();
    return false;
  }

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
  /// whenever the selected page changes; handing the [PageView] the same
  /// instances lets Flutter skip every page whose widget didn't change. A new
  /// `HomePage(settings:)` on each rebuild redrew Home and History in full on
  /// every swipe, and cost a dropped frame each time.
  final Map<int, Widget> _pages = <int, Widget>{};
  AppSettings? _pagesSettings;

  Widget _buildPageForIndex(int index) {
    if (!_visitedTabs.contains(index)) {
      return const SizedBox.shrink();
    }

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
    return Scaffold(
      // The pages run under the bar, which floats over them; the Scaffold
      // pads them by its height (`MediaQuery.padding.bottom`), and each page
      // leaves that room at the end of its scrolling content. See
      // `LiftBottomNav.visibility`.
      extendBody: true,
      body: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: PageView.builder(
          controller: _pageController,
          // Keeps one page either side built and laid out, which is what lets
          // [_scheduleNeighbourWarmUp] build them before they are revealed.
          allowImplicitScrolling: true,
          itemCount: _tabCount,
          onPageChanged: _onPageChanged,
          itemBuilder: (BuildContext context, int index) => _KeepAlivePage(
            child: _PageIndex(
              index: index,
              child: NotificationListener<ScrollMetricsNotification>(
                onNotification: (ScrollMetricsNotification notification) =>
                    _onPageScrollMetrics(index, notification),
                child: _buildPageForIndex(index),
              ),
            ),
          ),
        ),
      ),
      // The row slides down out of a slot that keeps its size, so the bar
      // moving never lays the page out again; the system navigation inset
      // under it stays covered while the row is away — see
      // `LiftBottomNav.visibility`.
      bottomNavigationBar: LiftBottomNav(
        destinations: ShellDestinations.training,
        selectedIndex: _selectedIndex,
        onTap: _onItemTapped,
        visibility: _barController,
      ),
    );
  }
}

/// Which page of the [PageView] a scroll notification comes from.
class _PageIndex extends InheritedWidget {
  const _PageIndex({required this.index, required super.child});

  final int index;

  @override
  bool updateShouldNotify(_PageIndex oldWidget) => index != oldWidget.index;
}

/// Keeps a page's `State` alive while the [PageView] scrolls it out of range.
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
