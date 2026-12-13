import 'package:flutter/material.dart';

/// The logo assembling itself on the launch screen.
///
/// The six pieces are cut from `assets/branding/app_icon.png` by
/// `tool/branding/split_boot_logo.py`. Each sits on a full-size canvas, so
/// they stack back into the logo with no offsets, and every pivot below is
/// an [Alignment] on that shared canvas.
///
/// [assemble] runs 0 → 1 over [assembleDuration]: the orange L pops in, then
/// the top bar drops, the bottom block rises and the two arms swing up, each
/// one 100 ms after the last. [pump] runs 0 → 1 over [pumpDuration] and
/// swells the whole logo to 107 % and back.
class BootLogo extends StatefulWidget {
  const BootLogo({required this.assemble, required this.pump, super.key});

  final Animation<double> assemble;
  final Animation<double> pump;

  static const Duration assembleDuration = Duration(milliseconds: 800);
  static const Duration pumpDuration = Duration(milliseconds: 260);

  /// Width over height of the piece canvases.
  static const double aspectRatio = 624 / 600;

  static const String _dir = 'assets/branding/boot';
  static const String lUpper = '$_dir/l_upper.png';
  static const String lLower = '$_dir/l_lower.png';
  static const String barTop = '$_dir/bar_top.png';
  static const String blockBottom = '$_dir/block_bottom.png';
  static const String armLeft = '$_dir/arm_left.png';
  static const String armRight = '$_dir/arm_right.png';

  static const List<String> assetPaths = <String>[
    lUpper,
    lLower,
    barTop,
    blockBottom,
    armLeft,
    armRight,
  ];

  @override
  State<BootLogo> createState() => _BootLogoState();
}

class _BootLogoState extends State<BootLogo> {
  // Pivots, from the piece centres the split script prints. The L scales
  // about its own middle; each arm swings about its inner end.
  static const Alignment _lPivot = Alignment(-0.1, 0);
  static const Alignment _armLeftPivot = Alignment(-0.2, -0.1);
  static const Alignment _armRightPivot = Alignment(0.2, -0.1);

  /// How far an arm starts from rest, in turns: about 45°, hanging down.
  static const double _armSwing = 0.125;

  late final Animation<double> _lScale;
  late final Animation<double> _lOpacity;
  late final Animation<Offset> _barSlide;
  late final Animation<double> _barOpacity;
  late final Animation<Offset> _blockSlide;
  late final Animation<double> _blockOpacity;
  late final Animation<double> _armLeftTurn;
  late final Animation<double> _armLeftOpacity;
  late final Animation<double> _armRightTurn;
  late final Animation<double> _armRightOpacity;
  late final Animation<double> _pumpScale;

  @override
  void initState() {
    super.initState();
    final Animation<double> assemble = widget.assemble;

    // Start and length in ms on the 800 ms assemble timeline.
    Animation<double> span(int startMs, int lengthMs, Curve curve) {
      const double total = 800;
      return CurvedAnimation(
        parent: assemble,
        curve: Interval(
          startMs / total,
          (startMs + lengthMs) / total,
          curve: curve,
        ),
      );
    }

    Animation<double> fadeIn(int startMs) => span(startMs, 100, Curves.easeOut);

    _lScale = Tween<double>(
      begin: 0.3,
      end: 1,
    ).animate(span(0, 320, Curves.easeOutBack));
    _lOpacity = span(0, 160, Curves.easeOut);
    _barSlide = Tween<Offset>(
      begin: const Offset(0, -0.3),
      end: Offset.zero,
    ).animate(span(230, 270, Curves.easeOutBack));
    _barOpacity = fadeIn(230);
    _blockSlide = Tween<Offset>(
      begin: const Offset(0, 0.3),
      end: Offset.zero,
    ).animate(span(330, 270, Curves.easeOutBack));
    _blockOpacity = fadeIn(330);
    _armLeftTurn = Tween<double>(
      begin: -_armSwing,
      end: 0,
    ).animate(span(430, 270, Curves.easeOutBack));
    _armLeftOpacity = fadeIn(430);
    _armRightTurn = Tween<double>(
      begin: _armSwing,
      end: 0,
    ).animate(span(530, 270, Curves.easeOutBack));
    _armRightOpacity = fadeIn(530);

    _pumpScale = TweenSequence<double>(<TweenSequenceItem<double>>[
      TweenSequenceItem<double>(
        tween: Tween<double>(
          begin: 1,
          end: 1.07,
        ).chain(CurveTween(curve: Curves.easeOut)),
        weight: 45,
      ),
      TweenSequenceItem<double>(
        tween: Tween<double>(
          begin: 1.07,
          end: 1,
        ).chain(CurveTween(curve: Curves.easeInOut)),
        weight: 55,
      ),
    ]).animate(widget.pump);
  }

  /// The image's own opacity paints with that alpha directly; an [Opacity]
  /// widget would render each piece into a separate layer first.
  static Widget _piece(String asset, Animation<double> opacity) => Image.asset(
    asset,
    opacity: opacity,
    fit: BoxFit.contain,
    gaplessPlayback: true,
  );

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: BootLogo.aspectRatio,
      child: ScaleTransition(
        scale: _pumpScale,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            SlideTransition(
              position: _barSlide,
              child: _piece(BootLogo.barTop, _barOpacity),
            ),
            SlideTransition(
              position: _blockSlide,
              child: _piece(BootLogo.blockBottom, _blockOpacity),
            ),
            RotationTransition(
              turns: _armLeftTurn,
              alignment: _armLeftPivot,
              child: _piece(BootLogo.armLeft, _armLeftOpacity),
            ),
            RotationTransition(
              turns: _armRightTurn,
              alignment: _armRightPivot,
              child: _piece(BootLogo.armRight, _armRightOpacity),
            ),
            // The L last, so it sits over the arms' inner ends as they swing.
            ScaleTransition(
              scale: _lScale,
              alignment: _lPivot,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  _piece(BootLogo.lUpper, _lOpacity),
                  _piece(BootLogo.lLower, _lOpacity),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
