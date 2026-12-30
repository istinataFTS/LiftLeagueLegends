# Game interface shell — design

**Date:** 2026-12-18
**Status:** approved in chat 2026-12-18 (behaviour and the four game tabs)
**Scope:** `fitness_tracker/` (Flutter app), navigation and presentation only.
No database, Supabase, sync or domain changes.

## Why

The app is turning into a points game (rules agreed in chat, summarised in the
appendix). Step 1 of the build order is the place the game lives: a second
interface beside the training app, reached by swiping, with its own navbar and
pages. Game logic comes in later steps; this step ships the shell and static
pages so the layout can be felt on the phone.

## Behaviour

1. **Two interfaces, side by side.** Training (left) holds today's five pages:
   Home, Log, History, Library, Profile. Game (right) holds Play, Loadout,
   Leaderboards, Players. The app opens on Training → Home, as today.
2. **A horizontal swipe switches interface.** It no longer moves between pages
   inside an interface.
3. **Inside an interface, only the navbar changes page.** The new page fades
   in (no slide). Each interface has its own navbar, which travels with its
   interface during the swipe.
4. **Each interface remembers its page.** Leave Game on Leaderboards, swipe to
   Training, swipe back: Leaderboards. Pages keep their state (scroll position,
   Library search, Log tab) exactly as today.
5. **Interface indicator at the top.** A slim `TRAINING · GAME` label row sits
   above the page content on every page, in the Deep Mist label style. The
   active side is tinted with `LiftColors.actionTint`; the tint follows the
   swipe as it moves. Tapping a label switches to that interface. It costs
   one row of height on every page; that was accepted as the price of making
   the Game side discoverable.
6. **Sideways-scrolling content wins.** A drag that starts on something that
   scrolls sideways (filter chips, tab strips) scrolls it and does not switch
   interface. This is Flutter's default gesture behaviour for nested
   scrollables; it is verified, not built.
7. **Back button.** On Game, Android back returns to Training. On Training it
   behaves as today.
8. **Hide-on-scroll** keeps working per interface: scrolling down a page hides
   that interface's navbar, scrolling up brings it back.
9. **Keyboard focus is let go** whenever the interface or the page changes
   (found in stress testing: a field left focused on the hidden side kept
   the keyboard and the typing, and each keystroke dragged the interfaces
   part-way to show its caret).
10. **Messages stay on their side.** The Game interface has its own
    snackbar messenger, so a game page's "Coming soon" does not also show
    over Training. Training keeps the app's messenger, which dialogs and
    sheets pushed above the shell report to.
11. **Long navbar labels shrink to fit** narrow phones (LEADERBOARDS lost its
    last letter at 360 dp).

## Game pages (static, no logic)

Buttons that would start real game actions show a "Coming soon" snackbar.
Nothing reads or writes data.

| Tab | Icon | Content |
|---|---|---|
| **Play** | `sports_esports` | Two primary buttons: **Solo match** (you are matched with similar players) and **Create party** (invite 2 or 4 others). Below: a "Current competition" card in its empty state ("No competition yet — competitions last 2 weeks"). |
| **Loadout** | `tune` | Two sections. **Trainer:** David Goggins, Mike Mentzer, Arnold Schwarzenegger, Eddie Hall, each a selectable row ("bonus revealed soon"). **Style:** Heavy lifting (1–5 reps), HIIT (6–12, high intensity), Balanced (6–14), Volume training (8–20), Cardio (21+). Selection is visual only and is not saved. |
| **Leaderboards** | `leaderboard` | Season label ("Season 1"). Two boards switched by a tab strip: **Points** and **Heavy lifting**, the latter with `BENCH / DEADLIFT / SQUAT` filters. Rows are clearly marked sample data. |
| **Players** | `group` | Username search field and an empty state ("Find players by username to invite them to your party — coming soon"). The field accepts text but searches nothing. |

Real trainer names are placeholders and will be replaced before release.

## Structure

