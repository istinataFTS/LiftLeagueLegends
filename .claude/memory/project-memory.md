# Project memory (carried between machines)

Claude's own memory stays on the machine it was written on. This file holds
what a new session needs to pick up the work. Update it before switching
machines. Last updated: 2026-12-07.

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

## Where the work stands

Branches are stacked; each builds on the one before:

1. `feat/offline-first-startup` is PR #220 (offline-first and fast data).
   Open. **All five manual checks passed on the phone on 2026-12-05**
   (airplane-mode cold start, offline set survives restart, reconnect syncs,
   offline sign-out warns, "connected but no internet" via a bogus Private
   DNS). The boxes in the PR description are not ticked yet; ask before
   editing the PR.
2. `perf/rendering-smoothness` (in PR #221):
   - `f331353` adds the on-device frame test (see below).
   - `7eee2fd` reuses page widgets, so a swipe no longer rebuilds Home and
     History. Repeat swipes dropped from about 12 ms of UI work to 3–4 ms, and
     from 2–36 late frames to 0–2.
   - `2472f8c` builds Library's Meals tab on first open. Library's first open
     took 53 ms.
   - `672b3c5` builds neighbouring pages after 400 ms of idle, with
     `allowImplicitScrolling` on.
3. `feat/boot-animation` (in PR #221):
   - `e496d5c` adds `BootHost` (`lib/app/boot/`). The logo assembles from six
     pieces (`assets/branding/boot/`, made by
     `tool/branding/split_boot_logo.py`). The app is built underneath once the
     logo stops moving, the body images are decoded, and then the logo pumps
     and fades. The launch screen and the Android 12+ splash use `#1B222A`.
   - The user watched it on the phone on 2026-12-05 and liked it.
   - `ba76f0a` fixes a bug found while testing: the Log tabs stored "today"
     when built, and the shell keeps them alive, so entries after midnight
     landed on the previous day. See `KNOWN_ISSUES.md`
     `kept-alive-log-tabs-must-not-cache-today`. CI green.
   - Bottom bar hide-on-scroll (user report: History "buggy and laggy" with
     rows expanded, then "lags at the top and bottom"). Final state after
     `8fa06c3`, `4b35836`, `bf26b01`, `813dcb8` (all CI green):
     - toggles only after 24 dp of the user's own scrolling one way;
     - `_showBar`/`_hideBar` return early when the bar is already heading
       there. Calling `forward`/`reverse` every frame restarted the
       animation and froze the bar part-way — that was the "lag";
     - shows at the top, hides only with 3 bar-heights of page left below,
       comes back within 2 of the end (hiding near the end pulled the page
       back under the finger);
     - comes back if the active page is left with nothing to scroll;
     - the bar still shrinks with `SizeTransition`, so the page resizes
       with it. Tried and reverted: sliding it inside a fixed slot (left an
       empty strip, then the page popped in one frame). Resizing is cheap
       here: 0–2 late frames of ~70 with or without the bar moving.
     - Installed on the phone on 2026-12-05; the user had not yet confirmed
       the top/bottom lag is gone when they switched machines.

Branches 2 and 3 are one PR: **#221** (`feat/boot-animation` →
`feat/offline-first-startup`). Retarget it to `main` once #220 merges.

**CI is green on #220 and #221** (2026-12-03). It had been failing at
`flutter build apk --debug` with Gradle's "What went wrong: 25.0.5.1": the
runner image moved to `ubuntu-26.04`, whose default JDK is 25, and Gradle
8.12 can't run on it. `8bbf257` on `feat/offline-first-startup` pins Temurin
17 in `.github/workflows/flutter_ci.yml`; `69a1564` merges it into
`feat/boot-animation`. `main` still lacks the pin until #220 merges, so any
other PR against `main` fails the same way until then.

Next steps:
- ask whether History's top/bottom lag is gone (bar fix `813dcb8`);
- find why swipes drop frames at 120 Hz (see the 2026-12-05 run below);
- tick #220's checklist in the PR (with the user's OK);
- retarget #221 to `main` once #220 merges.
- The user keeps product notes in an untracked `idei.txt` at the repo
  root on the Ubuntu machine. It is deliberately not committed (public
  repo); ask them before reading or using it.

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
- **Stretch overscroll** costs about 10 late frames on History. It was kept
  because it's the platform look.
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
  then `dumpsys SurfaceFlinger --latency-clear '<layer>'`, do one
  `adb shell input swipe …`, and `dumpsys SurfaceFlinger --latency '<layer>'`.
  Column 2 is the present time in ns; gaps over 12.5 ms are late at
  120 Hz. Compare a gesture that triggers the suspect against one that
  doesn't, in the same session.
- **Frame-by-frame video without ffmpeg:**
  `adb exec-out screenrecord --output-format=raw-frames --size 360x772 --time-limit 5 - > out.raw`
  gives raw RGB888 frames (360×772×3 bytes each, only when the screen
  changes); slice with Python/PIL into a labelled grid and read it.
- **What the code sees:** temporary `debugPrint('TAG …')` lines show up in
  release builds; capture with
  `adb logcat -s flutter:I | grep --line-buffered TAG`, ask the user to
  reproduce, then remove the lines before committing.
- Release-app logs otherwise show only `print`/seed lines; `AppLogger` is
  debug-only unless built with `--dart-define=ENABLE_DEBUG_LOGS=true`.

## Gotchas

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
- **Second machine** (Ubuntu 26.04, user `istinata`), set up 2026-12-04:
  Flutter at `~/development/flutter`, Java 17 at `~/development/jdk-17`,
  SDK at `~/Android/Sdk` (Flutter is configured to use them). Claude's
  safety check blocks editing `~/.bashrc` and writing the git email, so the
  user does those. The first machine's key was never copied: the app was
  reinstalled (data came back from the server), so **the phone's app now
  carries the Ubuntu machine's key** (certificate SHA-256 `eee65d7c…`),
  and a build from the Windows machine will hit the same wipe problem
  until the keys match. Either copy the Ubuntu
  `~/.android/debug.keystore` to `C:\Users\<you>\.android\` (keep the old
  one aside), or accept a reinstall and a fresh sign-in (synced data comes
  back from the server; anything not synced is lost — open the app online
  first). Install updates with `adb install -r`, which refuses a key
  mismatch instead of wiping; `flutter install` uninstalls first.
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
