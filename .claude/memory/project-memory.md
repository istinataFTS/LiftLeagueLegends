# Project memory (carried between machines)

Claude's own memory stays on the machine it was written on. This file holds
what a new session needs to pick up the work. Update it before switching
machines. Last updated: 2026-12-26.

## Working with the user

- **Plain language, short.** Lead with the conclusion, give the number behind
  it, and name the tradeoff in one sentence. Skip internal identifiers unless
  asked ("show me the mechanism"). Keep paths, commands and IDs literal.
- **No subagents for implementation.** Do the work inline. They stopped a
  build agent once with "told u not to use subagents". Ask before delegating.
- **Show results on the phone, not just numbers.** On 2026-12-03 they got
  frustrated after six or more measurement runs while the phone still had the
  old build: "u already did like 5 or 6 tests and yet nothing". After each
  batch of fixes, install a release build so they can feel it, and keep test
  runs to a minimum.
- **Don't blame the phone.** They use it hot (tethering plus charging) and
  expect the app to be smooth that way. Treat throttling as a constraint to
  design for, not an excuse.
- Their brief: "do whatever has to be done so the app works properly and
  smooth, following best practices".
- **Measure before fixing what they feel.** They describe symptoms loosely
  ("laggy", "buggy"). On 2026-12-05 three blind fixes to the bottom bar
  missed ("better", then "worse again") until frame timing, a frame-by-frame
  recording and a temporary log on the phone showed the real cause. See
  "Debugging on the phone" below.

## The game pivot (started 2026-12-13)

