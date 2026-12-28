import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:fitness_tracker/core/themes/lift_theme.dart';
import 'package:fitness_tracker/domain/entities/app_settings.dart';
import 'package:fitness_tracker/domain/entities/body_weight.dart';
import 'package:fitness_tracker/domain/entities/career_records.dart';
import 'package:fitness_tracker/domain/entities/personal_record.dart';
import 'package:fitness_tracker/domain/entities/user_profile.dart';
import 'package:fitness_tracker/domain/entities/user_profile_summary.dart';
import 'package:fitness_tracker/features/game/application/body_weight_cubit.dart';
import 'package:fitness_tracker/features/game/application/career_cubit.dart';
import 'package:fitness_tracker/features/game/application/player_search_cubit.dart';
import 'package:fitness_tracker/features/game/game.dart';
import 'package:fitness_tracker/features/game/presentation/career_format.dart';
import 'package:fitness_tracker/features/game/presentation/widgets/body_weight_form.dart';
import 'package:fitness_tracker/features/game/presentation/widgets/career_player_card.dart';
import 'package:fitness_tracker/features/settings/application/app_settings_cubit.dart';
import 'package:fitness_tracker/features/settings/presentation/settings_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockAppSettingsCubit extends MockCubit<AppSettingsState>
    implements AppSettingsCubit {}

class _MockBodyWeightCubit extends MockCubit<BodyWeightState>
    implements BodyWeightCubit {}

class _MockCareerCubit extends MockCubit<CareerState> implements CareerCubit {}

class _MockPlayerSearchCubit extends MockCubit<PlayerSearchState>
    implements PlayerSearchCubit {}

