# Game Interface Shell Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. (This project's owner wants it executed inline, no subagents.)

**Goal:** Add a Game interface beside the training app: a horizontal swipe switches interface, each interface has its own navbar, and the four game pages are static.

**Architecture:** Today's `BottomNavigation` (one `PageView` of five pages + one bar) is split. The per-interface part — visited pages kept alive in a stack, a fade between them, its own `LiftBottomNav`, hide-on-scroll — moves into a reusable `InterfaceShell`. `BottomNavigation` becomes a two-page `PageView` of a Training shell and a Game shell under a `TRAINING · GAME` indicator row, with a back-button rule. Game pages live in a new `lib/features/game/` feature with no BLoC.

**Tech Stack:** Flutter 3.35.7, flutter_bloc, flutter_test + mocktail + bloc_test.

**Spec:** `docs/superpowers/specs/2026-12-18-game-shell-design.md`

## Global Constraints

- All commands run from `fitness_tracker/`.
- Deep Mist styling only: `LiftColors`, `LiftText`, `LiftShape` from `lib/core/themes/lift_theme.dart`; labels are mono caps (`LiftText.label*`), page gutter 20.
- Convention rules (`dart run tool/check_conventions.dart`): no cross-feature presentation imports; no `print`; no TODO without an anchor; no skipped tests.
- Before each commit: `dart format lib test` and `dart run tool/check_conventions.dart` (the pre-commit hook is not executable).
- Commit messages end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Game copy uses the real trainer names (placeholders until release).
- Tests pump by hand (`pump()` / `pump(Duration)`); `pumpAndSettle` never returns because HomePage shows a spinner in the test fixture.

---

### Task 1: `LiftBottomNav` takes its destinations

**Files:**
- Modify: `lib/presentation/navigation/lift_bottom_nav.dart`
- Create: `lib/presentation/navigation/shell_destinations.dart`
- Modify: `lib/core/constants/app_strings.dart` (Navigation section)
- Modify: `test/presentation/navigation/lift_bottom_nav_test.dart`

