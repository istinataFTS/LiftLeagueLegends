import 'package:fitness_tracker/app/lift_scroll_behavior.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget buildList({ScrollBehavior? behavior}) {
    return MaterialApp(
      scrollBehavior: behavior,
      home: ListView(
        children: List<Widget>.generate(
          40,
          (int i) => SizedBox(height: 60, child: Text('row $i')),
        ),
      ),
    );
  }

  /// How far a row below the top moves while a finger holds a pull past
  /// the top of the list.
  Future<double> rowShiftWhilePulling(WidgetTester tester) async {
    final double resting = tester.getTopLeft(find.text('row 5')).dy;
    final TestGesture gesture = await tester.startGesture(
      tester.getCenter(find.byType(ListView)),
    );
    // A frame per step, as a real drag delivers it: the stretch builds up
    // over the frames of the pull.
    for (int i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(milliseconds: 16));
    }
    final double pulled = tester.getTopLeft(find.text('row 5')).dy;
    await gesture.up();
    await tester.pumpAndSettle();
    return pulled - resting;
  }

  // The stretch drew the whole list into an off-screen layer, and setting
  // that up when a moving list hit an edge cost 23–53 ms in one frame on the
  // phone.
  testWidgets(
    'lists stop at their edges with no stretch or glow',
    (WidgetTester tester) async {
      // Without it, Material 3 on Android stretches the rows apart.
      await tester.pumpWidget(buildList());
      expect(find.byType(StretchingOverscrollIndicator), findsOneWidget);
      expect(await rowShiftWhilePulling(tester), greaterThan(0));

      await tester.pumpWidget(buildList(behavior: const LiftScrollBehavior()));
      expect(find.byType(StretchingOverscrollIndicator), findsNothing);
      expect(find.byType(GlowingOverscrollIndicator), findsNothing);
      expect(await rowShiftWhilePulling(tester), 0);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  test('every pointer can drag a list', () {
    expect(
      const LiftScrollBehavior().dragDevices,
      containsAll(<PointerDeviceKind>[
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.stylus,
        PointerDeviceKind.unknown,
      ]),
    );
  });
}
