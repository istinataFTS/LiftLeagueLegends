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
import 'package:fitness_tracker/features/game/application/game_messages.dart';
import 'package:fitness_tracker/features/game/application/player_career_cubit.dart';
import 'package:fitness_tracker/features/game/application/player_search_cubit.dart';
import 'package:fitness_tracker/features/game/game.dart';
import 'package:fitness_tracker/features/game/presentation/pages/all_records_page.dart';
import 'package:fitness_tracker/features/game/presentation/pages/player_career_page.dart';
import 'package:fitness_tracker/features/settings/application/app_settings_cubit.dart';
import 'package:fitness_tracker/features/settings/presentation/settings_scope.dart';
import 'package:fitness_tracker/injection/injection_container.dart' as di;
import 'package:fitness_tracker/presentation/shared/widgets/player_avatar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockAppSettingsCubit extends MockCubit<AppSettingsState>
    implements AppSettingsCubit {}

class _MockPlayerCareerCubit extends MockCubit<PlayerCareerState>
    implements PlayerCareerCubit {}

class _MockBodyWeightCubit extends MockCubit<BodyWeightState>
    implements BodyWeightCubit {}

class _MockCareerCubit extends MockCubit<CareerState> implements CareerCubit {}

class _MockPlayerSearchCubit extends MockCubit<PlayerSearchState>
    implements PlayerSearchCubit {}

