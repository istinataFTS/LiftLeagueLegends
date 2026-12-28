# Fatigue Model Implementation Plan

> **For agentic workers:** the user forbids subagent-driven execution for
> this project. Execute this plan **inline**, task by task, in the main
> session: test first, run, implement, run, commit. Steps use checkbox
> (`- [ ]`) syntax for tracking.

**Goal:** Replace the Home figure's fatigue with the research-based model:
per-set dose, recovery hours that land on 5% exactly, overreached at 100%,
a manual adjustment saved on the server, and a personal recovery speed
learned from the player's own lifts within 0.8×–1.5×.

**Architecture:** The rules are pure Dart under `lib/domain/fatigue/`. A use
case (`GetMuscleFatigue`) reads the last 270 days of sets, factors, exercise
names and the phone copy of adjustments, and replays them into a
`FatigueReport` whenever the figure needs it — nothing derived is stored.
Adjustments live in a new Supabase table with a phone copy in
`app_metadata`, following `BodyWeightRepository`. The figure's fatigue view
and a new Adjust sheet on Home read the report.

**Tech Stack:** Flutter 3.35.7 / Dart 3.9, flutter_bloc, get_it, dartz,
mocktail + bloc_test, sqflite (ffi in tests), supabase_flutter, Postgres 16
(local check), Supabase migrations.

**Spec:** `docs/superpowers/specs/2026-12-25-fatigue-model-design.md`
(evidence: `docs/superpowers/specs/2026-12-25-fatigue-model-research.md`).

## Global Constraints

- Natural lifters only; no enhanced-lifter formula.
- Baseline × 1.1; hours = 1.1 × speed × new-to-it × 110 × (1 − e^(−D/8)).
- 100% = 121 h left; ready = slow part ≤ 5%; fade 5% → 0% over 6 h; quick
  part = half the day's slow-part rise, gone in 12 h.
- Training day 04:00–04:00 local; a set stored at local midnight counts as
  done when it was logged if that was the same day, else at noon that day
  (see "Changes made while building").
- Personal speed 0.8–1.5; slower +0.10, faster −0.05; half-life 14 days;
  no "faster" in the first 60 days after the player's first set in the
  270 days read; manual adjustments never change it.
- Manual adjustment: +20 / −10 whole points, once per 7 days per muscle,
  only within 7 days of the muscle's last (non-warm-up) set; server stamps
  the time.
- Every new test must fail without its change; UI tests go through
  `HomePage` (what the shell builds), data tests through real code paths.
- Work in `/home/istinata/AllInAll/LiftLeagueLegends/repo`, branch
  `feat/fatigue-model`. Never push, open a PR, run a workflow or install on
  the phone without the user's go in that turn.
- Before every commit: `dart format lib test`, `flutter analyze
  --no-fatal-infos`, `dart run tool/check_conventions.dart` (read its last
  line), and the task's tests.

## Changes made while building

The code in the repo is right where it differs from the listings below.

- **After review, 2026-12-28 (Task 5):** the recovery speed is compared with
  a usual day (median of 42 days, at least 3 of them), not the best of 90;
  Hard and Max mix-ups teach nothing; a training day moves it at most once.
  Before, simulated lifters all ended near 1.5 whatever their real speed.
- **After review, 2026-12-28 (Tasks 6–8):** adjustments also store `made_at`,
  the phone's own time, and the replay uses it. With only the server's time,
  a phone running fast put a change made right after training before it, and
  the weekly change was spent for nothing. The server's `created_at` still
  decides once a week.
- **Task 1:** `TrainingDay.performedAt(stored, {createdAt})`. History stores
  a set added for *today* at midnight too; counting it at noon would put it
  in the future all morning, and the figure would ignore it. Logged the same
  day → the time it was logged; logged later → noon.
- **Task 1:** the 70%-of-top-set warm-up line allows for binary rounding
  (0.7 × 90 is 62.99999999999999, so 63 kg read as a work set).
- **Task 4:** an adjustment made between two of a muscle's sets on one
  training day (chest in the morning, −10 at noon, chest in the evening)
  was lost: the day's whole dose lands at its last set, so at noon there was
  nothing to take it from. Its hours are now worked out on the day so far
  and added when the day ends. An adjustment at the very moment of the last
  set acts on that set too.
- **Task 4:** sets that count at the same moment (several added for a past
  day all count at noon) keep the caller's order, so every device picks the
  same "first" set; the use case sorts them by when they were logged.
- **Task 4:** the test for "ready exactly when due" looks one microsecond
  later: the due moment isn't a whole microsecond.
- **Task 4:** each set's training day and each exercise's best before a day
  are worked out once, not per comparison.
- **Task 5:** comparing reps with expected reps allows for binary rounding:
  without it 30% of exact repeats (same weight, same reps) read as "short"
  and never counted as a match.
- **Task 5:** on a day with an adjustment between two sets, "was it ready"
  includes that adjustment. The "warm-ups are not checks" test looks at the
  time of its second set (it looked five minutes too early).
- **Task 6:** an adjustment stamped later than the phone's clock counts as
  made now. The server stamps the time, so on a phone running a few seconds
  behind, a saved change would not have shown.
- **Task 8:** a saved adjustment is reported as saved even when the phone
  copy can't be read (it was reported as failed). The Supabase client sends
  the order as `created_at.asc.nullslast`.
- **Task 9:** the figure's integration test is added in Task 10, where it
  first compiles, so this commit passes the analyzer. Added a test that the
  app's own wiring builds the report and runs the refresh after every sync.
- **Task 10:** also removed `MuscleStimulus.getRecoveryRate`'s last user
  and the rebuild test about "outputs unchanged by fatigue addition"; moved
  the 30% case in `muscle_visual_data_test.dart` to 20%. The fatigue chips on
  the Log tab read the same figure data, so they show the new model too.
- **Task 11:** the figure is also refreshed when a swipe from the Game side
  settles on Home, and when Volume is switched back to Fatigue (the kept
  fatigue figure could be hours old). It isn't asked for while another
  Training page is open, nor while a load is already running.
- **Task 12:** a change of a muscle's range alone now redraws the sheet (the
  state compared only the muscle names). When the server refuses a change
  because another phone already used this week's, the cubit fetches it, blocks
  the muscle and says so. `finish()` replaces reading `changed` and closing:
  it waits for a change still being saved, so closing the sheet early still
  refreshes the figure. A change from another phone that comes in while the
  sheet is open refreshes the figure too.
- **Task 13:** the change preview uses the percentage the list shows
  (`AdjustmentRules.shownAfter`); the listing used the repair part alone, so
  on a training day the list and the dialog would have disagreed.
  `MuscleFatigue` carries `quickPercent` for it. Rows always show the
  percentage, "again" shows the date (a week later is the same weekday), a
  save in progress says so, and the button has the toggle's height so the
  figure keeps its size.
- **Review after the build:** at the largest text size a row of the sheet
  squeezed the muscle's name to one letter per line; the right side now drops
  under it. A change picked just before another phone's arrived was dropped
  in silence; the sheet now says why.
- **New-to-it softened (asked by the user 2026-12-26, value ours):** × 1.25 instead of × 1.5 while
  the player's log is shorter than 8 weeks; a known 8-week gap keeps × 1.5.
  One extra read looks for any set older than the 270 days.
- **Second review (2026-12-26):** the migration grants the app access to its
  table (Supabase stopped doing that by default on 2026-10-30). The figure
  ignores a load that a newer one replaced, and a logged set drops every
  stored view, not only the one on screen. The change dialog scrolls. The
  rules were compared with a second version written from the design: 20,711
  results on random and steady logs, no difference.
- **Task 14:** the code map lists `app_metadata`, not the server table: its
  checker knows only the phone's tables.

---

### Task 0: Environment

**Files:** none.

- [ ] **Step 1: Shell setup used by every command below**

```bash
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
export PATH="$HOME/development/flutter/bin:$PATH"
mkdir -p /tmp/claude-1000/sqlite && ln -sf /usr/lib/x86_64-linux-gnu/libsqlite3.so.0 /tmp/claude-1000/sqlite/libsqlite3.so
export LD_LIBRARY_PATH=/tmp/claude-1000/sqlite
flutter pub get
```

- [ ] **Step 2: Baseline test run**

Run: `flutter test 2>&1 | tail -3`
Expected: `All tests passed!` (record the count; later runs compare to it).

---

### Task 1: Training day and set effort

**Files:**
- Create: `lib/domain/fatigue/fatigue_constants.dart`
- Create: `lib/domain/fatigue/training_day.dart`
- Create: `lib/domain/fatigue/set_effort.dart`
- Test: `test/domain/fatigue/training_day_test.dart`
- Test: `test/domain/fatigue/set_effort_test.dart`

**Interfaces:**
- Produces: `FatigueConstants` (all numbers);
  `TrainingDay.performedAt(DateTime stored) → DateTime`,
  `TrainingDay.of(DateTime performedAt) → DateTime` (local midnight);
  `SetEffort.pickerRepsLeft(int intensity) → int`,
  `SetEffort.capacity({required double weight, required int reps, required int intensity}) → double`,
  `SetEffort.possibleReps({required double capacity, required double weight}) → double`,
  `SetEffort.repsLeft({required double weight, required int reps, required int intensity, required double? capacity, required double dayTopWeight}) → double`,
  `SetEffort.effort(double repsLeft) → double`,
  `SetEffort.repsFactor(int reps) → double`.

- [ ] **Step 1: Write the failing tests**

`test/domain/fatigue/training_day_test.dart`:

```dart
import 'package:fitness_tracker/domain/fatigue/training_day.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TrainingDay.of', () {
    test('a set at 01:00 belongs to the previous day', () {
      expect(TrainingDay.of(DateTime(2026, 12, 20, 1)), DateTime(2026, 12, 19));
    });

    test('a set at 04:00 starts the new day', () {
      expect(TrainingDay.of(DateTime(2026, 12, 20, 4)), DateTime(2026, 12, 20));
    });

    test('the first of the month at 02:00 belongs to the last of the '
        'month before', () {
      expect(TrainingDay.of(DateTime(2026, 12, 1, 2)), DateTime(2026, 11, 30));
    });
  });

  group('TrainingDay.performedAt', () {
    test('a set stored at midnight (added for a past day) counts at noon', () {
      expect(
        TrainingDay.performedAt(DateTime(2026, 12, 20)),
        DateTime(2026, 12, 20, 12),
      );
      expect(
        TrainingDay.of(TrainingDay.performedAt(DateTime(2026, 12, 20))),
        DateTime(2026, 12, 20),
      );
    });

    test('any other time is kept', () {
      final DateTime at = DateTime(2026, 12, 20, 0, 0, 1);
      expect(TrainingDay.performedAt(at), at);
    });
  });
}
```

`test/domain/fatigue/set_effort_test.dart`:

```dart
import 'package:fitness_tracker/domain/fatigue/set_effort.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('pickerRepsLeft', () {
    test('Max 0, Hard 2, Moderate 3, Light 4, Very light 5, Warm-up 6', () {
      expect(
        <int>[for (int i = 5; i >= 0; i--) SetEffort.pickerRepsLeft(i)],
        <int>[0, 2, 3, 4, 5, 6],
      );
    });
  });

  group('capacity', () {
    test('a weighted set gives an estimated max', () {
      // 100 × 5 at Max: 100 × (1 + 5/30).
      expect(
        SetEffort.capacity(weight: 100, reps: 5, intensity: 5),
        closeTo(116.67, 0.01),
      );
    });

    test('reps left are credited at most 2, however easy the label', () {
      final double hard = SetEffort.capacity(
        weight: 100,
        reps: 5,
        intensity: 4,
      );
      final double veryLight = SetEffort.capacity(
        weight: 100,
        reps: 5,
        intensity: 1,
      );
      expect(hard, closeTo(123.33, 0.01));
      expect(veryLight, hard);
    });

    test('a bodyweight set gives its most reps', () {
      expect(SetEffort.capacity(weight: 0, reps: 12, intensity: 5), 12);
    });
  });

  group('repsLeft', () {
    test('a heavy set picked Warm-up still counts by its estimate', () {
      // Max 116.67: 90 kg allows 8.89 reps; 8 done leaves 0.89.
      final double left = SetEffort.repsLeft(
        weight: 90,
        reps: 8,
        intensity: 0,
        capacity: 116.67,
        dayTopWeight: 90,
      );
      expect(left, closeTo(0.89, 0.01));
    });

    test('the picker wins when it is harder than the estimate', () {
      final double left = SetEffort.repsLeft(
        weight: 60,
        reps: 8,
        intensity: 5,
        capacity: 116.67,
        dayTopWeight: 90,
      );
      expect(left, 0);
    });

    test('a set above the estimated max counts as failure', () {
      expect(
        SetEffort.repsLeft(
          weight: 120,
          reps: 3,
          intensity: 3,
          capacity: 116.67,
          dayTopWeight: 120,
        ),
        0,
      );
    });

    test('no history: 2 reps left by default', () {
      expect(
        SetEffort.repsLeft(
          weight: 90,
          reps: 8,
          intensity: 2,
          capacity: null,
          dayTopWeight: 100,
        ),
        2,
      );
    });

    test('no history: 70% of the day\'s heaviest or less is a warm-up', () {
      expect(
        SetEffort.repsLeft(
          weight: 70,
          reps: 8,
          intensity: 2,
          capacity: null,
          dayTopWeight: 100,
        ),
        4, // the picker (Light, 4 left) is harder than "warm-up" (6)
      );
      expect(
        SetEffort.repsLeft(
          weight: 70,
          reps: 8,
          intensity: 0,
          capacity: null,
          dayTopWeight: 100,
        ),
        6,
      );
    });

    test('bodyweight with history compares reps', () {
      expect(
        SetEffort.repsLeft(
          weight: 0,
          reps: 10,
          intensity: 3,
          capacity: 12,
          dayTopWeight: 0,
        ),
        2,
      );
    });
  });

  group('effort', () {
    test('steep by reps left; 6+ counts nothing', () {
      expect(SetEffort.effort(0), 1.5);
      expect(SetEffort.effort(0.89), 1.0);
      expect(SetEffort.effort(2), 0.65);
      expect(SetEffort.effort(3), 0.35);
      expect(SetEffort.effort(4), 0.15);
      expect(SetEffort.effort(5), 0.05);
      expect(SetEffort.effort(6), 0);
      expect(SetEffort.effort(11), 0);
    });
  });

  group('repsFactor', () {
    test('1–5 × 0.6, 6–12 × 1.0, 13–20 × 1.15, 21+ × 1.3', () {
      expect(<double>[
        for (final int r in <int>[1, 5, 6, 12, 13, 20, 21]) SetEffort.repsFactor(r),
      ], <double>[0.6, 0.6, 1.0, 1.0, 1.15, 1.15, 1.3]);
    });
  });
}
```

- [ ] **Step 2: Run to verify they fail**

Run: `flutter test test/domain/fatigue/`
Expected: FAIL — `training_day.dart` / `set_effort.dart` not found.

- [ ] **Step 3: Implement**

`lib/domain/fatigue/fatigue_constants.dart`:

```dart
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

  static const double newToItFactor = 1.5;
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
```

`lib/domain/fatigue/training_day.dart`:

```dart
import 'fatigue_constants.dart';

/// The game's day — 04:00 to 04:00 local time — and when a set was done.
class TrainingDay {
  const TrainingDay._();

  /// When a set stored at [stored] was done. A set added for a past day is
  /// stored at that day's midnight; it counts as done at noon, so it stays
  /// on its own day instead of falling to the day before.
  static DateTime performedAt(DateTime stored) {
    final DateTime local = stored.toLocal();
    final bool isMidnight =
        local.hour == 0 &&
        local.minute == 0 &&
        local.second == 0 &&
        local.millisecond == 0 &&
        local.microsecond == 0;
    return isMidnight
        ? DateTime(local.year, local.month, local.day, 12)
        : local;
  }

  /// The training day [performedAt] belongs to, as that day's local
  /// midnight. Calendar arithmetic, so DST days stay whole.
  static DateTime of(DateTime performedAt) {
    final DateTime local = performedAt.toLocal();
    final int dayOffset =
        local.hour < FatigueConstants.trainingDayStartHour ? 1 : 0;
    return DateTime(local.year, local.month, local.day - dayOffset);
  }
}
```

`lib/domain/fatigue/set_effort.dart`:

```dart
import 'dart:math' as math;

import 'fatigue_constants.dart';

/// How hard one set was and how much it counts (design rule 1).
class SetEffort {
  const SetEffort._();

  /// Reps left the picker's [intensity] (0 Warm-up … 5 Max) stands for.
  static int pickerRepsLeft(int intensity) =>
      FatigueConstants.pickerRepsLeft[intensity.clamp(0, 5)];

  /// What one set says you can do on its exercise: an estimated max for a
  /// weighted set (Epley), the most reps for a bodyweight set (weight 0).
  /// Credits at most [FatigueConstants.maxRepsLeftCredit] reps left.
  static double capacity({
    required double weight,
    required int reps,
    required int intensity,
  }) {
    final int credit = math.min(
      pickerRepsLeft(intensity),
      FatigueConstants.maxRepsLeftCredit,
    );
    final int repsInTank = reps + credit;
    return weight > 0 ? weight * (1 + repsInTank / 30) : repsInTank.toDouble();
  }

  /// Reps a set at [weight] could reach, given [capacity] from history.
  static double possibleReps({
    required double capacity,
    required double weight,
  }) => weight > 0 ? 30 * (capacity / weight - 1) : capacity;

  /// Reps left in a set: the harder (smaller) of the picker and the
  /// estimate. [capacity] is null when the exercise has no history;
  /// [dayTopWeight] is the day's heaviest set on the same exercise.
  static double repsLeft({
    required double weight,
    required int reps,
    required int intensity,
    required double? capacity,
    required double dayTopWeight,
  }) {
    final double picker = pickerRepsLeft(intensity).toDouble();
    final double reading;
    if (capacity != null) {
      reading = math.max(
        0.0,
        possibleReps(capacity: capacity, weight: weight) - reps,
      );
    } else if (weight > 0 &&
        weight <= FatigueConstants.warmUpShareOfTopSet * dayTopWeight) {
      reading = FatigueConstants.pickerRepsLeft.first.toDouble();
    } else {
      reading = FatigueConstants.noHistoryRepsLeft.toDouble();
    }
    return math.min(picker, reading);
  }

  /// Effort weight for [repsLeft] (rounded to whole reps).
  static double effort(double repsLeft) {
    final int index = repsLeft.round();
    const List<double> table = FatigueConstants.effortByRepsLeft;
    return index < table.length ? table[index] : 0;
  }

  /// Heavy low-rep sets tire less, high-rep sets more (§3).
  static double repsFactor(int reps) {
    if (reps <= 5) return 0.6;
    if (reps <= 12) return 1.0;
    if (reps <= 20) return 1.15;
    return 1.3;
  }
}
```

- [ ] **Step 4: Run to verify they pass**

Run: `flutter test test/domain/fatigue/`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
dart format lib test && flutter analyze --no-fatal-infos lib/domain/fatigue test/domain/fatigue
git add lib/domain/fatigue test/domain/fatigue
git commit -m "feat(fatigue): training day and per-set effort rules"
```

---

### Task 2: Deep-stretch exercises

**Files:**
- Modify: `lib/core/constants/exercise_muscle_factors_data.dart` (make
  `_normalizeName` public as `normalizeName`, update its two callers in the
  same file)
- Create: `lib/domain/fatigue/stretch_exercises.dart`
- Test: `test/domain/fatigue/stretch_exercises_test.dart`

**Interfaces:**
- Produces: `ExerciseMuscleFactorsData.normalizeName(String) → String`;
  `StretchExercises.musclesFor(String exerciseName) → Set<String>`.

- [ ] **Step 1: Write the failing test**

```dart
import 'package:fitness_tracker/core/constants/exercise_muscle_factors_data.dart';
import 'package:fitness_tracker/core/constants/muscle_stimulus_constants.dart';
import 'package:fitness_tracker/domain/fatigue/stretch_exercises.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const Map<String, Set<String>> expected = <String, Set<String>>{
    'Dumbbell Flyes': <String>{MuscleStimulus.chest},
    'Cable Crossover': <String>{MuscleStimulus.chest},
    'Romanian Deadlift': <String>{
      MuscleStimulus.hamstrings,
      MuscleStimulus.glutes,
    },
    'Nordic Curls': <String>{MuscleStimulus.hamstrings},
    'Overhead Tricep Extension': <String>{MuscleStimulus.triceps},
    'Preacher Curl': <String>{MuscleStimulus.biceps},
    'Bulgarian Split Squat': <String>{MuscleStimulus.glutes},
    'Lunges': <String>{MuscleStimulus.glutes},
  };

  test('the built-in list, matched however the name is spelled', () {
    for (final MapEntry<String, Set<String>> e in expected.entries) {
      expect(StretchExercises.musclesFor(e.key), e.value, reason: e.key);
      expect(
        StretchExercises.musclesFor(e.key.toLowerCase().replaceAll(' ', '-')),
        e.value,
      );
    }
  });

  test('every listed exercise exists in the built-in catalogue', () {
    final Set<String> seeded = ExerciseMuscleFactorsData.getAllFactors().keys
        .map(ExerciseMuscleFactorsData.normalizeName)
        .toSet();
    for (final String name in expected.keys) {
      expect(seeded, contains(ExerciseMuscleFactorsData.normalizeName(name)));
    }
  });

  test('other exercises and custom names get none', () {
    expect(StretchExercises.musclesFor('Bench Press'), isEmpty);
    expect(StretchExercises.musclesFor('My Cable Thing'), isEmpty);
  });
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `flutter test test/domain/fatigue/stretch_exercises_test.dart`
Expected: FAIL — `stretch_exercises.dart` not found, `normalizeName` not
defined.

