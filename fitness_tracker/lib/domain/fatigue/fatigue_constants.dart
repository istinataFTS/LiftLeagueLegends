/// The fatigue model's numbers. Each block names the section of
/// `docs/superpowers/specs/2026-12-25-fatigue-model-research.md` it comes
/// from; the rules are in `2026-12-25-fatigue-model-design.md`.
class FatigueConstants {
  const FatigueConstants._();

  // ── One set (§2, §3, §5, §12) ────────────────────────────────────────

  /// Effort by reps left in the tank, index 0 (failure) to 5. Six or more
  /// reps left — a warm-up — counts nothing.
  static const List<double> effortByRepsLeft = <double>[
    1.5,
    1.0,
    0.65,
    0.35,
    0.15,
    0.05,
  ];

  /// Reps left the effort picker stands for, by stored intensity 0
  /// (Warm-up) to 5 (Max). Hard and Moderate sit one rep easier than their
  /// labels because people under-guess reps left by about one (§2).
  static const List<int> pickerRepsLeft = <int>[6, 5, 4, 3, 2, 0];

  /// The lowest picker value (Hard) whose set can check recovery.
  static const int checkMinIntensity = 4;

  /// Reps left a set may be credited with when it sets an estimated max,
  /// so labelling sets easy can't make a max look bigger (§12).
  static const int maxRepsLeftCredit = 2;

  /// How far back a best set on an exercise counts.
  static const Duration historyWindow = Duration(days: 90);

  /// Reps left assumed for a set on an exercise with no history.
  static const int noHistoryRepsLeft = 2;

  /// With no history, a set at this share of the day's heaviest set on the
  /// exercise, or lighter, is a warm-up.
  static const double warmUpShareOfTopSet = 0.70;

  /// Extra for the muscle an exercise loads in a deep stretch (§5).
  static const double stretchFactor = 1.3;

  // ── Recovery time (§7, §9, §13) ──────────────────────────────────────

  static const double studyHoursCeiling = 110;
  static const double doseScale = 8;

  /// 10% slower than perfect sleep, food and no stress (user, 2026-12-25).
  static const double baseline = 1.1;

  /// No sets on the muscle for [newToItGap], known from the player's log.
  static const double newToItFactor = 1.5;

  /// The muscle has no sets either, but the player's log is shorter than
  /// [newToItGap]: a beginner, or someone who trained before the app. Half
  /// the extra: the user asked for softer (2026-12-26); 1.25 is our pick.
  static const double unknownPastFactor = 1.25;
  static const Duration newToItGap = Duration(days: 56);

  // ── What the figure shows (§10) ──────────────────────────────────────

  /// Hours of repair left at 100%.
  static const double hoursAtFull = 121;
  static const double readyPercent = 5;
  static const Duration fadeAfterReady = Duration(hours: 6);
  static const double quickShare = 0.5;
  static const Duration quickClears = Duration(hours: 12);

  /// A training day starts at 04:00 local time.
  static const int trainingDayStartHour = 4;

  // ── Personal speed (§14, design rule 6) ──────────────────────────────

  static const double speedMin = 0.8;
  static const double speedMax = 1.5;
  static const double slowerStep = 0.10;
  static const double fasterStep = 0.05;
  static const int shortfallReps = 2;

  /// A usual day on an exercise: the median over this window, once it holds
  /// [usualMinDays] training days.
  static const Duration usualWindow = Duration(days: 42);
  static const int usualMinDays = 3;
  static const Duration speedHalfLife = Duration(days: 14);
  static const Duration beginnerPeriod = Duration(days: 60);

  // ── Manual adjustment (design rule 5) ────────────────────────────────

  static const int maxAddPoints = 20;
  static const int maxRemovePoints = 10;
  static const Duration adjustmentCooldown = Duration(days: 7);
  static const Duration adjustableAfterTraining = Duration(days: 7);

  // ── What the replay reads ────────────────────────────────────────────

  static const Duration replayWindow = Duration(days: 180);
  static const Duration readWindow = Duration(days: 270);
}
