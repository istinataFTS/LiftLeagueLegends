# Fatigue model — design (game step 3a)

Agreed with the user in chat, 2026-12-20 to 2026-12-25. The evidence behind
every number is in `2026-12-25-fatigue-model-research.md` (same folder);
section numbers below (§n) point there. Game rules that this builds on are in
the appendix of `2026-12-18-game-shell-design.md`.

## Goal

Replace the fatigue shown on the Home figure with a model that is as close
to real recovery as the research allows, for a **natural** lifter who logs
honestly. A muscle reaches 5% exactly when it has recovered; the player can
see how long is left, nudge it within limits, and the app slowly learns how
fast this player recovers — never past what a natural lifter can do.

This update ships the model, the figure and the manual adjustment. Points,
the readiness penalty and the volume cap are step 4; gyms are step 3b (they
only change which history a machine set is compared with, §12).

## Why the current model goes

Today's fatigue counts raw tonnage (`(weight + 25 kg) × reps`, ×1–2 for
effort) and fades on one fixed curve, stepped once a day:

- a stronger lifter gets more fatigue for the same effort (a 120 kg bencher's
  chest is ready a day later than a 60 kg bencher's after the same workout);
- closeness to failure barely matters (×1–2), while the research shows it is
  the biggest factor (6 h vs 48 h, §2);
- warm-ups count like light working sets;
- a normal 8-set chest day reaches 5% on day 4–5 instead of about 2–3;
- the figure hides anything under 20%, so "not ready yet" muscles look grey.

## The rules

### 1. How much one set counts

For each muscle the exercise works:

`dose = muscle share × effort × reps factor × stretch factor`

- **Muscle share** — the exercise's existing factor (bench press: chest 1.0,
  shoulders 0.4, triceps 0.3).
- **Effort** — from reps left in the tank (§2):

  | Reps left | 0 (failure) | 1 | 2 | 3 | 4 | 5 | 6+ / warm-up |
  |---|---|---|---|---|---|---|---|
  | Effort | 1.5 | 1.0 | 0.65 | 0.35 | 0.15 | 0.05 | 0 |

  Reps left is the **harder** (smaller) of two readings:
  - *the picker* (stored intensity 5 down to 0): Max → 0, Hard → 2, Moderate → 3,
    Light → 4, Very light → 5, Warm-up → 6+. ("Hard" and "Moderate" sit one rep easier than their labels
    because people under-guess reps left by about one, §2.)
  - *the estimate from your history* (below), when there is one.
- **Reps factor** (§3): 1–5 reps × 0.6 · 6–12 × 1.0 · 13–20 × 1.15 · 21+ × 1.3.
- **Stretch factor** (§5): × 1.3 for the muscle an exercise loads in a deep
  stretch. Built-in list (by normalised exercise name, like the muscle
  factors): Dumbbell Flyes and Cable Crossover → chest; Romanian Deadlift →
  hamstrings and glutes; Nordic Curls → hamstrings; Overhead Tricep
  Extension → triceps; Preacher Curl → biceps; Bulgarian Split Squat and
  Lunges → glutes. Custom exercises get none.

**Estimate from history.** Your best on this exercise over the last 90 days
(sets before the current training day), as an estimated max:
`max = weight × (1 + (reps + min(picker reps left, 2)) / 30)` — the credit for
reps left is capped at 2, so logging every set as easy cannot inflate your
max. A new set's reps left = `30 × (max / weight − 1) − reps`, at least 0;
a set above your max counts as failure. Bodyweight sets (weight 0) use reps
instead: best reps (+ the same capped credit) minus this set's reps.

**No history on this exercise** (nothing in 90 days): the estimate reads
2 reps left — or warm-up (6+) for a set at 70% or less of that day's
heaviest set on the exercise — and the picker still wins when it is harder.

### 2. The training day

A training day runs 04:00 to 04:00 local time; a set at 01:00 belongs to the
previous day. Only the game uses this day — Log and History keep midnight.
History stores the sets it adds at midnight: one added for today counts at
the time it was logged, one added for a past day at noon of that day.
Each muscle's day total `D` is the sum of its set doses that day.

### 3. Recovery time

`hours = 1.1 × personal speed × new-to-it × 110 × (1 − e^(−D / 8))`

