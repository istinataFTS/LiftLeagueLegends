import 'dart:async';

import 'package:fitness_tracker/app/boot/boot_host.dart';
import 'package:fitness_tracker/app/boot/boot_logo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const Key appKey = Key('app');

  late Completer<void> bootstrap;
  late int warmUps;

  // Created per test, inside the test's fake clock: a completer made in
  // `setUp` completes on the real event loop, which the test never reaches.
  Widget buildSubject() {
    bootstrap = Completer<void>();
    warmUps = 0;
    return BootHost(
      bootstrap: () => bootstrap.future,
      app: (_) => const SizedBox(key: appKey),
      warmUp: (_) async => warmUps++,
    );
  }

  /// Long enough for the logo to assemble and for the hand-over after it.
  Future<void> playThrough(WidgetTester tester) async {
    for (int i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('the logo shows from the first frame, before the app is up', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());

    expect(find.byType(BootLogo), findsOneWidget);
    expect(find.byKey(appKey), findsNothing);
  });

  testWidgets('the app takes over once it is up and the logo has assembled', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    bootstrap.complete();
    await playThrough(tester);

    expect(find.byKey(appKey), findsOneWidget);
    expect(find.byType(BootLogo), findsNothing);
    expect(warmUps, 1);
  });

  testWidgets('the app is not built while the logo is still moving', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    bootstrap.complete();
    // Halfway through assembling: building the app here would stall it.
    await tester.pump(BootLogo.assembleDuration ~/ 2);

    expect(find.byKey(appKey), findsNothing);
  });

  testWidgets('the logo stays up for as long as the app takes to start', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    await playThrough(tester);

    expect(find.byType(BootLogo), findsOneWidget);
    expect(find.byKey(appKey), findsNothing);

    bootstrap.complete();
    await playThrough(tester);

    expect(find.byKey(appKey), findsOneWidget);
    expect(find.byType(BootLogo), findsNothing);
  });

  testWidgets('a start that fails is reported and leaves the logo up', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());
    bootstrap.completeError(StateError('no database'));
    await playThrough(tester);

    expect(tester.takeException(), isA<StateError>());
    expect(find.byType(BootLogo), findsOneWidget);
    expect(find.byKey(appKey), findsNothing);
  });

  testWidgets('with animations turned off, the app shows as soon as it is up', (
    WidgetTester tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    await tester.pumpWidget(buildSubject());
    bootstrap.complete();
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(find.byKey(appKey), findsOneWidget);
    expect(find.byType(BootLogo), findsNothing);
  });
}
