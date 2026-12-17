import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'lift_bottom_nav.dart';

/// One interface of the app — training or game: its pages and its own bar.
///
/// Pages are reached from the bar only. A horizontal swipe belongs to the
/// host, which switches between interfaces (see `BottomNavigation`).
///
/// A page is built the first time it is opened and then stays mounted, out
/// of sight, so it keeps its state — a Library search, a Log tab, a scroll
/// position — while another page is shown. The page being opened fades in
/// over [_fadeIn]; the page left goes at once, so two pages never show
/// through each other.
///
/// The bar hides while the active page is scrolled down and comes back on the
/// first upward scroll, so a long list gets the whole screen.
class InterfaceShell extends StatefulWidget {
  const InterfaceShell({
    required this.destinations,
    required this.pageBuilder,
    this.onPageEntered,
    super.key,
  });

  final List<LiftNavDestination> destinations;

  /// Builds page `index`. Called on every rebuild of the shell for each page
  /// opened so far; hand back the same widget instance for an unchanged page
  /// so Flutter can skip it.
  final Widget Function(BuildContext context, int index) pageBuilder;

  /// Called when a bar tap opens a page, before it is shown, so its data can
  /// start loading on the same frame. Not called for the start page.
  final ValueChanged<int>? onPageEntered;

  @override
  State<InterfaceShell> createState() => _InterfaceShellState();
}

class _InterfaceShellState extends State<InterfaceShell>
    with SingleTickerProviderStateMixin {
  static const Duration _barMotion = Duration(milliseconds: 200);

  /// Long enough to read as a change of page, short enough that a tap on the
  /// bar still feels immediate.
  static const Duration _fadeIn = Duration(milliseconds: 150);

  int _selectedIndex = 0;

  /// Pages opened so far, in the order they were first opened.
  final List<int> _visited = <int>[0];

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
  }

  @override
  void dispose() {
    _barController.dispose();
    super.dispose();
  }

  void _onItemTapped(int index) {
    if (_selectedIndex == index) {
      return;
    }

    widget.onPageEntered?.call(index);
    // The page left stays mounted out of sight; a field focused on it would
    // keep the keyboard up and take the typing.
    FocusManager.instance.primaryFocus?.unfocus();

    setState(() {
      _selectedIndex = index;
      if (!_visited.contains(index)) _visited.add(index);
    });
    _forgetUserScroll();
    // A page arriving under a hidden bar would leave no visible way back out
    // of it.
    _showBar();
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
  /// Only vertical scrolls count — a page's sideways strips surface here
  /// too, and must not move the bar. Only the user's own scrolling counts,
  /// and only once it has run [_barToggleDistance] one way: flipping on every
  /// change of direction made the bar flicker in and out under a finger that
  /// wavered.
  ///
  /// The bar floats over the page, so hiding it never moves the content and
  /// it can leave wherever there is page left to read. It does not start to
  /// within [_barEndRoom] of the end — that covers Home, exactly
  /// viewport-tall but kept scrollable for pull-to-refresh — and it comes
  /// back once the page comes to rest there, after any fling has landed. It
  /// used to come back while the page was still moving, so a fast flick
  /// turned it round half-way out.
  bool _onScroll(ScrollNotification notification) {
    if (notification.metrics.axis == Axis.horizontal) return false;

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
  /// Wired per page and checked against the active one: the pages kept out
  /// of sight report their own metrics too, for instance when the bar hands
  /// its height back, and a short hidden page must not pull the bar up over
  /// the page being read.
  bool _onPageScrollMetrics(int index, ScrollMetricsNotification notification) {
    if (index != _selectedIndex || notification.depth != 0) return false;
    if (notification.metrics.axis == Axis.horizontal) return false;
    if (notification.metrics.maxScrollExtent <= 0) _showBar();
    return false;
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
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            for (final int index in _visited)
              _PageSlot(
                key: ValueKey<int>(index),
                active: index == _selectedIndex,
                fadeIn: _fadeIn,
                child: _PageIndex(
                  index: index,
                  child: NotificationListener<ScrollMetricsNotification>(
                    onNotification: (ScrollMetricsNotification notification) =>
                        _onPageScrollMetrics(index, notification),
                    child: widget.pageBuilder(context, index),
                  ),
                ),
              ),
          ],
        ),
      ),
      // The row slides down out of a slot that keeps its size, so the bar
      // moving never lays the page out again; the system navigation inset
      // under it stays covered while the row is away — see
      // `LiftBottomNav.visibility`.
      bottomNavigationBar: LiftBottomNav(
        destinations: widget.destinations,
        selectedIndex: _selectedIndex,
        onTap: _onItemTapped,
        visibility: _barController,
      ),
    );
  }
}

/// Which page a scroll notification comes from.
class _PageIndex extends InheritedWidget {
  const _PageIndex({required this.index, required super.child});

  final int index;

  @override
  bool updateShouldNotify(_PageIndex oldWidget) => index != oldWidget.index;
}

/// One page of an [InterfaceShell]: shown and fading in while [active],
/// otherwise kept mounted but out of sight, hit-testing and tickers off.
class _PageSlot extends StatefulWidget {
  const _PageSlot({
    required this.active,
    required this.fadeIn,
    required this.child,
    super.key,
  });

  final bool active;
  final Duration fadeIn;
  final Widget child;

  @override
  State<_PageSlot> createState() => _PageSlotState();
}

class _PageSlotState extends State<_PageSlot>
    with SingleTickerProviderStateMixin {
  // The first page shows without a fade: there is nothing to fade from.
  late final AnimationController _opacity = AnimationController(
    duration: widget.fadeIn,
    vsync: this,
    value: widget.active ? 1 : 0,
  );

  late final Animation<double> _curved = CurvedAnimation(
    parent: _opacity,
    curve: Curves.easeOut,
  );

  @override
  void didUpdateWidget(_PageSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active == oldWidget.active) return;
    if (widget.active) {
      _opacity.forward(from: 0);
    } else {
      _opacity.value = 0;
    }
  }

  @override
  void dispose() {
    _opacity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool active = widget.active;
    return Offstage(
      offstage: !active,
      child: TickerMode(
        enabled: active,
        child: FadeTransition(opacity: _curved, child: widget.child),
      ),
    );
  }
}