- [ ] **Step 3: Implement**

In `exercise_muscle_factors_data.dart` rename `static String _normalizeName(`
to `static String normalizeName(` and replace both `_normalizeName(` calls
in the file with `normalizeName(`. Keep its doc comment.

`lib/domain/fatigue/stretch_exercises.dart`:

```dart
import '../../core/constants/exercise_muscle_factors_data.dart';
import '../../core/constants/muscle_stimulus_constants.dart';

/// Exercises that load a muscle hard in a deep stretch (research §5):
/// more soreness and longer recovery for that muscle. Matched by name the
/// same way the muscle factors are; custom exercises get none.
class StretchExercises {
  const StretchExercises._();

  static final Map<String, Set<String>> _byName = <String, Set<String>>{
    for (final MapEntry<String, Set<String>> e in <String, Set<String>>{
      'Dumbbell Flyes': <String>{MuscleStimulus.chest},
      'Cable Crossover': <String>{MuscleStimulus.chest},
      'Romanian Deadlift': <String>{
        MuscleStimulus.hamstrings,
        MuscleStimulus.glutes,
      },
      'Nordic Curls': <String>{MuscleStimulus.hamstrings},
      'Overhead Tricep Extension': <String>{MuscleStimulus.triceps},
      'Preacher Curl': <String>{MuscleStimulus.biceps},
      'Bulgarian Split Squat': <String>{MuscleStimulus.glutes},
      'Lunges': <String>{MuscleStimulus.glutes},
    }.entries)
      ExerciseMuscleFactorsData.normalizeName(e.key): e.value,
  };

  /// The muscles [exerciseName] loads in a deep stretch.
  static Set<String> musclesFor(String exerciseName) =>
      _byName[ExerciseMuscleFactorsData.normalizeName(exerciseName)] ??
      const <String>{};
}
```

- [ ] **Step 4: Run to verify it passes**

Run: `flutter test test/domain/fatigue/stretch_exercises_test.dart test/core/constants/`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
dart format lib test && flutter analyze --no-fatal-infos
git add lib/core/constants/exercise_muscle_factors_data.dart lib/domain/fatigue/stretch_exercises.dart test/domain/fatigue/stretch_exercises_test.dart
git commit -m "feat(fatigue): deep-stretch exercise list"
```

---

### Task 3: Recovery hours and one muscle's track

**Files:**
- Create: `lib/domain/fatigue/recovery.dart`
- Create: `lib/domain/fatigue/muscle_fatigue.dart`
- Create: `lib/domain/fatigue/muscle_track.dart`
- Test: `test/domain/fatigue/recovery_test.dart`
- Test: `test/domain/fatigue/muscle_track_test.dart`

**Interfaces:**
- Consumes: `FatigueConstants`, `SetEffort` (Task 1).
- Produces:
  `Recovery.hours({required double dose, double speed = 1.0, bool newToIt = false}) → double`,
  `Recovery.slowPercentFor(double hoursLeft) → double`,
  `Recovery.hoursLeftFor(double percent) → double`;
  `MuscleFatigue({required String muscle, required double shownPercent, required double slowPercent, required double hoursUntilReady, required bool isOverreached, DateTime? lastWorkedAt, DateTime? lastAdjustedAt})` with `bool get isReady`;
  `FatigueReport({required DateTime at, required Map<String, MuscleFatigue> muscles, required double personalSpeed})`;
  `MuscleTrack` with `hoursLeftAt(DateTime)`, `slowAt(DateTime)`,
  `quickAt(DateTime)`, `overreachedAt(DateTime)`,
  `addTraining(DateTime at, double hours)`,
  `setSlowPercent(DateTime at, double percent)`,
  `reportAt(String muscle, DateTime at) → MuscleFatigue`,
  fields `lastWorkedAt`, `lastAdjustedAt`.

- [ ] **Step 1: Write the failing tests**

`test/domain/fatigue/recovery_test.dart`:

```dart
import 'package:fitness_tracker/domain/fatigue/fatigue_constants.dart';
import 'package:fitness_tracker/domain/fatigue/recovery.dart';
import 'package:fitness_tracker/domain/fatigue/set_effort.dart';
import 'package:flutter_test/flutter_test.dart';

double studyHours(double dose) =>
    Recovery.hours(dose: dose) / FatigueConstants.baseline;

void main() {
  group('matches the studies (research §13)', () {
    test('3 × 8 to failure: about 48 h (González-Badillo 2016)', () {
      final double dose = 3 * SetEffort.effort(0) * SetEffort.repsFactor(8);
      expect(studyHours(dose), closeTo(48, 1.5));
    });

    test('3 × 4 with an 8-rep weight: recovered by the 6 h check', () {
      final double dose = 3 * SetEffort.effort(4) * SetEffort.repsFactor(4);
      expect(studyHours(dose), lessThanOrEqualTo(6));
    });
  });

  test('game hours with the 10% baseline (spec rule 3)', () {
    expect(Recovery.hours(dose: 1), closeTo(14.2, 0.1));
    expect(Recovery.hours(dose: 3), closeTo(37.8, 0.1));
    expect(Recovery.hours(dose: 4.5), closeTo(52.1, 0.1));
    expect(Recovery.hours(dose: 6), closeTo(63.8, 0.1));
    expect(Recovery.hours(dose: 10), closeTo(86.3, 0.1));
    expect(Recovery.hours(dose: 15), closeTo(102.4, 0.1));
  });

  test('speed and new-to-it multiply the hours', () {
    expect(
      Recovery.hours(dose: 6, speed: 0.8, newToIt: true),
      closeTo(Recovery.hours(dose: 6) * 0.8 * 1.5, 1e-9),
    );
  });

  test('no dose, no hours', () {
    expect(Recovery.hours(dose: 0), 0);
  });

  test('percent and hours left convert both ways', () {
    expect(Recovery.slowPercentFor(121), 100);
    expect(Recovery.slowPercentFor(0), 5);
    expect(Recovery.hoursLeftFor(100), closeTo(121, 1e-9));
    expect(Recovery.hoursLeftFor(5), 0);
    expect(Recovery.hoursLeftFor(3), 0);
  });
}
```

`test/domain/fatigue/muscle_track_test.dart`:

```dart
import 'package:fitness_tracker/domain/fatigue/muscle_track.dart';
import 'package:fitness_tracker/domain/fatigue/recovery.dart';
import 'package:flutter_test/flutter_test.dart';

Duration hours(double h) =>
    Duration(microseconds: (h * Duration.microsecondsPerHour).round());

void main() {
  final DateTime t0 = DateTime(2026, 12, 8, 10);

  test('the slow part lands on exactly 5% when recovery is due, then '
      'fades to 0% over 6 h', () {
    final MuscleTrack track = MuscleTrack()..addTraining(t0, 64);
    expect(track.slowAt(t0), closeTo(Recovery.slowPercentFor(64), 1e-9));
    expect(track.slowAt(t0.add(hours(63.9))), greaterThan(5));
    expect(track.slowAt(t0.add(hours(64))), closeTo(5, 1e-6));
    expect(track.slowAt(t0.add(hours(67))), closeTo(2.5, 1e-6));
    expect(track.slowAt(t0.add(hours(70))), 0);
  });

  test('training before recovery adds the new hours on top', () {
    final MuscleTrack track = MuscleTrack()
      ..addTraining(t0, 40)
      ..addTraining(t0.add(hours(24)), 40);
    expect(track.hoursLeftAt(t0.add(hours(24))), closeTo(56, 1e-6));
  });

  test('past 121 h it stops at 100% and is overreached until 0 h left', () {
    final MuscleTrack track = MuscleTrack()
      ..addTraining(t0, 100)
      ..addTraining(t0.add(hours(24)), 64);
    final DateTime second = t0.add(hours(24));
    expect(track.hoursLeftAt(second), closeTo(121, 1e-6));
    expect(track.slowAt(second), closeTo(100, 1e-6));
    expect(track.overreachedAt(second), isTrue);
    expect(track.overreachedAt(second.add(hours(120))), isTrue);
    expect(track.overreachedAt(second.add(hours(121))), isFalse);
  });

  test('the quick part is half the rise and gone after 12 h; it never '
      'touches the slow part', () {
    final MuscleTrack track = MuscleTrack()..addTraining(t0, 64);
    final double rise = Recovery.slowPercentFor(64);
    expect(track.quickAt(t0), closeTo(rise / 2, 1e-9));
    expect(track.quickAt(t0.add(hours(6))), closeTo(rise / 4, 1e-6));
    expect(track.quickAt(t0.add(hours(12))), 0);
    expect(track.reportAt('chest', t0).shownPercent,
        closeTo(rise * 1.5, 1e-9));
    expect(track.reportAt('chest', t0).slowPercent, closeTo(rise, 1e-9));
  });

  test('the shown percent never passes 100', () {
    final MuscleTrack track = MuscleTrack()..addTraining(t0, 121);
    expect(track.reportAt('chest', t0).shownPercent, 100);
  });

  test('setting the slow part moves the hours left', () {
    final MuscleTrack track = MuscleTrack()..addTraining(t0, 64);
    final DateTime later = t0.add(hours(24));
    final double before = track.slowAt(later);
    track.setSlowPercent(later, before - 10);
    expect(track.slowAt(later), closeTo(before - 10, 1e-6));
    expect(track.lastAdjustedAt, later);
  });

  test('setting it to 5% or less makes the muscle ready at once and '
      'fades from there', () {
    final MuscleTrack track = MuscleTrack()..addTraining(t0, 10);
    final DateTime later = t0.add(hours(2));
    track.setSlowPercent(later, 3);
    final report = track.reportAt('chest', later);
    expect(report.isReady, isTrue);
    expect(report.hoursUntilReady, 0);
    expect(report.slowPercent, closeTo(3, 1e-9));
    // 3% fades at the normal 5%-per-6-h rate: gone after 3.6 h.
    expect(track.slowAt(later.add(hours(3.6))), closeTo(0, 1e-6));
  });

  test('an untouched muscle reports nothing', () {
    final report = MuscleTrack().reportAt('calves', t0);
    expect(report.shownPercent, 0);
    expect(report.isReady, isTrue);
    expect(report.lastWorkedAt, isNull);
  });
}
```

- [ ] **Step 2: Run to verify they fail**

Run: `flutter test test/domain/fatigue/recovery_test.dart test/domain/fatigue/muscle_track_test.dart`
Expected: FAIL — files not found.

- [ ] **Step 3: Implement**

`lib/domain/fatigue/recovery.dart`:

```dart
import 'dart:math' as math;

import 'fatigue_constants.dart';

/// Recovery time and the slow part's percent (design rules 3–4).
class Recovery {
  const Recovery._();

  /// Hours until a muscle is ready after a training day with total [dose].
  static double hours({
    required double dose,
    double speed = 1.0,
    bool newToIt = false,
  }) {
    if (dose <= 0) return 0;
    return FatigueConstants.baseline *
        speed *
        (newToIt ? FatigueConstants.newToItFactor : 1) *
        FatigueConstants.studyHoursCeiling *
        (1 - math.exp(-dose / FatigueConstants.doseScale));
  }

  /// The slow part's percent while [hoursLeft] hours of repair are left.
  static double slowPercentFor(double hoursLeft) =>
      FatigueConstants.readyPercent +
      (100 - FatigueConstants.readyPercent) *
          hoursLeft /
          FatigueConstants.hoursAtFull;

  /// Hours of repair left at [percent]; none at or below the ready line.
  static double hoursLeftFor(double percent) {
    if (percent <= FatigueConstants.readyPercent) return 0;
    return (percent - FatigueConstants.readyPercent) /
        (100 - FatigueConstants.readyPercent) *
        FatigueConstants.hoursAtFull;
  }
}
```

`lib/domain/fatigue/muscle_fatigue.dart`:

```dart
import 'package:equatable/equatable.dart';

import 'fatigue_constants.dart';

/// One muscle's fatigue at a moment.
class MuscleFatigue extends Equatable {
  const MuscleFatigue({
    required this.muscle,
    required this.shownPercent,
    required this.slowPercent,
    required this.hoursUntilReady,
    required this.isOverreached,
    this.lastWorkedAt,
    this.lastAdjustedAt,
  });

  final String muscle;

  /// What the figure shows: slow part plus quick part, at most 100.
  final double shownPercent;

  /// The repair still to do; readiness looks only at this.
  final double slowPercent;
  final double hoursUntilReady;
  final bool isOverreached;

  /// The last set that worked this muscle (warm-ups excluded).
  final DateTime? lastWorkedAt;
  final DateTime? lastAdjustedAt;

  bool get isReady => slowPercent <= FatigueConstants.readyPercent;

  @override
  List<Object?> get props => <Object?>[
    muscle,
    shownPercent,
    slowPercent,
    hoursUntilReady,
    isOverreached,
    lastWorkedAt,
    lastAdjustedAt,
  ];
}

/// Every muscle's fatigue and the player's recovery speed at [at].
class FatigueReport extends Equatable {
  const FatigueReport({
    required this.at,
    required this.muscles,
    required this.personalSpeed,
  });

  final DateTime at;

  /// One entry per canonical muscle.
  final Map<String, MuscleFatigue> muscles;

  /// 1.0 = the formula; 0.8 = 20% faster; 1.5 = 50% slower.
  final double personalSpeed;

  @override
  List<Object?> get props => <Object?>[at, muscles, personalSpeed];
}
```

`lib/domain/fatigue/muscle_track.dart`:

```dart
import 'dart:math' as math;

import 'fatigue_constants.dart';
import 'muscle_fatigue.dart';
import 'recovery.dart';

/// One muscle's state while the replay runs: hours of repair left, the
/// fade after it, and the quick part (design rule 4). Moves forward in
/// time only.
class MuscleTrack {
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
    final DateTime? readyAt = _left > 0
        ? _at!.add(_duration(_left))
        : _readyAt;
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
    return math.max(
      0.0,
      _quick * (1 - _hoursBetween(quickAt, t) / clearHours),
    );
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

  /// A training day ended at [at] and needs [hours] of repair.
  void addTraining(DateTime at, double hours) {
    final double before = slowAt(at);
    final double quickLeft = quickAt(at);
    _advance(at);
    _left += hours;
    if (_left > FatigueConstants.hoursAtFull) {
      _left = FatigueConstants.hoursAtFull;
      _overreached = true;
    }
    _readyAt = null;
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
    return MuscleFatigue(
      muscle: muscle,
      shownPercent: math.min(100, slow + quickAt(at)),
      slowPercent: slow,
      hoursUntilReady: hoursLeftAt(at),
      isOverreached: overreachedAt(at),
      lastWorkedAt: lastWorkedAt,
      lastAdjustedAt: lastAdjustedAt,
    );
  }
}
```

- [ ] **Step 4: Run to verify they pass**

Run: `flutter test test/domain/fatigue/`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
dart format lib test && flutter analyze --no-fatal-infos lib/domain/fatigue test/domain/fatigue
git add lib/domain/fatigue test/domain/fatigue
git commit -m "feat(fatigue): recovery hours and the per-muscle track"
```

---

### Task 4: The replay

**Files:**
- Create: `lib/domain/entities/fatigue_adjustment.dart`
- Create: `lib/domain/fatigue/fatigue_set.dart`
- Create: `lib/domain/fatigue/muscle_day.dart`
- Create: `lib/domain/fatigue/fatigue_engine.dart`
- Test: `test/domain/fatigue/fatigue_engine_test.dart`

**Interfaces:**
- Consumes: Tasks 1–3.
- Produces:
  `FatigueAdjustment({required String id, required String muscle, required int deltaPoints, required DateTime createdAt})`;
  `FatigueSet({required String exerciseId, required DateTime performedAt, required double weight, required int reps, required int intensity, required Map<String, double> shares, Set<String> stretched = const <String>{}})`;
  `MuscleDays.build(List<FatigueSet> sortedSets) → List<MuscleDay>`;
  `MuscleDay` (`muscle`, `day`, `firstAt`, `lastAt`, `dose`, `newToIt`, `check`);
  `RecoveryCheck` (`set`, `capacity`, `expectedReps`);
  `FatigueEngine.run({required List<FatigueSet> sets, required List<FatigueAdjustment> adjustments, required DateTime now}) → FatigueReport`.

- [ ] **Step 1: Write the failing test**

`test/domain/fatigue/fatigue_engine_test.dart`:

```dart
import 'package:fitness_tracker/domain/entities/fatigue_adjustment.dart';
import 'package:fitness_tracker/domain/fatigue/fatigue_engine.dart';
import 'package:fitness_tracker/domain/fatigue/fatigue_set.dart';
import 'package:fitness_tracker/domain/fatigue/muscle_fatigue.dart';
import 'package:fitness_tracker/domain/fatigue/recovery.dart';
import 'package:flutter_test/flutter_test.dart';

Duration hours(double h) =>
    Duration(microseconds: (h * Duration.microsecondsPerHour).round());

FatigueSet bench(
  DateTime at, {
  double weight = 90,
  int reps = 8,
  int intensity = 4,
  Map<String, double> shares = const <String, double>{'chest': 1.0},
  Set<String> stretched = const <String>{},
  String exercise = 'bench',
}) => FatigueSet(
  exerciseId: exercise,
  performedAt: at,
  weight: weight,
  reps: reps,
  intensity: intensity,
  shares: shares,
  stretched: stretched,
);

/// One max-effort 100 × 5 on 1 Dec: an estimated max of 116.7 kg, so a
/// 90 × 8 later leaves 0.89 reps — one rep left, a hard set (1.0). Chest is
/// recovered from it long before 8 Dec, and 8 Dec is not "new to it".
List<FatigueSet> history() => <FatigueSet>[
  bench(DateTime(2026, 12, 1, 10), weight: 100, reps: 5, intensity: 5),
];

List<FatigueSet> setsAt(DateTime start, int count, {int intensity = 4}) =>
    <FatigueSet>[
      for (int i = 0; i < count; i++)
        bench(start.add(Duration(minutes: 5 * i)), intensity: intensity),
    ];

MuscleFatigue chestAt(List<FatigueSet> sets, DateTime now, {
  List<FatigueAdjustment> adjustments = const <FatigueAdjustment>[],
}) => FatigueEngine.run(sets: sets, adjustments: adjustments, now: now)
    .muscles['chest']!;

void main() {
  final DateTime day = DateTime(2026, 12, 8, 10);

  group('one training day', () {
    final List<FatigueSet> sets = <FatigueSet>[
      ...history(),
      ...setsAt(day, 6),
    ];
    final DateTime last = day.add(const Duration(minutes: 25));
    final double due = Recovery.hours(dose: 6);

    test('six hard sets need 64 h and land on 5% exactly then', () {
      expect(chestAt(sets, last).hoursUntilReady, closeTo(due, 1e-6));
      expect(chestAt(sets, last.add(hours(due))).slowPercent,
          closeTo(5, 1e-3));
      expect(chestAt(sets, last.add(hours(due))).isReady, isTrue);
      expect(chestAt(sets, last.add(hours(due - 0.5))).isReady, isFalse);
    });

    test('a heavy set picked Warm-up still counts by its estimate', () {
      final List<FatigueSet> warmUps = <FatigueSet>[
        ...history(),
        ...setsAt(day, 6, intensity: 0),
      ];
      expect(chestAt(warmUps, last).hoursUntilReady, closeTo(due, 1e-6));
    });

    test('sets after now are ignored', () {
      expect(chestAt(sets, day.subtract(const Duration(minutes: 1)))
          .hoursUntilReady, 0);
    });

    test('a muscle nothing worked reports 0', () {
      final MuscleFatigue calves =
          FatigueEngine.run(sets: sets, adjustments: const <FatigueAdjustment>[],
              now: last).muscles['calves']!;
      expect(calves.shownPercent, 0);
      expect(calves.lastWorkedAt, isNull);
    });
  });

  test('a 01:00 set belongs to the day before', () {
    final List<FatigueSet> sets = <FatigueSet>[
      ...history(),
      bench(DateTime(2026, 12, 8, 22)),
      bench(DateTime(2026, 12, 9, 1)),
    ];
    expect(
      chestAt(sets, DateTime(2026, 12, 9, 1)).hoursUntilReady,
      closeTo(Recovery.hours(dose: 2), 1e-6),
    );
  });

  group('several days (Max sets: 1.5 each, whatever the history)', () {
    List<FatigueSet> daily(int days, int setsPerDay) => <FatigueSet>[
      ...history(),
      for (int d = 0; d < days; d++)
        ...setsAt(day.add(Duration(days: d)), setsPerDay, intensity: 5),
    ];
    DateTime lastOf(int dayIndex, int setsPerDay) => day
        .add(Duration(days: dayIndex))
        .add(Duration(minutes: 5 * (setsPerDay - 1)));

    test('training before recovery adds the new hours on top', () {
      final double h = Recovery.hours(dose: 6);
      expect(
        chestAt(daily(2, 4), lastOf(1, 4)).hoursUntilReady,
        closeTo(h - 24 + h, 1e-6),
      );
    });

    test('a day that recovers within 24 h never piles up', () {
      final double h = Recovery.hours(dose: 1.5);
      expect(h, lessThan(24));
      expect(chestAt(daily(30, 1), lastOf(29, 1)).hoursUntilReady,
          closeTo(h, 1e-6));
    });

    test('four Max sets a day reach overreached on day 3 and stay', () {
      expect(chestAt(daily(2, 4), lastOf(1, 4)).isOverreached, isFalse);
      expect(chestAt(daily(3, 4), lastOf(2, 4)).isOverreached, isTrue);
      expect(chestAt(daily(3, 4), lastOf(2, 4)).shownPercent, 100);
      final MuscleFatigue day4 = chestAt(daily(4, 4), lastOf(3, 4));
      expect(day4.isOverreached, isTrue);
      expect(day4.hoursUntilReady, closeTo(121, 1e-6));
      expect(chestAt(daily(4, 4), lastOf(3, 4).add(hours(120)))
          .isOverreached, isTrue);
      expect(chestAt(daily(4, 4), lastOf(3, 4).add(hours(121)))
          .isOverreached, isFalse);
    });
  });

  group('new to it', () {
    test('no sets on the muscle in 8 weeks: × 1.5', () {
      final List<FatigueSet> sets = <FatigueSet>[bench(day, intensity: 5)];
      expect(chestAt(sets, day).hoursUntilReady,
          closeTo(Recovery.hours(dose: 1.5, newToIt: true), 1e-6));
    });

    test('a chest day 30 days before: × 1', () {
      final List<FatigueSet> sets = <FatigueSet>[
        bench(day.subtract(const Duration(days: 30)), intensity: 5),
        bench(day, intensity: 5),
      ];
      expect(chestAt(sets, day).hoursUntilReady,
          closeTo(Recovery.hours(dose: 1.5), 1e-6));
    });

    test('a chest day 60 days before: × 1.5 again', () {
      final List<FatigueSet> sets = <FatigueSet>[
        bench(day.subtract(const Duration(days: 60)), intensity: 5),
        bench(day, intensity: 5),
      ];
      expect(chestAt(sets, day).hoursUntilReady,
          closeTo(Recovery.hours(dose: 1.5, newToIt: true), 1e-6));
    });
  });

  test('a deep-stretch exercise counts × 1.3 for its muscle', () {
    final FatigueSet rdl = FatigueSet(
      exerciseId: 'rdl',
      performedAt: day,
      weight: 100,
      reps: 8,
      intensity: 5,
      shares: const <String, double>{'hamstrings': 1.0, 'glutes': 0.5},
      stretched: const <String>{'hamstrings'},
    );
    final FatigueReport report = FatigueEngine.run(
      sets: <FatigueSet>[rdl],
      adjustments: const <FatigueAdjustment>[],
      now: day,
    );
    expect(report.muscles['hamstrings']!.hoursUntilReady,
        closeTo(Recovery.hours(dose: 1.5 * 1.3, newToIt: true), 1e-6));
    expect(report.muscles['glutes']!.hoursUntilReady,
        closeTo(Recovery.hours(dose: 0.75, newToIt: true), 1e-6));
  });

  group('manual adjustments', () {
    final List<FatigueSet> sets = <FatigueSet>[
      ...history(),
      ...setsAt(day, 4, intensity: 5),
    ];
    final DateTime last = day.add(const Duration(minutes: 15));
    final DateTime later = last.add(const Duration(hours: 24));

    FatigueAdjustment adjust(int delta, DateTime at) => FatigueAdjustment(
      id: 'a-$delta',
      muscle: 'chest',
      deltaPoints: delta,
      createdAt: at,
    );

    test('removing 10 points lowers the slow part by 10 at that moment', () {
      final double before = chestAt(sets, later).slowPercent;
      final MuscleFatigue after =
          chestAt(sets, later, adjustments: <FatigueAdjustment>[adjust(-10, later)]);
      expect(after.slowPercent, closeTo(before - 10, 1e-6));
      expect(after.lastAdjustedAt, later);
    });

    test('adding 20 to a recovered muscle makes it not ready', () {
      final DateTime rested = last.add(const Duration(days: 4));
      expect(chestAt(sets, rested).isReady, isTrue);
      final MuscleFatigue after = chestAt(sets, rested,
          adjustments: <FatigueAdjustment>[adjust(20, rested)]);
      expect(after.slowPercent, closeTo(20, 1e-6));
      expect(after.isReady, isFalse);
    });

    test('adjustments before the 180-day window are ignored', () {
      final MuscleFatigue after = chestAt(sets, later,
          adjustments: <FatigueAdjustment>[
            adjust(20, later.subtract(const Duration(days: 181))),
          ]);
      expect(after.lastAdjustedAt, isNull);
    });
  });

  test('a muscle trained only before the 180-day window reports nothing', () {
    final DateTime now = day.add(const Duration(days: 200));
    final MuscleFatigue chest = chestAt(<FatigueSet>[bench(day)], now);
    expect(chest.lastWorkedAt, isNull);
    expect(chest.shownPercent, 0);
  });
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `flutter test test/domain/fatigue/fatigue_engine_test.dart`
Expected: FAIL — files not found.

- [ ] **Step 3: Implement**

`lib/domain/entities/fatigue_adjustment.dart`:

```dart
import 'package:equatable/equatable.dart';

