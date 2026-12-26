import 'package:equatable/equatable.dart';

class MuscleStimulus extends Equatable {
  final String id;

  /// The authenticated user who owns this record.
  final String ownerUserId;

  final String muscleGroup;

  /// Date in YYYY-MM-DD format
  final DateTime date;

  /// Total stimulus accumulated for this muscle on this date
  /// Calculated as sum of all set stimuli for the day
  final double dailyStimulus;

  /// Rolling weekly load with exponential decay
  /// Formula: previousWeeklyLoad * 0.6 + dailyStimulus
  final double rollingWeeklyLoad;

  /// Unix timestamp (milliseconds) of the last set performed for this muscle
  final int? lastSetTimestamp;

  /// Stimulus value of the last set performed
  final double? lastSetStimulus;

  /// Per-day, per-muscle training volume (Σ weight×reps×factor) used by
  /// the Month/All-time relative-volume comparison. Carry-forward (gap) days
  /// and rows from before the v23 migration default to 0.0.
  final double dailyVolume;

  /// No longer computed (always 0): fatigue comes from `GetMuscleFatigue`.
  /// Kept, with [fatigueAnchorTimestamp], so the stored columns still load.
  final double fatigueScore;

  /// No longer computed (always null); see [fatigueScore].
  final int? fatigueAnchorTimestamp;

  final DateTime createdAt;
  final DateTime updatedAt;

  const MuscleStimulus({
    required this.id,
    required this.ownerUserId,
    required this.muscleGroup,
    required this.date,
    required this.dailyStimulus,
    required this.rollingWeeklyLoad,
    this.lastSetTimestamp,
    this.lastSetStimulus,
    this.dailyVolume = 0.0,
    this.fatigueScore = 0.0,
    this.fatigueAnchorTimestamp,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Get date as string in YYYY-MM-DD format
  String get dateString {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  /// Check if this stimulus record is from today
  bool get isToday {
    final now = DateTime.now();
    return date.year == now.year &&
        date.month == now.month &&
        date.day == now.day;
  }

  /// Check if last set was performed today
  bool get lastSetWasToday {
    if (lastSetTimestamp == null) return false;

    final lastSetTime = DateTime.fromMillisecondsSinceEpoch(lastSetTimestamp!);
    final now = DateTime.now();

    return lastSetTime.year == now.year &&
        lastSetTime.month == now.month &&
        lastSetTime.day == now.day;
  }

  MuscleStimulus copyWith({
    String? id,
    String? ownerUserId,
    String? muscleGroup,
    DateTime? date,
    double? dailyStimulus,
    double? rollingWeeklyLoad,
    int? lastSetTimestamp,
    double? lastSetStimulus,
    double? dailyVolume,
    double? fatigueScore,
    int? fatigueAnchorTimestamp,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return MuscleStimulus(
      id: id ?? this.id,
      ownerUserId: ownerUserId ?? this.ownerUserId,
      muscleGroup: muscleGroup ?? this.muscleGroup,
      date: date ?? this.date,
      dailyStimulus: dailyStimulus ?? this.dailyStimulus,
      rollingWeeklyLoad: rollingWeeklyLoad ?? this.rollingWeeklyLoad,
      lastSetTimestamp: lastSetTimestamp ?? this.lastSetTimestamp,
      lastSetStimulus: lastSetStimulus ?? this.lastSetStimulus,
      dailyVolume: dailyVolume ?? this.dailyVolume,
      fatigueScore: fatigueScore ?? this.fatigueScore,
      fatigueAnchorTimestamp:
          fatigueAnchorTimestamp ?? this.fatigueAnchorTimestamp,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [
    id,
    ownerUserId,
    muscleGroup,
    date,
    dailyStimulus,
    rollingWeeklyLoad,
    lastSetTimestamp,
    lastSetStimulus,
    dailyVolume,
    fatigueScore,
    fatigueAnchorTimestamp,
    createdAt,
    updatedAt,
  ];
}
