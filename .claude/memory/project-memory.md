# Project memory (carried between machines)

Claude's own memory stays on the machine it was written on. This file holds
what a new session needs to pick up the work. Update it before switching
machines. Last updated: 2026-12-03.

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

## Where the work stands

Branches are stacked; each builds on the one before:

1. `feat/offline-first-startup` is PR #220 (offline-first and fast data).
   Open. Its manual checklist (airplane-mode cold start, offline logging,
   reconnect and sync) hasn't been done.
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
   - All 2,045 unit and widget tests pass. **Nobody has watched it on a phone
     yet; that's the next step.** Also re-measure Library's first open after
     `2472f8c`.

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
- finish #220's checklist;
- watch the boot animation on the phone;
- re-measure Library's first open.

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
- **New machine setup.** The second machine (Ubuntu 26.04, user `istinata`)
  had no Flutter, Java, Android SDK or adb on 2026-12-03. Copy
  `~/.android/debug.keystore` from the first machine before installing a
  build on the phone (see "Release builds" above). Set git `user.name` and
  `user.email` yourself first: Claude's safety check won't write the email.
