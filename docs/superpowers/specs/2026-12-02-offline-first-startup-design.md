# Offline-first startup and fast data — design

**Date:** 2026-12-02
**Status:** sections 1–5 approved 2026-12-02; section 6 (fast data) approved in scope 2026-12-02
**Scope:** `fitness_tracker/` (Flutter app). No Supabase schema or migration changes.

## Problem

A signed-in user cannot reliably open the app without a working connection to
Supabase. The data layer is already offline-capable (SQLite, sync queue,
union-merge that never drops local rows), but the path from launch to the first
screen is not:

1. **Identity is decided by Supabase only.** `AppSessionRepositoryImpl.getCurrentSession`
   returns the gotrue in-memory `auth.currentUser` when remote auth is configured
   (always, in production builds) and throws `MissingUserContextException` when it
   is null. The locally persisted `session.user` row in `app_metadata` is ignored.
   gotrue drops its session when a token refresh gets a non-5xx error (revoked
   refresh token, paused/misconfigured project). The user then lands on
   `SignInPage`, which cannot work offline.
2. **The splash waits on a network call with no timeout.** `ProfileCubit._loadProfile`
   awaits `UserProfileRepository.getProfile` (PostgREST, remote-only) before it
   emits `hasLoaded: true`. On Wi-Fi without internet, or a server that never
   answers, `AuthGate` shows `AuthLoadingView` indefinitely. With an expired
   access token it first spends about 6 s in gotrue's refresh retry loop.
3. **No server request has a timeout.** `AppConstants.networkTimeout` exists and is
   unused. `remoteThenLocal` reads in repositories wait on the server before
   falling back to SQLite.
4. **Offline sign-out fails halfway.** gotrue's `signOut()` removes the local
   session *before* the network call, then the network call throws.
   `SessionSyncServiceImpl.signOut` treats that as failure and never clears the
   app's own session, leaving the two out of step.

Verified against `supabase_flutter` 2.12.0 / `gotrue` 2.18.0 source. `Supabase.initialize`
does **not** block on the network: it restores the persisted session with
`setInitialSession` and runs `recoverSession()` un-awaited.

## Decisions (from chat)

- Offline use is for **signed-in users**. The first sign-in still needs internet.
  Guest mode stays removed.
- If the server rejects the login, the user **stays in the app** with local data.
  Sync pauses and a "Sign in again to sync" notice appears. Only the user's own
  Sign out leads to `SignInPage`.

## Design

### 1. Identity comes from the phone

`AppSessionRepositoryImpl.getCurrentSession`:

| gotrue `currentUser` | local `session.user` | Result |
|---|---|---|
| present | any | `AppSession(user: remoteUser, needsReauthentication: false)` — unchanged |
| null | present | `AppSession(user: localUser, needsReauthentication: true)` — **new** |
| null | absent | `MissingUserContextException` — unchanged (→ `SignInPage`) |
| remote not configured | present | `AppSession(user: localUser, needsReauthentication: false)` — unchanged |

- `AppSession` gets `final bool needsReauthentication` (default `false`, included in `props`/`copyWith`).
- `session.user` is written at every sign-in (`startAuthenticatedSession`) and
  deleted only by `clearSession` (user sign-out). No migration needed: every
  existing signed-in install already has it.
- The existing test "returns SessionLookupFailure when remote is configured but
  signed out" changes meaning. With a local user present it now returns the
  local session flagged `needsReauthentication`. A new test covers "remote null +
  local null → failure".

### 2. Fast start; profile from a phone copy

- `ProfileCubit._loadProfile` emits `session` + `hasLoaded: true` as soon as the
  local session lookup returns. The profile no longer gates the splash.
- The profile is loaded in two steps after that:
  1. `UserProfileRepository.getCachedProfile(userId)` (new; SQLite) → emit it.
  2. `getProfile(userId)` (remote) in the background → on success emit it and
     write it to the cache. The emit is applied only if `state.session?.user.id`
     still equals `userId`, so a late response can't resurrect a signed-out
     session or show the wrong account.
- Cache: one `app_metadata` JSON entry, key `AppMetadataKeys.cachedUserProfile`
  (`session.user_profile`). It holds the signed-in user's own profile, serialized
  with `SupabaseUserProfileDto`. `UserProfileRepositoryImpl` writes it whenever
  `getProfile`/`upsertProfile` returns the profile whose id matches the cached
  session user. `AppSessionRepositoryImpl.clearSession` deletes it.
  `getCachedProfile` returns `null` when the stored id doesn't match.
- `refreshProfile` follows the same rule. It no longer clears the session when
  the server is unreachable.
- Profile editing stays online-only. When it fails with a network error, the
  message reads "You're offline — connect to edit your profile."

### 3. Ten-second limit on server requests

- `RemoteDatasourceGuard.run` wraps the action in
  `.timeout(AppConstants.remoteRequestTimeout)` = 10 s. It replaces the unused
  `networkTimeout` constant. `TimeoutException` already maps to
  `NetworkSyncException`, which every `remoteThenLocal` read already treats as
  "fall back to local".
