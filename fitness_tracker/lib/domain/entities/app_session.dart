import 'package:equatable/equatable.dart';

import 'app_user.dart';

class AppSession extends Equatable {
  final AppUser user;
  final bool requiresInitialCloudMigration;
  final DateTime? lastCloudSyncAt;

  /// True when the phone holds this user's session but the server login
  /// (gotrue) is gone, e.g. its refresh token was revoked. The app stays
  /// usable on local data; sync is paused and a "Sign in again to sync"
  /// notice is shown until the user signs in again.
  final bool needsReauthentication;

  const AppSession({
    required this.user,
    this.requiresInitialCloudMigration = false,
    this.lastCloudSyncAt,
    this.needsReauthentication = false,
  });

  AppSession copyWith({
    AppUser? user,
    bool? requiresInitialCloudMigration,
    DateTime? lastCloudSyncAt,
    bool clearLastCloudSyncAt = false,
    bool? needsReauthentication,
  }) {
    return AppSession(
      user: user ?? this.user,
      requiresInitialCloudMigration:
          requiresInitialCloudMigration ?? this.requiresInitialCloudMigration,
      lastCloudSyncAt: clearLastCloudSyncAt
          ? null
          : (lastCloudSyncAt ?? this.lastCloudSyncAt),
      needsReauthentication:
          needsReauthentication ?? this.needsReauthentication,
    );
  }

  @override
  List<Object?> get props => [
    user,
    requiresInitialCloudMigration,
    lastCloudSyncAt,
    needsReauthentication,
  ];
}
