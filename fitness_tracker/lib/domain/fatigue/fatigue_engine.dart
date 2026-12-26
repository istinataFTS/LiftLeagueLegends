import '../../core/constants/muscle_stimulus_constants.dart';
import '../entities/fatigue_adjustment.dart';
import 'fatigue_constants.dart';
import 'fatigue_set.dart';
import 'muscle_day.dart';
import 'muscle_fatigue.dart';
import 'muscle_track.dart';
import 'personal_speed.dart';
import 'recovery.dart';

/// Replays a player's sets and fatigue adjustments into every muscle's
/// fatigue at `now` (design rules 1–6). Pure: the same input gives the
/// same answer on any device, so the server can run the same rules later.
class FatigueEngine {
  const FatigueEngine._();

  static const double _rounding = 1e-6;

  /// Sets with the same [FatigueSet.performedAt] (several added for a past
  /// day all count at noon) keep the order they have in [sets].
  /// [hasOlderSets]: the player also has sets from before [sets].
  static FatigueReport run({
    required List<FatigueSet> sets,
    required List<FatigueAdjustment> adjustments,
    required DateTime now,
    bool hasOlderSets = false,
  }) {
    final List<(int, FatigueSet)> ordered =
        <(int, FatigueSet)>[
          for (final (int, FatigueSet) entry in sets.indexed)
            if (!entry.$2.performedAt.isAfter(now)) entry,
        ]..sort(((int, FatigueSet) a, (int, FatigueSet) b) {
          final int byTime = a.$2.performedAt.compareTo(b.$2.performedAt);
          return byTime != 0 ? byTime : a.$1.compareTo(b.$1);
        });
    final List<FatigueSet> done = <FatigueSet>[
      for (final (int, FatigueSet) entry in ordered) entry.$2,
    ];
    final DateTime replayStart = now.subtract(FatigueConstants.replayWindow);

    final List<MuscleDay> days = MuscleDays.build(
      done,
      hasOlderSets: hasOlderSets,
    );
    final List<_Event> events = <_Event>[
      for (final MuscleDay day in days)
        if (!day.lastAt.isBefore(replayStart)) ...<_Event>[
          if (day.check != null &&
              !day.check!.set.performedAt.isBefore(replayStart))
            _Event.check(day),
          _Event.dayEnd(day),
        ],
      for (final FatigueAdjustment a in adjustments)
        if (!a.createdAt.isBefore(replayStart))
          // The server stamps the time; a phone whose clock runs behind sees
          // a fresh adjustment as made now, not in the future.
          _Event.adjust(a, a.createdAt.isAfter(now) ? now : a.createdAt),
    ]..sort(_Event.compare);

    final DateTime? firstSetAt = done.firstOrNull?.performedAt;
    final PersonalSpeed speed = PersonalSpeed();
    final Map<String, MuscleTrack> tracks = <String, MuscleTrack>{};

    /// Sets that already moved the speed. A set can be the check of several
    /// muscles (a custom exercise may give each a full share), but it is one
    /// piece of news about the player.
    final Set<FatigueSet> taught = Set<FatigueSet>.identity();

    /// Hours an adjustment made between two of a day's sets added or took
    /// off, due when that day ends: the day counts as one piece at its last
    /// set, so its work isn't on the track yet when the adjustment comes.
    final Map<MuscleDay, double> adjustedHours = <MuscleDay, double>{};
    for (final _Event event in events) {
      final MuscleTrack track = tracks.putIfAbsent(
        event.muscle,
        MuscleTrack.new,
      );
      switch (event.kind) {
        case _Kind.check:
          final MuscleDay day = event.day!;
          final RecoveryCheck check = day.check!;
          if (taught.contains(check.set)) break;
          final bool moved = _check(
            check,
            // What was left from before today, adjustments included.
            ready: track.hoursLeftAt(event.at) + (adjustedHours[day] ?? 0) <= 0,
            isBeginner: event.at.isBefore(
              firstSetAt!.add(FatigueConstants.beginnerPeriod),
            ),
            speed: speed,
          );
          if (moved) taught.add(check.set);
        case _Kind.adjust:
          final int points = event.adjustment!.deltaPoints;
          final MuscleDay? day = _dayInProgress(days, event.muscle, event.at);
          if (day == null) {
            _adjust(track, points, event.at);
          } else {
            final ({DateTime lastAt, double dose}) part = day.partBefore(
              event.at,
            )!;
            final MuscleTrack soFar = MuscleTrack.from(track)
              ..addTraining(
                part.lastAt,
                Recovery.hours(
                  dose: part.dose,
                  speed: speed.valueAt(part.lastAt),
                  newToItFactor: day.newToItFactor,
                ),
              );
            final double before = soFar.hoursLeftAt(event.at);
            _adjust(soFar, points, event.at);
            adjustedHours[day] = soFar.hoursLeftAt(event.at) - before;
            track.lastAdjustedAt = event.at;
          }
        case _Kind.dayEnd:
          final MuscleDay day = event.day!;
          track.addTraining(
            event.at,
            Recovery.hours(
                  dose: day.dose,
                  speed: speed.valueAt(event.at),
                  newToItFactor: day.newToItFactor,
                ) +
                (adjustedHours[day] ?? 0),
          );
      }
    }

    return FatigueReport(
      at: now,
      personalSpeed: speed.valueAt(now),
      muscles: <String, MuscleFatigue>{
        for (final String muscle in MuscleStimulus.allMuscleGroups)
          muscle: (tracks[muscle] ?? MuscleTrack()).reportAt(muscle, now),
      },
    );
  }

