import 'fatigue_constants.dart';

/// The game's day — 04:00 to 04:00 local time — and when a set was done.
class TrainingDay {
  const TrainingDay._();

  /// When a set stored at [stored] was done. History stores a set at its
  /// day's midnight. Logged on that same day, it was done when it was logged
  /// ([createdAt]); added later for a past day, it counts at noon, so it
  /// stays on its own day instead of falling to the day before.
  static DateTime performedAt(DateTime stored, {required DateTime createdAt}) {
    final DateTime local = stored.toLocal();
    if (!_isMidnight(local)) return local;
    final DateTime logged = createdAt.toLocal();
    final bool loggedThatDay =
        logged.year == local.year &&
        logged.month == local.month &&
        logged.day == local.day;
    return loggedThatDay && !_isMidnight(logged)
        ? logged
        : DateTime(local.year, local.month, local.day, 12);
  }

  static bool _isMidnight(DateTime t) => t == DateTime(t.year, t.month, t.day);

  /// The training day [performedAt] belongs to, as that day's local
  /// midnight. Calendar arithmetic, so DST days stay whole.
  static DateTime of(DateTime performedAt) {
    final DateTime local = performedAt.toLocal();
    final int dayOffset = local.hour < FatigueConstants.trainingDayStartHour
        ? 1
        : 0;
    return DateTime(local.year, local.month, local.day - dayOffset);
  }
}
