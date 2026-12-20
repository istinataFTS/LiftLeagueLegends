import '../../../core/errors/failures.dart';
import '../../../core/errors/sync_failures.dart';

/// User-facing messages the game cubits put in their state.
class GameMessages {
  const GameMessages._();

  /// Saving to the server needs a connection, like other profile edits.
  static const String offlineEdit =
      "You're offline — connect to edit your profile.";
  static const String searchOffline = "Can't search while offline.";
  static const String playerOffline = "Can't load this player while offline.";
  static const String playerNotFound = 'This player no longer exists.';
  static const String photoPickerFailed =
      "Couldn't open the photo. Try again or pick another one.";
  static const String profileNotLoaded =
      'Your profile is still loading. Try again in a moment.';

  /// [failure] for a save: the offline wording for a network failure,
  /// else the failure's own message.
  static String forEdit(Failure failure) =>
      failure is NetworkSyncFailure ? offlineEdit : failure.message;
}
