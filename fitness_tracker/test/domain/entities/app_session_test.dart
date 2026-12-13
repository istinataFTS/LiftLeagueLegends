import 'package:fitness_tracker/domain/entities/app_session.dart';
import 'package:fitness_tracker/domain/entities/app_user.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const AppUser user = AppUser(id: 'user-1', email: 'user@test.com');

  group('AppSession.needsReauthentication', () {
    test('defaults to false', () {
      expect(const AppSession(user: user).needsReauthentication, isFalse);
    });

    test('is part of equality', () {
      expect(
        const AppSession(user: user, needsReauthentication: true),
        isNot(const AppSession(user: user)),
      );
    });

    test('copyWith sets the flag and keeps it across other changes', () {
      const AppSession session = AppSession(user: user);

      final AppSession flagged = session.copyWith(needsReauthentication: true);
      final AppSession migrated = flagged.copyWith(
        requiresInitialCloudMigration: true,
      );

      expect(flagged.needsReauthentication, isTrue);
      expect(migrated.needsReauthentication, isTrue);
      expect(migrated.requiresInitialCloudMigration, isTrue);
    });
  });
}