/// A manual change to one muscle's fatigue (design rule 5). The server
/// stamps [createdAt].
class FatigueAdjustment extends Equatable {
  const FatigueAdjustment({
    required this.id,
    required this.muscle,
    required this.deltaPoints,
    required this.createdAt,
  });

  final String id;

  /// A canonical muscle key.
  final String muscle;

  /// −10 … +20, never 0: percentage points added to the slow part.
  final int deltaPoints;
  final DateTime createdAt;

  @override
  List<Object?> get props => <Object?>[id, muscle, deltaPoints, createdAt];
}
```

`lib/domain/fatigue/fatigue_set.dart`:

```dart
/// One logged set as the fatigue model needs it.
class FatigueSet {
  const FatigueSet({
    required this.exerciseId,
    required this.performedAt,
    required this.weight,
    required this.reps,
    required this.intensity,
    required this.shares,
    this.stretched = const <String>{},
  });

  final String exerciseId;

  /// When it was done ([TrainingDay.performedAt] already applied).
  final DateTime performedAt;
  final double weight;
  final int reps;

  /// The effort picker, 0 (Warm-up) … 5 (Max).
  final int intensity;

  /// Canonical muscle → share 0..1 (the exercise's muscle factors).
  final Map<String, double> shares;

  /// Muscles this exercise loads in a deep stretch.
  final Set<String> stretched;
}
```

`lib/domain/fatigue/muscle_day.dart`:

```dart
import 'dart:math' as math;

import 'fatigue_constants.dart';
import 'fatigue_set.dart';
import 'set_effort.dart';
import 'training_day.dart';

/// One muscle's work on one training day (design rules 1–2).
class MuscleDay {
  MuscleDay({required this.muscle, required this.day, required this.firstAt})
    : lastAt = firstAt;

  final String muscle;

  /// The training day, as its local midnight.
  final DateTime day;
  final DateTime firstAt;
  DateTime lastAt;
  double dose = 0;

  /// No sets on this muscle in the 8 weeks before [day].
  bool newToIt = false;

  /// The day's first set that can check recovery (design rule 6).
  RecoveryCheck? check;
}

/// A set that checks whether its muscle had recovered.
class RecoveryCheck {
  const RecoveryCheck({required this.set, required this.capacity});

  final FatigueSet set;

  /// The best from the 90 days before the set's training day.
  final double capacity;

  /// Reps the set should reach at its weight and picked effort.
  double get expectedReps =>
      SetEffort.possibleReps(capacity: capacity, weight: set.weight) -
      SetEffort.pickerRepsLeft(set.intensity);
}

class MuscleDays {
  const MuscleDays._();

  /// Groups [sets] (sorted by `performedAt`) into muscle-days. A set's
  /// effort is judged against the exercise's history from earlier days.
  static List<MuscleDay> build(List<FatigueSet> sets) {
    final Map<String, List<_Capacity>> history = <String, List<_Capacity>>{};
    final Map<String, DateTime> lastDayByMuscle = <String, DateTime>{};
    final List<MuscleDay> result = <MuscleDay>[];

    int start = 0;
    while (start < sets.length) {
      final DateTime day = TrainingDay.of(sets[start].performedAt);
      int end = start;
      while (end < sets.length && TrainingDay.of(sets[end].performedAt) == day) {
        end++;
      }
      final List<FatigueSet> daySets = sets.sublist(start, end);
      start = end;

      final Map<String, double> topWeight = <String, double>{};
      for (final FatigueSet s in daySets) {
        topWeight[s.exerciseId] = math.max(
          topWeight[s.exerciseId] ?? 0.0,
          s.weight,
        );
      }

      final Map<String, MuscleDay> today = <String, MuscleDay>{};
      for (final FatigueSet s in daySets) {
        final double? capacity = _best(history[_key(s)], day);
        final double repsLeft = SetEffort.repsLeft(
          weight: s.weight,
          reps: s.reps,
          intensity: s.intensity,
          capacity: capacity,
          dayTopWeight: topWeight[s.exerciseId]!,
        );
        final double base =
            SetEffort.effort(repsLeft) * SetEffort.repsFactor(s.reps);
        if (base <= 0) continue;
        for (final MapEntry<String, double> share in s.shares.entries) {
          if (share.value <= 0) continue;
          final double stretch = s.stretched.contains(share.key)
              ? FatigueConstants.stretchFactor
              : 1;
          final MuscleDay muscleDay = today.putIfAbsent(
            share.key,
            () => MuscleDay(muscle: share.key, day: day, firstAt: s.performedAt),
          );
          muscleDay
            ..dose += share.value * base * stretch
            ..lastAt = s.performedAt;
          if (muscleDay.check == null &&
              share.value >= 1.0 &&
              s.intensity >= FatigueConstants.checkMinIntensity &&
              capacity != null) {
            muscleDay.check = RecoveryCheck(set: s, capacity: capacity);
          }
        }
      }

      for (final MuscleDay muscleDay in today.values) {
        final DateTime? previous = lastDayByMuscle[muscleDay.muscle];
        muscleDay.newToIt =
            previous == null ||
            previous.isBefore(
              _daysBefore(day, FatigueConstants.newToItGap.inDays),
            );
        lastDayByMuscle[muscleDay.muscle] = day;
        result.add(muscleDay);
      }

      for (final FatigueSet s in daySets) {
        (history[_key(s)] ??= <_Capacity>[]).add(
          _Capacity(
            day,
            SetEffort.capacity(
              weight: s.weight,
              reps: s.reps,
              intensity: s.intensity,
            ),
          ),
        );
      }
    }
    return result;
  }

  /// Weighted and bodyweight sets of one exercise keep separate bests.
  static String _key(FatigueSet s) =>
      '${s.exerciseId}|${s.weight > 0 ? 'weighted' : 'bodyweight'}';

  static DateTime _daysBefore(DateTime day, int days) =>
      DateTime(day.year, day.month, day.day - days);

  static double? _best(List<_Capacity>? entries, DateTime day) {
    if (entries == null) return null;
    final DateTime from = _daysBefore(
      day,
      FatigueConstants.historyWindow.inDays,
    );
    double? best;
    for (final _Capacity c in entries) {
      if (c.day.isBefore(from)) continue;
      if (best == null || c.value > best) best = c.value;
    }
    return best;
  }
}

class _Capacity {
  const _Capacity(this.day, this.value);

  final DateTime day;
  final double value;
}
```

`lib/domain/fatigue/fatigue_engine.dart`:

```dart
import '../../core/constants/muscle_stimulus_constants.dart';
import '../entities/fatigue_adjustment.dart';
import 'fatigue_constants.dart';
import 'fatigue_set.dart';
import 'muscle_day.dart';
import 'muscle_fatigue.dart';
import 'muscle_track.dart';
import 'recovery.dart';

/// Replays a player's sets and fatigue adjustments into every muscle's
/// fatigue at `now` (design rules 1–5). Pure: the same input gives the
/// same answer on any device, so the server can run the same rules later.
class FatigueEngine {
  const FatigueEngine._();

  static FatigueReport run({
    required List<FatigueSet> sets,
    required List<FatigueAdjustment> adjustments,
    required DateTime now,
  }) {
    final List<FatigueSet> done =
        sets.where((FatigueSet s) => !s.performedAt.isAfter(now)).toList()
          ..sort(
            (FatigueSet a, FatigueSet b) =>
                a.performedAt.compareTo(b.performedAt),
          );
    final DateTime replayStart = now.subtract(FatigueConstants.replayWindow);

    final List<_Event> events = <_Event>[
      for (final MuscleDay day in MuscleDays.build(done))
        if (!day.lastAt.isBefore(replayStart)) _Event.dayEnd(day),
      for (final FatigueAdjustment a in adjustments)
        if (!a.createdAt.isBefore(replayStart) && !a.createdAt.isAfter(now))
          _Event.adjust(a),
    ]..sort(_Event.compare);

    final Map<String, MuscleTrack> tracks = <String, MuscleTrack>{};
    for (final _Event event in events) {
      final MuscleTrack track = tracks.putIfAbsent(
        event.muscle,
        MuscleTrack.new,
      );
      switch (event.kind) {
        case _Kind.adjust:
          final double target =
              (track.slowAt(event.at) + event.adjustment!.deltaPoints)
                  .clamp(0.0, 100.0)
                  .toDouble();
          track.setSlowPercent(event.at, target);
        case _Kind.dayEnd:
          final MuscleDay day = event.day!;
          track.addTraining(
            event.at,
            Recovery.hours(dose: day.dose, newToIt: day.newToIt),
          );
      }
    }

    return FatigueReport(
      at: now,
      personalSpeed: 1.0,
      muscles: <String, MuscleFatigue>{
        for (final String muscle in MuscleStimulus.allMuscleGroups)
          muscle: (tracks[muscle] ?? MuscleTrack()).reportAt(muscle, now),
      },
    );
  }
}

/// Same-moment events run in this order.
enum _Kind { adjust, dayEnd }

class _Event {
  _Event.dayEnd(MuscleDay this.day)
    : kind = _Kind.dayEnd,
      at = day.lastAt,
      muscle = day.muscle,
      adjustment = null;

  _Event.adjust(FatigueAdjustment this.adjustment)
    : kind = _Kind.adjust,
      at = adjustment.createdAt,
      muscle = adjustment.muscle,
      day = null;

  final _Kind kind;
  final DateTime at;
  final String muscle;
  final MuscleDay? day;
  final FatigueAdjustment? adjustment;

  static int compare(_Event a, _Event b) {
    final int byTime = a.at.compareTo(b.at);
    return byTime != 0 ? byTime : a.kind.index.compareTo(b.kind.index);
  }
}
```

- [ ] **Step 4: Run to verify it passes**

Run: `flutter test test/domain/fatigue/`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
dart format lib test && flutter analyze --no-fatal-infos lib/domain test/domain/fatigue
git add lib/domain/entities/fatigue_adjustment.dart lib/domain/fatigue test/domain/fatigue
git commit -m "feat(fatigue): replay sets and adjustments into each muscle's fatigue"
```

---

### Task 5: Personal speed

**Files:**
- Create: `lib/domain/fatigue/personal_speed.dart`
- Modify: `lib/domain/fatigue/fatigue_engine.dart`
- Test: `test/domain/fatigue/personal_speed_test.dart`

**Interfaces:**
- Consumes: `MuscleDay.check`, `RecoveryCheck.expectedReps` (Task 4).
- Produces: `PersonalSpeed` with `valueAt(DateTime)`, `slower(DateTime)`,
  `faster(DateTime)`; `FatigueReport.personalSpeed` now real.

- [ ] **Step 1: Write the failing test**

`test/domain/fatigue/personal_speed_test.dart`:

```dart
import 'package:fitness_tracker/domain/entities/fatigue_adjustment.dart';
import 'package:fitness_tracker/domain/fatigue/fatigue_engine.dart';
import 'package:fitness_tracker/domain/fatigue/fatigue_set.dart';
import 'package:fitness_tracker/domain/fatigue/personal_speed.dart';
import 'package:fitness_tracker/domain/fatigue/recovery.dart';
import 'package:flutter_test/flutter_test.dart';

FatigueSet bench(DateTime at, {double weight = 90, int reps = 8,
    int intensity = 4}) => FatigueSet(
  exerciseId: 'bench',
  performedAt: at,
  weight: weight,
  reps: reps,
  intensity: intensity,
  shares: const <String, double>{'chest': 1.0},
);

double speedAt(List<FatigueSet> sets, DateTime now,
        {List<FatigueAdjustment> adjustments = const <FatigueAdjustment>[]}) =>
    FatigueEngine.run(sets: sets, adjustments: adjustments, now: now)
        .personalSpeed;

void main() {
  group('PersonalSpeed', () {
    final DateTime t = DateTime(2026, 12, 8);

    test('starts at the formula', () {
      expect(PersonalSpeed().valueAt(t), 1.0);
    });

    test('slower +0.10, faster −0.05', () {
      expect((PersonalSpeed()..slower(t)).valueAt(t), closeTo(1.10, 1e-9));
      expect((PersonalSpeed()..faster(t)).valueAt(t), closeTo(0.95, 1e-9));
    });

    test('stays between 0.8 and 1.5', () {
      final PersonalSpeed slow = PersonalSpeed();
      final PersonalSpeed fast = PersonalSpeed();
      for (int i = 0; i < 20; i++) {
        slow.slower(t);
        fast.faster(t);
      }
      expect(slow.valueAt(t), 1.5);
      expect(fast.valueAt(t), 0.8);
    });

    test('drifts back to 1.0, halving the distance every 14 days', () {
      final PersonalSpeed speed = PersonalSpeed()..slower(t);
      expect(speed.valueAt(t.add(const Duration(days: 14))),
          closeTo(1.05, 1e-9));
      expect(speed.valueAt(t.add(const Duration(days: 28))),
          closeTo(1.025, 1e-9));
    });
  });

  group('checks in the replay', () {
    // First set on 1 Oct: no longer a beginner from 30 Nov.
    // 100 × 5 Max → estimated max 116.7; 90 kg Hard → expected 6.89 reps.
    final List<FatigueSet> history = <FatigueSet>[
      bench(DateTime(2026, 10, 1, 10), weight: 100, reps: 5, intensity: 5),
    ];
    final DateTime day = DateTime(2026, 12, 8, 10);

    test('ready and 2+ reps short: slower', () {
      final List<FatigueSet> sets = <FatigueSet>[...history, bench(day, reps: 4)];
      expect(speedAt(sets, day), closeTo(1.10, 1e-9));
    });

    test('a slower speed lengthens that day\'s recovery', () {
      final List<FatigueSet> sets = <FatigueSet>[...history, bench(day, reps: 4)];
      // 90 × 4 Hard: the picker (2 left) is harder than the estimate
      // (4.9 left) → 0.65, × 0.6 for 4 reps. Chest last worked 1 Oct, more
      // than 8 weeks before: new to it.
      const double dose = 0.65 * 0.6;
      expect(
        FatigueEngine.run(sets: sets, adjustments: const <FatigueAdjustment>[],
            now: day).muscles['chest']!.hoursUntilReady,
        closeTo(Recovery.hours(dose: dose, speed: 1.10, newToIt: true), 1e-6),
      );
    });

    test('ready and matched: no change', () {
      final List<FatigueSet> sets = <FatigueSet>[...history, bench(day)];
      expect(speedAt(sets, day), 1.0);
    });

    test('not ready and matched: faster', () {
      final List<FatigueSet> sets = <FatigueSet>[
        ...history,
        for (int i = 0; i < 6; i++)
          bench(day.add(Duration(minutes: 5 * i))),
        // Next day, still recovering. The best is now 90 × 8 Hard → 120,
        // so 90 kg Hard expects 8 reps: 8 done is a match.
        bench(day.add(const Duration(days: 1))),
      ];
      expect(speedAt(sets, day.add(const Duration(days: 1))),
          closeTo(0.95, 1e-9));
    });

    test('not ready and short: no change', () {
      final List<FatigueSet> sets = <FatigueSet>[
        ...history,
        for (int i = 0; i < 6; i++)
          bench(day.add(Duration(minutes: 5 * i))),
        bench(day.add(const Duration(days: 1)), reps: 5),
      ];
      expect(speedAt(sets, day.add(const Duration(days: 1))), 1.0);
    });

    test('beginners (first set under 60 days ago) never get faster', () {
      final List<FatigueSet> sets = <FatigueSet>[
        bench(DateTime(2026, 11, 20, 10), weight: 100, reps: 5, intensity: 5),
        for (int i = 0; i < 6; i++)
          bench(day.add(Duration(minutes: 5 * i))),
        bench(day.add(const Duration(days: 1))),
      ];
      expect(speedAt(sets, day.add(const Duration(days: 1))), 1.0);
    });

    test('warm-ups and sets without history are not checks', () {
      final List<FatigueSet> sets = <FatigueSet>[
        ...history,
        bench(day, reps: 4, intensity: 3), // Moderate: not a check
        bench(day.add(const Duration(minutes: 5)), reps: 4),
      ];
      // The Hard set is still the day's first check: slower.
      expect(speedAt(sets, day), closeTo(1.10, 1e-9));
      expect(speedAt(<FatigueSet>[bench(day, reps: 2)], day), 1.0);
    });

    test('an adjustment never teaches; a short set after it does', () {
      final FatigueAdjustment remove = FatigueAdjustment(
        id: 'a',
        muscle: 'chest',
        deltaPoints: -10,
        createdAt: day.subtract(const Duration(hours: 1)),
      );
      expect(
        speedAt(history, day, adjustments: <FatigueAdjustment>[remove]),
        1.0,
      );
      expect(
        speedAt(<FatigueSet>[...history, bench(day, reps: 4)], day,
            adjustments: <FatigueAdjustment>[remove]),
        closeTo(1.10, 1e-9),
      );
    });

    test('the report drifts the speed to now', () {
      final List<FatigueSet> sets = <FatigueSet>[...history, bench(day, reps: 4)];
      expect(speedAt(sets, day.add(const Duration(days: 14))),
          closeTo(1.05, 1e-9));
    });
  });
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `flutter test test/domain/fatigue/personal_speed_test.dart`
Expected: FAIL — `personal_speed.dart` not found.

- [ ] **Step 3: Implement**

`lib/domain/fatigue/personal_speed.dart`:

```dart
import 'dart:math' as math;