- A timed-out write is safe: the row stays `pendingUpload` and is re-pushed by id
  (upsert) on the next sync.
- Screen reads no longer touch the server at all (section 6.1), so the limit
  only affects sync, sign-in, profile, and write uploads, which all run in the
  background.

### 4. Lost login: stay in, ask to sign in again

- `SyncOrchestratorImpl` / `RemoteSyncAvailability`: sync is **skipped** (not
  failed) with reason `sign in again to sync` when `session.needsReauthentication`.
  This happens before any remote call, so no push or pull runs with the anon key.
- Live detection: `AuthRemoteDataSource` gains `Stream<void> get onAuthStateChanged`.
  The Supabase implementation maps `client.auth.onAuthStateChange` events
  `signedIn`, `signedOut`, `tokenRefreshed`, `userUpdated`; the Noop
  implementation returns an empty stream. `AppSessionRepository` exposes it as
  `Stream<void> watchSessionChanges()`.
- `ProfileCubit` subscribes and re-runs the local session lookup, so the notice
  appears or disappears without a restart. Events are ignored while
  `ProfileCubit.signOut` is in progress (the user's own sign-out also emits
  gotrue `signedOut`).
- UI: `ReauthBanner` (new, `lib/app/`) wraps `BottomNavigation` inside the
  authenticated child. When `ProfileState.session?.needsReauthentication` is
  true, it shows one slim Deep Mist row: cloud-off icon, "Sign in again to sync",
  and a "Sign in" button.
- The button pushes `AppRoutes.signIn` with the session email as an argument.
  `SignInPage` gains an optional `lockedEmail`. When set, the email field is
  pre-filled and read-only, so the re-sign-in can't silently switch accounts.
  `SignInPage` already pops itself on success when it was pushed.
- After the re-sign-in, the existing `establishAuthenticatedSession` path runs.
  The initial cloud migration marks local-only/errored rows `pendingUpload`,
  pulls (the merge keeps local pending edits), then pushes. `onSessionEstablished`
  reloads `ProfileCubit` and the notice disappears. The user id is unchanged, so
  `AuthSessionShell` does not rebuild.

### 5. Sign-out works offline and warns about unsynced changes

- `SessionSyncServiceImpl.signOut`: any error from `authRemoteDataSource.signOut()`
  is logged as a warning and sign-out **continues**: clear the session, clear the
  owner's local data. gotrue has already removed its local session by then; the
  remote call only revokes the refresh token server-side.
- New `SessionSyncService.countUnsyncedChanges()` (returns `int`) = pending rows
  from `getPendingSyncSets`, `getPendingSyncMeals`, `getPendingSyncLogs`,
  `getPendingSyncExercises` + `pending_sync_deletes` entries.
  `ProfileCubit.countUnsyncedChanges()` delegates to it.
- Profile page sign-out button: if the count is > 0, show a confirm dialog:
  "N changes haven't synced and will be lost. Sign out anyway?" with "Cancel" /
  "Sign out". If the count is 0, sign out directly, as today.

### 6. Fast data (added 2026-12-02 after the lag audit)

The audit found the lag is mostly waiting, not drawing. Rendering jank and the
boot animation are separate PRs with their own specs.

**6.1 Screens read from the phone.**
- `AuthenticatedDataSourcePreferenceResolver` always returns `localOnly`. The
  `remoteThenLocal` branches in repositories stay in place but are no longer
  selected. Remote changes arrive through sync (launch, resume, reconnect,
  pull-to-refresh), and `SyncCompletionListener` refreshes the blocs.
- Sync watermark fix: `lastCloudSyncAt` is recorded as *sync start time minus 5
  minutes*, not the time the sync ended. Rows another device writes during a sync,
  or within clock skew, are no longer skipped by the next `since` pull. The pull
  is an idempotent upsert and the merge keeps local pending edits, so overlap is
  harmless.
- Pull-to-refresh on Home, History and Library runs a real sync
  (`SessionSyncService.runManualRefresh`, as Profile already does) before
  reloading. Today it only re-reads.
- `SyncCompletionListener` also refreshes `NutritionLogBloc`, `ExerciseBloc` and
  `MealBloc`, using refresh events that keep current content on screen.

**6.2 Logging a set is instant.**
- `WorkoutBloc` add / update / delete: no `WorkoutLoading` emit. The bloc
  updates the loaded state right away (the new set appears, counts and PR badge
  stay) and persists behind it. On failure it reverts and shows the error.
- Write-through uploads run in the background:
  `BaseEntitySyncCoordinator.persistAdded/Updated/Deleted` write locally, then
  start the remote push without making the caller wait. Push errors are already
  caught and the row is marked pending. Guard: `markAsSynced` is skipped when
  the local row's `updatedAt` changed while the push was in flight, so a quick
  edit after an add is never marked synced without being uploaded.
- Muscle-stimulus rebuild writes in one transaction: new
  `MuscleStimulusRepository.replaceStimulusForUser(userId, records)` (clear +
  batch insert). It replaces about 6,500 awaited single-row inserts after a year
  of history. It also closes the window where a reader sees a half-rebuilt
  table.
