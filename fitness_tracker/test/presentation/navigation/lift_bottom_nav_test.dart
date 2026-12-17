import 'package:fitness_tracker/core/themes/lift_theme.dart';
import 'package:fitness_tracker/presentation/navigation/lift_bottom_nav.dart';
import 'package:fitness_tracker/presentation/navigation/shell_destinations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget buildSubject({
    List<LiftNavDestination> destinations = ShellDestinations.training,
    int selectedIndex = 0,
    ValueChanged<int>? onTap,
    Animation<double>? visibility,
    double bottomInset = 0,
  }) {
    return MaterialApp(
      theme: LiftTheme.dark(),
      builder: (BuildContext context, Widget? child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          padding: EdgeInsets.only(bottom: bottomInset),
          viewPadding: EdgeInsets.only(bottom: bottomInset),
        ),
        child: LiftGround(child: child ?? const SizedBox.shrink()),
      ),
      home: Scaffold(
        body: const SizedBox.expand(),
        bottomNavigationBar: LiftBottomNav(
          destinations: destinations,
          selectedIndex: selectedIndex,
          onTap: onTap ?? (int _) {},
          visibility: visibility,
        ),
      ),
    );
  }

  Color? colorOf(WidgetTester tester, String label) {
    return tester.widget<Text>(find.text(label)).style?.color;
  }

  group('LiftBottomNav', () {
    // The page lies under the bar and is padded by its height. A bar that
    // changed size as it hid laid the page out again on every frame of the
    // animation, and near the end of a page pulled the content back under
    // the finger.
    testWidgets('the bar keeps its size while the row slides away', (
      WidgetTester tester,
    ) async {
      const double inset = 48;
      final AnimationController controller = AnimationController(
        vsync: const TestVSync(),
        value: 1,
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        buildSubject(visibility: controller, bottomInset: inset),
      );

      final Size shown = tester.getSize(find.byType(LiftBottomNav));
      expect(shown.height, LiftBottomNav.rowHeight + inset);
      final double labelTop = tester.getTopLeft(find.text('HOME')).dy;

      controller.value = 0;
      await tester.pump();

      expect(tester.getSize(find.byType(LiftBottomNav)), shown);
      expect(
        tester.getTopLeft(find.text('HOME')).dy,
        labelTop + LiftBottomNav.rowHeight,
      );
    });

    // Content running underneath Android's gesture/3-button strip read as
    // one overlapping mess with it.
    testWidgets('the system navigation inset stays covered while the row is '
        'away', (WidgetTester tester) async {
      const double inset = 48;
      final AnimationController controller = AnimationController(
        vsync: const TestVSync(),
        value: 0,
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        buildSubject(visibility: controller, bottomInset: inset),
      );

      final Rect bar = tester.getRect(find.byType(LiftBottomNav));
      // Each ground is the same const widget, so they are told apart by
      // where they sit.
      final Iterable<Rect> grounds = find
          .descendant(
            of: find.byType(LiftBottomNav),
            matching: find.byType(LiftGround),
          )
          .evaluate()
          .map((Element e) {
            final RenderBox box = e.renderObject! as RenderBox;
            return box.localToGlobal(Offset.zero) & box.size;
          });
      final Size screen =
          tester.view.physicalSize / tester.view.devicePixelRatio;
      // A screen-sized ground lined up with the screen's bottom edge, under
      // the inset strip.
      expect(
        grounds.where(
          (Rect r) => r.bottom == bar.bottom && r.height == screen.height,
        ),
        isNotEmpty,
      );
    });

    testWidgets('a hidden row lets taps through to the page', (
      WidgetTester tester,
    ) async {
      final AnimationController controller = AnimationController(
        vsync: const TestVSync(),
        value: 0,
      );
      addTearDown(controller.dispose);
      final List<int> taps = <int>[];

      await tester.pumpWidget(
        buildSubject(visibility: controller, onTap: taps.add),
      );

      final Rect bar = tester.getRect(find.byType(LiftBottomNav));
      await tester.tapAt(bar.center);
      expect(taps, isEmpty);
    });

    testWidgets('the bar paints only the ground', (WidgetTester tester) async {
      await tester.pumpWidget(buildSubject());

      // No slab and no bounding hairline: the bar stands on `LiftGround` the
      // way the Log page's tab strip does. It floats over the page, so it
      // paints the slice of the ground under it, lined up with the screen —
      // anything else read as a docked chrome bar and drew a second
      // horizontal line under pages that already end in one.
      final Finder inBar = find.descendant(
        of: find.byType(LiftBottomNav),
        matching: find.byType(DecoratedBox),
      );
      // Only the bar's own grounds: the fixture wraps the whole app in one
      // too, and every box in the bar sits inside that.
      final Finder inGround = find.descendant(
        of: find.descendant(
          of: find.byType(LiftBottomNav),
          matching: find.byType(LiftGround),
        ),
        matching: find.byType(DecoratedBox),
      );
      final Set<DecoratedBox> groundBoxes = tester
          .widgetList<DecoratedBox>(inGround)
          .toSet();
      for (final DecoratedBox box in tester.widgetList<DecoratedBox>(inBar)) {
        expect(groundBoxes, contains(box));
      }

      final Iterable<Container> containers = tester.widgetList<Container>(
        find.descendant(
          of: find.byType(LiftBottomNav),
          matching: find.byType(Container),
        ),
      );
      expect(containers, isEmpty);
    });

    testWidgets('the active tab is marked by tint alone', (
      WidgetTester tester,
    ) async {
      await pumpAndCheck(tester, buildSubject(selectedIndex: 2));

      expect(colorOf(tester, 'HISTORY'), LiftColors.actionTint);
      for (final String label in <String>[
        'HOME',
        'LOG',
        'LIBRARY',
        'PROFILE',
      ]) {
        expect(colorOf(tester, label), LiftColors.textDim, reason: label);
      }

      // The icon carries the same tint, and it is the only other thing that
      // changes — there is no marker bar over the active destination.
      final Icon active = tester.widget<Icon>(find.byIcon(Icons.history));
      expect(active.color, LiftColors.actionTint);
    });

    testWidgets('every destination reports its tap', (
      WidgetTester tester,
    ) async {
      final List<int> taps = <int>[];
      await pumpAndCheck(tester, buildSubject(onTap: taps.add));

      for (final String label in <String>[
        'HOME',
        'LOG',
        'HISTORY',
        'LIBRARY',
        'PROFILE',
      ]) {
        await tester.tap(find.text(label));
      }

      expect(taps, <int>[0, 1, 2, 3, 4]);
    });

    testWidgets('the game interface gets its own four destinations', (
      WidgetTester tester,
    ) async {
      final List<int> taps = <int>[];
      await pumpAndCheck(
        tester,
        buildSubject(destinations: ShellDestinations.game, onTap: taps.add),
      );

      for (final String label in <String>[
        'PLAY',
        'LOADOUT',
        'LEADERBOARDS',
        'PLAYERS',
      ]) {
        await tester.tap(find.text(label));
      }

      expect(taps, <int>[0, 1, 2, 3]);
      expect(find.text('HOME'), findsNothing);
    });

    // At 360dp each of the game's four tabs is 90dp wide, and LEADERBOARDS
    // lost its last letter.
    testWidgets('a long label shrinks to fit a narrow phone', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await pumpAndCheck(
        tester,
        buildSubject(destinations: ShellDestinations.game, selectedIndex: 2),
      );

      final RenderParagraph label = tester.renderObject<RenderParagraph>(
        find.text('LEADERBOARDS'),
      );
      expect(label.didExceedMaxLines, isFalse);
      expect(tester.getRect(find.text('LEADERBOARDS')).width, lessThan(90));
    });
  });
}

Future<void> pumpAndCheck(WidgetTester tester, Widget subject) async {
  await tester.pumpWidget(subject);
  await tester.pumpAndSettle();
}
