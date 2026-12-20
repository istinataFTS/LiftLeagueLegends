# Career Basics Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. (This project's owner wants it executed inline, no subagents.)

**Goal:** Replace the Players tab with Career (your photo, weight, points placeholder, Chest/Squat/Deadlift PRs, all PRs, empty honors, username search, other players' Careers with your PRs beside theirs), and gate the Game side behind a body weight no older than 60 days.

**Architecture:** One Supabase migration adds an owner-only body-weight table, two `security definer` read functions (visible weight, best set per exercise) and a public `avatars` bucket. The app gets domain entities and repositories for body weight, player records and avatars, a pure `CareerRecords` helper for the PR picks, four cubits in `lib/features/game/application/`, and the Career pages. Your own PRs come from the phone; other players' from the server function.

**Tech Stack:** Flutter 3.35.7, flutter_bloc, get_it, dartz, supabase_flutter 2.x, image_picker, flutter_test + mocktail + bloc_test.

**Spec:** `docs/superpowers/specs/2026-12-19-career-basics-design.md`

## Global Constraints

- All app commands run from `fitness_tracker/`.
- Weight stored in kg; entered/shown in the kg/lb setting (`SettingsScope.weightUnitOf`, `WeightUnitUtils`). Range 30–300 kg, one decimal. Stale after **60 days**.
- PR = heaviest weight in one set, more reps break a tie (`GetExercisePersonalRecord.beats`). Names matched with `DeterministicCatalogId.canonicalName`.
- Chest = `Bench Press` vs `Incline Dumbbell Press` by bench-equivalent; dumbbell bench-equivalent = `2 × weight / 0.75`; tie → bench.
- Search: ≥2 characters, 300 ms debounce, `%`, `_` and `\` escaped, self excluded.
- Photo: ≤512×512, JPEG quality 85, path `<uid>/avatar.jpg`, URL stored with `?v=<millis>`.
- Deep Mist styling only (`LiftColors`, `LiftText`, `LiftShape`); reuse `GamePageFrame`, `GameSectionLabel`, `GamePanel`. Strings in `GameStrings`.
- Conventions (`dart run tool/check_conventions.dart`): presentation never imports `lib/data/`; no cross-feature presentation imports (use `AppRoutes`); cubits `registerFactory`; no `print`; no anchorless TODO.
- Before each commit: `dart format lib test`, `dart run tool/check_conventions.dart`, `flutter analyze --no-fatal-infos` on touched files. Commit messages end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Tests pump by hand in navigation tests (`pumpAndSettle` never returns there: HomePage spins).
- sqflite tests need `LD_LIBRARY_PATH` with an unversioned `libsqlite3.so` symlink (see project notes).

---

### Task 1: Server migration

> **Changed after review (2026-12-19):** the avatars policies below were
> refused by Storage (an upsert upload and a remove both need a select
> policy). The migration now allows select/insert/update/delete only on
> `<uid>/avatar.jpg` and limits the bucket to 2 MB JPEG; see the spec's
> Server section for the current rules.

**Files:**
- Create: `supabase/migrations/20261219000000_career_basics.sql`
- Modify: `supabase/schema.sql` (append the same objects)

**Interfaces (Produces, used by Tasks 5–6):**
- Table `public.player_body_weights(user_id uuid pk, weight_kg double precision, weighed_at timestamptz, is_visible boolean, updated_at timestamptz)`.
- RPC `player_body_weight(target uuid) → double precision | null`.
- RPC `player_records(target uuid) → setof (exercise_name text, weight double precision, reps integer, performed_at timestamptz)`.
- Storage bucket `avatars` (public read; owner-folder writes).

- [ ] **Step 1:** Write the migration:

```sql
-- Career basics (game step 2): body weight, other players' PRs, avatars.

create table if not exists public.player_body_weights (
  user_id    uuid             primary key references auth.users(id) on delete cascade,
  weight_kg  double precision not null check (weight_kg between 30 and 300),
  weighed_at timestamptz      not null,
  is_visible boolean          not null default true,
  updated_at timestamptz      not null default now()
);

drop trigger if exists trg_player_body_weights_updated_at on public.player_body_weights;
create trigger trg_player_body_weights_updated_at
  before update on public.player_body_weights
  for each row execute function public.set_updated_at();

alter table public.player_body_weights enable row level security;

drop policy if exists "player_body_weights: owner select" on public.player_body_weights;
create policy "player_body_weights: owner select"
  on public.player_body_weights for select to authenticated
  using (user_id = auth.uid());
drop policy if exists "player_body_weights: owner insert" on public.player_body_weights;
create policy "player_body_weights: owner insert"
  on public.player_body_weights for insert to authenticated
  with check (user_id = auth.uid());
drop policy if exists "player_body_weights: owner update" on public.player_body_weights;
create policy "player_body_weights: owner update"
  on public.player_body_weights for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Another player's weight, only when they show it and their profile is public.
create or replace function public.player_body_weight(target uuid)
returns double precision
language sql stable security definer set search_path = public
as $$
  select w.weight_kg
  from public.player_body_weights w
  join public.user_profiles p on p.id = w.user_id
  where w.user_id = target
    and (target = auth.uid() or (w.is_visible and p.is_public));
$$;

-- A player's best set per exercise name: heaviest, then most reps, then
-- earliest. Raw sets are never returned.
create or replace function public.player_records(target uuid)
returns table (exercise_name text, weight double precision, reps integer, performed_at timestamptz)
language sql stable security definer set search_path = public
as $$
  select distinct on (lower(btrim(e.name)))
         btrim(e.name), s.weight, s.reps, s.performed_at
  from public.workout_sets s
  join public.exercises e on e.id = s.exercise_id
  where s.user_id = target
    and (target = auth.uid()
         or exists (select 1 from public.user_profiles p
                    where p.id = target and p.is_public))
  order by lower(btrim(e.name)), s.weight desc, s.reps desc, s.performed_at asc;
$$;

revoke all on function public.player_body_weight(uuid) from public, anon;
revoke all on function public.player_records(uuid) from public, anon;
grant execute on function public.player_body_weight(uuid) to authenticated;
grant execute on function public.player_records(uuid) to authenticated;

insert into storage.buckets (id, name, public)
values ('avatars', 'avatars', true)
on conflict (id) do nothing;

drop policy if exists "avatars: owner insert" on storage.objects;
create policy "avatars: owner insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "avatars: owner update" on storage.objects;
create policy "avatars: owner update" on storage.objects for update to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "avatars: owner delete" on storage.objects;
create policy "avatars: owner delete" on storage.objects for delete to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
```

- [ ] **Step 2:** Append the same objects (without `if exists` noise where `schema.sql` style differs) to `supabase/schema.sql` under a `-- player_body_weights` header, matching its comment style.
- [ ] **Step 3:** Check: `which supabase docker`. If a local stack can run, `supabase start && supabase db reset` and call both functions; else review by hand against the existing tables (column names `workout_sets.user_id/exercise_id/weight/reps/performed_at`, `exercises.name`, `user_profiles.is_public`).
- [ ] **Step 4:** Commit `feat(server): body weight, player records and avatars for Career`.

### Task 2: Career domain — entities and the PR picks

**Files:**
- Create: `lib/domain/entities/body_weight.dart`, `lib/domain/entities/personal_record.dart`, `lib/domain/entities/career_records.dart`
- Test: `test/domain/entities/body_weight_test.dart`, `test/domain/entities/career_records_test.dart`

**Interfaces (Produces):**
```dart
class BodyWeight extends Equatable {
  const BodyWeight({required this.weightKg, required this.weighedAt, this.isVisible = true});
  static const Duration maxAge = Duration(days: 60);
  static const double minKg = 30, maxKg = 300;
  bool isStaleAt(DateTime now); // now.difference(weighedAt) > maxAge
  BodyWeight copyWith({double? weightKg, DateTime? weighedAt, bool? isVisible});
}
class PersonalRecord extends Equatable {
  const PersonalRecord({required this.exerciseName, required this.weightKg, required this.reps, required this.performedAt});
  static bool beats(PersonalRecord candidate, PersonalRecord? record); // heavier, then more reps
}
enum CareerLift { chest, squat, deadlift }
class CareerRecords {
  CareerRecords(List<PersonalRecord> records); // keyed by canonical name
  static const String benchPress = 'Bench Press', inclineDumbbellPress = 'Incline Dumbbell Press', squat = 'Squat', deadlift = 'Deadlift';
  static const double inclineDumbbellRatio = 0.75;
  static double benchEquivalentKg(PersonalRecord r); // dumbbell: 2*w/0.75, else w
  PersonalRecord? forLift(CareerLift lift); // chest: higher bench-equivalent, tie → bench
  PersonalRecord? forExercise(String name); // canonical-name lookup
  List<PersonalRecord> get all; // sorted by exercise name, case-insensitive
  static bool isDumbbellPress(PersonalRecord r);
}
```

- [ ] **Step 1:** Tests: `isStaleAt` false at 59 days and exactly 60 days, true at 60 days + 1 minute; `CareerRecords`: `forLift(squat)` matches `"  squat "`; chest picks bench 100×5 over incline DB 37×8 (98.7 eq), picks incline DB 40×8 (106.7 eq) over bench 100; tie (bench 100 vs DB 37.5) → bench; only DB logged → DB; none → null; `all` sorted; duplicates by canonical name keep the better (`beats`).
- [ ] **Step 2:** Run `flutter test test/domain/entities/body_weight_test.dart test/domain/entities/career_records_test.dart` — fails (files missing).
- [ ] **Step 3:** Implement the three files (pure Dart, `Equatable`, no Flutter imports).
- [ ] **Step 4:** Run the tests — pass.
- [ ] **Step 5:** Commit `feat(game): body weight and career record picks`.

### Task 3: Incline Dumbbell Press, also for existing accounts

**Files:**
- Modify: `lib/core/constants/default_exercises_data.dart` (add after Incline Bench Press: `name: 'Incline Dumbbell Press', muscleGroups: ['chest', 'shoulder', 'triceps'], category: 'chest'`; add `static const List<String> additions2026_12 = <String>['Incline Dumbbell Press'];`)
- Modify: `lib/core/constants/exercise_muscle_factors_data.dart` (same factors as Incline Bench Press)
- Modify: `lib/domain/usecases/exercises/seed_exercises.dart`
- Test: `test/domain/usecases/exercises/seed_exercises_test.dart` (extend)

**Interfaces:** `SeedExercises.catalogAdditionsFlag = 'exercises:additions-2026-12'`.

- [ ] **Step 1:** Tests (with a fake `CatalogInitFlagRepository`): (a) account initialised, additions flag unset, catalog lacks the exercise → inserts exactly `Incline Dumbbell Press` with the deterministic id, sets the additions flag; (b) additions flag set → inserts nothing even though it is missing (deletion respected); (c) a full seed of a new account sets both flags; (d) already present by canonical name (`incline dumbbell press`) → no insert, flag set.
- [ ] **Step 2:** Run — fails.
- [ ] **Step 3:** In `call`, when the `exercises` flag is set, run `_applyCatalogAdditions(ownerUserId)` instead of returning 0. It returns 0 when the additions flag is set; otherwise loads all exercises, inserts the missing `additions2026_12` entries from `getDefaultExercises()` by canonical name, marks the flag, returns the count. `_seedDefaultExercises` and `_selfHealMissingDefaults` also mark the additions flag when they mark `exercises`. Keep the existing logging style.
- [ ] **Step 4:** Run the seed tests and `test/core/constants/` (factor/default data consistency tests if present) — pass.
- [ ] **Step 5:** Commit `feat(library): add Incline Dumbbell Press to the default exercises`.

### Task 4: Your PRs from the phone

**Files:**
- Create: `lib/domain/usecases/workout_sets/get_personal_records.dart`
- Test: `test/domain/usecases/workout_sets/get_personal_records_test.dart`

**Interfaces:**
- Consumes: `WorkoutSetRepository.getAllSets()`, `ExerciseRepository.getAllExercises()`, `PersonalRecord`.
- Produces: `class GetPersonalRecords { const GetPersonalRecords({required WorkoutSetRepository workoutSetRepository, required ExerciseRepository exerciseRepository}); Future<Either<Failure, List<PersonalRecord>>> call(); }` — one record per exercise that has sets, named by the exercise's name; sets whose exercise is unknown are skipped.

- [ ] **Step 1:** Tests with mocked repositories: best set per exercise (weight, then reps); unknown exercise skipped; a failure from either repository is returned as `Left`.
- [ ] **Step 2:** Run — fails. **Step 3:** Implement (one pass over sets, `PersonalRecord.beats`). **Step 4:** Pass.
- [ ] **Step 5:** Register as lazy singleton in `register_workout_module.dart` next to `GetExercisePersonalRecord`. Commit `feat(game): personal records for every exercise`.

### Task 5: Body weight data

**Files:**
- Create: `lib/domain/repositories/body_weight_repository.dart`
- Create: `lib/data/datasources/remote/body_weight_remote_datasource.dart` (interface), `supabase_body_weight_remote_datasource.dart`, `noop_body_weight_remote_datasource.dart`
- Create: `lib/data/repositories/body_weight_repository_impl.dart`
- Modify: `lib/core/constants/app_metadata_keys.dart` (`cachedBodyWeight = 'session.body_weight'`)
- Modify: `lib/data/repositories/app_session_repository_impl.dart` (`clearSession` deletes `cachedBodyWeight`)
- Test: `test/data/repositories/body_weight_repository_impl_test.dart`, extend `test/data/repositories/app_session_repository_impl_test.dart`

**Interfaces (Produces):**
```dart
abstract class BodyWeightRepository {
  Future<Either<Failure, BodyWeight?>> getCached(String userId); // phone only
  Future<Either<Failure, BodyWeight?>> fetch(String userId);     // server, caches own
  Future<Either<Failure, BodyWeight>> save(String userId, BodyWeight weight);
  Future<Either<Failure, BodyWeight>> setVisible(String userId, bool isVisible);
  Future<Either<Failure, double?>> fetchVisibleKgFor(String userId); // RPC player_body_weight
}
```
Remote datasource: `fetchOwn(userId)` (select from `player_body_weights`), `upsert(userId, BodyWeight)` (`weighed_at` UTC ISO), `updateVisibility(userId, bool)` (update … select single), `fetchVisibleKg(userId)` (`client.rpc('player_body_weight', params: {'target': userId})`), all inside `RemoteDatasourceGuard.run`. Cache JSON: `{user_id, weight_kg, weighed_at, is_visible}`.

- [ ] **Step 1:** Repository tests (mock remote + mock `AppMetadataLocalDataSource`): `getCached` returns null for another user's copy; `fetch`/`save`/`setVisible` write the cache; a `NetworkSyncException` from save becomes a `NetworkSyncFailure` and leaves the cache untouched. Session test: `clearSession` deletes `session.body_weight`.
- [ ] **Step 2:** Run — fails. **Step 3:** Implement following `UserProfileRepositoryImpl`. **Step 4:** Pass.
- [ ] **Step 5:** Commit `feat(game): body weight storage with a phone copy`.

### Task 6: Player records, avatars and the photo picker

**Files:**
- Create: `lib/domain/repositories/player_records_repository.dart`, `lib/domain/repositories/avatar_repository.dart`, `lib/domain/services/photo_picker.dart`
- Create: `lib/data/datasources/remote/player_records_remote_datasource.dart` (+ supabase, noop), `lib/data/datasources/remote/avatar_remote_datasource.dart` (+ supabase, noop)
- Create: `lib/data/repositories/player_records_repository_impl.dart`, `lib/data/repositories/avatar_repository_impl.dart`, `lib/data/services/image_picker_photo_picker.dart`
- Modify: `lib/data/datasources/remote/remote_datasource_guard.dart` (map `StorageException` → `RemoteSyncException`)
- Modify: `pubspec.yaml` (`image_picker`), `ios/Runner/Info.plist` (`NSPhotoLibraryUsageDescription`, `NSCameraUsageDescription`)
- Test: `test/data/repositories/player_records_repository_impl_test.dart`, `test/data/repositories/avatar_repository_impl_test.dart`, extend `test/data/datasources/remote/remote_datasource_guard_test.dart` if it exists

**Interfaces (Produces):**
```dart
abstract class PlayerRecordsRepository { Future<Either<Failure, List<PersonalRecord>>> fetchFor(String userId); }
abstract class AvatarRepository {
  Future<Either<Failure, String>> upload(String userId, Uint8List jpegBytes); // returns public URL + ?v=millis
  Future<Either<Failure, void>> remove(String userId);
}
abstract class PhotoPicker { Future<Uint8List?> pickFromGallery(); Future<Uint8List?> takePhoto(); } // null = cancelled
```
Supabase avatar datasource: `storage.from('avatars').uploadBinary('$uid/avatar.jpg', bytes, fileOptions: FileOptions(contentType: 'image/jpeg', upsert: true))`, `getPublicUrl(...)`, `remove([...])`. `ImagePickerPhotoPicker` uses `ImagePicker().pickImage(source:, maxWidth: 512, maxHeight: 512, imageQuality: 85)` then `readAsBytes()`.

- [ ] **Step 1:** Tests: records repo maps rows to `PersonalRecord` and network errors to `NetworkSyncFailure`; avatar repo appends `?v=` with an injected clock; guard maps `StorageException`.
- [ ] **Step 2:** `flutter pub add image_picker` (pick the newest version that resolves with Flutter 3.35.7). Run tests — fail. **Step 3:** Implement. **Step 4:** Pass.
- [ ] **Step 5:** Commit `feat(game): player records, avatar upload and photo picking`.

### Task 7: Own-profile changes, search escaping, Profile photo

**Files:**
- Modify: `lib/domain/repositories/user_profile_repository.dart` (`Stream<UserProfile> watchOwnProfile();`)
- Modify: `lib/data/repositories/user_profile_repository_impl.dart` (broadcast controller fed by `_cacheIfSignedInUser`)
- Modify: `lib/data/datasources/remote/supabase_user_profile_remote_datasource.dart` (escape `\`, `%`, `_` in the `ilike` pattern)
- Modify: `lib/features/profile/application/profile_cubit.dart` (subscribe; apply when it is the session user)
- Modify: `lib/features/profile/presentation/widgets/profile_content.dart` + `models/profile_view_data.dart` + mapper (avatar URL → `ClipOval(Image.network(..., fit: BoxFit.cover, errorBuilder: → icon))`)
- Tests: extend `test/data/repositories/user_profile_repository_impl_test.dart`, `test/features/profile/application/profile_cubit_test.dart`, profile widget test; add a datasource escaping test (pure helper `escapeLikePattern(String)` in the datasource file, tested directly)

- [ ] **Step 1:** Tests: `upsertProfile` for the signed-in user emits on `watchOwnProfile`, another user's doesn't; `ProfileCubit` updates `userProfile` on an emission for the session user and ignores others; `escapeLikePattern('a_b%c\\')` → `a\_b\%c\\\\`; Profile header shows an `Image` when `avatarUrl` is set and the person icon when not.
- [ ] **Step 2:** Run — fail. **Step 3:** Implement; cancel the subscription in `close()`. **Step 4:** Pass (whole `test/features/profile/`).
- [ ] **Step 5:** Commit `feat(profile): show the profile photo and follow own-profile changes`.

### Task 8: Game cubits and DI

**Files:**
- Create: `lib/features/game/application/body_weight_cubit.dart`, `career_cubit.dart`, `player_search_cubit.dart`, `player_career_cubit.dart`
- Create: `lib/injection/modules/register_game_module.dart`; modify `lib/injection/injection_container.dart`
- Modify: `lib/app/auth_session_shell.dart` (provide `BodyWeightCubit`, `CareerCubit`, `PlayerSearchCubit`)
- Tests: `test/features/game/application/*_cubit_test.dart` (4 files)

**Interfaces (Produces):**
```dart
enum BodyWeightStatus { loading, needed, ready }
class BodyWeightState { BodyWeightStatus status; BodyWeight? weight; bool isSaving; String? errorMessage; }
class BodyWeightCubit { load(); Future<bool> save(double weightKg); Future<void> setVisible(bool); clearError(); }
  // load: cached fresh → ready; else loading, fetch; fresh → ready, else needed (offline too).
  // Needs AppSessionRepository for the user id, BodyWeightRepository, `DateTime Function() now`.
class CareerState { UserProfile? profile; CareerRecords records; bool isUpdatingPhoto; String? errorMessage; }
class CareerCubit { load(); Future<void> reloadRecords(); Future<void> changePhoto(Uint8List bytes); Future<void> removePhoto(); clearError(); }
  // profile from UserProfileRepository (cached, then remote) + watchOwnProfile; photo: AvatarRepository then upsertProfile(avatarUrl).
enum PlayerSearchStatus { idle, tooShort, searching, results, empty, offline, error }
class PlayerSearchState { String query; PlayerSearchStatus status; List<UserProfileSummary> results; }
class PlayerSearchCubit { void queryChanged(String text); void clear(); } // Timer debounce 300 ms, drops stale responses
class PlayerCareerState { bool isLoading; UserProfileSummary/UserProfile? player; double? visibleWeightKg; CareerRecords theirs; CareerRecords mine; String? errorMessage; }
class PlayerCareerCubit { Future<void> load(String userId); }
```
Offline wording: `ProfileCubit.offlineEditMessage` for saves; `GameStrings.searchOffline`, `GameStrings.playerOffline` for reads.

- [ ] **Step 1:** `bloc_test`s: weight — fresh cache → ready without a server call; stale cache + fresh server → ready; none + network failure → needed; save success → ready and `isSaving` false; save offline → error message, status unchanged. Career — cached then remote profile; changePhoto uploads then saves URL; upload failure keeps old photo and sets error. Search — 1 char → tooShort, no call; 2 chars after 300 ms → one call; self removed; a slow older response doesn't overwrite a newer query; network failure → offline. Player career — loads profile, weight, their records, my records; network failure → error.
- [ ] **Step 2:** Run — fail. **Step 3:** Implement and register (factories; `PhotoPicker`/repos lazy singletons with the `RemoteSyncRuntimePolicy` Supabase/no-op switch). **Step 4:** Pass; `dart run tool/check_conventions.dart` passes.
- [ ] **Step 5:** Commit `feat(game): career, body weight, search and player cubits`.

### Task 9: Career page, weight gate and the CAREER tab

**Files:**
- Create: `lib/features/game/presentation/pages/career_page.dart`, `widgets/career_player_card.dart`, `widgets/career_record_card.dart`, `widgets/body_weight_dialog.dart`, `widgets/photo_source_sheet.dart`, `pages/body_weight_gate_page.dart`
- Delete: `lib/features/game/presentation/pages/players_page.dart`
- Modify: `lib/features/game/game.dart`, `game_strings.dart`, `lib/core/constants/app_strings.dart` (`navCareer = 'Career'`, drop `navPlayers`), `lib/presentation/navigation/shell_destinations.dart` (`emoji_events`), `lib/presentation/navigation/bottom_navigation.dart` (game page 3 = `CareerPage`; the game `InterfaceShell` wrapped in a `BlocBuilder<BodyWeightCubit>` that shows the spinner / `BodyWeightGatePage` / the shell; `load()` when the Game interface is first shown; `CareerCubit.reloadRecords()` when Career is entered)
- Tests: `test/features/game/presentation/career_page_test.dart`, update `game_pages_test.dart`, `bottom_navigation_test.dart`, `lift_bottom_nav_test.dart`

- [ ] **Step 1:** Widget tests: navbar shows `CAREER`, not `PLAYERS`; gate shows for needed, spinner for loading, Play for ready; swiping back to Training works while gated; gate save calls `save` with kg converted from lb when the unit is lb; Career shows the three PR cards (`Bench press · 100 kg × 5`, `No sets yet`), points `—`, honors empty text; typing 2+ letters shows results instead of the cards; eye button calls `setVisible(false)`; tapping the photo opens the sheet with Remove only when a photo is set.
- [ ] **Step 2:** Run — fail. **Step 3:** Implement. **Step 4:** Pass, including all of `test/presentation/navigation/` and `test/features/game/`.
- [ ] **Step 5:** Commit `feat(game): Career tab and the body weight gate`.

### Task 10: Another player's Career and All PRs

**Files:**
- Create: `lib/features/game/presentation/pages/player_career_page.dart`, `pages/all_records_page.dart`
- (Done instead: `PlayerCareerPage.route` / `AllRecordsPage.route`, pushed inside the game feature; no named routes needed.)
- Tests: `test/features/game/presentation/player_career_page_test.dart`, `all_records_page_test.dart`, router test if one covers routes

- [ ] **Step 1:** Tests: player page shows their username, `Hidden` when weight is null, their chest card with `You: 95 kg × 6` beside it, the offline error with Retry calling `load` again; all-records page lists every record sorted, and in comparison mode shows the "You" column; tapping a search result pushes `AppRoutes.playerCareer` with the user id.
- [ ] **Step 2:** Run — fail. **Step 3:** Implement (`PlayerCareerPage` creates its cubit via `di.sl<PlayerCareerCubit>()..load(userId)`). **Step 4:** Pass.
- [ ] **Step 5:** Commit `feat(game): view another player's Career`.

### Task 11: Notes, full check, preview

**Files:** `.claude/memory/state.json` (game: blocs, repositories, use cases, module, notes; profile fingerprint), `fitness_tracker/CLAUDE.md` if the feature list text changes, `../.claude/memory/project-memory.md` (step 1 merged as `ce5ec98`; step 2 on `feat/career-basics`; deploy the migration before installing).

- [ ] **Step 1:** `dart run tool/check_state_freshness.dart`; paste fingerprints.
- [ ] **Step 2:** Full run: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze --no-fatal-infos`, `dart run tool/check_conventions.dart`, `dart run tool/check_state_freshness.dart`, `flutter test`.
- [ ] **Step 3:** Browser preview (scratch worktree, mock cubits): gate, Career, search results, another player's Career. Fix layout bugs found.
- [ ] **Step 4:** Fresh-eyes review of the whole diff; commit `docs: career basics notes`.
- [ ] **Step 5:** Ask the user before pushing / opening the PR and before running the Supabase Deploy workflow; install on the phone only after the migration is live.
