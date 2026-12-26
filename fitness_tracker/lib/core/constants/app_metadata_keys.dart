class AppMetadataKeys {
  AppMetadataKeys._();

  static const String currentAuthenticatedUserId =
      'current_authenticated_user_id';

  static const String initialCloudMigrationRequired =
      'initial_cloud_migration_required';

  static const String initialCloudMigrationCompleted =
      'initial_cloud_migration_completed';

  static const String initialCloudMigrationState =
      'initial_cloud_migration_state';

  static const String initialCloudMigrationCompletedAt =
      'initial_cloud_migration_completed_at';

  /// The signed-in user's own profile, as last read from or saved to the
  /// server. Lets the profile render offline. Deleted on sign-out.
  static const String cachedUserProfile = 'session.user_profile';

  /// The signed-in user's body weight, as last read from or saved to the
  /// server. Lets the Game side's weight check work offline. Deleted on
  /// sign-out.
  static const String cachedBodyWeight = 'session.body_weight';

  /// The signed-in user's manual fatigue adjustments from the last 180
  /// days, as last read from or saved to the server. Lets the figure apply
  /// them offline. Deleted on sign-out.
  static const String cachedFatigueAdjustments = 'session.fatigue_adjustments';
}
