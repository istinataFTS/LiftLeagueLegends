import 'dart:async';

import 'package:fitness_tracker/app/routes/app_router.dart';
import 'package:fitness_tracker/app/routes/app_routes.dart';
import 'package:fitness_tracker/core/auth/auth_session_service.dart';
import 'package:fitness_tracker/features/auth/presentation/sign_in_page.dart';
import 'package:fitness_tracker/injection/injection_container.dart' as di;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockAuthSessionService extends Mock implements AuthSessionService {}

void main() {
  // SignInPage builds a SignInCubit from the DI container.
  setUp(() async {
    if (di.sl.isRegistered<AuthSessionService>()) {
      await di.sl.unregister<AuthSessionService>();
    }
    di.sl.registerLazySingleton<AuthSessionService>(
      _MockAuthSessionService.new,
    );
  });

  tearDown(() async {
    if (di.sl.isRegistered<AuthSessionService>()) {
      await di.sl.unregister<AuthSessionService>();
    }
  });

  Future<void> pushSignIn(WidgetTester tester, {Object? arguments}) async {
    await tester.pumpWidget(
      const MaterialApp(
        onGenerateRoute: AppRouter.onGenerateRoute,
        home: SizedBox.shrink(),
      ),
    );
    final NavigatorState navigator = tester.state<NavigatorState>(
      find.byType(Navigator),
    );
    unawaited(navigator.pushNamed(AppRoutes.signIn, arguments: arguments));
    await tester.pumpAndSettle();
  }

  group('AppRouter sign-in route', () {
    testWidgets('passes the email argument to SignInPage as lockedEmail', (
      WidgetTester tester,
    ) async {
      await pushSignIn(tester, arguments: 'marin@test.com');

      expect(
        tester.widget<SignInPage>(find.byType(SignInPage)).lockedEmail,
        'marin@test.com',
      );
    });

    testWidgets('without an argument SignInPage is not locked', (
      WidgetTester tester,
    ) async {
      await pushSignIn(tester);

      expect(
        tester.widget<SignInPage>(find.byType(SignInPage)).lockedEmail,
        isNull,
      );
    });
  });
}