void main() {
  late _MockAppSettingsCubit settings;
  late _MockPlayerCareerCubit playerCareer;

  const UserProfileSummary bob = UserProfileSummary(
    id: 'user-2',
    username: 'bob',
  );
  PersonalRecord record(String name, double kg, int reps) => PersonalRecord(
    exerciseName: name,
    weightKg: kg,
    reps: reps,
    performedAt: DateTime(2026, 12, 3),
  );
  final PlayerCareerState ready = PlayerCareerState(
    status: PlayerCareerStatus.ready,
    profile: UserProfile(
      id: 'user-2',
      username: 'bob',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    ),
    theirs: CareerRecords(<PersonalRecord>[
      record('Bench Press', 110, 3),
      record('Squat', 160, 3),
      record('Barbell Row', 90, 8),
    ]),
    mine: CareerRecords(<PersonalRecord>[
      record('bench press', 95, 6),
      record('Barbell Row', 80, 10),
    ]),
  );

  void stub<S>(BlocBase<S> cubit, S state, [Stream<S>? stream]) {
    when(() => cubit.state).thenReturn(state);
    whenListen<S>(cubit, stream ?? const Stream.empty(), initialState: state);
  }

  setUp(() {
    settings = _MockAppSettingsCubit();
    playerCareer = _MockPlayerCareerCubit();
    stub<AppSettingsState>(
      settings,
      AppSettingsState.initial().copyWith(hasLoaded: true),
    );
    stub<PlayerCareerState>(playerCareer, ready);
    when(() => playerCareer.load(any())).thenAnswer((_) async {});
  });

  Widget wrap(Widget home, {List<BlocProvider> extra = const []}) {
    return MultiBlocProvider(
      providers: <BlocProvider>[
        BlocProvider<AppSettingsCubit>.value(value: settings),
        ...extra,
      ],
      child: SettingsScope(
        child: MaterialApp(theme: LiftTheme.dark(), home: home),
      ),
    );
  }

  Widget buildPage() => wrap(
    BlocProvider<PlayerCareerCubit>.value(
      value: playerCareer,
      child: const PlayerCareerPage(player: bob),
    ),
  );

  Future<void> pumpTall(WidgetTester tester, Widget widget) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(widget);
    await tester.pump();
  }

  testWidgets('shows their PRs with the user\'s beside them', (
    WidgetTester tester,
  ) async {
    await pumpTall(tester, buildPage());

    expect(find.text('bob'), findsWidgets);
    expect(find.text('110 kg × 3'), findsOneWidget);
    expect(find.text('YOU · 95 kg × 6'), findsOneWidget);
    expect(find.text('160 kg × 3'), findsOneWidget);
    // The user has no squat or deadlift.
    expect(find.text('YOU · No sets yet'), findsNWidgets(2));
  });

  testWidgets('a photo removed since the search stays removed', (
    WidgetTester tester,
  ) async {
    const UserProfileSummary bobWithOldPhoto = UserProfileSummary(
      id: 'user-2',
      username: 'bob',
      avatarUrl: 'https://x/storage/v1/object/public/avatars/user-2/a.jpg',
    );
    await pumpTall(
      tester,
      wrap(
        BlocProvider<PlayerCareerCubit>.value(
          value: playerCareer,
          child: const PlayerCareerPage(player: bobWithOldPhoto),
        ),
      ),
    );

    // The fetched profile (no photo) wins over the search result's link.
    expect(
      tester.widget<PlayerAvatar>(find.byType(PlayerAvatar)).photoUrl,
      isNull,
    );
  });

  testWidgets('says the weight is hidden when they hide it', (
    WidgetTester tester,
  ) async {
    await pumpTall(tester, buildPage());

    expect(find.text('Weight hidden'), findsOneWidget);
  });

  testWidgets('offline: says so and retries', (WidgetTester tester) async {
    stub<PlayerCareerState>(
      playerCareer,
      const PlayerCareerState(
        status: PlayerCareerStatus.error,
        errorMessage: GameMessages.playerOffline,
      ),
    );
    await pumpTall(tester, buildPage());

    expect(find.text(GameMessages.playerOffline), findsOneWidget);
    await tester.tap(find.text('RETRY'));
    await tester.pump();

    verify(() => playerCareer.load('user-2')).called(1);
  });

  testWidgets('All PRs lists every exercise with the user\'s beside it', (
    WidgetTester tester,
  ) async {
    await pumpTall(tester, buildPage());

    await tester.tap(find.text('ALL PRS'));
    await tester.pumpAndSettle();

    expect(find.byType(AllRecordsPage), findsOneWidget);
    expect(find.text('Barbell Row'), findsOneWidget);
    expect(find.text('90 kg × 8'), findsOneWidget);
    expect(find.text('YOU · 80 kg × 10'), findsOneWidget);
  });

  testWidgets('fits a 360 dp phone at the largest system font', (
    WidgetTester tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    stub<AppSettingsState>(
      settings,
      AppSettingsState.initial().copyWith(
        hasLoaded: true,
        settings: AppSettingsState.initial().settings.copyWith(
          weightUnit: WeightUnit.pounds,
        ),
      ),
    );
    stub<PlayerCareerState>(
      playerCareer,
      PlayerCareerState(
        status: PlayerCareerStatus.ready,
        profile: ready.profile,
        theirs: CareerRecords(<PersonalRecord>[
          record('Incline Dumbbell Press', 40.4, 12),
          record('Squat', 182.8, 12),
          record('Overhead Tricep Extension', 41.3, 12),
        ]),
        mine: CareerRecords(<PersonalRecord>[
          record('Incline Dumbbell Press', 38.5, 11),
          record('Squat', 181.4, 10),
          record('Overhead Tricep Extension', 40.4, 12),
        ]),
      ),
    );
    await pumpTall(tester, buildPage());
    await tester.ensureVisible(find.text('ALL PRS'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('ALL PRS'));
    await tester.pumpAndSettle();

    expect(find.byType(AllRecordsPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('All PRs with nothing logged says so', (
    WidgetTester tester,
  ) async {
    await pumpTall(
      tester,
      wrap(const AllRecordsPage(records: CareerRecords.empty)),
    );

    expect(find.text('No sets yet'), findsOneWidget);
  });

  group('from the search', () {
    setUp(() async {
      if (di.sl.isRegistered<PlayerCareerCubit>()) {
        await di.sl.unregister<PlayerCareerCubit>();
      }
      di.sl.registerFactory<PlayerCareerCubit>(() => playerCareer);
    });

    tearDown(() async {
      if (di.sl.isRegistered<PlayerCareerCubit>()) {
        await di.sl.unregister<PlayerCareerCubit>();
      }
    });

    testWidgets('tapping a result opens that player\'s Career', (
      WidgetTester tester,
    ) async {
      final _MockBodyWeightCubit weight = _MockBodyWeightCubit();
      final _MockCareerCubit career = _MockCareerCubit();
      final _MockPlayerSearchCubit search = _MockPlayerSearchCubit();
      stub<BodyWeightState>(
        weight,
        BodyWeightState(
          status: BodyWeightStatus.ready,
          weight: BodyWeight(weightKg: 80, weighedAt: DateTime(2026, 12)),
        ),
      );
      stub<CareerState>(career, const CareerState());
      stub<PlayerSearchState>(
        search,
        const PlayerSearchState(
          query: 'bo',
          status: PlayerSearchStatus.results,
          results: <UserProfileSummary>[bob],
        ),
      );
      await pumpTall(
        tester,
        wrap(
          const CareerPage(),
          extra: <BlocProvider>[
            BlocProvider<BodyWeightCubit>.value(value: weight),
            BlocProvider<CareerCubit>.value(value: career),
            BlocProvider<PlayerSearchCubit>.value(value: search),
          ],
        ),
      );

      await tester.tap(find.text('bob'));
      await tester.pumpAndSettle();

      expect(find.byType(PlayerCareerPage), findsOneWidget);
      verify(() => playerCareer.load('user-2')).called(1);
    });
  });
}
