# Career basics (game step 2) — design

**Date:** 2026-12-19
**Status:** approved in chat 2026-12-19
**Scope:** `fitness_tracker/` (Flutter app) and `fitness_tracker/supabase/`
(one migration). Builds on the game shell (#224).

## Why

Step 2 of the game build order is "profile basics": body weight, a profile
picture, username search and a wall of honors. In chat the user folded these
into the Game side: the **Players** tab becomes **Career**, where a player
sees their own record (honors, points, PRs), finds other players, and
compares themselves with them. Body weight is needed later for matchmaking,
so the Game side asks for it before it can be used.

## Behaviour

### Career tab (replaces Players)

Navbar label `CAREER`, icon `emoji_events` (outlined when inactive). The page,
top to bottom:

1. **Search bar.** Searches usernames once 2 or more characters are typed,
   300 ms after the last keystroke. Results (photo, username) replace the
   rest of the page while the field has text (one character: "Type at
   least 2 letters"); you are left out of your own results. Clearing the
   field brings the page back. Offline or failed search: "Can't search
   while offline." No results: "No players found." The search treats `_`
   literally (usernames may contain it; it is a wildcard in the server's
   pattern match, so it is escaped).
2. **Your card.** Photo, username, and body weight in the kg/lb setting
   with an eye button that shows or hides it from other players.
   - Tap the photo → bottom sheet: **Choose from gallery** / **Take a
     photo** (and **Remove photo** when one is set). The picked image is
     scaled to at most 512 × 512 px, JPEG quality 85, and uploaded; the
     circle shows its centre (no cropping screen). **Remove photo**
     deletes the stored picture and clears the link.
   - Tap the weight → the weight dialog (below).
3. **Points.** A card showing "—" and "Scoring starts soon" until step 4.
4. **PRs.** Three cards: **Chest**, **Squat**, **Deadlift**, each showing
   the heaviest set as `110 kg × 3` and its date, or "No sets yet".
   **All PRs** opens a list of every exercise you have logged, best set
   each, sorted by exercise name.
5. **Honors.** Empty state: "No honors yet. Win a competition to earn one."

### What a PR is

The heaviest weight lifted in one set, any reps; at equal weight, more reps
win. This is the rule the Log page already uses
(`GetExercisePersonalRecord.beats`).

- **Squat** = the exercise named `Squat`; **Deadlift** = `Deadlift`.
  Exercises are matched by name, ignoring case and surrounding spaces.
- **Chest** = whichever of `Bench Press` and `Incline Dumbbell Press` is
  worth more. Incline dumbbell press is converted with the user's ratio
  **0.75**: the bench-equivalent of a dumbbell set is
  `(2 × weight per dumbbell) / 0.75`, so a pair of 37.5 kg dumbbells equals
  a 100 kg bench. Dumbbell weight is logged per dumbbell. The card shows the
  lift actually done: `Bench press · 100 kg × 5` or
  `Incline DB press · 2 × 40 kg × 8`. A tie goes to bench press.

### Another player's Career

Tapping a search result opens that player's Career, read-only, as a pushed
page over both interfaces (back returns to the search). It shows their photo,
username, weight (or "Hidden" when they hid it), points ("—"), their Chest /
Squat / Deadlift cards and All PRs, and honors (empty). **Each of their PRs
shows yours next to it** ("You: 95 kg × 6"), matched by exercise name; the
Chest card compares the two chest slots. Their PRs come from the server as
of their last sync; failure or offline → "Can't load this player while
offline." with a retry button.

### Body weight

- One number (stored in kg, entered and shown in the kg/lb setting), the
  date it was entered, and a visibility switch (shown by default). Saving a
  weight never changes the switch; only the eye button does.
- Allowed range 30–300 kg (67–661 lb, rounded inwards so both ends are
  accepted), one decimal in the unit it is typed in (180 lb stays 180 lb).
- **Weight gate:** when the weight is missing or was entered more than
  **60 days** ago, the Game interface shows a full-page weight form instead
  of its pages ("Enter your body weight to play. We use it to match you with
  similar players. Update it every two months."). Training is never
  blocked, and the user can still swipe back. Saving it opens the Game
  pages. The check uses the phone's copy first, so it works offline. With
  no fresh phone copy (new install, or stale) the server is asked while the
  Game side shows a spinner; if the server has a fresh weight the pages
  open, otherwise (or offline) the form shows. The age is checked again,
  without the server, each time the Game side comes back into view (a swipe
  back, or reopening the app on it), so an app left open past day 60 shuts
  the pages too. The weight's server calls run one at a time, so a slow
  background refresh can't undo a save made while it was on its way.
- **Weight dialog** (from Career): the same field, pre-filled. Saving
  restarts the 60-day clock, even with an unchanged number.
- Saving needs a connection, like other profile edits; offline shows the
  existing "You're offline — connect to edit your profile." message.

### Training → Profile

The placeholder circle shows the profile photo when one is set (falls back to
the icon on error or offline). Nothing else changes there.

### Incline Dumbbell Press

Added to the default exercise list (chest, front delts, triceps; muscle
factors as Incline Bench Press). New accounts get it with the other defaults.
Existing accounts get it once through a one-time catalog addition (see
Structure); deleting it afterwards is respected.

## Server (Supabase migration `20261219000000_career_basics.sql`)

Also mirrored in `supabase/schema.sql`.

- **`public.player_body_weights`**: `user_id uuid primary key references
  auth.users on delete cascade`, `weight_kg double precision not null check
  (weight_kg between 30 and 300)`, `weighed_at timestamptz not null`,
  `is_visible boolean not null default true`, `updated_at` with the usual
  trigger. RLS: owner-only select/insert/update. Other players never read the
  table directly. A second trigger (`keep_latest_body_weight`) keeps the
  newer weighing when an older save arrives late (the app stops waiting
  after 10 s, but the request can still land); visibility changes still
  apply.
- **`public.player_body_weight(target uuid) returns double precision`**,
  `security definer`, `stable`: the weight when `target` is the caller or the
  row is visible and the target's profile is public; otherwise null.
- **`public.player_records(target uuid)`** returns `(exercise_name text,
  weight double precision, reps integer, performed_at timestamptz)`,
  `security definer`, `stable`: one best set per exercise name (lower-cased,
  trimmed) from the target's `workout_sets` joined to the target's own
  `exercises` (a set may point at any exercise id, and the function reads
  past the exercises' owner-only policy), ordered
  `weight desc, reps desc, performed_at asc`. Returns nothing unless the
  target is the caller or their profile is public. Raw sets are never
  exposed.
- **Storage bucket `avatars`**, public read, at most 2 MB per file, JPEG
  only. Each user has one object, `<user id>/avatar.jpg`; select, insert,
  update and delete on `storage.objects` are allowed only for that exact
  name. Storage needs the select policy too: an upload with upsert and a
  remove both read the row first (without it uploads are refused and
  removes delete nothing). The profile's `avatar_url` stores the public URL
  plus `?v=<upload millis>` so phones fetch the new picture instead of a
  cached one. Anyone can write any address into their own `avatar_url`, so
  the app shows a photo only when the link is that player's own object in
  this project's bucket; any other link is dropped as it arrives.
- Both functions: `grant execute ... to authenticated`, `revoke ... from
  anon, public`, `set search_path = public`.

The migration ships with the PR but runs on the live project only through
the manual **Supabase Deploy** workflow, which the user triggers. The app
must not be installed on the phone before it has run.

## Structure (app)

- **Domain**
  - `BodyWeight` entity (`weightKg`, `weighedAt`, `isVisible`) with
    `isStaleAt(DateTime now)` (missing or older than 60 days).
  - `PersonalRecord` entity (`exerciseName`, `weightKg`, `reps`,
    `performedAt`) and a pure `CareerRecords` helper: canonical name
    matching, the Chest/Squat/Deadlift picks, the 0.75 dumbbell conversion.
  - `BodyWeightRepository`: `getCached(userId)`, `fetch(userId)`,
    `save(userId, BodyWeight)`, `setVisible(userId, bool)`,
    `fetchVisibleKgFor(userId)`.
  - `PlayerRecordsRepository`: `fetchFor(userId)` (server function).
  - `AvatarRepository`: `upload(userId, bytes)` → URL, `remove(userId)`.
  - `PhotoPicker` service interface (`pickFromGallery()`, `takePhoto()` →
    bytes or null), implemented with `image_picker` in `lib/data/`.
  - Use case `GetPersonalRecords`: the signed-in user's best set per
    exercise from the phone's sets and exercises (no server).
  - `UserProfileRepository` gains `watchOwnProfile()`, a stream that fires
    after the signed-in user's own profile is saved, so Training's Profile
    picks up a new photo set from Career.
- **Data**: Supabase datasources for body weight, records and avatar
  storage, with no-op versions when Supabase is off (the existing
  `RemoteSyncRuntimePolicy` pattern). The weight's phone copy is one
  `app_metadata` JSON entry (`session.body_weight`, keyed with the user id
  like the cached profile) and is cleared on sign-out with it.
- **Application** (`lib/features/game/application/`):
  - `BodyWeightCubit`: phone copy then server; `save`, `setVisible`;
    exposes whether the gate is shut. Provided above the Game interface in
    `BottomNavigation`, shared by the gate and Career.
  - `CareerCubit`: own profile, PRs (reloaded when the tab is entered, and
    when the Game side comes back into view with Career open), photo
    change/remove.
  - `PlayerSearchCubit`: debounced search, excludes self.
  - `PlayerCareerCubit`: another player's profile, visible weight and
    records, plus the signed-in user's PRs for the "You:" column.
- **Presentation**: `CareerPage` (replaces `PlayersPage`), `AllRecordsPage`,
  `PlayerCareerPage` (pushed with `PlayerCareerPage.route(player)`; no named
  route is needed since search and the page are both in the game feature),
  `BodyWeightGatePage`, the weight dialog and photo sheet. Strings in
  `GameStrings`. `ProfileCubit` subscribes to `watchOwnProfile()`; the
  Profile header shows `avatarUrl`.
- **DI**: `lib/injection/modules/register_game_module.dart`; cubits are
  factories. `state.json` and `fitness_tracker/CLAUDE.md` updated.
- **Catalog addition:** `SeedExercises` gains a one-time step keyed by a new
  catalog flag (`exercises:additions-2026-12`): for accounts already
  initialised, it inserts any of the newly added defaults missing by
  canonical name, then sets the flag.
- **Dependency:** `image_picker`. No new Android permission (the system
  photo picker and camera app are used). iOS `Info.plist` gets
  `NSPhotoLibraryUsageDescription` and `NSCameraUsageDescription` so the
  iOS scaffold won't crash later.

## Error handling

- Every server call goes through the existing guards and returns a
  `Failure`; network failures show the offline wording, others the failure
  message, in the Game interface's own snackbar messenger.
- Photo upload failure leaves the old photo; a picker cancel does nothing; a
  picker that fails (no camera, unreadable file) shows "Couldn't open the
  photo." The photo link is saved on its own (only `avatar_url` is
  updated), so a rename made meanwhile on Training or another phone is
  kept. If a first photo uploads but its link can't be saved, the file is
  removed again (otherwise nobody could see or remove it).
- Profile reads that were on their way while a save landed are dropped,
  in Career, Training's Profile and the phone copy, so they can't put the
  old profile back.
- `player_records` returning nothing for a private profile shows the same
  empty PR cards as a player with no sets.

## Testing

- Unit: `CareerRecords` (name matching, 0.75 conversion and its tie rule,
  missing lifts), `BodyWeight.isStaleAt` at 59/60/61 days, `GetPersonalRecords`
  (ties by reps), the catalog addition (runs once, respects deletion).
- Repository/datasource tests for the weight cache (wrong user id → null,
  cleared on sign-out) and the search's `%`/`_` escaping.
- Cubit tests (`bloc_test`) for all four cubits, including offline.
- Widget tests through the real `BottomNavigation`: the gate shows for a
  missing and a stale weight and not for a fresh one; Training stays
  usable behind it; Career renders the cards, search results replace the
  page, a result opens `PlayerCareerPage`; the navbar shows `CAREER`.
- SQL: the migration is checked against a local Supabase stack if Docker is
  available, else reviewed by hand (no local stack on this machine today).
- Manual on the phone after the migration is deployed: set weight, pass the
  gate, set and remove a photo, see it on Training's Profile, search the
  second account, compare PRs.

## Out of scope

Points and scoring (step 4), honors data (step 5), parties and invites,
leaderboard data, weigh-in history, photo cropping, moderation, private
profiles UI (`is_public` stays true for everyone).
