import 'dart:developer' show Timeline;
import 'dart:ui';

import 'package:fitness_tracker/core/constants/app_strings.dart';
import 'package:fitness_tracker/features/home/presentation/home_page_keys.dart';
import 'package:fitness_tracker/main.dart' as app;
import 'package:fitness_tracker/presentation/navigation/lift_bottom_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'frame_report.dart';

/// With `--dart-define=PERF_TRACE_BUILDS=true`, the tab tour is recorded
/// step by step instead of measured, and the report lists what the app was
/// doing during its slowest frame. The recording itself slows every frame
/// down, so the frame numbers of such a run don't count.
const bool _traceBuilds = bool.fromEnvironment('PERF_TRACE_BUILDS');

/// Drives the real app through the interactions that feel laggy and records
/// how many frames miss the display's refresh deadline in each one.
///
/// It runs against whoever is signed in on the phone, with their data, so
/// the numbers match what that person sees. It only swipes, scrolls and
/// flips the body figure; it never taps anything that saves.
///
/// Run from `fitness_tracker/` with the phone connected, unlocked and signed
/// in (profile mode, so the code is optimised like a release build):
///
/// ```sh
/// flutter drive --profile --keep-app-running --no-dds -d <device-id> \
///   --driver=test_driver/perf_driver.dart \
///   --target=integration_test/perf/smoothness_test.dart
/// ```
///
/// Keep `--keep-app-running`: without it `flutter drive` uninstalls the app
/// when the run ends, which wipes the phone's data and signs the user out.
/// `--no-dds` lets the test record a timeline of itself.
///
/// The test binding redraws the screen on every vsync, even when nothing
/// changes, so a scenario's frame count includes those idle frames. Compare
/// dropped-frame counts between runs, not percentages.
void main() {
  final IntegrationTestWidgetsFlutterBinding binding =
      IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // Frames come from the device's vsync, as in the real app, rather than
  // from the test asking for them.
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.benchmarkLive;

  // Off, as in the real app unless an accessibility service is running:
  // building the screen-reader tree adds work to every frame.
  testWidgets('smoothness', semanticsEnabled: false, (
    WidgetTester tester,
  ) async {
    await app.main();

    final _Driver driver = _Driver(tester, binding);
    await driver.waitFor(
      find.byKey(HomePageKeys.bodyVisualFlipButtonKey),
      because: 'Home did not open. Is someone signed in on the phone?',
    );
    await driver.settle();

    final double refreshRate =
        binding.platformDispatcher.displays.first.refreshRate;
    final Duration budget = Duration(
      microseconds: (Duration.microsecondsPerSecond / refreshRate).round(),
    );
    binding.reportData = <String, dynamic>{
      'device': <String, Object>{'refresh_hz': refreshRate},
    };

    Future<void> measure(String name, Future<void> Function() action) async {
      // The host can watch the device log for this line, e.g. to take a
      // screenshot while a scenario runs.
      debugPrint('PERF_SCENARIO $name');
      final FrameReport report = await driver.record(action, budget: budget);
      binding.reportData![name] = report.toJson();
      final Map<String, String> steps = driver.lastSteps;
      if (steps.isNotEmpty) binding.reportData!['steps_$name'] = steps;
    }

    // History takes horizontal drags for its own month swipe, so the way
    // back out of it is the bar.
    final List<(String, Future<void> Function())>
    tour = <(String, Future<void> Function())>[
      for (
        int round = 1;
        round <= 2;
        round++
      ) ...<(String, Future<void> Function())>[
        (
          '$round swipe home to log',
          () => driver.swipePage(toward: _Swipe.next, expectTab: _Tab.log),
        ),
        (
          '$round swipe log to history',
          () => driver.swipePage(toward: _Swipe.next, expectTab: _Tab.history),
        ),
        ('$round tap log', () => driver.tapTab(_Tab.log)),
        (
          '$round swipe log to home',
          () => driver.swipePage(toward: _Swipe.previous, expectTab: _Tab.home),
        ),
      ],
      ('tap library', () => driver.tapTab(_Tab.library)),
      (
        'swipe library to profile',
        () => driver.swipePage(toward: _Swipe.next, expectTab: _Tab.profile),
      ),
      (
        'swipe profile to library',
        () =>
            driver.swipePage(toward: _Swipe.previous, expectTab: _Tab.library),
      ),
      ('tap home', () => driver.tapTab(_Tab.home)),
    ];

    if (_traceBuilds) {
      // One short recording per step: a long one overflows the timeline
      // buffer and loses the first steps, where pages are built.
      for (final (String name, Future<void> Function() step) in tour) {
        binding.reportData!['diag_$name'] = await driver.traceWorstFrame(step);
      }
      return;
    }

    Future<void> tabTour() async {
      for (final (String name, Future<void> Function() step) in tour) {
        driver.markStep(name);
        await step();
      }
    }

    await measure('tab_swipes', tabTour);

    await measure('figure_flip', () async {
      for (int i = 0; i < 6; i++) {
        await tester.tap(find.byKey(HomePageKeys.bodyVisualFlipButtonKey));
        await driver.settle();
      }
    });

    await driver.tapTab(_Tab.history);
    await measure('history_scroll', driver.flingUpAndDown);

    await driver.tapTab(_Tab.log);
    await measure('log_scroll', driver.flingUpAndDown);

    await driver.tapTab(_Tab.home);
  });
}

