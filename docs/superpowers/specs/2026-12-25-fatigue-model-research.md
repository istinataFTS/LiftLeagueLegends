# Fatigue model — research notes

Collected 2026-12-20 and 2026-12-25 for game step 3a (the fatigue model).
Each finding gives the number behind it, the source, and what it means for
the model. "Recovered" means performance (strength, bar speed or reps at a
set weight) is back to the pre-workout level; that is how almost every study
below defines it, and it is what the game's 5% "ready" line stands for.

## 1. How long a session takes to recover from

| Session | Recovered after | Source |
|---|---|---|
| 3 × 4 reps with an 8-rep weight (4 reps short of failure) | 6 h | [González-Badillo 2016](https://rio.upo.es/entities/publication/7408ac8a-0f33-47bd-aed4-82b9f5c01683/full) |
| Same weight, 3 × 8 to failure | 48 h | same |
| Strength athletes, sets at 70% of their 3-rep max | 3 h | [Raastad & Hallén 2000](https://link.springer.com/doi/10.1007/s004210050673) |
| Same athletes, sets at their 3-rep max (~9 sets for the thighs) | 33 h | same |
| 6 sets bench at 75%, to failure or 1 short | −3% at 24 h, recovered by 48 h | [Refalo 2023](https://link.springer.com/article/10.1186/s40798-023-00554-y) |
| Same, 3 reps short | +2% at 24 h (recovered) | same |
| 3 × 10 to failure vs the same work at half the reps | failure needs 24–48 h longer | [Morán-Navarro 2017](https://pubmed.ncbi.nlm.nih.gov/28965198/) |
| 4 sets to failure at 80% (squat, bench, deadlift; well trained) | bench speed 24 h, squat speed up to 96 h, soreness 48–72 h; no difference between lifts overall | [Belcher 2019](https://pubmed.ncbi.nlm.nih.gov/30779596/) |
| 3 sets to failure, adolescents | squat: 56% recovered at 24 h, 89% at 48 h; bench: 39% / 56% | [bench vs squat study](https://pubmed.ncbi.nlm.nih.gov/20625191/) |
| Bar speed loss of 20% vs 40% in the set | 6–24 h vs 24–48 h | [Pareja-Blanco 2019](https://www.mdpi.com/2075-4663/7/3/59) |
| 7 vs 14 vs 21 leg sets | 21 sets felt less recovered at 24–48 h; swelling gone after 24 h | [2024 volume study](https://pmc.ncbi.nlm.nih.gov/articles/PMC11057610) |

Reviews put normal resistance training at 1–3 days of recovery; ACSM advises
24–48 h between hard sessions for the same muscle
([ACSM 2009](https://pubmed.ncbi.nlm.nih.gov/19204579/)).

**For the model:** a hard session lands around 2 days (range 1–4); sets far
from failure recover within hours.

## 2. Effort is the biggest factor

- Same weight, same sets: stopping 4 reps short recovered in 6 h, going to
  failure took 48 h — an 8× difference (González-Badillo 2016).
- Bar speed straight after six sets: failure −25%, 1 short −13%, 3 short −8%
  (Refalo 2023).
- Muscle growth rises as sets end closer to failure; strength gains barely
  depend on it ([Robinson 2024](https://tandfonline.com/doi/full/10.1080/02640414.2024.2321021)).
- People under-guess how many reps they have left by about 1 rep on average,
  less so near failure and with heavy weights
  ([Halperin 2022](https://pubmed.ncbi.nlm.nih.gov/34542869/)).

**For the model:** effort weights must be steep, not 1×–2× as today.
Failure 1.5 · 1 left 1.0 · 2 left 0.65 · 3 left 0.35 · 4 left 0.15 ·
5+ left 0.05 · warm-up 0. The picker's "Hard (1–2 left)" maps to 2 left and
"Moderate (2–3 left)" to 3, because people under-guess by about one rep.

## 3. Weight and reps

- 8 × 10 caused more strength loss and muscle damage than 8 × 3
  ([Bartolomei 2017](https://pubmed.ncbi.nlm.nih.gov/28447186/)).
- At the same speed loss, 60% of max tired people more than 80%
  (Pareja-Blanco 2019).
- Light (30%) and heavy (80%) sets taken to failure give similar damage in
  most studies ([load review](https://pmc.ncbi.nlm.nih.gov/articles/PMC7927075/)).
- Heavy 3-rep sets: fast recovery (33 h even for ~9 sets; Raastad 2000).

**For the model:** reps factor 1–5 reps × 0.6 · 6–12 × 1.0 · 13–20 × 1.15 ·
21+ × 1.3. Absolute weight only enters through "how close to your own max on
this exercise" (§12), never across exercises.

## 4. More sets add less time each

The 7 → 21 set study (§1) and the per-session dose-response below both show
diminishing returns. Growth keeps rising up to about 11 sets per muscle per
session (secondary muscles counted as half), with shrinking returns; strength
flattens after about 2 sets
([Remmert/Pelland 2025](https://sportrxiv.org/index.php/server/preprint/view/537)).

**For the model:** recovery time saturates with the day's total (§13), and
the scoring cap stays at 11 hard sets per muscle per day.

## 5. Exercise type

- Training at long muscle lengths (deep stretch) causes more soreness and
  longer recovery than short lengths
  ([McMahon 2024](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC11286269/);
  lengthened-partials work).
- Nordic hamstring curls: eccentric strength down until day 3, range of
  motion until day 4 ([Nordic study](https://pmc.ncbi.nlm.nih.gov/articles/PMC6224846)).
- Biceps worked by a curl recover slower than biceps worked by a pull
  (−8.4% at 24 h vs back to baseline;
  [Soares 2015](https://www.researchgate.net/publication/274090383_Dissociated_Time_Course_of_Muscle_Damage_Recovery_Between_Single-_and_Multi-Joint_Exercises_in_Highly_Resistance-Trained_Men)).

**For the model:** a "stretch" factor × 1.3 on the muscle an exercise loads
in a deep stretch (Romanian deadlift, stiff-leg deadlift, Nordic curl, flyes,
incline curl, overhead triceps extension, …). The existing muscle shares
already make a pull count less for the biceps than a curl does.

## 6. Muscles

- Same eccentric work in untrained men: elbow flexors, elbow extensors and
  chest lost the most strength; hamstrings more than quads, calves and lower
  back ([arm/leg/trunk study 2019](https://pubmed.ncbi.nlm.nih.gov/30663816/);
  [Chen 2011](https://link.springer.com/doi/10.1007/s00421-010-1648-7)).
- In trained lifters, the squat, bench and deadlift recovered alike
  (Belcher 2019); adolescents recovered faster from squats than bench.
- Fast-twitch fibres take more damage
  ([fibre-type review](https://pmc.ncbi.nlm.nih.gov/articles/PMC4294435)),
  but no study turns that into per-muscle recovery times.

**For the model:** no per-muscle speed. The evidence is inconsistent, and
the differences it does show come from the exercise (stretch, eccentric,
isolation), which §5 covers.

## 7. New exercises and layoffs

- First bout of unaccustomed eccentric work: strength down 16–57% for up to
  4 days; the same bout 2 weeks later caused much smaller changes in every
  muscle (arm/leg/trunk study 2019).
- The protection lasts weeks to about 6 months; some of it fades by 8 weeks
  ([Nosaka](https://pubmed.ncbi.nlm.nih.gov/16293902/);
  [2-vs-3-week study](https://pubmed.ncbi.nlm.nih.gov/21611825/)).
- A second Nordic session shortened recovery to about 1 day.

**For the model:** a "new to it" factor × 1.5 on a muscle's day when that
muscle has no training in the last 8 weeks (new player, or back from a
break). Softened to × 1.25 on 2026-12-26 when the player's log is too short
to know: the studies are about people who really hadn't trained, and a new
install doesn't say that. The 1.25 is a game choice halfway, not a measured
number.

## 8. Training experience, age, sex

- Trained muscle has a shorter, faster protein-building response
  ([Phillips/Tang/Damas](https://pmc.ncbi.nlm.nih.gov/articles/PMC5023708));
  untrained people show much higher damage markers (CK 3272 vs 1349 IU).
- Age: a meta-analysis found no greater damage or slower strength recovery
  in older adults ([Fernandes 2023](https://link.springer.com/10.1186/s40798-023-00597-1));
  one study found middle-aged men recovered worse
  ([Vieira 2019](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC6628445/)).
- Sex: women fatigue less during sets; recovery results are mixed
  ([2025 sex study](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC12790778/)).

**For the model:** none of these as inputs. Experience is covered by §7;
age and sex evidence is too mixed. Personal calibration (§14) absorbs
individual differences.

## 9. Sleep, food, stress — the 15–20% baseline

- One night without sleep: muscle protein building −18%, cortisol +21%,
  testosterone −24% ([Lamon 2021](https://pubmed.ncbi.nlm.nih.gov/33400856/)).
- Short energy deficit: resting protein building −27%, restored by training
  plus protein ([Areta 2014](https://pubmed.ncbi.nlm.nih.gov/25738784/)).
- Chronic stress slowed recovery of strength and energy over 4 days
  ([Stults-Kolehmainen 2014](https://pubmed.ncbi.nlm.nih.gov/24343323/)).
- Single bad nights barely change strength; repeated short nights hurt
  multi-joint lifts ([sleep review](https://pubmed.ncbi.nlm.nih.gov/29422383/)).

**For the model:** study volunteers are asked to sleep, eat normally and
avoid other training — close to the "perfect" person. The game's baseline
multiplies study times by 1.1 (the user set 10% on 2026-12-25, down from
the earlier 15–20%). No study gives that number directly; these show the
effect is real.

## 10. The shape of recovery

- Strength athletes recovered fast in the first ~11 h, then levelled off
  (some dipped again at 11–22 h) before reaching baseline (Raastad 2000).
- Soreness peaks 24–72 h and fades by 5–7 days
  ([Cheung 2003](https://link.springer.com/article/10.2165/00007256-200333020-00005)).

**For the model:** two parts. A quick part (tiredness straight after the
workout) clears in about 12 h; the slow part (repair) falls in a straight
line to 5% at the computed recovery time. Readiness depends only on the slow
part. Soreness can outlast the "ready" time; the game follows performance.

## 11. Training before you have recovered

- Muscle growth tracked protein building only once damage had settled
  (weeks 3 and 10, not week 1;
  [Damas 2016](https://pubmed.ncbi.nlm.nih.gov/27219125/)).
- Chronic heavy or monotonous training without recovery leads to
  non-functional overreaching: strength drops that take weeks to months to
  return ([Bell 2020](https://pubmed.ncbi.nlm.nih.gov/32602418/);
  [Grandou 2020](https://pubmed.ncbi.nlm.nih.gov/31820373/): drops in 12 of
  22 studies; [Fry 1994](https://digitalcommons.memphis.edu/facpubs/10042):
  daily max squats for 2 weeks).
- Frequency itself is not the problem: 3 vs 6 sessions a week gave equal
  gains ([Saric 2019](https://pubmed.ncbi.nlm.nih.gov/30363041/)); each muscle
  5× a week grew 2 of 3 muscles more than once a week
  ([Zaroni 2019](https://pubmed.ncbi.nlm.nih.gov/31260419/)); consecutive vs
  non-consecutive days gave the same results
  ([2016 study](https://pubmed.ncbi.nlm.nih.gov/27682004/)); training a
  damaged muscle again 2 and 4 days later did not worsen damage
  ([Nosaka & Newton 2002](https://pubmed.ncbi.nlm.nih.gov/11834116/)).
- Whether fatigue piles up session to session is debated; contractility
  dropped after consecutive days but voluntary strength held
  ([consecutive-days study](https://researchers.westernsydney.edu.au/en/publications/fatigue-pain-and-the-recovery-of-neuromuscular-function-after-con/)).
- Muscle loss from training too often is not shown in strength-training
  studies; true overtraining syndrome is rare there (Bell 2020).

**For the model:** stacking stays (training before you've recovered adds the
new hours on top), small daily doses recover overnight, heavy daily training
climbs to 100% (overreached). "Losing progress" is a game rule, not a
measured effect.

## 12. Judging effort from your own history

- Individual rep–speed profiles predict reps left within 2 reps; general
  ones do not ([RIR–velocity study](https://pmc.ncbi.nlm.nih.gov/articles/PMC10901726)).
- Studies define recovery as matching your own baseline reps at a set weight
  (bench vs squat study above) — exactly what the app can see in your log.

**For the model:** estimate reps left from your best recent sets on the
same exercise (same gym for machines, from 3b), take the harder of that and
the picker, and use your own performance to calibrate your recovery speed
(§14).

## 13. Calibrated formula (starting values)

Per set, per muscle:
`dose = muscle share × effort × reps factor × stretch factor × new-to-it factor`

Per muscle per training day (4 AM to 4 AM), with `D` the day's total dose:
`study hours = 110 × (1 − e^(−D/8))`, `game hours = 1.1 × study hours`

| Check | D | Model (study) | Study says |
|---|---|---|---|
| 3 × 8-rep weight, 4 short | 0.45 | 6 h | 6 h |
| 3 sets to failure | 4.5 | 47 h | 48 h |
| 6 sets, 1 short | 6 | 58 h | ≤ 48 h (bench) – 96 h (squat speed) |
| 6 sets to failure | 9 | 74 h | 48 h (bench) – 72 h (soreness) |
| 15 hard sets | 15 | 93 h | ~72 h for very high volume |

Game hours (× 1.1): 1 hard set 14 h · 3 → 38 h · 3 to failure → 52 h ·
6 → 64 h · 10 → 86 h · 15 → 102 h · ceiling 121 h (5 days = 100%).

Same daily dose every day: up to ~1.8 a day recovers overnight; 2 a day
reaches 100% in about 5 weeks; 3 a day in 8 days; 6 a day in 3 days.

## 14. Open uncertainty and personal calibration

Studies disagree by a day or more for the same kind of session (bench 24 h
vs 48 h; squat 24 h vs 96 h), and people vary widely. The starting formula
is a central estimate. Proposed: each player's recovery speed (per muscle)
starts at 1.0 and moves slowly toward what their own logs show — the first
hard set of a muscle's day matching or beating their recent best means
"recovered"; falling short means "not yet" — capped between 0.75× and 1.33×.