- **`lib/presentation/navigation/interface_shell.dart` (new):** one
  interface: an `IndexedStack`-style host of its pages (built on first visit,
  kept alive), the fade between them, its own `LiftBottomNav`, and the
  hide-on-scroll logic moved out of today's `BottomNavigation`. It takes the
  destinations, a page builder, and a "tab entered" callback (Training uses it
  for today's data loads on Log, History and Library).
- **`LiftBottomNav`:** takes its destination list as a parameter instead of
  the hard-coded five, so both interfaces use it.
- **`BottomNavigation` (existing):** becomes the two-interface host: a
  two-page `PageView` holding a Training `InterfaceShell` and a Game
  `InterfaceShell`, the indicator row, and the back-button rule. The
  neighbour warm-up logic is no longer needed for pages (there is no swipe
  between pages); the Game interface is built when first revealed.
- **`lib/features/game/` (new feature):** `presentation/pages/` with the four
  pages, `game.dart` barrel. No BLoC, repository or injection module yet.
- **Strings** in `AppStrings`. **Codebase map:** add a `game` entry to
  `.claude/memory/state.json`; add `game` to the feature list in
  `fitness_tracker/CLAUDE.md`.

## Testing

Widget tests, through the real `BottomNavigation`:

- Swiping left on Training shows Game → Play; swiping right returns.
- A swipe never changes page inside an interface: swiping left on Log
  opens Game, not History; swiping right on Training does nothing.
- Each navbar switches its own interface's pages.
- Each interface remembers its page across a swipe away and back.
- Tapping `GAME` / `TRAINING` in the indicator switches interface.
- Back on Game returns to Training.
- Hide-on-scroll still hides and restores the navbar.
- Game pages render; "Coming soon" buttons show the snackbar.

Existing `bottom_navigation_test.dart` and `lift_bottom_nav_test.dart` are
updated for the new behaviour. Then a manual run on the phone (R3CT80KB9JP):
swipe feel, fade, indicator, back button, a sideways-scrolling strip.

## Out of scope

Any game logic, matchmaking, parties, scoring, fatigue changes, profile
additions (body weight, picture, username search, wall of honors),
leaderboard data, seasons.

## Appendix — agreed game rules (reference)

Decided in chat 2026-12-13 to 2026-12-18. Not built in this step.

- **Competing:** a party of 3 or 5 competes internally or against another
  party; each party keeps its own points. Solo players are matched with
  others of similar body weight and points; parties likewise. Competitions
  last **2 weeks**.
- **Leaderboards:** global and seasonal (season = **6 months**): points, and
  heavy lifting filtered by bench press, deadlift, squat.
- **Loadout:** trainer × style for now; more axes added over time. Points are
  multiplied by the loadout.
- **Set classification** (non-warm-up sets, by reps): heavy lifting 1–5;
  HIIT 6–12 with high intensity; Balanced 6–14; Volume 8–20; Cardio 21+.
  Overlaps are fine — only the player's assigned style matters.
- **Readiness:** a set earns points only if the muscle is at 0–5% fatigue;
  above 5% it costs points. All sets for a muscle on the same day only add
  points or score 0 — never a penalty for two workouts in one day. The day
  turns over at about 3–4 AM. Past a volume cap, a day's further sets score 0.
- **Fatigue model** (designed in `2026-12-25-fatigue-model-design.md`):
  recovery 10% slower than a person with perfect sleep, food and no stress
  (lowered from 15–20% on 2026-12-25); per-set fatigue from effort judged
  against the player's own history, reps and exercise type (warm-ups add
  nothing); "5%" lands at the real recovery time; the app learns each
  player's recovery speed within limits a natural lifter can reach.
- **Manual adjustment:** from a pop-up opened by a button on the 2D figure;
  add up to +20% fatigue or remove up to −10% (flat), once per week per
  muscle, within 7 days of that muscle's last workout.
- **Idle penalty:** each untrained muscle costs 0.5% of current points per
  3 days.
- **Points are hidden when a set is logged;** a player's total never goes
  below 0. When points are revealed is still open.
- **Profile:** wall of honors, username search, profile picture.
- **Gyms** (2026-12-20): every set is stored with its gym. Gyms come from a
  map of real gyms (OpenStreetMap); a player can create a missing one and
  pin it on the map. A global gym points leaderboard adds each member's
  points to their gym.