import 'fatigue_constants.dart';

/// How fast this player recovers compared with the formula (design rule
/// 6): 1.0 = the formula, 0.8 = 20% faster, 1.5 = 50% slower. Between
/// checks it drifts back toward 1.0, halving the distance every 14 days.
class PersonalSpeed {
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
```

In `fatigue_engine.dart`:

1. Add `import 'personal_speed.dart';`.
2. Replace the `_Kind` enum with
   `enum _Kind { adjust, check, dayEnd }` and add the constructor to
   `_Event`:

```dart
  _Event.check(MuscleDay this.day)
    : kind = _Kind.check,
      at = day.check!.set.performedAt,
      muscle = day.muscle,
      adjustment = null;
```

3. In `run`, before `final List<_Event> events`, add:

```dart
    final DateTime? firstSetAt = done.isEmpty ? null : done.first.performedAt;
    final PersonalSpeed speed = PersonalSpeed();
```

and build the events from one `MuscleDays.build(done)` list:

```dart
    final List<MuscleDay> muscleDays = MuscleDays.build(done);
    final List<_Event> events = <_Event>[
      for (final MuscleDay day in muscleDays)
        if (!day.lastAt.isBefore(replayStart)) ...<_Event>[
          if (day.check != null &&
              !day.check!.set.performedAt.isBefore(replayStart))
            _Event.check(day),
          _Event.dayEnd(day),
        ],
      for (final FatigueAdjustment a in adjustments)
        if (!a.createdAt.isBefore(replayStart) && !a.createdAt.isAfter(now))
          _Event.adjust(a),
    ]..sort(_Event.compare);
```

4. Add the `check` case and pass the speed to `Recovery.hours`:

```dart
        case _Kind.check:
          final RecoveryCheck check = event.day!.check!;
          final bool ready =
              track.slowAt(event.at) <= FatigueConstants.readyPercent;
          final int reps = check.set.reps;
          final bool isBeginner =
              firstSetAt == null ||
              event.at.isBefore(
                firstSetAt.add(FatigueConstants.beginnerPeriod),
              );
          if (ready &&
              reps <= check.expectedReps - FatigueConstants.shortfallReps) {
            speed.slower(event.at);
          } else if (!ready && reps >= check.expectedReps && !isBeginner) {
            speed.faster(event.at);
          }
        case _Kind.dayEnd:
          final MuscleDay day = event.day!;
          track.addTraining(
            event.at,
            Recovery.hours(
              dose: day.dose,
              speed: speed.valueAt(event.at),
              newToIt: day.newToIt,
            ),
          );
```

5. Report `personalSpeed: speed.valueAt(now)`.
6. Update the class doc comment to "design rules 1–6".

- [ ] **Step 4: Run to verify everything passes**

Run: `flutter test test/domain/fatigue/`
Expected: PASS (Task 4's tests still pass: their checks never trigger a
change — see the comments on `history()` there).

- [ ] **Step 5: Commit**

```bash
dart format lib test && flutter analyze --no-fatal-infos lib/domain/fatigue test/domain/fatigue
git add lib/domain/fatigue test/domain/fatigue
git commit -m "feat(fatigue): learn the player's recovery speed within natural limits"
```

---

### Task 6: Adjustment rules

**Files:**
- Create: `lib/domain/fatigue/adjustment_rules.dart`
- Test: `test/domain/fatigue/adjustment_rules_test.dart`

**Interfaces:**
- Consumes: `MuscleFatigue` (Task 3).
- Produces: `enum AdjustmentBlock { notTrainedRecently, usedRecently, nothingToChange }`;
  `AdjustmentOption` (`maxRemove`, `maxAdd`, `block`, `nextAllowedAt`,
  `isAllowed`, `allows(int delta)`);
  `AdjustmentRules.optionFor(MuscleFatigue muscle, DateTime now) → AdjustmentOption`.

- [ ] **Step 1: Write the failing test**

```dart
import 'package:fitness_tracker/domain/fatigue/adjustment_rules.dart';
import 'package:fitness_tracker/domain/fatigue/muscle_fatigue.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final DateTime now = DateTime(2026, 12, 20, 12);

  MuscleFatigue chest({
    double slow = 30,
    Duration? trainedAgo = const Duration(days: 2),
    Duration? adjustedAgo,
  }) => MuscleFatigue(
    muscle: 'chest',
    shownPercent: slow,
    slowPercent: slow,
    hoursUntilReady: 0,
    isOverreached: false,
    lastWorkedAt: trainedAgo == null ? null : now.subtract(trainedAgo),
    lastAdjustedAt: adjustedAgo == null ? null : now.subtract(adjustedAgo),
  );

  test('allowed: up to −10 / +20', () {
    final AdjustmentOption o = AdjustmentRules.optionFor(chest(), now);
    expect(o.isAllowed, isTrue);
    expect(o.maxRemove, 10);
    expect(o.maxAdd, 20);
    expect(o.allows(-10), isTrue);
    expect(o.allows(20), isTrue);
    expect(o.allows(-11), isFalse);
    expect(o.allows(21), isFalse);
    expect(o.allows(0), isFalse);
  });

  test('never below 0% or above 100%', () {
    expect(AdjustmentRules.optionFor(chest(slow: 3.4), now).maxRemove, 4);
    expect(AdjustmentRules.optionFor(chest(slow: 95), now).maxAdd, 5);
    expect(AdjustmentRules.optionFor(chest(slow: 0), now).maxRemove, 0);
  });

  test('only within 7 days of the last set', () {
    expect(
      AdjustmentRules.optionFor(chest(trainedAgo: const Duration(days: 7)), now)
          .isAllowed,
      isTrue,
    );
    final AdjustmentOption o = AdjustmentRules.optionFor(
      chest(trainedAgo: const Duration(days: 7, minutes: 1)),
      now,
    );
    expect(o.block, AdjustmentBlock.notTrainedRecently);
    expect(
      AdjustmentRules.optionFor(chest(trainedAgo: null), now).block,
      AdjustmentBlock.notTrainedRecently,
    );
  });

