import 'package:bloc_test/bloc_test.dart';
import 'package:fitness_tracker/app/reauth_banner.dart';
import 'package:fitness_tracker/app/routes/app_routes.dart';
import 'package:fitness_tracker/domain/entities/app_session.dart';
import 'package:fitness_tracker/domain/entities/app_user.dart';
import 'package:fitness_tracker/features/profile/application/profile_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockProfileCubit extends MockCubit<ProfileState>
    implements ProfileCubit {}

const AppUser _user = AppUser(id: 'user-1', email: 'marin@test.com');

ProfileState _state({required bool needsReauthentication}) => ProfileState(
  session: AppSession(
    user: _user,
    needsReauthentication: needsReauthentication,
  ),
  isLoading: false,
  hasLoaded: true,
);

/// Stands in for BottomNavigation; counts how often its State is created so
/// a test can prove the app below the banner keeps its state.
class _ChildProbe extends StatefulWidget {
  const _ChildProbe();

  static int statesCreated = 0;

  @override
  State<_ChildProbe> createState() => _ChildProbeState();
}

class _ChildProbeState extends State<_ChildProbe> {
  @override
  void initState() {
    super.initState();
    _ChildProbe.statesCreated++;
  }

  @override
  Widget build(BuildContext context) => const Text('app body');
}

void main() {
  setUp(() {
    _ChildProbe.statesCreated = 0;
  });

  Widget buildSubject(ProfileCubit cubit) {
    return BlocProvider<ProfileCubit>.value(
      value: cubit,
      child: MaterialApp(
        onGenerateRoute: (RouteSettings settings) {
          if (settings.name == AppRoutes.signIn) {
            return MaterialPageRoute<bool>(
              settings: settings,
              builder: (_) =>
                  Scaffold(body: Text('sign-in for ${settings.arguments}')),
            );
          }
          return null;
        },
        home: const ReauthBanner(child: _ChildProbe()),
      ),
    );
  }

  group('ReauthBanner', () {
    testWidgets('is hidden while the server login is valid', (
      WidgetTester tester,
    ) async {
      final cubit = _MockProfileCubit();
      when(() => cubit.state).thenReturn(_state(needsReauthentication: false));

      await tester.pumpWidget(buildSubject(cubit));
      await tester.pumpAndSettle();

      expect(find.byKey(ReauthBanner.bannerKey), findsNothing);
      expect(find.text('Sign in again to sync'), findsNothing);
      expect(find.text('app body'), findsOneWidget);
    });

    testWidgets('shows the notice above the app when the login is lost', (
      WidgetTester tester,
    ) async {
      final cubit = _MockProfileCubit();
      when(() => cubit.state).thenReturn(_state(needsReauthentication: true));

      await tester.pumpWidget(buildSubject(cubit));
      await tester.pumpAndSettle();

      expect(find.byKey(ReauthBanner.bannerKey), findsOneWidget);
      expect(find.text('Sign in again to sync'), findsOneWidget);
      expect(find.byIcon(Icons.cloud_off_outlined), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Sign in'), findsOneWidget);
      expect(find.text('app body'), findsOneWidget);
    });

    testWidgets('Sign in pushes the sign-in route with the account email', (
      WidgetTester tester,
    ) async {
      final cubit = _MockProfileCubit();
      when(() => cubit.state).thenReturn(_state(needsReauthentication: true));

      await tester.pumpWidget(buildSubject(cubit));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ReauthBanner.signInButtonKey));
      await tester.pumpAndSettle();

      expect(find.text('sign-in for marin@test.com'), findsOneWidget);
    });

    testWidgets('keeps the app below it when the notice appears', (
      WidgetTester tester,
    ) async {
      final cubit = _MockProfileCubit();
      whenListen(
        cubit,
        Stream<ProfileState>.fromIterable(<ProfileState>[
          _state(needsReauthentication: true),
        ]),
        initialState: _state(needsReauthentication: false),
      );

      await tester.pumpWidget(buildSubject(cubit));
      expect(find.byKey(ReauthBanner.bannerKey), findsNothing);

      await tester.pump();

      expect(find.byKey(ReauthBanner.bannerKey), findsOneWidget);
      expect(_ChildProbe.statesCreated, 1);
    });
  });
}
