import 'dart:math' as math;

import 'fatigue_constants.dart';
import 'muscle_fatigue.dart';
import 'recovery.dart';

/// One muscle's state while the replay runs: hours of repair left, the
/// fade after it, and the quick part (design rule 4). Moves forward in
/// time only.
class MuscleTrack {
  MuscleTrack();

  /// A copy that can move on without touching [other].
  MuscleTrack.from(MuscleTrack other)
    : _left = other._left,
      _at = other._at,
      _readyAt = other._readyAt,
      _fadeFrom = other._fadeFrom,
      _quick = other._quick,
      _quickAt = other._quickAt,
      _overreached = other._overreached,
      lastWorkedAt = other.lastWorkedAt,
      lastAdjustedAt = other.lastAdjustedAt;

  double _left = 0;
  DateTime? _at;
  DateTime? _readyAt;
  double _fadeFrom = FatigueConstants.readyPercent;
  double _quick = 0;
  DateTime? _quickAt;
  bool _overreached = false;

  DateTime? lastWorkedAt;
  DateTime? lastAdjustedAt;

  static double _hoursBetween(DateTime from, DateTime to) =>
      to.difference(from).inMicroseconds / Duration.microsecondsPerHour;

  static Duration _duration(double hours) =>
      Duration(microseconds: (hours * Duration.microsecondsPerHour).round());

  double hoursLeftAt(DateTime t) {
    final DateTime? at = _at;
    if (at == null) return 0;
    return math.max(0.0, _left - _hoursBetween(at, t));
  }

  double slowAt(DateTime t) {
    final double left = hoursLeftAt(t);
    if (left > 0) return Recovery.slowPercentFor(left);
    final DateTime? readyAt = _left > 0 ? _at!.add(_duration(_left)) : _readyAt;
    if (readyAt == null || _fadeFrom <= 0) return 0;
    final double fadeHours =
        FatigueConstants.fadeAfterReady.inMinutes /
        60 *
        _fadeFrom /
        FatigueConstants.readyPercent;
    final double since = _hoursBetween(readyAt, t);
    return math.max(0.0, _fadeFrom * (1 - since / fadeHours));
  }

  double quickAt(DateTime t) {
    final DateTime? quickAt = _quickAt;
    if (quickAt == null) return 0;
    final double clearHours = FatigueConstants.quickClears.inMinutes / 60;
    return math.max(0.0, _quick * (1 - _hoursBetween(quickAt, t) / clearHours));
  }

  bool overreachedAt(DateTime t) => _overreached && hoursLeftAt(t) > 0;

  void _advance(DateTime t) {
    final DateTime? at = _at;
    if (at == null) {
      _at = t;
      return;
    }
    final double elapsed = _hoursBetween(at, t);
    if (elapsed <= 0) return;
    if (_left > 0) {
      if (elapsed >= _left) {
        _readyAt = at.add(_duration(_left));
        _fadeFrom = FatigueConstants.readyPercent;
        _left = 0;
        _overreached = false;
      } else {
        _left -= elapsed;
      }
    }
    _at = t;
  }

  /// A training day ended at [at] and needs [hours] of repair. Points
  /// taken off during the day can leave nothing to repair.
  void addTraining(DateTime at, double hours) {
    final double before = slowAt(at);
    final double quickLeft = quickAt(at);
    _advance(at);
    _left = math.max(0.0, _left + hours);
    if (_left > FatigueConstants.hoursAtFull) {
      _left = FatigueConstants.hoursAtFull;
      _overreached = true;
    }
    _readyAt = _left > 0 ? null : at;
    _fadeFrom = FatigueConstants.readyPercent;
    _quick =
        quickLeft +
        FatigueConstants.quickShare * math.max(0.0, slowAt(at) - before);
    _quickAt = at;
    lastWorkedAt = at;
  }

  /// A manual adjustment set the slow part to [percent] at [at].
  void setSlowPercent(DateTime at, double percent) {
    _advance(at);
    if (percent <= FatigueConstants.readyPercent) {
      _left = 0;
      _overreached = false;
      _readyAt = at;
      _fadeFrom = percent;
    } else {
      _left = Recovery.hoursLeftFor(percent);
      _readyAt = null;
      _fadeFrom = FatigueConstants.readyPercent;
    }
    lastAdjustedAt = at;
  }

  MuscleFatigue reportAt(String muscle, DateTime at) {
    final double slow = slowAt(at);
    final double quick = quickAt(at);
    return MuscleFatigue(
      muscle: muscle,
      shownPercent: math.min(100, slow + quick),
      slowPercent: slow,
      quickPercent: quick,
      hoursUntilReady: hoursLeftAt(at),
      isOverreached: overreachedAt(at),
      lastWorkedAt: lastWorkedAt,
      lastAdjustedAt: lastAdjustedAt,
    );
  }
}