  test('once every 7 days per muscle', () {
    final AdjustmentOption o = AdjustmentRules.optionFor(
      chest(adjustedAgo: const Duration(days: 3)),
      now,
    );
    expect(o.block, AdjustmentBlock.usedRecently);
    expect(o.nextAllowedAt, now.add(const Duration(days: 4)));
    expect(
      AdjustmentRules.optionFor(chest(adjustedAgo: const Duration(days: 7)), now)
          .isAllowed,
      isTrue,
    );
  });
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `flutter test test/domain/fatigue/adjustment_rules_test.dart`
Expected: FAIL — file not found.

- [ ] **Step 3: Implement**

```dart
import 'dart:math' as math;

import 'fatigue_constants.dart';
import 'muscle_fatigue.dart';

enum AdjustmentBlock { notTrainedRecently, usedRecently, nothingToChange }

/// What a manual adjustment may do to one muscle now (design rule 5).
class AdjustmentOption {
  const AdjustmentOption.allowed({required this.maxRemove, required this.maxAdd})
    : block = null,
      nextAllowedAt = null;

  const AdjustmentOption.blocked(AdjustmentBlock this.block, {this.nextAllowedAt})
    : maxRemove = 0,
      maxAdd = 0;

  final int maxRemove;
  final int maxAdd;
  final AdjustmentBlock? block;

  /// When [AdjustmentBlock.usedRecently] lifts.
  final DateTime? nextAllowedAt;

  bool get isAllowed => block == null;

  bool allows(int delta) =>
      isAllowed && delta != 0 && delta >= -maxRemove && delta <= maxAdd;
}

class AdjustmentRules {
  const AdjustmentRules._();

  static AdjustmentOption optionFor(MuscleFatigue muscle, DateTime now) {
    final DateTime? worked = muscle.lastWorkedAt;
    if (worked == null ||
        now.difference(worked) > FatigueConstants.adjustableAfterTraining) {
      return const AdjustmentOption.blocked(AdjustmentBlock.notTrainedRecently);
    }
    final DateTime? adjusted = muscle.lastAdjustedAt;
    if (adjusted != null &&
        now.difference(adjusted) < FatigueConstants.adjustmentCooldown) {
      return AdjustmentOption.blocked(
        AdjustmentBlock.usedRecently,
        nextAllowedAt: adjusted.add(FatigueConstants.adjustmentCooldown),
      );
    }
    final int maxAdd = math.min(
      FatigueConstants.maxAddPoints,
      (100 - muscle.slowPercent).floor(),
    );
    final int maxRemove = math.min(
      FatigueConstants.maxRemovePoints,
      muscle.slowPercent.ceil(),
    );
    if (maxAdd <= 0 && maxRemove <= 0) {
      return const AdjustmentOption.blocked(AdjustmentBlock.nothingToChange);
    }
    return AdjustmentOption.allowed(maxRemove: maxRemove, maxAdd: maxAdd);
  }
}
```

- [ ] **Step 4: Run to verify it passes**

Run: `flutter test test/domain/fatigue/`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
dart format lib test && flutter analyze --no-fatal-infos lib/domain/fatigue test/domain/fatigue
git add lib/domain/fatigue/adjustment_rules.dart test/domain/fatigue/adjustment_rules_test.dart
git commit -m "feat(fatigue): manual adjustment rules"
```

---

### Task 7: Server table for adjustments

**Files:**
- Create: `fitness_tracker/supabase/migrations/20261225000000_fatigue_adjustments.sql`
- Modify: `fitness_tracker/supabase/schema.sql` (append the same block)

**Interfaces:**
- Produces: table `public.fatigue_adjustments(id uuid, user_id uuid,
  muscle text, delta_points smallint, created_at timestamptz)`; owner-only
  select/insert; trigger `trg_fatigue_adjustment_rules`.

- [ ] **Step 1: Write the migration**

```sql
-- Migration: fatigue adjustments (game step 3a)
--
-- A player's manual changes to one muscle's fatigue: −10 to +20 points,
-- at most once every 7 days per muscle. The server stamps the time so an
-- adjustment can't be backdated; rows can't be changed or deleted, so a
-- later competition can trust them.

create table if not exists public.fatigue_adjustments (
  id           uuid        primary key default gen_random_uuid(),
  user_id      uuid        not null references auth.users(id) on delete cascade,
  muscle       text        not null check (muscle in (
                 'shoulders', 'rear-delts', 'upper-traps', 'lower-traps',
                 'chest', 'lats', 'biceps', 'triceps', 'forearms', 'abs',
                 'obliques', 'lovehandles', 'lower-back', 'glutes',
                 'hipadductors', 'quads', 'hamstrings', 'calves')),
  delta_points smallint    not null
                 check (delta_points between -10 and 20 and delta_points <> 0),
  created_at   timestamptz not null default now()
);

create index if not exists idx_fatigue_adjustments_user_muscle_created
  on public.fatigue_adjustments (user_id, muscle, created_at desc);

-- Server time, and once every 7 days per muscle. The lock makes two
-- adjustments sent at the same moment take turns.
create or replace function public.fatigue_adjustment_rules()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.created_at := now();
  perform pg_advisory_xact_lock(hashtext(new.user_id::text || ':' || new.muscle));
  if exists (
    select 1 from public.fatigue_adjustments a
    where a.user_id = new.user_id
      and a.muscle = new.muscle
      and a.created_at > now() - interval '7 days'
  ) then
    raise exception 'fatigue for % was already adjusted in the last 7 days',
      new.muscle using errcode = 'P0001';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_fatigue_adjustment_rules
  on public.fatigue_adjustments;
create trigger trg_fatigue_adjustment_rules
  before insert on public.fatigue_adjustments
  for each row execute function public.fatigue_adjustment_rules();

alter table public.fatigue_adjustments enable row level security;

drop policy if exists "fatigue_adjustments: owner select"
  on public.fatigue_adjustments;
create policy "fatigue_adjustments: owner select"
  on public.fatigue_adjustments for select
  to authenticated
  using (user_id = auth.uid());

drop policy if exists "fatigue_adjustments: owner insert"
  on public.fatigue_adjustments;
create policy "fatigue_adjustments: owner insert"
  on public.fatigue_adjustments for insert
  to authenticated
  with check (user_id = auth.uid());
```

Append the same statements (from `create table` on, with a
`-- fatigue_adjustments` section header like the Career block) to the end
of `supabase/schema.sql`.

- [ ] **Step 2: Test it on a copy of the live schema**

Uses the 2026-12-20 recipe (memory `liftleaguelegends-dev-setup`):

```bash
S=/tmp/claude-1000/fatigue-sql && mkdir -p $S
git show 44de450:fitness_tracker/supabase/schema.sql > $S/schema_aug.sql
cp supabase/schema.sql supabase/migrations/*.sql $S/
# standins.sql: roles anon/authenticated/service_role, auth.users,
# auth.uid() from request.jwt.claim.sub, storage.buckets/objects/foldername,
# grants (as on 2026-12-20).
docker run -d --rm --name fatiguetest -e POSTGRES_PASSWORD=pw -v $S:/sql postgres:16-alpine
```

Load `standins.sql` + `schema_aug.sql`, drop the voice tables, run
`20261219000000_career_basics.sql` and `20261225000000_fatigue_adjustments.sql`
twice each (must succeed both times). Then, as `authenticated` with
`request.jwt.claim.sub` = user A, check and record:

1. insert (A, chest, −10) → `INSERT 0 1`, `created_at` ≈ now() even when
   the insert sends `created_at = now() - interval '30 days'`;
2. second insert (A, chest, 5) → error "already adjusted";
3. insert (A, biceps, 20) → ok; (A, quads, 25), (A, quads, 0),
   (A, neck, 5) → check errors;
4. insert with `user_id` = B → RLS error;
5. as B: `select count(*)` → 0; `update … set delta_points = 1` → `UPDATE 0`;
   `delete` → `DELETE 0`;
6. a fresh database from the current `schema.sql` alone has the table.

Expected: every line as stated. Stop the container afterwards
(`docker rm -f fatiguetest`).

- [ ] **Step 3: Commit**

```bash
git add supabase/migrations/20261225000000_fatigue_adjustments.sql supabase/schema.sql
git commit -m "feat(fatigue): server table for manual fatigue adjustments"
```

---

### Task 8: Adjustments on the phone and the server

**Files:**
- Create: `lib/domain/repositories/fatigue_adjustment_repository.dart`
- Create: `lib/data/dtos/supabase/supabase_fatigue_adjustment_dto.dart`
- Create: `lib/data/datasources/remote/fatigue_adjustment_remote_datasource.dart`
- Create: `lib/data/datasources/remote/supabase_fatigue_adjustment_remote_datasource.dart`
- Create: `lib/data/datasources/remote/noop_fatigue_adjustment_remote_datasource.dart`
- Create: `lib/data/repositories/fatigue_adjustment_repository_impl.dart`
- Modify: `lib/core/constants/app_metadata_keys.dart` (add key)
- Modify: `lib/data/repositories/app_session_repository_impl.dart:177` (delete it on sign-out)
- Test: `test/data/datasources/remote/supabase_fatigue_adjustment_remote_datasource_test.dart`
- Test: `test/data/repositories/fatigue_adjustment_repository_impl_test.dart`
- Modify test: `test/data/repositories/app_session_repository_impl_test.dart` (next to line 342)

**Interfaces:**
- Consumes: `FatigueAdjustment` (Task 4).
- Produces:

```dart
abstract class FatigueAdjustmentRepository {
  /// The phone copy for [userId]; empty when there is none or it belongs
  /// to someone else. Never touches the network.
  Future<Either<Failure, List<FatigueAdjustment>>> getCached(String userId);

  /// The last 180 days from the server, kept on the phone.
  Future<Either<Failure, List<FatigueAdjustment>>> fetch(String userId);

  /// Saves one adjustment (needs a connection) and keeps it on the phone.
  Future<Either<Failure, FatigueAdjustment>> add(
    String userId, {
    required String muscle,
    required int deltaPoints,
  });
}
```

`AppMetadataKeys.cachedFatigueAdjustments = 'session.fatigue_adjustments'`.

- [ ] **Step 1: Write the failing tests**

Remote datasource test (pattern: `supabase_body_weight_remote_datasource_test.dart`):

```dart
import 'package:fitness_tracker/data/datasources/remote/supabase_fatigue_adjustment_remote_datasource.dart';
import 'package:fitness_tracker/domain/entities/fatigue_adjustment.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_supabase_server.dart';

void main() {
  late FakeSupabaseServer server;
  late SupabaseFatigueAdjustmentRemoteDataSource sut;

  final Map<String, dynamic> row = <String, dynamic>{
    'id': 'a-1',
    'user_id': 'user-1',
    'muscle': 'chest',
    'delta_points': -10,
    'created_at': '2026-12-20T10:00:00+00:00',
  };

  setUp(() async {
    server = await FakeSupabaseServer.start();
    sut = SupabaseFatigueAdjustmentRemoteDataSource(
      clientProvider: server.clientProvider,
    );
  });

  tearDown(() => server.close());

  test('fetchSince asks for the user\'s rows since a time, oldest first',
      () async {
    server.respond = (_) => <dynamic>[row];

    final List<FatigueAdjustment> list = await sut.fetchSince(
      'user-1',
      DateTime.utc(2026, 6, 23),
    );

    final FakeSupabaseRequest request = server.requests.single;
    expect(request.method, 'GET');
    expect(request.uri.path, '/rest/v1/fatigue_adjustments');
    expect(request.uri.queryParameters['user_id'], 'eq.user-1');
    expect(request.uri.queryParameters['created_at'],
        'gte.2026-06-23T00:00:00.000Z');
    expect(request.uri.queryParameters['order'], 'created_at.asc');
    expect(list.single, FatigueAdjustment(
      id: 'a-1',
      muscle: 'chest',
      deltaPoints: -10,
      createdAt: DateTime.utc(2026, 12, 20, 10),
    ));
  });

  test('insert sends muscle and points only; the server sets the time',
      () async {
    server.respond = (_) => row;

    final FatigueAdjustment saved =
        await sut.insert('user-1', muscle: 'chest', deltaPoints: -10);

    final FakeSupabaseRequest request = server.requests.single;
    expect(request.method, 'POST');
    expect(request.uri.path, '/rest/v1/fatigue_adjustments');
    expect(request.json, <String, dynamic>{
      'user_id': 'user-1',
      'muscle': 'chest',
      'delta_points': -10,
    });
    expect(saved.createdAt, DateTime.utc(2026, 12, 20, 10));
  });
}
```

Repository test (pattern: `body_weight_repository_impl_test.dart`):

```dart
import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/constants/app_metadata_keys.dart';
import 'package:fitness_tracker/core/errors/failures.dart';
import 'package:fitness_tracker/data/datasources/local/app_metadata_local_datasource.dart';
import 'package:fitness_tracker/data/datasources/remote/fatigue_adjustment_remote_datasource.dart';
import 'package:fitness_tracker/data/repositories/fatigue_adjustment_repository_impl.dart';
import 'package:fitness_tracker/domain/entities/fatigue_adjustment.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../integration/support/fake_clock.dart';

class _MockRemote extends Mock implements FatigueAdjustmentRemoteDataSource {}

class _MockLocal extends Mock implements AppMetadataLocalDataSource {}

void main() {
  late _MockRemote remote;
  late _MockLocal local;
  late FatigueAdjustmentRepositoryImpl sut;
  final DateTime now = DateTime.utc(2026, 12, 20, 12);

  FatigueAdjustment adj(String id, DateTime at) => FatigueAdjustment(
    id: id, muscle: 'chest', deltaPoints: 5, createdAt: at);

  Map<String, dynamic> copy(String userId, List<FatigueAdjustment> items) =>
      <String, dynamic>{
        'user_id': userId,
        'items': <Map<String, dynamic>>[
          for (final FatigueAdjustment a in items)
            <String, dynamic>{
              'id': a.id,
              'user_id': userId,
              'muscle': a.muscle,
              'delta_points': a.deltaPoints,
              'created_at': a.createdAt.toUtc().toIso8601String(),
            },
        ],
      };

  setUpAll(() {
    registerFallbackValue(DateTime(2026));
    registerFallbackValue(<String, dynamic>{});
  });

  setUp(() {
    remote = _MockRemote();
    local = _MockLocal();
    sut = FatigueAdjustmentRepositoryImpl(
      remoteDataSource: remote,
      localDataSource: local,
      clock: FakeClock(now),
    );
    when(() => local.readString(AppMetadataKeys.currentAuthenticatedUserId))
        .thenAnswer((_) async => 'user-1');
    when(() => local.writeJsonObject(any(), any())).thenAnswer((_) async {});
  });

  test('getCached reads the copy for this user only', () async {
    when(() => local.readJsonObject(AppMetadataKeys.cachedFatigueAdjustments))
        .thenAnswer((_) async => copy('user-1', <FatigueAdjustment>[
              adj('a', now.subtract(const Duration(days: 1))),
            ]));
    expect((await sut.getCached('user-1')).getOrElse(() => []).single.id, 'a');
    expect((await sut.getCached('user-2')).getOrElse(() => [adj('x', now)]),
        isEmpty);
  });

  test('fetch reads the last 180 days and keeps them on the phone', () async {
    final List<FatigueAdjustment> server = <FatigueAdjustment>[
      adj('a', now.subtract(const Duration(days: 2))),
    ];
    when(() => remote.fetchSince('user-1', any()))
        .thenAnswer((_) async => server);

    final Either<Failure, List<FatigueAdjustment>> result =
        await sut.fetch('user-1');

    expect(result.getOrElse(() => []), server);
    verify(() => remote.fetchSince(
        'user-1', now.subtract(const Duration(days: 180)))).called(1);
    verify(() => local.writeJsonObject(
        AppMetadataKeys.cachedFatigueAdjustments, copy('user-1', server)))
        .called(1);
  });

  test('fetch after sign-out does not write the copy back', () async {
    when(() => local.readString(AppMetadataKeys.currentAuthenticatedUserId))
        .thenAnswer((_) async => null);
    when(() => remote.fetchSince('user-1', any()))
        .thenAnswer((_) async => <FatigueAdjustment>[]);
    await sut.fetch('user-1');
    verifyNever(() => local.writeJsonObject(any(), any()));
  });

  test('add saves, appends to the copy and drops entries past 180 days',
      () async {
    final FatigueAdjustment old =
        adj('old', now.subtract(const Duration(days: 181)));
    final FatigueAdjustment recent =
        adj('recent', now.subtract(const Duration(days: 9)));
    final FatigueAdjustment saved = adj('new', now);
    when(() => local.readJsonObject(AppMetadataKeys.cachedFatigueAdjustments))
        .thenAnswer((_) async => copy('user-1', <FatigueAdjustment>[old, recent]));
    when(() => remote.insert('user-1', muscle: 'chest', deltaPoints: 5))
        .thenAnswer((_) async => saved);

    final result =
        await sut.add('user-1', muscle: 'chest', deltaPoints: 5);

    expect(result.getOrElse(() => adj('x', now)), saved);
    verify(() => local.writeJsonObject(
        AppMetadataKeys.cachedFatigueAdjustments,
        copy('user-1', <FatigueAdjustment>[recent, saved]))).called(1);
  });

  test('add returns the failure when the server refuses', () async {
    when(() => local.readJsonObject(any())).thenAnswer((_) async => null);
    when(() => remote.insert('user-1', muscle: 'chest', deltaPoints: 5))
        .thenThrow(Exception('offline'));
    expect((await sut.add('user-1', muscle: 'chest', deltaPoints: 5)).isLeft(),
        isTrue);
    verifyNever(() => local.writeJsonObject(any(), any()));
  });
}
```

In `app_session_repository_impl_test.dart`, in the `clearSession` test
that verifies `localDataSource.delete(AppMetadataKeys.cachedBodyWeight)`,
add right after it:

```dart
      verify(
        () => localDataSource.delete(AppMetadataKeys.cachedFatigueAdjustments),
      ).called(1);
```

- [ ] **Step 2: Run to verify they fail**

Run: `flutter test test/data/datasources/remote/supabase_fatigue_adjustment_remote_datasource_test.dart test/data/repositories/fatigue_adjustment_repository_impl_test.dart test/data/repositories/app_session_repository_impl_test.dart`
Expected: FAIL — files and key missing.

- [ ] **Step 3: Implement**

`app_metadata_keys.dart`, after `cachedBodyWeight`:

```dart
  /// The signed-in user's manual fatigue adjustments from the last 180
  /// days, as last read from or saved to the server. Lets the figure apply
  /// them offline. Deleted on sign-out.
  static const String cachedFatigueAdjustments = 'session.fatigue_adjustments';
```

`app_session_repository_impl.dart` `clearSession`, after the
`cachedBodyWeight` delete:

```dart
      await localDataSource.delete(AppMetadataKeys.cachedFatigueAdjustments);
```

The repository interface — as in **Interfaces** above, in
`lib/domain/repositories/fatigue_adjustment_repository.dart` with imports
`package:dartz/dartz.dart`, `../../core/errors/failures.dart`,
`../entities/fatigue_adjustment.dart`.

`supabase_fatigue_adjustment_dto.dart`:

```dart
import '../../../domain/entities/fatigue_adjustment.dart';

class SupabaseFatigueAdjustmentDto {
  const SupabaseFatigueAdjustmentDto({
    required this.id,
    required this.userId,
    required this.muscle,
    required this.deltaPoints,
    required this.createdAt,
  });

  factory SupabaseFatigueAdjustmentDto.fromMap(Map<String, dynamic> map) {
    return SupabaseFatigueAdjustmentDto(
      id: map['id'] as String,
      userId: map['user_id'] as String,
      muscle: map['muscle'] as String,
      deltaPoints: (map['delta_points'] as num).toInt(),
      createdAt: DateTime.parse(map['created_at'] as String).toUtc(),
    );
  }

  factory SupabaseFatigueAdjustmentDto.fromEntity(
    String userId,
    FatigueAdjustment adjustment,
  ) => SupabaseFatigueAdjustmentDto(
    id: adjustment.id,
    userId: userId,
    muscle: adjustment.muscle,
    deltaPoints: adjustment.deltaPoints,
    createdAt: adjustment.createdAt.toUtc(),
  );

  final String id;
  final String userId;
  final String muscle;
  final int deltaPoints;
  final DateTime createdAt;

  Map<String, dynamic> toMap() => <String, dynamic>{
    'id': id,
    'user_id': userId,
    'muscle': muscle,
    'delta_points': deltaPoints,
    'created_at': createdAt.toUtc().toIso8601String(),
  };

  FatigueAdjustment toEntity() => FatigueAdjustment(
    id: id,
    muscle: muscle,
    deltaPoints: deltaPoints,
    createdAt: createdAt,
  );
}
```

`fatigue_adjustment_remote_datasource.dart`:

```dart
import '../../../domain/entities/fatigue_adjustment.dart';

abstract class FatigueAdjustmentRemoteDataSource {
  bool get isConfigured;

  /// The user's adjustments made at or after [since], oldest first.
  Future<List<FatigueAdjustment>> fetchSince(String userId, DateTime since);

  /// Inserts one adjustment; the server sets its time.
  Future<FatigueAdjustment> insert(
    String userId, {
    required String muscle,
    required int deltaPoints,
  });
}
```

`supabase_fatigue_adjustment_remote_datasource.dart`:

```dart
import '../../../core/errors/sync_exceptions.dart';
import '../../../domain/entities/fatigue_adjustment.dart';
import '../../dtos/supabase/supabase_fatigue_adjustment_dto.dart';
import 'fatigue_adjustment_remote_datasource.dart';
import 'remote_datasource_guard.dart';
import 'supabase_client_provider.dart';

class SupabaseFatigueAdjustmentRemoteDataSource
    implements FatigueAdjustmentRemoteDataSource {
  static const String _tableName = 'fatigue_adjustments';

  const SupabaseFatigueAdjustmentRemoteDataSource({
    required this.clientProvider,
  });

  final SupabaseClientProvider clientProvider;

  @override
  bool get isConfigured => clientProvider.isConfigured;

  @override
  Future<List<FatigueAdjustment>> fetchSince(String userId, DateTime since) {
    return RemoteDatasourceGuard.run(() async {
      if (!isConfigured) return const <FatigueAdjustment>[];
      final dynamic data = await clientProvider.client
          .from(_tableName)
          .select()
          .eq('user_id', userId)
          .gte('created_at', since.toUtc().toIso8601String())
          .order('created_at', ascending: true);
      return <FatigueAdjustment>[
        for (final dynamic row in data as List<dynamic>)
          SupabaseFatigueAdjustmentDto.fromMap(
            Map<String, dynamic>.from(row as Map),
          ).toEntity(),
      ];
    });
  }

  @override
  Future<FatigueAdjustment> insert(
    String userId, {
    required String muscle,
    required int deltaPoints,
  }) {
    return RemoteDatasourceGuard.run(() async {
      if (!isConfigured) {
        throw RemoteSyncException(
          'Supabase is not configured; cannot insert fatigue_adjustments',
        );
      }
      final dynamic data = await clientProvider.client
          .from(_tableName)
          .insert(<String, dynamic>{
            'user_id': userId,
            'muscle': muscle,
            'delta_points': deltaPoints,
          })
          .select()
          .single();
      return SupabaseFatigueAdjustmentDto.fromMap(
        Map<String, dynamic>.from(data as Map),
      ).toEntity();
    });
  }
}
```

`noop_fatigue_adjustment_remote_datasource.dart`:

```dart
import '../../../domain/entities/fatigue_adjustment.dart';
import 'fatigue_adjustment_remote_datasource.dart';

class NoopFatigueAdjustmentRemoteDataSource
    implements FatigueAdjustmentRemoteDataSource {
  const NoopFatigueAdjustmentRemoteDataSource();

  @override
  bool get isConfigured => false;

  @override
  Future<List<FatigueAdjustment>> fetchSince(
    String userId,
    DateTime since,
  ) async => const <FatigueAdjustment>[];

  @override
  Future<FatigueAdjustment> insert(
    String userId, {
    required String muscle,
    required int deltaPoints,
  }) {
    throw UnsupportedError(
      'NoopFatigueAdjustmentRemoteDataSource does not support insert.',
    );
  }
}
```

`fatigue_adjustment_repository_impl.dart`:

```dart
import 'package:dartz/dartz.dart';

import '../../core/constants/app_metadata_keys.dart';
import '../../core/errors/failures.dart';
import '../../core/errors/repository_guard.dart';
import '../../core/logging/app_logger.dart';
import '../../core/time/clock.dart';
import '../../core/time/system_clock.dart';
import '../../domain/entities/fatigue_adjustment.dart';
import '../../domain/fatigue/fatigue_constants.dart';
import '../../domain/repositories/fatigue_adjustment_repository.dart';
import '../datasources/local/app_metadata_local_datasource.dart';
import '../datasources/remote/fatigue_adjustment_remote_datasource.dart';
import '../dtos/supabase/supabase_fatigue_adjustment_dto.dart';

class FatigueAdjustmentRepositoryImpl implements FatigueAdjustmentRepository {
  FatigueAdjustmentRepositoryImpl({
    required this.remoteDataSource,
    required this.localDataSource,
    Clock clock = const SystemClock(),
  }) : _clock = clock;

  final FatigueAdjustmentRemoteDataSource remoteDataSource;

  /// Holds the phone copy ([AppMetadataKeys.cachedFatigueAdjustments]).
  final AppMetadataLocalDataSource localDataSource;
  final Clock _clock;

  /// Server calls run one after another: a slow refresh answered after an
  /// add would otherwise put the old list back on the phone.
  Future<void> _lastCall = Future<void>.value();

  Future<T> _inTurn<T>(Future<T> Function() call) {
    final Future<T> result = _lastCall.then((_) => call());
    _lastCall = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  @override
  Future<Either<Failure, List<FatigueAdjustment>>> getCached(String userId) {
    return RepositoryGuard.run(() => _readCopy(userId));
  }

  @override
  Future<Either<Failure, List<FatigueAdjustment>>> fetch(String userId) {
    return _inTurn(
      () => RepositoryGuard.run(() async {
        final List<FatigueAdjustment> list = await remoteDataSource.fetchSince(
          userId,
          _clock.now().subtract(FatigueConstants.replayWindow),
        );
        await _keepOnPhone(userId, list);
        return list;
      }),
    );
  }

  @override
  Future<Either<Failure, FatigueAdjustment>> add(
    String userId, {
    required String muscle,
    required int deltaPoints,
  }) {
    return _inTurn(
      () => RepositoryGuard.run(() async {
        final FatigueAdjustment saved = await remoteDataSource.insert(
          userId,
          muscle: muscle,
          deltaPoints: deltaPoints,
        );
        final List<FatigueAdjustment> kept = await _readCopy(userId);
        await _keepOnPhone(userId, <FatigueAdjustment>[...kept, saved]);
        return saved;
      }),
    );
  }

  Future<List<FatigueAdjustment>> _readCopy(String userId) async {
    final Map<String, dynamic>? json = await localDataSource.readJsonObject(
      AppMetadataKeys.cachedFatigueAdjustments,
    );
    if (json == null || json['user_id'] != userId) {
      return const <FatigueAdjustment>[];
    }
    return <FatigueAdjustment>[
      for (final dynamic item in json['items'] as List<dynamic>)
        SupabaseFatigueAdjustmentDto.fromMap(
          Map<String, dynamic>.from(item as Map),
        ).toEntity(),
    ];
  }

  /// Writes the copy (last 180 days) while [userId] is still signed in; a
  /// failed write is logged and ignored — the server call succeeded.
  Future<void> _keepOnPhone(
    String userId,
    List<FatigueAdjustment> list,
  ) async {
    try {
      final String? signedIn = await localDataSource.readString(
        AppMetadataKeys.currentAuthenticatedUserId,
      );
      if (signedIn != userId) return;
      final DateTime from = _clock.now().subtract(
        FatigueConstants.replayWindow,
      );
      await localDataSource.writeJsonObject(
        AppMetadataKeys.cachedFatigueAdjustments,
        <String, dynamic>{
          'user_id': userId,
          'items': <Map<String, dynamic>>[
            for (final FatigueAdjustment a in list)
              if (!a.createdAt.isBefore(from))
                SupabaseFatigueAdjustmentDto.fromEntity(userId, a).toMap(),
          ],
        },
      );
    } on Exception catch (error) {
      AppLogger.warning(
        'Could not keep fatigue adjustments on the phone: $error',
        category: 'fatigue',
      );
    }
  }
}
```

- [ ] **Step 4: Run to verify they pass**

Run: same command as Step 2.
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
dart format lib test && flutter analyze --no-fatal-infos && dart run tool/check_conventions.dart
git add lib/core/constants/app_metadata_keys.dart lib/data lib/domain/repositories/fatigue_adjustment_repository.dart test/data
git commit -m "feat(fatigue): adjustments on the server with a phone copy"
```

---

### Task 9: GetMuscleFatigue and wiring

**Files:**
- Create: `lib/domain/usecases/fatigue/get_muscle_fatigue.dart`
- Create: `lib/injection/modules/register_fatigue_module.dart`
- Create: `lib/core/sync/hooks/fatigue_adjustment_refresh_hook.dart`
- Modify: `lib/injection/injection_container.dart` (call the module after
  `registerMuscleStimulusModule(sl)`; add the hook after
  `MuscleStimulusRebuildHook` in the hook list)
- Test: `test/domain/usecases/fatigue/get_muscle_fatigue_test.dart`
- Test: `test/integration/fatigue_figure_test.dart`
- Test: `test/core/sync/hooks/fatigue_adjustment_refresh_hook_test.dart`

**Interfaces:**
- Consumes: `FatigueEngine.run`, `TrainingDay.performedAt`,
  `StretchExercises.musclesFor`, `FatigueAdjustmentRepository`.
- Produces: `GetMuscleFatigue({required WorkoutSetRepository workoutSetRepository, required ExerciseRepository exerciseRepository, required MuscleFactorRepository muscleFactorRepository, required FatigueAdjustmentRepository adjustmentRepository, required AppSessionRepository appSessionRepository, Clock clock = const SystemClock()})`
  with `Future<Either<Failure, FatigueReport>> call()`;
  `FatigueAdjustmentRefreshHook({required FatigueAdjustmentRepository repository})`.

- [ ] **Step 1: Write the failing tests**

`get_muscle_fatigue_test.dart` — mocks for the five repositories:

```dart
import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/errors/failures.dart';
import 'package:fitness_tracker/domain/entities/app_session.dart';
import 'package:fitness_tracker/domain/entities/app_user.dart';
import 'package:fitness_tracker/domain/entities/exercise.dart';
import 'package:fitness_tracker/domain/entities/fatigue_adjustment.dart';
import 'package:fitness_tracker/domain/entities/muscle_factor.dart';
import 'package:fitness_tracker/domain/entities/workout_set.dart';
import 'package:fitness_tracker/domain/fatigue/muscle_fatigue.dart';
import 'package:fitness_tracker/domain/fatigue/recovery.dart';
import 'package:fitness_tracker/domain/repositories/app_session_repository.dart';
import 'package:fitness_tracker/domain/repositories/exercise_repository.dart';
import 'package:fitness_tracker/domain/repositories/fatigue_adjustment_repository.dart';
import 'package:fitness_tracker/domain/repositories/muscle_factor_repository.dart';
import 'package:fitness_tracker/domain/repositories/workout_set_repository.dart';
import 'package:fitness_tracker/domain/usecases/fatigue/get_muscle_fatigue.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../integration/support/fake_clock.dart';

class _Sets extends Mock implements WorkoutSetRepository {}
class _Exercises extends Mock implements ExerciseRepository {}
class _Factors extends Mock implements MuscleFactorRepository {}
class _Adjustments extends Mock implements FatigueAdjustmentRepository {}
class _Session extends Mock implements AppSessionRepository {}

void main() {
  late _Sets sets;
  late _Exercises exercises;
  late _Factors factors;
  late _Adjustments adjustments;
  late _Session session;
  final DateTime now = DateTime(2026, 12, 20, 13);

  WorkoutSet set(String exerciseId, DateTime date, {int intensity = 5}) =>
      WorkoutSet(id: '$exerciseId-$date', exerciseId: exerciseId, reps: 8,
          weight: 90, intensity: intensity, date: date, createdAt: date);

  Exercise exercise(String id, String name) => Exercise(
      id: id, name: name, muscleGroups: const <String>[],
      createdAt: DateTime(2026));

  GetMuscleFatigue build() => GetMuscleFatigue(
    workoutSetRepository: sets,
    exerciseRepository: exercises,
    muscleFactorRepository: factors,
    adjustmentRepository: adjustments,
    appSessionRepository: session,
    clock: FakeClock(now),
  );

  setUp(() {
    sets = _Sets();
    exercises = _Exercises();
    factors = _Factors();
    adjustments = _Adjustments();
    session = _Session();
    registerFallbackValue(DateTime(2026));
    when(() => session.getCurrentSession()).thenAnswer((_) async => Right(
      AppSession(
        user: const AppUser(id: 'u1', email: 'a@b.c'),
        requiresInitialCloudMigration: false,
        lastCloudSyncAt: null,
      ),
    ));
    when(() => adjustments.getCached('u1'))
        .thenAnswer((_) async => const Right(<FatigueAdjustment>[]));
    when(() => exercises.getAllExercises()).thenAnswer((_) async => Right(
        <Exercise>[exercise('bench', 'Bench Press'), exercise('rdl', 'Romanian Deadlift')]));
    when(() => factors.getAllFactors()).thenAnswer((_) async => const Right(
      <MuscleFactor>[
        MuscleFactor(id: 'f1', exerciseId: 'bench', muscleGroup: 'mid-chest', factor: 1.0),
        MuscleFactor(id: 'f2', exerciseId: 'bench', muscleGroup: 'upper-chest', factor: 0.4),
        MuscleFactor(id: 'f3', exerciseId: 'rdl', muscleGroup: 'hamstrings', factor: 1.0),
      ],
    ));
  });

  void stubSets(List<WorkoutSet> list) => when(
    () => sets.getSetsByDateRange(any(), any()),
  ).thenAnswer((_) async => Right(list));

  test('reads the last 270 days of sets', () async {
    stubSets(<WorkoutSet>[]);
    await build()();
    verify(() => sets.getSetsByDateRange(
      now.subtract(const Duration(days: 270)), now)).called(1);
  });

  test('folds legacy muscle keys onto canonical ones (largest share wins)',
      () async {
    stubSets(<WorkoutSet>[set('bench', DateTime(2026, 12, 20, 12))]);
    final MuscleFatigue chest =
        (await build()()).getOrElse(() => throw 'failed').muscles['chest']!;
    expect(chest.hoursUntilReady, closeTo(
        Recovery.hours(dose: 1.5, newToIt: true) - 1, 1e-6));
  });

  test('a set stored at midnight counts at noon of its day', () async {
    stubSets(<WorkoutSet>[set('bench', DateTime(2026, 12, 20))]);
    final MuscleFatigue chest =
        (await build()()).getOrElse(() => throw 'failed').muscles['chest']!;
    expect(chest.hoursUntilReady, closeTo(
        Recovery.hours(dose: 1.5, newToIt: true) - 1, 1e-6));
  });

  test('deep-stretch exercises come from the exercise name', () async {
    stubSets(<WorkoutSet>[set('rdl', DateTime(2026, 12, 20, 12))]);
    final MuscleFatigue hamstrings =
        (await build()()).getOrElse(() => throw 'failed').muscles['hamstrings']!;
    expect(hamstrings.hoursUntilReady, closeTo(
        Recovery.hours(dose: 1.5 * 1.3, newToIt: true) - 1, 1e-6));
  });

  test('applies the phone copy of adjustments', () async {
    stubSets(<WorkoutSet>[set('bench', DateTime(2026, 12, 20, 12))]);
    final double before = (await build()())
        .getOrElse(() => throw 'failed').muscles['chest']!.slowPercent;
    when(() => adjustments.getCached('u1')).thenAnswer((_) async => Right(
      <FatigueAdjustment>[FatigueAdjustment(id: 'a', muscle: 'chest',
          deltaPoints: 10, createdAt: DateTime(2026, 12, 20, 12, 30))],
    ));
    final double after = (await build()())
        .getOrElse(() => throw 'failed').muscles['chest']!.slowPercent;
    expect(after, greaterThan(before));
  });

  test('no session: no adjustments read, still a report', () async {
    when(() => session.getCurrentSession()).thenAnswer(
        (_) async => const Left(SessionLookupFailure()));
    stubSets(<WorkoutSet>[]);
    expect((await build()()).isRight(), isTrue);
    verifyNever(() => adjustments.getCached(any()));
  });

  test('a failed set read is reported', () async {
    when(() => sets.getSetsByDateRange(any(), any()))
        .thenAnswer((_) async => const Left(DatabaseFailure('db')));
    expect((await build()()).isLeft(), isTrue);
  });
}
```

`test/integration/fatigue_figure_test.dart` — the real local path (real
datasources and repositories over the in-memory database; the remote
datasources and sync coordinators are mocks that local reads never call):

```dart
import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/session/current_user_id_resolver.dart';
import 'package:fitness_tracker/data/datasources/local/exercise_local_datasource.dart';
import 'package:fitness_tracker/data/datasources/local/muscle_factor_local_datasource.dart';
import 'package:fitness_tracker/data/datasources/local/workout_set_local_datasource_impl.dart';
import 'package:fitness_tracker/data/datasources/remote/exercise_remote_datasource.dart';
import 'package:fitness_tracker/data/datasources/remote/workout_set_remote_datasource.dart';
import 'package:fitness_tracker/data/models/exercise_model.dart';
import 'package:fitness_tracker/data/models/muscle_factor_model.dart';
import 'package:fitness_tracker/data/repositories/exercise_repository_impl.dart';
import 'package:fitness_tracker/data/repositories/muscle_factor_repository_impl.dart';
import 'package:fitness_tracker/data/repositories/workout_set_repository_impl.dart';
import 'package:fitness_tracker/data/sync/exercise_sync_coordinator.dart';
import 'package:fitness_tracker/data/sync/workout_set_sync_coordinator.dart';
import 'package:fitness_tracker/domain/entities/app_session.dart';
import 'package:fitness_tracker/domain/entities/app_user.dart';
import 'package:fitness_tracker/domain/entities/fatigue_adjustment.dart';
import 'package:fitness_tracker/domain/entities/muscle_visual_data.dart';
import 'package:fitness_tracker/domain/entities/time_period.dart';
import 'package:fitness_tracker/domain/entities/workout_set.dart';
import 'package:fitness_tracker/domain/muscle_visual/muscle_visual_contract.dart';
import 'package:fitness_tracker/domain/repositories/app_session_repository.dart';
import 'package:fitness_tracker/domain/repositories/fatigue_adjustment_repository.dart';
import 'package:fitness_tracker/domain/repositories/muscle_stimulus_repository.dart';
import 'package:fitness_tracker/domain/usecases/fatigue/get_muscle_fatigue.dart';
import 'package:fitness_tracker/domain/usecases/muscle_stimulus/get_muscle_visual_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'support/fake_clock.dart';
import 'support/in_memory_db_harness.dart';

class _Resolver extends Mock implements CurrentUserIdResolver {}

class _SetRemote extends Mock implements WorkoutSetRemoteDataSource {}

class _SetSync extends Mock implements WorkoutSetSyncCoordinator {}

class _ExerciseRemote extends Mock implements ExerciseRemoteDataSource {}

class _ExerciseSync extends Mock implements ExerciseSyncCoordinator {}

class _Session extends Mock implements AppSessionRepository {}

class _Adjustments extends Mock implements FatigueAdjustmentRepository {}

class _Stimulus extends Mock implements MuscleStimulusRepository {}

void main() {
  late InMemoryDbHarness db;
  late GetMuscleFatigue getFatigue;
  late GetMuscleVisualData visual;
  final DateTime now = DateTime(2026, 12, 21, 15);

  setUp(() async {
    db = await InMemoryDbHarness.open();
    final _Resolver resolver = _Resolver();
    when(() => resolver.resolve()).thenAnswer((_) async => 'u1');
    final WorkoutSetLocalDataSourceImpl setsLocal =
        WorkoutSetLocalDataSourceImpl(
          databaseHelper: db.helper,
          currentUserIdResolver: resolver,
        );
    final ExerciseLocalDataSourceImpl exercisesLocal =
        ExerciseLocalDataSourceImpl(
          databaseHelper: db.helper,
          currentUserIdResolver: resolver,
        );
    final MuscleFactorLocalDataSource factorsLocal =
        MuscleFactorLocalDataSource(databaseHelper: db.helper);

    await exercisesLocal.insertExercise(
      ExerciseModel(
        id: 'bench',
        ownerUserId: 'u1',
        name: 'Bench Press',
        muscleGroups: const <String>['chest'],
        createdAt: DateTime(2026),
      ),
    );
    await factorsLocal.addFactor(
      const MuscleFactorModel(
        id: 'f1',
        exerciseId: 'bench',
        muscleGroup: 'chest',
        factor: 1.0,
      ),
    );
    final DateTime at = DateTime(2026, 12, 20, 12);
    await setsLocal.addSet(
      WorkoutSet(
        id: 's1',
        ownerUserId: 'u1',
        exerciseId: 'bench',
        reps: 8,
        weight: 90,
        intensity: 5,
        date: at,
        createdAt: at,
      ),
    );

    final _Session session = _Session();
    when(() => session.getCurrentSession()).thenAnswer(
      (_) async => Right(
        AppSession(
          user: const AppUser(id: 'u1', email: 'a@b.c'),
          requiresInitialCloudMigration: false,
          lastCloudSyncAt: null,
        ),
      ),
    );
    final _Adjustments adjustments = _Adjustments();
    when(
      () => adjustments.getCached('u1'),
    ).thenAnswer((_) async => const Right(<FatigueAdjustment>[]));

    getFatigue = GetMuscleFatigue(
      workoutSetRepository: WorkoutSetRepositoryImpl(
        localDataSource: setsLocal,
        remoteDataSource: _SetRemote(),
        syncCoordinator: _SetSync(),
      ),
      exerciseRepository: ExerciseRepositoryImpl(
        localDataSource: exercisesLocal,
        remoteDataSource: _ExerciseRemote(),
        syncCoordinator: _ExerciseSync(),
      ),
      muscleFactorRepository: MuscleFactorRepositoryImpl(
        localDataSource: factorsLocal,
      ),
      adjustmentRepository: adjustments,
      appSessionRepository: session,
      clock: FakeClock(now),
    );
    visual = GetMuscleVisualData(
      _Stimulus(),
      getMuscleFatigue: getFatigue,
      clock: FakeClock(now),
    );
  });

  tearDown(() => db.close());

  test('a chest between 5% and 20% shows coloured on the figure, not '
      'grey', () async {
    // One Max 90 × 8, the first chest set: new to it, 31 h of repair.
    // 27 h later about 4 h are left — roughly 8%, so not ready.
    final double shown = (await getFatigue())
        .getOrElse(() => throw StateError('no report'))
        .muscles['chest']!
        .shownPercent;
    expect(shown, inInclusiveRange(5.5, 20));

    final Map<String, MuscleVisualData> figure = (await visual(
      TimePeriod.week,
    )).getOrElse(() => throw StateError('no figure'));
    expect(figure['chest']!.hasTrained, isTrue);
    expect(figure['chest']!.bucket, MuscleVisualBucket.light);
  });
}
```

This test needs Task 10 (the `getMuscleFatigue` parameter and the 5%
grey line) to compile and pass; write it now, run it at the end of
Task 10.

`fatigue_adjustment_refresh_hook_test.dart`:

```dart
import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/errors/failures.dart';
import 'package:fitness_tracker/core/sync/hooks/fatigue_adjustment_refresh_hook.dart';
import 'package:fitness_tracker/core/sync/post_sync_hook.dart';
import 'package:fitness_tracker/core/enums/sync_trigger.dart';
import 'package:fitness_tracker/domain/entities/fatigue_adjustment.dart';
import 'package:fitness_tracker/domain/repositories/fatigue_adjustment_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _Repo extends Mock implements FatigueAdjustmentRepository {}

void main() {
  test('refreshes the phone copy for the synced user, every sync', () async {
    final _Repo repo = _Repo();
    when(() => repo.fetch('u1'))
        .thenAnswer((_) async => const Right(<FatigueAdjustment>[]));
    final FatigueAdjustmentRefreshHook hook =
        FatigueAdjustmentRefreshHook(repository: repo);

    expect(hook.triggeringFeatures, isEmpty);
    await hook.run(const PostSyncContext(
      userId: 'u1',
      pulledFeatures: <String>{},
      trigger: SyncTrigger.appResume,
    ));
    verify(() => repo.fetch('u1')).called(1);
  });

  test('a failed refresh does not throw', () async {
    final _Repo repo = _Repo();
    when(() => repo.fetch('u1'))
        .thenAnswer((_) async => const Left(ServerFailure('down')));
    await FatigueAdjustmentRefreshHook(repository: repo).run(
      const PostSyncContext(userId: 'u1', pulledFeatures: <String>{},
          trigger: SyncTrigger.appResume),
    );
  });
}
```

- [ ] **Step 2: Run to verify they fail**

Run: `flutter test test/domain/usecases/fatigue test/core/sync/hooks/fatigue_adjustment_refresh_hook_test.dart`
Expected: FAIL — files not found.

- [ ] **Step 3: Implement**

`get_muscle_fatigue.dart`:

```dart
import 'dart:math' as math;

import 'package:dartz/dartz.dart';

import '../../../core/constants/legacy_muscle_group_map.dart';
import '../../../core/errors/failures.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/time/clock.dart';
import '../../../core/time/system_clock.dart';
import '../../entities/exercise.dart';
import '../../entities/fatigue_adjustment.dart';
import '../../entities/muscle_factor.dart';
import '../../entities/workout_set.dart';
import '../../fatigue/fatigue_constants.dart';
import '../../fatigue/fatigue_engine.dart';
import '../../fatigue/fatigue_set.dart';
import '../../fatigue/muscle_fatigue.dart';
import '../../fatigue/stretch_exercises.dart';
import '../../fatigue/training_day.dart';
import '../../repositories/app_session_repository.dart';
import '../../repositories/exercise_repository.dart';
import '../../repositories/fatigue_adjustment_repository.dart';
import '../../repositories/muscle_factor_repository.dart';
import '../../repositories/workout_set_repository.dart';

/// Every muscle's fatigue now, from the phone's last 270 days of sets and
/// the phone copy of the player's adjustments. Nothing derived is stored.
class GetMuscleFatigue {
  GetMuscleFatigue({
    required this.workoutSetRepository,
    required this.exerciseRepository,
    required this.muscleFactorRepository,
    required this.adjustmentRepository,
    required this.appSessionRepository,
    Clock clock = const SystemClock(),
  }) : _clock = clock;

  final WorkoutSetRepository workoutSetRepository;
  final ExerciseRepository exerciseRepository;
  final MuscleFactorRepository muscleFactorRepository;
  final FatigueAdjustmentRepository adjustmentRepository;
  final AppSessionRepository appSessionRepository;
  final Clock _clock;

  Future<Either<Failure, FatigueReport>> call() async {
    final DateTime now = _clock.now();

    final Either<Failure, List<WorkoutSet>> setsResult =
        await workoutSetRepository.getSetsByDateRange(
          now.subtract(FatigueConstants.readWindow),
          now,
        );
    if (setsResult.isLeft()) return Left(_failureOf(setsResult));
    final Either<Failure, List<Exercise>> exercisesResult =
        await exerciseRepository.getAllExercises();
    if (exercisesResult.isLeft()) return Left(_failureOf(exercisesResult));
    final Either<Failure, List<MuscleFactor>> factorsResult =
        await muscleFactorRepository.getAllFactors();
    if (factorsResult.isLeft()) return Left(_failureOf(factorsResult));

    final Map<String, String> names = <String, String>{
      for (final Exercise e in exercisesResult.getOrElse(() => <Exercise>[]))
        e.id: e.name,
    };
    final Map<String, Map<String, double>> shares =
        <String, Map<String, double>>{};
    for (final MuscleFactor f in factorsResult.getOrElse(
      () => <MuscleFactor>[],
    )) {
      final Map<String, double> byMuscle = shares.putIfAbsent(
        f.exerciseId,
        () => <String, double>{},
      );
      final String muscle = LegacyMuscleGroupMap.canonicalizeMuscleKey(
        f.muscleGroup,
      );
      byMuscle[muscle] = math.max(byMuscle[muscle] ?? 0.0, f.factor);
    }

    final List<FatigueSet> fatigueSets = <FatigueSet>[
      for (final WorkoutSet s in setsResult.getOrElse(() => <WorkoutSet>[]))
        if (shares[s.exerciseId]?.isNotEmpty ?? false)
          FatigueSet(
            exerciseId: s.exerciseId,
            performedAt: TrainingDay.performedAt(s.date),
            weight: s.weight,
            reps: s.reps,
            intensity: s.intensity,
            shares: shares[s.exerciseId]!,
            stretched: StretchExercises.musclesFor(names[s.exerciseId] ?? ''),
          ),
    ];

    return Right(
      FatigueEngine.run(
        sets: fatigueSets,
        adjustments: await _adjustments(),
        now: now,
      ),
    );
  }

  Future<List<FatigueAdjustment>> _adjustments() async {
    final String? userId = (await appSessionRepository.getCurrentSession())
        .fold((_) => null, (session) => session.user.id);
    if (userId == null) return const <FatigueAdjustment>[];
    return (await adjustmentRepository.getCached(userId)).fold((
      Failure failure,
    ) {
      AppLogger.warning(
        'Fatigue adjustments unreadable, shown without them: '
        '${failure.message}',
        category: 'fatigue',
      );
      return const <FatigueAdjustment>[];
    }, (List<FatigueAdjustment> list) => list);
  }

  static Failure _failureOf<T>(Either<Failure, T> result) =>
      result.swap().getOrElse(() => const UnexpectedFailure('unknown'));
}
```

`register_fatigue_module.dart`:

```dart
import 'package:get_it/get_it.dart';

import '../../core/sync/remote_sync_runtime_policy.dart';
import '../../data/datasources/remote/fatigue_adjustment_remote_datasource.dart';
import '../../data/datasources/remote/noop_fatigue_adjustment_remote_datasource.dart';
import '../../data/datasources/remote/supabase_fatigue_adjustment_remote_datasource.dart';
import '../../data/repositories/fatigue_adjustment_repository_impl.dart';
import '../../domain/repositories/fatigue_adjustment_repository.dart';
import '../../domain/usecases/fatigue/get_muscle_fatigue.dart';

/// The fatigue model: adjustments (server + phone copy) and the report the
/// Home figure reads. Needs the core, workout, exercise and muscle
/// stimulus modules first.
void registerFatigueModule(GetIt sl) {
  final bool remote = sl<RemoteSyncRuntimePolicy>().isRemoteSyncConfigured;

  sl.registerLazySingleton<FatigueAdjustmentRemoteDataSource>(
    () => remote
        ? SupabaseFatigueAdjustmentRemoteDataSource(clientProvider: sl())
        : const NoopFatigueAdjustmentRemoteDataSource(),
  );
  sl.registerLazySingleton<FatigueAdjustmentRepository>(
    () => FatigueAdjustmentRepositoryImpl(
      remoteDataSource: sl(),
      localDataSource: sl(),
      clock: sl(),
    ),
  );
  sl.registerLazySingleton<GetMuscleFatigue>(
    () => GetMuscleFatigue(
      workoutSetRepository: sl(),
      exerciseRepository: sl(),
      muscleFactorRepository: sl(),
      adjustmentRepository: sl(),
      appSessionRepository: sl(),
      clock: sl(),
    ),
  );
}
```

`fatigue_adjustment_refresh_hook.dart`:

```dart
import '../../../domain/repositories/fatigue_adjustment_repository.dart';
import '../../logging/app_logger.dart';
import '../post_sync_hook.dart';

/// Brings the phone copy of the player's fatigue adjustments up to date
/// after every sync, so one made on another phone shows on this figure.
class FatigueAdjustmentRefreshHook implements PostSyncHook {
  const FatigueAdjustmentRefreshHook({required this.repository});

  final FatigueAdjustmentRepository repository;

  @override
  String get name => 'fatigue_adjustment_refresh';

  @override
  Set<String> get triggeringFeatures => const <String>{};

  @override
  Future<void> run(PostSyncContext context) async {
    final result = await repository.fetch(context.userId);
    result.fold(
      (failure) => AppLogger.warning(
        'Post-sync fatigue adjustment refresh failed: ${failure.message}',
        category: 'sync',
      ),
      (_) {},
    );
  }
}
```

`injection_container.dart`: add
`import 'modules/register_fatigue_module.dart';` and
`import '../core/sync/hooks/fatigue_adjustment_refresh_hook.dart';`
(match the file's existing import style), call `registerFatigueModule(sl);`
right after `registerMuscleStimulusModule(sl);`, and append to the hook list:

```dart
      FatigueAdjustmentRefreshHook(
        repository: sl<FatigueAdjustmentRepository>(),
      ),
```

Update the comment above the hook list: "… → stimulus rebuild → fatigue
adjustment refresh".

- [ ] **Step 4: Run to verify they pass**

Run: `flutter test test/domain/usecases/fatigue test/core/sync/hooks test/injection 2>&1 | tail -3`
Expected: PASS (the integration test waits for Task 10).

- [ ] **Step 5: Commit**

```bash
dart format lib test && flutter analyze --no-fatal-infos && dart run tool/check_conventions.dart
git add lib/domain/usecases/fatigue lib/injection lib/core/sync/hooks/fatigue_adjustment_refresh_hook.dart test/domain/usecases/fatigue test/core/sync/hooks/fatigue_adjustment_refresh_hook_test.dart test/integration/fatigue_figure_test.dart
git commit -m "feat(fatigue): compute every muscle's fatigue from the phone's sets"
```

---

### Task 10: The figure uses the new model; the old one goes

**Files:**
- Modify: `lib/domain/usecases/muscle_stimulus/get_muscle_visual_data.dart`
- Modify: `lib/injection/modules/register_muscle_stimulus_module.dart:69`
- Modify: `lib/core/constants/muscle_stimulus_constants.dart`
- Modify: `lib/domain/muscle_visual/muscle_visual_contract.dart` (doc only if
  it names 20%)
- Modify: `lib/domain/entities/stimulus_calculation_rules.dart`
- Modify: `lib/domain/entities/muscle_stimulus.dart`
- Modify: `lib/domain/usecases/muscle_stimulus/rebuild_muscle_stimulus_from_workout_history.dart`
- Modify tests: `test/domain/usecases/muscle_stimulus/get_muscle_visual_data_test.dart`,
  `test/domain/muscle_visual/muscle_visual_contract_test.dart`,
  `test/domain/usecases/muscle_stimulus/rebuild_muscle_stimulus_from_workout_history_test.dart`,
  `test/domain/entities/stimulus_calculation_rules_test.dart`,
  `test/core/constants/legacy_muscle_group_map_test.dart`

**Interfaces:**
- Consumes: `GetMuscleFatigue` (Task 9).
- Produces: `GetMuscleVisualData(MuscleStimulusRepository repo, {required GetMuscleFatigue getMuscleFatigue, Clock clock})`.

- [ ] **Step 1: Change the tests first**

1. `muscle_visual_contract_test.dart`, band group: replace the 19/20 cases
   with

```dart
    test('fatigue 5 → empty/gray (ready), hasTrained false', () {
      final r = MuscleVisualContract.classifyFatigue(
        muscleGroup: 'chest',
        fatigue: 5,
        aggregationMode: MuscleVisualAggregationMode.rollingWeeklyLoad,
      );
      expect(r.bucket, MuscleVisualBucket.empty);
      expect(r.hasTrained, isFalse);
    });

    test('fatigue 6 → light: a not-ready muscle is never grey', () {
      final r = MuscleVisualContract.classifyFatigue(
        muscleGroup: 'chest',
        fatigue: 6,
        aggregationMode: MuscleVisualAggregationMode.rollingWeeklyLoad,
      );
      expect(r.bucket, MuscleVisualBucket.light);
      expect(r.hasTrained, isTrue);
    });
```

   and move the other band cases to the new edges: 30 → moderate,
   55 → heavy, 80 → maximum (rename the tests to match). (Use the
   aggregation mode the existing cases use.)

2. `get_muscle_visual_data_test.dart`: add
   `class MockGetMuscleFatigue extends Mock implements GetMuscleFatigue {}`;
   in `setUp` build
   `GetMuscleVisualData(repository, getMuscleFatigue: getMuscleFatigue, clock: FakeClock(fixedNow))`.
   Delete the whole `group('Fatigue path (TimePeriod.week)', …)` and the
   `fatigue (week) makes a single getAllStimulusForDate call` test, and add:

```dart
  group('Fatigue (TimePeriod.week) comes from GetMuscleFatigue', () {
    FatigueReport report(Map<String, double> shown) => FatigueReport(
      at: fixedNow,
      personalSpeed: 1.0,
      muscles: <String, MuscleFatigue>{
        for (final String m in allMuscles)
          m: MuscleFatigue(
            muscle: m,
            shownPercent: shown[m] ?? 0,
            slowPercent: shown[m] ?? 0,
            hoursUntilReady: 0,
            isOverreached: false,
          ),
      },
    );

    test('uses the report and never the stored projection', () async {
      when(() => getMuscleFatigue()).thenAnswer(
        (_) async => Right(report(<String, double>{'chest': 64, 'quads': 8})),
      );

      final Map<String, MuscleVisualData> data =
          (await usecase(TimePeriod.week)).getOrElse(() => throw 'failed');

      expect(data['chest']!.bucket, MuscleVisualBucket.heavy);
      expect(data['quads']!.bucket, MuscleVisualBucket.light);
      expect(data['calves']!.hasTrained, isFalse);
      verifyNever(() => repository.getAllStimulusForDate(any()));
    });

    test('a failure is reported, not hidden as untrained', () async {
      when(() => getMuscleFatigue())
          .thenAnswer((_) async => const Left(DatabaseFailure('db')));
      expect((await usecase(TimePeriod.week)).isLeft(), isTrue);
    });
  });
```

3. `rebuild_muscle_stimulus_from_workout_history_test.dart`: delete the
   fatigue tests (the ones named `single set today: fatigueScore == …`,
   `two sets on same day: gains sum then cap at 100`,
   `set on day A then day A+3: …`,
   `carry-forward (gap) days store the at-last-set fatigueScore unchanged`,
   `weighted set day A then bodyweight set day A+N: …`,
   `weighted-only muscle: fatigueAnchorTimestamp == …`,
   `bodyweight-only muscle: fatigueScore > 0 …`) and add inside the DST
   group:

```dart
    test('the rebuild no longer computes fatigue (the figure computes it '
        'from the sets)', () async {
      final todayMidnight = CalendarDay.startOfDay(fixedToday);
      final uc = _usecaseWith([
        WorkoutSet(
          id: 'bench-today',
          exerciseId: 'bench',
          reps: 8,
          weight: 80,
          intensity: 5,
          date: todayMidnight.add(const Duration(hours: 9)),
          createdAt: todayMidnight.add(const Duration(hours: 9)),
        ),
      ]);

      upsertedRecords.clear();
      await uc(testUserId);

      expect(upsertedRecords, isNotEmpty);
      for (final record in upsertedRecords) {
        expect(record.fatigueScore, 0.0);
        expect(record.fatigueAnchorTimestamp, isNull);
      }
    });
```

4. `stimulus_calculation_rules_test.dart`: delete the groups
   `fatigueIntensityMultiplier`, `fatigueGain`, `decayFatigue`,
   `accumulateFatigue`; keep `effectiveLoad`.

5. `legacy_muscle_group_map_test.dart`: delete the test
   `every canonical key has a recovery rate`.

- [ ] **Step 2: Run to verify they fail**

Run: `flutter test test/domain/muscle_visual test/domain/usecases/muscle_stimulus test/integration/fatigue_figure_test.dart`
Expected: FAIL — the 6% band case, the constructor's
`getMuscleFatigue`, the rebuild's non-zero `fatigueScore`, and the
integration test's grey chest.

- [ ] **Step 3: Implement**

1. `muscle_stimulus_constants.dart`: set the bands to
   `fatigueBandMild = 0.05`, `fatigueBandModerate = 0.30`,
   `fatigueBandHigh = 0.55`, `fatigueBandSevere = 0.80` and rewrite their
   doc comment: "≤ 5% → ready (grey); then light, moderate, heavy, maximum
   at 5–30, 30–55, 55–80, 80–100 (fatigue model spec, rule 4)". Delete
   `recoveryRates`, `defaultRecoveryRate`, `getRecoveryRate`,
   `fatigueNormalizationConstant`, `fatigueDecayLinearCoeff`,
   `fatigueDecayQuadraticCoeff` and their comments. Keep
   `bodyweightRepLoad` (volume uses it); change its comment to say it
   feeds volume only.
   A muscle at exactly 5% must stay grey: in
   `MuscleVisualContract.classifyFatigue` change `hasTrained` to
   `normalized > MuscleStimulus.fatigueBandMild` and in `_fatigueBucket`
   change the first check to `if (normalized <= MuscleStimulus.fatigueBandMild)`.
2. `stimulus_calculation_rules.dart`: delete `calculateRecoveryDecay`,
   `fatigueIntensityMultiplier`, `fatigueGain`, `decayFatigue`,
   `accumulateFatigue` (keep `effectiveLoad`; its comment: "used by
   volume").
3. `muscle_stimulus.dart` (entity): delete `calculateRemainingStimulus`
   and `hoursSinceLastSet`, and drop the now-unused `dart:math` and
   constants imports. Change the docs of `fatigueScore` /
   `fatigueAnchorTimestamp` to "No longer written (fatigue is computed by
   `GetMuscleFatigue`); kept so old rows still load."
4. `rebuild_muscle_stimulus_from_workout_history.dart`: delete
   `dailyFatigueGainByDate`, `dayFatigueGain`, the fatigue-gain loop body,
   `runningFatigue`, `fatigueLastSetDay`, the "Fatigue accumulation" block
   and the `fatigueScore:` / `fatigueAnchorTimestamp:` arguments.
5. `get_muscle_visual_data.dart`: add the field and constructor parameter

```dart
  const GetMuscleVisualData(
    this.muscleStimulusRepository, {
    required this.getMuscleFatigue,
    Clock clock = const SystemClock(),
  }) : _clock = clock;

  final MuscleStimulusRepository muscleStimulusRepository;
  final GetMuscleFatigue getMuscleFatigue;
```

   and replace `_getWeekVisualData` with

```dart
  Future<Either<Failure, Map<String, MuscleVisualData>>>
  _getWeekVisualData() async {
    final MuscleVisualAggregationMode mode =
        MuscleVisualContract.aggregationModeForPeriod(TimePeriod.week);
    final Either<Failure, FatigueReport> result = await getMuscleFatigue();
    return result.map(
      (FatigueReport report) => <String, MuscleVisualData>{
        for (final String muscle in MuscleStimulus.allMuscleGroups)
          muscle: _fatigueVisual(
            muscle,
            report.muscles[muscle]?.shownPercent ?? 0,
            mode,
          ),
      },
    );
  }

  static MuscleVisualData _fatigueVisual(
    String muscle,
    double percent,
    MuscleVisualAggregationMode mode,
  ) => percent <= 0
      ? MuscleVisualData.untrained(muscle, aggregationMode: mode)
      : MuscleVisualData.fromFatigue(
          muscleGroup: muscle,
          fatigue: percent,
          aggregationMode: mode,
        );
```

   Remove the now-unused `StimulusCalculationRules` / `CalendarDay` imports
   if nothing else uses them.
6. `register_muscle_stimulus_module.dart`:
   `sl.registerLazySingleton(() => GetMuscleVisualData(sl(), getMuscleFatigue: sl(), clock: sl()));`

- [ ] **Step 4: Run to verify they pass**

Run: `flutter test test/domain test/core test/integration test/data 2>&1 | tail -3`
Expected: PASS, including `fatigue_figure_test.dart`.

- [ ] **Step 5: Commit**

```bash
dart format lib test && flutter analyze --no-fatal-infos && dart run tool/check_conventions.dart
git add -A lib test
git commit -m "feat(fatigue): the figure shows the new model; remove the old tonnage fatigue"
```

---

### Task 11: Keep the figure current

**Files:**
- Modify: `lib/features/home/application/muscle_visual_bloc.dart`
- Modify: `lib/presentation/navigation/bottom_navigation.dart:137-152, 88-93`
- Test: `test/features/home/application/muscle_visual_bloc_test.dart`
- Test: `test/presentation/navigation/bottom_navigation_test.dart`

**Interfaces:**
- Produces: `class RefreshIfStaleEvent extends MuscleVisualEvent` (const,
  no fields); stale = fatigue view loaded more than 5 minutes ago.

- [ ] **Step 1: Write the failing tests**

`muscle_visual_bloc_test.dart` (use the file's existing mocks, clock and
`buildBloc` helpers; `clock` must be a `FakeClock` the test can advance):

```dart
  group('RefreshIfStaleEvent', () {
    blocTest<MuscleVisualBloc, MuscleVisualState>(
      'reloads the fatigue view when it is older than 5 minutes',
      build: buildBloc,
      act: (MuscleVisualBloc bloc) async {
        bloc.add(const LoadMuscleVisualsEvent(TimePeriod.week));
        await Future<void>.delayed(Duration.zero);
        clock.advance(const Duration(minutes: 6));
        bloc.add(const RefreshIfStaleEvent());
      },
      verify: (_) =>
          verify(() => getMuscleVisualData(TimePeriod.week)).called(2),
    );

    blocTest<MuscleVisualBloc, MuscleVisualState>(
      'does nothing within 5 minutes',
      build: buildBloc,
      act: (MuscleVisualBloc bloc) async {
        bloc.add(const LoadMuscleVisualsEvent(TimePeriod.week));
        await Future<void>.delayed(Duration.zero);
        clock.advance(const Duration(minutes: 4));
        bloc.add(const RefreshIfStaleEvent());
      },
      verify: (_) =>
          verify(() => getMuscleVisualData(TimePeriod.week)).called(1),
    );

    blocTest<MuscleVisualBloc, MuscleVisualState>(
      'does nothing in the volume view',
      build: buildBloc,
      act: (MuscleVisualBloc bloc) async {
        bloc.add(const ChangePeriodEvent(TimePeriod.month));
        await Future<void>.delayed(Duration.zero);
        clock.advance(const Duration(hours: 1));
        bloc.add(const RefreshIfStaleEvent());
      },
      verify: (_) =>
          verify(() => getMuscleVisualData(TimePeriod.month)).called(1),
    );
  });
```

`bottom_navigation_test.dart` (the file's `buildSubject`, mocks and the
resume pattern at lines ~1615–1630):

```dart
  testWidgets('entering Home asks the figure to refresh if stale',
      (WidgetTester tester) async {
    await tester.pumpWidget(buildSubject());
    await tester.tap(find.text('Log'));       // leave Home
    await tester.pumpAndSettle();
    clearInteractions(muscleVisualBloc);
    await tester.tap(find.text('Home'));      // and come back
    await tester.pumpAndSettle();
    verify(() => muscleVisualBloc.add(const RefreshIfStaleEvent())).called(1);
  });

  testWidgets('returning to the app asks the figure to refresh if stale',
      (WidgetTester tester) async {
    await tester.pumpWidget(buildSubject());
    clearInteractions(muscleVisualBloc);
    for (final AppLifecycleState s in <AppLifecycleState>[
      AppLifecycleState.inactive, AppLifecycleState.hidden,
      AppLifecycleState.paused, AppLifecycleState.hidden,
      AppLifecycleState.inactive, AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pump();
    verify(() => muscleVisualBloc.add(const RefreshIfStaleEvent())).called(1);
  });
```

(Use the nav labels/keys the existing tests tap; stub
`when(() => muscleVisualBloc.add(any())).thenReturn(null)` in `setUp` if
the file doesn't already, with a fallback value registered.)

- [ ] **Step 2: Run to verify they fail**

Run: `flutter test test/features/home/application/muscle_visual_bloc_test.dart test/presentation/navigation/bottom_navigation_test.dart`
Expected: FAIL — `RefreshIfStaleEvent` not defined.

- [ ] **Step 3: Implement**

`muscle_visual_bloc.dart`, next to `RefreshVisualsEvent`:

```dart
/// Reloads the fatigue view when it is more than five minutes old:
/// fatigue changes by the hour. Sent when Home comes into view and when
/// the app comes back to the foreground; does nothing in the volume view.
class RefreshIfStaleEvent extends MuscleVisualEvent {
  const RefreshIfStaleEvent();
}
```

Register `on<RefreshIfStaleEvent>(_onRefreshIfStale);` and add:

```dart
  static const Duration _fatigueMaxAge = Duration(minutes: 5);

  Future<void> _onRefreshIfStale(
    RefreshIfStaleEvent event,
    Emitter<MuscleVisualState> emit,
  ) async {
    if (_currentMode != MuscleMapMode.fatigue) return;
    final String userId = await _resolveUserId();
    final DateTime? loadedAt = _cacheTimestamps[(TimePeriod.week, userId)];
    if (loadedAt != null &&
        _clock.now().difference(loadedAt) < _fatigueMaxAge) {
      return;
    }
    await _onRefreshVisuals(const RefreshVisualsEvent(), emit);
  }
```

`bottom_navigation.dart`: in `_initializeTabIfNeeded`, give `_homeTabIndex`
its own case:

```dart
      case _homeTabIndex:
        context.read<MuscleVisualBloc>().add(const RefreshIfStaleEvent());
        break;
      case _profileTabIndex:
        break;
```

and in `_onResume` add, before the Game check:

```dart
    if (_interface == _trainingInterface) {
      context.read<MuscleVisualBloc>().add(const RefreshIfStaleEvent());
    }
```

(import `../../features/home/application/muscle_visual_bloc.dart` if not
yet imported).

- [ ] **Step 4: Run to verify they pass**

Run: same as Step 2. Expected: PASS.

- [ ] **Step 5: Commit**

```bash
dart format lib test && flutter analyze --no-fatal-infos && dart run tool/check_conventions.dart
git add lib/features/home/application/muscle_visual_bloc.dart lib/presentation/navigation/bottom_navigation.dart test/features/home/application/muscle_visual_bloc_test.dart test/presentation/navigation/bottom_navigation_test.dart
git commit -m "feat(fatigue): refresh the figure when Home opens or the app returns"
```

---

### Task 12: The adjustment cubit

**Files:**
- Create: `lib/features/home/application/fatigue_adjustment_cubit.dart`
- Modify: `lib/injection/modules/register_fatigue_module.dart` (register it)
- Test: `test/features/home/application/fatigue_adjustment_cubit_test.dart`

**Interfaces:**
- Consumes: `GetMuscleFatigue`, `FatigueAdjustmentRepository`,
  `AdjustmentRules`, `AppSessionRepository`.
- Produces: `FatigueAdjustmentState` (`isLoading`, `report`, `options`
  `Map<String, AdjustmentOption>`, `isSaving`, `errorMessage`, `changed`);
  `FatigueAdjustmentCubit({required AppSessionRepository sessionRepository, required FatigueAdjustmentRepository repository, required GetMuscleFatigue getMuscleFatigue})`
  with `load()`, `Future<bool> adjust(String muscle, int deltaPoints)`;
  `FatigueMessages.offline`, `FatigueMessages.saveFailed`.

- [ ] **Step 1: Write the failing test**

```dart
import 'package:bloc_test/bloc_test.dart';
import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/errors/failures.dart';
import 'package:fitness_tracker/core/errors/sync_failures.dart';
import 'package:fitness_tracker/domain/entities/app_session.dart';
import 'package:fitness_tracker/domain/entities/app_user.dart';
import 'package:fitness_tracker/domain/entities/fatigue_adjustment.dart';
import 'package:fitness_tracker/domain/fatigue/muscle_fatigue.dart';
import 'package:fitness_tracker/domain/repositories/app_session_repository.dart';
import 'package:fitness_tracker/domain/repositories/fatigue_adjustment_repository.dart';
import 'package:fitness_tracker/domain/usecases/fatigue/get_muscle_fatigue.dart';
import 'package:fitness_tracker/features/home/application/fatigue_adjustment_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _Session extends Mock implements AppSessionRepository {}
class _Repo extends Mock implements FatigueAdjustmentRepository {}
class _Get extends Mock implements GetMuscleFatigue {}

void main() {
  late _Session session;
  late _Repo repo;
  late _Get getFatigue;
  final DateTime now = DateTime(2026, 12, 20, 12);

  FatigueReport report(double chest) => FatigueReport(
    at: now,
    personalSpeed: 1.0,
    muscles: <String, MuscleFatigue>{
      'chest': MuscleFatigue(
        muscle: 'chest',
        shownPercent: chest,
        slowPercent: chest,
        hoursUntilReady: 10,
        isOverreached: false,
        lastWorkedAt: now.subtract(const Duration(days: 1)),
      ),
    },
  );

  FatigueAdjustmentCubit build() => FatigueAdjustmentCubit(
    sessionRepository: session,
    repository: repo,
    getMuscleFatigue: getFatigue,
  );

  setUp(() {
    session = _Session();
    repo = _Repo();
    getFatigue = _Get();
    when(() => session.getCurrentSession()).thenAnswer((_) async => Right(
      AppSession(user: const AppUser(id: 'u1', email: 'a@b.c'),
          requiresInitialCloudMigration: false, lastCloudSyncAt: null),
    ));
    when(() => getFatigue()).thenAnswer((_) async => Right(report(30)));
    when(() => repo.fetch('u1'))
        .thenAnswer((_) async => const Right(<FatigueAdjustment>[]));
  });

  test('load shows the report with each muscle\'s range, then re-reads '
      'after fetching other phones\' adjustments', () async {
    final FatigueAdjustmentCubit cubit = build();
    await cubit.load();
    expect(cubit.state.report, report(30));
    expect(cubit.state.options['chest']!.maxRemove, 10);
    expect(cubit.state.options['chest']!.maxAdd, 20);
    verify(() => repo.fetch('u1')).called(1);
    verify(() => getFatigue()).called(2);
  });

  test('adjust saves, re-reads and marks the sheet changed', () async {
    when(() => repo.add('u1', muscle: 'chest', deltaPoints: -10))
        .thenAnswer((_) async => Right(FatigueAdjustment(
              id: 'a', muscle: 'chest', deltaPoints: -10, createdAt: now)));
    final FatigueAdjustmentCubit cubit = build();
    await cubit.load();
    when(() => getFatigue()).thenAnswer((_) async => Right(report(20)));

    expect(await cubit.adjust('chest', -10), isTrue);
    expect(cubit.state.changed, isTrue);
    expect(cubit.state.report, report(20));
  });

  test('adjust refuses a change outside the range without calling the '
      'server', () async {
    final FatigueAdjustmentCubit cubit = build();
    await cubit.load();
    expect(await cubit.adjust('chest', -11), isFalse);
    expect(await cubit.adjust('chest', 0), isFalse);
    verifyNever(() => repo.add(any(),
        muscle: any(named: 'muscle'), deltaPoints: any(named: 'deltaPoints')));
  });

  test('offline: says it needs a connection', () async {
    when(() => repo.add('u1', muscle: 'chest', deltaPoints: 5))
        .thenAnswer((_) async => const Left(NetworkSyncFailure('offline')));
    final FatigueAdjustmentCubit cubit = build();
    await cubit.load();
    expect(await cubit.adjust('chest', 5), isFalse);
    expect(cubit.state.errorMessage, FatigueMessages.offline);
    expect(cubit.state.changed, isFalse);
  });
}
```

- [ ] **Step 2: Run to verify it fails**

Run: `flutter test test/features/home/application/fatigue_adjustment_cubit_test.dart`
Expected: FAIL — file not found.

- [ ] **Step 3: Implement**

```dart
import 'package:dartz/dartz.dart' show Either;
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/errors/failures.dart';
import '../../../core/errors/sync_failures.dart';
import '../../../domain/entities/fatigue_adjustment.dart';
import '../../../domain/fatigue/adjustment_rules.dart';
import '../../../domain/fatigue/muscle_fatigue.dart';
import '../../../domain/repositories/app_session_repository.dart';
import '../../../domain/repositories/fatigue_adjustment_repository.dart';
import '../../../domain/usecases/fatigue/get_muscle_fatigue.dart';

class FatigueMessages {
  const FatigueMessages._();

  static const String offline =
      "You're offline — connect to change fatigue.";
  static const String saveFailed = "Couldn't save the change. Try again.";
}

class FatigueAdjustmentState extends Equatable {
  const FatigueAdjustmentState({
    this.isLoading = true,
    this.report,
    this.options = const <String, AdjustmentOption>{},
    this.isSaving = false,
    this.errorMessage,
    this.changed = false,
  });

  final bool isLoading;
  final FatigueReport? report;
  final Map<String, AdjustmentOption> options;
  final bool isSaving;
  final String? errorMessage;

  /// An adjustment was saved while the sheet was open.
  final bool changed;

  FatigueAdjustmentState copyWith({
    bool? isLoading,
    FatigueReport? report,
    Map<String, AdjustmentOption>? options,
    bool? isSaving,
    String? errorMessage,
    bool clearErrorMessage = false,
    bool? changed,
  }) {
    return FatigueAdjustmentState(
      isLoading: isLoading ?? this.isLoading,
      report: report ?? this.report,
      options: options ?? this.options,
      isSaving: isSaving ?? this.isSaving,
      errorMessage: clearErrorMessage
          ? null
          : (errorMessage ?? this.errorMessage),
      changed: changed ?? this.changed,
    );
  }

  @override
  List<Object?> get props => <Object?>[
    isLoading,
    report,
    options.keys.toList(),
    isSaving,
    errorMessage,
    changed,
  ];
}

/// The Adjust sheet behind the Home figure (design rule 5).
class FatigueAdjustmentCubit extends Cubit<FatigueAdjustmentState> {
  FatigueAdjustmentCubit({
    required AppSessionRepository sessionRepository,
    required FatigueAdjustmentRepository repository,
    required GetMuscleFatigue getMuscleFatigue,
  }) : _sessionRepository = sessionRepository,
       _repository = repository,
       _getMuscleFatigue = getMuscleFatigue,
       super(const FatigueAdjustmentState());

  final AppSessionRepository _sessionRepository;
  final FatigueAdjustmentRepository _repository;
  final GetMuscleFatigue _getMuscleFatigue;

  /// Shows the phone's numbers at once, then fetches adjustments made on
  /// another phone and shows them too.
  Future<void> load() async {
    await _reload();
    final String? userId = await _userId();
    if (isClosed || userId == null) return;
    final Either<Failure, List<FatigueAdjustment>> fetched = await _repository
        .fetch(userId);
    if (isClosed || fetched.isLeft()) return;
    await _reload();
  }

  /// Saves [deltaPoints] for [muscle]. Returns whether it was saved.
  Future<bool> adjust(String muscle, int deltaPoints) async {
    final AdjustmentOption? option = state.options[muscle];
    if (option == null || !option.allows(deltaPoints) || state.isSaving) {
      return false;
    }
    final String? userId = await _userId();
    if (isClosed || userId == null) return false;

    emit(state.copyWith(isSaving: true, clearErrorMessage: true));
    final Either<Failure, FatigueAdjustment> result = await _repository.add(
      userId,
      muscle: muscle,
      deltaPoints: deltaPoints,
    );
    if (isClosed) return false;
    final Failure? failure = result.fold((Failure f) => f, (_) => null);
    if (failure != null) {
      emit(
        state.copyWith(
          isSaving: false,
          errorMessage: failure is NetworkSyncFailure
              ? FatigueMessages.offline
              : FatigueMessages.saveFailed,
        ),
      );
      return false;
    }
    emit(state.copyWith(isSaving: false, changed: true));
    await _reload();
    return true;
  }

  Future<void> _reload() async {
    final Either<Failure, FatigueReport> result = await _getMuscleFatigue();
    if (isClosed) return;
    result.fold(
      (Failure failure) => emit(
        state.copyWith(isLoading: false, errorMessage: failure.message),
      ),
      (FatigueReport report) => emit(
        state.copyWith(
          isLoading: false,
          report: report,
          options: <String, AdjustmentOption>{
            for (final MapEntry<String, MuscleFatigue> e
                in report.muscles.entries)
              e.key: AdjustmentRules.optionFor(e.value, report.at),
          },
        ),
      ),
    );
  }

  Future<String?> _userId() async =>
      (await _sessionRepository.getCurrentSession()).fold(
        (_) => null,
        (session) => session.user.id,
      );
}
```

Register in `register_fatigue_module.dart` (import the cubit):

```dart
  sl.registerFactory<FatigueAdjustmentCubit>(
    () => FatigueAdjustmentCubit(
      sessionRepository: sl(),
      repository: sl(),
      getMuscleFatigue: sl(),
    ),
  );
```

- [ ] **Step 4: Run to verify it passes**

Run: `flutter test test/features/home/application/fatigue_adjustment_cubit_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
dart format lib test && flutter analyze --no-fatal-infos && dart run tool/check_conventions.dart
git add lib/features/home/application/fatigue_adjustment_cubit.dart lib/injection/modules/register_fatigue_module.dart test/features/home/application/fatigue_adjustment_cubit_test.dart
git commit -m "feat(fatigue): adjustment cubit"
```

---

### Task 13: The Adjust sheet on Home

**Files:**
- Create: `lib/features/home/presentation/widgets/adjust_fatigue_sheet.dart`
- Modify: `lib/features/home/presentation/home_page_keys.dart` (add
  `adjustFatigueButtonKey`)
- Modify: `lib/features/home/presentation/widgets/home_content.dart`
  (`onAdjustFatigue` parameter, button in `_MuscleMapSection`'s header row)
- Modify: `lib/features/home/presentation/home_page.dart` (open the sheet,
  refresh after a save)
- Test: `test/features/home/presentation/home_page_test.dart`
- Modify test: `test/features/home/presentation/widgets/home_content_test.dart`
  (pass `onAdjustFatigue: () {}` wherever `HomeContent(` is built)

**Interfaces:**
- Consumes: `FatigueAdjustmentCubit` (Task 12, through `di.sl`).
- Produces: `AdjustFatigueSheet.show(BuildContext) → Future<bool>`; keys
  `AdjustFatigueSheet.rowKey(m)`, `changeKey(m)`, `stepKey(step)`,
  `saveKey`; `HomePageKeys.adjustFatigueButtonKey`.

- [ ] **Step 1: Write the failing tests**

In `home_page_test.dart` add (with `MockFatigueAdjustmentRepository`,
`MockGetMuscleFatigue`, registering a factory in `setUp` and unregistering
in `tearDown`, like `SessionSyncService`):

```dart
  group('Adjust fatigue', () {
    late MockGetMuscleFatigue getFatigue;
    late MockFatigueAdjustmentRepository adjustments;

    FatigueReport report(double chest, {DateTime? adjustedAt}) =>
        FatigueReport(
          at: now,
          personalSpeed: 0.92,
          muscles: <String, MuscleFatigue>{
            for (final String m in MuscleStimulus.allMuscleGroups)
              m: MuscleFatigue(
                muscle: m,
                shownPercent: m == 'chest' ? chest : 0,
                slowPercent: m == 'chest' ? chest : 0,
                hoursUntilReady: m == 'chest' ? 30 : 0,
                isOverreached: false,
                lastWorkedAt: m == 'chest'
                    ? now.subtract(const Duration(days: 1))
                    : null,
                lastAdjustedAt: m == 'chest' ? adjustedAt : null,
              ),
          },
        );

    setUp(() async {
      getFatigue = MockGetMuscleFatigue();
      adjustments = MockFatigueAdjustmentRepository();
      when(() => getFatigue()).thenAnswer((_) async => Right(report(30)));
      when(() => adjustments.fetch('u1'))
          .thenAnswer((_) async => const Right(<FatigueAdjustment>[]));
      final MockAppSessionRepository sessions = MockAppSessionRepository();
      when(() => sessions.getCurrentSession())
          .thenAnswer((_) async => Right(_authedProfileState().session!));
      if (di.sl.isRegistered<FatigueAdjustmentCubit>()) {
        await di.sl.unregister<FatigueAdjustmentCubit>();
      }
      di.sl.registerFactory<FatigueAdjustmentCubit>(
        () => FatigueAdjustmentCubit(
          sessionRepository: sessions,
          repository: adjustments,
          getMuscleFatigue: getFatigue,
        ),
      );
      when(() => muscleVisualBloc.state).thenReturn(MuscleVisualLoaded(
        muscleData: loadedMuscleState.muscleData,
        currentPeriod: TimePeriod.month,
        loadedAt: now,
        mode: MuscleMapMode.fatigue,
      ));
    });

    tearDown(() async {
      if (di.sl.isRegistered<FatigueAdjustmentCubit>()) {
        await di.sl.unregister<FatigueAdjustmentCubit>();
      }
    });

    testWidgets('the button opens a sheet listing every muscle with its '
        'state, the player\'s speed and why others can\'t change',
        (WidgetTester tester) async {
      await tester.pumpWidget(buildSubject());
      await tester.tap(find.byKey(HomePageKeys.adjustFatigueButtonKey));
      await tester.pumpAndSettle();

      expect(find.text('You recover 8% faster than average'), findsOneWidget);
      expect(find.text('30% · ready in 30 h'), findsOneWidget);
      expect(find.byKey(AdjustFatigueSheet.changeKey('chest')), findsOneWidget);
      expect(find.byKey(AdjustFatigueSheet.changeKey('quads')), findsNothing);
      await tester.scrollUntilVisible(
          find.byKey(AdjustFatigueSheet.rowKey('quads')), 200);
      expect(find.descendant(
        of: find.byKey(AdjustFatigueSheet.rowKey('quads')),
        matching: find.text('Not trained in 7 days'),
      ), findsOneWidget);
    });

    testWidgets('saving −10 sends it, and closing the sheet refreshes the '
        'figure', (WidgetTester tester) async {
      when(() => adjustments.add('u1', muscle: 'chest', deltaPoints: -10))
          .thenAnswer((_) async => Right(FatigueAdjustment(
                id: 'a', muscle: 'chest', deltaPoints: -10, createdAt: now)));
      await tester.pumpWidget(buildSubject());
      await tester.tap(find.byKey(HomePageKeys.adjustFatigueButtonKey));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(AdjustFatigueSheet.changeKey('chest')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(AdjustFatigueSheet.stepKey(-5)));
      await tester.tap(find.byKey(AdjustFatigueSheet.stepKey(-5)));
      await tester.pump();
      expect(find.text('30% → 20%'), findsOneWidget);
      await tester.tap(find.byKey(AdjustFatigueSheet.saveKey));
      await tester.pumpAndSettle();

      verify(() => adjustments.add('u1', muscle: 'chest', deltaPoints: -10))
          .called(1);
      await tester.tapAt(const Offset(10, 10)); // close the sheet
      await tester.pumpAndSettle();
      verify(() => muscleVisualBloc.add(const RefreshVisualsEvent()))
          .called(1);
    });

    testWidgets('a step past the allowed range is disabled',
        (WidgetTester tester) async {
      when(() => getFatigue()).thenAnswer((_) async => Right(report(3)));
      await tester.pumpWidget(buildSubject());
      await tester.tap(find.byKey(HomePageKeys.adjustFatigueButtonKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(AdjustFatigueSheet.changeKey('chest')));
      await tester.pumpAndSettle();
      final OutlinedButton minusFive = tester.widget(
          find.byKey(AdjustFatigueSheet.stepKey(-5)));
      expect(minusFive.onPressed, isNull); // only −3 allowed at 3%
    });

    testWidgets('no Adjust button in the volume view',
        (WidgetTester tester) async {
      when(() => muscleVisualBloc.state).thenReturn(loadedMuscleState);
      await tester.pumpWidget(buildSubject());
      expect(find.byKey(HomePageKeys.adjustFatigueButtonKey), findsNothing);
    });
  });
```

(Use the file's existing `buildSubject`, `now`, `_authedProfileState`,
`loadedMuscleState`; add `MockAppSessionRepository`; stub
`when(() => muscleVisualBloc.add(any())).thenReturn(null)` if not already
stubbed. `loadedMuscleState` is volume mode, which is why the last test
uses it.)

- [ ] **Step 2: Run to verify they fail**

Run: `flutter test test/features/home/presentation/home_page_test.dart`
Expected: FAIL — `AdjustFatigueSheet`, `adjustFatigueButtonKey` missing.

- [ ] **Step 3: Implement**

`home_page_keys.dart`: `static const Key adjustFatigueButtonKey = Key('home-adjust-fatigue');`

`home_content.dart`: add `required this.onAdjustFatigue` /
`final VoidCallback onAdjustFatigue;` to `HomeContent` and
`_MuscleMapSection`, pass it through, and in the header row put before
`_MuscleMapModeToggle(`:

```dart
              if (viewData.muscleMapMode == MuscleMapMode.fatigue) ...<Widget>[
                IconButton(
                  key: HomePageKeys.adjustFatigueButtonKey,
                  tooltip: 'Adjust fatigue',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.tune, color: LiftColors.textDim),
                  onPressed: onAdjustFatigue,
                ),
                const SizedBox(width: 4),
              ],
```

`home_page.dart`, in the `HomeContent(` call:

```dart
                  onAdjustFatigue: () async {
                    final bool changed = await AdjustFatigueSheet.show(context);
                    if (changed && context.mounted) {
                      context.read<MuscleVisualBloc>().add(
                        const RefreshVisualsEvent(),
                      );
                    }
                  },
```

(import `widgets/adjust_fatigue_sheet.dart`).

`adjust_fatigue_sheet.dart`:

```dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import '../../../../core/constants/muscle_stimulus_constants.dart';
import '../../../../core/themes/lift_theme.dart';
import '../../../../domain/fatigue/adjustment_rules.dart';
import '../../../../domain/fatigue/muscle_fatigue.dart';
import '../../../../injection/injection_container.dart' as di;
import '../../application/fatigue_adjustment_cubit.dart';

/// Lists every muscle's fatigue and lets the player nudge one within the
/// rules (design rule 5).
class AdjustFatigueSheet extends StatelessWidget {
  const AdjustFatigueSheet({super.key});

  static Key rowKey(String muscle) => Key('adjust-fatigue-row-$muscle');
  static Key changeKey(String muscle) => Key('adjust-fatigue-change-$muscle');
  static Key stepKey(int step) => Key('adjust-fatigue-step-$step');
  static const Key saveKey = Key('adjust-fatigue-save');

  /// Opens the sheet; true when an adjustment was saved.
  static Future<bool> show(BuildContext context) async {
    final FatigueAdjustmentCubit cubit = di.sl<FatigueAdjustmentCubit>();
    unawaited(cubit.load());
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => BlocProvider<FatigueAdjustmentCubit>.value(
        value: cubit,
        child: const AdjustFatigueSheet(),
      ),
    );
    final bool changed = cubit.state.changed;
    await cubit.close();
    return changed;
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: FractionallySizedBox(
        heightFactor: 0.85,
        child: BlocBuilder<FatigueAdjustmentCubit, FatigueAdjustmentState>(
          builder: (BuildContext context, FatigueAdjustmentState state) {
            final FatigueReport? report = state.report;
            if (report == null) {
              return Center(
                child: state.isLoading
                    ? const CircularProgressIndicator(
                        color: LiftColors.actionTint,
                      )
                    : Text(state.errorMessage ?? ''),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
                  child: Text(
                    'ADJUST FATIGUE',
                    style: LiftText.labelLarge.copyWith(
                      color: LiftColors.textStrong,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Text(
                    speedLine(report.personalSpeed),
                    style: LiftText.bodyMedium.copyWith(
                      color: LiftColors.textDim,
                    ),
                  ),
                ),
                if (state.errorMessage != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                    child: Text(
                      state.errorMessage!,
                      style: LiftText.bodyMedium.copyWith(
                        color: LiftColors.error,
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView(
                    children: <Widget>[
                      for (final String muscle in MuscleStimulus.allMuscleGroups)
                        _MuscleRow(
                          fatigue: report.muscles[muscle]!,
                          option: state.options[muscle]!,
                          saving: state.isSaving,
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  static String speedLine(double speed) {
    final int percent = ((speed - 1).abs() * 100).round();
    if (percent == 0) return 'You recover at the average speed';
    return speed < 1
        ? 'You recover $percent% faster than average'
        : 'You recover $percent% slower than average';
  }
}

class _MuscleRow extends StatelessWidget {
  const _MuscleRow({
    required this.fatigue,
    required this.option,
    required this.saving,
  });

  final MuscleFatigue fatigue;
  final AdjustmentOption option;
  final bool saving;

  static String _hours(double hours) =>
      hours < 1 ? 'under 1 h' : '${hours.ceil()} h';

  String get _status {
    if (fatigue.isOverreached) {
      return 'Overreached · ready in ${_hours(fatigue.hoursUntilReady)}';
    }
    if (!fatigue.isReady) {
      return '${fatigue.shownPercent.round()}% · ready in '
          '${_hours(fatigue.hoursUntilReady)}';
    }
    return 'Ready';
  }

  String get _blocked {
    switch (option.block) {
      case AdjustmentBlock.notTrainedRecently:
        return 'Not trained in 7 days';
      case AdjustmentBlock.usedRecently:
        return 'Again ${DateFormat('EEE').format(option.nextAllowedAt!.toLocal())}';
      case AdjustmentBlock.nothingToChange:
      case null:
        return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      key: AdjustFatigueSheet.rowKey(fatigue.muscle),
      title: Text(MuscleStimulus.getDisplayName(fatigue.muscle)),
      subtitle: Text(_status),
      trailing: option.isAllowed
          ? TextButton(
              key: AdjustFatigueSheet.changeKey(fatigue.muscle),
              onPressed: saving ? null : () => _open(context),
              child: const Text('Change'),
            )
          : Text(
              _blocked,
              style: LiftText.bodyMedium.copyWith(color: LiftColors.textDim),
            ),
    );
  }

  Future<void> _open(BuildContext context) async {
    final FatigueAdjustmentCubit cubit = context.read<FatigueAdjustmentCubit>();
    final int? delta = await showDialog<int>(
      context: context,
      builder: (_) => _AdjustDialog(fatigue: fatigue, option: option),
    );
    if (delta != null) await cubit.adjust(fatigue.muscle, delta);
  }
}

class _AdjustDialog extends StatefulWidget {
  const _AdjustDialog({required this.fatigue, required this.option});

  final MuscleFatigue fatigue;
  final AdjustmentOption option;

  @override
  State<_AdjustDialog> createState() => _AdjustDialogState();
}

class _AdjustDialogState extends State<_AdjustDialog> {
  int _delta = 0;

  bool _canStep(int step) {
    final int next = _delta + step;
    return next >= -widget.option.maxRemove && next <= widget.option.maxAdd;
  }

  @override
  Widget build(BuildContext context) {
    final int from = widget.fatigue.slowPercent.round();
    final int to = (widget.fatigue.slowPercent + _delta).clamp(0, 100).round();
    return AlertDialog(
      title: Text(MuscleStimulus.getDisplayName(widget.fatigue.muscle)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text('$from% → $to%', style: LiftText.labelLarge),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: <Widget>[
              for (final int step in const <int>[-5, -1, 1, 5])
                OutlinedButton(
                  key: AdjustFatigueSheet.stepKey(step),
                  onPressed: _canStep(step)
                      ? () => setState(() => _delta += step)
                      : null,
                  child: Text(step > 0 ? '+$step' : '$step'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Allowed: −${widget.option.maxRemove} to +${widget.option.maxAdd}, '
            'once a week',
            style: LiftText.bodyMedium.copyWith(color: LiftColors.textDim),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: AdjustFatigueSheet.saveKey,
          onPressed: _delta == 0
              ? null
              : () => Navigator.of(context).pop(_delta),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
```

Update every `HomeContent(` in `home_content_test.dart` with
`onAdjustFatigue: () {}`.

- [ ] **Step 4: Run to verify they pass**

Run: `flutter test test/features/home`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
dart format lib test && flutter analyze --no-fatal-infos && dart run tool/check_conventions.dart
git add lib/features/home test/features/home
git commit -m "feat(fatigue): Adjust sheet on the Home figure"
```

---

### Task 14: Codebase map, full checks, review

**Files:**
- Modify: `fitness_tracker/.claude/memory/state.json` (home feature)
- Modify: `.claude/memory/project-memory.md` (status)
- Modify: `docs/superpowers/specs/2026-12-25-fatigue-model-design.md` only
  if the build changed a rule (record what and why)

- [ ] **Step 1: Codebase map**

In `state.json` → `home`: add `"FatigueAdjustmentCubit"` to `blocs`;
`"lib/domain/repositories/fatigue_adjustment_repository.dart"` to
`repositories`; `"lib/domain/usecases/fatigue/get_muscle_fatigue.dart"` to
`useCases`; `"lib/injection/modules/register_fatigue_module.dart"` to
`injectionModule`; add `"fatigue_adjustments (server)"` to `tables`; extend
`notes`: "Fatigue (default view) is computed on demand by
GetMuscleFatigue (lib/domain/fatigue/, pure) from the last 270 days of
sets plus the phone copy of fatigue_adjustments (app_metadata
session.fatigue_adjustments); nothing derived is stored. The Adjust sheet
(adjust_fatigue_sheet.dart) uses FatigueAdjustmentCubit; RefreshIfStaleEvent
reloads the fatigue view on Home entry and app resume." Then:

Run: `dart run tool/check_state_freshness.dart`
Paste the fingerprints it prints; run it again until it passes.

- [ ] **Step 2: Full checks**

```bash
dart format lib test
flutter analyze --no-fatal-infos 2>&1 | tail -2
dart run tool/check_conventions.dart 2>&1 | tail -1
dart run tool/check_state_freshness.dart 2>&1 | tail -1
flutter test 2>&1 | tail -3
```

Expected: no analyzer errors or warnings in touched files, "rules passed",
state fresh, `All tests passed!` (count = Task 0 baseline − deleted old
fatigue tests + new tests).

- [ ] **Step 3: Prove each new test fails without its change**

For each behaviour change that edits existing code, revert just that
change, run its test, see it fail, restore:
- the 5% band (`fatigueBandMild` back to 0.20 → contract test + integration
  test fail);
- `GetMuscleVisualData` fatigue branch (old body → the use-case test fails);
- midnight → noon in `TrainingDay.performedAt` (→ day/use-case tests fail);
- `RefreshIfStaleEvent` dispatch in `bottom_navigation.dart` (→ nav tests
  fail);
- the sign-out delete of `cachedFatigueAdjustments` (→ session test fails).
Record the results in the commit message.

- [ ] **Step 4: Fresh-eyes review**

Read the whole branch diff (`git diff main...HEAD -- fitness_tracker`)
against the spec rule by rule; check every comment is true, no dead code
remains (`grep -rn "fatigueGain\|decayFatigue\|recoveryRates" lib test`
must print nothing), and the docs match. Fix what you find (with tests).

- [ ] **Step 5: Repo notes and commit**

`.claude/memory/project-memory.md`: step 3a status (built on
`feat/fatigue-model`, not pushed; needs the `fatigue_adjustments`
migration live before the phone install; manual checks to do on the
phone).

```bash
git add -A fitness_tracker/.claude/memory/state.json .claude/memory/project-memory.md docs
git commit -m "chore(fatigue): codebase map, repo notes, review fixes"
```

---

## After the plan (each needs the user's go in that turn)

1. Push `fix/supabase-deploy-workflow`, open its PR; dry-run the deploy
   from it with `revert_versions` =
   `20260507000000 20260511000000 20260527000000 20260625000000`
   (expect only `20261219000000_career_basics.sql` pending); merge; real
   run from `main`.
2. Rebase `feat/fatigue-model` on `main`, push, open its PR; deploy the
   fatigue migration the same way (dry run, then real).
3. `flutter build apk --release` and
   `~/development/android-sdk/platform-tools/adb -s R3CT80KB9JP install -r build/app/outputs/flutter-apk/app-release.apk`.
4. Manual checks on the phone: Career (spec Testing section); the fatigue
   figure after a logged session (colours, "ready in"), the Adjust sheet
   (ranges, a save, "Again <day>"), offline message, figure after
   reopening the app hours later.