- **1.1** — the baseline: 10% slower than a person with perfect sleep, food
  and no stress (user's choice, 2026-12-25; §9).
- **110 × (1 − e^(−D/8))** — calibrated to the studies (§13): more sets add
  less time each, and one day's work alone can't exceed about 4.6 days.
- **New-to-it** when the muscle has no sets in the 8 weeks before this day
  (§7): **× 1.5** if the player's log goes back further than those 8 weeks
  (a comeback, or a muscle they never train); **× 1.25** if it doesn't,
  because the app can't tell a beginner from someone who trained for years
  before installing it (the user asked for softer than × 1.5 for everyone,
  2026-12-26; the 1.25 is our pick). Otherwise × 1.
- **Personal speed** — 1.0 to start; see rule 6.

With speed 1.0: 1 hard set 14 h · 3 hard sets 38 h · 3 sets to failure 52 h ·
6 hard sets 64 h · 10 hard sets 86 h · 15 hard sets 102 h. ("Hard set" here =
1 rep left, 6–12 reps, share 1.0.)

The recovery clock starts at the muscle's **last set of the day**. Training
a muscle that is not yet recovered adds the new hours on top of what is
left: `left = max(0, left before − hours since) + new hours`.

### 4. What the figure shows

Two parts per muscle (§10):

- **Slow part** (repair) — `5 + 95 × left / 121` percent while hours are
  left: it falls in a straight line and reaches exactly 5% when recovery is
  due, then fades from 5% to 0% over the next 6 hours.
- **Quick part** (tiredness straight after training) — on top of the slow
  part: half of that day's slow-part increase, gone in a straight line over
  12 hours. Display only.

Shown fatigue = slow + quick, at most 100%. **Ready** means the slow part is
at 5% or less; the quick part never makes a muscle unready.

**100% = 121 hours left.** If the hours left would go past 121 they stop at
121 and the muscle is **overreached** until it reaches 0 hours left (about
5 days off). Step 4 will make sets on an overreached muscle cost more.

The figure's colours change so every not-ready muscle is visible: grey at
5% or less (was: under 20%), then the existing four colours over 5–30,
30–55, 55–80 and 80–100.

### 5. Manual adjustment

A button on the figure (fatigue view) opens a sheet listing every muscle with
its fatigue now, "ready in X h" or "Ready", "Overreached" when it is. The
limits are at the top; "Change" on a muscle opens the exact range it allows
now, with a preview of the result:

- add up to **+20** or remove up to **−10** percentage points, in whole points;
- once every **7 days** per muscle (rolling);
- only within **7 days of that muscle's last set** (a set that worked it,
  warm-ups excluded);
- never below 0% or above 100%. Removing enough to reach 5% or less makes
  the muscle ready at once (the 6-hour fade is skipped).

An adjustment changes that muscle's slow part at the moment it is made
(1 point ≈ 1.27 h) and nothing else. It does **not** teach the app anything
(rule 6). A muscle that can't be adjusted says why ("Used · again Tue,
Mar 24", "Not trained in 7 days").

Adjustments are saved on the server (needs a connection, like body weight)
so later competitions can trust them; the phone keeps a copy so the figure
works offline. The copy is refreshed after every sync and when the sheet
opens, so an adjustment made on another phone shows here too.

### 6. Personal speed (the app learns your recovery)

The app compares what you lift with what you lifted before — the same test
the studies use (§12, §14).

**A check** is the first set on a muscle's training day that:
- works that muscle with share 1.0,
- is picked Hard or Max,
- is on an exercise with a **usual day**: at least 3 training days with a
  Hard or Max set in the 42 days before. The usual day is the median of those
  days' best estimated maxes. (The best of 90 days made every normal day look
  short: simulated players all drifted to 1.5, however fast they recovered.)

Expected reps at that weight = `30 × (usual max / weight − 1) − picker reps
left`. Hard and Max are easily mixed up, so the reps are also compared on
their own, ignoring the picks; a result counts only when both readings agree.

All of a training day's checks are **one piece of news**: the day's average
decides, over ready muscles first, then over unready ones, and it moves the
speed at most once.

| The muscle was (shown state, adjustments included) | You did | Result |
|---|---|---|
| ready | 2+ reps fewer than usual | **slower**: speed + 0.10 |
| not ready | at least the usual reps | **faster**: speed − 0.05 |
| anything else | | no change |

- **Limits:** speed stays between **0.8** (20% faster than the formula) and
  **1.5** (50% slower). A natural lifter can't go past either, however well
  or badly they live.
- **Beginners:** in the first 60 days after a player's first logged set
  (the earliest in the 270 days the app reads, so a player back after a
  longer break counts as new), "faster" results are ignored (strength rises every session then anyway).
- **Recent weeks count most:** between checks the speed drifts back toward
  1.0, halving its distance every 14 days. A great stretch two months ago
  barely matters; after a break the player is back near the formula within
  about 4 weeks.
- **Bad news counts double** (+0.10 vs −0.05): two or three weak sessions are
  enough for the figure to show a player who started sleeping badly.
- One speed per player, from all muscles together.
  A set counts once, however many muscles it works fully.
- Manual adjustments never change it; but a check made after an adjustment
  counts like any other (declare a muscle ready, then fall short → slower).

A new speed applies to recovery hours of training days from then on.

## How it is built

### Data and computation

The model is a **pure function** of the player's sets, the exercises'
muscle shares, the stretch list, the player's adjustments and "now". It runs
when the figure needs it (no stored fatigue): replaying the last **180 days**
of sets from a fresh state (speed 1.0, nothing owed) gives the same answer on
any device, and the server can run the same rules in step 5. It reads 90 more
days before that window, used only to look things up (estimated maxes,
new-to-it), so the first weeks of the window aren't treated as new. It also
checks whether any set is older than that, so a player back after most of a
year counts as a comeback, not as new to the app.

