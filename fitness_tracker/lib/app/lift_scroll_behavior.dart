import 'dart:ui';

import 'package:flutter/material.dart';

/// How every scrollable in the app behaves: any pointer can drag it, and on
/// Android it stops at its edges with no overscroll effect.
///
/// Android 12+'s stretch effect draws the whole scrollable into an off-screen
/// layer for as long as it stretches. Setting that layer up when a moving
/// list hit its top or bottom took 23–53 ms in a single frame on a Galaxy S22
/// Ultra, against about 1.3 ms for a normal frame — the hitch felt at the
/// ends of History and Library, worst when a flick landed. A stretch started
/// from rest did not pay it, which is why it hid for so long. The older glow
/// would also have been cheap; the plain stop suits the flat Deep Mist pages.
///
/// Only the indicator goes; the physics stay the platform's. On iOS and macOS
/// that keeps the bounce, which moves the content itself and draws no
/// off-screen layer. Pull-to-refresh is a separate `RefreshIndicator` and does
/// not depend on this.
class LiftScrollBehavior extends MaterialScrollBehavior {
  const LiftScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const <PointerDeviceKind>{
    PointerDeviceKind.mouse,
    PointerDeviceKind.touch,
    PointerDeviceKind.stylus,
    PointerDeviceKind.unknown,
  };

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}