void main() {
  late _MockAppSettingsCubit settings;
  late _MockBodyWeightCubit weight;
  late _MockCareerCubit career;
  late _MockPlayerSearchCubit search;

  final UserProfile profile = UserProfile(
    id: 'user-1',
    username: 'marin',
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );
  PersonalRecord record(String name, double kg, int reps) => PersonalRecord(
    exerciseName: name,
    weightKg: kg,
    reps: reps,
    performedAt: DateTime(2026, 12, 3),
  );
  final BodyWeight bodyWeight = BodyWeight(
    weightKg: 82.5,
    weighedAt: DateTime(2026, 12, 18),
  );

  void stub<S>(BlocBase<S> cubit, S state) {
    when(() => cubit.state).thenReturn(state);
    whenListen<S>(cubit, const Stream.empty(), initialState: state);
  }

  void stubUnit(WeightUnit unit) {
    final AppSettingsState state = AppSettingsState.initial().copyWith(
      hasLoaded: true,
      settings: AppSettingsState.initial().settings.copyWith(weightUnit: unit),
    );
    stub<AppSettingsState>(settings, state);
  }

  setUp(() {
    settings = _MockAppSettingsCubit();
    weight = _MockBodyWeightCubit();
    career = _MockCareerCubit();
    search = _MockPlayerSearchCubit();
    stubUnit(WeightUnit.kilograms);
    stub<BodyWeightState>(
      weight,
      BodyWeightState(status: BodyWeightStatus.ready, weight: bodyWeight),
    );
    stub<CareerState>(
      career,
      CareerState(
        profile: profile,
        records: CareerRecords(<PersonalRecord>[
          record('Bench Press', 100, 5),
          record('Incline Dumbbell Press', 40, 8),
          record('Squat', 140, 3),
        ]),
      ),
    );
    stub<PlayerSearchState>(search, const PlayerSearchState());
    when(() => search.queryChanged(any())).thenReturn(null);
    when(() => weight.setVisible(any())).thenAnswer((_) async {});
    when(() => weight.save(any())).thenAnswer((_) async => true);
  });

  Widget buildSubject({Widget page = const CareerPage()}) {
    return MultiBlocProvider(
      providers: <BlocProvider<dynamic>>[
        BlocProvider<AppSettingsCubit>.value(value: settings),
        BlocProvider<BodyWeightCubit>.value(value: weight),
        BlocProvider<CareerCubit>.value(value: career),
        BlocProvider<PlayerSearchCubit>.value(value: search),
      ],
      child: SettingsScope(
        child: MaterialApp(theme: LiftTheme.dark(), home: page),
      ),
    );
  }

  Future<void> pumpCareer(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(buildSubject());
    await tester.pump();
  }

  testWidgets('shows the player, points, the three PRs and honors', (
    WidgetTester tester,
  ) async {
    await pumpCareer(tester);

    expect(find.text('marin'), findsOneWidget);
    expect(find.text('82.5 kg'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
    // 2 x 40 kg dumbbells = 106.7 kg bench-equivalent, more than 100 kg.
    expect(find.text('Incline DB press'), findsOneWidget);
    expect(find.text('2 × 40 kg × 8'), findsOneWidget);
    expect(find.text('140 kg × 3'), findsOneWidget);
    expect(find.text('No sets yet'), findsOneWidget); // deadlift
    expect(
      find.textContaining('No honors yet', skipOffstage: false),
      findsOneWidget,
    );
  });

  testWidgets('weights follow the kg/lb setting', (WidgetTester tester) async {
    stubUnit(WeightUnit.pounds);

    await pumpCareer(tester);

    expect(find.text('181.9 lbs'), findsOneWidget);
    expect(find.text('308.6 lbs × 3'), findsOneWidget);
  });

  testWidgets('the eye hides the weight from other players', (
    WidgetTester tester,
  ) async {
    await pumpCareer(tester);

    await tester.tap(find.byKey(CareerKeys.weightVisibility));
    await tester.pump();

    verify(() => weight.setVisible(false)).called(1);
  });

  testWidgets('typing searches and results replace the career', (
    WidgetTester tester,
  ) async {
    final StreamController<PlayerSearchState> states =
        StreamController<PlayerSearchState>();
    addTearDown(states.close);
    whenListen<PlayerSearchState>(
      search,
      states.stream,
      initialState: const PlayerSearchState(),
    );
    await pumpCareer(tester);

    await tester.enterText(find.byKey(CareerKeys.searchField), 'ma');
    verify(() => search.queryChanged('ma')).called(1);
    const PlayerSearchState found = PlayerSearchState(
      query: 'ma',
      status: PlayerSearchStatus.results,
      results: <UserProfileSummary>[
        UserProfileSummary(id: 'user-2', username: 'mario'),
      ],
    );
    when(() => search.state).thenReturn(found);
    states.add(found);
    await tester.pump();

    expect(find.text('mario'), findsOneWidget);
    expect(find.text('140 kg × 3'), findsNothing);
  });

  testWidgets('a search still running when the page is rebuilt keeps its '
      'text', (WidgetTester tester) async {
    // The weight gate can take the Game pages down and bring them back
    // while the search (which lives above them) still holds a query.
    stub<PlayerSearchState>(
      search,
      const PlayerSearchState(
        query: 'ma',
        status: PlayerSearchStatus.results,
        results: <UserProfileSummary>[
          UserProfileSummary(id: 'user-2', username: 'mario'),
        ],
      ),
    );
    await pumpCareer(tester);

    expect(
      tester
          .widget<TextField>(find.byKey(CareerKeys.searchField))
          .controller
          ?.text,
      'ma',
    );
    expect(find.byIcon(Icons.close), findsOneWidget);
  });

  testWidgets('tapping the photo offers gallery and camera', (
    WidgetTester tester,
  ) async {
    await pumpCareer(tester);

    await tester.tap(find.byKey(CareerKeys.photo));
    await tester.pumpAndSettle();

    expect(find.text('Choose from gallery'), findsOneWidget);
    expect(find.text('Take a photo'), findsOneWidget);
    expect(find.text('Remove photo'), findsNothing);
  });

  testWidgets('the weight dialog saves in kilograms', (
    WidgetTester tester,
  ) async {
    await pumpCareer(tester);

    await tester.tap(find.byKey(CareerKeys.weight));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(BodyWeightFormKeys.field), '84');
    await tester.tap(find.byKey(BodyWeightFormKeys.save));
    await tester.pumpAndSettle();

    verify(() => weight.save(84)).called(1);
  });

  group('BodyWeightForm.parseKg', () {
    test('reads kilograms, with a comma or a point', () {
      expect(BodyWeightForm.parseKg('82,5', WeightUnit.kilograms), 82.5);
      expect(BodyWeightForm.parseKg(' 30 ', WeightUnit.kilograms), 30);
    });

    test('converts pounds without losing the number typed', () {
      final double? kg = BodyWeightForm.parseKg('180', WeightUnit.pounds);

      expect(kg, closeTo(81.647, 0.001));
      expect(CareerFormat.weight(kg!, WeightUnit.pounds), '180 lbs');
      expect(CareerFormat.weightNumber(kg, WeightUnit.pounds), '180');
      // 197 lb comes back from kilograms as 197.00000000000003 lb.
      expect(
        CareerFormat.weight(
          BodyWeightForm.parseKg('197', WeightUnit.pounds)!,
          WeightUnit.pounds,
        ),
        '197 lbs',
      );
      expect(
        CareerFormat.weight(
          BodyWeightForm.parseKg('180.5', WeightUnit.pounds)!,
          WeightUnit.pounds,
        ),
        '180.5 lbs',
      );
    });

    test('accepts both ends of the range it shows', () {
      expect(BodyWeightForm.rangeIn(WeightUnit.kilograms), (30, 300));
      expect(BodyWeightForm.parseKg('30', WeightUnit.kilograms), 30);
      expect(BodyWeightForm.parseKg('300', WeightUnit.kilograms), 300);

      expect(BodyWeightForm.rangeIn(WeightUnit.pounds), (67, 661));
      expect(BodyWeightForm.parseKg('67', WeightUnit.pounds), isNotNull);
      expect(BodyWeightForm.parseKg('661', WeightUnit.pounds), isNotNull);
      expect(BodyWeightForm.parseKg('66', WeightUnit.pounds), isNull);
      expect(BodyWeightForm.parseKg('661.4', WeightUnit.pounds), isNull);
    });

    test('refuses weights outside 30-300 kg and non-numbers', () {
      expect(BodyWeightForm.parseKg('29.9', WeightUnit.kilograms), isNull);
      expect(BodyWeightForm.parseKg('301', WeightUnit.kilograms), isNull);
      expect(BodyWeightForm.parseKg('700', WeightUnit.pounds), isNull);
      expect(BodyWeightForm.parseKg('abc', WeightUnit.kilograms), isNull);
    });
  });

  testWidgets('a weight typed before switching kg/lb is converted, not '
      'reread', (WidgetTester tester) async {
    stub<BodyWeightState>(
      weight,
      const BodyWeightState(status: BodyWeightStatus.needed),
    );
    final StreamController<AppSettingsState> units =
        StreamController<AppSettingsState>();
    addTearDown(units.close);
    AppSettingsState inUnit(WeightUnit unit) =>
        AppSettingsState.initial().copyWith(
          hasLoaded: true,
          settings: AppSettingsState.initial().settings.copyWith(
            weightUnit: unit,
          ),
        );
    when(() => settings.state).thenReturn(inUnit(WeightUnit.kilograms));
    whenListen<AppSettingsState>(
      settings,
      units.stream,
      initialState: inUnit(WeightUnit.kilograms),
    );
    await tester.pumpWidget(buildSubject(page: const BodyWeightGatePage()));
    await tester.pump();
    await tester.enterText(find.byKey(BodyWeightFormKeys.field), '80');

    // Changed in Training's settings while the gate stayed open.
    when(() => settings.state).thenReturn(inUnit(WeightUnit.pounds));
    units.add(inUnit(WeightUnit.pounds));
    await tester.pump();

    expect(
      tester
          .widget<TextField>(find.byKey(BodyWeightFormKeys.field))
          .controller
          ?.text,
      '176.4',
    );
    await tester.tap(find.byKey(BodyWeightFormKeys.save));
    await tester.pump();
    final double saved =
        verify(() => weight.save(captureAny())).captured.single as double;
    expect(saved, closeTo(80, 0.05));
  });

  testWidgets('the gate refuses an out-of-range weight in the user unit', (
    WidgetTester tester,
  ) async {
    stub<BodyWeightState>(
      weight,
      const BodyWeightState(status: BodyWeightStatus.needed),
    );
    stubUnit(WeightUnit.pounds);
    await tester.pumpWidget(buildSubject(page: const BodyWeightGatePage()));
    await tester.pump();

    await tester.enterText(find.byKey(BodyWeightFormKeys.field), '50');
    await tester.tap(find.byKey(BodyWeightFormKeys.save));
    await tester.pump();

    expect(find.text('Enter a weight between 67 and 661 lbs.'), findsOneWidget);
    verifyNever(() => weight.save(any()));
  });

  testWidgets('the gate says who will see the weight before it is saved', (
    WidgetTester tester,
  ) async {
    Future<void> pumpGate(BodyWeight? current) async {
      stub<BodyWeightState>(
        weight,
        BodyWeightState(status: BodyWeightStatus.needed, weight: current),
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(buildSubject(page: const BodyWeightGatePage()));
      await tester.pump();
    }

    const String visible =
        'Other players can see it. You can hide it in Career.';
    const String hidden = 'It stays hidden from other players.';

    await pumpGate(null);
    expect(find.text(visible), findsOneWidget);
    expect(find.text(hidden), findsNothing);

    await pumpGate(bodyWeight);
    expect(find.text(visible), findsOneWidget);

    // Asked again after two months, with the weight hidden since.
    await pumpGate(bodyWeight.copyWith(isVisible: false));
    expect(find.text(visible), findsNothing);
    expect(find.text(hidden), findsOneWidget);
  });
}