- The PR badge reads the exercise's sets with a local SQL query
  (`WHERE exercise_id = ?`) instead of loading the full history.

**6.3 No reload storm on unlock.**
- A resume-triggered sync is skipped when the last successful sync finished less
  than 2 minutes ago. Launch, reconnect and manual triggers are unaffected.
- `WorkoutBloc` drops its duplicate weekly reload: the add handler already
  reloads, so `AppDomainEffectsListener` no longer dispatches a second one.

**6.4 No blank screens on refresh.**
- Muscle map: a refresh keeps the last figure visible. The spinner shows only on
  the very first load.
- History: changing month or refreshing keeps the current content until the new
  month is ready.
- Library: pull-to-refresh keeps the list.
- `ExerciseBloc` keeps its exercise list across non-list states (factors loaded,
  operation success). Log's picker and History's names no longer blank out.

**6.5 Fewer database calls.**
- `AppSessionRepositoryImpl` caches the resolved session in memory. The cache is
  invalidated by `startAuthenticatedSession`, `clearSession`,
  `recordSuccessfulCloudSync`, the migration-state writes, and
  `watchSessionChanges` events. Every user-scoped query currently pays 3
  `app_metadata` reads for this.
- The muscle map loads stimulus for all muscles in one query instead of 18.

**6.6 Bug fix: History misses the last day of the month.** The month range ends
at 00:00 on the last day, but sets carry full timestamps. The end becomes
23:59:59.999 of the last day. Every other date-range call site is audited for
the same mistake.

## Not changing

- First sign-in and sign-up need internet.
- No guest/local-only accounts.
- Profile editing needs internet.
- Supabase schema, RLS, edge functions. No SQLite migration (composite indexes
  were considered and skipped: estimated benefit is a few ms at current sizes).
- Rendering jank (muscle-map layers, swipe shell, scroll repaint) and the boot
  animation: separate PRs.

## Testing

TDD, unit and widget tests with `mocktail` / `bloc_test`, following
`.claude/reference/*`:

- `app_session_repository_impl_test`: the four rows of the identity table.
- `profile_cubit_test`: emits `hasLoaded` before the remote profile returns,
  emits the cached profile, ignores a late profile for a different/cleared
  session, reloads on `watchSessionChanges`, ignores events during sign-out,
  `countUnsyncedChanges` delegation.
- `user_profile_repository_impl_test`: cache write on fetch/upsert, cache read,
  id mismatch → null.
- `remote_datasource_guard_test`: a hanging action → `NetworkSyncException` after
  the timeout (`fake_async`).
- `remote_sync_availability_test` / `sync_orchestrator_impl_test`: skipped with
  `sign in again to sync` when `needsReauthentication`; no feature sync runs.
- `session_sync_service_impl_test`: remote sign-out throws → local session and
  data still cleared, result completed; `countUnsyncedChanges` sums all sources.
- `auth_gate_test`: a session with `needsReauthentication` shows the
  authenticated child, not `SignInPage`.
- Widget tests: `ReauthBanner` shows/hides and the button pushes the sign-in route
  with the email; `SignInPage(lockedEmail:)` pre-fills and locks the field; the
  profile page shows the confirm dialog only when the count is > 0.
- Section 6:
  - `authenticated_data_source_preference_resolver_test`: `localOnly` always.
  - `sync_orchestrator_impl_test`: the watermark is the sync start minus 5 minutes.
    A resume sync within 2 minutes of the last success is skipped; launch and
    manual syncs are not.
  - `base_entity_sync_coordinator_test`: `persistAdded` returns before the push
    completes; push failure → pending; `markAsSynced` skipped when the row
    changed mid-push.
  - `rebuild_muscle_stimulus_from_workout_history_test`: one
    `replaceStimulusForUser` call with all records; the local datasource test
    covers transaction atomicity (sqflite_ffi).
  - `workout_bloc_test`: add/update/delete never emit `WorkoutLoading`; the
    optimistic state comes first; failure reverts.
  - Bloc tests: the muscle map, History, Library and `ExerciseBloc` keep content
    during refresh.
  - `app_session_repository_impl_test`: cached session; each invalidation path.
  - `history_bloc_test`: a set at 21:00 on the month's last day is included.
- CI gates: `dart format`, `flutter analyze`, `dart run tool/check_conventions.dart`,
  `dart run tool/check_state_freshness.dart` (update `.claude/memory/state.json`),
  `flutter test`.
- Manual, on device (user): airplane mode → cold start opens to Home; log a set;
  restart offline; reconnect → set syncs. Sign out offline with an unsynced set →
  warning shown.

## Docs to update in the same PR

- `KNOWN_ISSUES.md`: new entry for "app would not open offline / identity tied to
  gotrue session". Update `#auth-gate-must-not-flash-signin-before-session-resolves`
  (splash no longer waits on the profile). Fix stale `#supabase-disabled-by-default`
  (`ENABLE_SUPABASE` now defaults to true).
- `.claude/memory/state.json` fingerprints for touched features.