**Interfaces:**
- Produces: `class LiftNavDestination { const LiftNavDestination({required String label, required IconData icon, required IconData activeIcon}); }`
- Produces: `LiftBottomNav({required List<LiftNavDestination> destinations, required int selectedIndex, required ValueChanged<int> onTap, Animation<double>? visibility})`
- Produces: `ShellDestinations.training` (Home, Log, History, Library, Profile — today's icons) and `ShellDestinations.game` (Play `sports_esports`, Loadout `tune`, Leaderboards `leaderboard`, Players `group`, each with its outlined variant as the inactive icon).
- Produces strings: `AppStrings.navPlay = 'Play'`, `navLoadout = 'Loadout'`, `navLeaderboards = 'Leaderboards'`, `navPlayers = 'Players'`, `interfaceTraining = 'Training'`, `interfaceGame = 'Game'`.

- [ ] **Step 1:** In `lift_bottom_nav_test.dart`, pass `destinations: ShellDestinations.training` in `buildSubject`, and add a test: built with `ShellDestinations.game`, the bar shows `PLAY`, `LOADOUT`, `LEADERBOARDS`, `PLAYERS` and no `HOME`.
- [ ] **Step 2:** Run `flutter test test/presentation/navigation/lift_bottom_nav_test.dart` — fails to compile (no `destinations`, no `ShellDestinations`).
- [ ] **Step 3:** Rename `_NavDestination` → public `LiftNavDestination`; replace the hard-coded `_destinations` with the required `destinations` field; create `shell_destinations.dart` with the two const lists; add the strings.
- [ ] **Step 4:** Update the one production caller (`bottom_navigation.dart`) to pass `ShellDestinations.training`. Run the bar test and `test/presentation/navigation/bottom_navigation_test.dart` — all pass.
- [ ] **Step 5:** Format, conventions, commit `refactor(nav): let the bottom bar take its destinations`.

### Task 2: `InterfaceShell` — one interface, pages switched by the bar only

**Files:**
- Create: `lib/presentation/navigation/interface_shell.dart`
- Modify: `lib/presentation/navigation/bottom_navigation.dart`
- Modify: `test/presentation/navigation/bottom_navigation_test.dart`

**Interfaces:**
- Consumes: `LiftBottomNav`, `LiftNavDestination` (Task 1).
- Produces:
  ```dart
  class InterfaceShell extends StatefulWidget {
    const InterfaceShell({
      required this.destinations,      // List<LiftNavDestination>
      required this.pageBuilder,       // Widget Function(BuildContext, int)
      this.onPageEntered,              // ValueChanged<int>? — fired on every bar tap that changes page (not for the start page)
      super.key,
    });
  }
  ```
  Pages are built on first visit and then kept mounted (`Offstage` + `TickerMode` when hidden) so their state survives. The page being entered fades in over 150 ms (`Curves.easeOut`); the page left disappears at once. The hide-on-scroll logic (`_onScroll`, `_onPageScrollMetrics`, `_showBar`, `_hideBar`, `_showBarAtRest`, `_forgetUserScroll`, the `_PageIndex` inherited widget) moves here unchanged, minus the `PageView` horizontal-start warm-up. The neighbour warm-up (`_scheduleNeighbourWarmUp`, `_prepareNeighbours`, `_warmUpDelay`) is deleted: there is no swipe between pages to prepare for.
- `BottomNavigation` keeps the Training-specific parts: the bloc load guards (`_initializeTabIfNeeded` and the three `_ensure…` methods, `_didRequestNutritionLogData`) passed as `onPageEntered`, and the settings-keyed page cache (`_pages`, `_pagesSettings`, `_createPage`) passed as `pageBuilder`.

- [ ] **Step 1: Tests first.** In `bottom_navigation_test.dart`:
  - Change the scroll helpers (`userScroll`, `scrollEnd`, `dragFrames`, and the inline dispatches) to dispatch from `tester.element(find.byType(HomePage))` instead of `find.byType(PageView)` — notifications must start inside the shell to reach its listener.
  - Replace "swiping left moves to the next page and loads its data" with "a swipe does not move between training pages": fling left on Home, then expect no `LoadExercisesEvent` and `LiftBottomNav.selectedIndex == 0`.
  - Replace "the pages either side are built while the page sits still" with "a page is built the first time it is opened": `LogPage` absent (skipOffstage: false) after 1 s idle on Home; present after tapping `LOG`.
  - Rewrite "moving between pages leaves the pages already built alone" to reach History with taps (`LOG`, then `HISTORY`) instead of flings.
  - Delete "a short page beside the active one…"'s neighbour warm-up wait; reach Log by tapping `LOG` then `HOME` so it is built, keep the assertion.
  - Add "a page keeps its state when the bar leaves and returns to it": tap `LIBRARY`, enter text in the Library search field, tap `HOME`, tap `LIBRARY`, expect the text still there.
- [ ] **Step 2:** Run the file — the new/changed tests fail.
- [ ] **Step 3:** Create `interface_shell.dart`; reduce `BottomNavigation` to a `Scaffold`-less host that returns `InterfaceShell(destinations: ShellDestinations.training, pageBuilder: _buildTrainingPage, onPageEntered: _initializeTabIfNeeded)`.
- [ ] **Step 4:** Run the navigation tests — all pass.
- [ ] **Step 5:** Format, conventions, commit `refactor(nav): move one interface's pages and bar into InterfaceShell`.

### Task 3: Two interfaces — swipe, indicator, back button

**Files:**
- Create: `lib/presentation/navigation/interface_indicator.dart`
- Create: `lib/features/game/game.dart` (barrel) and the four page files from Task 4 as minimal titled `Scaffold`s, so the host can build them now
- Modify: `lib/presentation/navigation/bottom_navigation.dart`
- Test: `test/presentation/navigation/bottom_navigation_test.dart`, `test/presentation/navigation/interface_indicator_test.dart`

**Interfaces:**
- Produces: `InterfaceIndicator({required PageController controller, required List<String> labels, required ValueChanged<int> onSelected})` — a 40 dp row of mono-caps labels separated by `·`; each label's colour is `Color.lerp(LiftColors.textDim, LiftColors.actionTint, closeness)` where `closeness = 1 - (page - i).abs().clamp(0, 1)` and `page` is `controller.page` (0 before the controller has clients). Each label is a `Semantics(button: true, selected: …)` tap target.
- `BottomNavigation.build`: `PopScope(canPop: interface == 0)` → `Material(transparency)` → `Column[ SafeArea(bottom: false, child: InterfaceIndicator), Expanded(MediaQuery.removePadding(removeTop: true, child: PageView(controller, children: [KeepAlive(Training shell), KeepAlive(Game shell)]))) ]`. Indicator tap → `animateToPage(i, 260 ms, easeInOutCubic)`. Back on Game → `animateToPage(0)`.
- Game shell: `InterfaceShell(destinations: ShellDestinations.game, pageBuilder: (_, i) => const [PlayPage(), LoadoutPage(), LeaderboardsPage(), PlayersPage()][i])`.

- [ ] **Step 1: Tests first.**
  - `bottom_navigation_test.dart`: "swiping left opens the game on Play" (fling `PageView` left → `PLAY` found, `HOME` not found); "swiping right returns to training on the page it was on" (tap `HISTORY`, fling left, fling right → `LiftBottomNav.selectedIndex == 2` and History shown); "the game remembers its page" (fling left, tap `PLAYERS`, fling right, fling left → `PlayersPage` shown); "tapping GAME in the indicator switches interface"; "back on the game returns to training" (`tester.binding.handlePopRoute()` → Home shown, route not popped); "back on training is left to the app" (`canPop` true on Training).
  - `interface_indicator_test.dart`: label colours at page 0 (TRAINING tinted, GAME dim), at page 1 (reverse), and at page 0.5 (both halfway); tapping a label calls `onSelected` with its index.
- [ ] **Step 2:** Run — fail.
- [ ] **Step 3:** Implement the indicator, the minimal game pages, and the host.
- [ ] **Step 4:** Run both test files — pass.
- [ ] **Step 5:** Format, conventions, commit `feat(nav): swipe between the training and game interfaces`.

### Task 4: Game pages

**Files:**
- Create: `lib/features/game/presentation/game_strings.dart` — all game copy
- Create: `lib/features/game/presentation/widgets/game_page_frame.dart` — shared page frame: `Scaffold` → `SafeArea(bottom: false)` → `ListView` with 20 dp gutters, a `LiftText.headlineMedium` title, and bottom padding `24 + MediaQuery.paddingOf(context).bottom`; plus `GameSectionLabel` (labelLarge, textDim) and `showComingSoon(BuildContext)` (hides the current snackbar, shows "Coming soon").
- Create: `lib/features/game/presentation/pages/play_page.dart`, `loadout_page.dart`, `leaderboards_page.dart`, `players_page.dart`
- Test: `test/features/game/presentation/game_pages_test.dart`

**Content (from the spec):**
- **Play:** `ElevatedButton` "Solo match" + caption "Matched with players of similar body weight and points."; `OutlinedButton` "Create party" + caption "Invite 2 or 4 players. Compete inside your party or against another one."; section `CURRENT COMPETITION` with "No competition yet" / "Competitions last 2 weeks." Both buttons → `showComingSoon`.
- **Loadout** (`StatefulWidget`, selection in memory only): section `TRAINER` — David Goggins, Mike Mentzer, Arnold Schwarzenegger, Eddie Hall, each with "Bonus revealed soon"; section `STYLE` — Heavy lifting "1–5 reps", HIIT "6–12 reps, high intensity", Balanced "6–14 reps", Volume training "8–20 reps", Cardio "21+ reps". A selected row shows its name in `actionTint` and a check icon. Footnote: "Your choice isn't saved yet."
- **Leaderboards** (`StatefulWidget`): `SEASON 1` label; `LiftTabSelector` Points / Heavy lifting; on Heavy lifting a second `LiftTabSelector` Bench / Deadlift / Squat; a `SAMPLE DATA` label over five rows (rank, username, value — points, or kg for the chosen lift). Sample rows are const lists in the page file.
- **Players:** a `TextField` with a search icon and hint "Search by username"; empty state "Find players by username to invite them to your party." and a `COMING SOON` label. Typing changes nothing else.

- [ ] **Step 1: Tests first** (`game_pages_test.dart`, each page pumped inside `MaterialApp(theme: LiftTheme.dark(), home: page)`): Play shows both buttons and tapping "Solo match" shows "Coming soon"; Loadout shows all four trainers and five styles, tapping "Mike Mentzer" shows a check on that row only; Leaderboards switches to Heavy lifting and shows the Bench/Deadlift/Squat filters, Points shows none; Players accepts text in the search field and shows the empty state.
- [ ] **Step 2:** Run — fail.
- [ ] **Step 3:** Implement the frame, strings and pages (replacing Task 3's minimal pages).
- [ ] **Step 4:** Run the game tests and the navigation tests — pass.
- [ ] **Step 5:** Format, conventions, commit `feat(game): static Play, Loadout, Leaderboards and Players pages`.

### Task 5: Docs, full checks, phone

**Files:**
- Modify: `.claude/memory/state.json` (add `game` feature: summary, `paths: ["lib/features/game/"]`, no blocs/repositories/useCases/tables, `injectionModule: null` if the schema allows, else follow what the checker asks; fingerprint from the checker)
- Modify: `fitness_tracker/CLAUDE.md` feature list (add `game`)
- Modify: `.claude/memory/project-memory.md` (repo root; "Where the work stands")

- [ ] **Step 1:** `dart run tool/check_state_freshness.dart`; paste the fingerprints it prints.
- [ ] **Step 2:** `flutter analyze --no-fatal-infos`, `dart run tool/check_conventions.dart`, `flutter test` — all pass (sqflite tests need the `libsqlite3.so` symlink / `LD_LIBRARY_PATH`, see project memory).
- [ ] **Step 3:** Fresh-eyes review of the diff (`git diff main...`).
- [ ] **Step 4:** Release build and install on the phone: `flutter build apk --release` then `adb -s R3CT80KB9JP install -r build/app/outputs/flutter-apk/app-release.apk`. Check by hand: swipe both ways, the fade, the indicator tint following the finger, indicator taps, back on Game, a filter strip, the bar hiding on scroll in both interfaces.
- [ ] **Step 5:** Commit `docs: game feature in the codebase map and project notes`. Push and PR only when the user asks.