- `lib/domain/fatigue/` — new: the rules above as plain Dart, no Flutter or
  database: set dose, effort estimate, training day, recovery hours, the
  replay (slow part, quick part, overreached, personal speed) and the
  adjustment rules (`canAdjust`, range). Constants live with it, each with a
  comment pointing at its research section.
- `GetMuscleFatigue` use case — reads sets (local, last 270 days), the date
  of the player's first set, factors
  (cached per exercise, as the rebuild does), adjustments (phone copy), runs
  the replay, returns per-muscle state: shown %, slow %, ready, hours left,
  overreached, adjustable range or reason, and the player's speed.
- `GetMuscleVisualData` — the fatigue view uses `GetMuscleFatigue` instead of
  the stored `fatigue_score`.
- `RebuildMuscleStimulusFromWorkoutHistory` — stops computing fatigue
  (volume stays). The old helpers (`fatigueGain`, `decayFatigue`,
  `accumulateFatigue`, the tonnage constants, `recoveryRates`) go. The
  `fatigue_score` / `fatigue_anchor_ts` columns stay in SQLite (dropping
  columns isn't worth a migration); they are no longer written or read.
- `MuscleVisualContract.classifyFatigue` — grey at ≤5%, new band edges.

### Adjustments

- Supabase migration `20261225000000_fatigue_adjustments.sql`: table
  `fatigue_adjustments (id, user_id, muscle, delta_points, made_at,
  created_at)` —
  `muscle` checked against the 18 keys, `delta_points` between −10 and 20 and
  not 0, `created_at` set by the server (it decides once a week), `made_at`
  by the phone (the clock its sets carry, so an adjustment stays after the
  training it was meant for; more than a day off counts as now); RLS owner
  select/insert only, no update/delete; a trigger refuses a second
  adjustment for the same user and muscle within 7 days. Re-runnable, like
  the Career migration, and tested the same way (§ Testing).
- `FatigueAdjustmentRepository` — server table plus a phone copy (last 180
  days) in `app_metadata`, the pattern `BodyWeightRepository` uses: `getCached`,
  `fetch`, `add`. The "within 7 days of the last set" rule is checked on the
  phone (the server may not have the latest sets yet); step 5's server check
  will re-apply it.
- `FatigueAdjustmentCubit` + `AdjustFatigueSheet` — the sheet from rule 5,
  opened by an "Adjust" button in the muscle-map header (fatigue view only).
  Saving refreshes the figure. Offline: the sheet explains it needs a
  connection.

### Refreshing

The figure already reloads after a set is added, edited or deleted and after
a sync. It also needs to move with time: when it is 5 minutes old or more it
reloads as Home becomes visible (from the bar or a swipe back from the Game),
when the app resumes on Home, and when Volume is switched back to Fatigue
(fatigue changes by the hour). No timers.

## Testing

Every rule gets a test through the code path the app uses, and each test is
checked to fail without its fix.

- **Rules (pure Dart):** the research checks in §13 (3 × 8 with 4 left ≈ 6 h,
  3 to failure ≈ 47 h before the baseline); a heavy set picked "Warm-up"
  still counts by its estimate; the capped credit (a max can't grow from
  "easy" labels); a 01:00 set belongs to the previous day; stacking;
  a day that recovers within 24 h never piles up, four Max sets a day
  (dose 6) reach overreached on day 3 and stay; the slow part is exactly 5% at the recovery time; the quick part
  never blocks readiness; new-to-it after 8 weeks (known break, and new to the app); each personal-speed case
  (slower, faster, no change, limits, beginner, drift, adjustments don't
  teach); adjustment rules (range, once a week, 7 days since last set,
  clamps, "ready at once").
- **Use case:** `GetMuscleFatigue` with real repositories over an in-memory
  database (sets, factors, phone copy of adjustments).
- **Screen:** through the shell that builds Home — the figure colours a 5–20%
  muscle; the Adjust sheet lists muscles, ranges and reasons, saves, and the
  figure updates.
- **Server:** the migration twice on a copy of the live schema in
  `postgres:16-alpine`; RLS (no reading or writing another player's rows,
  no update/delete), the range check, the 7-day trigger, server time.
- **Repository:** wire-level test with `test/support/fake_supabase_server.dart`.

## Release

The adjustments table must be live before the build goes on the phone, so
this update goes out through the Supabase Deploy workflow (fixed on
`fix/supabase-deploy-workflow`) after the Career migration.

## Not in this update

- Points, the readiness penalty, the 11-hard-set cap, escalating costs for
  training unready or overreached (step 4).
- Gyms and per-gym machine history (step 3b).
- A separate formula for enhanced lifters (later, user 2026-12-25).
- Which muscles a multi-muscle set's readiness looks at (step 4).
- Age, sex or per-muscle recovery speeds (evidence too mixed, §6, §8).
