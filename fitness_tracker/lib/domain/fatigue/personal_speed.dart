import 'dart:math' as math;

import 'fatigue_constants.dart';

/// How fast this player recovers compared with the formula (design rule
/// 6): 1.0 = the formula, 0.8 = 20% faster, 1.5 = 50% slower. Between
/// checks it drifts back toward 1.0, halving the distance every 14 days.
class PersonalSpeed {
  PersonalSpeed();

  PersonalSpeed.from(PersonalSpeed other)
    : _value = other._value,
      _at = other._at;

  double _value = 1.0;
  DateTime? _at;

  double valueAt(DateTime t) {
    final DateTime? at = _at;
    if (at == null) return _value;
    final double days =
        t.difference(at).inMicroseconds / Duration.microsecondsPerDay;
    if (days <= 0) return _value;
    final double halfLives = days / FatigueConstants.speedHalfLife.inDays;
    return 1 + (_value - 1) * math.pow(0.5, halfLives).toDouble();
  }

  void slower(DateTime t) => _set(t, valueAt(t) + FatigueConstants.slowerStep);

  void faster(DateTime t) => _set(t, valueAt(t) - FatigueConstants.fasterStep);

  void _set(DateTime t, double value) {
    _value = value
        .clamp(FatigueConstants.speedMin, FatigueConstants.speedMax)
        .toDouble();
    _at = t;
  }
}