The app is becoming a competitive points game. Every rule agreed in chat so
far is in the appendix of
`docs/superpowers/specs/2026-12-18-game-shell-design.md`. Build order:
1. game interface shell (#224, merged 2026-12-19 as `ce5ec98`);
2. profile basics, built as the **Career** tab (#225, merged 2026-12-20 as
   `891fe0d`; spec `docs/superpowers/specs/2026-12-19-career-basics-design.md`):
   body weight gate (60 days), profile photo, PRs (Chest = bench or incline
   dumbbell press at 0.75), username search, other players' Careers, empty
   honors wall. **Its Supabase migration
   (`fitness_tracker/supabase/migrations/20261219000000_career_basics.sql`)
   is not live yet**: it goes out through the Supabase Deploy workflow (see
   "Supabase deploys" under Gotchas) before the build goes on the phone, or
   the Game side can't save a weight;
3. split in two (2026-12-20):
   - **3a, new fatigue model** — **built 2026-12-26** on branch
     `feat/fatigue-model` (based on `fix/supabase-deploy-workflow`),
     pushed with a PR each, not merged, not on the phone yet. Research
     `docs/superpowers/specs/2026-12-25-fatigue-model-research.md`, spec
     `docs/superpowers/specs/2026-12-25-fatigue-model-design.md`, plan
     `docs/superpowers/plans/2026-12-26-fatigue-model.md` (its "Changes made
     while building" lists where the code differs). Fatigue is worked out on
     demand from the sets (`lib/domain/fatigue/`); nothing is stored. The
     Adjust button on the Home figure saves to a new server table, so **the
     migration `20261225000000_fatigue_adjustments.sql` must be live before
     the build goes on the phone** (without it only saving a change fails).
     Still to do, each on the user's go: merge the deploy fix's PR,
     then this branch; dry run, then real deploy of both migrations (a real
     deploy runs from `main` only, so both must be merged first); release
     APK. Then check on the phone: the figure's colours after
     a logged session, the Adjust sheet (ranges, a save, "Used · again …"),
     the offline message, and the figure after reopening the app hours later;
   - **3b, gyms** — every set stored with its gym; gyms from OpenStreetMap
     copied to our server, players can create a missing gym and pin it on
     the map; machine and cable history per gym, free weights shared;
4. set classification, scoring and loadouts for one player;
5. parties, matchmaking and two-week competitions on the server;
6. global leaderboards and six-month seasons.

Later: a global gym points leaderboard (members' points add to their gym)
with the step 6 leaderboards; a separate recovery formula for enhanced
lifters. Still open: when hidden points are revealed, the trainers' bonuses,
home gym vs the gym of each set for gym points.

## Where the work stands

**`main` has everything up to Career (#225, `891fe0d`).** The game shell
is #224 (`ce5ec98`). Older history: #220
(`feat/offline-first-startup`) was squash-merged on 2026-12-13 as `cd6a2ff`.
It carries #221 (squash `2546872`) and #222, so `main` now has:

- offline-first startup: the app opens and works offline, and screens read
  from the phone's database (all five manual checks passed on 2026-12-05);
- smoother tab swipes: page widgets are reused, neighbouring pages are built
  after 400 ms of idle, and Library's Meals tab is built on first open
  (Library's first open went from 53 ms to 1.5 ms);
- the boot animation (`BootHost` in `lib/app/boot/`, pieces in
  `assets/branding/boot/` made by `tool/branding/split_boot_logo.py`);
- the floating bottom bar: it slides inside a fixed 58dp slot so the page is
  never laid out again, and every tab pads its content by
  `MediaQuery.padding.bottom` (`KNOWN_ISSUES.md`
  `shell-pages-run-under-the-floating-bottom-bar`);
- no stretch overscroll (`LiftScrollBehavior` in `lib/app/`): the stretch
  cost one 25–55 ms frame whenever a moving list hit an edge
  (`KNOWN_ISSUES.md`
  `android-stretch-overscroll-hitches-when-a-list-hits-an-edge`);
- `MathRNG` ids in the stimulus rebuild after each sync (the secure-RNG
  `Uuid.v4()` was ~28 of its ~33 ms);
- the Log midnight fixes: `LogPage` no longer pins `DateTime.now()` into its
  kept-alive tabs, and `CatchUpToTodayEvent` moves them to the new day
  (`KNOWN_ISSUES.md` `kept-alive-log-tabs-must-not-cache-today`).

The phone still has the release build from `c288492` (installed
2026-12-08), from before the game interface; the Career build goes on once
its migration is live. CI on `cd6a2ff` passed on 2026-12-13.

Branch new work from an up-to-date `main` (`git checkout main && git pull`).
Every other branch on GitHub is merged: through its own PR, or (for
`perf/rendering-smoothness`) inside `feat/boot-animation`.

Next steps:
- about 29 ms UI freeze once per sync (the stimulus rebuild plus bloc
  reloads on the UI isolate); move the rebuild to an isolate if it matters;
- swipes drop frames at 120 Hz from drawing cost (see the 2026-12-05 run
  below);
- the user keeps product notes in an untracked `idei.txt` at the repo root
  on the Ubuntu machine. It is deliberately not committed (public repo); ask
  them before reading or using it.

## Voice assistant: frozen

The AI voice assistant was removed in #204–#208 (August 2026). The user may
bring it back, so it is frozen, not abandoned.

- **Gone:** all voice code, tests, packages, microphone/speech permissions,
  wake-word models, the four Edge Functions (`voice-chat`, `voice-stt`,
  `voice-transcribe`, `voice-tts`) and the `voice_sessions` /
  `voice_usage_log` tables on the live project (checked 2026-12-08). The
  two database functions the cleanup script was also meant to drop,
  `voice_session_append_turn` and `global_voice_spend_since`, were never
  checked; drop them by hand if they are still there. The last repo leftovers
  (README text, `tool/wake_words/`, `supabase/ops/drop_voice_schema.sql`,
  the 16 `voice` branches) were cleared on 2026-12-13.
- **Restart point:** tag `voice-frozen` (`44de450`, 2026-08-08). Two voice
  branches never had a PR; their tips are kept as tags
  `archive/fix-voice-bot-usability` and
  `archive/fix-voice-bot-stt-continuous-listening`.
- **To bring it back:** restore the code from `voice-frozen`, redeploy the
  four functions, add the tables back with a new migration (the old ones
  were deleted from history), set the OpenAI secret, and allow `voice` as a
  `KNOWN_ISSUES.md` area again (`test/tool/known_issues_schema_test.dart`
  rejects it on purpose).
- **Unknown:** whether an OpenAI key is still in Supabase's Edge Function
  secrets. If so, the user should delete or revoke it until voice returns.

## Performance findings (Galaxy S22 Ultra SM-S908B, Exynos 2200)

- **Measuring.** Use `fitness_tracker/integration_test/perf/smoothness_test.dart`
  with the driver `fitness_tracker/test_driver/perf_driver.dart`:
  ```sh
  flutter drive --profile --keep-app-running --no-dds -d <device> --driver=test_driver/perf_driver.dart --target=integration_test/perf/smoothness_test.dart
  ```
  - **Always pass `--keep-app-running`.** Without it, `flutter drive`
    uninstalls the app at the end, which wiped the user's data and sign-in
    twice.
  - `--no-dds` is needed for timeline recording
    (`--dart-define=PERF_TRACE_BUILDS=true` shows the builds behind each
    step's slowest frame).
  - The phone must be unlocked with the screen on, and someone must be
    signed in.
  - Afterwards, reinstall the release APK. The installed test build runs the
    test by itself if opened.
- **Harness quirks.**
  - The test binding redraws every vsync, so compare dropped-frame counts,
    not percentages.
  - The binding turns on the accessibility layer by default, which inflated
    build times. The test sets `semanticsEnabled: false`.
  - The real app draws 0 frames when idle (checked with
    `dumpsys SurfaceFlinger --latency`).
- **GPU throttling is the noise source.** When the phone is hot, the Xclipse
  920 GPU is capped at 500 of 1306 MHz.
  - Check `/sys/kernel/gpu/gpu_max_clock`, `/sys/kernel/gpu/gpu_tmu` and
    `adb shell dumpsys thermalservice` before trusting a run.
  - Paint times drift within a run (the same still screen went from 2.9 to
    4.1 ms), so compare changes inside one run by toggling, not across runs.
- **Ruled out by same-run A/B:** the background gradients and the muscle
  figure's `Opacity` layers (no difference).
- **Stretch overscroll** was the edge-hit hitch (see above); removed on
  2026-12-07 with `LiftScrollBehavior`.
- **Log's stutter** (0–300 late frames, varying by run) is unexplained and
  probably throttling.
- **Not tried:** the older Skia renderer (`--no-enable-impeller`). It's
  deprecated on Android, so prefer not to use it.
- **2026-12-05 run** (`ba76f0a`, phone cool, GPU uncapped at 1306 MHz,
  screen at 120 Hz "Adaptive", so 8.3 ms per frame):
  - Library's first open: worst UI work 1.5 ms (was 53 ms). Fixed.
  - Repeat swipes: 57–79 late frames each, almost all from drawing (raster
    p90 9.5 ms, worst up to 23 ms), not UI work (p90 1.4 ms). The earlier
    "0–2 late" runs didn't record the refresh rate; at 60 Hz these raster
    times would fit. **Always record the refresh rate** (the driver prints
    `Display: … Hz`).

## Debugging on the phone (no test build needed)

- **Frame timing of the release app:** find the layer with
  `adb shell dumpsys SurfaceFlinger --list | grep 'SurfaceView\[com.example.fitness_tracker.*(BLAST)'`,
  then `adb shell dumpsys SurfaceFlinger --latency-clear '<layer>'`, do one
  `adb shell input swipe …`, and
  `adb shell dumpsys SurfaceFlinger --latency '<layer>'`. Column 2 is the
  present time in ns; gaps over 12.5 ms are late at 120 Hz. It keeps only
  the last 127 frames, so count from the end. Compare a gesture that triggers the suspect against one that
  doesn't, in the same session.
- **Frame-by-frame video without ffmpeg:**
  `adb exec-out screenrecord --output-format=raw-frames --size 360x772 --time-limit 5 - > out.raw`
  gives raw RGB888 frames (360×772×3 bytes each, only when the screen
  changes); slice with Python/PIL into a labelled grid and read it.
- **What the code sees:** temporary `debugPrint('TAG …')` lines show up in
  release builds; capture with
  `adb logcat -s flutter:I | grep --line-buffered TAG`, ask the user to
  reproduce, then remove the lines before committing.
- Release-app logs otherwise show only `print`/seed lines. `AppLogger`
  prints only in debug builds (`kDebugMode` in `AppLogger._log`);
  `--dart-define=ENABLE_DEBUG_LOGS=true` doesn't change that — it only
  gates a few call sites, such as the seeding logs.
- **Raster-thread traces:** start a profile build with
  `--ez trace-systrace true` and record with atrace; that is how the
  stretch overscroll showed up as one 23–53 ms `Canvas::saveLayer`.
- **Where UI-isolate time goes:** on a profile build, use the VM service
  CPU profiler (`setFlag profiler=true`, then `getCpuSamples`); that found
  the `Uuid.v4()` cost in the sync freeze.
- **Pull-to-refresh fires when a drag starts at the very top** (for example
  a second flick up). Test setups that overshoot the top trigger a sync.

## Gotchas

- **Supabase deploys.** The Supabase Deploy workflow never succeeded before
  2026-12-20 (4 runs, all failed at or before "Link project"; logs expired).
  It now pins CLI 3.7.0: from v3, `db push` without `--remote` targets a
  *local* database and its confirmation defaults to No (`--yes` needed in
  CI). The live project's migration history still lists the four deleted
  voice migrations (#203 baselined them), so the first push needs
  `revert_versions` = `20260507000000 20260511000000 20260527000000
  20260625000000`. Run a dry run first; real pushes run from `main` only.
  `SUPABASE_DB_PASSWORD` was added on 2026-12-20 (optional: without it the
  CLI uses a temporary login role). The three migrations were checked on
  2026-12-20 against a copy of the August schema in `postgres:16-alpine`:
  all re-runnable, and the Career rules hold (13 access checks).
- **Supabase grants.** Since 2026-10-30 Supabase no longer opens new
  `public` tables to the app on existing projects
  (<https://supabase.com/changelog/45329>). Every migration that creates a
  table must grant access itself, or the app gets "permission denied"; both
  waiting migrations do since 2026-12-26. A plain `postgres:16-alpine`
  container without `alter default privileges` reproduces the refusal.
- **Supabase Storage policies.** An upload with `upsert: true` needs
  select, insert and update policies on `storage.objects`, and `remove()`
  needs select and delete. Without the select policy the upload is refused
  and the remove silently deletes nothing (found in the Career review,
  2026-12-19; Supabase's "Storage permissions" page lists each operation).
  To check policies without the Supabase CLI, load stand-ins for
  `auth.uid()` and `storage.objects` into a `postgres:16-alpine` container
  and run the same `insert … on conflict do update … returning` /
  `delete … returning` as the authenticated role.
- **Supabase pauses.** The free project `wxgmhxfqeftfuahhavbi` auto-pauses
  after about a week idle. The host then gives NXDOMAIN and sign-in fails;
  restore it from the dashboard.
- **Commit checks.** The repo's `.githooks/pre-commit` may not be executable,
  so run `dart format lib test` and `dart run tool/check_conventions.dart`
  yourself. CI uses `flutter analyze --no-fatal-infos`; about 980 info-level
  findings already exist.
- **sqflite tests on Linux** need an unversioned `libsqlite3.so`. Symlink it
  and set `LD_LIBRARY_PATH`, or about 195 tests fail spuriously.
- **Release builds** are signed with the debug key (no release signing yet).
  An APK built on another machine has a different key, and installing it
  replaces the app, wiping its data.
- **CI pins Flutter 3.35.7 and Java 17.**
- **Two Ubuntu 26.04 machines, both user `istinata`**, Flutter at
  `~/development/flutter`, Java 17 at `~/development/jdk-17`:
  - machine A (set up 2026-12-02): SDK at `~/development/android-sdk`,
    debug key SHA-256 `13:32:C6:A3…`;
  - machine B (set up 2026-12-04): SDK at `~/Android/Sdk`, debug key
    `eee65d7c…`.
  Claude's safety check blocks editing `~/.bashrc` and writing the git
  email, so the user does those. **On 2026-12-07 the phone's app was
  reinstalled from machine A** (the user synced first, then signed in
  again), so it now carries A's key; a build from B would wipe it. Either
  copy A's `~/.android/debug.keystore` to B (keep B's aside) or accept a
  reinstall and a fresh sign-in (synced data comes back from the server;
  anything not synced is lost — sync first). Install updates with
  `adb install -r`, which refuses a key mismatch instead of wiping;
  `flutter install` uninstalls first.
- **Don't pass `--no-pub` to `flutter build apk` after `flutter test`.** The
  test run leaves `integration_test` in the Android plugin list, and the
  release build fails with "package dev.flutter.plugins.integration_test
  does not exist".
- **Android cmdline-tools 24 dropped the license step.** `sdkmanager
  --licenses` says it's no longer needed; the new `android` CLI shows the
  SDK terms on first run. `flutter doctor` then reports "license status
  unknown", which is harmless once `~/Android/Sdk/licenses/` exists.
- Release builds leave R8 output (`android/app/mapping.txt`, `seeds.txt`,
  `usage.txt`) untracked; don't commit it.
