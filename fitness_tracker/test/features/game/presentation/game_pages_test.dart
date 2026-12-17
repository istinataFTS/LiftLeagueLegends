import 'package:fitness_tracker/core/themes/lift_theme.dart';
import 'package:fitness_tracker/features/game/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget buildSubject(Widget page) =>
      MaterialApp(theme: LiftTheme.dark(), home: page);

  bool isChecked(String name) => find
      .descendant(
        of: find.byKey(ValueKey<String>('loadout-$name')),
        matching: find.byIcon(Icons.check),
      )
      .evaluate()
      .isNotEmpty;

  group('PlayPage', () {
    testWidgets('offers a solo match and a party', (WidgetTester tester) async {
      await tester.pumpWidget(buildSubject(const PlayPage()));

      expect(find.text('SOLO MATCH'), findsOneWidget);
      expect(find.text('CREATE PARTY'), findsOneWidget);
      expect(find.text('No competition yet'), findsOneWidget);
    });

    testWidgets('a match button says it is coming soon', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(buildSubject(const PlayPage()));

      await tester.tap(find.text('SOLO MATCH'));
      await tester.pump();

      expect(find.text('Coming soon'), findsOneWidget);
    });
  });

  group('LoadoutPage', () {
    testWidgets('lists the four trainers and five styles', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(buildSubject(const LoadoutPage()));

      for (final String name in <String>[
        'David Goggins',
        'Mike Mentzer',
        'Arnold Schwarzenegger',
        'Eddie Hall',
        'Heavy lifting',
        'HIIT',
        'Balanced',
        'Volume training',
        'Cardio',
      ]) {
        await tester.scrollUntilVisible(find.text(name), 100);
        expect(find.text(name), findsOneWidget, reason: name);
      }
    });

    testWidgets('picking a trainer marks that one only', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(buildSubject(const LoadoutPage()));
      expect(find.byIcon(Icons.check), findsNothing);

      await tester.tap(find.text('Mike Mentzer'));
      await tester.pump();
      expect(isChecked('Mike Mentzer'), isTrue);
      expect(find.byIcon(Icons.check), findsOneWidget);

      await tester.tap(find.text('Eddie Hall'));
      await tester.pump();
      expect(isChecked('Eddie Hall'), isTrue);
      expect(find.byIcon(Icons.check), findsOneWidget);
    });
  });

  group('LeaderboardsPage', () {
    testWidgets('points has no lift filter; heavy lifting has three', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(buildSubject(const LeaderboardsPage()));

      expect(find.text('SEASON 1'), findsOneWidget);
      expect(find.text('BENCH'), findsNothing);

      await tester.tap(find.text('HEAVY LIFTING'));
      await tester.pump();

      expect(find.text('BENCH'), findsOneWidget);
      expect(find.text('DEADLIFT'), findsOneWidget);
      expect(find.text('SQUAT'), findsOneWidget);
    });

    testWidgets('each lift has its own standings', (WidgetTester tester) async {
      await tester.pumpWidget(buildSubject(const LeaderboardsPage()));
      await tester.tap(find.text('HEAVY LIFTING'));
      await tester.pump();
      expect(find.text('205 kg'), findsOneWidget);

      await tester.tap(find.text('DEADLIFT'));
      await tester.pump();
      expect(find.text('330 kg'), findsOneWidget);
      expect(find.text('205 kg'), findsNothing);

      // Back to points and again to heavy lifting: the lift picked stays.
      await tester.tap(find.text('POINTS'));
      await tester.pump();
      expect(find.text('12480 pts'), findsOneWidget);
      await tester.tap(find.text('HEAVY LIFTING'));
      await tester.pump();
      expect(find.text('330 kg'), findsOneWidget);
    });

    testWidgets('the rows say they are sample data', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(buildSubject(const LeaderboardsPage()));

      expect(find.text('SAMPLE DATA'), findsOneWidget);
    });
  });

  group('PlayersPage', () {
    testWidgets('takes a username and says search is coming', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(buildSubject(const PlayersPage()));

      await tester.enterText(find.byType(TextField), 'lifter');
      await tester.pump();

      expect(find.text('lifter'), findsOneWidget);
      expect(find.text('COMING SOON'), findsOneWidget);
    });
  });
}