  /// Design rule 6: falling short on a ready muscle means slower recovery,
  /// matching your best on an unready one means faster. Returns whether the
  /// speed was moved.
  static bool _check(
    RecoveryCheck check, {
    required bool ready,
    required bool isBeginner,
    required PersonalSpeed speed,
  }) {
    final DateTime at = check.set.performedAt;
    // Rounding puts about 3 in 10 exact repeats a hair above the reps done.
    final double missing = check.expectedReps - check.set.reps;
    if (ready && missing >= FatigueConstants.shortfallReps - _rounding) {
      speed.slower(at);
      return true;
    }
    if (!ready && !isBeginner && missing <= _rounding) {
      speed.faster(at);
      return true;
    }
    return false;
  }

  static void _adjust(MuscleTrack track, int points, DateTime at) {
    final double target = (track.slowAt(at) + points)
        .clamp(0.0, 100.0)
        .toDouble();
    track.setSlowPercent(at, target);
  }

  /// The day of [muscle] that has sets both before and after [at], if any.
  static MuscleDay? _dayInProgress(
    List<MuscleDay> days,
    String muscle,
    DateTime at,
  ) {
    for (final MuscleDay day in days) {
      if (day.muscle == muscle && day.partBefore(at) != null) return day;
    }
    return null;
  }
}

/// Same-moment events run in this order.
enum _Kind { check, dayEnd, adjust }

class _Event {
  _Event.check(MuscleDay this.day)
    : kind = _Kind.check,
      at = day.check!.set.performedAt,
      muscle = day.muscle,
      adjustment = null;

  _Event.dayEnd(MuscleDay this.day)
    : kind = _Kind.dayEnd,
      at = day.lastAt,
      muscle = day.muscle,
      adjustment = null;

  _Event.adjust(FatigueAdjustment this.adjustment, this.at)
    : kind = _Kind.adjust,
      muscle = adjustment.muscle,
      day = null;

  final _Kind kind;
  final DateTime at;
  final String muscle;
  final MuscleDay? day;
  final FatigueAdjustment? adjustment;

  static int compare(_Event a, _Event b) {
    final int byTime = a.at.compareTo(b.at);
    if (byTime != 0) return byTime;
    final int byKind = a.kind.index.compareTo(b.kind.index);
    return byKind != 0 ? byKind : a.muscle.compareTo(b.muscle);
  }
}