enum _Tab {
  home(AppStrings.navHome),
  log(AppStrings.navLog),
  history(AppStrings.navHistory),
  library(AppStrings.navLibrary),
  profile(AppStrings.navProfile);

  const _Tab(this.label);

  final String label;
}

enum _Swipe { next, previous }

/// Finger-speed gestures with real-time pauses between them.
class _Driver {
  _Driver(this.tester, this.binding);

  final WidgetTester tester;
  final IntegrationTestWidgetsFlutterBinding binding;

  /// Pointer samples per second; the S22's screen reports touches faster
  /// than 120 Hz, so this is on the cautious side.
  static const double _touchRate = 120;

  Size get _screen => tester.view.physicalSize / tester.view.devicePixelRatio;

  /// Long enough for a page swipe, a scroll fling or a flip to finish.
  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 1200));

  Future<void> waitFor(
    Finder finder, {
    required String because,
    Duration timeout = const Duration(seconds: 60),
  }) async {
    final DateTime giveUp = DateTime.now().add(timeout);
    while (finder.evaluate().isEmpty) {
      if (DateTime.now().isAfter(giveUp)) {
        throw TestFailure('$because\nOn screen: ${_visibleText()}');
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  final List<(String, int)> _stepStarts = <(String, int)>[];

  /// Per-step results of the last [record] whose action called [markStep].
  Map<String, String> lastSteps = const <String, String>{};

  /// Starts a named step inside a [record]ed action, so its frames can be
  /// reported on their own.
  void markStep(String name) => _stepStarts.add((name, Timeline.now));

  /// Collects every frame drawn while [action] runs.
  Future<FrameReport> record(
    Future<void> Function() action, {
    required Duration budget,
  }) async {
    // The engine hands frame timings over in batches about once a second.
    // Wait out the previous batch before listening, and the last one after.
    await Future<void>.delayed(const Duration(seconds: 2));
    _stepStarts.clear();
    final List<FrameTiming> timings = <FrameTiming>[];
    binding.addTimingsCallback(timings.addAll);
    await action();
    await Future<void>.delayed(const Duration(seconds: 2));
    binding.removeTimingsCallback(timings.addAll);
    lastSteps = _byStep(timings, budget);
    return FrameReport.fromTimings(timings, budget: budget);
  }

  /// Frame timestamps and [Timeline.now] share the device's monotonic clock,
  /// so each frame belongs to the last step that started before its vsync.
  Map<String, String> _byStep(List<FrameTiming> timings, Duration budget) {
    if (_stepStarts.isEmpty) return const <String, String>{};
    final Map<String, List<FrameTiming>> groups = <String, List<FrameTiming>>{
      'before first step': <FrameTiming>[],
      for (final (String name, _) in _stepStarts) name: <FrameTiming>[],
    };
    for (final FrameTiming t in timings) {
      final int vsync = t.timestampInMicroseconds(FramePhase.vsyncStart);
      String group = 'before first step';
      for (final (String name, int start) in _stepStarts) {
        if (start > vsync) break;
        group = name;
      }
      groups[group]!.add(t);
    }
    return <String, String>{
      for (final MapEntry<String, List<FrameTiming>> g in groups.entries)
        g.key: _stepLine(FrameReport.fromTimings(g.value, budget: budget)),
    };
  }

  static String _stepLine(FrameReport r) =>
      '${r.frameCount} frames, ${r.droppedFrames} late, worst build '
      '${r.build.worst.inMicroseconds / 1000} ms, worst raster '
      '${r.raster.worst.inMicroseconds / 1000} ms';

  /// Records every widget build, layout and paint while [action] runs, and
  /// reports the slowest frame on the UI thread: which steps took the time
  /// themselves (excluding what they called), summed per step name, and the
  /// longest individual steps, which trace the path down to them.
  Future<Map<String, Object>> traceWorstFrame(
    Future<void> Function() action,
  ) async {
    debugProfileBuildsEnabled = true;
    debugProfileLayoutsEnabled = true;
    debugProfilePaintsEnabled = true;
    try {
      final timeline = await binding.traceTimeline(
        action,
        streams: const <String>['Dart', 'Embedder'],
      );
      return _worstUiFrame(<Map<String, dynamic>>[
        for (final event in timeline.traceEvents ?? const <Never>[])
          if (event.json != null) event.json!,
      ]);
    } finally {
      debugProfileBuildsEnabled = false;
      debugProfileLayoutsEnabled = false;
      debugProfilePaintsEnabled = false;
    }
  }

  Future<void> swipePage({
    required _Swipe toward,
    required _Tab expectTab,
  }) async {
    final Size screen = _screen;
    final double distance = screen.width * 0.7;
    final Offset start = toward == _Swipe.next
        ? Offset(screen.width * 0.85, screen.height * 0.5)
        : Offset(screen.width * 0.15, screen.height * 0.5);
    await tester.timedDragFrom(
      start,
      Offset(toward == _Swipe.next ? -distance : distance, 0),
      const Duration(milliseconds: 250),
      frequency: _touchRate,
    );
    await settle();
    _expectTab(expectTab);
  }

  Future<void> tapTab(_Tab tab) async {
    await tester.tap(
      find.descendant(
        of: find.byType(LiftBottomNav),
        matching: find.text(tab.label.toUpperCase()),
      ),
    );
    await settle();
    _expectTab(tab);
  }

  /// Three quick flicks down the page, then two back up. One fewer on the
  /// way back so the last one doesn't land on the top edge and start a
  /// pull-to-refresh.
  Future<void> flingUpAndDown() async {
    final Size screen = _screen;
    final Offset low = Offset(screen.width * 0.5, screen.height * 0.7);
    final Offset high = Offset(screen.width * 0.5, screen.height * 0.3);
    final double distance = low.dy - high.dy;
    for (int i = 0; i < 3; i++) {
      await _flick(low, Offset(0, -distance));
    }
    for (int i = 0; i < 2; i++) {
      await _flick(high, Offset(0, distance));
    }
  }

  Future<void> _flick(Offset start, Offset offset) async {
    await tester.timedDragFrom(
      start,
      offset,
      const Duration(milliseconds: 200),
      frequency: _touchRate,
    );
    await settle();
  }

  /// The plain text on screen, to say where the app got stuck.
  String _visibleText() => find
      .byType(Text)
      .evaluate()
      .map((Element e) => (e.widget as Text).data)
      .whereType<String>()
      .where((String s) => s.trim().isNotEmpty)
      .take(40)
      .join(' | ');

  void _expectTab(_Tab tab) {
    final int selected = tester
        .widget<LiftBottomNav>(find.byType(LiftBottomNav))
        .selectedIndex;
    if (selected != tab.index) {
      throw TestFailure(
        'Expected to be on ${tab.label}, '
        'but the bar shows ${_Tab.values[selected].label}.',
      );
    }
  }
}

/// One timed step from a recorded timeline, in microseconds.
class _Span {
  _Span(this.name, this.thread, this.start, this.end);

  final String name;
  final Object? thread;
  final int start;
  final int end;
  int childTime = 0;

  int get length => end - start;
  int get selfTime => length - childTime;

  bool contains(_Span other) =>
      other.thread == thread && other.start >= start && other.end <= end;
}

Map<String, Object> _worstUiFrame(List<Map<String, dynamic>> events) {
  events.sort(
    (a, b) => ((a['ts'] ?? 0) as num).compareTo((b['ts'] ?? 0) as num),
  );

  final List<_Span> spans = <_Span>[];
  final Map<Object?, List<Map<String, dynamic>>> open =
      <Object?, List<Map<String, dynamic>>>{};
  for (final Map<String, dynamic> e in events) {
    final Object? tid = e['tid'];
    final int ts = ((e['ts'] ?? 0) as num).toInt();
    switch (e['ph']) {
      case 'X':
        spans.add(
          _Span('${e['name']}', tid, ts, ts + ((e['dur'] ?? 0) as num).toInt()),
        );
      case 'B':
        open.putIfAbsent(tid, () => <Map<String, dynamic>>[]).add(e);
      case 'E':
        final List<Map<String, dynamic>>? stack = open[tid];
        if (stack == null || stack.isEmpty) break;
        final Map<String, dynamic> begin = stack.removeLast();
        spans.add(
          _Span('${begin['name']}', tid, (begin['ts'] as num).toInt(), ts),
        );
    }
  }

  // The engine wraps each frame's Dart work in this step, on whichever
  // thread runs Dart (Android's main thread in recent Flutter versions).
  final Iterable<_Span> frames = spans.where(
    (_Span s) => s.name == 'Animator::BeginFrame',
  );
  if (frames.isEmpty) {
    final Map<String, int> names = <String, int>{};
    for (final _Span s in spans) {
      names.update(s.name, (int c) => c + 1, ifAbsent: () => 1);
    }
    final List<String> common = names.keys.toList()
      ..sort((String a, String b) => names[b]!.compareTo(names[a]!));
    return <String, Object>{
      'error': 'no Animator::BeginFrame steps',
      'events': events.length,
      'threads': <String>[
        for (final Map<String, dynamic> e in events)
          if (e['ph'] == 'M' && e['name'] == 'thread_name')
            '${e['tid']}: ${(e['args'] as Map<String, dynamic>?)?['name']}',
      ],
      'common_steps': common.take(20).toList(),
    };
  }
  final _Span worst = frames.reduce(
    (_Span a, _Span b) => a.length >= b.length ? a : b,
  );

  // Parent of each step = the innermost step still open when it starts.
  final List<_Span> inside =
      spans.where((_Span s) => s != worst && worst.contains(s)).toList()..sort(
        (_Span a, _Span b) => a.start != b.start
            ? a.start.compareTo(b.start)
            : b.length.compareTo(a.length),
      );
  final List<_Span> parents = <_Span>[];
  for (final _Span span in inside) {
    while (parents.isNotEmpty && !parents.last.contains(span)) {
      parents.removeLast();
    }
    if (parents.isNotEmpty) parents.last.childTime += span.length;
    parents.add(span);
  }

  final Map<String, int> selfByName = <String, int>{};
  final Map<String, int> countByName = <String, int>{};
  for (final _Span span in inside) {
    selfByName.update(
      span.name,
      (int t) => t + span.selfTime,
      ifAbsent: () => span.selfTime,
    );
    countByName.update(span.name, (int c) => c + 1, ifAbsent: () => 1);
  }
  final List<String> bySelf = selfByName.keys.toList()
    ..sort((String a, String b) => selfByName[b]!.compareTo(selfByName[a]!));
  final List<_Span> byLength = List<_Span>.of(inside)
    ..sort((_Span a, _Span b) => b.length.compareTo(a.length));

  final List<int> frameLengths = frames.map((_Span s) => s.length).toList()
    ..sort((int a, int b) => b.compareTo(a));
  String ms(int us) => (us / 1000).toStringAsFixed(1);
  return <String, Object>{
    'frame_ms': ms(worst.length),
    'frames_recorded': frameLengths.length,
    'next_slowest_frames_ms': <String>[
      for (final int us in frameLengths.skip(1).take(4)) ms(us),
    ],
    'self_time_by_step': <String>[
      for (final String name in bySelf.take(10))
        '${ms(selfByName[name]!)} ms  $name ×${countByName[name]}',
    ],
    'longest_steps': <String>[
      for (final _Span span in byLength.take(40))
        '${ms(span.length)} ms  ${span.name}',
    ],
  };
}
