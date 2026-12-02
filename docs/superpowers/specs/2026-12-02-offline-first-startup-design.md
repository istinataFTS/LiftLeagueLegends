# Offline-first startup — design

**Date:** 2026-12-02
**Status:** approved in chat, pending spec review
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
- `AuthenticatedDataSourcePreferenceResolver` returns `localOnly` when
  `session.needsReauthentication`. With no server login a remote read can only
  come back empty or fail.
- A timed-out write is safe: the row stays `pendingUpload` and is re-pushed by id
  (upsert) on the next sync.
- Known limit, accepted: on Wi-Fi without internet a screen can wait up to 10 s
  once per read before showing local data. If that is noticeable in manual
  testing, the follow-up is to remember an unreachable server for ~30 s. That is
  out of scope here.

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

## Not changing

- First sign-in and sign-up need internet.
- No guest/local-only accounts.
- Profile editing needs internet.
- `remoteThenLocal` stays the read strategy for normally signed-in users.
- Supabase schema, RLS, edge functions.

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
- `authenticated_data_source_preference_resolver_test`: `localOnly` when
  `needsReauthentication`.
- `session_sync_service_impl_test`: remote sign-out throws → local session and
  data still cleared, result completed; `countUnsyncedChanges` sums all sources.
- `auth_gate_test`: a session with `needsReauthentication` shows the
  authenticated child, not `SignInPage`.
- Widget tests: `ReauthBanner` shows/hides and the button pushes the sign-in route
  with the email; `SignInPage(lockedEmail:)` pre-fills and locks the field; the
  profile page shows the confirm dialog only when the count is > 0.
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
