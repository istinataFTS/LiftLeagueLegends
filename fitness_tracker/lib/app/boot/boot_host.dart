import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/themes/lift_theme.dart';
import 'boot_logo.dart';
import 'boot_warm_up.dart';

/// What the app shows from its very first frame.
///
/// The logo assembles on the launch screen's colour while [bootstrap] runs.
/// Then the app is built underneath it, [warmUp] runs, and the logo pumps
/// once and fades to reveal the app. The app is only built once the logo
/// stands still: building Home takes tens of milliseconds, which would stall
/// the animation mid-move.
///
/// With the system's "remove animations" setting on, the logo shows still
/// and the app replaces it as soon as it is ready.
class BootHost extends StatefulWidget {
  const BootHost({
    required this.bootstrap,
    required this.app,
    this.warmUp = precacheFirstScreenImages,
    super.key,
  });

  final Future<void> Function() bootstrap;
  final WidgetBuilder app;

  /// Work to finish behind the logo once the app is built. The hand-over
  /// waits for it for at most [_BootHostState._warmUpLimit].
  final Future<void> Function(BuildContext context) warmUp;

  @override
  State<BootHost> createState() => _BootHostState();
}

class _BootHostState extends State<BootHost> with TickerProviderStateMixin {
  static const Duration _fadeDuration = Duration(milliseconds: 220);
  static const Duration _warmUpLimit = Duration(milliseconds: 1500);

  /// About the size of the launcher icon's artwork.
  static const double _logoWidth = 176;

  late final AnimationController _assemble = AnimationController(
    vsync: this,
    duration: BootLogo.assembleDuration,
  );
  late final AnimationController _pump = AnimationController(
    vsync: this,
    duration: BootLogo.pumpDuration,
  );
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: _fadeDuration,
  );
  late final Animation<double> _logoOpacity = ReverseAnimation(_fade);

  Timer? _warmUpTimer;
  bool _started = false;
  bool _showApp = false;
  bool _handingOver = false;
  bool _logoGone = false;

  bool get _reduceMotion => WidgetsBinding
      .instance
      .platformDispatcher
      .accessibilityFeatures
      .disableAnimations;

  @override
  void initState() {
    super.initState();
    _assemble.addStatusListener((AnimationStatus status) {
      if (status.isCompleted) _maybeShowApp();
    });
    _pump.addStatusListener((AnimationStatus status) {
      if (status.isCompleted) _fade.forward();
    });
    _fade.addStatusListener((AnimationStatus status) {
      if (status.isCompleted) setState(() => _logoGone = true);
    });

    if (_reduceMotion) {
      _assemble.value = 1;
    } else {
      _assemble.forward();
    }

    widget.bootstrap().then(
      (_) {
        _started = true;
        _maybeShowApp();
      },
      onError: (Object error, StackTrace stack) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stack,
            library: 'boot',
            context: ErrorDescription('while starting the app'),
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _warmUpTimer?.cancel();
    _assemble.dispose();
    _pump.dispose();
    _fade.dispose();
    super.dispose();
  }

  void _maybeShowApp() {
    if (!mounted || _showApp || !_started || !_assemble.isCompleted) return;
    setState(() => _showApp = true);
    // Let the app draw its first frame before warming up behind it.
    WidgetsBinding.instance.addPostFrameCallback((_) => _warmUpThenHandOver());
  }

  void _warmUpThenHandOver() {
    if (!mounted) return;
    bool handedOver = false;
    void handOver() {
      if (handedOver || !mounted) return;
      handedOver = true;
      _warmUpTimer?.cancel();
      if (_reduceMotion) {
        setState(() => _logoGone = true);
      } else {
        setState(() => _handingOver = true);
        _pump.forward();
      }
    }

    _warmUpTimer = Timer(_warmUpLimit, handOver);
    widget
        .warmUp(context)
        .catchError((Object error, StackTrace stack) {
          FlutterError.reportError(
            FlutterErrorDetails(
              exception: error,
              stack: stack,
              library: 'boot',
              context: ErrorDescription('while warming up the first screen'),
            ),
          );
        })
        .whenComplete(handOver);
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (_showApp)
            KeyedSubtree(
              key: const ValueKey<String>('boot-app'),
              child: widget.app(context),
            ),
          if (!_logoGone)
            IgnorePointer(
              key: const ValueKey<String>('boot-logo'),
              // Taps reach the app as soon as the logo starts to leave.
              ignoring: _handingOver,
              child: FadeTransition(
                opacity: _logoOpacity,
                child: ColoredBox(
                  color: LiftColors.background,
                  child: Center(
                    child: SizedBox(
                      width: _logoWidth,
                      child: BootLogo(assemble: _assemble, pump: _pump),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
