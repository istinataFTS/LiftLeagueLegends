import 'package:fitness_tracker/core/themes/lift_theme.dart';
import 'package:fitness_tracker/presentation/navigation/interface_indicator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late PageController controller;

  setUp(() => controller = PageController());
  tearDown(() => controller.dispose());

  Widget buildSubject({ValueChanged<int>? onSelected}) {
    return MaterialApp(
      theme: LiftTheme.dark(),
      home: Scaffold(
        body: Column(
          children: <Widget>[
            InterfaceIndicator(
              controller: controller,
              labels: const <String>['Training', 'Game'],
              onSelected: onSelected ?? (int _) {},
            ),
            Expanded(
              child: PageView(
                controller: controller,
                children: const <Widget>[SizedBox.expand(), SizedBox.expand()],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Color? colorOf(WidgetTester tester, String label) =>
      tester.widget<Text>(find.text(label)).style?.color;

  testWidgets('the side on screen is tinted, the other is dim', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());

    expect(colorOf(tester, 'TRAINING'), LiftColors.actionTint);
    expect(colorOf(tester, 'GAME'), LiftColors.textDim);

    controller.jumpToPage(1);
    await tester.pump();

    expect(colorOf(tester, 'TRAINING'), LiftColors.textDim);
    expect(colorOf(tester, 'GAME'), LiftColors.actionTint);
  });

  testWidgets('the tint follows the swipe part-way', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());

    controller.jumpTo(controller.position.viewportDimension / 2);
    await tester.pump();

    final Color halfway = Color.lerp(
      LiftColors.textDim,
      LiftColors.actionTint,
      0.5,
    )!;
    expect(colorOf(tester, 'TRAINING'), halfway);
    expect(colorOf(tester, 'GAME'), halfway);
  });

  testWidgets('tapping a label asks for that side', (
    WidgetTester tester,
  ) async {
    final List<int> selected = <int>[];
    await tester.pumpWidget(buildSubject(onSelected: selected.add));

    await tester.tap(find.text('GAME'));
    await tester.tap(find.text('TRAINING'));

    expect(selected, <int>[1, 0]);
  });
}
