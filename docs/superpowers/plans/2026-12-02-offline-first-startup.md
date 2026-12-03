# Offline-first Startup and Fast Data Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A signed-in user can open and use the app with no connection. Screens read from the phone instantly, and logging a set never blocks the UI.

**Architecture:** The phone's persisted session (`app_metadata` `session.user`) becomes the identity source. The gotrue session is used only for sync, and a missing gotrue session is surfaced as `AppSession.needsReauthentication` instead of a sign-out. Screen reads switch to `localOnly`. Remote freshness comes from the existing sync orchestrator, whose watermark, resume debounce and post-sync refreshes are fixed. Write-through uploads move off the caller's critical path, and the muscle-stimulus rebuild becomes one SQLite transaction.

**Tech Stack:** Flutter 3.35.7 / Dart 3.9.2, flutter_bloc 8, get_it, dartz `Either`, sqflite (+ sqflite_common_ffi in tests), supabase_flutter 2.12.0 (gotrue 2.18.0), mocktail, bloc_test, fake_async.

**Spec:** `docs/superpowers/specs/2026-12-02-offline-first-startup-design.md` (sections 1–6).

## Global Constraints

- All commands run from `fitness_tracker/`, with this environment prefix (this machine has no global Flutter and no unversioned `libsqlite3.so`):
  `export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>`
- Branch: `feat/offline-first-startup` in `/home/istinata/AllInAll/LiftLeagueLegends/repo`. Commit after every task, using conventional commits with a scope (`feat(session): …`, `fix(history): …`). Every commit message ends with the line `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- The pre-commit hook is not executable in this clone. Before each commit, run `dart format` on the changed files and `dart run tool/check_conventions.dart`; both must pass.
- No new pub dependencies. No SQLite schema migration (`databaseVersion` unchanged). No Supabase schema or edge-function changes.
- Follow the canonical patterns in `.claude/reference/` (datasource, repository, use_case, bloc, injection_module, bloc_test, widget_test). The repository conventions in `fitness_tracker/CLAUDE.md` are enforced by `tool/check_conventions.dart`:
  - no `lib/data` imports under `lib/features/*/presentation/`
  - no cross-feature presentation imports (use `lib/app/routes/`)
  - BLoCs/Cubits use `registerFactory`
  - no `print`
  - TODOs need a `#anchor`
  - no skipped tests
  - widget `State` must not field-capture a BLoC
  - SQL uses parameterised `whereArgs` / `whereOwned`
- Exact values:
  - `AppConstants.remoteRequestTimeout = Duration(seconds: 10)`
  - sync watermark margin = `Duration(minutes: 5)`
  - resume-sync debounce = `Duration(minutes: 2)`
- Exact user-facing copy:
  - banner text `Sign in again to sync`, banner button `Sign in`
  - sign-out dialog body `N changes haven't synced and will be lost. Sign out anyway?`, where N is the count (use `1 change hasn't synced and will be lost. Sign out anyway?` when N == 1), with buttons `Cancel` / `Sign out`
  - offline profile-edit error `You're offline — connect to edit your profile.`
  - sync skip reason `sign in again to sync`
- Do not change behaviour that the spec lists under "Not changing".

## Shared interface contract (names every task must use)

| Name | Signature / value | Introduced in |
|---|---|---|
| `AppSession.needsReauthentication` | `final bool`, default `false`, in `props` and `copyWith` | Task 1 |
| `AuthRemoteDataSource.onAuthStateChanged` | `Stream<void> get onAuthStateChanged` (Supabase: maps `signedIn`, `signedOut`, `tokenRefreshed`, `userUpdated`; Noop: `const Stream.empty()`) | Task 1 |
| `AppSessionRepository.watchSessionChanges` | `Stream<void> watchSessionChanges()` | Task 1 |
| `AppMetadataKeys.cachedUserProfile` | `'session.user_profile'` | Task 2 |
| `UserProfileRepository.getCachedProfile` | `Future<Either<Failure, UserProfile?>> getCachedProfile(String userId)` | Task 2 |
| `AppConstants.remoteRequestTimeout` | `Duration(seconds: 10)` (replaces unused `networkTimeout`) | Task 4 |
| `RemoteSyncAvailability` reauth reason | `'sign in again to sync'` | Task 5 |
| `SyncOrchestratorImpl` | new optional ctor param `Clock clock = const SystemClock()`; `static const Duration watermarkMargin = Duration(minutes: 5)`; `static const Duration resumeDebounce = Duration(minutes: 2)` | Task 5 |
| `PendingSyncDeleteLocalDataSource.countAll` | `Future<int> countAll()` | Task 6 |
| `SessionSyncService.countUnsyncedChanges` | `Future<int> countUnsyncedChanges()` | Task 6 |
| `ProfileCubit.countUnsyncedChanges` | `Future<int> countUnsyncedChanges()` | Task 3 (delegates to Task 6's service method; Task 3 may land first using a mock) |
| `SignInPage` | `const SignInPage({super.key, this.lockedEmail})`, `final String? lockedEmail` | Task 7 |
| `AppRouter` sign-in route | passes `settings.arguments as String?` to `SignInPage(lockedEmail:)` | Task 7 |
| `ReauthBanner` | `lib/app/reauth_banner.dart`, `const ReauthBanner({required this.child, super.key})` | Task 7 |
| `MuscleStimulusLocalDataSource.replaceStimulusForUser` | `Future<void> replaceStimulusForUser(String userId, List<MuscleStimulusModel> records)` — one transaction: delete user's rows + batch insert | Task 10 |
| `MuscleStimulusRepository.replaceStimulusForUser` | `Future<Either<Failure, void>> replaceStimulusForUser(String userId, List<MuscleStimulus> records)` | Task 10 |
| `WorkoutSetLocalDataSource.getSetsForExercise` | `Future<List<WorkoutSet>> getSetsForExercise(String exerciseId)` — SQL `WHERE exercise_id = ?` + owner scope, excluding `pendingDelete` | Task 11 |

## Task order

| # | Task | Spec § |
|---|---|---|
| 1 | Session: local identity fallback, `needsReauthentication`, in-memory cache, `watchSessionChanges` | 1, 4 (data side), 6.5 |
| 2 | Profile cache on the phone | 2 |
| 3 | `ProfileCubit`: fast start, cached profile, live session reload, offline messages | 2, 4, 5 |
| 4 | 10-second limit on every server request | 3 |
| 5 | Sync: reauth skip, watermark fix, resume debounce | 4, 6.1, 6.3 |
| 6 | Offline sign-out and unsynced-change count | 5 |
| 7 | Reauth banner, locked-email sign-in, sign-out confirm dialog | 4, 5 |
| 8 | Screens read from the phone; pull-to-refresh syncs; post-sync refresh covers every bloc | 6.1 |
| 9 | Write-through uploads run in the background with a `markAsSynced` guard | 6.2 |
| 10 | Muscle-stimulus rebuild in one transaction | 6.2 |
| 11 | Instant set logging (`WorkoutBloc`), local PR query, duplicate reload removed | 6.2, 6.3 |
| 12 | No blank screens on refresh (muscle map, History, Library, `ExerciseBloc`) | 6.4 |
| 13 | Muscle map loads in one query | 6.5 |
| 14 | History last-day-of-month fix + date-range audit | 6.6 |
| 15 | Docs, codebase map and full CI gates | Docs section |

---
## Coordinator amendments (override the task text where they conflict)

These were decided after the task drafts were written. Implementers apply them inside the named task.

1. **Task 4: bulk pulls get a longer limit.** `RemoteDatasourceGuard.run` takes an optional named parameter `{Duration timeout = AppConstants.remoteRequestTimeout}`. Add `AppConstants.remoteBulkRequestTimeout = Duration(seconds: 60)`. Every remote datasource `fetchSince(...)` (the sync pull used by first sign-in and the initial migration, which can download a whole table in one request) passes `timeout: AppConstants.remoteBulkRequestTimeout`. Everything else keeps the 10 s default. Add a guard test showing that a custom timeout is honoured, using fake_async: an action that completes at 30 s succeeds with a 60 s timeout.
2. **Task 1: no crash when Supabase is not initialised (web).** `SupabaseAuthRemoteDataSource.onAuthStateChanged` must not throw when `Supabase.instance` has not been initialised: wrap the client access in try/catch and return `const Stream<void>.empty()` on failure. Do the same if `isConfigured` is false. Add a unit test for the not-configured case.
3. **Contract notes accepted from the tasks 1–7 draft:** `ProfileCubit.countUnsyncedChanges` lands in Task 6. New `SyncTrigger.connectivityRestored`, used by the bootstrapper's reconnect callback and enabled in `AppSyncPolicy.productionDefault`. `UserProfileRepositoryImpl` gets a required `localDataSource`. `SignInPage(lockedEmail:)` hides the Sign up link.
4. **Tests added in Tasks 8–15** that build a real `AppSessionRepositoryImpl` or `ProfileCubit` with mocks must stub `onAuthStateChanged` / `watchSessionChanges` (`Stream<void>.empty()`) and `getCachedProfile`.
5. **Contract notes accepted from the tasks 8–11 draft:**
   - Use the existing `WorkoutSetLocalDataSource.getSetsByExerciseId` instead of a new `getSetsForExercise`.
   - Only the add path in `WorkoutBloc` becomes optimistic; edit and delete live in `HistoryBloc`, which is already non-blocking.
   - `AuthenticatedDataSourcePreferenceResolver` becomes a const no-arg class.
   - New `RefreshExercisesEvent`, `RefreshMealsEvent` and `RefreshCurrentDayLogsEvent`.
   - Background uploads go through one shared queue in write order, with the two guards (row changed mid-upload; never revive a deleted row).
   - The 1.2 s log-button cooldown now starts on tap.
6. **Task 11 amendment:** the optimistic insert adds the new set to the visible weekly list **only if its date falls inside the loaded week**. Otherwise keep the list unchanged and let the reload handle it, so there is no appear-then-vanish flash.
7. **Task 12 builds on Task 8.** By the time Task 12 runs, Task 8 has already added the `Refresh*` events and edited `ExerciseBloc`, `MealBloc`, the Library tabs and `history_page.dart`. Read the current code first and extend it; do not reintroduce `Load*` events for refreshes. For Library pull-to-refresh, use the `Refresh*` events: `onRefresh` awaits the manual sync, then awaits the bloc's next emitted state (or a short timeout) so the indicator finishes.
8. **Contract notes accepted from the tasks 12–15 draft:**
   - Task 13 uses `getTotalVolumeByMuscle({DateTime? startDate, DateTime? endDate})` for month and all-time, and the existing `getAllStimulusForDate` for today and fatigue.
   - Task 12a adds `MuscleVisualLoading.previousMuscleData`.
   - Task 12b adds `ExerciseState.exercises` across states. Every `ExerciseBloc` handler, including Task 8's `RefreshExercisesEvent`, passes `exercises: state.exercises`.
   - Task 14 adds `CalendarDay.endOfDay`, and `GetWeeklySets` gets a `Clock`.
   - **Gates use CI's flags:** `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze --no-fatal-infos`, `flutter test --coverage --dart-define=ENABLE_SUPABASE=false`, then the coverage check. Bare `flutter analyze` exits 1 on `main` because of about 970 existing infos.
   - **Out of scope:** the DST day-step in `record_workout_set.dart`, which is flagged to the user as a separate task.
9. **Task 15 docs** must name what actually landed. In particular, Task 11 used `getSetsByExerciseId`, not `getSetsForExercise`; grep the code before writing any doc.
## Contract notes (tasks 1–7)

1. **`ProfileCubit.countUnsyncedChanges` lands in Task 6, not Task 3.** It delegates to `SessionSyncService.countUnsyncedChanges`, which Task 6 introduces. A mocktail mock can't stub a method the interface doesn't declare, so Task 3 can't compile it. The signature is unchanged: `Future<int> countUnsyncedChanges()`.
2. **New enum value `SyncTrigger.connectivityRestored` (Task 5).** The connectivity-restored callback in `lib/app/bootstrap/app_bootstrapper.dart` currently calls `run(SyncTrigger.appResume)`. Without a separate trigger, the 2-minute resume debounce would also swallow reconnect syncs, and the spec says reconnect must be unaffected. Task 5 adds the value to `AppSyncPolicy.productionDefault.syncTriggers` and uses it in the bootstrapper. No code switches exhaustively on `SyncTrigger`.
3. **`UserProfileRepositoryImpl` gets a required `localDataSource: AppMetadataLocalDataSource` constructor parameter (Task 2).** DI is updated in the same task. The "cached session user" check reads `AppMetadataKeys.currentAuthenticatedUserId`, which `startAuthenticatedSession` writes and `clearSession` deletes.
4. **Added names (no conflicts) that later tasks or docs may reference:**
   - `SupabaseAuthRemoteDataSource.sessionChangeEvents` (static const set)
   - `RemoteSyncAvailability.reauthenticationRequiredReason` (`'sign in again to sync'`)
   - `SyncOrchestratorImpl.resumeDebouncedMessage`
   - `ProfileCubit.offlineEditMessage`
   - `ProfilePage.unsyncedChangesWarning(int)`
   - `ProfilePage.signOutButtonKey` / `signOutConfirmButtonKey` / `signOutCancelButtonKey`
   - `ReauthBanner.bannerKey` / `signInButtonKey`
5. **`SignInPage(lockedEmail:)` also hides the "Sign up" link.** Spec §4 says the re-sign-in can't switch accounts, and sign-up would create a different account.

---

### Task 1: Session: local identity fallback, `needsReauthentication`, in-memory cache, `watchSessionChanges`

**Files:**
- Modify: `lib/domain/entities/app_session.dart` (whole file)
- Modify: `lib/domain/repositories/app_session_repository.dart` (add one method)
- Modify: `lib/data/datasources/remote/auth_remote_datasource.dart:13-16` (add getter)
- Modify: `lib/data/datasources/remote/supabase_auth_remote_datasource.dart:9-15` (add getter + static set)
- Modify: `lib/data/datasources/remote/noop_auth_remote_datasource.dart:7-8` (add getter)
- Modify: `lib/data/repositories/app_session_repository_impl.dart` (whole file)
- Modify: `test/integration/support/fake_auth_remote_datasource.dart` (add getter)
- Create: `test/domain/entities/app_session_test.dart`
- Test: `test/data/datasources/remote/supabase_auth_remote_datasource_test.dart`
- Test: `test/data/repositories/app_session_repository_impl_test.dart`

**Interfaces:**
- Consumes: `AppMetadataLocalDataSource` (`readJsonObject`, `readBool`, `readDateTime`, `write*`, `delete`), `AuthRemoteDataSource.isConfigured` / `getCurrentUser()`, `RepositoryGuard.run`, `MissingUserContextException` → `SessionLookupFailure` (via `RepositoryErrorMapper`), gotrue `AuthChangeEvent` / `AuthState` (via `package:supabase_flutter`).
- Produces:
  - `AppSession.needsReauthentication` — `final bool`, default `false`, in `props` and `copyWith({bool? needsReauthentication})`
  - `AuthRemoteDataSource.onAuthStateChanged` — `Stream<void> get onAuthStateChanged`
  - `SupabaseAuthRemoteDataSource.sessionChangeEvents` — `static const Set<AuthChangeEvent>` = `{signedIn, signedOut, tokenRefreshed, userUpdated}`
  - `NoopAuthRemoteDataSource.onAuthStateChanged` → `const Stream<void>.empty()`
  - `AppSessionRepository.watchSessionChanges()` — `Stream<void> watchSessionChanges()`
  - `AppSessionRepositoryImpl` — constructor is no longer `const`. It subscribes to `onAuthStateChanged` in the constructor, caches the session in memory, and invalidates the cache on `startAuthenticatedSession`, `completeInitialCloudMigration`, `recordSuccessfulCloudSync`, `clearSession` and every auth event.

Implementers of the changed interfaces:
- `AuthRemoteDataSource`: `SupabaseAuthRemoteDataSource`, `NoopAuthRemoteDataSource`, `test/integration/support/fake_auth_remote_datasource.dart` (`FakeAuthRemoteDataSource`). All three are updated in this task.
- `AppSessionRepository`: only `AppSessionRepositoryImpl` in `lib/`.
- The `extends Mock implements AppSessionRepository/AuthRemoteDataSource` classes in 17 test files compile unchanged.
- At runtime, only a mock injected into `AppSessionRepositoryImpl` needs the new stub, and that happens only in `test/data/repositories/app_session_repository_impl_test.dart` (this task). A mock injected into `ProfileCubit` needs `watchSessionChanges` stubbed; that is handled in Task 3.

- [ ] **Step 1: Write the failing test for `AppSession.needsReauthentication`**

Create `test/domain/entities/app_session_test.dart`:

```dart
import 'package:fitness_tracker/domain/entities/app_session.dart';
import 'package:fitness_tracker/domain/entities/app_user.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const AppUser user = AppUser(id: 'user-1', email: 'user@test.com');

  group('AppSession.needsReauthentication', () {
    test('defaults to false', () {
      expect(const AppSession(user: user).needsReauthentication, isFalse);
    });

    test('is part of equality', () {
      expect(
        const AppSession(user: user, needsReauthentication: true),
        isNot(const AppSession(user: user)),
      );
    });

    test('copyWith sets the flag and keeps it across other changes', () {
      const AppSession session = AppSession(user: user);

      final AppSession flagged = session.copyWith(needsReauthentication: true);
      final AppSession migrated = flagged.copyWith(
        requiresInitialCloudMigration: true,
      );

      expect(flagged.needsReauthentication, isTrue);
      expect(migrated.needsReauthentication, isTrue);
      expect(migrated.requiresInitialCloudMigration, isTrue);
    });
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/domain/entities/app_session_test.dart`
Expected: FAIL. The test doesn't compile: `No named parameter with the name 'needsReauthentication'` and `The getter 'needsReauthentication' isn't defined for the class 'AppSession'`.

- [ ] **Step 3: Write minimal implementation**

Replace the whole of `lib/domain/entities/app_session.dart` with:

```dart
import 'package:equatable/equatable.dart';

import 'app_user.dart';

class AppSession extends Equatable {
  final AppUser user;
  final bool requiresInitialCloudMigration;
  final DateTime? lastCloudSyncAt;

  /// True when the phone holds this user's session but the server login
  /// (gotrue) is gone, e.g. its refresh token was revoked. The app stays
  /// usable on local data; sync is paused and a "Sign in again to sync"
  /// notice is shown until the user signs in again.
  final bool needsReauthentication;

  const AppSession({
    required this.user,
    this.requiresInitialCloudMigration = false,
    this.lastCloudSyncAt,
    this.needsReauthentication = false,
  });

  AppSession copyWith({
    AppUser? user,
    bool? requiresInitialCloudMigration,
    DateTime? lastCloudSyncAt,
    bool clearLastCloudSyncAt = false,
    bool? needsReauthentication,
  }) {
    return AppSession(
      user: user ?? this.user,
      requiresInitialCloudMigration:
          requiresInitialCloudMigration ?? this.requiresInitialCloudMigration,
      lastCloudSyncAt: clearLastCloudSyncAt
          ? null
          : (lastCloudSyncAt ?? this.lastCloudSyncAt),
      needsReauthentication:
          needsReauthentication ?? this.needsReauthentication,
    );
  }

  @override
  List<Object?> get props => [
    user,
    requiresInitialCloudMigration,
    lastCloudSyncAt,
    needsReauthentication,
  ];
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/domain/entities/app_session_test.dart`
Expected: PASS (3 tests).

- [ ] **Step 5: Write the failing tests for `onAuthStateChanged`**

In `test/data/datasources/remote/supabase_auth_remote_datasource_test.dart`, add this import after `import 'package:flutter_test/flutter_test.dart';`:

```dart
import 'package:supabase_flutter/supabase_flutter.dart' show AuthChangeEvent;
```

Replace:

```dart
    test('throws StateError when unconfigured provider client is accessed', () {
      const provider = SupabaseClientProvider(isConfigured: false);

      expect(() => provider.client, throwsStateError);
    });
  });
```

with:

```dart
    test('throws StateError when unconfigured provider client is accessed', () {
      const provider = SupabaseClientProvider(isConfigured: false);

      expect(() => provider.client, throwsStateError);
    });

    test('onAuthStateChanged is empty when not configured', () async {
      const dataSource = SupabaseAuthRemoteDataSource(
        clientProvider: SupabaseClientProvider(isConfigured: false),
      );

      expect(await dataSource.onAuthStateChanged.isEmpty, isTrue);
    });

    test('forwards only the events that change the server login', () {
      expect(
        SupabaseAuthRemoteDataSource.sessionChangeEvents,
        <AuthChangeEvent>{
          AuthChangeEvent.signedIn,
          AuthChangeEvent.signedOut,
          AuthChangeEvent.tokenRefreshed,
          AuthChangeEvent.userUpdated,
        },
      );
    });
  });
```

Replace:

```dart
    test('signOut is a silent no-op', () async {
      await expectLater(dataSource.signOut(), completes);
    });
```

with:

```dart
    test('signOut is a silent no-op', () async {
      await expectLater(dataSource.signOut(), completes);
    });

    test('onAuthStateChanged is empty', () async {
      expect(await dataSource.onAuthStateChanged.isEmpty, isTrue);
    });
```

- [ ] **Step 6: Run test to verify it fails**

Run: `flutter test test/data/datasources/remote/supabase_auth_remote_datasource_test.dart`
Expected: FAIL. The test doesn't compile: `The getter 'onAuthStateChanged' isn't defined` and `Member not found: 'sessionChangeEvents'`.

- [ ] **Step 7: Implement `onAuthStateChanged` on the interface and all three implementers**

In `lib/data/datasources/remote/auth_remote_datasource.dart`, replace:

```dart
abstract class AuthRemoteDataSource {
  bool get isConfigured;

  Future<AppUser?> getCurrentUser();
```

with:

```dart
abstract class AuthRemoteDataSource {
  bool get isConfigured;

  /// Fires when the server login changes: sign-in, sign-out (including
  /// gotrue dropping a session it could not refresh), token refresh, or a
  /// user update. Carries no data; listeners re-read the session.
  Stream<void> get onAuthStateChanged;

  Future<AppUser?> getCurrentUser();
```

In `lib/data/datasources/remote/supabase_auth_remote_datasource.dart`, replace:

```dart
  @override
  bool get isConfigured => clientProvider.isConfigured;

  @override
  Future<AppUser?> getCurrentUser() async {
```

with:

```dart
  /// gotrue events that change who is signed in or whether the server login
  /// is still valid. `initialSession` is left out: it repeats what the app
  /// already read at start-up.
  static const Set<AuthChangeEvent> sessionChangeEvents = <AuthChangeEvent>{
    AuthChangeEvent.signedIn,
    AuthChangeEvent.signedOut,
    AuthChangeEvent.tokenRefreshed,
    AuthChangeEvent.userUpdated,
  };

  @override
  bool get isConfigured => clientProvider.isConfigured;

  @override
  Stream<void> get onAuthStateChanged {
    if (!isConfigured) {
      return const Stream<void>.empty();
    }

    return clientProvider.client.auth.onAuthStateChange
        .where((AuthState state) => sessionChangeEvents.contains(state.event))
        .map<void>((_) {});
  }

  @override
  Future<AppUser?> getCurrentUser() async {
```

(`AuthChangeEvent` and `AuthState` come from the existing `package:supabase_flutter/supabase_flutter.dart` import.)

In `lib/data/datasources/remote/noop_auth_remote_datasource.dart`, replace:

```dart
  @override
  bool get isConfigured => false;
```

with:

```dart
  @override
  bool get isConfigured => false;

  @override
  Stream<void> get onAuthStateChanged => const Stream<void>.empty();
```

In `test/integration/support/fake_auth_remote_datasource.dart`, replace:

```dart
  @override
  Future<AppUser?> getCurrentUser() async {
    callLog.add('getCurrentUser');
```

with:

```dart
  @override
  Stream<void> get onAuthStateChanged => const Stream<void>.empty();

  @override
  Future<AppUser?> getCurrentUser() async {
    callLog.add('getCurrentUser');
```

- [ ] **Step 8: Run test to verify it passes**

Run: `flutter test test/data/datasources/remote/supabase_auth_remote_datasource_test.dart`
Expected: PASS (all tests, 3 new).

- [ ] **Step 9: Write the failing repository tests (identity table, cache, session changes)**

In `test/data/repositories/app_session_repository_impl_test.dart`:

(a) Make `import 'dart:async';` the first line of the file, followed by a blank line, before `import 'package:dartz/dartz.dart';`.

(b) Replace:

```dart
  late AppSessionRepositoryImpl repository;
```

with:

```dart
  late AppSessionRepositoryImpl repository;
  late StreamController<void> authStateController;
```

(c) Replace:

```dart
  setUp(() {
    localDataSource = MockAppMetadataLocalDataSource();
    authRemoteDataSource = MockAuthRemoteDataSource();

    repository = AppSessionRepositoryImpl(
```

with:

```dart
  setUp(() {
    localDataSource = MockAppMetadataLocalDataSource();
    authRemoteDataSource = MockAuthRemoteDataSource();

    // The repository subscribes to auth changes in its constructor, so the
    // stream must be stubbed before it is built.
    authStateController = StreamController<void>.broadcast();
    when(
      () => authRemoteDataSource.onAuthStateChanged,
    ).thenAnswer((_) => authStateController.stream);

    repository = AppSessionRepositoryImpl(
```

(d) Replace:

```dart
    when(() => localDataSource.delete(any())).thenAnswer((_) async {});
  });
```

with:

```dart
    when(() => localDataSource.delete(any())).thenAnswer((_) async {});
  });

  tearDown(() async {
    await authStateController.close();
  });
```

(e) Replace the whole test `'returns SessionLookupFailure when remote is configured but signed out'`, starting at `    test(\n      'returns SessionLookupFailure when remote is configured but signed out',` and ending at its closing `    );`, with:

```dart
    test(
      'returns the phone session flagged needsReauthentication when the server login is gone',
      () async {
        when(() => authRemoteDataSource.isConfigured).thenReturn(true);
        when(
          () => authRemoteDataSource.getCurrentUser(),
        ).thenAnswer((_) async => null);
        when(
          () => localDataSource.readString(any()),
        ).thenAnswer((_) async => null);
        when(() => localDataSource.readJsonObject('session.user')).thenAnswer(
          (_) async => <String, dynamic>{'id': user.id, 'email': user.email},
        );
        when(
          () => localDataSource.readBool(any()),
        ).thenAnswer((_) async => false);
        when(
          () => localDataSource.readDateTime(any()),
        ).thenAnswer((_) async => null);

        final Either<Failure, AppSession> result = await repository
            .getCurrentSession();

        // gotrue dropped its session but the phone still has the user:
        // stay signed in on local data and ask for a re-sign-in.
        expect(
          result,
          Right<Failure, AppSession>(
            AppSession(
              user: AppUser(id: user.id, email: user.email),
              needsReauthentication: true,
            ),
          ),
        );
      },
    );

    test(
      'returns SessionLookupFailure when neither the server nor the phone has a user',
      () async {
        when(() => authRemoteDataSource.isConfigured).thenReturn(true);
        when(
          () => authRemoteDataSource.getCurrentUser(),
        ).thenAnswer((_) async => null);
        when(
          () => localDataSource.readJsonObject('session.user'),
        ).thenAnswer((_) async => null);
        when(
          () => localDataSource.readBool(any()),
        ).thenAnswer((_) async => false);
        when(
          () => localDataSource.readDateTime(any()),
        ).thenAnswer((_) async => null);

        final Either<Failure, AppSession> result = await repository
            .getCurrentSession();

        expect(
          result.fold((Failure failure) => failure, (_) => null),
          isA<SessionLookupFailure>(),
        );
      },
    );
```

(f) Append a new group at the end of `main()`. Replace the file's tail:

```dart
        verify(
          () => localDataSource.writeDateTime(
            'session.last_cloud_sync_at',
            baseDate,
          ),
        ).called(1);
      },
    );
  });
}
```

with:

```dart
        verify(
          () => localDataSource.writeDateTime(
            'session.last_cloud_sync_at',
            baseDate,
          ),
        ).called(1);
      },
    );
  });

  group('AppSessionRepositoryImpl session cache and session changes', () {
    final Map<String, dynamic> userJson = <String, dynamic>{
      'id': user.id,
      'email': user.email,
      'displayName': user.displayName,
    };

    setUp(() {
      when(() => authRemoteDataSource.isConfigured).thenReturn(true);
      when(
        () => authRemoteDataSource.getCurrentUser(),
      ).thenAnswer((_) async => user);
      when(
        () => localDataSource.readJsonObject('session.user'),
      ).thenAnswer((_) async => userJson);
      when(() => localDataSource.readBool(any())).thenAnswer((_) async => false);
      when(
        () => localDataSource.readDateTime(any()),
      ).thenAnswer((_) async => null);
    });

    test('serves a repeated lookup from memory', () async {
      final Either<Failure, AppSession> first = await repository
          .getCurrentSession();
      final Either<Failure, AppSession> second = await repository
          .getCurrentSession();

      expect(first, const Right<Failure, AppSession>(AppSession(user: user)));
      expect(second, first);
      verify(() => localDataSource.readJsonObject('session.user')).called(1);
      verify(() => authRemoteDataSource.getCurrentUser()).called(1);
    });

    test('does not cache a failed lookup', () async {
      when(
        () => authRemoteDataSource.getCurrentUser(),
      ).thenAnswer((_) async => null);
      when(
        () => localDataSource.readJsonObject('session.user'),
      ).thenAnswer((_) async => null);

      await repository.getCurrentSession();
      await repository.getCurrentSession();

      verify(() => localDataSource.readJsonObject('session.user')).called(2);
    });

    test('startAuthenticatedSession clears the cached session', () async {
      await repository.getCurrentSession();
      await repository.startAuthenticatedSession(user);
      await repository.getCurrentSession();

      verify(() => localDataSource.readJsonObject('session.user')).called(2);
    });

    test('completeInitialCloudMigration clears the cached session', () async {
      await repository.getCurrentSession();
      await repository.completeInitialCloudMigration();
      await repository.getCurrentSession();

      verify(() => localDataSource.readJsonObject('session.user')).called(2);
    });

    test('recordSuccessfulCloudSync clears the cached session', () async {
      await repository.getCurrentSession();
      await repository.recordSuccessfulCloudSync(baseDate);
      await repository.getCurrentSession();

      verify(() => localDataSource.readJsonObject('session.user')).called(2);
    });

    test('clearSession clears the cached session', () async {
      await repository.getCurrentSession();
      await repository.clearSession();
      await repository.getCurrentSession();

      verify(() => localDataSource.readJsonObject('session.user')).called(2);
    });

    test(
      'an auth state change clears the cache and is re-emitted by watchSessionChanges',
      () async {
        final List<void> events = <void>[];
        final StreamSubscription<void> sub = repository
            .watchSessionChanges()
            .listen(events.add);

        await repository.getCurrentSession();
        authStateController.add(null);
        await pumpEventQueue();
        await repository.getCurrentSession();

        expect(events, hasLength(1));
        verify(() => localDataSource.readJsonObject('session.user')).called(2);
        await sub.cancel();
      },
    );

    test(
      'a lookup that started before a write does not cache its stale result',
      () async {
        final Completer<Map<String, dynamic>?> userRead =
            Completer<Map<String, dynamic>?>();
        when(
          () => localDataSource.readJsonObject('session.user'),
        ).thenAnswer((_) => userRead.future);

        final Future<Either<Failure, AppSession>> inFlight = repository
            .getCurrentSession();
        await repository.recordSuccessfulCloudSync(baseDate);
        userRead.complete(userJson);
        await inFlight;

        when(
          () => localDataSource.readJsonObject('session.user'),
        ).thenAnswer((_) async => userJson);
        await repository.getCurrentSession();

        verify(() => localDataSource.readJsonObject('session.user')).called(2);
      },
    );
  });
}
```

- [ ] **Step 10: Run test to verify it fails**

Run: `flutter test test/data/repositories/app_session_repository_impl_test.dart`
Expected: FAIL. The test doesn't compile: `The method 'watchSessionChanges' isn't defined for the type 'AppSessionRepositoryImpl'`.

- [ ] **Step 11: Add `watchSessionChanges` to the repository interface**

In `lib/domain/repositories/app_session_repository.dart`, replace:

```dart
abstract class AppSessionRepository {
  Future<Either<Failure, AppSession>> getCurrentSession();
```

with:

```dart
abstract class AppSessionRepository {
  Future<Either<Failure, AppSession>> getCurrentSession();

  /// Fires whenever the server login changes (sign-in, sign-out, a lost or
  /// refreshed token). Listeners re-read [getCurrentSession]; a lost login
  /// shows up there as [AppSession.needsReauthentication].
  Stream<void> watchSessionChanges();
```

- [ ] **Step 12: Rewrite `AppSessionRepositoryImpl`**

Replace the whole of `lib/data/repositories/app_session_repository_impl.dart` with:

```dart
import 'dart:async';

import 'package:dartz/dartz.dart';

import '../../core/config/app_sync_policy.dart';
import '../../core/constants/app_metadata_keys.dart';
import '../../core/errors/exceptions.dart';
import '../../core/errors/failures.dart';
import '../../core/errors/repository_guard.dart';
import '../../domain/entities/app_session.dart';
import '../../domain/entities/app_user.dart';
import '../../domain/entities/initial_cloud_migration_state.dart';
import '../../domain/repositories/app_session_repository.dart';
import '../datasources/local/app_metadata_local_datasource.dart';
import '../datasources/remote/auth_remote_datasource.dart';

class AppSessionRepositoryImpl implements AppSessionRepository {
  static const String _userKey = 'session.user';
  static const String _requiresInitialMigrationKey =
      'session.requires_initial_cloud_migration';
  static const String _lastCloudSyncAtKey = 'session.last_cloud_sync_at';

  final AppMetadataLocalDataSource localDataSource;
  final AuthRemoteDataSource authRemoteDataSource;
  final AppSyncPolicy _syncPolicy;

  /// App-lifetime singleton: created once and never closed, like
  /// SessionSyncServiceImpl's onSessionEstablished controller.
  final StreamController<void> _sessionChangesController =
      StreamController<void>.broadcast();

  /// Last resolved session. Every user-scoped query resolves its owner id
  /// through [getCurrentSession]; without this each one paid three
  /// app_metadata reads. Cleared by every session write and every auth
  /// change.
  AppSession? _cachedSession;

  /// Bumped on every invalidation, so a lookup that started before a write
  /// can't store its stale result after the write finished.
  int _cacheGeneration = 0;

  AppSessionRepositoryImpl({
    required this.localDataSource,
    required this.authRemoteDataSource,
    AppSyncPolicy syncPolicy = AppSyncPolicy.productionDefault,
  }) : _syncPolicy = syncPolicy {
    // Subscribed once for the app's lifetime. Any server-login change can
    // flip needsReauthentication, so drop the cached session and tell
    // listeners to re-read.
    authRemoteDataSource.onAuthStateChanged.listen((_) {
      _invalidateCache();
      _sessionChangesController.add(null);
    });
  }

  @override
  AppSyncPolicy get syncPolicy => _syncPolicy;

  @override
  Stream<void> watchSessionChanges() => _sessionChangesController.stream;

  @override
  Future<Either<Failure, AppSession>> getCurrentSession() async {
    final AppSession? cached = _cachedSession;
    if (cached != null) {
      return Right<Failure, AppSession>(cached);
    }

    final int generation = _cacheGeneration;
    final Either<Failure, AppSession> result = await RepositoryGuard.run(
      _readSession,
    );

    if (generation == _cacheGeneration) {
      _cachedSession = result.fold((_) => null, (session) => session);
    }

    return result;
  }

  @override
  Future<Either<Failure, void>> startAuthenticatedSession(
    AppUser user, {
    bool requiresInitialCloudMigration = true,
  }) {
    return _writeThenInvalidate(() async {
      await localDataSource.writeJsonObject(_userKey, <String, dynamic>{
        'id': user.id,
        'email': user.email,
        'displayName': user.displayName,
      });
      await localDataSource.writeBool(
        _requiresInitialMigrationKey,
        requiresInitialCloudMigration,
      );
      await localDataSource.writeString(
        AppMetadataKeys.currentAuthenticatedUserId,
        user.id,
      );

      if (requiresInitialCloudMigration) {
        await localDataSource.delete(
          AppMetadataKeys.initialCloudMigrationCompleted,
        );
        await localDataSource.delete(
          AppMetadataKeys.initialCloudMigrationCompletedAt,
        );
      } else {
        await clearInitialCloudMigrationState();
      }
    });
  }

  @override
  Future<Either<Failure, void>> completeInitialCloudMigration() {
    return _writeThenInvalidate(() async {
      await localDataSource.writeBool(_requiresInitialMigrationKey, false);
      await localDataSource.writeBool(
        AppMetadataKeys.initialCloudMigrationCompleted,
        true,
      );
      await localDataSource.writeDateTime(
        AppMetadataKeys.initialCloudMigrationCompletedAt,
        DateTime.now(),
      );
      await clearInitialCloudMigrationState();
    });
  }

  @override
  Future<Either<Failure, InitialCloudMigrationState?>>
  getInitialCloudMigrationState() {
    return RepositoryGuard.run(() async {
      final json = await localDataSource.readJsonObject(
        AppMetadataKeys.initialCloudMigrationState,
      );

      if (json == null) {
        return null;
      }

      return InitialCloudMigrationState.fromJson(json);
    });
  }

  @override
  Future<Either<Failure, void>> saveInitialCloudMigrationState(
    InitialCloudMigrationState state,
  ) {
    return RepositoryGuard.run(() async {
      await localDataSource.writeJsonObject(
        AppMetadataKeys.initialCloudMigrationState,
        state.toJson(),
      );
    });
  }

  @override
  Future<Either<Failure, void>> clearInitialCloudMigrationState() {
    return RepositoryGuard.run(() async {
      await localDataSource.delete(AppMetadataKeys.initialCloudMigrationState);
    });
  }

  @override
  Future<Either<Failure, void>> recordSuccessfulCloudSync(DateTime syncedAt) {
    return _writeThenInvalidate(() async {
      await localDataSource.writeDateTime(_lastCloudSyncAtKey, syncedAt);
    });
  }

  @override
  Future<Either<Failure, void>> clearSession() {
    return _writeThenInvalidate(() async {
      await localDataSource.delete(_userKey);
      await localDataSource.delete(_requiresInitialMigrationKey);
      await localDataSource.delete(_lastCloudSyncAtKey);
      await localDataSource.delete(AppMetadataKeys.currentAuthenticatedUserId);
      await localDataSource.delete(
        AppMetadataKeys.initialCloudMigrationCompleted,
      );
      await localDataSource.delete(
        AppMetadataKeys.initialCloudMigrationCompletedAt,
      );
      await clearInitialCloudMigrationState();
    });
  }

  /// Identity comes from the phone. gotrue's user wins when present; when
  /// gotrue has lost its session, the phone's persisted user keeps the app
  /// open with [AppSession.needsReauthentication] set.
  Future<AppSession> _readSession() async {
    final userJson = await localDataSource.readJsonObject(_userKey);
    final requiresInitialMigration =
        await localDataSource.readBool(_requiresInitialMigrationKey) ?? false;
    final lastCloudSyncAt = await localDataSource.readDateTime(
      _lastCloudSyncAtKey,
    );

    AppUser? localUser;
    if (userJson != null) {
      localUser = AppUser(
        id: userJson['id'] as String,
        email: userJson['email'] as String,
        displayName: userJson['displayName'] as String?,
      );
    }

    if (authRemoteDataSource.isConfigured) {
      final remoteUser = await authRemoteDataSource.getCurrentUser();

      if (remoteUser != null) {
        return AppSession(
          user: remoteUser,
          requiresInitialCloudMigration: requiresInitialMigration,
          lastCloudSyncAt: lastCloudSyncAt,
        );
      }

      if (localUser != null) {
        // gotrue dropped its session (refresh token revoked, project
        // paused, signed out elsewhere) but the phone still holds this
        // user's session. Only the user's own sign-out removes it, so the
        // app stays open on local data and sync waits for a re-sign-in.
        return AppSession(
          user: localUser,
          requiresInitialCloudMigration: requiresInitialMigration,
          lastCloudSyncAt: lastCloudSyncAt,
          needsReauthentication: true,
        );
      }

      throw const MissingUserContextException(
        operation:
            'getCurrentSession (no remote user and no local user persisted)',
      );
    }

    if (localUser == null) {
      throw const MissingUserContextException(
        operation:
            'getCurrentSession (no local user persisted and remote auth is not configured)',
      );
    }

    return AppSession(
      user: localUser,
      requiresInitialCloudMigration: requiresInitialMigration,
      lastCloudSyncAt: lastCloudSyncAt,
    );
  }

  /// Runs a session write, then drops the cached session so the next
  /// lookup sees the new values. Invalidates even when the write failed:
  /// a partial write must not leave a stale session in memory.
  Future<Either<Failure, void>> _writeThenInvalidate(
    Future<void> Function() write,
  ) async {
    final Either<Failure, void> result = await RepositoryGuard.run(write);
    _invalidateCache();
    return result;
  }

  void _invalidateCache() {
    _cachedSession = null;
    _cacheGeneration++;
  }
}
```

- [ ] **Step 13: Run test to verify it passes**

Run: `flutter test test/data/repositories/app_session_repository_impl_test.dart`
Expected: PASS (all tests, including the 2 rewritten identity tests and the 8 cache/session-change tests).

- [ ] **Step 14: Confirm DI still works and nothing else broke**

`lib/injection/modules/register_core_module.dart:72-78` already builds the repository without `const` (`() => AppSessionRepositoryImpl(...)`), so it needs no change. Confirm that no `const AppSessionRepositoryImpl(` remains anywhere:

Run: `grep -rn "const AppSessionRepositoryImpl" lib test`
Expected: no output.

Run: `flutter analyze --no-fatal-infos`
Expected: `No issues found!` or infos only, with no errors or warnings.

Run: `flutter test`
Expected: PASS. Any failure here is a missed implementer or stub; fix it before committing.

- [ ] **Step 15: Commit**

```bash
dart format lib/domain/entities/app_session.dart lib/domain/repositories/app_session_repository.dart lib/data/datasources/remote/auth_remote_datasource.dart lib/data/datasources/remote/supabase_auth_remote_datasource.dart lib/data/datasources/remote/noop_auth_remote_datasource.dart lib/data/repositories/app_session_repository_impl.dart test/domain/entities/app_session_test.dart test/data/datasources/remote/supabase_auth_remote_datasource_test.dart test/data/repositories/app_session_repository_impl_test.dart test/integration/support/fake_auth_remote_datasource.dart
dart run tool/check_conventions.dart
git add lib/domain/entities/app_session.dart lib/domain/repositories/app_session_repository.dart lib/data/datasources/remote/auth_remote_datasource.dart lib/data/datasources/remote/supabase_auth_remote_datasource.dart lib/data/datasources/remote/noop_auth_remote_datasource.dart lib/data/repositories/app_session_repository_impl.dart test/domain/entities/app_session_test.dart test/data/datasources/remote/supabase_auth_remote_datasource_test.dart test/data/repositories/app_session_repository_impl_test.dart test/integration/support/fake_auth_remote_datasource.dart
git commit -m "$(cat <<'EOF'
feat(session): keep the phone's session when the server login is lost

getCurrentSession now falls back to the persisted session.user when
gotrue has no user, flagged needsReauthentication, instead of failing.
The resolved session is cached in memory and invalidated by every
session write and every gotrue auth event, which the repository also
re-emits as watchSessionChanges().

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
EOF
)"
```

---

### Task 2: Profile cache on the phone

**Files:**
- Modify: `lib/core/constants/app_metadata_keys.dart` (add key)
- Modify: `lib/domain/repositories/user_profile_repository.dart` (add method)
- Modify: `lib/data/repositories/user_profile_repository_impl.dart` (whole file)
- Modify: `lib/data/repositories/app_session_repository_impl.dart` (`clearSession`, one line)
- Modify: `lib/injection/modules/register_profile_module.dart:18-20`
- Test: `test/data/repositories/user_profile_repository_impl_test.dart` (whole file)
- Test: `test/data/repositories/app_session_repository_impl_test.dart` (clearSession test)

**Interfaces:**
- Consumes: `AppMetadataLocalDataSource.readString/readJsonObject/writeJsonObject/delete`, `AppMetadataKeys.currentAuthenticatedUserId`, `SupabaseUserProfileDto.fromEntity/fromMap/toMap/toEntity`, `UserProfileRemoteDataSource.getProfile/upsertProfile`, `AppLogger.warning`.
- Produces:
  - `AppMetadataKeys.cachedUserProfile` = `'session.user_profile'`
  - `UserProfileRepository.getCachedProfile` — `Future<Either<Failure, UserProfile?>> getCachedProfile(String userId)`
  - `UserProfileRepositoryImpl({required UserProfileRemoteDataSource remoteDataSource, required AppMetadataLocalDataSource localDataSource})` — `getProfile` and `upsertProfile` write the cache when the profile id equals `currentAuthenticatedUserId`. A cache-write failure is logged and ignored.
  - `AppSessionRepositoryImpl.clearSession` also deletes `AppMetadataKeys.cachedUserProfile`.

- [ ] **Step 1: Write the failing repository tests**

Replace the whole of `test/data/repositories/user_profile_repository_impl_test.dart` with:

```dart
import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/constants/app_metadata_keys.dart';
import 'package:fitness_tracker/core/errors/exceptions.dart';
import 'package:fitness_tracker/core/errors/sync_exceptions.dart';
import 'package:fitness_tracker/data/datasources/local/app_metadata_local_datasource.dart';
import 'package:fitness_tracker/data/datasources/remote/user_profile_remote_datasource.dart';
import 'package:fitness_tracker/data/dtos/supabase/supabase_user_profile_dto.dart';
import 'package:fitness_tracker/data/repositories/user_profile_repository_impl.dart';
import 'package:fitness_tracker/domain/entities/user_profile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockUserProfileRemoteDataSource extends Mock
    implements UserProfileRemoteDataSource {}

class _MockAppMetadataLocalDataSource extends Mock
    implements AppMetadataLocalDataSource {}

void main() {
  late _MockUserProfileRemoteDataSource mockRemote;
  late _MockAppMetadataLocalDataSource mockLocal;
  late UserProfileRepositoryImpl sut;

  final UserProfile profile = UserProfile(
    id: 'user-1',
    username: 'alice',
    displayName: 'Alice',
    createdAt: DateTime(2025, 1, 1),
    updatedAt: DateTime(2025, 1, 1),
  );

  final UserProfile otherProfile = UserProfile(
    id: 'user-2',
    username: 'bob',
    createdAt: DateTime(2025, 2, 1),
    updatedAt: DateTime(2025, 2, 1),
  );

  Map<String, dynamic> cacheEntryFor(UserProfile p) =>
      SupabaseUserProfileDto.fromEntity(p).toMap();

  setUp(() {
    mockRemote = _MockUserProfileRemoteDataSource();
    mockLocal = _MockAppMetadataLocalDataSource();

    // The signed-in user on this phone is user-1.
    when(
      () => mockLocal.readString(AppMetadataKeys.currentAuthenticatedUserId),
    ).thenAnswer((_) async => 'user-1');
    when(
      () => mockLocal.writeJsonObject(any(), any()),
    ).thenAnswer((_) async {});
    when(
      () => mockLocal.readJsonObject(AppMetadataKeys.cachedUserProfile),
    ).thenAnswer((_) async => null);

    sut = UserProfileRepositoryImpl(
      remoteDataSource: mockRemote,
      localDataSource: mockLocal,
    );
  });

  // ---------------------------------------------------------------------------
  // getProfile
  // ---------------------------------------------------------------------------
  group('getProfile', () {
    test('returns Right(profile) when datasource returns a profile', () async {
      when(
        () => mockRemote.getProfile('user-1'),
      ).thenAnswer((_) async => profile);

      final result = await sut.getProfile('user-1');

      expect(result, Right<dynamic, UserProfile?>(profile));
    });

    test('returns Right(null) when datasource returns null', () async {
      when(() => mockRemote.getProfile('user-1')).thenAnswer((_) async => null);

      final result = await sut.getProfile('user-1');

      expect(result, const Right<dynamic, UserProfile?>(null));
    });

    test(
      'returns Left(failure) when datasource throws a sync exception',
      () async {
        when(
          () => mockRemote.getProfile('user-1'),
        ).thenThrow(const NetworkSyncException('offline'));

        final result = await sut.getProfile('user-1');

        expect(result.isLeft(), isTrue);
        verifyNever(() => mockLocal.writeJsonObject(any(), any()));
      },
    );

    test("caches the signed-in user's own profile on the phone", () async {
      when(
        () => mockRemote.getProfile('user-1'),
      ).thenAnswer((_) async => profile);

      await sut.getProfile('user-1');

      verify(
        () => mockLocal.writeJsonObject(
          AppMetadataKeys.cachedUserProfile,
          cacheEntryFor(profile),
        ),
      ).called(1);
    });

    test("does not cache another user's profile", () async {
      when(
        () => mockRemote.getProfile('user-2'),
      ).thenAnswer((_) async => otherProfile);

      final result = await sut.getProfile('user-2');

      expect(result, Right<dynamic, UserProfile?>(otherProfile));
      verifyNever(() => mockLocal.writeJsonObject(any(), any()));
    });

    test('does not touch the cache when the server has no profile', () async {
      when(() => mockRemote.getProfile('user-1')).thenAnswer((_) async => null);

      await sut.getProfile('user-1');

      verifyNever(() => mockLocal.writeJsonObject(any(), any()));
    });

    test('still returns the profile when the cache write fails', () async {
      when(
        () => mockRemote.getProfile('user-1'),
      ).thenAnswer((_) async => profile);
      when(
        () => mockLocal.writeJsonObject(any(), any()),
      ).thenThrow(const CacheDatabaseException('disk full'));

      final result = await sut.getProfile('user-1');

      expect(result, Right<dynamic, UserProfile?>(profile));
    });
  });

  // ---------------------------------------------------------------------------
  // upsertProfile
  // ---------------------------------------------------------------------------
  group('upsertProfile', () {
    test(
      'returns Right(profile) when datasource upserts successfully',
      () async {
        when(
          () => mockRemote.upsertProfile(profile),
        ).thenAnswer((_) async => profile);

        final result = await sut.upsertProfile(profile);

        expect(result, Right<dynamic, UserProfile>(profile));
      },
    );

    test('caches the saved profile of the signed-in user', () async {
      final UserProfile saved = profile.copyWith(displayName: 'Alice B');
      when(
        () => mockRemote.upsertProfile(profile),
      ).thenAnswer((_) async => saved);

      await sut.upsertProfile(profile);

      verify(
        () => mockLocal.writeJsonObject(
          AppMetadataKeys.cachedUserProfile,
          cacheEntryFor(saved),
        ),
      ).called(1);
    });

    test('returns Left(failure) on AuthSyncException', () async {
      when(
        () => mockRemote.upsertProfile(profile),
      ).thenThrow(const AuthSyncException('unauthenticated'));

      final result = await sut.upsertProfile(profile);

      expect(result.isLeft(), isTrue);
      verifyNever(() => mockLocal.writeJsonObject(any(), any()));
    });

    test('returns Left(failure) on RemoteSyncException', () async {
      when(
        () => mockRemote.upsertProfile(profile),
      ).thenThrow(const RemoteSyncException('server error'));

      final result = await sut.upsertProfile(profile);

      expect(result.isLeft(), isTrue);
    });
  });

  // ---------------------------------------------------------------------------
  // getCachedProfile
  // ---------------------------------------------------------------------------
  group('getCachedProfile', () {
    test('returns the phone copy when it belongs to the user', () async {
      when(
        () => mockLocal.readJsonObject(AppMetadataKeys.cachedUserProfile),
      ).thenAnswer((_) async => cacheEntryFor(profile));

      final result = await sut.getCachedProfile('user-1');

      expect(result, Right<dynamic, UserProfile?>(profile));
      verifyNever(() => mockRemote.getProfile(any()));
    });

    test('returns null when the phone copy belongs to another user', () async {
      when(
        () => mockLocal.readJsonObject(AppMetadataKeys.cachedUserProfile),
      ).thenAnswer((_) async => cacheEntryFor(otherProfile));

      final result = await sut.getCachedProfile('user-1');

      expect(result, const Right<dynamic, UserProfile?>(null));
    });

    test('returns null when nothing is cached', () async {
      final result = await sut.getCachedProfile('user-1');

      expect(result, const Right<dynamic, UserProfile?>(null));
    });
  });
}
```

In `test/data/repositories/app_session_repository_impl_test.dart`, replace:

```dart
        verifyNever(() => authRemoteDataSource.signOut());
```

with:

```dart
        verifyNever(() => authRemoteDataSource.signOut());
        verify(
          () => localDataSource.delete(AppMetadataKeys.cachedUserProfile),
        ).called(1);
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/data/repositories/user_profile_repository_impl_test.dart test/data/repositories/app_session_repository_impl_test.dart`
Expected: FAIL. The tests don't compile: `No named parameter with the name 'localDataSource'`, `The method 'getCachedProfile' isn't defined` and `Member not found: 'cachedUserProfile'`.

- [ ] **Step 3: Add the metadata key and the interface method**

In `lib/core/constants/app_metadata_keys.dart`, replace:

```dart
  static const String initialCloudMigrationCompletedAt =
      'initial_cloud_migration_completed_at';
}
```

with:

```dart
  static const String initialCloudMigrationCompletedAt =
      'initial_cloud_migration_completed_at';

  /// The signed-in user's own profile, as last read from or saved to the
  /// server. Lets the profile render offline. Deleted on sign-out.
  static const String cachedUserProfile = 'session.user_profile';
}
```

In `lib/domain/repositories/user_profile_repository.dart`, replace:

```dart
  /// Inserts or updates the profile row for [profile.id].
  Future<Either<Failure, UserProfile>> upsertProfile(UserProfile profile);
```

with:

```dart
  /// Inserts or updates the profile row for [profile.id].
  Future<Either<Failure, UserProfile>> upsertProfile(UserProfile profile);

  /// The signed-in user's own profile as last fetched from the server and
  /// kept on the phone. Returns `null` when nothing is cached or the cached
  /// copy belongs to a different user. Never touches the network.
  Future<Either<Failure, UserProfile?>> getCachedProfile(String userId);
```

- [ ] **Step 4: Rewrite `UserProfileRepositoryImpl`**

Replace the whole of `lib/data/repositories/user_profile_repository_impl.dart` with:

```dart
import 'package:dartz/dartz.dart';

import '../../core/constants/app_metadata_keys.dart';
import '../../core/errors/failures.dart';
import '../../core/errors/repository_guard.dart';
import '../../core/logging/app_logger.dart';
import '../../domain/entities/user_profile.dart';
import '../../domain/entities/user_profile_summary.dart';
import '../../domain/repositories/user_profile_repository.dart';
import '../datasources/local/app_metadata_local_datasource.dart';
import '../datasources/remote/user_profile_remote_datasource.dart';
import '../dtos/supabase/supabase_user_profile_dto.dart';

class UserProfileRepositoryImpl implements UserProfileRepository {
  const UserProfileRepositoryImpl({
    required this.remoteDataSource,
    required this.localDataSource,
  });

  final UserProfileRemoteDataSource remoteDataSource;

  /// Holds the phone copy of the signed-in user's own profile
  /// ([AppMetadataKeys.cachedUserProfile]) so the profile renders offline.
  final AppMetadataLocalDataSource localDataSource;

  @override
  Future<Either<Failure, UserProfile?>> getProfile(String userId) {
    return RepositoryGuard.run(() async {
      final UserProfile? profile = await remoteDataSource.getProfile(userId);
      if (profile != null) {
        await _cacheIfSignedInUser(profile);
      }
      return profile;
    });
  }

  /// Delegates to [getProfile] — exists for call-site clarity when looking up
  /// another user's profile in a social context.
  @override
  Future<Either<Failure, UserProfile?>> getProfileById(String userId) =>
      getProfile(userId);

  @override
  Future<Either<Failure, UserProfile>> upsertProfile(UserProfile profile) {
    return RepositoryGuard.run(() async {
      final UserProfile saved = await remoteDataSource.upsertProfile(profile);
      await _cacheIfSignedInUser(saved);
      return saved;
    });
  }

  @override
  Future<Either<Failure, UserProfile?>> getCachedProfile(String userId) {
    return RepositoryGuard.run(() async {
      final Map<String, dynamic>? json = await localDataSource.readJsonObject(
        AppMetadataKeys.cachedUserProfile,
      );
      if (json == null) {
        return null;
      }

      final SupabaseUserProfileDto dto = SupabaseUserProfileDto.fromMap(json);
      // The cache holds one account only. A different id means the copy is
      // someone else's and must not be shown.
      if (dto.id != userId) {
        return null;
      }

      return dto.toEntity();
    });
  }

  @override
  Future<Either<Failure, List<UserProfileSummary>>> searchByUsername(
    String query, {
    int limit = 20,
  }) {
    return RepositoryGuard.run(
      () => remoteDataSource.searchByUsername(query, limit: limit),
    );
  }

  /// Writes [profile] to the phone copy when it belongs to the signed-in
  /// user. Lookups of other users are never cached. A failed write is
  /// logged and ignored: the server call itself succeeded.
  Future<void> _cacheIfSignedInUser(UserProfile profile) async {
    try {
      final String? signedInUserId = await localDataSource.readString(
        AppMetadataKeys.currentAuthenticatedUserId,
      );
      if (signedInUserId != profile.id) {
        return;
      }

      await localDataSource.writeJsonObject(
        AppMetadataKeys.cachedUserProfile,
        SupabaseUserProfileDto.fromEntity(profile).toMap(),
      );
    } on Exception catch (error) {
      AppLogger.warning(
        'Could not cache the signed-in user profile: $error',
        category: 'profile',
      );
    }
  }
}
```

- [ ] **Step 5: Delete the cache on sign-out**

In `lib/data/repositories/app_session_repository_impl.dart` (`clearSession`), replace:

```dart
      await localDataSource.delete(_userKey);
```

with:

```dart
      await localDataSource.delete(_userKey);
      await localDataSource.delete(AppMetadataKeys.cachedUserProfile);
```

- [ ] **Step 6: Wire the new dependency in DI**

In `lib/injection/modules/register_profile_module.dart`, replace:

```dart
  sl.registerLazySingleton<UserProfileRepository>(
    () => UserProfileRepositoryImpl(remoteDataSource: sl()),
  );
```

with:

```dart
  sl.registerLazySingleton<UserProfileRepository>(
    () => UserProfileRepositoryImpl(
      remoteDataSource: sl(),
      localDataSource: sl(),
    ),
  );
```

(`AppMetadataLocalDataSource` is already registered in `register_core_module.dart`.)

- [ ] **Step 7: Run test to verify it passes**

Run: `flutter test test/data/repositories/user_profile_repository_impl_test.dart test/data/repositories/app_session_repository_impl_test.dart`
Expected: PASS.

Run: `flutter analyze --no-fatal-infos`
Expected: no errors or warnings.

- [ ] **Step 8: Commit**

```bash
dart format lib/core/constants/app_metadata_keys.dart lib/domain/repositories/user_profile_repository.dart lib/data/repositories/user_profile_repository_impl.dart lib/data/repositories/app_session_repository_impl.dart lib/injection/modules/register_profile_module.dart test/data/repositories/user_profile_repository_impl_test.dart test/data/repositories/app_session_repository_impl_test.dart
dart run tool/check_conventions.dart
git add lib/core/constants/app_metadata_keys.dart lib/domain/repositories/user_profile_repository.dart lib/data/repositories/user_profile_repository_impl.dart lib/data/repositories/app_session_repository_impl.dart lib/injection/modules/register_profile_module.dart test/data/repositories/user_profile_repository_impl_test.dart test/data/repositories/app_session_repository_impl_test.dart
git commit -m "$(cat <<'EOF'
feat(profile): keep a copy of the signed-in user's profile on the phone

getProfile/upsertProfile write the signed-in user's own profile to
app_metadata (session.user_profile); getCachedProfile reads it back
and returns null for a different user id. clearSession deletes it.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
EOF
)"
```

---

### Task 3: `ProfileCubit`: fast start, cached profile, live session reload, offline messages

**Files:**
- Modify: `lib/features/profile/application/profile_cubit.dart` (whole file)
- Test: `test/features/profile/application/profile_cubit_test.dart`
- Test: `test/features/profile/presentation/profile_page_test.dart` (setUp stubs)
- Test: `test/app/auth_gate_test.dart` (one new case)

**Interfaces:**
- Consumes:
  - `AppSessionRepository.getCurrentSession()` and `watchSessionChanges()` (Task 1)
  - `UserProfileRepository.getCachedProfile(String)` (Task 2), `getProfile`, `upsertProfile`
  - `SessionSyncService.onSessionEstablished` / `runManualRefresh()`
  - `AuthSessionService.signOut()`
  - `SessionLookupFailure` (`core/errors/failures.dart`), `NetworkSyncFailure` (`core/errors/sync_failures.dart`)
- Produces:
  - `ProfileCubit.offlineEditMessage` — `static const String` = `"You're offline — connect to edit your profile."`
  - `loadProfile()` emits `session` + `hasLoaded: true` as soon as the local lookup returns, then the cached profile, then the remote profile. A profile is applied only while `state.session?.user.id` still equals the requested id.
  - The cubit subscribes to `watchSessionChanges()` and re-reads the session. It ignores events while `signOut()` runs and keeps the current state when the re-read fails.
  - `refreshProfile()` clears the session only on `SessionLookupFailure`.
  - `updateProfile` / `updateUsername` map `NetworkSyncFailure` to `offlineEditMessage`.
  - `ProfileCubit.countUnsyncedChanges()` is **not** added here; it lands in Task 6 (see Contract notes).

- [ ] **Step 1: Write the failing cubit tests**

In `test/features/profile/application/profile_cubit_test.dart`:

(a) Add this import after `import 'package:fitness_tracker/core/errors/failures.dart';`:

```dart
import 'package:fitness_tracker/core/errors/sync_failures.dart';
```

(b) Replace:

```dart
  late StreamController<void> sessionEstablishedController;
```

with:

```dart
  late StreamController<void> sessionEstablishedController;
  late StreamController<void> sessionChangesController;
```

(c) Replace:

```dart
    sessionEstablishedController = StreamController<void>.broadcast();
    when(
      () => mockSyncService.onSessionEstablished,
    ).thenAnswer((_) => sessionEstablishedController.stream);

    sut = ProfileCubit(
```

with:

```dart
    sessionEstablishedController = StreamController<void>.broadcast();
    when(
      () => mockSyncService.onSessionEstablished,
    ).thenAnswer((_) => sessionEstablishedController.stream);

    sessionChangesController = StreamController<void>.broadcast();
    when(
      () => mockSessionRepo.watchSessionChanges(),
    ).thenAnswer((_) => sessionChangesController.stream);

    when(
      () => mockProfileRepo.getCachedProfile(any()),
    ).thenAnswer((_) async => const Right(null));

    sut = ProfileCubit(
```

(d) Replace:

```dart
  tearDown(() async {
    await sut.close();
    await sessionEstablishedController.close();
  });
```

with:

```dart
  tearDown(() async {
    await sut.close();
    await sessionEstablishedController.close();
    await sessionChangesController.close();
  });
```

(e) Append the new tests at the end of `main()`. Replace the file's tail:

```dart
      // Reaching here without a StateError is the assertion.
    });
  });
}
```

with:

```dart
      // Reaching here without a StateError is the assertion.
    });
  });

  // ---------------------------------------------------------------------------
  // Fast start: the phone's session opens the app; the profile follows
  // ---------------------------------------------------------------------------
  group('fast start', () {
    final UserProfile cachedProfile = testProfile.copyWith(
      displayName: 'Alice (cached)',
    );

    test(
      'loadProfile emits session and hasLoaded before the remote profile returns',
      () async {
        final Completer<Either<Failure, UserProfile?>> remote =
            Completer<Either<Failure, UserProfile?>>();
        when(
          () => mockSessionRepo.getCurrentSession(),
        ).thenAnswer((_) async => Right(authenticatedSession));
        when(
          () => mockProfileRepo.getProfile('user-1'),
        ).thenAnswer((_) => remote.future);

        final Future<void> loading = sut.loadProfile();
        await pumpEventQueue();

        expect(sut.state.session, authenticatedSession);
        expect(sut.state.hasLoaded, isTrue);
        expect(sut.state.isLoading, isFalse);
        expect(sut.state.userProfile, isNull);

        remote.complete(Right(testProfile));
        await loading;

        expect(sut.state.userProfile, testProfile);
      },
    );

    test('shows the cached profile, then the fresh remote profile', () async {
      final Completer<Either<Failure, UserProfile?>> remote =
          Completer<Either<Failure, UserProfile?>>();
      when(
        () => mockSessionRepo.getCurrentSession(),
      ).thenAnswer((_) async => Right(authenticatedSession));
      when(
        () => mockProfileRepo.getCachedProfile('user-1'),
      ).thenAnswer((_) async => Right(cachedProfile));
      when(
        () => mockProfileRepo.getProfile('user-1'),
      ).thenAnswer((_) => remote.future);

      final Future<void> loading = sut.loadProfile();
      await pumpEventQueue();

      expect(sut.state.userProfile, cachedProfile);

      remote.complete(Right(testProfile));
      await loading;

      expect(sut.state.userProfile, testProfile);
    });

    test('keeps the cached profile when the server cannot be reached', () async {
      when(
        () => mockSessionRepo.getCurrentSession(),
      ).thenAnswer((_) async => Right(authenticatedSession));
      when(
        () => mockProfileRepo.getCachedProfile('user-1'),
      ).thenAnswer((_) async => Right(cachedProfile));
      when(
        () => mockProfileRepo.getProfile('user-1'),
      ).thenAnswer((_) async => const Left(NetworkSyncFailure('offline')));

      await sut.loadProfile();

      expect(sut.state.userProfile, cachedProfile);
      expect(sut.state.session, authenticatedSession);
      expect(sut.state.errorMessage, isNull);
    });

    test('ignores a late remote profile after sign-out', () async {
      final Completer<Either<Failure, UserProfile?>> remote =
          Completer<Either<Failure, UserProfile?>>();
      when(
        () => mockSessionRepo.getCurrentSession(),
      ).thenAnswer((_) async => Right(authenticatedSession));
      when(
        () => mockProfileRepo.getProfile('user-1'),
      ).thenAnswer((_) => remote.future);

      final Future<void> loading = sut.loadProfile();
      await pumpEventQueue();

      when(() => mockAuthService.signOut()).thenAnswer(
        (_) async => const SessionSyncActionResult(
          status: SessionSyncActionStatus.completed,
          message: 'sign-out completed successfully',
        ),
      );
      when(
        () => mockSessionRepo.getCurrentSession(),
      ).thenAnswer((_) async => const Left(SessionLookupFailure()));
      await sut.signOut();
      expect(sut.state.session, isNull);

      remote.complete(Right(testProfile));
      await loading;

      expect(sut.state.session, isNull);
      expect(sut.state.userProfile, isNull);
    });

    test('ignores a late remote profile for a different user', () async {
      const AppUser otherUser = AppUser(id: 'user-2', email: 'bob@example.com');
      final Completer<Either<Failure, UserProfile?>> remote =
          Completer<Either<Failure, UserProfile?>>();
      when(
        () => mockSessionRepo.getCurrentSession(),
      ).thenAnswer((_) async => Right(authenticatedSession));
      when(
        () => mockProfileRepo.getProfile('user-1'),
      ).thenAnswer((_) => remote.future);
      when(
        () => mockProfileRepo.getProfile('user-2'),
      ).thenAnswer((_) async => const Right(null));

      final Future<void> loading = sut.loadProfile();
      await pumpEventQueue();

      when(
        () => mockSessionRepo.getCurrentSession(),
      ).thenAnswer((_) async => const Right(AppSession(user: otherUser)));
      sessionChangesController.add(null);
      await pumpEventQueue();
      expect(sut.state.session?.user.id, 'user-2');

      remote.complete(Right(testProfile));
      await loading;

      expect(sut.state.session?.user.id, 'user-2');
      expect(sut.state.userProfile, isNull);
    });
  });

  // ---------------------------------------------------------------------------
  // Live session changes (lost / restored server login)
  // ---------------------------------------------------------------------------
  group('session changes', () {
    test('re-reads the phone session when watchSessionChanges fires', () async {
      await preloadAuthenticated();
      final AppSession reauthSession = authenticatedSession.copyWith(
        needsReauthentication: true,
      );
      when(
        () => mockSessionRepo.getCurrentSession(),
      ).thenAnswer((_) async => Right(reauthSession));

      sessionChangesController.add(null);
      await pumpEventQueue();

      expect(sut.state.session, reauthSession);
      expect(sut.state.session!.needsReauthentication, isTrue);
      // Same user: the profile stays and is not fetched again.
      expect(sut.state.userProfile, testProfile);
      verify(() => mockProfileRepo.getProfile('user-1')).called(1);
    });

    test('ignores session changes while signOut is in progress', () async {
      await preloadAuthenticated();
      final Completer<SessionSyncActionResult> signOutResult =
          Completer<SessionSyncActionResult>();
      when(
        () => mockAuthService.signOut(),
      ).thenAnswer((_) => signOutResult.future);

      final Future<void> signingOut = sut.signOut();
      clearInteractions(mockSessionRepo);

      // The user's own sign-out also makes gotrue emit signedOut.
      sessionChangesController.add(null);
      await pumpEventQueue();

      verifyNever(() => mockSessionRepo.getCurrentSession());

      when(
        () => mockSessionRepo.getCurrentSession(),
      ).thenAnswer((_) async => const Left(SessionLookupFailure()));
      signOutResult.complete(
        const SessionSyncActionResult(
          status: SessionSyncActionStatus.completed,
          message: 'sign-out completed successfully',
        ),
      );
      await signingOut;

      expect(sut.state.session, isNull);
    });

    test('keeps the current session when the re-read fails', () async {
      await preloadAuthenticated();
      when(
        () => mockSessionRepo.getCurrentSession(),
      ).thenAnswer((_) async => const Left(DatabaseFailure('locked')));

      sessionChangesController.add(null);
      await pumpEventQueue();

      expect(sut.state.session, authenticatedSession);
      expect(sut.state.userProfile, testProfile);
      expect(sut.state.errorMessage, isNull);
    });
  });

  // ---------------------------------------------------------------------------
  // refreshProfile
  // ---------------------------------------------------------------------------
  group('refreshProfile', () {
    setUp(() {
      when(() => mockSyncService.runManualRefresh()).thenAnswer(
        (_) async => const SessionSyncActionResult(
          status: SessionSyncActionStatus.completed,
          message: 'manual refresh completed successfully',
        ),
      );
    });

    test(
      'keeps the session when the session lookup fails for a non-auth reason',
      () async {
        await preloadAuthenticated();
        when(
          () => mockSessionRepo.getCurrentSession(),
        ).thenAnswer((_) async => const Left(DatabaseFailure('db locked')));

        await sut.refreshProfile();

        expect(sut.state.session, authenticatedSession);
        expect(sut.state.userProfile, testProfile);
        expect(sut.state.isLoading, isFalse);
        expect(sut.state.errorMessage, 'db locked');
      },
    );

    test('clears the session when no user is signed in', () async {
      await preloadAuthenticated();
      when(
        () => mockSessionRepo.getCurrentSession(),
      ).thenAnswer((_) async => const Left(SessionLookupFailure()));

      await sut.refreshProfile();

      expect(sut.state.session, isNull);
      expect(sut.state.userProfile, isNull);
    });
  });

  // ---------------------------------------------------------------------------
  // Offline profile edits
  // ---------------------------------------------------------------------------
  group('offline profile edits', () {
    test('updateProfile shows the offline message on a network failure', () async {
      await preloadAuthenticated();
      when(() => mockProfileRepo.upsertProfile(any())).thenAnswer(
        (_) async => const Left(NetworkSyncFailure('remote request timed out')),
      );

      await sut.updateProfile(testProfile.copyWith(displayName: 'Alice B'));

      expect(sut.state.errorMessage, ProfileCubit.offlineEditMessage);
      expect(
        sut.state.errorMessage,
        "You're offline — connect to edit your profile.",
      );
      expect(sut.state.userProfile, testProfile);
      expect(sut.state.isLoading, isFalse);
    });

    test('updateUsername shows the offline message on a network failure', () async {
      await preloadAuthenticated();
      when(
        () => mockProfileRepo.upsertProfile(any()),
      ).thenAnswer((_) async => const Left(NetworkSyncFailure('offline')));

      final bool result = await sut.updateUsername('alice_2');

      expect(result, isFalse);
      expect(sut.state.errorMessage, ProfileCubit.offlineEditMessage);
    });
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/features/profile/application/profile_cubit_test.dart`
Expected: FAIL. `ProfileCubit.offlineEditMessage` doesn't exist, which is a compile error. After that is fixed, the behaviour tests would still fail: no session before the remote returns, no reaction to `watchSessionChanges`, `refreshProfile` clears the session on `DatabaseFailure`, and a late profile is applied after sign-out.

- [ ] **Step 3: Rewrite `ProfileCubit`**

Replace the whole of `lib/features/profile/application/profile_cubit.dart` with:

```dart
import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/auth/auth_session_service.dart';
import '../../../core/errors/failures.dart';
import '../../../core/errors/sync_failures.dart';
import '../../../core/session/session_sync_service.dart';
import '../../../core/validation/username_validator.dart';
import '../../../domain/entities/app_session.dart';
import '../../../domain/entities/user_profile.dart';
import '../../../domain/repositories/app_session_repository.dart';
import '../../../domain/repositories/user_profile_repository.dart';

class ProfileState extends Equatable {
  const ProfileState({
    required this.session,
    required this.isLoading,
    required this.hasLoaded,
    this.userProfile,
    this.errorMessage,
  });

  /// Null when the cubit has not yet resolved a session, or when session
  /// lookup failed (the auth gate normally prevents this from being null
  /// in a steady state).
  final AppSession? session;
  final bool isLoading;
  final bool hasLoaded;
  final UserProfile? userProfile;
  final String? errorMessage;

  factory ProfileState.initial() {
    return const ProfileState(
      session: null,
      isLoading: false,
      hasLoaded: false,
      userProfile: null,
      errorMessage: null,
    );
  }

  ProfileState copyWith({
    AppSession? session,
    bool clearSession = false,
    bool? isLoading,
    bool? hasLoaded,
    UserProfile? userProfile,
    bool clearUserProfile = false,
    String? errorMessage,
    bool clearErrorMessage = false,
  }) {
    return ProfileState(
      session: clearSession ? null : (session ?? this.session),
      isLoading: isLoading ?? this.isLoading,
      hasLoaded: hasLoaded ?? this.hasLoaded,
      userProfile: clearUserProfile ? null : (userProfile ?? this.userProfile),
      errorMessage: clearErrorMessage
          ? null
          : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  List<Object?> get props => <Object?>[
    session,
    isLoading,
    hasLoaded,
    userProfile,
    errorMessage,
  ];
}

class ProfileCubit extends Cubit<ProfileState> {
  ProfileCubit({
    required AppSessionRepository repository,
    required SessionSyncService sessionSyncService,
    required AuthSessionService authSessionService,
    required UserProfileRepository userProfileRepository,
  }) : _repository = repository,
       _sessionSyncService = sessionSyncService,
       _authSessionService = authSessionService,
       _userProfileRepository = userProfileRepository,
       super(ProfileState.initial()) {
    // Reactively reload when a new authenticated session is established
    // (sign-in / sign-up / OTP). Without this, AuthGate — which keys off
    // ProfileState.session — would not swap to the app until a manual restart
    // re-ran loadProfile(). Mirrors AppSettingsCubit's subscription to
    // AppSettingsRepository.watchSettings().
    _onSessionEstablishedSub = _sessionSyncService.onSessionEstablished.listen((
      _,
    ) {
      if (isClosed) return;
      unawaited(loadProfile());
    });

    // A server-login change (gotrue dropped the session, a token refresh,
    // a re-sign-in) can flip AppSession.needsReauthentication. Re-read the
    // phone's session so the "Sign in again to sync" banner appears or
    // disappears without a restart. Ignored while signOut() runs: the
    // user's own sign-out also emits gotrue `signedOut`, and signOut()
    // settles the final state itself.
    _sessionChangesSub = _repository.watchSessionChanges().listen((_) {
      if (isClosed || _isSigningOut) return;
      unawaited(_reloadSession());
    });
  }

  /// Shown when a profile edit can't reach the server. Profile editing is
  /// online-only; everything else works offline.
  static const String offlineEditMessage =
      "You're offline — connect to edit your profile.";

  final AppSessionRepository _repository;
  final SessionSyncService _sessionSyncService;
  final AuthSessionService _authSessionService;
  final UserProfileRepository _userProfileRepository;
  late final StreamSubscription<void> _onSessionEstablishedSub;
  late final StreamSubscription<void> _sessionChangesSub;
  bool _isSigningOut = false;

  @override
  Future<void> close() async {
    await _onSessionEstablishedSub.cancel();
    await _sessionChangesSub.cancel();
    return super.close();
  }

  Future<void> ensureLoaded() async {
    if (state.hasLoaded || state.isLoading) {
      return;
    }

    await _loadProfile();
  }

  Future<void> loadProfile() async {
    await _loadProfile();
  }

  Future<void> refreshProfile() async {
    emit(state.copyWith(isLoading: true, clearErrorMessage: true));

    final refreshResult = await _sessionSyncService.runManualRefresh();
    final sessionResult = await _repository.getCurrentSession();
    if (isClosed) return;

    final String? refreshError = refreshResult.isSuccess
        ? null
        : refreshResult.message;

    final AppSession? session = sessionResult.fold<AppSession?>(
      (failure) {
        if (failure is SessionLookupFailure) {
          // Neither the server nor the phone has a user: signed out.
          emit(
            state.copyWith(
              clearSession: true,
              isLoading: false,
              hasLoaded: true,
              clearUserProfile: true,
              errorMessage: _combineMessages(
                primary: refreshError,
                fallback: failure.message,
              ),
            ),
          );
        } else {
          // A failed local read is not a sign-out. Keep what is on screen.
          emit(
            state.copyWith(
              isLoading: false,
              hasLoaded: true,
              errorMessage: _combineMessages(
                primary: refreshError,
                fallback: failure.message,
              ),
            ),
          );
        }
        return null;
      },
      (session) {
        emit(
          state.copyWith(
            session: session,
            isLoading: false,
            hasLoaded: true,
            clearUserProfile: state.session?.user.id != session.user.id,
            errorMessage: refreshError,
            clearErrorMessage: refreshError == null,
          ),
        );
        return session;
      },
    );

    if (session != null) {
      await _loadUserProfile(session.user.id);
    }
  }

  Future<void> signOut() async {
    _isSigningOut = true;
    try {
      emit(state.copyWith(isLoading: true, clearErrorMessage: true));

      final signOutResult = await _authSessionService.signOut();
      final sessionResult = await _repository.getCurrentSession();
      if (isClosed) return;

      sessionResult.fold(
        (failure) {
          emit(
            state.copyWith(
              clearSession: true,
              isLoading: false,
              hasLoaded: true,
              clearUserProfile: true,
              errorMessage: signOutResult.isSuccess
                  ? failure.message
                  : _combineMessages(
                      primary: signOutResult.message,
                      fallback: failure.message,
                    ),
            ),
          );
        },
        (session) {
          emit(
            state.copyWith(
              session: session,
              isLoading: false,
              hasLoaded: true,
              clearUserProfile: true,
              errorMessage: signOutResult.isSuccess
                  ? null
                  : signOutResult.message,
            ),
          );
        },
      );
    } finally {
      _isSigningOut = false;
    }
  }

  /// Saves [updated] to the remote and refreshes the in-state profile on success.
  Future<void> updateProfile(UserProfile updated) async {
    emit(state.copyWith(isLoading: true, clearErrorMessage: true));

    final result = await _userProfileRepository.upsertProfile(updated);
    if (isClosed) return;

    result.fold(
      (failure) {
        emit(
          state.copyWith(
            isLoading: false,
            errorMessage: _editFailureMessage(failure),
          ),
        );
      },
      (profile) {
        emit(
          state.copyWith(
            userProfile: profile,
            isLoading: false,
            clearErrorMessage: true,
          ),
        );
      },
    );
  }

  /// Renames the signed-in user. Validates locally first, no-ops when the
  /// username is unchanged, and otherwise persists via [upsertProfile].
  ///
  /// Returns `true` on success (or when there was nothing to change) and
  /// `false` on validation/persistence failure, in which case
  /// [ProfileState.errorMessage] carries a user-facing reason.
  Future<bool> updateUsername(String rawUsername) async {
    final UserProfile? profile = state.userProfile;
    if (profile == null) {
      emit(
        state.copyWith(
          errorMessage: 'You must be signed in to change your username.',
        ),
      );
      return false;
    }

    final String username = rawUsername.trim();

    final String? validationError = UsernameValidator.validate(username);
    if (validationError != null) {
      emit(state.copyWith(errorMessage: validationError));
      return false;
    }

    if (username == profile.username) {
      return true;
    }

    emit(state.copyWith(isLoading: true, clearErrorMessage: true));

    final result = await _userProfileRepository.upsertProfile(
      profile.copyWith(username: username, updatedAt: DateTime.now()),
    );
    if (isClosed) return false;

    return result.fold(
      (failure) {
        emit(
          state.copyWith(
            isLoading: false,
            errorMessage: _editFailureMessage(failure),
          ),
        );
        return false;
      },
      (updated) {
        emit(
          state.copyWith(
            userProfile: updated,
            isLoading: false,
            clearErrorMessage: true,
          ),
        );
        return true;
      },
    );
  }

  void clearError() {
    if (state.errorMessage == null) {
      return;
    }

    emit(state.copyWith(clearErrorMessage: true));
  }

  // ---------------------------------------------------------------------------
  // Private helpers
  // ---------------------------------------------------------------------------

  /// The phone's session is enough to open the app: `hasLoaded` goes true
  /// as soon as the local lookup returns. The profile follows from the
  /// phone copy, then the server, without holding up the splash.
  Future<void> _loadProfile() async {
    emit(state.copyWith(isLoading: true, clearErrorMessage: true));

    final sessionResult = await _repository.getCurrentSession();
    if (isClosed) return;

    final AppSession? session = sessionResult.fold<AppSession?>(
      (failure) {
        emit(
          state.copyWith(
            clearSession: true,
            isLoading: false,
            hasLoaded: true,
            clearUserProfile: true,
            errorMessage: failure.message,
          ),
        );
        return null;
      },
      (session) {
        emit(
          state.copyWith(
            session: session,
            isLoading: false,
            hasLoaded: true,
            clearErrorMessage: true,
            clearUserProfile: state.session?.user.id != session.user.id,
          ),
        );
        return session;
      },
    );

    if (session != null) {
      await _loadUserProfile(session.user.id);
    }
  }

  /// Re-reads the phone's session after a server-login change. A failed
  /// lookup is not acted on: only the user's own sign-out removes the
  /// phone's session, and [signOut] handles that path.
  Future<void> _reloadSession() async {
    final sessionResult = await _repository.getCurrentSession();
    if (isClosed || _isSigningOut) return;

    final AppSession? session = sessionResult.fold<AppSession?>(
      (_) => null,
      (session) => session,
    );
    if (session == null) return;

    final bool sameUser = state.session?.user.id == session.user.id;
    emit(
      state.copyWith(
        session: session,
        hasLoaded: true,
        clearUserProfile: !sameUser,
      ),
    );

    if (!sameUser) {
      await _loadUserProfile(session.user.id);
    }
  }

  /// Loads the profile for [userId]: the phone copy first, then the
  /// server. Each result is applied only while [userId] is still the
  /// session user, so a late response can't resurrect a signed-out session
  /// or show another account's profile.
  Future<void> _loadUserProfile(String userId) async {
    final cachedResult = await _userProfileRepository.getCachedProfile(userId);
    final UserProfile? cached = cachedResult.fold<UserProfile?>(
      (_) => null,
      (profile) => profile,
    );
    if (cached != null && _isCurrentUser(userId)) {
      emit(state.copyWith(userProfile: cached));
    }

    final remoteResult = await _userProfileRepository.getProfile(userId);
    final UserProfile? remote = remoteResult.fold<UserProfile?>(
      (_) => null,
      (profile) => profile,
    );
    if (remote != null && _isCurrentUser(userId)) {
      emit(state.copyWith(userProfile: remote));
    }
  }

  bool _isCurrentUser(String userId) =>
      !isClosed && state.session?.user.id == userId;

  /// Profile edits go straight to the server. A network failure (no
  /// connection, or the 10-second request limit) gets a plain offline
  /// message instead of the transport error.
  String _editFailureMessage(Failure failure) =>
      failure is NetworkSyncFailure ? offlineEditMessage : failure.message;

  String _combineMessages({
    required String? primary,
    required String fallback,
  }) {
    if (primary == null || primary.isEmpty) {
      return fallback;
    }

    return '$primary | $fallback';
  }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/features/profile/application/profile_cubit_test.dart`
Expected: PASS (all tests, 14 new).

- [ ] **Step 5: Update the profile page test's stubs (it now fails)**

Run: `flutter test test/features/profile/presentation/profile_page_test.dart`
Expected: FAIL. The cubit now calls `repository.watchSessionChanges()` in its constructor and `getCachedProfile` while loading. Unstubbed mocktail calls return `null` (`type 'Null' is not a subtype of type 'Stream<void>'`).

In `test/features/profile/presentation/profile_page_test.dart`, replace:

```dart
    when(
      () => userProfileRepository.getProfile(any()),
    ).thenAnswer((_) async => const Left(CacheFailure('no profile')));
  });
```

with:

```dart
    when(
      () => userProfileRepository.getProfile(any()),
    ).thenAnswer((_) async => const Left(CacheFailure('no profile')));

    // ProfileCubit subscribes to session changes in its constructor and
    // reads the phone's profile copy before the server's.
    when(
      () => repository.watchSessionChanges(),
    ).thenAnswer((_) => const Stream<void>.empty());
    when(
      () => userProfileRepository.getCachedProfile(any()),
    ).thenAnswer((_) async => const Right(null));
  });
```

Run: `flutter test test/features/profile/presentation/profile_page_test.dart`
Expected: PASS.

- [ ] **Step 6: Add the auth-gate regression case (re-auth session stays in the app)**

In `test/app/auth_gate_test.dart`, replace the file's tail:

```dart
      // After the authenticated state arrives: authenticated child shown, sign-in page still absent.
      await tester.pump();

      expect(find.byKey(_authenticatedChildKey), findsOneWidget);
      expect(find.byType(SignInPage), findsNothing);
    },
  );
}
```

with:

```dart
      // After the authenticated state arrives: authenticated child shown, sign-in page still absent.
      await tester.pump();

      expect(find.byKey(_authenticatedChildKey), findsOneWidget);
      expect(find.byType(SignInPage), findsNothing);
    },
  );

  testWidgets(
    'renders authenticatedChild when the session needs re-authentication',
    (tester) async {
      final cubit = _MockProfileCubit();
      when(() => cubit.state).thenReturn(
        const ProfileState(
          session: AppSession(
            user: AppUser(id: 'user-1', email: 'user-1@test.com'),
            needsReauthentication: true,
          ),
          isLoading: false,
          hasLoaded: true,
        ),
      );

      await tester.pumpWidget(_harness(cubit));

      // A lost server login keeps the user in the app; only their own
      // sign-out leads to SignInPage.
      expect(find.byKey(_authenticatedChildKey), findsOneWidget);
      expect(find.byType(SignInPage), findsNothing);
    },
  );
}
```

Run: `flutter test test/app/auth_gate_test.dart`
Expected: PASS. `AuthGate` already keys only off `session != null`, so this case passes as soon as it's added. It guards that behaviour against future gate changes.

- [ ] **Step 7: Analyze**

Run: `flutter analyze --no-fatal-infos`
Expected: no errors or warnings.

- [ ] **Step 8: Commit**

```bash
dart format lib/features/profile/application/profile_cubit.dart test/features/profile/application/profile_cubit_test.dart test/features/profile/presentation/profile_page_test.dart test/app/auth_gate_test.dart
dart run tool/check_conventions.dart
git add lib/features/profile/application/profile_cubit.dart test/features/profile/application/profile_cubit_test.dart test/features/profile/presentation/profile_page_test.dart test/app/auth_gate_test.dart
git commit -m "$(cat <<'EOF'
feat(profile): open the app without waiting for the server profile

ProfileCubit emits the session and hasLoaded as soon as the local
lookup returns, then the phone copy of the profile, then the server
copy, applied only while the same user is still signed in. It reloads
the session on watchSessionChanges (ignored during sign-out), keeps the
session on a non-auth refresh failure, and shows an offline message for
profile edits that fail with a network error.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
EOF
)"
```

---

### Task 4: 10-second limit on every server request

**Files:**
- Modify: `lib/core/constants/app_constants.dart:92-95`
- Modify: `lib/data/datasources/remote/remote_datasource_guard.dart` (whole file)
- Test: `test/data/datasources/remote/remote_datasource_guard_test.dart` (whole file; today it's an empty group)

**Interfaces:**
- Consumes: `NetworkSyncException`, `AuthSyncException`, `RemoteSyncException`, gotrue `AuthException`, postgrest `PostgrestException`, `dart:io` `SocketException`, `dart:async` `TimeoutException`.
- Produces:
  - `AppConstants.remoteRequestTimeout` = `Duration(seconds: 10)`, replacing the unused `networkTimeout`.
  - `RemoteDatasourceGuard.run` wraps the action in `.timeout(AppConstants.remoteRequestTimeout)`. A timeout surfaces as `NetworkSyncException`.

- [ ] **Step 1: Write the failing test**

Replace the whole of `test/data/datasources/remote/remote_datasource_guard_test.dart` with:

```dart
import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:fitness_tracker/core/constants/app_constants.dart';
import 'package:fitness_tracker/core/errors/sync_exceptions.dart';
import 'package:fitness_tracker/data/datasources/remote/remote_datasource_guard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthException, PostgrestException;

void main() {
  group('RemoteDatasourceGuard', () {
    test('returns the action result', () async {
      expect(await RemoteDatasourceGuard.run(() async => 42), 42);
    });

    test('the request time limit is 10 seconds', () {
      expect(AppConstants.remoteRequestTimeout, const Duration(seconds: 10));
    });

    test(
      'a request that never answers fails as a network error at the time limit',
      () {
        fakeAsync((FakeAsync async) {
          Object? error;
          RemoteDatasourceGuard.run<int>(() => Completer<int>().future).then<void>(
            (_) {},
            onError: (Object e) {
              error = e;
            },
          );

          async.elapse(
            AppConstants.remoteRequestTimeout - const Duration(milliseconds: 1),
          );
          expect(error, isNull);

          async.elapse(const Duration(milliseconds: 1));
          expect(error, isA<NetworkSyncException>());
        });
      },
    );

    test('maps SocketException to NetworkSyncException', () async {
      await expectLater(
        RemoteDatasourceGuard.run<void>(
          () async => throw const SocketException('no route to host'),
        ),
        throwsA(isA<NetworkSyncException>()),
      );
    });

    test('maps AuthException to AuthSyncException', () async {
      await expectLater(
        RemoteDatasourceGuard.run<void>(
          () async => throw const AuthException('token expired'),
        ),
        throwsA(isA<AuthSyncException>()),
      );
    });

    test('maps PostgrestException to RemoteSyncException', () async {
      await expectLater(
        RemoteDatasourceGuard.run<void>(
          () async => throw const PostgrestException(message: 'boom'),
        ),
        throwsA(isA<RemoteSyncException>()),
      );
    });

    test('passes sync exceptions through unchanged', () async {
      await expectLater(
        RemoteDatasourceGuard.run<void>(
          () async => throw const RemoteSyncException('username taken'),
        ),
        throwsA(
          isA<RemoteSyncException>().having(
            (RemoteSyncException e) => e.message,
            'message',
            'username taken',
          ),
        ),
      );
    });
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/data/datasources/remote/remote_datasource_guard_test.dart`
Expected: FAIL. The test doesn't compile: `Member not found: 'remoteRequestTimeout'`.

- [ ] **Step 3: Write minimal implementation**

In `lib/core/constants/app_constants.dart`, replace:

```dart
  // ==================== NETWORK (for future use) ====================
  static const Duration networkTimeout = Duration(seconds: 30);
  static const int maxRetryAttempts = 3;
```

with:

```dart
  // ==================== NETWORK ====================
  /// Upper bound for one server request made through
  /// `RemoteDatasourceGuard.run`. A request that takes longer fails as a
  /// network error, so callers fall back to the phone's data instead of
  /// waiting forever on Wi-Fi without internet.
  static const Duration remoteRequestTimeout = Duration(seconds: 10);
  static const int maxRetryAttempts = 3;
```

Replace the whole of `lib/data/datasources/remote/remote_datasource_guard.dart` with:

```dart
import 'dart:async';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/errors/sync_exceptions.dart';

class RemoteDatasourceGuard {
  const RemoteDatasourceGuard._();

  /// Runs one server request with a time limit
  /// ([AppConstants.remoteRequestTimeout]) and maps transport errors to the
  /// sync exception types. A request that hits the limit becomes a
  /// [NetworkSyncException], which every offline-tolerant caller already
  /// treats as "use the phone's data". A timed-out write stays
  /// `pendingUpload` and is re-pushed by id on the next sync.
  static Future<T> run<T>(Future<T> Function() action) async {
    try {
      return await action().timeout(AppConstants.remoteRequestTimeout);
    } on AuthSyncException {
      rethrow;
    } on NetworkSyncException {
      rethrow;
    } on RemoteSyncException {
      rethrow;
    } on AuthException catch (e) {
      throw AuthSyncException(e.message, cause: e);
    } on PostgrestException catch (e) {
      throw RemoteSyncException(e.message, cause: e);
    } on SocketException catch (e) {
      throw NetworkSyncException(e.message, cause: e);
    } on TimeoutException catch (e) {
      throw NetworkSyncException(
        e.message ?? 'remote request timed out',
        cause: e,
      );
    }
  }
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/data/datasources/remote/remote_datasource_guard_test.dart`
Expected: PASS (7 tests).

Run: `grep -rn "networkTimeout" lib test`
Expected: no output.

Run: `flutter analyze --no-fatal-infos`
Expected: no errors or warnings.

- [ ] **Step 5: Commit**

```bash
dart format lib/core/constants/app_constants.dart lib/data/datasources/remote/remote_datasource_guard.dart test/data/datasources/remote/remote_datasource_guard_test.dart
dart run tool/check_conventions.dart
git add lib/core/constants/app_constants.dart lib/data/datasources/remote/remote_datasource_guard.dart test/data/datasources/remote/remote_datasource_guard_test.dart
git commit -m "$(cat <<'EOF'
fix(sync): give every server request a 10-second limit

RemoteDatasourceGuard.run now times out after
AppConstants.remoteRequestTimeout (10 s, replacing the unused
networkTimeout); the timeout surfaces as NetworkSyncException so
callers fall back to local data instead of hanging.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
EOF
)"
```

---

### Task 5: Sync: reauth skip, watermark fix, resume debounce

**Files:**
- Modify: `lib/core/enums/sync_trigger.dart` (add `connectivityRestored`)
- Modify: `lib/core/config/app_sync_policy.dart:32-38`
- Modify: `lib/core/sync/remote_sync_availability.dart:56-88`
- Modify: `lib/core/sync/sync_orchestrator_impl.dart` (imports, fields/ctor, `_run`, `_runInitialMigration`, `_runFeatureSync`, `_recordSuccessfulCloudSync`)
- Modify: `lib/injection/injection_container.dart:186-195`
- Modify: `lib/app/bootstrap/app_bootstrapper.dart:166-173`
- Test: `test/core/sync/remote_sync_availability_test.dart`
- Test: `test/core/sync/sync_orchestrator_impl_test.dart`

**Interfaces:**
- Consumes: `AppSession.needsReauthentication` (Task 1), `Clock` (`lib/core/time/clock.dart`), `SystemClock` (`lib/core/time/system_clock.dart`), the DI `Clock` registered in `register_core_module.dart:27`, `AppSessionRepository.recordSuccessfulCloudSync(DateTime)`.
- Produces:
  - `SyncTrigger.connectivityRestored` (see Contract notes), enabled in `AppSyncPolicy.productionDefault`
  - `RemoteSyncAvailability.reauthenticationRequiredReason` = `'sign in again to sync'`. The denial is checked after the runtime-policy check and before the network probe.
  - `SyncOrchestratorImpl({..., Clock clock = const SystemClock()})`
  - `SyncOrchestratorImpl.watermarkMargin` = `Duration(minutes: 5)`
  - `SyncOrchestratorImpl.resumeDebounce` = `Duration(minutes: 2)`
  - `SyncOrchestratorImpl.resumeDebouncedMessage` = `'last sync finished less than 2 minutes ago'`
  - Watermark: `recordSuccessfulCloudSync(syncStartedAt - watermarkMargin)`, with `syncStartedAt = clock.now()` taken when the sync lock is acquired.
  - Debounce: an `appResume` run within `resumeDebounce` of the last successful run returns `skipped` before reading the session.

- [ ] **Step 1: Write the failing availability test**

In `test/core/sync/remote_sync_availability_test.dart`, replace:

```dart
  AppSession authenticatedSession({
    bool requiresInitialCloudMigration = false,
  }) {
    return AppSession(
      user: const AppUser(id: 'user-1', email: 'user@test.com'),
      requiresInitialCloudMigration: requiresInitialCloudMigration,
    );
  }
```

with:

```dart
  AppSession authenticatedSession({
    bool requiresInitialCloudMigration = false,
    bool needsReauthentication = false,
  }) {
    return AppSession(
      user: const AppUser(id: 'user-1', email: 'user@test.com'),
      requiresInitialCloudMigration: requiresInitialCloudMigration,
      needsReauthentication: needsReauthentication,
    );
  }
```

Replace:

```dart
  group('RemoteSyncRuntimePolicy.isRemoteSyncConfigured', () {
```

with:

```dart
  test(
    'denies with "sign in again to sync" when the session needs re-authentication, before probing the network',
    () async {
      final availability = RemoteSyncAvailability(
        runtimePolicy: const RemoteSyncRuntimePolicy(
          isSupabaseEnabled: true,
          supabaseUrl: 'https://example.supabase.co',
          supabaseAnonKey: 'anon-key',
        ),
        networkStatusService: networkStatusService,
      );

      final result = await availability.evaluate(
        session: authenticatedSession(needsReauthentication: true),
        trigger: SyncTrigger.appLaunch,
      );

      expect(result.isAllowed, isFalse);
      expect(result.reason, 'sign in again to sync');
      expect(result.reason, RemoteSyncAvailability.reauthenticationRequiredReason);
      verifyNever(() => networkStatusService.isNetworkAvailable());
    },
  );

  group('RemoteSyncRuntimePolicy.isRemoteSyncConfigured', () {
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/core/sync/remote_sync_availability_test.dart`
Expected: FAIL. The test doesn't compile: `Member not found: 'reauthenticationRequiredReason'`.

- [ ] **Step 3: Implement the reauth denial**

In `lib/core/sync/remote_sync_availability.dart`, replace:

```dart
  const RemoteSyncAvailability({
    required this.runtimePolicy,
    required this.networkStatusService,
  });
```

with:

```dart
  const RemoteSyncAvailability({
    required this.runtimePolicy,
    required this.networkStatusService,
  });

  /// Reason given when the server login is gone
  /// ([AppSession.needsReauthentication]). Checked before the network
  /// probe, so no push or pull ever runs with only the anon key.
  static const String reauthenticationRequiredReason = 'sign in again to sync';
```

and replace:

```dart
    final isNetworkAvailable = await networkStatusService.isNetworkAvailable();
```

with:

```dart
    if (session.needsReauthentication) {
      return const RemoteSyncAvailabilityDecision.denied(
        reauthenticationRequiredReason,
      );
    }

    final isNetworkAvailable = await networkStatusService.isNetworkAvailable();
```

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/core/sync/remote_sync_availability_test.dart`
Expected: PASS.

- [ ] **Step 5: Write the failing orchestrator tests (reauth skip, watermark, debounce)**

In `test/core/sync/sync_orchestrator_impl_test.dart`:

(a) Add these imports after `import 'package:fitness_tracker/core/sync/sync_orchestrator_impl.dart';`:

```dart
import 'package:fitness_tracker/core/time/clock.dart';
import 'package:fitness_tracker/core/time/system_clock.dart';
```

(b) Add this class after `class RecordingPostSyncHook implements PostSyncHook { ... }` (i.e. immediately before `void main() {`):

```dart
/// Clock the test moves by hand.
class _TestClock extends Clock {
  _TestClock(this.current);

  DateTime current;

  @override
  DateTime now() => current;

  void advance(Duration by) => current = current.add(by);
}

```

(c) Replace:

```dart
  AppSession authenticatedSession({
    bool requiresInitialCloudMigration = false,
  }) {
    return AppSession(
      user: const AppUser(id: 'user-1', email: 'user@test.com'),
      requiresInitialCloudMigration: requiresInitialCloudMigration,
    );
  }

  SyncOrchestratorImpl buildOrchestrator({
    AppSyncPolicy? policy,
    List<SyncFeature>? features,
  }) {
    return SyncOrchestratorImpl(
      appSessionRepository: repository,
```

with:

```dart
  AppSession authenticatedSession({
    bool requiresInitialCloudMigration = false,
    bool needsReauthentication = false,
  }) {
    return AppSession(
      user: const AppUser(id: 'user-1', email: 'user@test.com'),
      requiresInitialCloudMigration: requiresInitialCloudMigration,
      needsReauthentication: needsReauthentication,
    );
  }

  SyncOrchestratorImpl buildOrchestrator({
    AppSyncPolicy? policy,
    List<SyncFeature>? features,
    Clock? clock,
  }) {
    return SyncOrchestratorImpl(
      clock: clock ?? const SystemClock(),
      appSessionRepository: repository,
```

(d) Replace the file's tail:

```dart
  // "does not broadcast onSyncCompleted for skipped runs" removed: no skip
  // path is reachable now that guest sessions are gone. Failure-path coverage
  // above still proves onSyncCompleted is suppressed when the run never ran.
}
```

with:

```dart
  group('session needs re-authentication', () {
    test(
      'skips with "sign in again to sync" before any network or feature call',
      () async {
        when(() => repository.getCurrentSession()).thenAnswer(
          (_) async => Right(authenticatedSession(needsReauthentication: true)),
        );

        final result = await orchestrator.run(SyncTrigger.appLaunch);

        expect(result.status, SyncRunStatus.skipped);
        expect(result.message, 'sign in again to sync');
        expect(executionLog, isEmpty);
        verifyNever(() => networkStatusService.isNetworkAvailable());
        verifyNever(() => repository.recordSuccessfulCloudSync(any()));
        verifyNever(() => initialCloudMigrationCoordinator.runIfRequired());
      },
    );

    test('does not broadcast onSyncCompleted for the skipped run', () async {
      when(() => repository.getCurrentSession()).thenAnswer(
        (_) async => Right(authenticatedSession(needsReauthentication: true)),
      );
      final emitted = <SyncRunResult>[];
      final sub = orchestrator.onSyncCompleted.listen(emitted.add);

      await orchestrator.run(SyncTrigger.appLaunch);
      await pumpEventQueue();

      expect(emitted, isEmpty);
      await sub.cancel();
    });
  });

  group('watermark', () {
    test('records sync start minus 5 minutes as lastCloudSyncAt', () async {
      final clock = _TestClock(DateTime(2026, 12, 2, 10));
      orchestrator = buildOrchestrator(
        clock: clock,
        features: [
          SyncFeature(
            name: 'workout_sets',
            // The sync itself takes time; the watermark must not move with it.
            pullRemoteChanges: (_, __) async =>
                clock.advance(const Duration(seconds: 40)),
            syncPendingChanges: () async {},
          ),
        ],
      );
      when(
        () => repository.getCurrentSession(),
      ).thenAnswer((_) async => Right(authenticatedSession()));

      await orchestrator.run(SyncTrigger.appLaunch);

      expect(SyncOrchestratorImpl.watermarkMargin, const Duration(minutes: 5));
      verify(
        () => repository.recordSuccessfulCloudSync(DateTime(2026, 12, 2, 9, 55)),
      ).called(1);
    });

    test('the initial cloud migration records the same watermark', () async {
      final clock = _TestClock(DateTime(2026, 12, 2, 10));
      orchestrator = buildOrchestrator(clock: clock);
      when(() => repository.getCurrentSession()).thenAnswer(
        (_) async =>
            Right(authenticatedSession(requiresInitialCloudMigration: true)),
      );
      when(() => initialCloudMigrationCoordinator.runIfRequired()).thenAnswer((
        _,
      ) async {
        clock.advance(const Duration(minutes: 1));
        return const InitialCloudMigrationResult(
          status: InitialCloudMigrationStatus.completed,
          message: 'initial cloud migration completed successfully',
        );
      });

      await orchestrator.run(SyncTrigger.initialSignIn);

      verify(
        () => repository.recordSuccessfulCloudSync(DateTime(2026, 12, 2, 9, 55)),
      ).called(1);
    });
  });

  group('resume debounce', () {
    late _TestClock clock;

    setUp(() {
      clock = _TestClock(DateTime(2026, 12, 2, 10));
      orchestrator = buildOrchestrator(clock: clock);
      when(
        () => repository.getCurrentSession(),
      ).thenAnswer((_) async => Right(authenticatedSession()));
    });

    test(
      'skips an app-resume sync within 2 minutes of the last success, without reading the session',
      () async {
        await orchestrator.run(SyncTrigger.appLaunch);
        clock.advance(const Duration(minutes: 1, seconds: 59));
        clearInteractions(repository);

        final result = await orchestrator.run(SyncTrigger.appResume);

        expect(SyncOrchestratorImpl.resumeDebounce, const Duration(minutes: 2));
        expect(result.status, SyncRunStatus.skipped);
        expect(result.message, SyncOrchestratorImpl.resumeDebouncedMessage);
        verifyNever(() => repository.getCurrentSession());
      },
    );

    test('runs an app-resume sync once 2 minutes have passed', () async {
      await orchestrator.run(SyncTrigger.appLaunch);
      clock.advance(const Duration(minutes: 2));

      final result = await orchestrator.run(SyncTrigger.appResume);

      expect(result.status, SyncRunStatus.completed);
    });

    test(
      'launch, manual refresh and connectivity-restored syncs are not debounced',
      () async {
        await orchestrator.run(SyncTrigger.appLaunch);

        expect(
          (await orchestrator.run(SyncTrigger.manualRefresh)).status,
          SyncRunStatus.completed,
        );
        expect(
          (await orchestrator.run(SyncTrigger.connectivityRestored)).status,
          SyncRunStatus.completed,
        );
        expect(
          (await orchestrator.run(SyncTrigger.appLaunch)).status,
          SyncRunStatus.completed,
        );
      },
    );

    test('a failed sync does not start the debounce window', () async {
      when(
        () => repository.getCurrentSession(),
      ).thenAnswer((_) async => const Left(CacheFailure('session unavailable')));
      await orchestrator.run(SyncTrigger.appLaunch);

      when(
        () => repository.getCurrentSession(),
      ).thenAnswer((_) async => Right(authenticatedSession()));
      final result = await orchestrator.run(SyncTrigger.appResume);

      expect(result.status, SyncRunStatus.completed);
    });
  });
}
```

- [ ] **Step 6: Run test to verify it fails**

Run: `flutter test test/core/sync/sync_orchestrator_impl_test.dart`
Expected: FAIL. The test doesn't compile: `No named parameter with the name 'clock'`, `Member not found: 'watermarkMargin'` / `'resumeDebounce'` / `'resumeDebouncedMessage'` and `There's no constant named 'connectivityRestored' in 'SyncTrigger'`.

- [ ] **Step 7: Add `SyncTrigger.connectivityRestored` and enable it**

Replace the whole of `lib/core/enums/sync_trigger.dart` with:

```dart
enum SyncTrigger {
  appLaunch,
  appResume,

  /// The phone came back online. Kept apart from [appResume] so the resume
  /// debounce never delays flushing changes queued while offline.
  connectivityRestored,
  manualRefresh,
  writeThrough,
  initialSignIn,
}
```

In `lib/core/config/app_sync_policy.dart`, replace:

```dart
    syncTriggers: <SyncTrigger>[
      SyncTrigger.appLaunch,
      SyncTrigger.appResume,
      SyncTrigger.manualRefresh,
```

with:

```dart
    syncTriggers: <SyncTrigger>[
      SyncTrigger.appLaunch,
      SyncTrigger.appResume,
      SyncTrigger.connectivityRestored,
      SyncTrigger.manualRefresh,
```

In `lib/app/bootstrap/app_bootstrapper.dart`, replace:

```dart
      AppLogger.info(
        'Connectivity restored — triggering sync',
        category: 'sync',
      );
      unawaited(syncOrchestrator.run(SyncTrigger.appResume));
```

with:

```dart
      AppLogger.info(
        'Connectivity restored — triggering sync',
        category: 'sync',
      );
      unawaited(syncOrchestrator.run(SyncTrigger.connectivityRestored));
```

- [ ] **Step 8: Implement clock, watermark and debounce in `SyncOrchestratorImpl`**

In `lib/core/sync/sync_orchestrator_impl.dart`:

(a) Replace:

```dart
import '../logging/app_logger.dart';
```

with:

```dart
import '../logging/app_logger.dart';
import '../time/clock.dart';
import '../time/system_clock.dart';
```

(b) Replace:

```dart
  final List<PostSyncHook> postSyncHooks;

  bool _isSyncing = false;
```

with:

```dart
  final List<PostSyncHook> postSyncHooks;
  final Clock clock;

  /// `lastCloudSyncAt` is recorded this long before the sync *started*, so
  /// rows another device wrote during the sync, or within clock skew, are
  /// pulled again by the next `since` query. The pull is an idempotent
  /// upsert and the merge keeps local pending edits, so the overlap is
  /// harmless.
  static const Duration watermarkMargin = Duration(minutes: 5);

  /// An app-resume sync is skipped when the last successful sync finished
  /// less than this long ago, so unlocking the phone repeatedly doesn't
  /// pull and refresh every screen each time. Other triggers are unaffected.
  static const Duration resumeDebounce = Duration(minutes: 2);

  static const String resumeDebouncedMessage =
      'last sync finished less than 2 minutes ago';

  bool _isSyncing = false;

  /// Clock time the last successful sync finished. In memory only: a cold
  /// start always syncs.
  DateTime? _lastSuccessfulSyncFinishedAt;
```

(c) Replace:

```dart
    this.postSyncHooks = const <PostSyncHook>[],
  });
```

with:

```dart
    this.postSyncHooks = const <PostSyncHook>[],
    this.clock = const SystemClock(),
  });
```

(d) Replace:

```dart
    _isSyncing = true;

    try {
      final sessionResult = await appSessionRepository.getCurrentSession();
```

with:

```dart
    if (trigger == SyncTrigger.appResume && _finishedRecently()) {
      AppLogger.info(
        'Sync orchestration skipped for $trigger: $resumeDebouncedMessage',
        category: 'sync',
      );

      return SyncRunResult(
        status: SyncRunStatus.skipped,
        trigger: trigger,
        message: resumeDebouncedMessage,
      );
    }

    final DateTime syncStartedAt = clock.now();
    _isSyncing = true;

    try {
      final sessionResult = await appSessionRepository.getCurrentSession();
```

(e) Replace:

```dart
          if (session.requiresInitialCloudMigration) {
            return _runInitialMigration(trigger, session);
          }

          return _runFeatureSync(trigger, session);
```

with:

```dart
          if (session.requiresInitialCloudMigration) {
            return _runInitialMigration(trigger, session, syncStartedAt);
          }

          return _runFeatureSync(trigger, session, syncStartedAt);
```

(f) Replace:

```dart
  Future<SyncRunResult> _runInitialMigration(
    SyncTrigger trigger,
    AppSession session,
  ) async {
```

with:

```dart
  Future<SyncRunResult> _runInitialMigration(
    SyncTrigger trigger,
    AppSession session,
    DateTime syncStartedAt,
  ) async {
```

and, inside it, replace:

```dart
      case InitialCloudMigrationStatus.completed:
        await _recordSuccessfulCloudSync();
```

with:

```dart
      case InitialCloudMigrationStatus.completed:
        await _recordSuccessfulCloudSync(syncStartedAt);
```

(g) Replace:

```dart
  Future<SyncRunResult> _runFeatureSync(
    SyncTrigger trigger,
    AppSession session,
  ) async {
```

with:

```dart
  Future<SyncRunResult> _runFeatureSync(
    SyncTrigger trigger,
    AppSession session,
    DateTime syncStartedAt,
  ) async {
```

and, inside it, replace:

```dart
    await _recordSuccessfulCloudSync();

    return SyncRunResult(
      status: SyncRunStatus.completed,
      trigger: trigger,
      message: 'sync orchestration completed successfully',
```

with:

```dart
    await _recordSuccessfulCloudSync(syncStartedAt);

    return SyncRunResult(
      status: SyncRunStatus.completed,
      trigger: trigger,
      message: 'sync orchestration completed successfully',
```

(h) Replace:

```dart
  Future<void> _recordSuccessfulCloudSync() async {
    final recordSyncResult = await appSessionRepository
        .recordSuccessfulCloudSync(DateTime.now());
```

with:

```dart
  bool _finishedRecently() {
    final DateTime? finishedAt = _lastSuccessfulSyncFinishedAt;
    return finishedAt != null &&
        clock.now().difference(finishedAt) < resumeDebounce;
  }

  Future<void> _recordSuccessfulCloudSync(DateTime syncStartedAt) async {
    _lastSuccessfulSyncFinishedAt = clock.now();

    final recordSyncResult = await appSessionRepository
        .recordSuccessfulCloudSync(syncStartedAt.subtract(watermarkMargin));
```

- [ ] **Step 9: Wire the clock in DI**

In `lib/injection/injection_container.dart`, replace:

```dart
      features: sl(),
      postSyncHooks: sl<List<PostSyncHook>>(),
    ),
  );
```

with:

```dart
      features: sl(),
      postSyncHooks: sl<List<PostSyncHook>>(),
      clock: sl(),
    ),
  );
```

(`Clock` is registered in `lib/injection/modules/register_core_module.dart:27` as `SystemClock`.)

- [ ] **Step 10: Run test to verify it passes**

Run: `flutter test test/core/sync/sync_orchestrator_impl_test.dart test/core/sync/remote_sync_availability_test.dart test/core/session/session_sync_service_impl_test.dart`
Expected: PASS (all existing tests plus 10 new orchestrator tests).

Run: `grep -rn "SyncOrchestratorImpl(" lib test`
Expected: only `lib/injection/injection_container.dart` and `test/core/sync/sync_orchestrator_impl_test.dart`. Both compile because `clock` is optional.

Run: `flutter analyze --no-fatal-infos`
Expected: no errors or warnings.

- [ ] **Step 11: Commit**

```bash
dart format lib/core/enums/sync_trigger.dart lib/core/config/app_sync_policy.dart lib/core/sync/remote_sync_availability.dart lib/core/sync/sync_orchestrator_impl.dart lib/injection/injection_container.dart lib/app/bootstrap/app_bootstrapper.dart test/core/sync/remote_sync_availability_test.dart test/core/sync/sync_orchestrator_impl_test.dart
dart run tool/check_conventions.dart
git add lib/core/enums/sync_trigger.dart lib/core/config/app_sync_policy.dart lib/core/sync/remote_sync_availability.dart lib/core/sync/sync_orchestrator_impl.dart lib/injection/injection_container.dart lib/app/bootstrap/app_bootstrapper.dart test/core/sync/remote_sync_availability_test.dart test/core/sync/sync_orchestrator_impl_test.dart
git commit -m "$(cat <<'EOF'
fix(sync): pause sync until re-sign-in, fix watermark, debounce resume

- RemoteSyncAvailability skips with "sign in again to sync" when the
  session needs re-authentication, before the network probe.
- lastCloudSyncAt is the sync start time minus 5 minutes (injected
  Clock), so rows written during a sync are not skipped next time.
- An app-resume sync within 2 minutes of the last success is skipped.
  Reconnect now uses its own SyncTrigger.connectivityRestored so the
  debounce never delays flushing offline changes.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
EOF
)"
```

---

### Task 6: Offline sign-out and unsynced-change count

**Files:**
- Modify: `lib/data/datasources/local/pending_sync_delete_local_datasource.dart` (add method)
- Modify: `lib/data/datasources/local/pending_sync_delete_local_datasource_impl.dart` (add method)
- Modify: `lib/core/session/session_sync_service.dart` (add method)
- Modify: `lib/core/session/session_sync_service_impl.dart` (`signOut` error handling + new method)
- Modify: `lib/features/profile/application/profile_cubit.dart` (add `countUnsyncedChanges`)
- Modify: `test/data/sync/base_entity_sync_coordinator_test.dart` (`InMemoryPendingSyncDeleteLocalDataSource.countAll`)
- Create: `test/data/datasources/local/pending_sync_delete_local_datasource_impl_test.dart`
- Test: `test/core/session/session_sync_service_impl_test.dart`
- Test: `test/features/profile/application/profile_cubit_test.dart`

**Interfaces:**
- Consumes:
  - `WorkoutSetLocalDataSource.getPendingSyncSets()` → `Future<List<WorkoutSet>>`
  - `MealLocalDataSource.getPendingSyncMeals()` → `Future<List<MealModel>>`
  - `NutritionLogLocalDataSource.getPendingSyncLogs()` → `Future<List<NutritionLogModel>>`
  - `ExerciseLocalDataSource.getPendingSyncExercises()` → `Future<List<ExerciseModel>>`
  - All four are owner-scoped via `whereOwned(ownerId: await ownerId())` and count `pendingUpload` + `pendingUpdate` rows. `ownerId()` resolves through `AppSessionRepository.getCurrentSession()`, which since Task 1 works offline.
  - `Sqflite.firstIntValue`, `AppLogger.warning`.
- Produces:
  - `PendingSyncDeleteLocalDataSource.countAll` — `Future<int> countAll()`. The table has no owner column, so the whole queue is counted, and sign-out clears the whole queue.
  - `SessionSyncService.countUnsyncedChanges` — `Future<int> countUnsyncedChanges()`
  - `ProfileCubit.countUnsyncedChanges` — `Future<int> countUnsyncedChanges()`, which delegates to the service
  - `SessionSyncServiceImpl.signOut()` logs any exception from `authRemoteDataSource.signOut()` as a warning and continues: `clearSession`, per-owner data clear, then `completed`.

Implementers of `PendingSyncDeleteLocalDataSource`:
- `PendingSyncDeleteLocalDataSourceImpl` (lib)
- `InMemoryPendingSyncDeleteLocalDataSource` (`test/data/sync/base_entity_sync_coordinator_test.dart`), which this task updates
- The `extends Mock` classes in 5 sync/session tests compile unchanged

`SessionSyncService` has one lib implementer, `SessionSyncServiceImpl`; all test doubles are mocks.

- [ ] **Step 1: Write the failing `countAll` datasource test**

Create `test/data/datasources/local/pending_sync_delete_local_datasource_impl_test.dart`:

```dart
import 'package:fitness_tracker/core/constants/database_tables.dart';
import 'package:fitness_tracker/core/enums/sync_entity_type.dart';
import 'package:fitness_tracker/data/datasources/local/database_helper.dart';
import 'package:fitness_tracker/data/datasources/local/pending_sync_delete_local_datasource_impl.dart';
import 'package:fitness_tracker/domain/entities/pending_sync_delete.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _MockDatabaseHelper extends Mock implements DatabaseHelper {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database database;
  late PendingSyncDeleteLocalDataSourceImpl dataSource;

  PendingSyncDelete operation(String id) => PendingSyncDelete(
    id: id,
    entityType: SyncEntityType.workoutSet,
    localEntityId: 'set-$id',
    createdAt: DateTime(2026, 12, 2),
  );

  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;

    database = await databaseFactory.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          // Same shape as DatabaseHelper's pending_sync_deletes table.
          await db.execute('''
            CREATE TABLE ${DatabaseTables.pendingSyncDeletes} (
              ${DatabaseTables.pendingDeleteId} TEXT PRIMARY KEY,
              ${DatabaseTables.pendingDeleteEntityType} TEXT NOT NULL,
              ${DatabaseTables.pendingDeleteLocalEntityId} TEXT NOT NULL,
              ${DatabaseTables.pendingDeleteServerEntityId} TEXT,
              ${DatabaseTables.pendingDeleteCreatedAt} TEXT NOT NULL,
              ${DatabaseTables.pendingDeleteLastAttemptAt} TEXT,
              ${DatabaseTables.pendingDeleteErrorMessage} TEXT
            )
          ''');
        },
      ),
    );

    final _MockDatabaseHelper databaseHelper = _MockDatabaseHelper();
    when(() => databaseHelper.database).thenAnswer((_) async => database);

    dataSource = PendingSyncDeleteLocalDataSourceImpl(
      databaseHelper: databaseHelper,
    );
  });

  tearDown(() async {
    await database.close();
  });

  group('PendingSyncDeleteLocalDataSourceImpl.countAll', () {
    test('returns 0 for an empty queue', () async {
      expect(await dataSource.countAll(), 0);
    });

    test('counts every queued delete', () async {
      await dataSource.enqueue(operation('a'));
      await dataSource.enqueue(operation('b'));
      await dataSource.enqueue(operation('c'));

      expect(await dataSource.countAll(), 3);
    });

    test('is 0 again after clearAll', () async {
      await dataSource.enqueue(operation('a'));
      await dataSource.clearAll();

      expect(await dataSource.countAll(), 0);
    });
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/data/datasources/local/pending_sync_delete_local_datasource_impl_test.dart`
Expected: FAIL. The test doesn't compile: `The method 'countAll' isn't defined for the type 'PendingSyncDeleteLocalDataSourceImpl'`.

- [ ] **Step 3: Implement `countAll` on the interface, the impl and the in-memory test fake**

In `lib/data/datasources/local/pending_sync_delete_local_datasource.dart`, replace:

```dart
  Future<void> clearAll();
}
```

with:

```dart
  Future<void> clearAll();

  /// Number of queued server deletes. The queue has no owner column; it
  /// only ever holds the signed-in user's entries, because sign-out clears
  /// it.
  Future<int> countAll();
}
```

In `lib/data/datasources/local/pending_sync_delete_local_datasource_impl.dart`, replace:

```dart
      throw CacheDatabaseException('Failed to clear pending sync deletes: $e');
    }
  }
}
```

with:

```dart
      throw CacheDatabaseException('Failed to clear pending sync deletes: $e');
    }
  }

  @override
  Future<int> countAll() async {
    try {
      final db = await databaseHelper.database;
      final rows = await db.rawQuery(
        'SELECT COUNT(*) FROM ${DatabaseTables.pendingSyncDeletes}',
      );
      return Sqflite.firstIntValue(rows) ?? 0;
    } catch (e) {
      throw CacheDatabaseException('Failed to count pending sync deletes: $e');
    }
  }
}
```

(`Sqflite` comes from the existing `package:sqflite/sqflite.dart` import.)

In `test/data/sync/base_entity_sync_coordinator_test.dart`, replace:

```dart
  @override
  Future<void> clearAll() async {
    operations.clear();
    removedIds.clear();
    attemptedIds.clear();
  }
}
```

with:

```dart
  @override
  Future<void> clearAll() async {
    operations.clear();
    removedIds.clear();
    attemptedIds.clear();
  }

  @override
  Future<int> countAll() async => operations.length;
}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/data/datasources/local/pending_sync_delete_local_datasource_impl_test.dart test/data/sync/base_entity_sync_coordinator_test.dart`
Expected: PASS.

- [ ] **Step 5: Write the failing session-service tests (offline sign-out, count)**

In `test/core/session/session_sync_service_impl_test.dart`:

(a) Replace the whole import block (lines 1–21) with:

```dart
import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/config/app_sync_policy.dart';
import 'package:fitness_tracker/core/enums/sync_trigger.dart';
import 'package:fitness_tracker/core/errors/failures.dart';
import 'package:fitness_tracker/core/errors/sync_exceptions.dart';
import 'package:fitness_tracker/core/session/session_sync_service.dart';
import 'package:fitness_tracker/core/session/session_sync_service_impl.dart';
import 'package:fitness_tracker/core/sync/sync_feature.dart';
import 'package:fitness_tracker/core/sync/sync_orchestrator.dart';
import 'package:fitness_tracker/data/datasources/local/exercise_local_datasource.dart';
import 'package:fitness_tracker/data/datasources/local/meal_local_datasource.dart';
import 'package:fitness_tracker/data/datasources/local/muscle_stimulus_local_datasource.dart';
import 'package:fitness_tracker/data/datasources/local/nutrition_log_local_datasource.dart';
import 'package:fitness_tracker/data/datasources/local/pending_sync_delete_local_datasource.dart';
import 'package:fitness_tracker/data/datasources/local/workout_set_local_datasource.dart';
import 'package:fitness_tracker/data/datasources/remote/auth_remote_datasource.dart';
import 'package:fitness_tracker/data/models/exercise_model.dart';
import 'package:fitness_tracker/data/models/meal_model.dart';
import 'package:fitness_tracker/data/models/nutrition_log_model.dart';
import 'package:fitness_tracker/domain/entities/app_session.dart';
import 'package:fitness_tracker/domain/entities/app_user.dart';
import 'package:fitness_tracker/domain/entities/workout_set.dart';
import 'package:fitness_tracker/domain/repositories/app_session_repository.dart';
import 'package:fitness_tracker/domain/usecases/muscle_stimulus/rebuild_muscle_stimulus_from_workout_history.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
```

(b) Replace:

```dart
class MockRebuildMuscleStimulus extends Mock
    implements RebuildMuscleStimulusFromWorkoutHistory {}
```

with:

```dart
class MockRebuildMuscleStimulus extends Mock
    implements RebuildMuscleStimulusFromWorkoutHistory {}

class _FakeWorkoutSet extends Fake implements WorkoutSet {}

class _FakeMealModel extends Fake implements MealModel {}

class _FakeNutritionLogModel extends Fake implements NutritionLogModel {}

class _FakeExerciseModel extends Fake implements ExerciseModel {}
```

(c) Replace the whole test that starts with `      'fails when remote sign-out throws; no local state is touched',` (from its opening `    test(` through its closing `    );`) with:

```dart
    test(
      'completes when remote sign-out throws; the local session and data are still cleared',
      () async {
        // gotrue has already dropped its own session before the network
        // call; offline, only the server-side token revoke fails.
        when(
          () => authRemoteDataSource.signOut(),
        ).thenThrow(const NetworkSyncException('offline'));

        final result = await service.signOut();

        expect(result.isSuccess, isTrue);
        expect(result.message, 'sign-out completed successfully');

        verify(() => repository.clearSession()).called(1);
        verify(
          () => mealLocalDataSource.clearMealsForOwner('user-1'),
        ).called(1);
        verify(
          () => nutritionLogLocalDataSource.clearLogsForOwner('user-1'),
        ).called(1);
        verify(
          () => workoutSetLocalDataSource.clearSetsForOwner('user-1'),
        ).called(1);
        verify(
          () => exerciseLocalDataSource.clearUserOwnedExercises('user-1'),
        ).called(1);
        verify(
          () => muscleStimulusLocalDataSource.clearStimulusForUser('user-1'),
        ).called(1);
        verify(() => pendingSyncDeleteLocalDataSource.clearAll()).called(1);
        verifyNever(() => rebuildMuscleStimulus(any()));
      },
    );
```

(d) Append a `countUnsyncedChanges` group at the end of `main()`. Replace the file's tail:

```dart
      expect(events, isEmpty);
      await sub.cancel();
    });
  });
}
```

with:

```dart
      expect(events, isEmpty);
      await sub.cancel();
    });
  });

  group('countUnsyncedChanges', () {
    test('sums pending sets, meals, logs, exercises and queued deletes', () async {
      when(
        () => workoutSetLocalDataSource.getPendingSyncSets(),
      ).thenAnswer((_) async => <WorkoutSet>[_FakeWorkoutSet(), _FakeWorkoutSet()]);
      when(
        () => mealLocalDataSource.getPendingSyncMeals(),
      ).thenAnswer((_) async => <MealModel>[_FakeMealModel()]);
      when(() => nutritionLogLocalDataSource.getPendingSyncLogs()).thenAnswer(
        (_) async => <NutritionLogModel>[
          _FakeNutritionLogModel(),
          _FakeNutritionLogModel(),
          _FakeNutritionLogModel(),
        ],
      );
      when(
        () => exerciseLocalDataSource.getPendingSyncExercises(),
      ).thenAnswer((_) async => <ExerciseModel>[_FakeExerciseModel()]);
      when(
        () => pendingSyncDeleteLocalDataSource.countAll(),
      ).thenAnswer((_) async => 4);

      expect(await service.countUnsyncedChanges(), 11);
    });

    test('returns 0 when everything has synced', () async {
      when(
        () => workoutSetLocalDataSource.getPendingSyncSets(),
      ).thenAnswer((_) async => <WorkoutSet>[]);
      when(
        () => mealLocalDataSource.getPendingSyncMeals(),
      ).thenAnswer((_) async => <MealModel>[]);
      when(
        () => nutritionLogLocalDataSource.getPendingSyncLogs(),
      ).thenAnswer((_) async => <NutritionLogModel>[]);
      when(
        () => exerciseLocalDataSource.getPendingSyncExercises(),
      ).thenAnswer((_) async => <ExerciseModel>[]);
      when(
        () => pendingSyncDeleteLocalDataSource.countAll(),
      ).thenAnswer((_) async => 0);

      expect(await service.countUnsyncedChanges(), 0);
    });
  });
}
```

- [ ] **Step 6: Run test to verify it fails**

Run: `flutter test test/core/session/session_sync_service_impl_test.dart`
Expected: FAIL. The test doesn't compile: `The method 'countUnsyncedChanges' isn't defined for the type 'SessionSyncService'`. Once that compiles, the rewritten sign-out test would still fail with `result.isFailure` true and `clearSession` never called.

- [ ] **Step 7: Implement offline sign-out and `countUnsyncedChanges`**

In `lib/core/session/session_sync_service.dart`, replace:

```dart
  Future<SessionSyncActionResult> signOut();
}
```

with:

```dart
  Future<SessionSyncActionResult> signOut();

  /// Number of local changes the server hasn't received yet: pending set,
  /// meal, nutrition-log and exercise rows, plus queued deletes. Signing
  /// out deletes them, so the profile page warns when this is above zero.
  Future<int> countUnsyncedChanges();
}
```

In `lib/core/session/session_sync_service_impl.dart`, replace:

```dart
    try {
      await authRemoteDataSource.signOut();
    } catch (error) {
      AppLogger.warning('Remote sign-out failed: $error', category: 'session');

      return SessionSyncActionResult(
        status: SessionSyncActionStatus.failed,
        message: 'sign-out failed: $error',
      );
    }
```

with:

```dart
    // gotrue removes its own session before the network call, so a failure
    // here (offline, timeout) only means the refresh token wasn't revoked
    // on the server. The user asked to sign out: finish it on the phone.
    try {
      await authRemoteDataSource.signOut();
    } catch (error) {
      AppLogger.warning(
        'Remote sign-out failed; continuing with local sign-out: $error',
        category: 'session',
      );
    }
```

In the same file, replace:

```dart
  @override
  Future<SessionSyncActionResult> signOut() async {
```

with:

```dart
  @override
  Future<int> countUnsyncedChanges() async {
    final List<int> counts = await Future.wait<int>(<Future<int>>[
      workoutSetLocalDataSource.getPendingSyncSets().then(
        (rows) => rows.length,
      ),
      mealLocalDataSource.getPendingSyncMeals().then((rows) => rows.length),
      nutritionLogLocalDataSource.getPendingSyncLogs().then(
        (rows) => rows.length,
      ),
      exerciseLocalDataSource.getPendingSyncExercises().then(
        (rows) => rows.length,
      ),
      pendingSyncDeleteLocalDataSource.countAll(),
    ]);

    return counts.fold<int>(0, (int sum, int count) => sum + count);
  }

  @override
  Future<SessionSyncActionResult> signOut() async {
```

- [ ] **Step 8: Run test to verify it passes**

Run: `flutter test test/core/session/session_sync_service_impl_test.dart`
Expected: PASS.

- [ ] **Step 9: Write the failing `ProfileCubit.countUnsyncedChanges` test**

In `test/features/profile/application/profile_cubit_test.dart`, replace the file's tail (left by Task 3):

```dart
      expect(result, isFalse);
      expect(sut.state.errorMessage, ProfileCubit.offlineEditMessage);
    });
  });
}
```

with:

```dart
      expect(result, isFalse);
      expect(sut.state.errorMessage, ProfileCubit.offlineEditMessage);
    });
  });

  // ---------------------------------------------------------------------------
  // countUnsyncedChanges
  // ---------------------------------------------------------------------------
  test('countUnsyncedChanges delegates to the session sync service', () async {
    when(
      () => mockSyncService.countUnsyncedChanges(),
    ).thenAnswer((_) async => 3);

    expect(await sut.countUnsyncedChanges(), 3);
    verify(() => mockSyncService.countUnsyncedChanges()).called(1);
  });
}
```

Run: `flutter test test/features/profile/application/profile_cubit_test.dart`
Expected: FAIL. The test doesn't compile: `The method 'countUnsyncedChanges' isn't defined for the type 'ProfileCubit'`.

- [ ] **Step 10: Implement `ProfileCubit.countUnsyncedChanges`**

In `lib/features/profile/application/profile_cubit.dart`, replace:

```dart
  /// Saves [updated] to the remote and refreshes the in-state profile on success.
  Future<void> updateProfile(UserProfile updated) async {
```

with:

```dart
  /// How many local changes haven't reached the server. The profile page
  /// asks before signing out when this is above zero, because sign-out
  /// deletes them.
  Future<int> countUnsyncedChanges() =>
      _sessionSyncService.countUnsyncedChanges();

  /// Saves [updated] to the remote and refreshes the in-state profile on success.
  Future<void> updateProfile(UserProfile updated) async {
```

Run: `flutter test test/features/profile/application/profile_cubit_test.dart`
Expected: PASS.

- [ ] **Step 11: Analyze and run the touched suites**

Run: `flutter analyze --no-fatal-infos`
Expected: no errors or warnings.

Run: `flutter test test/data test/core test/features/profile`
Expected: PASS.

- [ ] **Step 12: Commit**

```bash
dart format lib/data/datasources/local/pending_sync_delete_local_datasource.dart lib/data/datasources/local/pending_sync_delete_local_datasource_impl.dart lib/core/session/session_sync_service.dart lib/core/session/session_sync_service_impl.dart lib/features/profile/application/profile_cubit.dart test/data/datasources/local/pending_sync_delete_local_datasource_impl_test.dart test/data/sync/base_entity_sync_coordinator_test.dart test/core/session/session_sync_service_impl_test.dart test/features/profile/application/profile_cubit_test.dart
dart run tool/check_conventions.dart
git add lib/data/datasources/local/pending_sync_delete_local_datasource.dart lib/data/datasources/local/pending_sync_delete_local_datasource_impl.dart lib/core/session/session_sync_service.dart lib/core/session/session_sync_service_impl.dart lib/features/profile/application/profile_cubit.dart test/data/datasources/local/pending_sync_delete_local_datasource_impl_test.dart test/data/sync/base_entity_sync_coordinator_test.dart test/core/session/session_sync_service_impl_test.dart test/features/profile/application/profile_cubit_test.dart
git commit -m "$(cat <<'EOF'
fix(session): sign out offline and count unsynced changes

A failed remote sign-out is now logged and the sign-out continues:
the local session and the owner's data are cleared. New
SessionSyncService.countUnsyncedChanges() sums pending sets, meals,
logs, exercises and queued deletes; ProfileCubit delegates to it.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
EOF
)"
```

---

### Task 7: Reauth banner, locked-email sign-in, sign-out confirm dialog

**Files:**
- Create: `lib/app/reauth_banner.dart`
- Modify: `lib/app/app.dart:12-18` (import), `:64` (wrap `BottomNavigation`)
- Modify: `lib/app/routes/app_router.dart:34-38`
- Modify: `lib/app/routes/app_routes.dart:18-21` (doc)
- Modify: `lib/features/auth/presentation/sign_in_page.dart` (ctor, `_SignInView`, email field, sign-up link)
- Modify: `lib/features/profile/presentation/profile_page_keys.dart` (3 keys)
- Modify: `lib/features/profile/presentation/profile_page.dart` (keys, warning copy, sign-out flow)
- Create: `test/app/reauth_banner_test.dart`
- Create: `test/app/routes/app_router_test.dart`
- Test: `test/features/auth/presentation/sign_in_page_test.dart`
- Test: `test/features/profile/presentation/profile_page_test.dart`

**Interfaces:**
- Consumes:
  - `ProfileState.session?.needsReauthentication` (Tasks 1, 3)
  - `ProfileCubit.countUnsyncedChanges()` (Task 6) and `ProfileCubit.signOut()`
  - `AppRoutes.signIn`
  - `LiftColors.surfaceRaised` / `hairline` / `warning` / `textSecondary`, `LiftText.bodyMedium` (`lib/core/themes/lift_theme.dart`)
- Produces:
  - `ReauthBanner` — `lib/app/reauth_banner.dart`, `const ReauthBanner({required this.child, super.key})`, with `static const Key bannerKey` and `static const Key signInButtonKey`
  - `SignInPage` — `const SignInPage({super.key, this.lockedEmail})`, `final String? lockedEmail`. When set, the email field is pre-filled and read-only, and the sign-up link is hidden.
  - `AppRouter` sign-in route passes `settings.arguments as String?` to `SignInPage(lockedEmail:)`
  - `ProfilePage.signOutButtonKey`, `signOutConfirmButtonKey`, `signOutCancelButtonKey`
  - `ProfilePage.unsyncedChangesWarning(int count)` → `"N changes haven't synced and will be lost. Sign out anyway?"` / `"1 change hasn't synced and will be lost. Sign out anyway?"`
- Import rule: `lib/app/reauth_banner.dart` imports `features/profile/application/profile_cubit.dart`, which is allowed in `lib/app/`. `profile_page.dart` adds no new imports.

- [ ] **Step 1: Write the failing `SignInPage(lockedEmail:)` tests**

In `test/features/auth/presentation/sign_in_page_test.dart`, replace the file's tail:

```dart
    verifyNever(
      () => authSessionService.signInWithEmail(
        email: any(named: 'email'),
        password: any(named: 'password'),
      ),
    );
  });
}
```

with:

```dart
    verifyNever(
      () => authSessionService.signInWithEmail(
        email: any(named: 'email'),
        password: any(named: 'password'),
      ),
    );
  });

  TextField emailTextField(WidgetTester tester) => tester.widget<TextField>(
    find.descendant(
      of: find.byKey(SignInPage.emailFieldKey),
      matching: find.byType(TextField),
    ),
  );

  testWidgets('lockedEmail pre-fills a read-only email field and hides sign-up', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: SignInPage(lockedEmail: 'marin@test.com')),
    );

    final TextField emailField = emailTextField(tester);
    expect(emailField.readOnly, isTrue);
    expect(emailField.controller?.text, 'marin@test.com');
    expect(find.text("Don't have an account? Sign up"), findsNothing);
  });

  testWidgets('lockedEmail is submitted with the password', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: SignInPage(lockedEmail: 'marin@test.com')),
    );

    await tester.enterText(
      find.byKey(SignInPage.passwordFieldKey),
      'secret-password',
    );
    await tester.tap(find.byKey(SignInPage.submitButtonKey));
    await tester.pump();

    verify(
      () => authSessionService.signInWithEmail(
        email: 'marin@test.com',
        password: 'secret-password',
      ),
    ).called(1);
  });

  testWidgets('without lockedEmail the email field stays editable', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: SignInPage()));

    expect(emailTextField(tester).readOnly, isFalse);
    expect(find.text("Don't have an account? Sign up"), findsOneWidget);
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/features/auth/presentation/sign_in_page_test.dart`
Expected: FAIL. The test doesn't compile: `No named parameter with the name 'lockedEmail'`.

- [ ] **Step 3: Implement `lockedEmail` on `SignInPage`**

In `lib/features/auth/presentation/sign_in_page.dart`:

(a) Replace:

```dart
class SignInPage extends StatelessWidget {
  const SignInPage({super.key});

  static const Key emailFieldKey = Key('sign_in_email_field');
```

with:

```dart
class SignInPage extends StatelessWidget {
  const SignInPage({super.key, this.lockedEmail});

  /// Set when the page re-signs-in an account that is already on the phone
  /// (pushed by the "Sign in again to sync" banner). The email field is
  /// pre-filled and read-only and the sign-up link is hidden, so the
  /// re-sign-in can't switch to a different account.
  final String? lockedEmail;

  static const Key emailFieldKey = Key('sign_in_email_field');
```

(b) Replace:

```dart
      child: const _SignInView(),
```

with:

```dart
      child: _SignInView(lockedEmail: lockedEmail),
```

(c) Replace:

```dart
class _SignInView extends StatefulWidget {
  const _SignInView();
```

with:

```dart
class _SignInView extends StatefulWidget {
  const _SignInView({required this.lockedEmail});

  final String? lockedEmail;
```

(d) Replace:

```dart
    _emailController = TextEditingController();
```

with:

```dart
    _emailController = TextEditingController(text: widget.lockedEmail);
```

(e) Replace:

```dart
                      key: SignInPage.emailFieldKey,
                      controller: _emailController,
```

with:

```dart
                      key: SignInPage.emailFieldKey,
                      controller: _emailController,
                      readOnly: widget.lockedEmail != null,
```

(f) Replace:

```dart
                    const SizedBox(height: 16),
                    TextButton(
                      onPressed: () => _navigateToSignUp(context),
                      child: const Text("Don't have an account? Sign up"),
                    ),
```

with:

```dart
                    if (widget.lockedEmail == null) ...<Widget>[
                      const SizedBox(height: 16),
                      TextButton(
                        onPressed: () => _navigateToSignUp(context),
                        child: const Text("Don't have an account? Sign up"),
                      ),
                    ],
```

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/features/auth/presentation/sign_in_page_test.dart`
Expected: PASS (5 tests).

- [ ] **Step 5: Write the failing router test**

Create `test/app/routes/app_router_test.dart`:

```dart
import 'dart:async';

import 'package:fitness_tracker/app/routes/app_router.dart';
import 'package:fitness_tracker/app/routes/app_routes.dart';
import 'package:fitness_tracker/core/auth/auth_session_service.dart';
import 'package:fitness_tracker/features/auth/presentation/sign_in_page.dart';
import 'package:fitness_tracker/injection/injection_container.dart' as di;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockAuthSessionService extends Mock implements AuthSessionService {}

void main() {
  // SignInPage builds a SignInCubit from the DI container.
  setUp(() async {
    if (di.sl.isRegistered<AuthSessionService>()) {
      await di.sl.unregister<AuthSessionService>();
    }
    di.sl.registerLazySingleton<AuthSessionService>(_MockAuthSessionService.new);
  });

  tearDown(() async {
    if (di.sl.isRegistered<AuthSessionService>()) {
      await di.sl.unregister<AuthSessionService>();
    }
  });

  Future<void> pushSignIn(WidgetTester tester, {Object? arguments}) async {
    await tester.pumpWidget(
      const MaterialApp(
        onGenerateRoute: AppRouter.onGenerateRoute,
        home: SizedBox.shrink(),
      ),
    );
    final NavigatorState navigator = tester.state<NavigatorState>(
      find.byType(Navigator),
    );
    unawaited(navigator.pushNamed(AppRoutes.signIn, arguments: arguments));
    await tester.pumpAndSettle();
  }

  group('AppRouter sign-in route', () {
    testWidgets('passes the email argument to SignInPage as lockedEmail', (
      WidgetTester tester,
    ) async {
      await pushSignIn(tester, arguments: 'marin@test.com');

      expect(
        tester.widget<SignInPage>(find.byType(SignInPage)).lockedEmail,
        'marin@test.com',
      );
    });

    testWidgets('without an argument SignInPage is not locked', (
      WidgetTester tester,
    ) async {
      await pushSignIn(tester);

      expect(
        tester.widget<SignInPage>(find.byType(SignInPage)).lockedEmail,
        isNull,
      );
    });
  });
}
```

- [ ] **Step 6: Run test to verify it fails**

Run: `flutter test test/app/routes/app_router_test.dart`
Expected: FAIL on `'passes the email argument to SignInPage as lockedEmail'`: `Expected: 'marin@test.com' Actual: <null>`. The router still builds `const SignInPage()`.

- [ ] **Step 7: Pass the route argument through**

In `lib/app/routes/app_router.dart`, replace:

```dart
      case AppRoutes.signIn:
        return MaterialPageRoute<bool>(
          settings: settings,
          builder: (_) => const SignInPage(),
        );
```

with:

```dart
      case AppRoutes.signIn:
        // An email argument makes this a re-sign-in for that account (see
        // ReauthBanner); without one it is a normal sign-in.
        final String? lockedEmail = settings.arguments as String?;
        return MaterialPageRoute<bool>(
          settings: settings,
          builder: (_) => SignInPage(lockedEmail: lockedEmail),
        );
```

In `lib/app/routes/app_routes.dart`, replace:

```dart
  /// Sign-in form. Returns `bool` via `Navigator.pop(context, true|false)`
  /// — `true` indicates a successful sign-in. Callers should treat any
  /// other value (including `null`) as "user cancelled".
```

with:

```dart
  /// Sign-in form. Returns `bool` via `Navigator.pop(context, true|false)`
  /// — `true` indicates a successful sign-in. Callers should treat any
  /// other value (including `null`) as "user cancelled". Pass the account
  /// email as `arguments` to lock the email field for a re-sign-in.
```

Run: `flutter test test/app/routes/app_router_test.dart`
Expected: PASS (2 tests).

- [ ] **Step 8: Write the failing `ReauthBanner` tests**

Create `test/app/reauth_banner_test.dart`:

```dart
import 'package:bloc_test/bloc_test.dart';
import 'package:fitness_tracker/app/reauth_banner.dart';
import 'package:fitness_tracker/app/routes/app_routes.dart';
import 'package:fitness_tracker/domain/entities/app_session.dart';
import 'package:fitness_tracker/domain/entities/app_user.dart';
import 'package:fitness_tracker/features/profile/application/profile_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockProfileCubit extends MockCubit<ProfileState>
    implements ProfileCubit {}

const AppUser _user = AppUser(id: 'user-1', email: 'marin@test.com');

ProfileState _state({required bool needsReauthentication}) => ProfileState(
  session: AppSession(
    user: _user,
    needsReauthentication: needsReauthentication,
  ),
  isLoading: false,
  hasLoaded: true,
);

/// Stands in for BottomNavigation; counts how often its State is created so
/// a test can prove the app below the banner keeps its state.
class _ChildProbe extends StatefulWidget {
  const _ChildProbe();

  static int statesCreated = 0;

  @override
  State<_ChildProbe> createState() {
    statesCreated++;
    return _ChildProbeState();
  }
}

class _ChildProbeState extends State<_ChildProbe> {
  @override
  Widget build(BuildContext context) => const Text('app body');
}

void main() {
  setUp(() {
    _ChildProbe.statesCreated = 0;
  });

  Widget buildSubject(ProfileCubit cubit) {
    return BlocProvider<ProfileCubit>.value(
      value: cubit,
      child: MaterialApp(
        onGenerateRoute: (RouteSettings settings) {
          if (settings.name == AppRoutes.signIn) {
            return MaterialPageRoute<bool>(
              settings: settings,
              builder: (_) =>
                  Scaffold(body: Text('sign-in for ${settings.arguments}')),
            );
          }
          return null;
        },
        home: const ReauthBanner(child: _ChildProbe()),
      ),
    );
  }

  group('ReauthBanner', () {
    testWidgets('is hidden while the server login is valid', (
      WidgetTester tester,
    ) async {
      final cubit = _MockProfileCubit();
      when(
        () => cubit.state,
      ).thenReturn(_state(needsReauthentication: false));

      await tester.pumpWidget(buildSubject(cubit));
      await tester.pumpAndSettle();

      expect(find.byKey(ReauthBanner.bannerKey), findsNothing);
      expect(find.text('Sign in again to sync'), findsNothing);
      expect(find.text('app body'), findsOneWidget);
    });

    testWidgets('shows the notice above the app when the login is lost', (
      WidgetTester tester,
    ) async {
      final cubit = _MockProfileCubit();
      when(() => cubit.state).thenReturn(_state(needsReauthentication: true));

      await tester.pumpWidget(buildSubject(cubit));
      await tester.pumpAndSettle();

      expect(find.byKey(ReauthBanner.bannerKey), findsOneWidget);
      expect(find.text('Sign in again to sync'), findsOneWidget);
      expect(find.byIcon(Icons.cloud_off_outlined), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Sign in'), findsOneWidget);
      expect(find.text('app body'), findsOneWidget);
    });

    testWidgets('Sign in pushes the sign-in route with the account email', (
      WidgetTester tester,
    ) async {
      final cubit = _MockProfileCubit();
      when(() => cubit.state).thenReturn(_state(needsReauthentication: true));

      await tester.pumpWidget(buildSubject(cubit));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ReauthBanner.signInButtonKey));
      await tester.pumpAndSettle();

      expect(find.text('sign-in for marin@test.com'), findsOneWidget);
    });

    testWidgets('keeps the app below it when the notice appears', (
      WidgetTester tester,
    ) async {
      final cubit = _MockProfileCubit();
      whenListen(
        cubit,
        Stream<ProfileState>.fromIterable(<ProfileState>[
          _state(needsReauthentication: true),
        ]),
        initialState: _state(needsReauthentication: false),
      );

      await tester.pumpWidget(buildSubject(cubit));
      expect(find.byKey(ReauthBanner.bannerKey), findsNothing);

      await tester.pump();

      expect(find.byKey(ReauthBanner.bannerKey), findsOneWidget);
      expect(_ChildProbe.statesCreated, 1);
    });
  });
}
```

- [ ] **Step 9: Run test to verify it fails**

Run: `flutter test test/app/reauth_banner_test.dart`
Expected: FAIL. The test doesn't compile: `Error when reading 'lib/app/reauth_banner.dart': No such file or directory`.

- [ ] **Step 10: Create `ReauthBanner`**

Create `lib/app/reauth_banner.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../core/themes/lift_theme.dart';
import '../domain/entities/app_session.dart';
import '../features/profile/application/profile_cubit.dart';
import 'routes/app_routes.dart';

/// Shows a slim "Sign in again to sync" row above [child] while the server
/// login is lost ([AppSession.needsReauthentication]).
///
/// The user stays in the app on the phone's data; only sync waits. The
/// "Sign in" button opens [AppRoutes.signIn] with the account email, which
/// locks the email field so the re-sign-in can't switch accounts. The row
/// goes away when [ProfileCubit] re-reads the session after the sign-in.
///
/// [child] keeps its state while the row comes and goes: it always sits in
/// the same keyed slot, and only its top inset changes.
class ReauthBanner extends StatelessWidget {
  const ReauthBanner({required this.child, super.key});

  final Widget child;

  static const Key bannerKey = ValueKey<String>('reauth_banner');
  static const Key signInButtonKey = ValueKey<String>(
    'reauth_banner_sign_in_button',
  );

  @override
  Widget build(BuildContext context) {
    return BlocSelector<ProfileCubit, ProfileState, AppSession?>(
      selector: (ProfileState state) => state.session,
      builder: (BuildContext context, AppSession? session) {
        final AppSession? lostLogin =
            (session != null && session.needsReauthentication)
            ? session
            : null;

        return Column(
          children: <Widget>[
            if (lostLogin != null) _ReauthNotice(email: lostLogin.user.email),
            Expanded(
              key: const ValueKey<String>('reauth_banner_content'),
              // The notice already pads for the status bar; the app below
              // must not pad for it a second time.
              child: MediaQuery.removePadding(
                context: context,
                removeTop: lostLogin != null,
                child: child,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ReauthNotice extends StatelessWidget {
  const _ReauthNotice({required this.email});

  final String email;

  @override
  Widget build(BuildContext context) {
    // Deep Mist: translucent raised surface over LiftGround, hairline rule.
    return Material(
      key: ReauthBanner.bannerKey,
      type: MaterialType.transparency,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          color: LiftColors.surfaceRaised,
          border: Border(bottom: BorderSide(color: LiftColors.hairline)),
        ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 8, 2),
            child: Row(
              children: <Widget>[
                const Icon(
                  Icons.cloud_off_outlined,
                  size: 18,
                  color: LiftColors.warning,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Sign in again to sync',
                    style: LiftText.bodyMedium.copyWith(
                      color: LiftColors.textSecondary,
                    ),
                  ),
                ),
                TextButton(
                  key: ReauthBanner.signInButtonKey,
                  onPressed: () => Navigator.pushNamed(
                    context,
                    AppRoutes.signIn,
                    arguments: email,
                  ),
                  child: const Text('Sign in'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
```

- [ ] **Step 11: Run test to verify it passes**

Run: `flutter test test/app/reauth_banner_test.dart`
Expected: PASS (4 tests).

- [ ] **Step 12: Mount the banner in the app shell**

In `lib/app/app.dart`, replace:

```dart
import 'listeners/sync_completion_listener.dart';
import 'routes/app_router.dart';
```

with:

```dart
import 'listeners/sync_completion_listener.dart';
import 'reauth_banner.dart';
import 'routes/app_router.dart';
```

and replace:

```dart
                  child: SyncCompletionListener(child: BottomNavigation()),
```

with:

```dart
                  child: SyncCompletionListener(
                    child: ReauthBanner(child: BottomNavigation()),
                  ),
```

Run: `flutter analyze --no-fatal-infos lib/app`
Expected: no errors or warnings. `ReauthBanner` has a `const` constructor, so the existing `const AuthGate(...)` expression stays const.

- [ ] **Step 13: Write the failing profile-page sign-out tests**

In `test/features/profile/presentation/profile_page_test.dart`, replace the file's tail:

```dart
    expect(
      find.text('manual refresh failed: session is not authenticated'),
      findsOneWidget,
    );
  });
}
```

with:

```dart
    expect(
      find.text('manual refresh failed: session is not authenticated'),
      findsOneWidget,
    );
  });

  group('sign-out confirmation', () {
    setUp(() {
      when(() => repository.getCurrentSession()).thenAnswer(
        (_) async => const Right(
          AppSession(user: AppUser(id: 'user-1', email: 'marin@test.com')),
        ),
      );
      when(() => authSessionService.signOut()).thenAnswer(
        (_) async => const SessionSyncActionResult(
          status: SessionSyncActionStatus.completed,
          message: 'sign-out completed successfully',
        ),
      );
    });

    testWidgets('signs out directly when every change has synced', (
      WidgetTester tester,
    ) async {
      when(
        () => sessionSyncService.countUnsyncedChanges(),
      ).thenAnswer((_) async => 0);

      await tester.pumpWidget(buildSubject());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ProfilePage.signOutButtonKey));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      verify(() => authSessionService.signOut()).called(1);
    });

    testWidgets('asks first when changes have not synced; Cancel keeps the user signed in', (
      WidgetTester tester,
    ) async {
      when(
        () => sessionSyncService.countUnsyncedChanges(),
      ).thenAnswer((_) async => 3);

      await tester.pumpWidget(buildSubject());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ProfilePage.signOutButtonKey));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(
        find.text("3 changes haven't synced and will be lost. Sign out anyway?"),
        findsOneWidget,
      );
      verifyNever(() => authSessionService.signOut());

      await tester.tap(find.byKey(ProfilePage.signOutCancelButtonKey));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      verifyNever(() => authSessionService.signOut());
    });

    testWidgets('signs out after the user confirms; one change reads singular', (
      WidgetTester tester,
    ) async {
      when(
        () => sessionSyncService.countUnsyncedChanges(),
      ).thenAnswer((_) async => 1);

      await tester.pumpWidget(buildSubject());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ProfilePage.signOutButtonKey));
      await tester.pumpAndSettle();

      expect(
        find.text("1 change hasn't synced and will be lost. Sign out anyway?"),
        findsOneWidget,
      );

      await tester.tap(find.byKey(ProfilePage.signOutConfirmButtonKey));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      verify(() => authSessionService.signOut()).called(1);
    });
  });
}
```

- [ ] **Step 14: Run test to verify it fails**

Run: `flutter test test/features/profile/presentation/profile_page_test.dart`
Expected: FAIL. The test doesn't compile: `Member not found: 'signOutButtonKey'` (also `signOutCancelButtonKey` and `signOutConfirmButtonKey`).

- [ ] **Step 15: Implement the sign-out confirmation on the profile page**

In `lib/features/profile/presentation/profile_page_keys.dart`, replace:

```dart
  static const Key accountModeBannerKey = ValueKey<String>(
    'profile_account_mode_banner',
  );
}
```

with:

```dart
  static const Key accountModeBannerKey = ValueKey<String>(
    'profile_account_mode_banner',
  );
  static const Key signOutButtonKey = ValueKey<String>(
    'profile_sign_out_button',
  );
  static const Key signOutConfirmButtonKey = ValueKey<String>(
    'profile_sign_out_confirm_button',
  );
  static const Key signOutCancelButtonKey = ValueKey<String>(
    'profile_sign_out_cancel_button',
  );
}
```

In `lib/features/profile/presentation/profile_page.dart`:

(a) Replace:

```dart
  static const Key accountModeBannerKey = ProfilePageKeys.accountModeBannerKey;
```

with:

```dart
  static const Key accountModeBannerKey = ProfilePageKeys.accountModeBannerKey;
  static const Key signOutButtonKey = ProfilePageKeys.signOutButtonKey;
  static const Key signOutConfirmButtonKey =
      ProfilePageKeys.signOutConfirmButtonKey;
  static const Key signOutCancelButtonKey =
      ProfilePageKeys.signOutCancelButtonKey;

  /// Body of the sign-out warning. Sign-out deletes the phone's copy of the
  /// account's data, so changes the server hasn't received are lost.
  static String unsyncedChangesWarning(int count) => count == 1
      ? "1 change hasn't synced and will be lost. Sign out anyway?"
      : "$count changes haven't synced and will be lost. Sign out anyway?";
```

(b) Replace:

```dart
              if (state.session != null)
                IconButton(
                  icon: const Icon(Icons.logout),
                  tooltip: 'Sign out',
                  onPressed: state.isLoading
                      ? null
                      : () async {
                          await context.read<ProfileCubit>().signOut();
                        },
                ),
```

with:

```dart
              if (state.session != null)
                IconButton(
                  key: ProfilePage.signOutButtonKey,
                  icon: const Icon(Icons.logout),
                  tooltip: 'Sign out',
                  onPressed: state.isLoading
                      ? null
                      : () => _confirmAndSignOut(context),
                ),
```

(c) Replace:

```dart
  void _showEditProfileSheet(BuildContext context, UserProfile profile) {
```

with:

```dart
  /// Signs out right away when everything has synced. Otherwise asks first,
  /// because sign-out deletes changes the server hasn't received.
  Future<void> _confirmAndSignOut(BuildContext context) async {
    final ProfileCubit cubit = context.read<ProfileCubit>();
    final int unsyncedChanges = await cubit.countUnsyncedChanges();
    if (!context.mounted) return;

    if (unsyncedChanges > 0) {
      final bool? confirmed = await showDialog<bool>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          content: Text(ProfilePage.unsyncedChangesWarning(unsyncedChanges)),
          actions: <Widget>[
            TextButton(
              key: ProfilePage.signOutCancelButtonKey,
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              key: ProfilePage.signOutConfirmButtonKey,
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Sign out'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }

    await cubit.signOut();
  }

  void _showEditProfileSheet(BuildContext context, UserProfile profile) {
```

(The cubit is a local variable inside a method, not a `State` field, so `widget-state-bloc-field` doesn't flag it.)

- [ ] **Step 16: Run test to verify it passes**

Run: `flutter test test/features/profile/presentation/profile_page_test.dart`
Expected: PASS (all tests, 3 new).

- [ ] **Step 17: Analyze, conventions, full suite**

Run: `flutter analyze --no-fatal-infos`
Expected: no errors or warnings.

Run: `dart run tool/check_conventions.dart`
Expected: passes. In particular, there are no `cross-feature-presentation-import` or `presentation-layer-data-import` violations: `profile_page.dart` adds no imports, and `reauth_banner.dart` lives in `lib/app/`.

Run: `flutter test`
Expected: PASS.

- [ ] **Step 18: Commit**

```bash
dart format lib/app/reauth_banner.dart lib/app/app.dart lib/app/routes/app_router.dart lib/app/routes/app_routes.dart lib/features/auth/presentation/sign_in_page.dart lib/features/profile/presentation/profile_page_keys.dart lib/features/profile/presentation/profile_page.dart test/app/reauth_banner_test.dart test/app/routes/app_router_test.dart test/features/auth/presentation/sign_in_page_test.dart test/features/profile/presentation/profile_page_test.dart
dart run tool/check_conventions.dart
git add lib/app/reauth_banner.dart lib/app/app.dart lib/app/routes/app_router.dart lib/app/routes/app_routes.dart lib/features/auth/presentation/sign_in_page.dart lib/features/profile/presentation/profile_page_keys.dart lib/features/profile/presentation/profile_page.dart test/app/reauth_banner_test.dart test/app/routes/app_router_test.dart test/features/auth/presentation/sign_in_page_test.dart test/features/profile/presentation/profile_page_test.dart
git commit -m "$(cat <<'EOF'
feat(auth): sign-in-again banner, locked-email sign-in, sign-out warning

- ReauthBanner shows "Sign in again to sync" above the app while the
  server login is lost; its Sign in button pushes the sign-in route
  with the account email.
- SignInPage(lockedEmail:) pre-fills a read-only email field and hides
  sign-up, so a re-sign-in can't switch accounts. AppRouter passes the
  route argument through.
- Profile sign-out asks for confirmation when changes haven't synced.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
EOF
)"
```
## Contract notes (tasks 8–11)

1. **`WorkoutSetLocalDataSource.getSetsForExercise` is not added (Task 11).** The local datasource already has `Future<List<WorkoutSet>> getSetsByExerciseId(String exerciseId)` with exactly the contract's query: `WHERE exercise_id = ?` composed through `whereOwned(...)`, `pendingDelete` rows excluded. Existing ffi tests already cover it (`getSetsByExerciseId hides pendingDelete rows`, `getSetsByExerciseId excludes other users sets` in `test/data/datasources/local/workout_set_local_datasource_impl_test.dart`). A second name for the same query would be dead code. Task 11 instead pins `GetExercisePersonalRecord` to `repository.getSetsByExerciseId(exerciseId)` with the default `DataSourcePreference.localOnly`, which goes straight to that datasource method, and drops the use case's resolver dependency. Anything later that says `getSetsForExercise` means `getSetsByExerciseId`.
2. **`WorkoutBloc` has no update or delete events.** Only `AddWorkoutSetEvent` exists. Editing and deleting a set happen in `HistoryBloc` (`UpdateSetEvent` / `DeleteSetEvent` → `UpdateWorkoutSet` / `DeleteWorkoutSet`), which already never emits a loading state. Task 11 makes add optimistic and leaves the update/delete use cases, their signatures and the History flow unchanged.
3. **New names produced by Task 8.** These are not in the shared table, and later tasks (notably Task 12) should reuse them:
   - `AuthenticatedDataSourcePreferenceResolver` becomes `const AuthenticatedDataSourcePreferenceResolver()`. The `appSessionRepository` parameter is removed, and the resolver no longer reads the session.
   - `ExerciseBloc`: `class RefreshExercisesEvent extends ExerciseEvent { const RefreshExercisesEvent(); }`
   - `MealBloc`: `class RefreshMealsEvent extends MealEvent { const RefreshMealsEvent(); }`
   - `NutritionLogBloc`: `class RefreshCurrentDayLogsEvent extends NutritionLogEvent { const RefreshCurrentDayLogsEvent(); }`
   - All three refresh events share the same rules. They never emit a loading state. They do nothing while the bloc is in its Initial or Loading state. A failed read keeps the current state, and they never seed defaults. Task 8 keeps Library's pull-to-refresh on `LoadExercisesEvent` / `LoadMealsEvent`, because "pull-to-refresh keeps the list" is Task 12's job. If Task 12 switches `_reload` to these events, note that they emit nothing on failure, so `_reload`'s `firstWhere` needs another completion signal.
4. **New names produced by Task 9.**
   - `BaseEntitySyncCoordinator` gains the abstract method `DateTime getUpdatedAt(T entity)`, implemented by all four concrete coordinators.
   - All write-through uploads share one static queue across entity types, so they run one at a time in write order.
   - `syncPendingChanges` now waits for that queue before it pushes. It also uses the same guards as write-through: `markAsSynced` is skipped when the row changed during the push, and a failure never marks a row that was deleted (or queued for delete) as pending again.
5. **Task 11.** `GetExercisePersonalRecord`'s constructor becomes `const GetExercisePersonalRecord(this.repository)`, and the class gains `static bool beats(WorkoutSet candidate, WorkoutSet? record)`.
6. **Task 10** matches the contract exactly. One detail: `replaceStimulusForUser` writes every row with `owner_user_id = userId`, whatever `ownerUserId` the record carries. That way the delete and the inserts can never disagree about whose rows they touch.

---

### Task 8: Screens read from the phone; pull-to-refresh syncs; post-sync refresh covers every bloc

**Files:**
- Modify: `lib/domain/services/authenticated_data_source_preference_resolver.dart` (whole file)
- Modify: `lib/injection/modules/register_core_module.dart:84-86`
- Modify: `lib/features/library/application/exercise_bloc.dart` (new event after `LoadExercisesEvent`; registration; handler before `_onLoadExerciseById`)
- Modify: `lib/features/library/application/meal_bloc.dart` (import; new event after `LoadMealsEvent`; registration; handler before `_onLoadMealById`)
- Modify: `lib/features/log/application/nutrition_log_bloc.dart` (import; new event after `RefreshDailyLogsEvent`; registration; handler; `_loadDay`)
- Modify: `lib/app/listeners/sync_completion_listener.dart`
- Modify: `lib/features/home/presentation/home_page.dart` (imports; `onRefresh` at lines 80-85)
- Modify: `lib/features/history/presentation/history_page.dart` (imports; `onRefresh` at lines 147-149)
- Modify: `lib/features/library/presentation/widgets/exercises_tab.dart` (imports; `_reload` at lines 199-210)
- Modify: `lib/features/library/presentation/widgets/meals_tab.dart` (imports; `_reload` at lines 157-166)
- Modify (docs): `CLAUDE.md:205-206`, `.claude/reference/repository.md:49`, doc comments in `lib/core/config/app_sync_policy.dart:21-26` and `lib/core/config/app_data_architecture.dart:33-34`
- Test (rewrite): `test/domain/services/authenticated_data_source_preference_resolver_test.dart`
- Test (append groups): `test/features/library/application/exercise_bloc_test.dart`, `test/features/library/application/meal_bloc_test.dart`, `test/features/log/application/nutrition_log_bloc_test.dart`
- Create: `test/app/listeners/sync_completion_listener_test.dart`
- Test (modify): `test/features/home/presentation/home_page_test.dart`, `test/features/history/presentation/history_page_test.dart`, `test/features/library/presentation/widgets/exercises_tab_test.dart`
- Create: `test/features/library/presentation/widgets/meals_tab_test.dart`

**Interfaces:**
- Consumes:
  - `SessionSyncService.runManualRefresh()`, which returns `Future<SessionSyncActionResult>` (`lib/core/session/session_sync_service.dart`, unchanged; Task 6 adds `countUnsyncedChanges`, which mocks pick up automatically).
  - `SyncOrchestrator.onSyncCompleted`, a `Stream<SyncRunResult>`.
  - `di.sl` from `lib/injection/injection_container.dart`.
  - Existing `HomeBloc`, `MuscleVisualBloc`, `HistoryBloc` and `WorkoutBloc` refresh events.
- Produces:
  - `const AuthenticatedDataSourcePreferenceResolver()`, whose `Future<DataSourcePreference> resolveReadPreference()` always returns `DataSourcePreference.localOnly`.
  - `const RefreshExercisesEvent()`, `const RefreshMealsEvent()` and `const RefreshCurrentDayLogsEvent()`.

- [ ] **Step 1: Write the failing resolver test**

Replace the whole of `test/domain/services/authenticated_data_source_preference_resolver_test.dart` with:

```dart
import 'package:fitness_tracker/core/enums/data_source_preference.dart';
import 'package:fitness_tracker/domain/services/authenticated_data_source_preference_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AuthenticatedDataSourcePreferenceResolver', () {
    test('resolves every screen read to the phone (localOnly)', () async {
      const AuthenticatedDataSourcePreferenceResolver resolver =
          AuthenticatedDataSourcePreferenceResolver();

      expect(
        await resolver.resolveReadPreference(),
        DataSourcePreference.localOnly,
      );
    });

    test('stays localOnly on every call', () async {
      const AuthenticatedDataSourcePreferenceResolver resolver =
          AuthenticatedDataSourcePreferenceResolver();

      final List<DataSourcePreference> results = <DataSourcePreference>[
        await resolver.resolveReadPreference(),
        await resolver.resolveReadPreference(),
        await resolver.resolveReadPreference(),
      ];

      expect(results, everyElement(DataSourcePreference.localOnly));
    });
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter test test/domain/services/authenticated_data_source_preference_resolver_test.dart
```

Expected: compilation fails with `Required named parameter 'appSessionRepository' must be provided.`

- [ ] **Step 3: Make the resolver always return localOnly**

Replace the whole of `lib/domain/services/authenticated_data_source_preference_resolver.dart` with:

```dart
import '../../core/enums/data_source_preference.dart';

/// Decides where use cases read user data from.
///
/// Always the phone's SQLite copy ([DataSourcePreference.localOnly]). A
/// screen never waits on the server and works with no connection at all.
/// Remote changes reach SQLite through sync (launch, resume, pull-to-refresh),
/// and the app's sync-completion listener refreshes the blocs afterwards.
///
/// The `remoteThenLocal` branches in the repositories stay for explicit
/// callers; this resolver no longer selects them. It also no longer reads
/// the session, which saves an `app_metadata` lookup on every screen read.
class AuthenticatedDataSourcePreferenceResolver {
  const AuthenticatedDataSourcePreferenceResolver();

  Future<DataSourcePreference> resolveReadPreference() async {
    return DataSourcePreference.localOnly;
  }
}
```

In `lib/injection/modules/register_core_module.dart` replace:

```dart
  sl.registerLazySingleton(
    () => AuthenticatedDataSourcePreferenceResolver(appSessionRepository: sl()),
  );
```

with:

```dart
  sl.registerLazySingleton(
    () => const AuthenticatedDataSourcePreferenceResolver(),
  );
```

- [ ] **Step 4: Run tests to verify they pass**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter test test/domain/services/ test/domain/usecases/
```

Expected: all pass. The use-case tests mock the resolver, so they are unaffected.

- [ ] **Step 5: Write the failing ExerciseBloc refresh tests**

Append this group as the last statement inside `main()` of `test/features/library/application/exercise_bloc_test.dart`, after the closing `});` of `group('ExerciseBloc', ...)`:

```dart
  group('RefreshExercisesEvent', () {
    final Exercise pullUp = Exercise(
      id: 'ex-2',
      name: 'Pull Up',
      muscleGroups: const ['lats'],
      createdAt: DateTime(2026),
    );

    blocTest<ExerciseBloc, ExerciseState>(
      'emits only the new list (no ExerciseLoading) once a list is shown',
      build: buildBloc,
      seed: () => ExercisesLoaded([_exercise]),
      setUp: () {
        when(
          () => mockGetAll(),
        ).thenAnswer((_) async => Right([_exercise, pullUp]));
      },
      act: (bloc) => bloc.add(const RefreshExercisesEvent()),
      expect: () => [
        ExercisesLoaded([_exercise, pullUp]),
      ],
    );

    blocTest<ExerciseBloc, ExerciseState>(
      'brings the list back from a non-list state such as factors loaded',
      build: buildBloc,
      seed: () => const ExerciseFactorsLoaded(
        exerciseId: 'ex-1',
        factors: <String, double>{'chest': 1.0},
      ),
      setUp: () {
        when(() => mockGetAll()).thenAnswer((_) async => Right([_exercise]));
      },
      act: (bloc) => bloc.add(const RefreshExercisesEvent()),
      expect: () => [
        ExercisesLoaded([_exercise]),
      ],
    );

    blocTest<ExerciseBloc, ExerciseState>(
      'keeps the shown list when the read fails',
      build: buildBloc,
      seed: () => ExercisesLoaded([_exercise]),
      setUp: () {
        when(
          () => mockGetAll(),
        ).thenAnswer((_) async => const Left(_dbFailure));
      },
      act: (bloc) => bloc.add(const RefreshExercisesEvent()),
      expect: () => <ExerciseState>[],
    );

    blocTest<ExerciseBloc, ExerciseState>(
      'does nothing before the first load',
      build: buildBloc,
      act: (bloc) => bloc.add(const RefreshExercisesEvent()),
      expect: () => <ExerciseState>[],
      verify: (_) => verifyNever(() => mockGetAll()),
    );

    blocTest<ExerciseBloc, ExerciseState>(
      'does nothing while a load is in flight',
      build: buildBloc,
      seed: () => ExerciseLoading(),
      act: (bloc) => bloc.add(const RefreshExercisesEvent()),
      expect: () => <ExerciseState>[],
      verify: (_) => verifyNever(() => mockGetAll()),
    );

    blocTest<ExerciseBloc, ExerciseState>(
      'never seeds defaults, even when the refreshed list is empty',
      build: buildBloc,
      seed: () => ExercisesLoaded([_exercise]),
      setUp: () {
        when(
          () => mockGetAll(),
        ).thenAnswer((_) async => const Right(<Exercise>[]));
      },
      act: (bloc) => bloc.add(const RefreshExercisesEvent()),
      expect: () => [const ExercisesLoaded(<Exercise>[])],
      verify: (_) => verifyNever(() => mockEnsureDefaultExercises()),
    );
  });
```

- [ ] **Step 6: Write the failing MealBloc refresh tests**

Append this group as the last statement inside `main()` of `test/features/library/application/meal_bloc_test.dart`:

```dart
  group('RefreshMealsEvent', () {
    final Meal rice = Meal(
      id: 'meal-2',
      name: 'Rice',
      servingSizeGrams: 100,
      carbsPer100g: 28,
      proteinPer100g: 3,
      fatPer100g: 0.3,
      caloriesPer100g: 130,
      createdAt: DateTime(2026),
    );

    blocTest<MealBloc, MealState>(
      'emits only the new list (no MealLoading) once a list is shown',
      build: buildBloc,
      seed: () => MealsLoaded([_meal]),
      setUp: () {
        when(() => mockGetAll()).thenAnswer((_) async => Right([_meal, rice]));
      },
      act: (bloc) => bloc.add(const RefreshMealsEvent()),
      expect: () => [
        MealsLoaded([_meal, rice]),
      ],
    );

    blocTest<MealBloc, MealState>(
      'keeps the shown list when the read fails',
      build: buildBloc,
      seed: () => MealsLoaded([_meal]),
      setUp: () {
        when(
          () => mockGetAll(),
        ).thenAnswer((_) async => const Left(_dbFailure));
      },
      act: (bloc) => bloc.add(const RefreshMealsEvent()),
      expect: () => <MealState>[],
    );

    blocTest<MealBloc, MealState>(
      'does nothing before the first load',
      build: buildBloc,
      act: (bloc) => bloc.add(const RefreshMealsEvent()),
      expect: () => <MealState>[],
      verify: (_) => verifyNever(() => mockGetAll()),
    );

    blocTest<MealBloc, MealState>(
      'does nothing while a load is in flight',
      build: buildBloc,
      seed: () => MealLoading(),
      act: (bloc) => bloc.add(const RefreshMealsEvent()),
      expect: () => <MealState>[],
      verify: (_) => verifyNever(() => mockGetAll()),
    );

    blocTest<MealBloc, MealState>(
      'never seeds defaults, even when the refreshed list is empty',
      build: buildBloc,
      seed: () => MealsLoaded([_meal]),
      setUp: () {
        when(() => mockGetAll()).thenAnswer((_) async => const Right(<Meal>[]));
      },
      act: (bloc) => bloc.add(const RefreshMealsEvent()),
      expect: () => [const MealsLoaded(<Meal>[])],
      verify: (_) => verifyNever(() => mockEnsureDefaults()),
    );
  });
```

- [ ] **Step 7: Write the failing NutritionLogBloc refresh tests**

Append this group as the last statement inside `main()` of `test/features/log/application/nutrition_log_bloc_test.dart`:

```dart
  group('RefreshCurrentDayLogsEvent', () {
    final NutritionLog secondLog = NutritionLog(
      id: 'log-2',
      mealName: 'Rice',
      proteinGrams: 4,
      carbsGrams: 45,
      fatGrams: 1,
      calories: 205,
      loggedAt: _logDate,
      createdAt: _logDate,
    );

    blocTest<NutritionLogBloc, NutritionLogState>(
      're-reads the shown day without a loading state',
      build: buildBloc,
      setUp: () {
        when(
          () => mockGetMacros(_logDate),
        ).thenAnswer((_) async => const Right(_macros));
      },
      act: (bloc) async {
        when(
          () => mockGetLogs(_logDate),
        ).thenAnswer((_) async => Right([_logFixture]));
        bloc.add(LoadDailyLogsEvent(_logDate));
        await Future<void>.delayed(Duration.zero);

        when(
          () => mockGetLogs(_logDate),
        ).thenAnswer((_) async => Right([_logFixture, secondLog]));
        bloc.add(const RefreshCurrentDayLogsEvent());
      },
      expect: () => [
        isA<NutritionLogLoading>(),
        DailyLogsLoaded(
          date: _logDate,
          logs: [_logFixture],
          dailyMacros: _macros,
        ),
        DailyLogsLoaded(
          date: _logDate,
          logs: [_logFixture, secondLog],
          dailyMacros: _macros,
        ),
      ],
    );

    blocTest<NutritionLogBloc, NutritionLogState>(
      'keeps the shown day when the re-read fails',
      build: buildBloc,
      setUp: () {
        when(
          () => mockGetMacros(_logDate),
        ).thenAnswer((_) async => const Right(_macros));
      },
      act: (bloc) async {
        when(
          () => mockGetLogs(_logDate),
        ).thenAnswer((_) async => Right([_logFixture]));
        bloc.add(LoadDailyLogsEvent(_logDate));
        await Future<void>.delayed(Duration.zero);

        when(
          () => mockGetLogs(_logDate),
        ).thenAnswer((_) async => const Left(_dbFailure));
        bloc.add(const RefreshCurrentDayLogsEvent());
      },
      expect: () => [
        isA<NutritionLogLoading>(),
        DailyLogsLoaded(
          date: _logDate,
          logs: [_logFixture],
          dailyMacros: _macros,
        ),
      ],
    );

    blocTest<NutritionLogBloc, NutritionLogState>(
      'does nothing before the first load',
      build: buildBloc,
      act: (bloc) => bloc.add(const RefreshCurrentDayLogsEvent()),
      expect: () => <NutritionLogState>[],
      verify: (_) {
        verifyZeroInteractions(mockGetLogs);
        verifyZeroInteractions(mockGetMacros);
      },
    );
  });
```

- [ ] **Step 8: Run the bloc tests to verify they fail**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter test test/features/library/application/exercise_bloc_test.dart test/features/library/application/meal_bloc_test.dart test/features/log/application/nutrition_log_bloc_test.dart
```

Expected: compilation fails, because `RefreshExercisesEvent`, `RefreshMealsEvent` and `RefreshCurrentDayLogsEvent` aren't defined.

- [ ] **Step 9: Add `RefreshExercisesEvent` to `ExerciseBloc`**

In `lib/features/library/application/exercise_bloc.dart`, directly after `class LoadExercisesEvent extends ExerciseEvent {}` insert:

```dart

/// Re-reads the exercise list without a loading state, so the list stays on
/// screen. Dispatched by the app's sync-completion listener after a sync.
/// Ignored until a first load has run and while a load is in flight; a
/// failed read keeps what is shown. Never runs the default-exercise seeding
/// — that belongs to [LoadExercisesEvent].
class RefreshExercisesEvent extends ExerciseEvent {
  const RefreshExercisesEvent();
}
```

In the constructor replace:

```dart
    on<LoadExercisesEvent>(_onLoadExercises);
    on<LoadExerciseByIdEvent>(_onLoadExerciseById);
```

with:

```dart
    on<LoadExercisesEvent>(_onLoadExercises);
    on<RefreshExercisesEvent>(_onRefreshExercises);
    on<LoadExerciseByIdEvent>(_onLoadExerciseById);
```

Directly before `  Future<void> _onLoadExerciseById(` insert:

```dart
  Future<void> _onRefreshExercises(
    RefreshExercisesEvent event,
    Emitter<ExerciseState> emit,
  ) async {
    if (state is ExerciseInitial || state is ExerciseLoading) {
      return;
    }

    final result = await getAllExercises();
    result.fold(
      (failure) => AppLogger.warning(
        'RefreshExercisesEvent failed — ${failure.message}; '
        'keeping the list on screen',
        category: 'exercise_bloc',
      ),
      (exercises) => emit(ExercisesLoaded(exercises)),
    );
  }

```

- [ ] **Step 10: Add `RefreshMealsEvent` to `MealBloc`**

In `lib/features/library/application/meal_bloc.dart` replace the import block's first relative import:

```dart
import '../../../domain/entities/meal.dart';
```

with:

```dart
import '../../../core/logging/app_logger.dart';
import '../../../domain/entities/meal.dart';
```

Directly after `class LoadMealsEvent extends MealEvent {}` insert:

```dart

/// Re-reads the meal list without a loading state, so the list stays on
/// screen. Dispatched by the app's sync-completion listener after a sync.
/// Ignored until a first load has run and while a load is in flight; a
/// failed read keeps what is shown. Never seeds the default meals.
class RefreshMealsEvent extends MealEvent {
  const RefreshMealsEvent();
}
```

In the constructor replace:

```dart
    on<LoadMealsEvent>(_onLoadMeals);
```

with:

```dart
    on<LoadMealsEvent>(_onLoadMeals);
    on<RefreshMealsEvent>(_onRefreshMeals);
```

Directly before `  Future<void> _onLoadMealById(` insert:

```dart
  Future<void> _onRefreshMeals(
    RefreshMealsEvent event,
    Emitter<MealState> emit,
  ) async {
    if (state is MealInitial || state is MealLoading) {
      return;
    }

    final result = await getAllMeals();
    result.fold(
      (failure) => AppLogger.warning(
        'RefreshMealsEvent failed — ${failure.message}; '
        'keeping the list on screen',
        category: 'meal_bloc',
      ),
      (meals) => emit(MealsLoaded(meals)),
    );
  }

```

- [ ] **Step 11: Add `RefreshCurrentDayLogsEvent` to `NutritionLogBloc`**

In `lib/features/log/application/nutrition_log_bloc.dart` replace:

```dart
import '../../../core/bloc/bloc_effects_mixin.dart';
```

with:

```dart
import '../../../core/bloc/bloc_effects_mixin.dart';
import '../../../core/logging/app_logger.dart';
```

Directly after the `RefreshDailyLogsEvent` class (it ends `  List<Object?> get props => [date];\n}`, the one following `const RefreshDailyLogsEvent(this.date);`) insert:

```dart

/// Re-reads the day already on screen, without a loading state. Dispatched
/// by the app's sync-completion listener after a sync. Ignored until a day
/// has been loaded and while one is loading; a failed read keeps what is
/// shown.
class RefreshCurrentDayLogsEvent extends NutritionLogEvent {
  const RefreshCurrentDayLogsEvent();
}
```

In the constructor replace:

```dart
    on<RefreshDailyLogsEvent>(_onRefreshDailyLogs);
```

with:

```dart
    on<RefreshDailyLogsEvent>(_onRefreshDailyLogs);
    on<RefreshCurrentDayLogsEvent>(_onRefreshCurrentDayLogs);
```

Directly before `  Future<void> _performNutritionMutation(` insert:

```dart
  Future<void> _onRefreshCurrentDayLogs(
    RefreshCurrentDayLogsEvent event,
    Emitter<NutritionLogState> emit,
  ) async {
    if (state is NutritionLogInitial || state is NutritionLogLoading) {
      return;
    }

    await _loadDay(_currentDate, emit, keepContentOnFailure: true);
  }

```

Replace the whole `_loadDay` method (from `  Future<void> _loadDay(DateTime date, Emitter<NutritionLogState> emit) async {` to its closing `  }` before the class's final `}`) with:

```dart
  Future<void> _loadDay(
    DateTime date,
    Emitter<NutritionLogState> emit, {
    bool keepContentOnFailure = false,
  }) async {
    final logsResult = await getLogsForDate(date);

    await logsResult.fold(
      (failure) async =>
          _onLoadFailure(failure.message, emit, keepContentOnFailure),
      (logs) async {
        final macrosResult = await getDailyMacros(date);

        macrosResult.fold(
          (failure) =>
              _onLoadFailure(failure.message, emit, keepContentOnFailure),
          (macros) => emit(
            DailyLogsLoaded(date: date, logs: logs, dailyMacros: macros),
          ),
        );
      },
    );
  }

  void _onLoadFailure(
    String message,
    Emitter<NutritionLogState> emit,
    bool keepContentOnFailure,
  ) {
    if (keepContentOnFailure) {
      AppLogger.warning(
        'Refreshing the shown day failed — $message; keeping it on screen',
        category: 'nutrition_log_bloc',
      );
      return;
    }

    emit(NutritionLogError(message));
  }
```

- [ ] **Step 12: Run the bloc tests to verify they pass**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter test test/features/library/application/exercise_bloc_test.dart test/features/library/application/meal_bloc_test.dart test/features/log/application/nutrition_log_bloc_test.dart
```

Expected: all pass, including the existing Load/Refresh/mutation tests.

- [ ] **Step 13: Write the failing SyncCompletionListener test**

Create `test/app/listeners/sync_completion_listener_test.dart`:

```dart
import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:fitness_tracker/app/listeners/sync_completion_listener.dart';
import 'package:fitness_tracker/core/enums/sync_trigger.dart';
import 'package:fitness_tracker/core/sync/sync_orchestrator.dart';
import 'package:fitness_tracker/features/history/history.dart';
import 'package:fitness_tracker/features/home/application/home_bloc.dart';
import 'package:fitness_tracker/features/home/application/muscle_visual_bloc.dart';
import 'package:fitness_tracker/features/library/application/exercise_bloc.dart';
import 'package:fitness_tracker/features/library/application/meal_bloc.dart';
import 'package:fitness_tracker/features/log/log.dart';
import 'package:fitness_tracker/injection/injection_container.dart' as di;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockSyncOrchestrator extends Mock implements SyncOrchestrator {}

class MockMuscleVisualBloc
    extends MockBloc<MuscleVisualEvent, MuscleVisualState>
    implements MuscleVisualBloc {}

class MockHomeBloc extends MockBloc<HomeEvent, HomeState> implements HomeBloc {}

class MockHistoryBloc extends MockBloc<HistoryEvent, HistoryState>
    implements HistoryBloc {}

class MockWorkoutBloc extends MockBloc<WorkoutEvent, WorkoutState>
    implements WorkoutBloc {}

class MockNutritionLogBloc
    extends MockBloc<NutritionLogEvent, NutritionLogState>
    implements NutritionLogBloc {}

class MockExerciseBloc extends MockBloc<ExerciseEvent, ExerciseState>
    implements ExerciseBloc {}

class MockMealBloc extends MockBloc<MealEvent, MealState> implements MealBloc {}

void main() {
  late StreamController<SyncRunResult> syncCompleted;
  late MockMuscleVisualBloc muscleVisualBloc;
  late MockHomeBloc homeBloc;
  late MockHistoryBloc historyBloc;
  late MockWorkoutBloc workoutBloc;
  late MockNutritionLogBloc nutritionLogBloc;
  late MockExerciseBloc exerciseBloc;
  late MockMealBloc mealBloc;

  setUp(() async {
    syncCompleted = StreamController<SyncRunResult>.broadcast();
    final MockSyncOrchestrator orchestrator = MockSyncOrchestrator();
    when(
      () => orchestrator.onSyncCompleted,
    ).thenAnswer((_) => syncCompleted.stream);

    if (di.sl.isRegistered<SyncOrchestrator>()) {
      await di.sl.unregister<SyncOrchestrator>();
    }
    di.sl.registerLazySingleton<SyncOrchestrator>(() => orchestrator);

    muscleVisualBloc = MockMuscleVisualBloc();
    homeBloc = MockHomeBloc();
    historyBloc = MockHistoryBloc();
    workoutBloc = MockWorkoutBloc();
    nutritionLogBloc = MockNutritionLogBloc();
    exerciseBloc = MockExerciseBloc();
    mealBloc = MockMealBloc();
  });

  tearDown(() async {
    await syncCompleted.close();
    if (di.sl.isRegistered<SyncOrchestrator>()) {
      await di.sl.unregister<SyncOrchestrator>();
    }
  });

  Widget buildSubject() {
    return MaterialApp(
      home: MultiBlocProvider(
        providers: <BlocProvider<dynamic>>[
          BlocProvider<MuscleVisualBloc>.value(value: muscleVisualBloc),
          BlocProvider<HomeBloc>.value(value: homeBloc),
          BlocProvider<HistoryBloc>.value(value: historyBloc),
          BlocProvider<WorkoutBloc>.value(value: workoutBloc),
          BlocProvider<NutritionLogBloc>.value(value: nutritionLogBloc),
          BlocProvider<ExerciseBloc>.value(value: exerciseBloc),
          BlocProvider<MealBloc>.value(value: mealBloc),
        ],
        child: const SyncCompletionListener(child: SizedBox.shrink()),
      ),
    );
  }

  testWidgets('a finished sync refreshes every bloc that shows user data', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(buildSubject());

    syncCompleted.add(
      const SyncRunResult(
        status: SyncRunStatus.completed,
        trigger: SyncTrigger.appLaunch,
        message: 'sync completed',
      ),
    );
    await tester.pump();

    verify(() => muscleVisualBloc.add(const ClearCacheEvent())).called(1);
    verify(() => homeBloc.add(const RefreshHomeDataEvent())).called(1);
    verify(() => historyBloc.add(const RefreshCurrentMonthEvent())).called(1);
    verify(() => workoutBloc.add(const RefreshWeeklySetsEvent())).called(1);
    verify(
      () => nutritionLogBloc.add(const RefreshCurrentDayLogsEvent()),
    ).called(1);
    verify(() => exerciseBloc.add(const RefreshExercisesEvent())).called(1);
    verify(() => mealBloc.add(const RefreshMealsEvent())).called(1);
  });
}
```

- [ ] **Step 14: Run test to verify it fails**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter test test/app/listeners/sync_completion_listener_test.dart
```

Expected: FAIL on `verify(() => nutritionLogBloc.add(const RefreshCurrentDayLogsEvent()))` with `No matching calls`.

- [ ] **Step 15: Dispatch the three new refreshes from SyncCompletionListener**

In `lib/app/listeners/sync_completion_listener.dart` replace:

```dart
import '../../features/home/application/muscle_visual_bloc.dart';
import '../../features/log/log.dart';
```

with:

```dart
import '../../features/home/application/muscle_visual_bloc.dart';
import '../../features/library/application/exercise_bloc.dart';
import '../../features/library/application/meal_bloc.dart';
import '../../features/log/log.dart';
```

Replace:

```dart
      context.read<WorkoutBloc>().add(const RefreshWeeklySetsEvent());
    });
```

with:

```dart
      context.read<WorkoutBloc>().add(const RefreshWeeklySetsEvent());
      // Screens read only the phone's copy, so these are how pulled rows
      // reach the Log and Library screens. Each refresh keeps the current
      // content on screen (no loading state) and does nothing until that
      // screen has loaded once.
      context.read<NutritionLogBloc>().add(const RefreshCurrentDayLogsEvent());
      context.read<ExerciseBloc>().add(const RefreshExercisesEvent());
      context.read<MealBloc>().add(const RefreshMealsEvent());
    });
```

- [ ] **Step 16: Run test to verify it passes**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter test test/app/listeners/
```

Expected: PASS (both listener test files).

- [ ] **Step 17: Write the failing pull-to-refresh widget tests (Home, History)**

In `test/features/home/presentation/home_page_test.dart`:

Add `import 'dart:async';` as the first line, followed by a blank line. Add `import 'package:fitness_tracker/core/session/session_sync_service.dart';` directly after `import 'package:fitness_tracker/app/app.dart';`. Add `import 'package:fitness_tracker/injection/injection_container.dart' as di;` directly after `import 'package:fitness_tracker/features/profile/application/profile_cubit.dart';`.

After `class MockProfileCubit ... {}` add:

```dart

class MockSessionSyncService extends Mock implements SessionSyncService {}
```

Directly after the declaration `late MockProfileCubit profileCubit;` add:

```dart
  late MockSessionSyncService sessionSyncService;
```

Directly after the closing `});` of the existing `setUp(() { ... });` add:

```dart

  setUp(() async {
    sessionSyncService = MockSessionSyncService();
    when(() => sessionSyncService.runManualRefresh()).thenAnswer(
      (_) async => const SessionSyncActionResult(
        status: SessionSyncActionStatus.completed,
        message: 'manual refresh completed successfully',
      ),
    );
    if (di.sl.isRegistered<SessionSyncService>()) {
      await di.sl.unregister<SessionSyncService>();
    }
    di.sl.registerLazySingleton<SessionSyncService>(() => sessionSyncService);
  });

  tearDown(() async {
    if (di.sl.isRegistered<SessionSyncService>()) {
      await di.sl.unregister<SessionSyncService>();
    }
  });
```

Replace the whole test `'pull to refresh dispatches both refresh events from refresh list'` (the last `testWidgets` in the file) with:

```dart
  testWidgets(
    'pull to refresh syncs with the server, then dispatches both refreshes',
    (WidgetTester tester) async {
      final Completer<SessionSyncActionResult> sync =
          Completer<SessionSyncActionResult>();
      when(
        () => sessionSyncService.runManualRefresh(),
      ).thenAnswer((_) => sync.future);

      await pumpAtPhoneWidth(tester, buildSubject());

      await tester.drag(
        find.byKey(HomePage.refreshListKey),
        const Offset(0, 300),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      verify(() => sessionSyncService.runManualRefresh()).called(1);
      verifyNever(() => homeBloc.add(const RefreshHomeDataEvent()));
      verifyNever(() => muscleVisualBloc.add(const RefreshVisualsEvent()));

      sync.complete(
        const SessionSyncActionResult(
          status: SessionSyncActionStatus.completed,
          message: 'manual refresh completed successfully',
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      verify(() => homeBloc.add(const RefreshHomeDataEvent())).called(1);
      verify(() => muscleVisualBloc.add(const RefreshVisualsEvent())).called(1);
    },
  );

  testWidgets('pull to refresh still reloads when the sync is skipped', (
    WidgetTester tester,
  ) async {
    when(() => sessionSyncService.runManualRefresh()).thenAnswer(
      (_) async => const SessionSyncActionResult(
        status: SessionSyncActionStatus.skipped,
        message: 'manual refresh skipped: sign in again to sync',
      ),
    );

    await pumpAtPhoneWidth(tester, buildSubject());

    await tester.drag(find.byKey(HomePage.refreshListKey), const Offset(0, 300));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    verify(() => homeBloc.add(const RefreshHomeDataEvent())).called(1);
    verify(() => muscleVisualBloc.add(const RefreshVisualsEvent())).called(1);
  });
```

In `test/features/history/presentation/history_page_test.dart`:

Add `import 'dart:async';` as the first line, followed by a blank line. Add `import 'package:fitness_tracker/core/session/session_sync_service.dart';` directly after `import 'package:fitness_tracker/app/app.dart';`. Add `import 'package:fitness_tracker/injection/injection_container.dart' as di;` directly after `import 'package:fitness_tracker/features/library/application/exercise_bloc.dart';`.

After `class FakeExerciseState extends Fake implements ExerciseState {}` add:

```dart

class MockSessionSyncService extends Mock implements SessionSyncService {}
```

Directly after `late MockExerciseBloc exerciseBloc;` add:

```dart
  late MockSessionSyncService sessionSyncService;
```

Directly after the closing `});` of the existing `setUp(() { ... });` add:

```dart

  setUp(() async {
    sessionSyncService = MockSessionSyncService();
    if (di.sl.isRegistered<SessionSyncService>()) {
      await di.sl.unregister<SessionSyncService>();
    }
    di.sl.registerLazySingleton<SessionSyncService>(() => sessionSyncService);
  });

  tearDown(() async {
    if (di.sl.isRegistered<SessionSyncService>()) {
      await di.sl.unregister<SessionSyncService>();
    }
  });
```

Append this test as the last `testWidgets` inside `group('HistoryPage', () { ... })`:

```dart
    testWidgets('pull to refresh syncs with the server before reloading', (
      tester,
    ) async {
      final HistoryLoaded state = HistoryLoaded(
        currentMonth: januaryMonth,
        monthSets: const <DateTime, List<WorkoutSet>>{},
        monthNutritionLogs: const <DateTime, List<NutritionLog>>{},
      );
      final Completer<SessionSyncActionResult> sync =
          Completer<SessionSyncActionResult>();
      when(
        () => sessionSyncService.runManualRefresh(),
      ).thenAnswer((_) => sync.future);

      await tester.pumpWidget(buildSubject(state));
      await tester.pumpAndSettle();

      await tester.drag(
        find.byType(HistoryCalendarWidget),
        const Offset(0, 300),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      verify(() => sessionSyncService.runManualRefresh()).called(1);
      verifyNever(() => historyBloc.add(const RefreshCurrentMonthEvent()));

      sync.complete(
        const SessionSyncActionResult(
          status: SessionSyncActionStatus.completed,
          message: 'manual refresh completed successfully',
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      verify(() => historyBloc.add(const RefreshCurrentMonthEvent())).called(1);
    });
```

- [ ] **Step 18: Write the failing pull-to-refresh widget tests (Library)**

In `test/features/library/presentation/widgets/exercises_tab_test.dart`:

Add `import 'dart:async';` as the first line, followed by a blank line. Add `import 'package:fitness_tracker/core/session/session_sync_service.dart';` directly after `import 'package:dartz/dartz.dart';`. Add `import 'package:fitness_tracker/injection/injection_container.dart' as di;` directly after `import 'package:fitness_tracker/features/library/presentation/widgets/exercises_tab.dart';`.

After `class MockGetMuscleFactorsForExercise ... {}` add:

```dart

class MockSessionSyncService extends Mock implements SessionSyncService {}
```

Replace:

```dart
void main() {
  late MockGetAllExercises mockGetAll;

  setUpAll(() {
    registerFallbackValue(_exercise);
  });

  setUp(() {
    mockGetAll = MockGetAllExercises();
  });
```

with:

```dart
void main() {
  late MockGetAllExercises mockGetAll;
  late MockSessionSyncService sessionSyncService;

  setUpAll(() {
    registerFallbackValue(_exercise);
  });

  setUp(() async {
    mockGetAll = MockGetAllExercises();
    sessionSyncService = MockSessionSyncService();
    when(() => sessionSyncService.runManualRefresh()).thenAnswer(
      (_) async => const SessionSyncActionResult(
        status: SessionSyncActionStatus.completed,
        message: 'manual refresh completed successfully',
      ),
    );
    if (di.sl.isRegistered<SessionSyncService>()) {
      await di.sl.unregister<SessionSyncService>();
    }
    di.sl.registerLazySingleton<SessionSyncService>(() => sessionSyncService);
  });

  tearDown(() async {
    if (di.sl.isRegistered<SessionSyncService>()) {
      await di.sl.unregister<SessionSyncService>();
    }
  });
```

Replace the whole `group('pull-to-refresh', () { ... });` with:

```dart
    group('pull-to-refresh', () {
      testWidgets('syncs with the server, then reloads the list', (
        WidgetTester tester,
      ) async {
        await tester.binding.setSurfaceSize(const Size(800, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final Completer<SessionSyncActionResult> sync =
            Completer<SessionSyncActionResult>();
        when(
          () => sessionSyncService.runManualRefresh(),
        ).thenAnswer((_) => sync.future);
        when(() => mockGetAll()).thenAnswer((_) async => Right([_exercise]));

        final bloc = _makeBloc(mockGetAll: mockGetAll);

        await tester.pumpWidget(_buildHarness(bloc));
        bloc.emit(ExercisesLoaded([_exercise]));
        await tester.pump();

        // `RefreshIndicator` arms at a quarter of its scroll view's height,
        // and that scroll view is the whole page — at this 1200dp surface a
        // 300dp drag lands exactly on the threshold, so drag 400.
        await tester.drag(find.text(_exercise.name), const Offset(0, 400));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));

        verify(() => sessionSyncService.runManualRefresh()).called(1);
        verifyNever(() => mockGetAll());

        sync.complete(
          const SessionSyncActionResult(
            status: SessionSyncActionStatus.completed,
            message: 'manual refresh completed successfully',
          ),
        );
        await tester.pumpAndSettle();

        verify(() => mockGetAll()).called(1);
        expect(find.text(_exercise.name), findsOneWidget);
      });
    });
```

Create `test/features/library/presentation/widgets/meals_tab_test.dart`:

```dart
import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/session/session_sync_service.dart';
import 'package:fitness_tracker/domain/entities/meal.dart';
import 'package:fitness_tracker/domain/usecases/meals/add_meal.dart';
import 'package:fitness_tracker/domain/usecases/meals/delete_meal.dart';
import 'package:fitness_tracker/domain/usecases/meals/ensure_default_meals.dart';
import 'package:fitness_tracker/domain/usecases/meals/get_all_meals.dart';
import 'package:fitness_tracker/domain/usecases/meals/get_meal_by_id.dart';
import 'package:fitness_tracker/domain/usecases/meals/get_meal_by_name.dart';
import 'package:fitness_tracker/domain/usecases/meals/update_meal.dart';
import 'package:fitness_tracker/features/library/application/meal_bloc.dart';
import 'package:fitness_tracker/features/library/presentation/widgets/meals_tab.dart';
import 'package:fitness_tracker/injection/injection_container.dart' as di;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockGetAllMeals extends Mock implements GetAllMeals {}

class MockGetMealById extends Mock implements GetMealById {}

class MockGetMealByName extends Mock implements GetMealByName {}

class MockAddMeal extends Mock implements AddMeal {}

class MockUpdateMeal extends Mock implements UpdateMeal {}

class MockDeleteMeal extends Mock implements DeleteMeal {}

class MockEnsureDefaultMeals extends Mock implements EnsureDefaultMeals {}

class MockSessionSyncService extends Mock implements SessionSyncService {}

final _meal = Meal(
  id: 'meal-1',
  name: 'Oats',
  servingSizeGrams: 100,
  carbsPer100g: 60,
  proteinPer100g: 13,
  fatPer100g: 7,
  caloriesPer100g: 380,
  createdAt: DateTime(2026),
);

void main() {
  late MockGetAllMeals mockGetAll;
  late MockSessionSyncService sessionSyncService;

  setUp(() async {
    mockGetAll = MockGetAllMeals();
    sessionSyncService = MockSessionSyncService();
    if (di.sl.isRegistered<SessionSyncService>()) {
      await di.sl.unregister<SessionSyncService>();
    }
    di.sl.registerLazySingleton<SessionSyncService>(() => sessionSyncService);
  });

  tearDown(() async {
    if (di.sl.isRegistered<SessionSyncService>()) {
      await di.sl.unregister<SessionSyncService>();
    }
  });

  MealBloc makeBloc() => MealBloc(
    getAllMeals: mockGetAll,
    getMealById: MockGetMealById(),
    getMealByName: MockGetMealByName(),
    addMeal: MockAddMeal(),
    updateMeal: MockUpdateMeal(),
    deleteMeal: MockDeleteMeal(),
    ensureDefaultMeals: MockEnsureDefaultMeals(),
  );

  testWidgets('pull-to-refresh syncs with the server, then reloads meals', (
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final Completer<SessionSyncActionResult> sync =
        Completer<SessionSyncActionResult>();
    when(
      () => sessionSyncService.runManualRefresh(),
    ).thenAnswer((_) => sync.future);
    when(() => mockGetAll()).thenAnswer((_) async => Right(<Meal>[_meal]));

    final MealBloc bloc = makeBloc();
    addTearDown(bloc.close);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BlocProvider<MealBloc>.value(
            value: bloc,
            child: const MealsTab(),
          ),
        ),
      ),
    );
    bloc.emit(MealsLoaded(<Meal>[_meal]));
    await tester.pump();

    await tester.drag(find.text(_meal.name), const Offset(0, 400));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    verify(() => sessionSyncService.runManualRefresh()).called(1);
    verifyNever(() => mockGetAll());

    sync.complete(
      const SessionSyncActionResult(
        status: SessionSyncActionStatus.completed,
        message: 'manual refresh completed successfully',
      ),
    );
    await tester.pumpAndSettle();

    verify(() => mockGetAll()).called(1);
    expect(find.text(_meal.name), findsOneWidget);
  });
}
```

- [ ] **Step 19: Run the widget tests to verify they fail**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter test test/features/home/presentation/home_page_test.dart test/features/history/presentation/history_page_test.dart test/features/library/presentation/widgets/exercises_tab_test.dart test/features/library/presentation/widgets/meals_tab_test.dart
```

Expected: each new sync test fails at `verify(() => sessionSyncService.runManualRefresh()).called(1)` with `No matching calls`. The Home "sync is skipped" test already passes, because today's code dispatches without syncing; it is there to guard the skipped and offline path after the change.

- [ ] **Step 20: Make pull-to-refresh run a sync first (Home, History, Library)**

`lib/features/home/presentation/home_page.dart`. Replace:

```dart
import '../../../core/session/session_display_name.dart';
```

with:

```dart
import '../../../core/session/session_display_name.dart';
import '../../../core/session/session_sync_service.dart';
```

Replace:

```dart
import '../../../features/profile/application/profile_cubit.dart';
```

with:

```dart
import '../../../features/profile/application/profile_cubit.dart';
import '../../../injection/injection_container.dart' as di;
```

Replace:

```dart
                  onRefresh: () async {
                    context.read<HomeBloc>().add(const RefreshHomeDataEvent());
                    context.read<MuscleVisualBloc>().add(
                      const RefreshVisualsEvent(),
                    );
                  },
```

with:

```dart
                  onRefresh: () async {
                    // Screens read only the phone's copy, so pull-to-refresh
                    // runs a real sync first. A skipped or failed sync still
                    // reloads what is on the phone.
                    await di.sl<SessionSyncService>().runManualRefresh();
                    if (!context.mounted) return;
                    context.read<HomeBloc>().add(const RefreshHomeDataEvent());
                    context.read<MuscleVisualBloc>().add(
                      const RefreshVisualsEvent(),
                    );
                  },
```

`lib/features/history/presentation/history_page.dart`. Replace:

```dart
import '../../../core/constants/calendar_constants.dart';
import '../../../core/themes/lift_theme.dart';
```

with:

```dart
import '../../../core/constants/calendar_constants.dart';
import '../../../core/session/session_sync_service.dart';
import '../../../core/themes/lift_theme.dart';
```

Replace:

```dart
import '../../../domain/entities/app_settings.dart';
import 'bloc/history_bloc.dart';
```

with:

```dart
import '../../../domain/entities/app_settings.dart';
import '../../../injection/injection_container.dart' as di;
import 'bloc/history_bloc.dart';
```

Replace:

```dart
        onRefresh: () async {
          context.read<HistoryBloc>().add(const RefreshCurrentMonthEvent());
        },
```

with:

```dart
        onRefresh: () async {
          // A real sync first (screens read only the phone's copy), then
          // the reload. A skipped or failed sync still reloads.
          await di.sl<SessionSyncService>().runManualRefresh();
          if (!context.mounted) return;
          context.read<HistoryBloc>().add(const RefreshCurrentMonthEvent());
        },
```

`lib/features/library/presentation/widgets/exercises_tab.dart`. Replace:

```dart
import '../../../../core/constants/muscle_groups.dart';
import '../../../../core/themes/lift_theme.dart';
import '../../../../domain/entities/exercise.dart';
```

with:

```dart
import '../../../../core/constants/muscle_groups.dart';
import '../../../../core/session/session_sync_service.dart';
import '../../../../core/themes/lift_theme.dart';
import '../../../../domain/entities/exercise.dart';
import '../../../../injection/injection_container.dart' as di;
```

Replace:

```dart
  /// Reloads and completes when the bloc reaches a terminal state.
  /// [LibraryTabScrollView] owns the timeout and the error handling.
  Future<void> _reload(BuildContext context) {
    final ExerciseBloc bloc = context.read<ExerciseBloc>();
    if (bloc.isClosed) return Future<void>.value();

    bloc.add(LoadExercisesEvent());
    return bloc.stream
        .firstWhere(
          (ExerciseState s) => s is ExercisesLoaded || s is ExerciseError,
        )
        .then((_) {});
  }
```

with:

```dart
  /// Runs a sync with the server (screens read only the phone's copy), then
  /// reloads, and completes when the bloc reaches a terminal state. A
  /// skipped or failed sync still reloads. [LibraryTabScrollView] owns the
  /// timeout and the error handling.
  Future<void> _reload(BuildContext context) async {
    final ExerciseBloc bloc = context.read<ExerciseBloc>();
    await di.sl<SessionSyncService>().runManualRefresh();
    if (bloc.isClosed) return;

    bloc.add(LoadExercisesEvent());
    await bloc.stream.firstWhere(
      (ExerciseState s) => s is ExercisesLoaded || s is ExerciseError,
    );
  }
```

`lib/features/library/presentation/widgets/meals_tab.dart`. Replace:

```dart
import '../../../../core/themes/lift_theme.dart';
import '../../../../domain/entities/meal.dart';
```

with:

```dart
import '../../../../core/session/session_sync_service.dart';
import '../../../../core/themes/lift_theme.dart';
import '../../../../domain/entities/meal.dart';
import '../../../../injection/injection_container.dart' as di;
```

Replace:

```dart
  /// See [ExercisesTab] — the timeout and error handling live in
  /// [LibraryTabScrollView].
  Future<void> _reload(BuildContext context) {
    final MealBloc bloc = context.read<MealBloc>();
    if (bloc.isClosed) return Future<void>.value();

    bloc.add(LoadMealsEvent());
    return bloc.stream
        .firstWhere((MealState s) => s is MealsLoaded || s is MealError)
        .then((_) {});
  }
```

with:

```dart
  /// Same as the Exercises tab: a sync first, then the reload. The timeout
  /// and error handling live in [LibraryTabScrollView].
  Future<void> _reload(BuildContext context) async {
    final MealBloc bloc = context.read<MealBloc>();
    await di.sl<SessionSyncService>().runManualRefresh();
    if (bloc.isClosed) return;

    bloc.add(LoadMealsEvent());
    await bloc.stream.firstWhere(
      (MealState s) => s is MealsLoaded || s is MealError,
    );
  }
```

- [ ] **Step 21: Run the widget tests to verify they pass**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter test test/features/home/presentation/home_page_test.dart test/features/history/presentation/history_page_test.dart test/features/library/presentation/
```

Expected: all pass, including the existing Library and History tests. They never pull to refresh, so `di.sl<SessionSyncService>()` is not reached in them.

- [ ] **Step 22: Update the docs that describe remote-first reads**

In `CLAUDE.md` replace:

```markdown
- **Source of truth**: Supabase for authenticated users (`ConflictResolutionStrategy.serverWins`).
```

with:

```markdown
- **Source of truth**: Supabase for authenticated users (`ConflictResolutionStrategy.serverWins`) — it wins conflicts during sync.
- **Screens read from the phone**: `AuthenticatedDataSourcePreferenceResolver` always returns `DataSourcePreference.localOnly`, so no screen waits on the server. Remote changes arrive through sync (launch, resume, and pull-to-refresh via `SessionSyncService.runManualRefresh`), and `SyncCompletionListener` then refreshes the blocs with refresh events that keep the current content on screen.
```

In `.claude/reference/repository.md`, directly after the paragraph that starts `The \`remoteDataSource.isConfigured\` guard must appear before every remote call.` (line 49), insert a blank line and then:

```markdown
**Screen reads are `localOnly`.** Since the offline-first startup work (2026-12), `AuthenticatedDataSourcePreferenceResolver.resolveReadPreference()` always returns `DataSourcePreference.localOnly`, so every use case that asks it reads SQLite only. The `remoteThenLocal`, `localThenRemote` and `remoteOnly` branches stay for explicit callers; do not route a screen read through them. Remote data reaches the screen through sync and `SyncCompletionListener`.
```

In `lib/core/config/app_sync_policy.dart` replace:

```dart
  /// - remote becomes authoritative after login
```

with:

```dart
  /// - remote becomes authoritative after login: it wins sync conflicts
  ///   (`serverWins`). Screens still read the phone's copy — see
  ///   `AuthenticatedDataSourcePreferenceResolver`.
```

In `lib/core/config/app_data_architecture.dart` replace:

```dart
  /// Once authenticated, remote data becomes authoritative.
```

with:

```dart
  /// Once authenticated, remote data becomes authoritative: it wins sync
  /// conflicts. It does not decide where screens read from — they always
  /// read the local store (`AuthenticatedDataSourcePreferenceResolver`).
```

- [ ] **Step 23: Analyze and run the wider suites**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter analyze
flutter test test/domain test/features test/app test/core
```

Expected: `flutter analyze` reports no errors or warnings in the files this task touched. Pre-existing infos may remain. All tests pass.

- [ ] **Step 24: Commit**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
dart format lib/domain/services/authenticated_data_source_preference_resolver.dart lib/injection/modules/register_core_module.dart lib/features/library/application/exercise_bloc.dart lib/features/library/application/meal_bloc.dart lib/features/log/application/nutrition_log_bloc.dart lib/app/listeners/sync_completion_listener.dart lib/features/home/presentation/home_page.dart lib/features/history/presentation/history_page.dart lib/features/library/presentation/widgets/exercises_tab.dart lib/features/library/presentation/widgets/meals_tab.dart lib/core/config/app_sync_policy.dart lib/core/config/app_data_architecture.dart test/domain/services/authenticated_data_source_preference_resolver_test.dart test/features/library/application/exercise_bloc_test.dart test/features/library/application/meal_bloc_test.dart test/features/log/application/nutrition_log_bloc_test.dart test/app/listeners/sync_completion_listener_test.dart test/features/home/presentation/home_page_test.dart test/features/history/presentation/history_page_test.dart test/features/library/presentation/widgets/exercises_tab_test.dart test/features/library/presentation/widgets/meals_tab_test.dart
dart run tool/check_conventions.dart
git add lib/domain/services/authenticated_data_source_preference_resolver.dart lib/injection/modules/register_core_module.dart lib/features/library/application/exercise_bloc.dart lib/features/library/application/meal_bloc.dart lib/features/log/application/nutrition_log_bloc.dart lib/app/listeners/sync_completion_listener.dart lib/features/home/presentation/home_page.dart lib/features/history/presentation/history_page.dart lib/features/library/presentation/widgets/exercises_tab.dart lib/features/library/presentation/widgets/meals_tab.dart lib/core/config/app_sync_policy.dart lib/core/config/app_data_architecture.dart test/domain/services/authenticated_data_source_preference_resolver_test.dart test/features/library/application/exercise_bloc_test.dart test/features/library/application/meal_bloc_test.dart test/features/log/application/nutrition_log_bloc_test.dart test/app/listeners/sync_completion_listener_test.dart test/features/home/presentation/home_page_test.dart test/features/history/presentation/history_page_test.dart test/features/library/presentation/widgets/exercises_tab_test.dart test/features/library/presentation/widgets/meals_tab_test.dart CLAUDE.md .claude/reference/repository.md
git commit -m "$(cat <<'EOF'
feat(sync): read screens from the phone and sync on pull-to-refresh

Every screen read now comes from SQLite (localOnly). Pull-to-refresh on
Home, History and Library runs a real sync before reloading, and the
post-sync listener also refreshes the nutrition, exercise and meal blocs
with refresh events that keep the current content on screen.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
EOF
)"
```

---

### Task 9: Write-through uploads run in the background with a `markAsSynced` guard

**Files:**
- Modify: `lib/data/sync/base_entity_sync_coordinator.dart` (whole file)
- Modify: `lib/data/sync/workout_set_sync_coordinator_impl.dart`, `lib/data/sync/exercise_sync_coordinator_impl.dart`, `lib/data/sync/meal_sync_coordinator_impl.dart`, `lib/data/sync/nutrition_log_sync_coordinator_impl.dart` (add a `getUpdatedAt` override after each `getSyncMetadata` override)
- Modify (docs): `CLAUDE.md:205`
- Test: `test/data/sync/base_entity_sync_coordinator_test.dart` (test entity/coordinator gain `updatedAt` and gates; existing write-through tests flush async work; new `background write-through` group)
- Test: `test/data/sync/workout_set_sync_coordinator_impl_test.dart`, `test/data/sync/exercise_sync_coordinator_impl_test.dart`, `test/data/sync/meal_sync_coordinator_impl_test.dart`, `test/data/sync/nutrition_log_sync_coordinator_impl_test.dart` (flush async work after `persistDeleted*`; `getUpdatedAt` test)
- Test: `test/data/datasources/local/workout_set_local_datasource_impl_test.dart` (updatedAt round trip)

**Interfaces:**
- Consumes: the existing abstract hooks on `BaseEntitySyncCoordinator<T>`: `getLocalById`, `upsertRemote`, `markAsSynced`, `markAsPendingUpload`, `markAsPendingUpdate` and `flushPendingDeletes`.
- Produces:
  - A new abstract hook on `BaseEntitySyncCoordinator<T>`: `DateTime getUpdatedAt(T entity);`
  - `Future<void> persistAdded(T)`, `persistUpdated(T)` and `persistDeleted(String)` keep their signatures. Each now completes once the local write lands; the upload runs in the background on a single static queue shared by every entity type.
  - `Future<void> syncPendingChanges()` keeps its signature. It now waits for that queue first.

- [ ] **Step 1: Write the failing tests**

In `test/data/sync/base_entity_sync_coordinator_test.dart`:

Add `import 'dart:async';` as the first line, followed by a blank line.

Replace the whole `TestSyncEntity` class with:

```dart
class TestSyncEntity {
  final String id;
  final EntitySyncMetadata syncMetadata;
  final DateTime? updatedAt;

  const TestSyncEntity({
    required this.id,
    required this.syncMetadata,
    this.updatedAt,
  });

  TestSyncEntity copyWith({
    String? id,
    EntitySyncMetadata? syncMetadata,
    DateTime? updatedAt,
  }) {
    return TestSyncEntity(
      id: id ?? this.id,
      syncMetadata: syncMetadata ?? this.syncMetadata,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
```

In `TestEntitySyncCoordinator`, replace:

```dart
  final List<String> pendingDeleteIds = <String>[];
```

with:

```dart
  final List<String> pendingDeleteIds = <String>[];

  /// When set, every remote upsert waits for it, so a test can look at the
  /// state while an upload is in flight.
  Completer<void>? upsertGate;

  /// Same as [upsertGate], for remote deletes.
  Completer<void>? deleteGate;
```

Replace:

```dart
  @override
  EntitySyncMetadata getSyncMetadata(TestSyncEntity entity) =>
      entity.syncMetadata;
```

with:

```dart
  @override
  EntitySyncMetadata getSyncMetadata(TestSyncEntity entity) =>
      entity.syncMetadata;

  @override
  DateTime getUpdatedAt(TestSyncEntity entity) =>
      entity.updatedAt ?? DateTime.utc(2026);
```

Replace:

```dart
  @override
  Future<TestSyncEntity> upsertRemote(TestSyncEntity entity) async {
    remoteUpsertCalls.add(entity.id);

    if (remoteUpsertFailures.contains(entity.id)) {
```

with:

```dart
  @override
  Future<TestSyncEntity> upsertRemote(TestSyncEntity entity) async {
    remoteUpsertCalls.add(entity.id);

    final Completer<void>? gate = upsertGate;
    if (gate != null) {
      await gate.future;
    }

    if (remoteUpsertFailures.contains(entity.id)) {
```

Replace:

```dart
    remoteDeleteCalls.add(localId);

    if (remoteDeleteFailures.contains(localId)) {
```

with:

```dart
    remoteDeleteCalls.add(localId);

    final Completer<void>? gate = deleteGate;
    if (gate != null) {
      await gate.future;
    }

    if (remoteDeleteFailures.contains(localId)) {
```

In test `'persistAdded skips remote push when metadata is localOnly'` replace:

```dart
          syncMetadata: EntitySyncMetadata(status: SyncStatus.localOnly),
        ),
      );

      expect(
        localOnlyCoordinator.remoteUpsertCalls,
```

with:

```dart
          syncMetadata: EntitySyncMetadata(status: SyncStatus.localOnly),
        ),
      );
      // Uploads run in the background; give one the chance to start.
      await pumpEventQueue();

      expect(
        localOnlyCoordinator.remoteUpsertCalls,
```

In test `'persistAdded still pushes when metadata is pendingUpload'` replace:

```dart
          id: 'normal-entity',
          syncMetadata: EntitySyncMetadata(status: SyncStatus.localOnly),
        ),
      );

      // Base TestCoordinator's buildAddedLocalEntity rewrites status to
```

with:

```dart
          id: 'normal-entity',
          syncMetadata: EntitySyncMetadata(status: SyncStatus.localOnly),
        ),
      );
      // The upload runs in the background; let it finish.
      await pumpEventQueue();

      // Base TestCoordinator's buildAddedLocalEntity rewrites status to
```

In test `'persistUpdated skips remote push when metadata is localOnly'` replace:

```dart
        );

        expect(localOnlyCoordinator.remoteUpsertCalls, isEmpty);
        expect(localOnlyCoordinator.pendingUpdateIds, isEmpty);
```

with:

```dart
        );
        await pumpEventQueue();

        expect(localOnlyCoordinator.remoteUpsertCalls, isEmpty);
        expect(localOnlyCoordinator.pendingUpdateIds, isEmpty);
```

Append this group as the last statement inside `main()`, after the closing `});` of `group('localOnly write-through guard', ...)`:

```dart
  group('background write-through', () {
    const Duration returnsWithin = Duration(seconds: 1);
    final DateTime firstWrite = DateTime(2026, 12, 2, 9);

    TestSyncEntity entity(String id) => TestSyncEntity(
      id: id,
      syncMetadata: const EntitySyncMetadata(status: SyncStatus.localOnly),
      updatedAt: firstWrite,
    );

    /// A gate the test opens itself; always opened at tear-down so a failed
    /// assertion cannot leave the shared upload queue blocked.
    Completer<void> gate() {
      final Completer<void> completer = Completer<void>();
      addTearDown(() {
        if (!completer.isCompleted) completer.complete();
      });
      return completer;
    }

    test(
      'persistAdded returns once the row is stored, before the upload finishes',
      () async {
        final Completer<void> upload = gate();
        coordinator.upsertGate = upload;

        await coordinator.persistAdded(entity('entity-1')).timeout(returnsWithin);

        expect(
          coordinator.localStore['entity-1']!.syncMetadata.status,
          SyncStatus.pendingUpload,
        );
        await pumpEventQueue();
        expect(coordinator.remoteUpsertCalls, <String>['entity-1']);
        expect(coordinator.syncedIds, isEmpty);

        upload.complete();
        await pumpEventQueue();

        expect(coordinator.syncedIds, <String>['entity-1']);
        expect(
          coordinator.localStore['entity-1']!.syncMetadata.status,
          SyncStatus.synced,
        );
      },
    );

    test('persistUpdated returns before the upload finishes', () async {
      coordinator.localStore['entity-1'] = TestSyncEntity(
        id: 'entity-1',
        syncMetadata: const EntitySyncMetadata(
          status: SyncStatus.synced,
          serverId: 'server-entity-1',
        ),
        updatedAt: firstWrite,
      );
      final Completer<void> upload = gate();
      coordinator.upsertGate = upload;

      await coordinator
          .persistUpdated(
            TestSyncEntity(
              id: 'entity-1',
              syncMetadata: const EntitySyncMetadata(
                status: SyncStatus.pendingUpdate,
                serverId: 'server-entity-1',
              ),
              updatedAt: firstWrite.add(const Duration(minutes: 1)),
            ),
          )
          .timeout(returnsWithin);

      expect(coordinator.syncedIds, isEmpty);

      upload.complete();
      await pumpEventQueue();

      expect(coordinator.syncedIds, <String>['entity-1']);
    });

    test('persistDeleted returns before the remote delete finishes', () async {
      coordinator.localStore['entity-1'] = const TestSyncEntity(
        id: 'entity-1',
        syncMetadata: EntitySyncMetadata(
          status: SyncStatus.synced,
          serverId: 'server-entity-1',
        ),
      );
      final Completer<void> remoteDelete = gate();
      coordinator.deleteGate = remoteDelete;

      await coordinator.persistDeleted('entity-1').timeout(returnsWithin);

      expect(
        coordinator.localStore['entity-1']!.syncMetadata.status,
        SyncStatus.pendingDelete,
      );

      remoteDelete.complete();
      await pumpEventQueue();

      expect(coordinator.remoteDeleteCalls, <String>['entity-1']);
      expect(coordinator.localStore.containsKey('entity-1'), isFalse);
    });

    test('a failed upload leaves the row pending with the error', () async {
      coordinator = TestEntitySyncCoordinator(
        pendingSyncDeleteLocalDataSource: pendingDeleteDataSource,
        remoteUpsertFailures: const <String>{'entity-1'},
      );

      await coordinator.persistAdded(entity('entity-1'));
      await pumpEventQueue();

      final EntitySyncMetadata metadata =
          coordinator.localStore['entity-1']!.syncMetadata;
      expect(coordinator.syncedIds, isEmpty);
      expect(coordinator.pendingUploadIds, <String>['entity-1']);
      expect(metadata.status, SyncStatus.pendingUpload);
      expect(metadata.lastSyncError, contains('remote upsert failed'));
    });

    test(
      'markAsSynced is skipped when the row was edited during its upload',
      () async {
        final Completer<void> upload = gate();
        coordinator.upsertGate = upload;

        await coordinator.persistAdded(entity('entity-1')).timeout(returnsWithin);
        await pumpEventQueue();

        // The user edits the row while the first upload is in flight.
        coordinator.localStore['entity-1'] = coordinator.localStore['entity-1']!
            .copyWith(updatedAt: firstWrite.add(const Duration(seconds: 5)));

        upload.complete();
        await pumpEventQueue();

        expect(coordinator.remoteUpsertCalls, <String>['entity-1']);
        expect(coordinator.syncedIds, isEmpty);
        expect(
          coordinator.localStore['entity-1']!.syncMetadata.status,
          SyncStatus.pendingUpload,
        );
      },
    );

    test(
      'markAsSynced is skipped when the row was queued for delete during its upload',
      () async {
        final Completer<void> upload = gate();
        coordinator.upsertGate = upload;

        await coordinator.persistAdded(entity('entity-1')).timeout(returnsWithin);
        await pumpEventQueue();

        final TestSyncEntity stored = coordinator.localStore['entity-1']!;
        coordinator.localStore['entity-1'] = stored.copyWith(
          syncMetadata: stored.syncMetadata.copyWith(
            status: SyncStatus.pendingDelete,
          ),
        );

        upload.complete();
        await pumpEventQueue();

        expect(coordinator.syncedIds, isEmpty);
        expect(
          coordinator.localStore['entity-1']!.syncMetadata.status,
          SyncStatus.pendingDelete,
        );
      },
    );

    test('a failed upload does not bring back a row queued for delete', () async {
      coordinator = TestEntitySyncCoordinator(
        pendingSyncDeleteLocalDataSource: pendingDeleteDataSource,
        remoteUpsertFailures: const <String>{'entity-1'},
      );
      final Completer<void> upload = gate();
      coordinator.upsertGate = upload;

      await coordinator.persistAdded(entity('entity-1')).timeout(returnsWithin);
      await pumpEventQueue();

      final TestSyncEntity stored = coordinator.localStore['entity-1']!;
      coordinator.localStore['entity-1'] = stored.copyWith(
        syncMetadata: stored.syncMetadata.copyWith(
          status: SyncStatus.pendingDelete,
        ),
      );

      upload.complete();
      await pumpEventQueue();

      expect(coordinator.pendingUploadIds, isEmpty);
      expect(
        coordinator.localStore['entity-1']!.syncMetadata.status,
        SyncStatus.pendingDelete,
      );
    });

    test('uploads run one at a time, in the order the writes happened', () async {
      final Completer<void> first = gate();
      coordinator.upsertGate = first;

      await coordinator.persistAdded(entity('entity-1')).timeout(returnsWithin);
      await coordinator.persistAdded(entity('entity-2')).timeout(returnsWithin);
      await pumpEventQueue();

      expect(coordinator.remoteUpsertCalls, <String>['entity-1']);

      first.complete();
      await pumpEventQueue();

      expect(coordinator.remoteUpsertCalls, <String>['entity-1', 'entity-2']);
      expect(coordinator.syncedIds, <String>['entity-1', 'entity-2']);
    });

    test('syncPendingChanges waits for in-flight write-through uploads', () async {
      final Completer<void> upload = gate();
      coordinator.upsertGate = upload;

      await coordinator.persistAdded(entity('entity-1')).timeout(returnsWithin);
      await pumpEventQueue();

      bool syncFinished = false;
      final Future<void> sync = coordinator.syncPendingChanges().whenComplete(
        () => syncFinished = true,
      );
      await pumpEventQueue();

      expect(coordinator.remoteUpsertCalls, <String>['entity-1']);
      expect(syncFinished, isFalse);

      upload.complete();
      await sync;

      expect(syncFinished, isTrue);
    });

    test(
      'syncPendingChanges skips markAsSynced for a row edited during its push',
      () async {
        coordinator.localStore['entity-1'] = TestSyncEntity(
          id: 'entity-1',
          syncMetadata: const EntitySyncMetadata(
            status: SyncStatus.pendingUpload,
          ),
          updatedAt: firstWrite,
        );
        final Completer<void> upload = gate();
        coordinator.upsertGate = upload;

        final Future<void> sync = coordinator.syncPendingChanges();
        await pumpEventQueue();

        coordinator.localStore['entity-1'] = coordinator.localStore['entity-1']!
            .copyWith(updatedAt: firstWrite.add(const Duration(seconds: 5)));

        upload.complete();
        await sync;

        expect(coordinator.syncedIds, isEmpty);
        expect(
          coordinator.localStore['entity-1']!.syncMetadata.status,
          SyncStatus.pendingUpload,
        );
      },
    );
  });
```

In `test/data/datasources/local/workout_set_local_datasource_impl_test.dart` append this group as the last statement inside `main()`:

```dart
  group('WorkoutSetLocalDataSourceImpl updatedAt round trip', () {
    // BaseEntitySyncCoordinator compares the stored updatedAt with the
    // in-memory one to decide whether a row changed during its upload, so
    // the value must survive SQLite to the microsecond.
    test('getSetById returns the exact updatedAt that addSet stored', () async {
      final DateTime updatedAt = DateTime(2026, 12, 2, 9, 30, 15, 123, 456);

      await dataSource.addSet(
        buildSet(
          id: 'set-1',
          exerciseId: 'bench',
          date: baseDate,
          updatedAt: updatedAt,
        ),
      );

      final WorkoutSet? stored = await dataSource.getSetById('set-1');

      expect(stored, isNotNull);
      expect(stored!.updatedAt.isAtSameMomentAs(updatedAt), isTrue);
    });
  });
```

- [ ] **Step 2: Run tests to verify they fail**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter test test/data/sync/base_entity_sync_coordinator_test.dart test/data/datasources/local/workout_set_local_datasource_impl_test.dart
```

Expected in the `background write-through` group:
- the "returns before ..." tests and the ordering/waiting tests fail with `TimeoutException after 0:00:01.000000: Future not completed`;
- the "markAsSynced is skipped ..." tests fail with `Expected: empty  Actual: ['entity-1']`;
- "a failed upload does not bring back a row queued for delete" fails with `Expected: empty  Actual: ['entity-1']`.

The analyzer may warn that `getUpdatedAt` overrides nothing, which is expected at this point. The round-trip test passes already; it pins the assumption the new guard relies on.

- [ ] **Step 3: Write the implementation**

Replace the whole of `lib/data/sync/base_entity_sync_coordinator.dart` with:

```dart
import 'dart:async';

import '../../core/enums/sync_status.dart';
import '../../core/logging/app_logger.dart';
import '../../domain/entities/entity_sync_metadata.dart';
import '../../domain/entities/pending_sync_delete.dart';
import '../datasources/local/pending_sync_delete_local_datasource.dart';
import 'entity_sync_batch_failure.dart';
import 'entity_sync_descriptor.dart';

abstract class BaseEntitySyncCoordinator<T> {
  final PendingSyncDeleteLocalDataSource pendingSyncDeleteLocalDataSource;

  const BaseEntitySyncCoordinator({
    required this.pendingSyncDeleteLocalDataSource,
  });

  /// Background write-through uploads, chained so they reach the server in
  /// the order the local writes happened. One chain for every entity type:
  /// an exercise created just before a set that uses it is uploaded first,
  /// which keeps the server's foreign keys satisfied.
  static Future<void> _remoteWrites = Future<void>.value();

  bool get isRemoteSyncEnabled;

  EntitySyncDescriptor get descriptor;

  String getEntityId(T entity);

  EntitySyncMetadata getSyncMetadata(T entity);

  /// When [entity] was last changed locally. Compared before `markAsSynced`
  /// to tell whether the row changed while its upload was in flight.
  DateTime getUpdatedAt(T entity);

  T buildAddedLocalEntity(T entity, DateTime now);

  T buildUpdatedLocalEntity({
    required T entity,
    required T? existingLocal,
    required DateTime now,
  });

  Future<void> insertLocal(T entity);

  Future<void> updateLocal(T entity);

  Future<T?> getLocalById(String id);

  Future<void> deleteLocal(String id);

  Future<List<T>> getPendingSyncEntities();

  Future<T> upsertRemote(T entity);

  Future<void> deleteRemote({
    required String localId,
    required String? serverId,
  });

  Future<void> markAsSynced({
    required String localId,
    required String serverId,
    required DateTime syncedAt,
  });

  Future<void> markAsPendingUpload(
    String localId, {
    required String errorMessage,
  });

  Future<void> markAsPendingUpdate(
    String localId, {
    required String errorMessage,
  });

  Future<void> markAsPendingDelete(String localId);

  EntitySyncMetadata buildAddedSyncMetadata(
    EntitySyncMetadata currentMetadata,
  ) {
    return currentMetadata.copyWith(
      status: isRemoteSyncEnabled
          ? SyncStatus.pendingUpload
          : SyncStatus.localOnly,
      clearLastSyncError: true,
    );
  }

  EntitySyncMetadata buildUpdatedSyncMetadata({
    required EntitySyncMetadata incomingMetadata,
    required EntitySyncMetadata? existingLocalMetadata,
  }) {
    final wasPreviouslySynced = existingLocalMetadata?.isSynced ?? false;

    return EntitySyncMetadata(
      serverId: existingLocalMetadata?.serverId ?? incomingMetadata.serverId,
      status: isRemoteSyncEnabled
          ? (wasPreviouslySynced
                ? SyncStatus.pendingUpdate
                : SyncStatus.pendingUpload)
          : SyncStatus.localOnly,
      lastSyncedAt: existingLocalMetadata?.lastSyncedAt,
    );
  }

  /// Write-through entities whose metadata is `localOnly` (e.g. any write
  /// that intentionally opts out of remote sync) are already in their
  /// terminal state once the local insert lands. Pushing them anyway just
  /// produces an `AuthSyncException: unauthenticated` per row from the
  /// remote DTO's `user_id` check, spamming the logs with a failure that is
  /// by design and that the user has no way to act on. The next legitimate
  /// sync drains any rows that legitimately need to be uploaded.
  bool _shouldAttemptRemotePush(T localEntity) {
    return isRemoteSyncEnabled &&
        getSyncMetadata(localEntity).status != SyncStatus.localOnly;
  }

  /// Writes [entity] locally, then starts its upload in the background.
  /// Returns once the local insert has landed; the row stays
  /// `pendingUpload` until the upload marks it synced.
  Future<void> persistAdded(T entity) async {
    final localEntity = buildAddedLocalEntity(entity, DateTime.now());

    await insertLocal(localEntity);

    if (!_shouldAttemptRemotePush(localEntity)) {
      return;
    }

    final String localId = getEntityId(localEntity);
    _startRemoteWrite(
      () => _pushWrite(
        localEntity,
        operation: 'upload',
        markPending: (errorMessage) =>
            markAsPendingUpload(localId, errorMessage: errorMessage),
      ),
    );
  }

  /// Writes [entity] locally, then starts its upload in the background.
  /// Returns once the local update has landed.
  Future<void> persistUpdated(T entity) async {
    final existingLocal = await getLocalById(getEntityId(entity));
    final wasPreviouslySynced = existingLocal != null
        ? getSyncMetadata(existingLocal).isSynced
        : false;

    final localEntity = buildUpdatedLocalEntity(
      entity: entity,
      existingLocal: existingLocal,
      now: DateTime.now(),
    );

    await updateLocal(localEntity);

    if (!_shouldAttemptRemotePush(localEntity)) {
      return;
    }

    final String localId = getEntityId(localEntity);
    _startRemoteWrite(
      () => _pushWrite(
        localEntity,
        operation: 'update',
        markPending: (errorMessage) => wasPreviouslySynced
            ? markAsPendingUpdate(localId, errorMessage: errorMessage)
            : markAsPendingUpload(localId, errorMessage: errorMessage),
      ),
    );
  }

  /// Marks the row deleted locally (or removes a never-synced row), then
  /// flushes queued remote deletes in the background. Returns once the
  /// local change has landed.
  Future<void> persistDeleted(String id) async {
    final existingLocal = await getLocalById(id);
    if (existingLocal == null) {
      return;
    }

    if (_shouldQueueRemoteDelete(existingLocal)) {
      await pendingSyncDeleteLocalDataSource.enqueue(
        PendingSyncDelete(
          id: _buildDeleteOperationId(id),
          entityType: descriptor.entityType,
          localEntityId: id,
          serverEntityId: getSyncMetadata(existingLocal).serverId,
          createdAt: DateTime.now(),
        ),
      );

      await markAsPendingDelete(id);
    } else {
      await deleteLocal(id);
    }

    if (!isRemoteSyncEnabled) {
      return;
    }

    _startRemoteWrite(_flushPendingDeletesInBackground);
  }

  // ---------------------------------------------------------------------------
  // Pull (remote → local)
  // ---------------------------------------------------------------------------

  /// Fetches all remote rows for [userId] modified after [since] (or all rows
  /// when [since] is null) and upserts them into the local store.
  ///
  /// **Conflict rule — local wins when dirty, remote wins otherwise:**
  /// If the local copy of an entity has a pending sync modification
  /// (`hasPendingSync == true`), that offline change is preserved and the
  /// remote version is skipped.  This prevents a concurrent pull from
  /// silently discarding work the user did while offline.
  ///
  /// > **Single-device limitation (pre-GA):** Conflict detection relies on
  /// > matching the remote entity's ID to the local primary key.  When a
  /// > local entity's primary key differs from its server ID (i.e. it was
  /// > created offline and not yet pushed), a remote copy of the same entity
  /// > arriving via pull would be inserted as a new row rather than merged.
  /// > In practice this scenario only occurs during simultaneous multi-device
  /// > edits, which are out of scope for the current release.
  Future<List<T>> fetchSince({required String userId, DateTime? since});

  Future<void> pullRemoteChanges({
    required String userId,
    DateTime? since,
  }) async {
    if (!isRemoteSyncEnabled) {
      return;
    }

    final remoteEntities = await fetchSince(userId: userId, since: since);

    if (remoteEntities.isEmpty) {
      return;
    }

    AppLogger.info(
      'Pull: fetched ${remoteEntities.length} ${descriptor.entityLabel}(s) '
      'for userId=$userId since=${since?.toIso8601String() ?? 'epoch'}',
      category: 'sync',
    );

    // Build a set of server IDs that have pending local modifications so we
    // can skip them below (local wins over remote for dirty entities).
    final pendingEntities = await getPendingSyncEntities();
    final dirtyServerIds = pendingEntities
        .map((e) => getSyncMetadata(e).serverId)
        .whereType<String>()
        .toSet();

    int inserted = 0;
    int updated = 0;
    int skipped = 0;

    for (final remoteEntity in remoteEntities) {
      final remoteId = getEntityId(remoteEntity);

      // Local wins: preserve pending offline edits.
      if (dirtyServerIds.contains(remoteId)) {
        skipped++;
        continue;
      }

      final wasInserted = await persistRemotePulledRow(remoteEntity);
      if (wasInserted) {
        inserted++;
      } else {
        updated++;
      }
    }

    AppLogger.info(
      'Pull complete for ${descriptor.entityLabel}: '
      'inserted=$inserted updated=$updated skipped=$skipped',
      category: 'sync',
    );
  }

  /// Persists a single remote-pulled entity into local storage.
  ///
  /// Default behaviour: insert if no local row matches by id, otherwise
  /// update by id. Returns `true` when a row was inserted.
  ///
  /// Subclasses can override this hook to add reconciliation for secondary
  /// uniqueness constraints (e.g. `UNIQUE(name, owner)` on exercises and
  /// meals) that the by-id lookup does not detect.
  Future<bool> persistRemotePulledRow(T remote) async {
    final existing = await getLocalById(getEntityId(remote));
    if (existing != null) {
      await updateLocal(remote);
      return false;
    }
    await insertLocal(remote);
    return true;
  }

  Future<void> syncPendingChanges() async {
    if (!isRemoteSyncEnabled) {
      return;
    }

    // Let write-through uploads that are still in flight finish first, so
    // this push never races an older copy of the same row to the server.
    await _remoteWrites;

    final pendingEntities = await getPendingSyncEntities();
    final List<String> failedUpsertEntityIds = <String>[];

    for (final entity in pendingEntities) {
      if (getSyncMetadata(entity).status == SyncStatus.pendingDelete) {
        continue;
      }

      try {
        final remoteEntity = await upsertRemote(entity);
        await _markSyncedIfUnchanged(entity, remoteEntity);
      } catch (error, stackTrace) {
        failedUpsertEntityIds.add(getEntityId(entity));

        _logSyncFailure('push', getEntityId(entity), error, stackTrace);
        await _recordPushFailure(
          'push',
          getEntityId(entity),
          () => _markEntitySyncFailure(entity, errorMessage: error.toString()),
        );
      }
    }

    final List<String> failedDeleteEntityIds = await flushPendingDeletes();

    if (failedUpsertEntityIds.isNotEmpty || failedDeleteEntityIds.isNotEmpty) {
      throw EntitySyncBatchFailure(
        entityLabel: descriptor.entityLabel,
        failedUpsertEntityIds: failedUpsertEntityIds,
        failedDeleteEntityIds: failedDeleteEntityIds,
      );
    }
  }

  Future<List<String>> flushPendingDeletes() async {
    final operations = await pendingSyncDeleteLocalDataSource
        .getPendingByEntityType(descriptor.entityType);
    final List<String> failedDeleteEntityIds = <String>[];

    for (final operation in operations) {
      try {
        await deleteRemote(
          localId: operation.localEntityId,
          serverId: operation.serverEntityId,
        );

        await pendingSyncDeleteLocalDataSource.remove(operation.id);
        await deleteLocal(operation.localEntityId);
      } catch (error, stackTrace) {
        failedDeleteEntityIds.add(operation.localEntityId);

        _logSyncFailure('delete', operation.localEntityId, error, stackTrace);
        await pendingSyncDeleteLocalDataSource.markAttempted(
          operation.id,
          attemptedAt: DateTime.now(),
          errorMessage: error.toString(),
        );
      }
    }

    return failedDeleteEntityIds;
  }

  // ---------------------------------------------------------------------------
  // Background write-through
  // ---------------------------------------------------------------------------

  /// Starts [push] after every write-through upload queued before it,
  /// without making the caller wait: the local write has already landed,
  /// and the row stays pending until [push] marks it synced.
  ///
  /// This is not the startup fire-and-forget that KNOWN_ISSUES.md
  /// `#fire-and-forget-futures-in-startup-cause-race-conditions` forbids:
  /// - it runs after a user write, never during DI bootstrap, so nothing
  ///   reads state that is still being initialised;
  /// - [push] catches every error and leaves the row pending for the next
  ///   sync. The `catchError` below only keeps the chain alive if a later
  ///   change breaks that rule;
  /// - ordering is guarded twice: the chain keeps uploads in write order,
  ///   and [_markSyncedIfUnchanged] skips `markAsSynced` when the row moved
  ///   on while its upload was in flight.
  void _startRemoteWrite(Future<void> Function() push) {
    final Future<void> next = _remoteWrites.then((_) => push()).catchError((
      Object error,
      StackTrace stackTrace,
    ) {
      AppLogger.warning(
        'Background ${descriptor.entityLabel} write threw past its own '
        'error handling; the next sync retries it',
        category: 'sync',
        error: error,
        stackTrace: stackTrace,
      );
    });
    _remoteWrites = next;
    unawaited(next);
  }

  /// Uploads [pushed] and records the outcome. Never throws.
  Future<void> _pushWrite(
    T pushed, {
    required String operation,
    required Future<void> Function(String errorMessage) markPending,
  }) async {
    final String localId = getEntityId(pushed);

    try {
      final T remoteEntity = await upsertRemote(pushed);
      await _markSyncedIfUnchanged(pushed, remoteEntity);
    } catch (error, stackTrace) {
      _logSyncFailure(operation, localId, error, stackTrace);
      await _recordPushFailure(
        operation,
        localId,
        () => markPending(error.toString()),
      );
    }
  }

  /// Marks [pushed] synced unless the local row moved on while it was being
  /// uploaded: edited again (a different `updatedAt`), deleted, or queued
  /// for delete. Such a row keeps its pending status, so the next push
  /// uploads the newer copy.
  Future<void> _markSyncedIfUnchanged(T pushed, T remoteEntity) async {
    final String localId = getEntityId(pushed);
    final T? current = await getLocalById(localId);

    if (current == null ||
        getSyncMetadata(current).status == SyncStatus.pendingDelete ||
        !getUpdatedAt(current).isAtSameMomentAs(getUpdatedAt(pushed))) {
      AppLogger.info(
        'Skipped markAsSynced for ${descriptor.entityLabel} id=$localId: '
        'the row changed while its upload was in flight',
        category: 'sync',
      );
      return;
    }

    final EntitySyncMetadata remoteMetadata = getSyncMetadata(remoteEntity);
    await markAsSynced(
      localId: localId,
      serverId: remoteMetadata.serverId ?? getEntityId(remoteEntity),
      syncedAt: DateTime.now(),
    );
  }

  /// Records a failed upload on the row, unless the row was deleted, or
  /// queued for delete, while the upload was in flight: marking it pending
  /// again would bring it back on screen and upload it again. Never throws.
  Future<void> _recordPushFailure(
    String operation,
    String localId,
    Future<void> Function() markPending,
  ) async {
    try {
      final T? current = await getLocalById(localId);
      if (current == null ||
          getSyncMetadata(current).status == SyncStatus.pendingDelete) {
        return;
      }

      await markPending();
    } catch (error, stackTrace) {
      _logSyncFailure('$operation bookkeeping', localId, error, stackTrace);
    }
  }

  Future<void> _flushPendingDeletesInBackground() async {
    try {
      await flushPendingDeletes();
    } catch (error, stackTrace) {
      AppLogger.warning(
        'Background delete flush for ${descriptor.entityLabel} failed; '
        'the deletes stay queued for the next sync',
        category: 'sync',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Logs the *underlying* cause of a per-entity sync failure.
  ///
  /// The entity is re-queued for retry (so this is a recoverable warning,
  /// not an error), but without this the only signal that ever surfaced was
  /// the orchestrator's aggregate [EntitySyncBatchFailure], which lists IDs
  /// with no root cause — making server-side rejections (RLS, schema, FK)
  /// effectively undiagnosable from logs.
  void _logSyncFailure(
    String operation,
    String entityId,
    Object error,
    StackTrace stackTrace,
  ) {
    AppLogger.warning(
      'Sync $operation failed for ${descriptor.entityLabel} id=$entityId; '
      'entity re-queued for retry',
      category: 'sync',
      error: error,
      stackTrace: stackTrace,
    );
  }

  Future<void> _markEntitySyncFailure(
    T entity, {
    required String errorMessage,
  }) async {
    final localId = getEntityId(entity);
    final status = getSyncMetadata(entity).status;

    if (status == SyncStatus.pendingUpdate) {
      await markAsPendingUpdate(localId, errorMessage: errorMessage);
      return;
    }

    await markAsPendingUpload(localId, errorMessage: errorMessage);
  }

  bool _shouldQueueRemoteDelete(T entity) {
    final metadata = getSyncMetadata(entity);

    return metadata.serverId != null ||
        metadata.isSynced ||
        metadata.hasPendingSync;
  }

  String _buildDeleteOperationId(String localEntityId) {
    final timestamp = DateTime.now().microsecondsSinceEpoch;
    return '${descriptor.operationKey}_delete_${localEntityId}_$timestamp';
  }
}
```

Add a `getUpdatedAt` override to each concrete coordinator, directly after its `getSyncMetadata` override:

`lib/data/sync/workout_set_sync_coordinator_impl.dart`. After `  EntitySyncMetadata getSyncMetadata(WorkoutSet entity) => entity.syncMetadata;` insert:

```dart

  @override
  DateTime getUpdatedAt(WorkoutSet entity) => entity.updatedAt;
```

`lib/data/sync/exercise_sync_coordinator_impl.dart`. After `  EntitySyncMetadata getSyncMetadata(Exercise entity) => entity.syncMetadata;` insert:

```dart

  @override
  DateTime getUpdatedAt(Exercise entity) => entity.updatedAt;
```

`lib/data/sync/meal_sync_coordinator_impl.dart`. After `  EntitySyncMetadata getSyncMetadata(Meal entity) => entity.syncMetadata;` insert:

```dart

  @override
  DateTime getUpdatedAt(Meal entity) => entity.updatedAt;
```

`lib/data/sync/nutrition_log_sync_coordinator_impl.dart`. After the `getSyncMetadata(NutritionLog entity) =>` override (its body `entity.syncMetadata;` is on the next line), insert:

```dart

  @override
  DateTime getUpdatedAt(NutritionLog entity) => entity.updatedAt;
```

- [ ] **Step 4: Run the base tests to verify they pass**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter test test/data/sync/base_entity_sync_coordinator_test.dart test/data/datasources/local/workout_set_local_datasource_impl_test.dart
```

Expected: all pass.

- [ ] **Step 5: Run the concrete coordinator tests to see which now need to flush async work**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter test test/data/sync/
```

Expected: FAIL. These tests fail with `No matching calls` on the remote delete or on `markAttempted`, because the remote delete now runs after `persistDeleted*` returns:
- `delete marks synced row as pending delete before remote delete` in all four concrete files;
- `failed remote delete keeps queued delete for retry` in the meal and nutrition-log files.

- [ ] **Step 6: Flush async work in those tests and cover `getUpdatedAt`**

`test/data/sync/workout_set_sync_coordinator_impl_test.dart`. Replace:

```dart
      await coordinator.persistDeletedSet('set-1');

      verify(() => localDataSource.markAsPendingDelete('set-1')).called(1);
```

with:

```dart
      await coordinator.persistDeletedSet('set-1');
      // The remote delete runs in the background; let it finish.
      await pumpEventQueue();

      verify(() => localDataSource.markAsPendingDelete('set-1')).called(1);
```

and add, as the last statement inside `main()`:

```dart
  test('getUpdatedAt reads the set timestamp', () {
    expect(coordinator.getUpdatedAt(buildWorkoutSet(id: 'set-1')), baseDate);
  });
```

`test/data/sync/exercise_sync_coordinator_impl_test.dart`. Replace:

```dart
      await coordinator.persistDeletedExercise('exercise-1');

      verify(() => localDataSource.markAsPendingDelete('exercise-1')).called(1);
```

with:

```dart
      await coordinator.persistDeletedExercise('exercise-1');
      // The remote delete runs in the background; let it finish.
      await pumpEventQueue();

      verify(() => localDataSource.markAsPendingDelete('exercise-1')).called(1);
```

and add, as the last statement inside `main()`:

```dart
  test('getUpdatedAt reads the exercise timestamp', () {
    expect(
      coordinator.getUpdatedAt(buildExercise(id: 'exercise-1')),
      baseDate,
    );
  });
```

`test/data/sync/meal_sync_coordinator_impl_test.dart`. There are two places. In the test `delete marks synced row as pending delete before remote delete`, replace:

```dart
      await coordinator.persistDeletedMeal('meal-1');

      verify(() => localDataSource.markAsPendingDelete('meal-1')).called(1);
```

with:

```dart
      await coordinator.persistDeletedMeal('meal-1');
      // The remote delete runs in the background; let it finish.
      await pumpEventQueue();

      verify(() => localDataSource.markAsPendingDelete('meal-1')).called(1);
```

and in the test `failed remote delete keeps queued delete for retry` (4-space indentation) replace:

```dart
    await coordinator.persistDeletedMeal('meal-1');

    verify(() => localDataSource.markAsPendingDelete('meal-1')).called(1);
    verifyNever(() => localDataSource.deleteMeal('meal-1'));
```

with:

```dart
    await coordinator.persistDeletedMeal('meal-1');
    await pumpEventQueue();

    verify(() => localDataSource.markAsPendingDelete('meal-1')).called(1);
    verifyNever(() => localDataSource.deleteMeal('meal-1'));
```

and add, as the last statement inside `main()`:

```dart
  test('getUpdatedAt reads the meal timestamp', () {
    expect(coordinator.getUpdatedAt(buildMeal(id: 'meal-1')), baseDate);
  });
```

`test/data/sync/nutrition_log_sync_coordinator_impl_test.dart`. There are two places. In `delete marks synced row as pending delete before remote delete`, replace:

```dart
      await coordinator.persistDeletedLog('log-1');

      verify(() => localDataSource.markAsPendingDelete('log-1')).called(1);
```

with:

```dart
      await coordinator.persistDeletedLog('log-1');
      // The remote delete runs in the background; let it finish.
      await pumpEventQueue();

      verify(() => localDataSource.markAsPendingDelete('log-1')).called(1);
```

and in `failed remote delete keeps queued delete for retry` (4-space indentation) replace:

```dart
    await coordinator.persistDeletedLog('log-1');

    verify(() => localDataSource.markAsPendingDelete('log-1')).called(1);
    verifyNever(() => localDataSource.deleteLog('log-1'));
```

with:

```dart
    await coordinator.persistDeletedLog('log-1');
    await pumpEventQueue();

    verify(() => localDataSource.markAsPendingDelete('log-1')).called(1);
    verifyNever(() => localDataSource.deleteLog('log-1'));
```

and add, as the last statement inside `main()`:

```dart
  test('getUpdatedAt reads the log timestamp', () {
    expect(coordinator.getUpdatedAt(buildLog(id: 'log-1')), baseDate);
  });
```

- [ ] **Step 7: Run the sync tests to verify they pass**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter test test/data/sync/
```

Expected: all pass.

- [ ] **Step 8: Document background write-through**

In `CLAUDE.md` replace:

```markdown
- **Offline-first**: local writes are immediately committed; sync runs in the background.
```

with:

```markdown
- **Offline-first**: local writes are immediately committed; sync runs in the background. Write-through uploads do too: `BaseEntitySyncCoordinator.persistAdded/Updated/Deleted` return once the local write lands, and the upload runs behind it, one at a time in write order across all entity types. `markAsSynced` is skipped when the row changed while its upload was in flight, so the row stays pending and the next push sends the newer copy.
```

- [ ] **Step 9: Analyze and run the data and core suites**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter analyze
flutter test test/data test/core test/integration
```

Expected: no analyzer errors or warnings in the touched files; all tests pass. The repository tests mock the coordinators, so they are unaffected.

- [ ] **Step 10: Commit**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
dart format lib/data/sync/base_entity_sync_coordinator.dart lib/data/sync/workout_set_sync_coordinator_impl.dart lib/data/sync/exercise_sync_coordinator_impl.dart lib/data/sync/meal_sync_coordinator_impl.dart lib/data/sync/nutrition_log_sync_coordinator_impl.dart test/data/sync/base_entity_sync_coordinator_test.dart test/data/sync/workout_set_sync_coordinator_impl_test.dart test/data/sync/exercise_sync_coordinator_impl_test.dart test/data/sync/meal_sync_coordinator_impl_test.dart test/data/sync/nutrition_log_sync_coordinator_impl_test.dart test/data/datasources/local/workout_set_local_datasource_impl_test.dart
dart run tool/check_conventions.dart
git add lib/data/sync/base_entity_sync_coordinator.dart lib/data/sync/workout_set_sync_coordinator_impl.dart lib/data/sync/exercise_sync_coordinator_impl.dart lib/data/sync/meal_sync_coordinator_impl.dart lib/data/sync/nutrition_log_sync_coordinator_impl.dart test/data/sync/base_entity_sync_coordinator_test.dart test/data/sync/workout_set_sync_coordinator_impl_test.dart test/data/sync/exercise_sync_coordinator_impl_test.dart test/data/sync/meal_sync_coordinator_impl_test.dart test/data/sync/nutrition_log_sync_coordinator_impl_test.dart test/data/datasources/local/workout_set_local_datasource_impl_test.dart CLAUDE.md
git commit -m "$(cat <<'EOF'
perf(sync): upload write-through changes in the background

persistAdded/Updated/Deleted now return once the local write lands. The
upload runs behind it on one queue, in write order. markAsSynced is
skipped when the row changed or was deleted mid-upload, a failed upload
never revives a deleted row, and syncPendingChanges waits for in-flight
uploads before it pushes.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
EOF
)"
```

---

### Task 10: Muscle-stimulus rebuild in one transaction

**Files:**
- Modify: `lib/data/datasources/local/muscle_stimulus_local_datasource.dart`. The interface gets `replaceStimulusForUser` after `clearStimulusForUser`; the impl gets a method after `clearStimulusForUser`.
- Modify: `lib/domain/repositories/muscle_stimulus_repository.dart`. The interface gets the method after `clearStimulusForUser`.
- Modify: `lib/data/repositories/muscle_stimulus_repository_impl.dart`, adding the method after `clearStimulusForUser`.
- Modify: `lib/domain/usecases/muscle_stimulus/rebuild_muscle_stimulus_from_workout_history.dart`, replacing the write block in `call`.
- Modify: `test/integration/muscle_map_lifecycle_test.dart`, where the fake repository implements the new method.
- Test: `test/data/datasources/local/muscle_stimulus_local_datasource_impl_test.dart` (sqflite_ffi)
- Test: `test/data/repositories/muscle_stimulus_repository_impl_test.dart`
- Test: `test/domain/usecases/muscle_stimulus/rebuild_muscle_stimulus_from_workout_history_test.dart`

**Interfaces:**
- Consumes:
  - `MuscleStimulusModel.fromEntity(MuscleStimulus)` and `MuscleStimulusModel.toMap()`.
  - `DatabaseHelper.database`.
  - `RepositoryGuard.run`.
- Produces (contract):
  - `MuscleStimulusLocalDataSource.replaceStimulusForUser(String userId, List<MuscleStimulusModel> records)`, returning `Future<void>`.
  - `MuscleStimulusRepository.replaceStimulusForUser(String userId, List<MuscleStimulus> records)`, returning `Future<Either<Failure, void>>`.

- [ ] **Step 1: Write the failing datasource test (sqflite_ffi)**

In `test/data/datasources/local/muscle_stimulus_local_datasource_impl_test.dart` add `import 'package:fitness_tracker/core/errors/exceptions.dart';` directly after `import 'package:fitness_tracker/core/constants/database_tables.dart';`. Then append this group as the last statement inside `main()`:

```dart
  // ---------------------------------------------------------------------------
  // replaceStimulusForUser
  // ---------------------------------------------------------------------------

  group('replaceStimulusForUser', () {
    Future<Set<String>> storedIds() async {
      final rows = await database.query(DatabaseTables.muscleStimulus);
      return rows.map((r) => r[DatabaseTables.stimulusId] as String).toSet();
    }

    test("replaces the user's rows and leaves other users untouched", () async {
      await dataSource.upsertStimulus(
        buildStimulus(id: 'a-old-chest', ownerUserId: userA),
      );
      await dataSource.upsertStimulus(
        buildStimulus(
          id: 'a-old-back',
          ownerUserId: userA,
          muscleGroup: 'back',
          date: yesterday,
        ),
      );
      await dataSource.upsertStimulus(
        buildStimulus(id: 'b-chest', ownerUserId: userB),
      );

      await dataSource.replaceStimulusForUser(userA, <MuscleStimulusModel>[
        buildStimulus(id: 'a-new-chest', ownerUserId: userA, dailyStimulus: 9),
        buildStimulus(
          id: 'a-new-quads',
          ownerUserId: userA,
          muscleGroup: 'quads',
          date: twoDaysAgo,
        ),
      ]);

      expect(await storedIds(), <String>{'a-new-chest', 'a-new-quads', 'b-chest'});
      final rows = await database.query(
        DatabaseTables.muscleStimulus,
        where: '${DatabaseTables.stimulusId} = ?',
        whereArgs: <Object?>['a-new-chest'],
      );
      expect(
        (rows.single[DatabaseTables.stimulusDailyStimulus] as num).toDouble(),
        closeTo(9.0, 0.001),
      );
    });

    test('writes every row under the given user', () async {
      await dataSource.replaceStimulusForUser(userA, <MuscleStimulusModel>[
        buildStimulus(id: 'stray', ownerUserId: userB),
      ]);

      final rows = await database.query(DatabaseTables.muscleStimulus);
      expect(rows.single[DatabaseTables.ownerUserId], userA);
    });

    test('an empty list clears the user and nothing else', () async {
      await dataSource.upsertStimulus(
        buildStimulus(id: 'a-chest', ownerUserId: userA),
      );
      await dataSource.upsertStimulus(
        buildStimulus(id: 'b-chest', ownerUserId: userB),
      );

      await dataSource.replaceStimulusForUser(userA, <MuscleStimulusModel>[]);

      expect(await storedIds(), <String>{'b-chest'});
    });

    test('a failed insert rolls the whole replace back', () async {
      await dataSource.upsertStimulus(
        buildStimulus(id: 'a-old', ownerUserId: userA),
      );
      // Aborts the insert of one row in the middle of the batch.
      await database.execute(
        'CREATE TRIGGER reject_poison BEFORE INSERT ON '
        '${DatabaseTables.muscleStimulus} '
        "WHEN NEW.${DatabaseTables.stimulusId} = 'poison' "
        "BEGIN SELECT RAISE(ABORT, 'poisoned row'); END",
      );

      await expectLater(
        dataSource.replaceStimulusForUser(userA, <MuscleStimulusModel>[
          buildStimulus(id: 'a-new', ownerUserId: userA, muscleGroup: 'back'),
          buildStimulus(id: 'poison', ownerUserId: userA, muscleGroup: 'quads'),
        ]),
        throwsA(isA<CacheDatabaseException>()),
      );

      // Neither the delete nor the first insert survived.
      expect(await storedIds(), <String>{'a-old'});
    });
  });
```

- [ ] **Step 2: Run test to verify it fails**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter test test/data/datasources/local/muscle_stimulus_local_datasource_impl_test.dart
```

Expected: compilation fails with `The method 'replaceStimulusForUser' isn't defined for the type 'MuscleStimulusLocalDataSourceImpl'`.

- [ ] **Step 3: Implement the datasource method**

In `lib/data/datasources/local/muscle_stimulus_local_datasource.dart`, in the abstract `MuscleStimulusLocalDataSource`, replace:

```dart
  Future<void> clearStimulusForUser(String userId);
}
```

with:

```dart
  Future<void> clearStimulusForUser(String userId);

  /// Replaces every stimulus row owned by [userId] with [records], in one
  /// transaction: delete the user's rows, then batch-insert [records].
  /// A reader sees either the old projection or the new one, never a
  /// half-rebuilt table, and a failed insert leaves the old rows in place.
  /// Every row is written under [userId], whatever its model says. Takes an
  /// explicit [userId] like [clearStimulusForUser]; other users' rows are
  /// never touched.
  Future<void> replaceStimulusForUser(
    String userId,
    List<MuscleStimulusModel> records,
  );
}
```

That replacement targets the interface. It is the first occurrence of `Future<void> clearStimulusForUser(String userId);` followed by `}`. The impl's method has a body, so it does not match.

In `MuscleStimulusLocalDataSourceImpl`, after the closing `}` of the `clearStimulusForUser` override (the method that throws `'Failed to clear stimulus records for user: $e'`), insert:

```dart

  @override
  Future<void> replaceStimulusForUser(
    String userId,
    List<MuscleStimulusModel> records,
  ) async {
    try {
      final db = await databaseHelper.database;
      await db.transaction((Transaction txn) async {
        await txn.delete(
          DatabaseTables.muscleStimulus,
          where: '${DatabaseTables.ownerUserId} = ?',
          whereArgs: <Object?>[userId],
        );

        final Batch batch = txn.batch();
        for (final MuscleStimulusModel record in records) {
          batch.insert(DatabaseTables.muscleStimulus, <String, Object?>{
            ...record.toMap(),
            DatabaseTables.ownerUserId: userId,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
        await batch.commit(noResult: true);
      });
    } catch (e) {
      throw CacheDatabaseException(
        'Failed to replace stimulus records for user: $e',
      );
    }
  }
```

- [ ] **Step 4: Run test to verify it passes**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter test test/data/datasources/local/muscle_stimulus_local_datasource_impl_test.dart
```

Expected: all pass.

- [ ] **Step 5: Write the failing repository test**

In `test/data/repositories/muscle_stimulus_repository_impl_test.dart`, replace:

```dart
  setUpAll(() {
    registerFallbackValue(_stimulusModel);
    registerFallbackValue(_stimulusEntity);
  });
```

with:

```dart
  setUpAll(() {
    registerFallbackValue(_stimulusModel);
    registerFallbackValue(_stimulusEntity);
    registerFallbackValue(<MuscleStimulusModel>[]);
  });
```

Inside `group('MuscleStimulusRepositoryImpl', () { ... })`, after the closing `});` of `group('clearStimulusForUser', ...)`, add:

```dart

    group('replaceStimulusForUser', () {
      test('converts every entity and delegates in a single call', () async {
        when(
          () => mockDataSource.replaceStimulusForUser(_userId, any()),
        ).thenAnswer((_) async {});

        final result = await repository.replaceStimulusForUser(
          _userId,
          <MuscleStimulus>[_stimulusEntity],
        );

        expect(result.isRight(), isTrue);
        final List<MuscleStimulusModel> captured =
            verify(
                  () => mockDataSource.replaceStimulusForUser(
                    _userId,
                    captureAny(),
                  ),
                ).captured.single
                as List<MuscleStimulusModel>;
        expect(captured, hasLength(1));
        expect(captured.single.id, _stimulusEntity.id);
        expect(captured.single.ownerUserId, _userId);
        expect(captured.single.dailyStimulus, _stimulusEntity.dailyStimulus);
      });

      test('returns DatabaseFailure on exception', () async {
        when(
          () => mockDataSource.replaceStimulusForUser(_userId, any()),
        ).thenThrow(_dbException);

        final result = await repository.replaceStimulusForUser(
          _userId,
          <MuscleStimulus>[_stimulusEntity],
        );

        expect(result.isLeft(), isTrue);
        expect((result as Left).value, isA<DatabaseFailure>());
      });
    });
```

- [ ] **Step 6: Run test to verify it fails**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter test test/data/repositories/muscle_stimulus_repository_impl_test.dart
```

Expected: compilation fails with `The method 'replaceStimulusForUser' isn't defined for the type 'MuscleStimulusRepositoryImpl'`.

- [ ] **Step 7: Add the repository method (interface, impl, integration fake)**

In `lib/domain/repositories/muscle_stimulus_repository.dart` replace:

```dart
  Future<Either<Failure, void>> clearStimulusForUser(String userId);
}
```

with:

```dart
  Future<Either<Failure, void>> clearStimulusForUser(String userId);

  /// Replaces every stimulus record owned by [userId] with [records] in one
  /// transaction. Used by the full rebuild, so a reader never sees a
  /// half-rebuilt projection. Other users' records are never touched.
  Future<Either<Failure, void>> replaceStimulusForUser(
    String userId,
    List<MuscleStimulus> records,
  );
}
```

In `lib/data/repositories/muscle_stimulus_repository_impl.dart` replace the final:

```dart
  @override
  Future<Either<Failure, void>> clearStimulusForUser(String userId) {
    return RepositoryGuard.run(() async {
      await localDataSource.clearStimulusForUser(userId);
    });
  }
}
```

with:

```dart
  @override
  Future<Either<Failure, void>> clearStimulusForUser(String userId) {
    return RepositoryGuard.run(() async {
      await localDataSource.clearStimulusForUser(userId);
    });
  }

  @override
  Future<Either<Failure, void>> replaceStimulusForUser(
    String userId,
    List<MuscleStimulus> records,
  ) {
    return RepositoryGuard.run(() async {
      await localDataSource.replaceStimulusForUser(
        userId,
        records.map(MuscleStimulusModel.fromEntity).toList(),
      );
    });
  }
}
```

In `test/integration/muscle_map_lifecycle_test.dart`, in `FakeMuscleStimulusRepository`, replace:

```dart
  /// Primary store: userId → list of stimulus records written by [upsertStimulus].
```

with:

```dart
  /// Primary store: userId → list of stimulus records written by
  /// [replaceStimulusForUser] (the rebuild) or [upsertStimulus].
```

and replace:

```dart
  @override
  Future<Either<Failure, void>> clearStimulusForUser(String userId) async {
    _store.remove(userId);
    return const Right(null);
  }
```

with:

```dart
  @override
  Future<Either<Failure, void>> clearStimulusForUser(String userId) async {
    _store.remove(userId);
    return const Right(null);
  }

  @override
  Future<Either<Failure, void>> replaceStimulusForUser(
    String userId,
    List<MuscleStimulus> records,
  ) async {
    _store[userId] = List<MuscleStimulus>.of(records);
    return const Right(null);
  }
```

- [ ] **Step 8: Run tests to verify they pass**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter test test/data/repositories/muscle_stimulus_repository_impl_test.dart
```

Expected: all pass.

- [ ] **Step 9: Write the failing use-case tests**

In `test/domain/usecases/muscle_stimulus/rebuild_muscle_stimulus_from_workout_history_test.dart`:

Add `import 'package:fitness_tracker/core/errors/failures.dart';` directly after `import 'package:fitness_tracker/core/enums/data_source_preference.dart';`.

In `setUpAll`, after the existing `registerFallbackValue(MuscleStimulus(...));` call, add:

```dart
    registerFallbackValue(<MuscleStimulus>[]);
```

In `setUp`, replace:

```dart
    when(
      () => muscleStimulusRepository.clearStimulusForUser(testUserId),
    ).thenAnswer((_) async => const Right(null));

    when(() => muscleStimulusRepository.upsertStimulus(any())).thenAnswer((
      invocation,
    ) async {
      upsertedRecords.add(
        invocation.positionalArguments.first as MuscleStimulus,
      );
      return const Right(null);
    });
```

with:

```dart
    // The rebuild writes through one replace call; collect what it writes.
    when(
      () => muscleStimulusRepository.replaceStimulusForUser(testUserId, any()),
    ).thenAnswer((invocation) async {
      upsertedRecords.addAll(
        invocation.positionalArguments[1] as List<MuscleStimulus>,
      );
      return const Right(null);
    });
```

In the test `'rebuild clears stale today muscles while preserving historic load'` replace:

```dart
      // Must call the user-scoped clear, never the global clear
      verify(
        () => muscleStimulusRepository.clearStimulusForUser(testUserId),
      ).called(1);
      verifyNever(() => muscleStimulusRepository.clearAllStimulus());
```

with:

```dart
      // One user-scoped replace — never the global clear, never per-row
      // writes.
      verify(
        () =>
            muscleStimulusRepository.replaceStimulusForUser(testUserId, any()),
      ).called(1);
      verifyNever(() => muscleStimulusRepository.clearAllStimulus());
      verifyNever(() => muscleStimulusRepository.clearStimulusForUser(any()));
      verifyNever(() => muscleStimulusRepository.upsertStimulus(any()));
```

Replace the whole test `'does not touch clearStimulusForUser for a different userId'` with:

```dart
  test("does not touch another user's stimulus", () async {
    const otherUserId = 'user-other';

    await usecase(testUserId);

    verifyNever(
      () => muscleStimulusRepository.replaceStimulusForUser(otherUserId, any()),
    );
    verifyNever(
      () => muscleStimulusRepository.clearStimulusForUser(otherUserId),
    );
  });

  test('writes every rebuilt record in a single replace call', () async {
    final result = await usecase(testUserId);

    expect(result.isRight(), isTrue);
    final List<MuscleStimulus> written =
        verify(
              () => muscleStimulusRepository.replaceStimulusForUser(
                testUserId,
                captureAny(),
              ),
            ).captured.single
            as List<MuscleStimulus>;
    expect(written, isNotEmpty);
    expect(written.every((r) => r.ownerUserId == testUserId), isTrue);
    verifyNever(() => muscleStimulusRepository.upsertStimulus(any()));
  });

  test('with no workout history it replaces the user with nothing', () async {
    when(
      () => workoutSetRepository.getAllSets(
        sourcePreference: DataSourcePreference.localOnly,
      ),
    ).thenAnswer((_) async => const Right(<WorkoutSet>[]));

    final result = await usecase(testUserId);

    expect(result.isRight(), isTrue);
    verify(
      () => muscleStimulusRepository.replaceStimulusForUser(
        testUserId,
        any(that: isEmpty),
      ),
    ).called(1);
  });

  test('returns the failure when the replace fails', () async {
    when(
      () => muscleStimulusRepository.replaceStimulusForUser(testUserId, any()),
    ).thenAnswer((_) async => const Left(DatabaseFailure('disk full')));

    final result = await usecase(testUserId);

    expect(result.isLeft(), isTrue);
    expect(result.fold((f) => f.message, (_) => null), 'disk full');
  });
```

- [ ] **Step 10: Run test to verify it fails**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter test test/domain/usecases/muscle_stimulus/rebuild_muscle_stimulus_from_workout_history_test.dart
```

Expected: FAIL. The use case still calls `clearStimulusForUser` and `upsertStimulus`, which are no longer stubbed, so mocktail throws `type 'Null' is not a subtype of type 'Future<Either<Failure, void>>'`. The new `replaceStimulusForUser` verifications report `No matching calls`.

- [ ] **Step 11: Write the rebuild through one replace call**

In `lib/domain/usecases/muscle_stimulus/rebuild_muscle_stimulus_from_workout_history.dart` replace:

```dart
      return recordsResult.fold((failure) async => Left(failure), (
        records,
      ) async {
        // Clears only the current user's records, leaving other profiles intact.
        final clearResult = await muscleStimulusRepository.clearStimulusForUser(
          userId,
        );

        return clearResult.fold((failure) async => Left(failure), (_) async {
          for (final record in records) {
            final upsertResult = await muscleStimulusRepository.upsertStimulus(
              record,
            );
            if (upsertResult.isLeft()) {
              return upsertResult;
            }
          }

          return const Right(null);
        });
      });
```

with:

```dart
      return recordsResult.fold(
        (failure) async => Left(failure),
        // One transaction: clears only this user's rows (other profiles stay
        // intact) and writes the rebuilt ones. A year of history is one
        // write instead of thousands of awaited single-row inserts, and a
        // reader never sees a half-rebuilt table.
        (records) async =>
            muscleStimulusRepository.replaceStimulusForUser(userId, records),
      );
```

- [ ] **Step 12: Run the stimulus suites to verify they pass**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter test test/domain/usecases/muscle_stimulus/ test/data/repositories/muscle_stimulus_repository_impl_test.dart test/data/datasources/local/muscle_stimulus_local_datasource_impl_test.dart test/integration/ test/core/session/
```

Expected: all pass. `muscle_map_lifecycle_test` still finds rebuilt records under `stimulusFor(_userId)` and leaves the bystander's records alone.

- [ ] **Step 13: Analyze**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter analyze
```

Expected: no errors or warnings in the touched files.

- [ ] **Step 14: Commit**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
dart format lib/data/datasources/local/muscle_stimulus_local_datasource.dart lib/domain/repositories/muscle_stimulus_repository.dart lib/data/repositories/muscle_stimulus_repository_impl.dart lib/domain/usecases/muscle_stimulus/rebuild_muscle_stimulus_from_workout_history.dart test/data/datasources/local/muscle_stimulus_local_datasource_impl_test.dart test/data/repositories/muscle_stimulus_repository_impl_test.dart test/domain/usecases/muscle_stimulus/rebuild_muscle_stimulus_from_workout_history_test.dart test/integration/muscle_map_lifecycle_test.dart
dart run tool/check_conventions.dart
git add lib/data/datasources/local/muscle_stimulus_local_datasource.dart lib/domain/repositories/muscle_stimulus_repository.dart lib/data/repositories/muscle_stimulus_repository_impl.dart lib/domain/usecases/muscle_stimulus/rebuild_muscle_stimulus_from_workout_history.dart test/data/datasources/local/muscle_stimulus_local_datasource_impl_test.dart test/data/repositories/muscle_stimulus_repository_impl_test.dart test/domain/usecases/muscle_stimulus/rebuild_muscle_stimulus_from_workout_history_test.dart test/integration/muscle_map_lifecycle_test.dart
git commit -m "$(cat <<'EOF'
perf(stimulus): rebuild muscle stimulus in one transaction

The rebuild now writes through replaceStimulusForUser: delete the user's
rows and batch-insert the new ones in a single SQLite transaction. That
replaces thousands of awaited single-row inserts, and readers never see
a half-rebuilt table. Other users' rows are untouched.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
EOF
)"
```

---

### Task 11: Instant set logging (`WorkoutBloc`), local PR query, duplicate reload removed

**Files:**
- Modify: `lib/domain/usecases/workout_sets/get_exercise_personal_record.dart` (whole file)
- Modify: `lib/injection/modules/register_workout_module.dart:48-50`
- Modify: `lib/features/log/application/workout_bloc.dart`. Replace `_onAddWorkoutSet` (lines 143-193), the totals loop and return in `_computeInsight` (lines 261-331), and add helpers before `cachedWeeklySets` (line 333).
- Modify: `lib/app/listeners/app_domain_effects_listener.dart:39-44`
- Modify: `lib/features/log/presentation/widgets/log_exercise_tab.dart`. Change the effect listener (lines 104-111) and the end of `_handleLogSet` (lines 577-592).
- Modify (docs): `.claude/reference/bloc.md`, the "Write handler with effect" section
- Test (rewrite): `test/domain/usecases/workout_sets/get_exercise_personal_record_test.dart`
- Test: `test/features/log/application/workout_bloc_test.dart`
- Test: `test/app/listeners/app_domain_effects_listener_test.dart`
- Test: `test/features/log/widgets/log_exercise_tab_test.dart`

**Interfaces:**
- Consumes:
  - `WorkoutSetRepository.getSetsByExerciseId(String exerciseId, {DataSourcePreference sourcePreference = DataSourcePreference.localOnly})`, which returns `Future<Either<Failure, List<WorkoutSet>>>`. Its local branch runs `WorkoutSetLocalDataSource.getSetsByExerciseId`, the SQL `WHERE exercise_id = ?` plus owner scope (see contract note 1).
  - `AddWorkoutSet.call(WorkoutSet)`, which returns `Future<Either<Failure, void>>`. Unchanged.
  - `UpdateWorkoutSet` and `DeleteWorkoutSet` stay as they are and are not touched; History keeps using them.
- Produces:
  - `const GetExercisePersonalRecord(this.repository)`.
  - `static bool GetExercisePersonalRecord.beats(WorkoutSet candidate, WorkoutSet? record)`.
  - `WorkoutBloc` add flow:
    1. It emits the optimistic `WorkoutLoaded` first and never emits `WorkoutLoading`.
    2. On success it emits the reloaded `WorkoutLoaded`, then `WorkoutLoggedEffect`.
    3. On failure it emits `WorkoutError` plus `WorkoutMutationFailedEffect`, then the reverted `WorkoutLoaded`.

- [ ] **Step 1: Write the failing personal-record test**

Replace the whole of `test/domain/usecases/workout_sets/get_exercise_personal_record_test.dart` with:

```dart
import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/enums/data_source_preference.dart';
import 'package:fitness_tracker/core/errors/failures.dart';
import 'package:fitness_tracker/domain/entities/workout_set.dart';
import 'package:fitness_tracker/domain/repositories/workout_set_repository.dart';
import 'package:fitness_tracker/domain/usecases/workout_sets/get_exercise_personal_record.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockWorkoutSetRepository extends Mock implements WorkoutSetRepository {}

void main() {
  late _MockWorkoutSetRepository repository;
  late GetExercisePersonalRecord usecase;

  WorkoutSet set({
    required String id,
    required double weight,
    required int reps,
  }) {
    return WorkoutSet(
      id: id,
      exerciseId: 'ex-1',
      reps: reps,
      weight: weight,
      intensity: 3,
      date: DateTime(2026, 1, 1),
      createdAt: DateTime(2026, 1, 1),
    );
  }

  void stubSets(Either<Failure, List<WorkoutSet>> result) {
    when(
      () => repository.getSetsByExerciseId(
        'ex-1',
        sourcePreference: DataSourcePreference.localOnly,
      ),
    ).thenAnswer((_) async => result);
  }

  setUp(() {
    repository = _MockWorkoutSetRepository();
    usecase = GetExercisePersonalRecord(repository);
  });

  test('returns null when no sets exist for exercise', () async {
    stubSets(const Right<Failure, List<WorkoutSet>>([]));

    final result = await usecase('ex-1');

    expect(result, const Right<Failure, WorkoutSet?>(null));
  });

  test('picks set with the heaviest weight', () async {
    stubSets(
      Right(<WorkoutSet>[
        set(id: 's1', weight: 80, reps: 10),
        set(id: 's2', weight: 100, reps: 5),
        set(id: 's3', weight: 90, reps: 12),
      ]),
    );

    final result = await usecase('ex-1');

    expect(result.getOrElse(() => null)?.id, 's2');
  });

  test('breaks weight tie by higher reps', () async {
    stubSets(
      Right(<WorkoutSet>[
        set(id: 's1', weight: 100, reps: 5),
        set(id: 's2', weight: 100, reps: 8),
        set(id: 's3', weight: 100, reps: 6),
      ]),
    );

    final result = await usecase('ex-1');

    expect(result.getOrElse(() => null)?.id, 's2');
  });

  test('propagates repository failure', () async {
    stubSets(const Left(DatabaseFailure('boom')));

    final result = await usecase('ex-1');

    expect(result.isLeft(), isTrue);
    expect(result.fold((f) => f.message, (_) => null), 'boom');
  });

  test("reads only this exercise's sets, from the phone", () async {
    stubSets(const Right<Failure, List<WorkoutSet>>([]));

    await usecase('ex-1');

    verify(
      () => repository.getSetsByExerciseId(
        'ex-1',
        sourcePreference: DataSourcePreference.localOnly,
      ),
    ).called(1);
    verifyNoMoreInteractions(repository);
  });

  group('beats', () {
    test('any set beats no record', () {
      expect(
        GetExercisePersonalRecord.beats(set(id: 'a', weight: 20, reps: 1), null),
        isTrue,
      );
    });

    test('a heavier set wins whatever the reps', () {
      expect(
        GetExercisePersonalRecord.beats(
          set(id: 'a', weight: 101, reps: 1),
          set(id: 'b', weight: 100, reps: 12),
        ),
        isTrue,
      );
      expect(
        GetExercisePersonalRecord.beats(
          set(id: 'a', weight: 99, reps: 20),
          set(id: 'b', weight: 100, reps: 1),
        ),
        isFalse,
      );
    });

    test('at the same weight only more reps win', () {
      final WorkoutSet record = set(id: 'b', weight: 100, reps: 5);

      expect(
        GetExercisePersonalRecord.beats(
          set(id: 'a', weight: 100, reps: 6),
          record,
        ),
        isTrue,
      );
      expect(
        GetExercisePersonalRecord.beats(
          set(id: 'a', weight: 100, reps: 5),
          record,
        ),
        isFalse,
      );
    });
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter test test/domain/usecases/workout_sets/get_exercise_personal_record_test.dart
```

Expected: compilation fails with `Required named parameter 'sourcePreferenceResolver' must be provided.` and `Member not found: 'beats'`.

- [ ] **Step 3: Make the personal record a local, single-exercise read**

Replace the whole of `lib/domain/usecases/workout_sets/get_exercise_personal_record.dart` with:

```dart
import 'package:dartz/dartz.dart';

import '../../../core/errors/failures.dart';
import '../../entities/workout_set.dart';
import '../../repositories/workout_set_repository.dart';

/// Returns the user's personal-record set for the given exercise: the set
/// with the heaviest [WorkoutSet.weight] ever logged, tie-broken by higher
/// [WorkoutSet.reps]. Returns `Right(null)` if no sets exist for the exercise.
///
/// Reads the phone's copy only: one SQLite query for this exercise's sets
/// (`WHERE exercise_id = ?`, owner-scoped — the repository's default
/// `DataSourcePreference.localOnly`). It never loads the full history or
/// waits on the server.
class GetExercisePersonalRecord {
  final WorkoutSetRepository repository;

  const GetExercisePersonalRecord(this.repository);

  /// Whether [candidate] would replace [record] as the personal record:
  /// heavier wins; at the same weight, more reps win.
  static bool beats(WorkoutSet candidate, WorkoutSet? record) {
    if (record == null) return true;
    if (candidate.weight != record.weight) {
      return candidate.weight > record.weight;
    }
    return candidate.reps > record.reps;
  }

  Future<Either<Failure, WorkoutSet?>> call(String exerciseId) async {
    final result = await repository.getSetsByExerciseId(exerciseId);
    return result.map((sets) {
      WorkoutSet? best;
      for (final WorkoutSet set in sets) {
        if (beats(set, best)) best = set;
      }
      return best;
    });
  }
}
```

In `lib/injection/modules/register_workout_module.dart` replace:

```dart
  sl.registerLazySingleton(
    () => GetExercisePersonalRecord(sl(), sourcePreferenceResolver: sl()),
  );
```

with:

```dart
  sl.registerLazySingleton(() => GetExercisePersonalRecord(sl()));
```

- [ ] **Step 4: Run test to verify it passes**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter test test/domain/usecases/workout_sets/
```

Expected: all pass.

- [ ] **Step 5: Write the failing WorkoutBloc tests**

In `test/features/log/application/workout_bloc_test.dart`:

Add `import 'dart:async';` as the first line, followed by a blank line.

Replace the whole `blocTest` named `'emits loading then loaded when add workout set succeeds'` with:

```dart
    blocTest<WorkoutBloc, WorkoutState>(
      'add shows the set at once, then the reloaded week — never WorkoutLoading',
      build: () {
        when(
          () => mockAddWorkoutSet(workoutSet),
        ).thenAnswer((_) async => const Right(null));

        when(
          () => mockCalculateMuscleStimulus.calculateForSet(
            exerciseId: workoutSet.exerciseId,
            sets: 1,
            intensity: workoutSet.intensity,
          ),
        ).thenAnswer((_) async => const Right({'chest': 5.0, 'triceps': 3.0}));

        when(
          () => mockGetWeeklySets(),
        ).thenAnswer((_) async => Right(weeklySets));

        _addSetEffectFuture = bloc.effects.first;
        return bloc;
      },
      act: (bloc) => bloc.add(AddWorkoutSetEvent(workoutSet)),
      expect: () => [
        WorkoutLoaded([workoutSet]),
        WorkoutLoaded(weeklySets),
      ],
      verify: (_) async {
        expect(bloc.cachedWeeklySets, weeklySets);

        final effect = await _addSetEffectFuture;
        expect(effect, isA<WorkoutLoggedEffect>());

        final loggedEffect = effect as WorkoutLoggedEffect;
        expect(loggedEffect.message, AppStrings.setLogged);
        expect(loggedEffect.affectedMuscles, containsAll(['chest', 'triceps']));
      },
    );
```

Replace the whole `blocTest` named `'emits error when add workout set fails'` with:

```dart
    blocTest<WorkoutBloc, WorkoutState>(
      'a failed add surfaces the error, then takes the set back out',
      build: () {
        when(() => mockAddWorkoutSet(workoutSet)).thenAnswer(
          (_) async => const Left(DatabaseFailure('Failed to save set')),
        );
        return bloc;
      },
      act: (bloc) => bloc.add(AddWorkoutSetEvent(workoutSet)),
      expect: () => [
        WorkoutLoaded([workoutSet]),
        const WorkoutError('Failed to save set'),
        const WorkoutLoaded(<WorkoutSet>[]),
      ],
      verify: (_) {
        verifyNever(() => mockGetWeeklySets());
      },
    );
```

Replace the whole `test` named `'emits WorkoutMutationFailedEffect alongside WorkoutError on failure'` with:

```dart
    test(
      'emits WorkoutMutationFailedEffect on failure and ends on the reverted list',
      () async {
        when(() => mockAddWorkoutSet(workoutSet)).thenAnswer(
          (_) async => const Left(DatabaseFailure('db write failed')),
        );

        final effectFuture = bloc.effects.first;
        bloc.add(AddWorkoutSetEvent(workoutSet));

        final effect = await effectFuture;
        expect(effect, isA<WorkoutMutationFailedEffect>());
        expect(
          (effect as WorkoutMutationFailedEffect).message,
          'db write failed',
        );
        expect(bloc.state, const WorkoutLoaded(<WorkoutSet>[]));
      },
    );
```

Inside `group('WorkoutBloc', () { ... })`, after the test `'clear insight emits WorkoutLoaded without insight'`, add:

```dart
    group('optimistic add with an exercise selected', () {
      final WorkoutSet heavierSet = WorkoutSet(
        id: 'set-3',
        exerciseId: 'exercise-1',
        reps: 3,
        weight: 110,
        intensity: 3,
        date: todayMidnight,
        createdAt: todayMidnight,
      );

      Future<void> loadWeekAndSelectBench() async {
        when(
          () => mockGetExercisePersonalRecord('exercise-1'),
        ).thenAnswer((_) async => Right<Failure, WorkoutSet?>(personalRecordSet));
        when(() => mockGetMuscleVisualData(TimePeriod.week)).thenAnswer(
          (_) async => Right<Failure, Map<String, MuscleVisualData>>(
            <String, MuscleVisualData>{
              'chest': visual(muscle: 'chest', intensity: 0.55),
            },
          ),
        );
        when(
          () => mockGetWeeklySets(),
        ).thenAnswer((_) async => Right(weeklySets));

        bloc.add(const LoadWeeklySetsEvent());
        await Future<void>.delayed(Duration.zero);
        bloc.add(SelectExerciseForInsightEvent(exercise));
        await Future<void>.delayed(Duration.zero);
      }

      test(
        'shows the set, the new count and the new PR before the write lands',
        () async {
          await loadWeekAndSelectBench();
          final Completer<Either<Failure, void>> write =
              Completer<Either<Failure, void>>();
          when(
            () => mockAddWorkoutSet(heavierSet),
          ).thenAnswer((_) => write.future);

          bloc.add(AddWorkoutSetEvent(heavierSet));
          await Future<void>.delayed(Duration.zero);

          final WorkoutLoaded shown = bloc.state as WorkoutLoaded;
          expect(shown.weeklySets, <WorkoutSet>[heavierSet, ...weeklySets]);
          final ExerciseInsight insight = shown.selectedInsight!;
          expect(insight.personalRecord, heavierSet);
          expect(insight.setsToday, 3);
          expect(insight.volumeTodayKg, 80 * 10 + 80 * 8 + 110 * 3);
          expect(insight.muscles, hasLength(1));

          // Finish the write so the handler completes before tear-down.
          write.complete(const Left(DatabaseFailure('test finished')));
          await Future<void>.delayed(Duration.zero);
        },
      );

      test('a lighter set keeps the existing PR', () async {
        await loadWeekAndSelectBench();
        final Completer<Either<Failure, void>> write =
            Completer<Either<Failure, void>>();
        when(() => mockAddWorkoutSet(workoutSet)).thenAnswer((_) => write.future);

        bloc.add(AddWorkoutSetEvent(workoutSet));
        await Future<void>.delayed(Duration.zero);

        final WorkoutLoaded shown = bloc.state as WorkoutLoaded;
        expect(shown.selectedInsight!.personalRecord, personalRecordSet);

        write.complete(const Left(DatabaseFailure('test finished')));
        await Future<void>.delayed(Duration.zero);
      });

      test('a failed add restores the previous PR and count', () async {
        await loadWeekAndSelectBench();
        when(() => mockAddWorkoutSet(heavierSet)).thenAnswer(
          (_) async => const Left(DatabaseFailure('disk full')),
        );

        bloc.add(AddWorkoutSetEvent(heavierSet));
        await Future<void>.delayed(Duration.zero);

        final WorkoutLoaded shown = bloc.state as WorkoutLoaded;
        expect(shown.weeklySets, weeklySets);
        final ExerciseInsight insight = shown.selectedInsight!;
        expect(insight.personalRecord, personalRecordSet);
        expect(insight.setsToday, 2);
        expect(insight.volumeTodayKg, 80 * 10 + 80 * 8);
        expect(insight.muscles, hasLength(1));
      });
    });
```

- [ ] **Step 6: Run test to verify it fails**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter test test/features/log/application/workout_bloc_test.dart
```

Expected: FAIL. The two add `blocTest`s fail because the actual sequence starts with `Instance of 'WorkoutLoading'`. The optimistic tests fail with `type 'WorkoutLoading' is not a subtype of type 'WorkoutLoaded'` or `type 'WorkoutError' is not a subtype of type 'WorkoutLoaded'`. The effect test fails on the final `bloc.state` expectation.

- [ ] **Step 7: Make add optimistic in WorkoutBloc**

In `lib/features/log/application/workout_bloc.dart`, replace the whole `_onAddWorkoutSet` method, from `  Future<void> _onAddWorkoutSet(` through its closing `  }` before `  Future<void> _onLoadWeeklySets(`, with:

```dart
  Future<void> _onAddWorkoutSet(
    AddWorkoutSetEvent event,
    Emitter<WorkoutState> emit,
  ) async {
    final WorkoutSet newSet = event.workoutSet;
    final ExerciseInsight? insightBefore = _shownInsight;
    final WorkoutSet? recordBefore = insightBefore?.personalRecord;
    final bool isNewRecord =
        insightBefore != null &&
        insightBefore.exerciseId == newSet.exerciseId &&
        GetExercisePersonalRecord.beats(newSet, recordBefore);

    // Show the set straight away. No WorkoutLoading: the list, the count and
    // the PR badge stay on screen while the write runs behind them.
    _cachedWeeklySets = <WorkoutSet>[newSet, ..._cachedWeeklySets];
    emit(
      WorkoutLoaded(
        _cachedWeeklySets,
        selectedInsight: _withLocalTotals(
          insightBefore,
          personalRecord: isNewRecord ? newSet : recordBefore,
        ),
      ),
    );

    // addWorkoutSet saves the set and runs a full muscle-stimulus rebuild so
    // that every date's rolling weekly load (including today's) reflects the
    // newly-logged set, regardless of which date it was logged to.
    final addResult = await addWorkoutSet(newSet);

    await addResult.fold(
      (failure) async {
        // Take the set back out by id rather than restoring a snapshot, so a
        // set logged while this write ran stays on screen.
        final ExerciseInsight? shownInsight = _shownInsight;
        _cachedWeeklySets = _cachedWeeklySets
            .where((WorkoutSet set) => set.id != newSet.id)
            .toList();

        // WorkoutError surfaces the message (the Log tab shows it as a
        // snackbar); the reverted WorkoutLoaded right after puts the list
        // back on screen.
        emit(WorkoutError(failure.message));
        emitEffect(WorkoutMutationFailedEffect(failure.message));
        emit(
          WorkoutLoaded(
            _cachedWeeklySets,
            selectedInsight: _withLocalTotals(
              shownInsight,
              personalRecord: shownInsight?.personalRecord?.id == newSet.id
                  ? recordBefore
                  : shownInsight?.personalRecord,
            ),
          ),
        );
      },
      (_) async {
        // Derive which muscles the exercise targets for the UI notification.
        // The actual stimulus update is handled by the rebuild inside
        // AddWorkoutSet, so no separate DB write is needed here.
        final stimulusResult = await calculateMuscleStimulus.calculateForSet(
          exerciseId: newSet.exerciseId,
          sets: 1,
          intensity: newSet.intensity,
        );

        final affectedMuscles = stimulusResult.fold((failure) {
          AppLogger.warning(
            'calculateMuscleStimulus failed: ${failure.message}',
            category: 'workout',
          );
          return <String>[];
        }, (muscleStimuli) => muscleStimuli.keys.toList());

        final hadNoMuscleMapping = affectedMuscles.isEmpty;
        final message = hadNoMuscleMapping
            ? AppStrings.setLoggedNoMuscleMapping
            : AppStrings.setLogged;

        // The authoritative reload (no loading state). It is also the only
        // weekly reload after a log: AppDomainEffectsListener no longer
        // dispatches a second RefreshWeeklySetsEvent for WorkoutLoggedEffect.
        await _loadWeeklySetsData(emit);

        emitEffect(
          WorkoutLoggedEffect(
            message: message,
            affectedMuscles: affectedMuscles,
            hadNoMuscleMapping: hadNoMuscleMapping,
          ),
        );
      },
    );
  }
```

In `_computeInsight` replace:

```dart
    final now = DateTime.now();
    int setsToday = 0;
    double volumeTodayKg = 0;
    for (final set in weeklySets) {
      if (set.exerciseId != exercise.id) continue;
      if (!WeekDateUtils.isSameDay(set.date, now)) continue;
      setsToday += 1;
      volumeTodayKg += set.weight * set.reps;
    }

```

with:

```dart
    final ({int sets, double volumeKg}) today = _todayTotals(
      exercise.id,
      weeklySets,
    );

```

and replace:

```dart
      setsToday: setsToday,
      volumeTodayKg: volumeTodayKg,
```

with:

```dart
      setsToday: today.sets,
      volumeTodayKg: today.volumeKg,
```

Replace:

```dart
  List<WorkoutSet> get cachedWeeklySets => _cachedWeeklySets;
```

with:

```dart
  /// The insight on screen right now, if any.
  ExerciseInsight? get _shownInsight {
    final WorkoutState current = state;
    return current is WorkoutLoaded ? current.selectedInsight : null;
  }

  /// [insight] with today's count and volume recomputed from
  /// [_cachedWeeklySets] and [personalRecord] as its record. The fatigue
  /// chips are kept: they only change after the stimulus rebuild, and the
  /// reload that follows it recomputes them.
  ExerciseInsight? _withLocalTotals(
    ExerciseInsight? insight, {
    required WorkoutSet? personalRecord,
  }) {
    if (insight == null) return null;

    final ({int sets, double volumeKg}) today = _todayTotals(
      insight.exerciseId,
      _cachedWeeklySets,
    );
    return ExerciseInsight(
      exerciseId: insight.exerciseId,
      personalRecord: personalRecord,
      setsToday: today.sets,
      volumeTodayKg: today.volumeKg,
      muscles: insight.muscles,
    );
  }

  /// Today's set count and kg volume for [exerciseId] within [sets].
  ({int sets, double volumeKg}) _todayTotals(
    String exerciseId,
    List<WorkoutSet> sets,
  ) {
    final DateTime now = DateTime.now();
    int count = 0;
    double volumeKg = 0;
    for (final WorkoutSet set in sets) {
      if (set.exerciseId != exerciseId) continue;
      if (!WeekDateUtils.isSameDay(set.date, now)) continue;
      count += 1;
      volumeKg += set.weight * set.reps;
    }
    return (sets: count, volumeKg: volumeKg);
  }

  List<WorkoutSet> get cachedWeeklySets => _cachedWeeklySets;
```

The file already imports `get_exercise_personal_record.dart`, `exercise_insight.dart` and `week_date_utils.dart`; no import changes are needed.

- [ ] **Step 8: Run test to verify it passes**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter test test/features/log/application/workout_bloc_test.dart
```

Expected: all pass. That includes the unchanged `'logging a set recomputes insight with refreshed data'`, `'select exercise ...'` and the load/refresh tests.

- [ ] **Step 9: Write the failing duplicate-reload test**

In `test/app/listeners/app_domain_effects_listener_test.dart` replace the test name `'reacts to WorkoutLoggedEffect by refreshing related blocs'` with `'reacts to WorkoutLoggedEffect by refreshing the other blocs, not WorkoutBloc'`, and in that test replace:

```dart
      verify(() => homeBloc.add(RefreshHomeDataEvent())).called(1);
      verify(() => historyBloc.add(const RefreshCurrentMonthEvent())).called(1);
      verify(() => workoutBloc.add(const RefreshWeeklySetsEvent())).called(1);
      verify(() => muscleVisualBloc.add(const RefreshVisualsEvent())).called(1);
    });
```

with:

```dart
      verify(() => homeBloc.add(RefreshHomeDataEvent())).called(1);
      verify(() => historyBloc.add(const RefreshCurrentMonthEvent())).called(1);
      verify(() => muscleVisualBloc.add(const RefreshVisualsEvent())).called(1);
      // WorkoutBloc reloads the week itself before it emits the effect.
      verifyNever(() => workoutBloc.add(const RefreshWeeklySetsEvent()));
    });
```

- [ ] **Step 10: Run test to verify it fails**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter test test/app/listeners/app_domain_effects_listener_test.dart
```

Expected: FAIL. The output reads `Unexpected number of calls ... Expected: <0> Actual: <1>` on the `verifyNever`.

- [ ] **Step 11: Remove the duplicate weekly reload**

The reload really is a duplicate. `WorkoutBloc._onAddWorkoutSet` awaits `_loadWeeklySetsData(emit)` before it calls `emitEffect(WorkoutLoggedEffect(...))`, and `WorkoutLoggedEffect` is emitted nowhere else. A second `RefreshWeeklySetsEvent` would repeat the same `getWeeklySets` query and the insight work. In `lib/app/listeners/app_domain_effects_listener.dart` replace:

```dart
      if (effect is WorkoutLoggedEffect) {
        context.read<HomeBloc>().add(RefreshHomeDataEvent());
        context.read<HistoryBloc>().add(const RefreshCurrentMonthEvent());
        context.read<WorkoutBloc>().add(const RefreshWeeklySetsEvent());
        context.read<MuscleVisualBloc>().add(const RefreshVisualsEvent());
      }
```

with:

```dart
      if (effect is WorkoutLoggedEffect) {
        // No RefreshWeeklySetsEvent: WorkoutBloc reloads the week itself
        // before it emits WorkoutLoggedEffect, so a second reload would
        // only repeat the same query and insight work.
        context.read<HomeBloc>().add(RefreshHomeDataEvent());
        context.read<HistoryBloc>().add(const RefreshCurrentMonthEvent());
        context.read<MuscleVisualBloc>().add(const RefreshVisualsEvent());
      }
```

- [ ] **Step 12: Run test to verify it passes**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter test test/app/listeners/
```

Expected: all pass. The `HistorySuccessEffect` test still verifies `RefreshWeeklySetsEvent`, which is correct because History edits do not reload the week.

- [ ] **Step 13: Write the failing double-tap test**

The Log button used to stay disabled while the bloc was in `WorkoutLoading`. Without that state, the cooldown has to start on the tap itself. In `test/features/log/widgets/log_exercise_tab_test.dart`:

At the end of the test `'submits selected exercise, reps, and weight via steppers'`, after its final `verify(...).called(1);`, add:

```dart

      // The tap starts the log cooldown; let it run out so no timer
      // outlives the test.
      await tester.pump(const Duration(milliseconds: 1300));
```

Directly after that test, add:

```dart
    testWidgets('a second tap within the cooldown does not log twice', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildSubject(exerciseState: ExercisesLoaded(exercises)),
      );
      await tester.pumpAndSettle();

      await selectBenchPress(tester);
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('exerciseRepsStepper')),
          matching: find.text('+'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('exerciseWeightStepper')),
          matching: find.text('+'),
        ),
      );
      await tester.pumpAndSettle();

      final Finder logButton = find.text(AppStrings.logSetButton.toUpperCase());
      await tester.tap(logButton);
      await tester.pump();
      await tester.tap(logButton, warnIfMissed: false);
      await tester.pump();

      verify(
        () => workoutBloc.add(any(that: isA<AddWorkoutSetEvent>())),
      ).called(1);

      // Once the cooldown has run out, the next tap logs again.
      await tester.pump(const Duration(milliseconds: 1300));
      await tester.tap(logButton);
      await tester.pump();

      verify(
        () => workoutBloc.add(any(that: isA<AddWorkoutSetEvent>())),
      ).called(1);

      await tester.pump(const Duration(milliseconds: 1300));
    });
```

- [ ] **Step 14: Run test to verify it fails**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter test test/features/log/widgets/log_exercise_tab_test.dart
```

Expected: FAIL in `'a second tap within the cooldown does not log twice'` with `Expected: <1> Actual: <2>`. The mocked bloc never emits `WorkoutLoggedEffect`, so today's cooldown never starts.

- [ ] **Step 15: Start the log cooldown on the tap**

In `lib/features/log/presentation/widgets/log_exercise_tab.dart` replace:

```dart
        widget.onLoggedSuccess?.call(_selectedDate);

        // Retain form values — start a short cooldown to prevent accidental
        // double-taps while the bloc processes the previous set.
        setState(() => _logCooldownActive = true);
        _logCooldownTimer?.cancel();
        _logCooldownTimer = Timer(const Duration(milliseconds: 1200), () {
          if (mounted) setState(() => _logCooldownActive = false);
        });
      }
```

with:

```dart
        widget.onLoggedSuccess?.call(_selectedDate);
      }
```

Replace:

```dart
    context.read<WorkoutBloc>().add(AddWorkoutSetEvent(workoutSet));
  }
}
```

with:

```dart
    context.read<WorkoutBloc>().add(AddWorkoutSetEvent(workoutSet));
    _startLogCooldown();
  }

  /// Retain form values — start a short cooldown to prevent accidental
  /// double-taps. It starts on the tap: the bloc shows the set at once (no
  /// loading state), so nothing else holds the button while the write runs.
  void _startLogCooldown() {
    setState(() => _logCooldownActive = true);
    _logCooldownTimer?.cancel();
    _logCooldownTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _logCooldownActive = false);
    });
  }
}
```

That replacement targets the end of `_LogExerciseTabState`. The `AddWorkoutSetEvent` dispatch appears once in the file.

- [ ] **Step 16: Run the Log tests to verify they pass**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter test test/features/log/
```

Expected: all pass.

- [ ] **Step 17: Update the canonical BLoC reference**

The canonical write handler changed shape, so `.claude/reference/bloc.md` changes in the same commit. Replace:

```markdown
### Write handler with effect (lines 104–154)

`workout_bloc.dart:104-154` — `_onAddWorkoutSet` is the canonical write-path handler. Sequence:
1. `emit(WorkoutLoading())` — optimistic loading state.
2. Await the use case; fold on the result.
3. On failure: `emit(WorkoutError(failure.message))` — done, no effect.
4. On success: compute UI-display data (muscle groups), reload the list via `_loadWeeklySetsData`, then `emitEffect(WorkoutLoggedEffect(...))`.

The effect is emitted **after** the state update (line 143 before 145), so the widget has already re-rendered with fresh data before the snackbar appears. Reversing this order can cause a flash of stale data behind the snackbar.
```

with:

```markdown
### Write handler with effect

`_onAddWorkoutSet` is the canonical write-path handler. Sequence:
1. Emit the optimistic `WorkoutLoaded` straight away: the new set is in the list, and the selected exercise's insight keeps its fatigue chips and gets the new count and, if the set beats it, the new PR (`GetExercisePersonalRecord.beats`). Never `WorkoutLoading` — the user keeps seeing their data while the write runs.
2. Await the use case; fold on the result.
3. On failure: take the set back out by id, `emit(WorkoutError(...))` plus `emitEffect(WorkoutMutationFailedEffect(...))` so the error surfaces, then emit the reverted `WorkoutLoaded` so the list stays on screen.
4. On success: compute UI-display data (muscle groups), reload the list via `_loadWeeklySetsData` (no loading state), then `emitEffect(WorkoutLoggedEffect(...))`.

The effect is emitted **after** the state update, so the widget has already re-rendered with fresh data before the snackbar appears. Reversing this order can cause a flash of stale data behind the snackbar.
```

Also in `.claude/reference/bloc.md`, replace the checklist line:

```markdown
- [ ] **Distinguish fatal from tolerable errors.** A write failure aborts and emits `WorkoutError`. A display-enrichment failure (like muscle stimulus) logs a warning and degrades gracefully — it does not abort the whole handler.
```

with:

```markdown
- [ ] **Distinguish fatal from tolerable errors.** A write failure reverts the optimistic state and surfaces `WorkoutError` + `WorkoutMutationFailedEffect`. A display-enrichment failure (like muscle stimulus) logs a warning and degrades gracefully — it does not abort the whole handler.
- [ ] **Writes are optimistic, never `Loading`.** Show the change first, persist behind it, revert by id on failure. A loading state is for a first load with nothing to show.
```

- [ ] **Step 18: Analyze and run the wider suites**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
flutter analyze
flutter test test/features test/domain test/app test/presentation
```

Expected: no analyzer errors or warnings in the touched files; all tests pass.

- [ ] **Step 19: Commit**

```bash
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
dart format lib/domain/usecases/workout_sets/get_exercise_personal_record.dart lib/injection/modules/register_workout_module.dart lib/features/log/application/workout_bloc.dart lib/app/listeners/app_domain_effects_listener.dart lib/features/log/presentation/widgets/log_exercise_tab.dart test/domain/usecases/workout_sets/get_exercise_personal_record_test.dart test/features/log/application/workout_bloc_test.dart test/app/listeners/app_domain_effects_listener_test.dart test/features/log/widgets/log_exercise_tab_test.dart
dart run tool/check_conventions.dart
git add lib/domain/usecases/workout_sets/get_exercise_personal_record.dart lib/injection/modules/register_workout_module.dart lib/features/log/application/workout_bloc.dart lib/app/listeners/app_domain_effects_listener.dart lib/features/log/presentation/widgets/log_exercise_tab.dart test/domain/usecases/workout_sets/get_exercise_personal_record_test.dart test/features/log/application/workout_bloc_test.dart test/app/listeners/app_domain_effects_listener_test.dart test/features/log/widgets/log_exercise_tab_test.dart .claude/reference/bloc.md
git commit -m "$(cat <<'EOF'
perf(log): show a logged set instantly

WorkoutBloc no longer emits WorkoutLoading on add. The set, count and
PR badge update at once, the write runs behind them, and a failure
reverts and shows the error. The PR reads only that exercise's sets
from SQLite, the Log button's cooldown starts on the tap, and the
duplicate weekly reload after a log is gone.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
EOF
)"
```
## Contract notes (tasks 12–15)

1. **Task 13 adds one method per layer, not the "rows for a range" query in the brief.**
   - `MuscleStimulusLocalDataSource.getTotalVolumeByMuscle({DateTime? startDate, DateTime? endDate})` → `Future<Map<String, double>>`
   - `MuscleStimulusRepository.getTotalVolumeByMuscle({DateTime? startDate, DateTime? endDate})` → `Future<Either<Failure, Map<String, double>>>`

   It is one owner-scoped `GROUP BY muscle_group` query with inclusive `YYYY-MM-DD` bounds, and a muscle with no rows is absent from the map. Today and fatigue (week) reuse the existing `MuscleStimulusRepository.getAllStimulusForDate(DateTime)`, which returns all muscles' rows for one date; the per-muscle maths stays in Dart. Month and all-time sum in SQL because a row query for all-time would pull every stimulus row of the user's history (about 6,500 after a year) through the platform channel just to add up 18 numbers. Each period now makes exactly one repository call.
2. **Task 12a** adds `MuscleVisualLoading.previousMuscleData`: `final Map<String, MuscleVisualData>? previousMuscleData`, an optional named constructor parameter, included in `props`.
3. **Task 12b** changes the `ExerciseState` shape:
   - The base class gains `List<Exercise> get exercises`, which returns `const <Exercise>[]`.
   - `ExerciseLoading` becomes `const ExerciseLoading({this.exercises = const <Exercise>[]})`.
   - `ExerciseLoaded`, `ExerciseFactorsLoaded`, `ExerciseError` and `ExerciseOperationSuccess` gain an optional named `exercises` parameter (default `const <Exercise>[]`, included in `props`).

   Rule for any other task touching `ExerciseBloc`, such as a refresh event from Task 8: every state it emits other than `ExercisesLoaded` passes `exercises: state.exercises`.
4. **Task 14** adds `CalendarDay.endOfDay(DateTime date)` → `DateTime(date.year, date.month, date.day, 23, 59, 59, 999)`. `GetWeeklySets` gains an optional `Clock clock = const SystemClock()`, and DI passes `clock: sl()`.
5. **Task 15 runs the gates the way CI does:**
   - `dart format --output=none --set-exit-if-changed lib test`
   - `flutter analyze --no-fatal-infos`, which passes when it prints zero `warning`/`error` lines. Bare `flutter analyze` exits 1 on this repo because of about 970 info-level notices that are already on `main` (KNOWN_ISSUES `#flutter-analyze-info-issues-do-not-fail-ci`).
   - `flutter test --coverage --dart-define=ENABLE_SUPABASE=false`, then `dart run tool/check_coverage.dart`.

All code in tasks 12–14 was run against a copy of `main` (`8639a4a`): every new test failed before its implementation and passed after it. `dart format`, `flutter analyze --no-fatal-infos` (0 warnings, 0 errors), `check_conventions`, `check_state_freshness`, the full `flutter test` run (1,904 passing) and `check_coverage` all passed on the result. Tasks 1–11 are not in that copy, so the anchors below avoid code those tasks are expected to touch.

---

### Task 12a: Muscle map and History keep their content while they reload

Spec §6.4. Today a refresh, a post-sync reload (`ClearCacheEvent`) or a period/mode switch emits `MuscleVisualLoading`, and the Home mapper turns any loading state into a spinner, so the figure blanks. History emits `HistoryLoading` on every month change, so the page blanks to a spinner. After this task, `MuscleVisualLoading` carries the figure that was on screen, the mapper keeps drawing it, and History only shows its spinner on the first load.

**Files:**
- Modify: `lib/features/home/application/muscle_visual_bloc.dart` (`MuscleVisualLoading`, new `_visibleMuscleData` getter, the four `MuscleVisualLoading` emits)
- Modify: `lib/features/home/presentation/mappers/home_view_data_mapper.dart` (`_mapProgress`)
- Modify: `lib/features/history/presentation/bloc/history_bloc.dart` (`_onLoadMonthSets`)
- Test: `test/features/home/application/muscle_visual_bloc_test.dart`
- Test: `test/features/home/presentation/helpers/home_progress_mapper_test.dart`
- Test: `test/features/home/presentation/home_page_test.dart`
- Test: `test/features/history/application/history_bloc_test.dart`

`home_content.dart` and `history_page.dart` need no change. `HomeContent._buildBody` already shows the spinner only when `viewData.isLoading` is true, and `HistoryPage` only shows it for `HistoryLoading`.

**Interfaces:**
- Consumes: `GetMuscleVisualData.call(TimePeriod)` (unchanged); `HistoryBloc`'s existing use cases (unchanged).
- Produces:
  ```dart
  const MuscleVisualLoading(
    TimePeriod period, {
    MuscleMapMode mode = MuscleMapMode.volume,
    Map<String, MuscleVisualData>? previousMuscleData,
  });
  final Map<String, MuscleVisualData>? previousMuscleData; // in props
  ```

- [ ] **Step 1: Write the failing bloc tests**

In `test/features/home/application/muscle_visual_bloc_test.dart`, insert this group immediately before the line `    group('ClearCacheEvent', () {`:

```dart
    group('keeps the last figure on screen while reloading', () {
      const MuscleVisualData refreshedQuads = MuscleVisualData(
        muscleGroup: 'quads',
        totalStimulus: 4.0,
        threshold: 5.0,
        visualIntensity: 0.8,
        bucket: MuscleVisualBucket.heavy,
        coverageState: MuscleVisualCoverageState.partial,
        aggregationMode: MuscleVisualAggregationMode.rollingWeeklyLoad,
        visibleSurfaces: {MuscleVisualSurface.front},
        overflowAmount: 0.0,
        hasTrained: true,
      );
      const Map<String, MuscleVisualData> refreshedData =
          <String, MuscleVisualData>{'quads': refreshedQuads};

      void stubWeekThenRefreshed() {
        var calls = 0;
        when(() => mockGet(TimePeriod.week)).thenAnswer((_) async {
          calls++;
          return Right(calls == 1 ? _weekData : refreshedData);
        });
      }

      blocTest<MuscleVisualBloc, MuscleVisualState>(
        'RefreshVisualsEvent carries the figure on screen into Loading',
        build: buildBloc,
        setUp: stubWeekThenRefreshed,
        act: (bloc) async {
          bloc.add(const LoadMuscleVisualsEvent(TimePeriod.week));
          await Future<void>.delayed(Duration.zero);
          bloc.add(const RefreshVisualsEvent());
        },
        expect: () => [
          const MuscleVisualLoading(
            TimePeriod.week,
            mode: MuscleMapMode.fatigue,
          ),
          _isLoaded(period: TimePeriod.week, mode: MuscleMapMode.fatigue),
          const MuscleVisualLoading(
            TimePeriod.week,
            mode: MuscleMapMode.fatigue,
            previousMuscleData: _weekData,
          ),
          _isLoaded(
            period: TimePeriod.week,
            data: refreshedData,
            mode: MuscleMapMode.fatigue,
          ),
        ],
      );

      blocTest<MuscleVisualBloc, MuscleVisualState>(
        'ClearCacheEvent (post-sync) carries the figure on screen into Loading',
        build: buildBloc,
        setUp: stubWeekThenRefreshed,
        act: (bloc) async {
          bloc.add(const LoadMuscleVisualsEvent(TimePeriod.week));
          await Future<void>.delayed(Duration.zero);
          bloc.add(const ClearCacheEvent());
        },
        expect: () => [
          const MuscleVisualLoading(
            TimePeriod.week,
            mode: MuscleMapMode.fatigue,
          ),
          _isLoaded(period: TimePeriod.week, mode: MuscleMapMode.fatigue),
          const MuscleVisualLoading(
            TimePeriod.week,
            mode: MuscleMapMode.fatigue,
            previousMuscleData: _weekData,
          ),
          _isLoaded(
            period: TimePeriod.week,
            data: refreshedData,
            mode: MuscleMapMode.fatigue,
          ),
        ],
      );

      blocTest<MuscleVisualBloc, MuscleVisualState>(
        'the very first load has no previous figure',
        build: buildBloc,
        setUp: stubWeekThenRefreshed,
        act: (bloc) => bloc.add(const LoadMuscleVisualsEvent(TimePeriod.week)),
        expect: () => [
          isA<MuscleVisualLoading>().having(
            (s) => s.previousMuscleData,
            'previousMuscleData',
            isNull,
          ),
          _isLoaded(period: TimePeriod.week, mode: MuscleMapMode.fatigue),
        ],
      );
    });

```

Five existing tests reload after a load, so their second `MuscleVisualLoading` now carries the first figure. Update each one. Every "before" block below is unique in the file.

(a) In `'switches to volume mode when period is changed while in fatigue mode'`:

```dart
          // after period change, volume is restored
          const MuscleVisualLoading(
            TimePeriod.today,
            mode: MuscleMapMode.volume,
          ),
```
becomes
```dart
          // after period change, volume is restored; the fatigue figure
          // stays on screen until the new period is ready
          const MuscleVisualLoading(
            TimePeriod.today,
            mode: MuscleMapMode.volume,
            previousMuscleData: _weekData,
          ),
```

(b) In `'toggling to volume after fatigue loads the current period (month)'`:

```dart
          // Toggle to volume → loads month (the fallback _currentPeriod)
          bloc.add(const ChangeModeEvent(MuscleMapMode.volume));
        },
        expect: () => [
          const MuscleVisualLoading(
            TimePeriod.month,
            mode: MuscleMapMode.fatigue,
          ),
          _isLoaded(period: TimePeriod.month, mode: MuscleMapMode.fatigue),
          const MuscleVisualLoading(
            TimePeriod.month,
            mode: MuscleMapMode.volume,
          ),
```
becomes
```dart
          // Toggle to volume → loads month (the fallback _currentPeriod)
          bloc.add(const ChangeModeEvent(MuscleMapMode.volume));
        },
        expect: () => [
          const MuscleVisualLoading(
            TimePeriod.month,
            mode: MuscleMapMode.fatigue,
          ),
          _isLoaded(period: TimePeriod.month, mode: MuscleMapMode.fatigue),
          const MuscleVisualLoading(
            TimePeriod.month,
            mode: MuscleMapMode.volume,
            previousMuscleData: _weekData,
          ),
```

(c) In `'fatigue mode fetches week data regardless of current period'`:

```dart
          // Switch back to fatigue → must fetch week, not month
          bloc.add(const ChangeModeEvent(MuscleMapMode.fatigue));
        },
        expect: () => [
          const MuscleVisualLoading(
            TimePeriod.month,
            mode: MuscleMapMode.volume,
          ),
          _isLoaded(period: TimePeriod.month, mode: MuscleMapMode.volume),
          const MuscleVisualLoading(
            TimePeriod.month,
            mode: MuscleMapMode.fatigue,
          ),
```
becomes
```dart
          // Switch back to fatigue → must fetch week, not month
          bloc.add(const ChangeModeEvent(MuscleMapMode.fatigue));
        },
        expect: () => [
          const MuscleVisualLoading(
            TimePeriod.month,
            mode: MuscleMapMode.volume,
          ),
          _isLoaded(period: TimePeriod.month, mode: MuscleMapMode.volume),
          const MuscleVisualLoading(
            TimePeriod.month,
            mode: MuscleMapMode.fatigue,
            previousMuscleData: _weekData,
          ),
```

(d) In `'serves from cache when week data is already cached for fatigue mode'`:

```dart
          // Back to fatigue → week cache is valid, no second fetch
          bloc.add(const ChangeModeEvent(MuscleMapMode.fatigue));
        },
        expect: () => [
          const MuscleVisualLoading(
            TimePeriod.month,
            mode: MuscleMapMode.fatigue,
          ),
          _isLoaded(period: TimePeriod.month, mode: MuscleMapMode.fatigue),
          const MuscleVisualLoading(
            TimePeriod.month,
            mode: MuscleMapMode.volume,
          ),
```
becomes
```dart
          // Back to fatigue → week cache is valid, no second fetch
          bloc.add(const ChangeModeEvent(MuscleMapMode.fatigue));
        },
        expect: () => [
          const MuscleVisualLoading(
            TimePeriod.month,
            mode: MuscleMapMode.fatigue,
          ),
          _isLoaded(period: TimePeriod.month, mode: MuscleMapMode.fatigue),
          const MuscleVisualLoading(
            TimePeriod.month,
            mode: MuscleMapMode.volume,
            previousMuscleData: _weekData,
          ),
```

(e) In `'bypasses cache and reloads — in fatigue mode fetches week'`:

```dart
          // Refresh clears cache and reloads
          bloc.add(const RefreshVisualsEvent());
        },
        expect: () => [
          const MuscleVisualLoading(
            TimePeriod.week,
            mode: MuscleMapMode.fatigue,
          ),
          _isLoaded(period: TimePeriod.week, mode: MuscleMapMode.fatigue),
          const MuscleVisualLoading(
            TimePeriod.week,
            mode: MuscleMapMode.fatigue,
          ),
```
becomes
```dart
          // Refresh clears cache and reloads; the loaded figure stays on
          // screen while it does
          bloc.add(const RefreshVisualsEvent());
        },
        expect: () => [
          const MuscleVisualLoading(
            TimePeriod.week,
            mode: MuscleMapMode.fatigue,
          ),
          _isLoaded(period: TimePeriod.week, mode: MuscleMapMode.fatigue),
          const MuscleVisualLoading(
            TimePeriod.week,
            mode: MuscleMapMode.fatigue,
            previousMuscleData: _weekData,
          ),
```

- [ ] **Step 2: Run the bloc tests and watch them fail to compile**

```sh
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
flutter test --reporter expanded test/features/home/application/muscle_visual_bloc_test.dart
```

Expected: FAIL at load time with `Error: No named parameter with the name 'previousMuscleData'.` and `Error: The getter 'previousMuscleData' isn't defined for the type 'MuscleVisualLoading'.`

- [ ] **Step 3: Carry the on-screen figure into `MuscleVisualLoading`**

In `lib/features/home/application/muscle_visual_bloc.dart`, replace the `MuscleVisualLoading` class:

```dart
class MuscleVisualLoading extends MuscleVisualState {
  const MuscleVisualLoading(this.period, {this.mode = MuscleMapMode.volume});

  final TimePeriod period;
  final MuscleMapMode mode;

  @override
  List<Object?> get props => <Object?>[period, mode];
}
```
with
```dart
class MuscleVisualLoading extends MuscleVisualState {
  const MuscleVisualLoading(
    this.period, {
    this.mode = MuscleMapMode.volume,
    this.previousMuscleData,
  });

  final TimePeriod period;
  final MuscleMapMode mode;

  /// The figure that was on screen when this reload started, or `null` on
  /// the very first load. Home keeps drawing it so a refresh, a post-sync
  /// reload, or a period/mode switch never blanks the muscle map; the
  /// spinner only shows when there is nothing to draw yet.
  final Map<String, MuscleVisualData>? previousMuscleData;

  @override
  List<Object?> get props => <Object?>[period, mode, previousMuscleData];
}
```

Add the getter right after `Future<String> _resolveUserId() => _userIdResolver.resolve();`:

```dart
  Future<String> _resolveUserId() => _userIdResolver.resolve();

  /// The figure currently on screen, carried into the next
  /// [MuscleVisualLoading] so a reload never blanks the muscle map.
  Map<String, MuscleVisualData>? get _visibleMuscleData {
    final MuscleVisualState current = state;
    if (current is MuscleVisualLoaded) return current.muscleData;
    if (current is MuscleVisualLoading) return current.previousMuscleData;
    return null;
  }
```

Then pass the figure on every loading emit:

- `    emit(MuscleVisualLoading(event.period, mode: _currentMode));` (in `_onLoadMuscleVisuals`) becomes
  ```dart
      emit(
        MuscleVisualLoading(
          event.period,
          mode: _currentMode,
          previousMuscleData: _visibleMuscleData,
        ),
      );
  ```
- `    emit(MuscleVisualLoading(event.newPeriod, mode: _currentMode));` (in `_onChangePeriod`) becomes
  ```dart
      emit(
        MuscleVisualLoading(
          event.newPeriod,
          mode: _currentMode,
          previousMuscleData: _visibleMuscleData,
        ),
      );
  ```
- `    emit(MuscleVisualLoading(_currentPeriod, mode: _currentMode));` appears twice, once in `_onChangeMode` and once in `_onRefreshVisuals`. Replace both (Edit with `replace_all: true`) with
  ```dart
      emit(
        MuscleVisualLoading(
          _currentPeriod,
          mode: _currentMode,
          previousMuscleData: _visibleMuscleData,
        ),
      );
  ```

Check that no loading emit was missed, including any that another task added:

```sh
grep -c "previousMuscleData: _visibleMuscleData" lib/features/home/application/muscle_visual_bloc.dart
grep -n "emit(MuscleVisualLoading(" lib/features/home/application/muscle_visual_bloc.dart
```
Expected: `4`, and no output from the second command.

- [ ] **Step 4: Run the bloc tests and watch them pass**

```sh
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
flutter test --reporter expanded test/features/home/application/muscle_visual_bloc_test.dart
```

Expected: `+17: All tests passed!` (14 existing + 3 new).

- [ ] **Step 5: Write the failing mapper and Home page tests**

In `test/features/home/presentation/helpers/home_progress_mapper_test.dart`, insert immediately before `    test('error state carries message and is not loading', () {`:

```dart
    test(
      'reload with a figure on screen keeps drawing it instead of a spinner',
      () {
        const MuscleVisualData chest = MuscleVisualData(
          muscleGroup: 'chest',
          totalStimulus: 18,
          threshold: 20,
          visualIntensity: 0.6,
          bucket: MuscleVisualBucket.heavy,
          coverageState: MuscleVisualCoverageState.partial,
          aggregationMode: MuscleVisualAggregationMode.rollingWeeklyLoad,
          visibleSurfaces: <MuscleVisualSurface>{MuscleVisualSurface.front},
          overflowAmount: 0,
          hasTrained: true,
        );

        final HomePageViewData result = HomeViewDataMapper.map(
          homeData: buildHomeData(),
          muscleVisualState: const MuscleVisualLoading(
            TimePeriod.month,
            previousMuscleData: <String, MuscleVisualData>{'chest': chest},
          ),
          settings: settings,
          userName: 'Tester',
        );

        expect(result.progress.isLoading, isFalse);
        expect(result.progress.errorMessage, isNull);
        expect(result.progress.selectorEnabled, isFalse);
        expect(result.progress.bodyVisual.hasHighlights, isTrue);
        expect(result.progress.muscleSummary, hasLength(1));
      },
    );

```

In `test/features/home/presentation/home_page_test.dart`, insert immediately before `  testWidgets('month period renders progress card cleanly', (`:

```dart
  testWidgets('a reload keeps the last figure instead of the spinner', (
    WidgetTester tester,
  ) async {
    final MuscleVisualLoading reloading = MuscleVisualLoading(
      TimePeriod.month,
      mode: MuscleMapMode.volume,
      previousMuscleData: <String, MuscleVisualData>{
        'chest': MuscleVisualData(
          muscleGroup: 'chest',
          totalStimulus: 12,
          threshold: 6,
          visualIntensity: 1.0,
          bucket: MuscleVisualBucket.maximum,
          coverageState: MuscleVisualCoverageState.full,
          aggregationMode: MuscleVisualAggregationMode.rollingWeeklyLoad,
          visibleSurfaces: const <MuscleVisualSurface>{
            MuscleVisualSurface.front,
          },
          overflowAmount: 6,
          hasTrained: true,
        ),
      },
    );

    when(() => muscleVisualBloc.state).thenReturn(reloading);
    whenListen<MuscleVisualState>(
      muscleVisualBloc,
      const Stream<MuscleVisualState>.empty(),
      initialState: reloading,
    );

    await pumpAtPhoneWidth(tester, buildSubject());

    expect(find.byKey(HomePage.progressLoadingIndicatorKey), findsNothing);
    expect(find.byKey(HomePage.progressCardKey), findsOneWidget);
  });

```

- [ ] **Step 6: Run them and watch them fail**

```sh
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
flutter test --reporter expanded test/features/home/presentation/helpers/home_progress_mapper_test.dart test/features/home/presentation/home_page_test.dart
```

Expected: 2 failures.
- `reload with a figure on screen keeps drawing it instead of a spinner` fails with `Expected: false / Actual: <true>`.
- `a reload keeps the last figure instead of the spinner` fails with `pumpAndSettle timed out`, because the spinner animates forever.

- [ ] **Step 7: Make the mapper draw the carried figure**

In `lib/features/home/presentation/mappers/home_view_data_mapper.dart`, inside `_mapProgress`, replace:

```dart
    if (muscleVisualState is MuscleVisualLoading ||
        muscleVisualState is MuscleVisualInitial) {
      return HomeProgressCardViewData(
        title: cardTitle,
        selectedPeriod: displayPeriod,
        selectorEnabled: selectorEnabled,
        showPeriodSelector: showPeriodSelector,
        muscleMapMode: currentMode,
        bodyVisual: emptyVisual,
        muscleSummary: const <HomeMuscleSummaryItemViewData>[],
        isLoading: true,
        errorMessage: null,
      );
    }

    if (muscleVisualState is MuscleVisualError) {
      return HomeProgressCardViewData(
        title: cardTitle,
        selectedPeriod: displayPeriod,
        selectorEnabled: selectorEnabled,
        showPeriodSelector: showPeriodSelector,
        muscleMapMode: currentMode,
        bodyVisual: emptyVisual,
        muscleSummary: const <HomeMuscleSummaryItemViewData>[],
        isLoading: false,
        errorMessage: muscleVisualState.message,
      );
    }

    final MuscleVisualLoaded loaded = muscleVisualState as MuscleVisualLoaded;

    final List<MuscleVisualData> trained =
        loaded.muscleData.values
```
with
```dart
    if (muscleVisualState is MuscleVisualError) {
      return HomeProgressCardViewData(
        title: cardTitle,
        selectedPeriod: displayPeriod,
        selectorEnabled: selectorEnabled,
        showPeriodSelector: showPeriodSelector,
        muscleMapMode: currentMode,
        bodyVisual: emptyVisual,
        muscleSummary: const <HomeMuscleSummaryItemViewData>[],
        isLoading: false,
        errorMessage: muscleVisualState.message,
      );
    }

    // A reload keeps drawing the figure that was already on screen; the
    // spinner is only for the very first load, when there is nothing yet.
    final Map<String, MuscleVisualData>? muscleData =
        switch (muscleVisualState) {
          MuscleVisualLoaded(:final muscleData) => muscleData,
          MuscleVisualLoading(:final previousMuscleData) => previousMuscleData,
          _ => null,
        };

    if (muscleData == null) {
      return HomeProgressCardViewData(
        title: cardTitle,
        selectedPeriod: displayPeriod,
        selectorEnabled: selectorEnabled,
        showPeriodSelector: showPeriodSelector,
        muscleMapMode: currentMode,
        bodyVisual: emptyVisual,
        muscleSummary: const <HomeMuscleSummaryItemViewData>[],
        isLoading: true,
        errorMessage: null,
      );
    }

    final List<MuscleVisualData> trained =
        muscleData.values
```

Then, a few lines further down, replace:

```dart
    final HomeBodyVisualViewData bodyVisual = _mapBodyVisual(
      loaded.muscleData,
      mode: currentMode,
    );
```
with
```dart
    final HomeBodyVisualViewData bodyVisual = _mapBodyVisual(
      muscleData,
      mode: currentMode,
    );
```

`selectorEnabled` stays `muscleVisualState is! MuscleVisualLoading`, so the period dropdown is disabled during a reload while the old figure stays visible.

- [ ] **Step 8: Run all Home tests and watch them pass**

```sh
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
flutter test --reporter expanded test/features/home
```

Expected: `All tests passed!`; the existing `visual loading shows dedicated progress loading indicator` test still passes, because a first load has no previous figure.

- [ ] **Step 9: Write the failing History test**

In `test/features/history/application/history_bloc_test.dart`, insert immediately before `    test(\n      'emits HistoryMutationFailedEffect alongside HistoryError when DeleteSetEvent fails',`:

```dart
    blocTest<HistoryBloc, HistoryState>(
      'changing month keeps the current month on screen until the new one is ready',
      build: () {
        stubMonthLoadSuccess(
          sets: <WorkoutSet>[
            buildWorkoutSet(
              id: 'set-1',
              date: firstActivityDate,
              createdAt: firstActivityDate.add(const Duration(hours: 2)),
            ),
          ],
        );
        return bloc;
      },
      act: (bloc) async {
        bloc.add(LoadMonthSetsEvent(january));
        await Future<void>.delayed(Duration.zero);
        bloc.add(NavigateToMonthEvent(DateTime(2024, 2)));
      },
      expect: () => <Matcher>[
        isA<HistoryLoading>(),
        isA<HistoryLoaded>().having(
          (state) => state.currentMonth,
          'currentMonth',
          january,
        ),
        // No HistoryLoading in between: January stays on screen until
        // February's data is ready.
        isA<HistoryLoaded>().having(
          (state) => state.currentMonth,
          'currentMonth',
          DateTime(2024, 2, 1),
        ),
      ],
    );

```

- [ ] **Step 10: Run it and watch it fail**

```sh
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
flutter test --reporter expanded test/features/history/application/history_bloc_test.dart
```

Expected: 1 failure. `changing month keeps the current month on screen until the new one is ready` fails with `Which: at location [2] is HistoryLoading:<HistoryLoading()> which is not an instance of 'HistoryLoaded'`.

- [ ] **Step 11: Show the History spinner only on the first load**

In `lib/features/history/presentation/bloc/history_bloc.dart`, replace:

```dart
    LoadMonthSetsEvent event,
    Emitter<HistoryState> emit,
  ) async {
    emit(const HistoryLoading());
```
with
```dart
    LoadMonthSetsEvent event,
    Emitter<HistoryState> emit,
  ) async {
    // Only the first load shows the spinner. Changing month keeps the
    // current month on screen until the new month is ready.
    if (state is! HistoryLoaded) {
      emit(const HistoryLoading());
    }
```

`RefreshCurrentMonthEvent` already reloads without a loading state. A retry from `HistoryError` still shows the spinner, because that state is not `HistoryLoaded`.

- [ ] **Step 12: Run the History tests and watch them pass**

```sh
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
flutter test --reporter expanded test/features/history
```

Expected: `All tests passed!`

- [ ] **Step 13: Commit**

```sh
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
dart format lib/features/home lib/features/history test/features/home test/features/history
dart run tool/check_conventions.dart
git add lib/features/home/application/muscle_visual_bloc.dart \
  lib/features/home/presentation/mappers/home_view_data_mapper.dart \
  lib/features/history/presentation/bloc/history_bloc.dart \
  test/features/home/application/muscle_visual_bloc_test.dart \
  test/features/home/presentation/helpers/home_progress_mapper_test.dart \
  test/features/home/presentation/home_page_test.dart \
  test/features/history/application/history_bloc_test.dart
git commit -m "$(cat <<'EOF'
fix(home,history): keep the muscle map and History month on screen while they reload

A refresh, a post-sync reload or a period/mode switch now carries the
figure on screen in MuscleVisualLoading.previousMuscleData and Home keeps
drawing it; the spinner only shows on the very first load. History emits
HistoryLoading only when nothing is loaded yet, so changing month keeps
the current month visible until the new one is ready.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
EOF
)"
```

Expected: `dart format` reports `(0 changed)` or formats only the files above; `check_conventions: 12 rules passed.`

---

### Task 12b: ExerciseBloc keeps its exercise list; Library, Log and History use it

Spec §6.4. `ExerciseBloc` holds the exercise list only in `ExercisesLoaded`. Any other state blanks the list everywhere: a refresh (`ExerciseLoading`), an edit dialog loading factors (`ExerciseFactorsLoaded`), a save result (`ExerciseOperationSuccess`) or a failed save (`ExerciseError`). Library shows a spinner or the error page, Log's picker shows a spinner or "No exercises", and History names every set "Unknown exercise". The least invasive fix is for every state to carry the last list. The Library's own widget-level cache (`_cachedExercises`) becomes redundant and is removed.

**Files:**
- Modify: `lib/features/library/application/exercise_bloc.dart` (states section; handler emits)
- Modify: `lib/features/library/presentation/widgets/exercises_tab.dart`
- Modify: `lib/features/log/presentation/widgets/log_exercise_tab.dart`
- Modify: `lib/features/history/presentation/widgets/history_day_content.dart`
- Modify: `lib/features/history/presentation/widgets/day_details_bottom_sheet.dart`
- Modify: `lib/presentation/navigation/bottom_navigation.dart` (`_ensureExerciseDataLoaded`)
- Test: `test/features/library/application/exercise_bloc_test.dart`
- Test: `test/features/library/presentation/widgets/exercises_tab_test.dart`
- Test: `test/features/log/widgets/log_exercise_tab_test.dart`
- Test: `test/features/history/presentation/widgets/history_day_content_test.dart`
- Test: `test/presentation/navigation/bottom_navigation_test.dart`

**Interfaces:**
- Consumes: the existing `ExerciseBloc` use cases (unchanged).
- Produces:
  ```dart
  abstract class ExerciseState extends Equatable {
    List<Exercise> get exercises => const <Exercise>[];
  }
  const ExerciseLoading({List<Exercise> exercises = const <Exercise>[]});
  const ExercisesLoaded(List<Exercise> exercises); // unchanged
  const ExerciseLoaded(Exercise exercise, {List<Exercise> exercises = const <Exercise>[]});
  const ExerciseFactorsLoaded({required String exerciseId, required Map<String, double> factors, List<Exercise> exercises = const <Exercise>[]});
  const ExerciseError(String message, {List<Exercise> exercises = const <Exercise>[]});
  const ExerciseOperationSuccess(String message, {List<Exercise> exercises = const <Exercise>[]});
  ```
  Every handler passes `exercises: state.exercises` to states other than `ExercisesLoaded`.

- [ ] **Step 1: Write the failing bloc tests**

In `test/features/library/application/exercise_bloc_test.dart`, insert immediately before `    group('LoadExerciseFactorsEvent', () {`:

```dart
    group('keeps the exercise list across non-list states', () {
      final Exercise squat = Exercise(
        id: 'ex-2',
        name: 'Squat',
        muscleGroups: const ['quads'],
        createdAt: DateTime(2026),
      );

      test('every state exposes an empty list before the first load', () {
        expect(ExerciseInitial().exercises, isEmpty);
        expect(ExerciseLoading().exercises, isEmpty);
        expect(const ExerciseError('db error').exercises, isEmpty);
      });

      blocTest<ExerciseBloc, ExerciseState>(
        'a refresh emits Loading carrying the list already on screen',
        build: buildBloc,
        seed: () => ExercisesLoaded([_exercise]),
        setUp: () {
          when(
            () => mockGetAll(),
          ).thenAnswer((_) async => Right([_exercise, squat]));
        },
        act: (bloc) => bloc.add(LoadExercisesEvent()),
        expect: () => [
          ExerciseLoading(exercises: [_exercise]),
          ExercisesLoaded([_exercise, squat]),
        ],
      );

      blocTest<ExerciseBloc, ExerciseState>(
        'ExerciseFactorsLoaded carries the list already on screen',
        build: buildBloc,
        seed: () => ExercisesLoaded([_exercise]),
        setUp: () {
          when(() => mockGetFactors('ex-1')).thenAnswer(
            (_) async => Right([
              MuscleFactor(
                id: 'f-1',
                exerciseId: 'ex-1',
                muscleGroup: 'chest',
                factor: 0.8,
              ),
            ]),
          );
        },
        act: (bloc) => bloc.add(const LoadExerciseFactorsEvent('ex-1')),
        expect: () => [
          ExerciseFactorsLoaded(
            exerciseId: 'ex-1',
            factors: const <String, double>{'chest': 0.8},
            exercises: [_exercise],
          ),
        ],
      );

      blocTest<ExerciseBloc, ExerciseState>(
        'an add keeps the list through OperationSuccess and the reload',
        build: buildBloc,
        seed: () => ExercisesLoaded([_exercise]),
        setUp: () {
          when(() => mockAdd(squat)).thenAnswer((_) async => const Right(null));
          when(
            () => mockGetAll(),
          ).thenAnswer((_) async => Right([_exercise, squat]));
        },
        act: (bloc) => bloc.add(AddExerciseEvent(squat)),
        expect: () => [
          ExerciseOperationSuccess(
            'Exercise added successfully',
            exercises: [_exercise],
          ),
          ExerciseLoading(exercises: [_exercise]),
          ExercisesLoaded([_exercise, squat]),
        ],
      );

      blocTest<ExerciseBloc, ExerciseState>(
        'a failed delete reports the error and keeps the list',
        build: buildBloc,
        seed: () => ExercisesLoaded([_exercise]),
        setUp: () {
          when(
            () => mockDelete('ex-1'),
          ).thenAnswer((_) async => const Left(_dbFailure));
        },
        act: (bloc) => bloc.add(const DeleteExerciseEvent('ex-1')),
        expect: () => [
          ExerciseError('db error', exercises: [_exercise]),
        ],
      );
    });

```

The existing tests in this file start from a fresh bloc, where the carried list is empty. Their expectations, such as `const ExerciseError('db error')` and `isA<ExerciseLoading>()`, still hold unchanged.

- [ ] **Step 2: Run them and watch them fail to compile**

```sh
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
flutter test --reporter expanded test/features/library/application/exercise_bloc_test.dart
```

Expected: FAIL at load time with `Error: No named parameter with the name 'exercises'.`

- [ ] **Step 3: Make every `ExerciseState` carry the list**

In `lib/features/library/application/exercise_bloc.dart`, replace everything from `abstract class ExerciseState extends Equatable {` down to (not including) the `// ----…\n// Bloc` banner with:

```dart
abstract class ExerciseState extends Equatable {
  const ExerciseState();

  /// The most recently loaded exercise list. Every state carries it, so the
  /// screens that only need the list (Log's picker, History's exercise names,
  /// the Library list) keep showing it while the bloc is reloading, has
  /// loaded one exercise's factors, or reports an operation result. Empty
  /// until the first successful load.
  List<Exercise> get exercises => const <Exercise>[];

  @override
  List<Object?> get props => <Object?>[];
}

class ExerciseInitial extends ExerciseState {}

class ExerciseLoading extends ExerciseState {
  const ExerciseLoading({this.exercises = const <Exercise>[]});

  /// The list already on screen; empty on the very first load.
  @override
  final List<Exercise> exercises;

  @override
  List<Object?> get props => <Object?>[exercises];
}

class ExercisesLoaded extends ExerciseState {
  const ExercisesLoaded(this.exercises);

  @override
  final List<Exercise> exercises;

  @override
  List<Object?> get props => <Object?>[exercises];
}

class ExerciseLoaded extends ExerciseState {
  const ExerciseLoaded(this.exercise, {this.exercises = const <Exercise>[]});

  final Exercise exercise;

  @override
  final List<Exercise> exercises;

  @override
  List<Object?> get props => <Object?>[exercise, exercises];
}

/// Emitted in response to [LoadExerciseFactorsEvent].
///
/// Intentionally a separate state from [ExercisesLoaded]; it carries the
/// current [exercises] so the list stays visible while the dialog populates
/// its sliders.
class ExerciseFactorsLoaded extends ExerciseState {
  const ExerciseFactorsLoaded({
    required this.exerciseId,
    required this.factors,
    this.exercises = const <Exercise>[],
  });

  final String exerciseId;

  /// Muscle-group key → factor value as stored in the database.
  /// Keys may be granular (seed data) or simple (user-created exercises).
  final Map<String, double> factors;

  @override
  final List<Exercise> exercises;

  @override
  List<Object?> get props => <Object?>[exerciseId, factors, exercises];
}

class ExerciseError extends ExerciseState {
  const ExerciseError(this.message, {this.exercises = const <Exercise>[]});

  final String message;

  @override
  final List<Exercise> exercises;

  @override
  List<Object?> get props => <Object?>[message, exercises];
}

class ExerciseOperationSuccess extends ExerciseState {
  const ExerciseOperationSuccess(
    this.message, {
    this.exercises = const <Exercise>[],
  });

  final String message;

  @override
  final List<Exercise> exercises;

  @override
  List<Object?> get props => <Object?>[message, exercises];
}
```

- [ ] **Step 4: Pass the current list on every emit**

Still in `exercise_bloc.dart`, make these edits in the handlers. The counts are for the file as it stands on `main`.
- `emit(ExerciseLoading());` → `emit(ExerciseLoading(exercises: state.exercises));` (`replace_all`, 3 occurrences: `_onLoadExercises`, `_onLoadExerciseById`, `_onLoadExercisesForMuscle`).
- `ExerciseError(failure.message)` → `ExerciseError(failure.message, exercises: state.exercises)` (`replace_all`, 6 occurrences).
- `emit(const ExerciseError('Exercise not found'));` → `emit(ExerciseError('Exercise not found', exercises: state.exercises));`
- `emit(ExerciseLoaded(exercise));` → `emit(ExerciseLoaded(exercise, exercises: state.exercises));`
- In `_onLoadExerciseFactors`:
  ```dart
              factors: factorMap,
            ),
  ```
  becomes
  ```dart
              factors: factorMap,
              exercises: state.exercises,
            ),
  ```
- `emit(const ExerciseOperationSuccess('Exercise added successfully'));` becomes
  ```dart
          emit(
            ExerciseOperationSuccess(
              'Exercise added successfully',
              exercises: state.exercises,
            ),
          );
  ```
  Do the same for `'Exercise updated successfully'` and `'Exercise deleted successfully'`.

If another task added a handler to this file (for example a refresh event from Task 8), apply the same rule to it: any state it emits other than `ExercisesLoaded` gets `exercises: state.exercises`. Check that nothing was missed:

```sh
grep -nE "ExerciseLoading\(\)|ExerciseError\('[^']*'\)\)|ExerciseError\(failure\.message\)|ExerciseOperationSuccess\('[^']*'\)\)" lib/features/library/application/exercise_bloc.dart
```
Expected: no output.

- [ ] **Step 5: Run the bloc tests and watch them pass**

```sh
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
dart format lib/features/library/application/exercise_bloc.dart
flutter test --reporter expanded test/features/library/application/exercise_bloc_test.dart
```

Expected: `+22: All tests passed!` (17 existing + 5 new). If Task 8 added tests here, the count is higher, with no failures.

- [ ] **Step 6: Write the failing consumer tests**

In `test/features/library/presentation/widgets/exercises_tab_test.dart`, insert immediately before `    group('pull-to-refresh', () {`:

```dart
    group('keeps the list while the bloc is busy', () {
      testWidgets('a refresh in flight keeps the list instead of a spinner', (
        WidgetTester tester,
      ) async {
        await tester.binding.setSurfaceSize(const Size(800, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final bloc = _makeBloc(mockGetAll: mockGetAll);

        await tester.pumpWidget(_buildHarness(bloc));
        bloc.emit(ExerciseLoading(exercises: [_exercise]));
        await tester.pump();

        expect(find.text(_exercise.name), findsOneWidget);
        expect(find.byKey(ExercisesTab.loadingIndicatorKey), findsNothing);
      });

      testWidgets('a failed save keeps the list instead of the error page', (
        WidgetTester tester,
      ) async {
        await tester.binding.setSurfaceSize(const Size(800, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final bloc = _makeBloc(mockGetAll: mockGetAll);

        await tester.pumpWidget(_buildHarness(bloc));
        bloc.emit(ExerciseError('db error', exercises: [_exercise]));
        await tester.pump();

        expect(find.text(_exercise.name), findsOneWidget);
        expect(find.byKey(ExercisesTab.retryButtonKey), findsNothing);
      });
    });

```

In `test/features/log/widgets/log_exercise_tab_test.dart`, insert immediately before `    testWidgets('selecting an exercise dispatches insight event', (`:

```dart
    testWidgets('a Library reload in flight keeps the picker', (tester) async {
      await tester.pumpWidget(
        buildSubject(exerciseState: ExerciseLoading(exercises: exercises)),
      );
      await tester.pump();

      expect(find.text(AppStrings.selectExercise), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('a Library save result keeps the picker', (tester) async {
      await tester.pumpWidget(
        buildSubject(
          exerciseState: ExerciseOperationSuccess(
            'Exercise added successfully',
            exercises: exercises,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(AppStrings.selectExercise), findsOneWidget);
      expect(find.text(AppStrings.noExercisesAvailable), findsNothing);
    });

```

In `test/features/history/presentation/widgets/history_day_content_test.dart`, insert immediately before `  group('HistoryDayContent — chrome', () {`:

```dart
  group('HistoryDayContent — exercise names', () {
    testWidgets('names stay resolved while the Library reloads', (
      WidgetTester tester,
    ) async {
      final ExerciseLoading reloading = ExerciseLoading(
        exercises: <Exercise>[cableCrossover, barbellRow],
      );
      when(() => exerciseBloc.state).thenReturn(reloading);
      whenListen(
        exerciseBloc,
        const Stream<ExerciseState>.empty(),
        initialState: reloading,
      );

      await pumpAtPhoneWidth(tester, buildSubject(workoutSets: sets));

      expect(find.text('Cable Crossover'), findsOneWidget);
      expect(find.text('Unknown exercise'), findsNothing);
    });
  });

```

In `test/presentation/navigation/bottom_navigation_test.dart`, insert immediately before `  testWidgets(\n    're-entering Library does NOT re-dispatch while a load is in flight',`:

```dart
  testWidgets(
    're-entering Library does NOT re-dispatch when a non-list state carries '
    'exercises',
    (WidgetTester tester) async {
      final exercise = Exercise(
        id: 'ex-1',
        name: 'Bench Press',
        muscleGroups: const <String>['chest'],
        createdAt: DateTime(2026),
      );
      final ExerciseFactorsLoaded factorsLoaded = ExerciseFactorsLoaded(
        exerciseId: 'ex-1',
        factors: const <String, double>{'chest': 1.0},
        exercises: [exercise],
      );
      when(() => exerciseBloc.state).thenReturn(factorsLoaded);
      whenListen<ExerciseState>(
        exerciseBloc,
        const Stream<ExerciseState>.empty(),
        initialState: factorsLoaded,
      );

      await tester.pumpWidget(buildSubject());
      await tester.pump();

      await tester.tap(find.text('LIBRARY'));
      await tester.pump();
      await tester.tap(find.text('HOME'));
      await tester.pump();
      await tester.tap(find.text('LIBRARY'));
      await tester.pump();

      verifyNever(() => exerciseBloc.add(LoadExercisesEvent()));
    },
  );

```

- [ ] **Step 7: Run them and watch them fail**

```sh
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
flutter test --reporter expanded test/features/library/presentation/widgets/exercises_tab_test.dart test/features/log/widgets/log_exercise_tab_test.dart test/features/history/presentation/widgets/history_day_content_test.dart test/presentation/navigation/bottom_navigation_test.dart
```

Expected: exactly the 6 new tests fail, each marked `[E]`:
- `a refresh in flight keeps the list instead of a spinner`: the spinner is shown and `Bench Press` is found 0 times.
- `a failed save keeps the list instead of the error page`: the retry button is found.
- `a Library reload in flight keeps the picker` and `a Library save result keeps the picker`: a spinner or the "no exercises" state is shown.
- `names stay resolved while the Library reloads`: `Unknown exercise` is found.
- `re-entering Library does NOT re-dispatch when a non-list state carries exercises`: `LoadExercisesEvent` was dispatched.

- [ ] **Step 8: Read the carried list in every consumer**

`lib/features/library/presentation/widgets/exercises_tab.dart`. Remove the widget-level cache:

```dart
  String _searchQuery = '';
  String? _selectedMuscleFilter;

  /// Caches the last-loaded exercise list so the tab remains visible when the
  /// bloc emits [ExerciseFactorsLoaded] (which is not an [ExercisesLoaded]
  /// state and would otherwise clear the list).
  List<Exercise> _cachedExercises = const <Exercise>[];
```
becomes
```dart
  String _searchQuery = '';
  String? _selectedMuscleFilter;
```

and in `build`:

```dart
      builder: (BuildContext context, ExerciseState state) {
        // Keep the cache fresh whenever exercises are loaded.
        if (state is ExercisesLoaded) {
          _cachedExercises = state.exercises;
        }

        if (state is ExerciseLoading) {
```
becomes
```dart
      builder: (BuildContext context, ExerciseState state) {
        // Every ExerciseState carries the last loaded list, so a refresh, a
        // save result or a factors load keeps the list on screen. The
        // spinner and the error page are only for when there is no list yet.
        final List<Exercise> exercises = state.exercises;

        if (state is ExerciseLoading && exercises.isEmpty) {
```
and
```dart
        if (state is ExerciseError) {
          return _buildScrollView(
```
becomes
```dart
        if (state is ExerciseError && exercises.isEmpty) {
          return _buildScrollView(
```
and the two remaining reads of the cache:
```dart
          exercises: _cachedExercises,
```
becomes `          exercises: exercises,`, and
```dart
              allExercises: _cachedExercises,
```
becomes `              allExercises: exercises,`.

The listener still shows the error snackbar, so a failed save with a list on screen is reported as a snackbar over the list.

`lib/features/log/presentation/widgets/log_exercise_tab.dart`. Replace:

```dart
          builder: (BuildContext context, ExerciseState exerciseState) {
            if (exerciseState is ExerciseInitial ||
                exerciseState is ExerciseLoading) {
              return const Center(
                child: CircularProgressIndicator(color: LiftColors.actionTint),
              );
            }

            if (exerciseState is ExerciseError) {
              return _buildErrorState(context, exerciseState.message);
            }

            final List<Exercise> exercises = exerciseState is ExercisesLoaded
                ? exerciseState.exercises
                : <Exercise>[];

            if (exercises.isEmpty) {
```
with
```dart
          builder: (BuildContext context, ExerciseState exerciseState) {
            // Every ExerciseState carries the last loaded list, so a Library
            // reload or save never blanks the picker. The spinner and the
            // error state are only for when there is no list yet.
            final List<Exercise> exercises = exerciseState.exercises;

            if (exercises.isEmpty &&
                (exerciseState is ExerciseInitial ||
                    exerciseState is ExerciseLoading)) {
              return const Center(
                child: CircularProgressIndicator(color: LiftColors.actionTint),
              );
            }

            if (exercises.isEmpty && exerciseState is ExerciseError) {
              return _buildErrorState(context, exerciseState.message);
            }

            if (exercises.isEmpty) {
```

`lib/features/history/presentation/widgets/history_day_content.dart` (`_WorkoutHistorySection.build`). Replace:

```dart
        final Map<String, Exercise> exerciseMap =
            exerciseState is ExercisesLoaded
            ? <String, Exercise>{
                for (final Exercise e in exerciseState.exercises) e.id: e,
              }
            : const <String, Exercise>{};
```
with
```dart
        // Every ExerciseState carries the last loaded list, so names stay
        // resolved while the Library reloads or saves an exercise.
        final Map<String, Exercise> exerciseMap = <String, Exercise>{
          for (final Exercise e in exerciseState.exercises) e.id: e,
        };
```

`lib/features/history/presentation/widgets/day_details_bottom_sheet.dart` (`_buildWorkoutsList`). Replace:

```dart
        if (exerciseState is! ExercisesLoaded) {
          return const Center(child: CircularProgressIndicator());
        }
```
with
```dart
        if (exerciseState.exercises.isEmpty &&
            exerciseState is! ExercisesLoaded) {
          return const Center(child: CircularProgressIndicator());
        }
```

`lib/presentation/navigation/bottom_navigation.dart`. Replace:

```dart
  /// Dispatches [LoadExercisesEvent] unless the bloc already holds a healthy
  /// (non-empty) loaded state. Guarding on state rather than a one-shot bool
  /// means a transient empty or error result is re-queried on the next tab
  /// entry without requiring an app restart.
  void _ensureExerciseDataLoaded() {
    final state = context.read<ExerciseBloc>().state;
    if (state is ExerciseLoading) {
      return;
    }
    if (state is ExercisesLoaded && state.exercises.isNotEmpty) {
      return;
    }
```
with
```dart
  /// Dispatches [LoadExercisesEvent] unless the bloc already holds a healthy
  /// (non-empty, non-error) state. Every [ExerciseState] carries the last
  /// loaded list, so a factors load or a save result counts as healthy.
  /// Guarding on state rather than a one-shot bool means a transient empty
  /// or error result is re-queried on the next tab entry without requiring
  /// an app restart.
  void _ensureExerciseDataLoaded() {
    final state = context.read<ExerciseBloc>().state;
    if (state is ExerciseLoading) {
      return;
    }
    if (state is! ExerciseError && state.exercises.isNotEmpty) {
      return;
    }
```

`lib/features/library/presentation/widgets/exercise_dialog.dart` needs no change. It listens for `ExerciseFactorsLoaded` and reads only `exerciseId` / `factors`.

- [ ] **Step 9: Run every suite that touches `ExerciseBloc` and watch them pass**

```sh
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
dart format lib/features lib/presentation test/features test/presentation
flutter test --reporter expanded test/features/library test/features/log test/features/history test/presentation
flutter analyze --no-fatal-infos lib/features/library lib/features/log lib/features/history lib/presentation | grep -E "^\s*(warning|error) " || echo "no warnings or errors"
```

Expected: `All tests passed!` and `no warnings or errors`. Making `ExerciseLoading`'s constructor `const` adds a few info-level `prefer_const_constructors` notices on existing `ExerciseLoading()` calls in tests. Info notices do not fail CI, so leave them.

- [ ] **Step 10: Commit**

```sh
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
dart format lib/features lib/presentation test/features test/presentation
dart run tool/check_conventions.dart
git add lib/features/library/application/exercise_bloc.dart \
  lib/features/library/presentation/widgets/exercises_tab.dart \
  lib/features/log/presentation/widgets/log_exercise_tab.dart \
  lib/features/history/presentation/widgets/history_day_content.dart \
  lib/features/history/presentation/widgets/day_details_bottom_sheet.dart \
  lib/presentation/navigation/bottom_navigation.dart \
  test/features/library/application/exercise_bloc_test.dart \
  test/features/library/presentation/widgets/exercises_tab_test.dart \
  test/features/log/widgets/log_exercise_tab_test.dart \
  test/features/history/presentation/widgets/history_day_content_test.dart \
  test/presentation/navigation/bottom_navigation_test.dart
git commit -m "$(cat <<'EOF'
fix(library,log,history): keep the exercise list through reloads and Library saves

Every ExerciseState now carries the last loaded list
(ExerciseState.exercises), so a refresh, an edit dialog loading factors,
or a save result no longer blanks the Library list, Log's exercise picker
or History's exercise names. The spinner and error page show only when no
list has loaded yet; the Library's widget-level cache is removed.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
EOF
)"
```

---

### Task 13: Muscle map loads in one query

Spec §6.5. `GetMuscleVisualData` loops over the 18 muscle groups and makes one awaited repository call per muscle for every period. Today and fatigue call `getStimulusByMuscleAndDate`; month and all-time call `getTotalVolumeForMuscle`. After this task each period makes exactly one repository call.

**Files:**
- Modify: `lib/data/datasources/local/muscle_stimulus_local_datasource.dart` (interface + `MuscleStimulusLocalDataSourceImpl`)
- Modify: `lib/domain/repositories/muscle_stimulus_repository.dart`
- Modify: `lib/data/repositories/muscle_stimulus_repository_impl.dart`
- Modify: `test/integration/muscle_map_lifecycle_test.dart` (`FakeMuscleStimulusRepository` implements the interface)
- Replace: `lib/domain/usecases/muscle_stimulus/get_muscle_visual_data.dart`
- Replace: `test/domain/usecases/muscle_stimulus/get_muscle_visual_data_test.dart`
- Test: `test/data/datasources/local/muscle_stimulus_local_datasource_impl_test.dart` (sqflite ffi)
- Test: `test/data/repositories/muscle_stimulus_repository_impl_test.dart`

**Interfaces:**
- Consumes: `MuscleStimulusRepository.getAllStimulusForDate(DateTime date)` → `Future<Either<Failure, List<MuscleStimulus>>>` (existing); `MuscleStimulusModel.formatDateForDb(DateTime)` (existing); `UserScopedLocalDatasource.whereOwned(...)` (existing).
- Produces:
  ```dart
  // MuscleStimulusLocalDataSource
  Future<Map<String, double>> getTotalVolumeByMuscle({DateTime? startDate, DateTime? endDate});
  // MuscleStimulusRepository
  Future<Either<Failure, Map<String, double>>> getTotalVolumeByMuscle({DateTime? startDate, DateTime? endDate});
  ```
  The `GetMuscleVisualData.call(TimePeriod)` signature is unchanged. `getTotalVolumeForMuscle` stays on both interfaces with its tests. It is no longer called by the use case, and removing it is out of scope.

- [ ] **Step 1: Write the failing datasource tests (sqflite ffi)**

In `test/data/datasources/local/muscle_stimulus_local_datasource_impl_test.dart`, insert immediately before `  group('getTotalVolumeForMuscle', () {`, after the `buildStimulusWithVolume` helper it reuses:

```dart
  group('getTotalVolumeByMuscle', () {
    test('sums daily_volume per muscle for the current user only', () async {
      await dataSource.upsertStimulus(
        buildStimulusWithVolume(
          id: 'a-chest-1',
          ownerUserId: userA,
          date: baseDate,
          dailyVolume: 1000.0,
        ),
      );
      await dataSource.upsertStimulus(
        buildStimulusWithVolume(
          id: 'a-chest-2',
          ownerUserId: userA,
          date: yesterday,
          dailyVolume: 500.0,
        ),
      );
      await dataSource.upsertStimulus(
        buildStimulusWithVolume(
          id: 'a-lats',
          ownerUserId: userA,
          muscleGroup: 'lats',
          date: baseDate,
          dailyVolume: 300.0,
        ),
      );
      await dataSource.upsertStimulus(
        buildStimulusWithVolume(
          id: 'b-chest',
          ownerUserId: userB,
          date: baseDate,
          dailyVolume: 9999.0,
        ),
      );

      final totals = await dataSource.getTotalVolumeByMuscle();

      expect(totals, <String, double>{'mid-chest': 1500.0, 'lats': 300.0});
    });

    test('startDate and endDate bounds are inclusive', () async {
      await dataSource.upsertStimulus(
        buildStimulusWithVolume(
          id: 'a-base',
          ownerUserId: userA,
          date: baseDate,
          dailyVolume: 800.0,
        ),
      );
      await dataSource.upsertStimulus(
        buildStimulusWithVolume(
          id: 'a-yest',
          ownerUserId: userA,
          date: yesterday,
          dailyVolume: 200.0,
        ),
      );
      await dataSource.upsertStimulus(
        buildStimulusWithVolume(
          id: 'a-old',
          ownerUserId: userA,
          date: twoDaysAgo,
          dailyVolume: 100.0,
        ),
      );

      // Window [yesterday, baseDate] → 200 + 800; twoDaysAgo is outside.
      final totals = await dataSource.getTotalVolumeByMuscle(
        startDate: yesterday,
        endDate: baseDate,
      );

      expect(totals, <String, double>{'mid-chest': 1000.0});
    });

    test('returns an empty map when the user has no rows', () async {
      await dataSource.upsertStimulus(
        buildStimulusWithVolume(
          id: 'b-chest',
          ownerUserId: userB,
          date: baseDate,
          dailyVolume: 9999.0,
        ),
      );

      final totals = await dataSource.getTotalVolumeByMuscle();

      expect(totals, isEmpty);
    });
  });

```

- [ ] **Step 2: Run them and watch them fail to compile**

```sh
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
flutter test --reporter expanded test/data/datasources/local/muscle_stimulus_local_datasource_impl_test.dart
```

Expected: FAIL at load time with `Error: The method 'getTotalVolumeByMuscle' isn't defined for the type 'MuscleStimulusLocalDataSourceImpl'.`

- [ ] **Step 3: Add the one-query total to the local datasource**

In `lib/data/datasources/local/muscle_stimulus_local_datasource.dart`, in the abstract `MuscleStimulusLocalDataSource`, replace:

```dart
  Future<double> getTotalVolumeForMuscle(
    String muscleGroup, {
    DateTime? startDate,
    DateTime? endDate,
  });

  /// Delete stimulus records older than [date] for the current user.
```
with
```dart
  Future<double> getTotalVolumeForMuscle(
    String muscleGroup, {
    DateTime? startDate,
    DateTime? endDate,
  });

  /// Sum of [DatabaseTables.stimulusDailyVolume] per muscle group for the
  /// current user, optionally constrained to [[startDate], [endDate]]
  /// inclusive (YYYY-MM-DD comparison). One `GROUP BY` query covers every
  /// muscle; a muscle with no rows is absent from the map.
  Future<Map<String, double>> getTotalVolumeByMuscle({
    DateTime? startDate,
    DateTime? endDate,
  });

  /// Delete stimulus records older than [date] for the current user.
```

In `MuscleStimulusLocalDataSourceImpl`, replace the end of `getTotalVolumeForMuscle`:

```dart
      throw CacheDatabaseException('Failed to get total volume: $e');
    }
  }
```
with
```dart
      throw CacheDatabaseException('Failed to get total volume: $e');
    }
  }

  @override
  Future<Map<String, double>> getTotalVolumeByMuscle({
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    try {
      final ownerId = await this.ownerId();
      final db = await databaseHelper.database;

      final bounds = <String>[];
      final boundArgs = <Object?>[];
      if (startDate != null) {
        bounds.add('${DatabaseTables.stimulusDate} >= ?');
        boundArgs.add(MuscleStimulusModel.formatDateForDb(startDate));
      }
      if (endDate != null) {
        bounds.add('${DatabaseTables.stimulusDate} <= ?');
        boundArgs.add(MuscleStimulusModel.formatDateForDb(endDate));
      }
      final f = whereOwned(
        ownerId: ownerId,
        extra: bounds.isEmpty ? null : bounds.join(' AND '),
        extraArgs: boundArgs,
      );

      final rows = await db.query(
        DatabaseTables.muscleStimulus,
        columns: <String>[
          DatabaseTables.stimulusMuscleGroup,
          'SUM(${DatabaseTables.stimulusDailyVolume}) AS total',
        ],
        where: f.where,
        whereArgs: f.whereArgs,
        groupBy: DatabaseTables.stimulusMuscleGroup,
      );

      return <String, double>{
        for (final row in rows)
          row[DatabaseTables.stimulusMuscleGroup]! as String:
              (row['total'] as num?)?.toDouble() ?? 0.0,
      };
    } catch (e) {
      throw CacheDatabaseException('Failed to get total volume by muscle: $e');
    }
  }
```

The owner filter goes through `whereOwned`, so the `sql-userid-interpolation` rule is satisfied.

- [ ] **Step 4: Run the datasource tests and watch them pass**

```sh
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
flutter test --reporter expanded test/data/datasources/local/muscle_stimulus_local_datasource_impl_test.dart
```

Expected: `All tests passed!` (3 new tests plus the existing ones, including any Task 10 added).

- [ ] **Step 5: Write the failing repository test**

In `test/data/repositories/muscle_stimulus_repository_impl_test.dart`, insert immediately before `    group('upsertStimulus', () {`:

```dart
    group('getTotalVolumeByMuscle', () {
      test('returns the per-muscle totals from the datasource', () async {
        when(
          () => mockDataSource.getTotalVolumeByMuscle(
            startDate: _date,
            endDate: _date,
          ),
        ).thenAnswer((_) async => <String, double>{'chest': 120.0});

        final result = await repository.getTotalVolumeByMuscle(
          startDate: _date,
          endDate: _date,
        );

        expect(result.isRight(), isTrue);
        expect((result as Right).value, <String, double>{'chest': 120.0});
      });

      test('returns DatabaseFailure on exception', () async {
        when(
          () => mockDataSource.getTotalVolumeByMuscle(),
        ).thenThrow(_dbException);

        final result = await repository.getTotalVolumeByMuscle();

        expect(result.isLeft(), isTrue);
        expect((result as Left).value, isA<DatabaseFailure>());
      });
    });

```

- [ ] **Step 6: Run it and watch it fail to compile**

```sh
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
flutter test --reporter expanded test/data/repositories/muscle_stimulus_repository_impl_test.dart
```

Expected: FAIL at load time with `Error: The method 'getTotalVolumeByMuscle' isn't defined for the type 'MuscleStimulusRepositoryImpl'.`

- [ ] **Step 7: Add it to the repository and the integration fake**

In `lib/domain/repositories/muscle_stimulus_repository.dart`, replace:

```dart
  Future<Either<Failure, double>> getTotalVolumeForMuscle(
    String muscleGroup, {
    DateTime? startDate,
    DateTime? endDate,
  });
```
with
```dart
  Future<Either<Failure, double>> getTotalVolumeForMuscle(
    String muscleGroup, {
    DateTime? startDate,
    DateTime? endDate,
  });

  /// Sum of [daily_volume] per muscle group owned by the current user,
  /// optionally constrained to [[startDate], [endDate]] inclusive. One query
  /// covers every muscle; a muscle with no rows is absent from the map.
  Future<Either<Failure, Map<String, double>>> getTotalVolumeByMuscle({
    DateTime? startDate,
    DateTime? endDate,
  });
```

In `lib/data/repositories/muscle_stimulus_repository_impl.dart`, replace:

```dart
  @override
  Future<Either<Failure, void>> deleteOlderThan(DateTime date) {
```
with
```dart
  @override
  Future<Either<Failure, Map<String, double>>> getTotalVolumeByMuscle({
    DateTime? startDate,
    DateTime? endDate,
  }) {
    return RepositoryGuard.run(() async {
      return localDataSource.getTotalVolumeByMuscle(
        startDate: startDate,
        endDate: endDate,
      );
    });
  }

  @override
  Future<Either<Failure, void>> deleteOlderThan(DateTime date) {
```

`FakeMuscleStimulusRepository` in `test/integration/muscle_map_lifecycle_test.dart` implements the interface directly, so add the new member. Replace:

```dart
  @override
  Future<Either<Failure, double>> getTotalVolumeForMuscle(
    String muscleGroup, {
    DateTime? startDate,
    DateTime? endDate,
  }) => throw UnimplementedError();
```
with
```dart
  @override
  Future<Either<Failure, double>> getTotalVolumeForMuscle(
    String muscleGroup, {
    DateTime? startDate,
    DateTime? endDate,
  }) => throw UnimplementedError();

  @override
  Future<Either<Failure, Map<String, double>>> getTotalVolumeByMuscle({
    DateTime? startDate,
    DateTime? endDate,
  }) => throw UnimplementedError();
```

Check that no other class implements the interface without the new method:

```sh
grep -rln "implements MuscleStimulusRepository\b" lib test | xargs grep -L "getTotalVolumeByMuscle\|extends Mock"
```
Expected: no output.

- [ ] **Step 8: Run the repository tests and watch them pass**

```sh
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
flutter test --reporter expanded test/data/repositories/muscle_stimulus_repository_impl_test.dart test/integration/muscle_map_lifecycle_test.dart
```

Expected: `All tests passed!`

- [ ] **Step 9: Write the failing use case tests (one repository call per period)**

Replace the whole of `test/domain/usecases/muscle_stimulus/get_muscle_visual_data_test.dart` with the file below. It keeps every behaviour the old file checked (daily-stimulus today, the fatigue decay and anchor cases, and month/all-time relative ranking), all now stubbed through the single calls. It adds:
- one test per period asserting a single repository call and no per-muscle reads,
- the read-failure behaviour of each period,
- non-canonical keys being ignored.

```dart
import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/constants/muscle_stimulus_constants.dart'
    as stimulus_constants;
import 'package:fitness_tracker/core/errors/failures.dart';
import 'package:fitness_tracker/domain/entities/muscle_stimulus.dart'
    as stimulus_entity;
import 'package:fitness_tracker/domain/entities/time_period.dart';
import 'package:fitness_tracker/domain/muscle_visual/muscle_visual_contract.dart';
import 'package:fitness_tracker/domain/repositories/muscle_stimulus_repository.dart';
import 'package:fitness_tracker/domain/usecases/muscle_stimulus/get_muscle_visual_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../integration/support/fake_clock.dart';

class MockMuscleStimulusRepository extends Mock
    implements MuscleStimulusRepository {}

void main() {
  late MockMuscleStimulusRepository repository;
  late GetMuscleVisualData usecase;

  const String testUserId = 'user-1';

  // Fixed clock: 2026-06-15 10:00. Month window: [2026-06-01, 2026-06-15].
  final DateTime fixedNow = DateTime(2026, 6, 15, 10);
  final DateTime todayStart = DateTime(2026, 6, 15);
  final DateTime monthStart = DateTime(2026, 6, 1);

  const List<String> allMuscles =
      stimulus_constants.MuscleStimulus.allMuscleGroups;

  setUp(() {
    repository = MockMuscleStimulusRepository();
    usecase = GetMuscleVisualData(repository, clock: FakeClock(fixedNow));
  });

  stimulus_entity.MuscleStimulus todayRow({
    required String muscleGroup,
    double dailyStimulus = 0.0,
    double fatigueScore = 0.0,
    int? fatigueAnchorTimestamp,
    int? lastSetTimestamp,
  }) {
    return stimulus_entity.MuscleStimulus(
      id: '$muscleGroup-today',
      ownerUserId: testUserId,
      muscleGroup: muscleGroup,
      date: todayStart,
      dailyStimulus: dailyStimulus,
      rollingWeeklyLoad: dailyStimulus,
      lastSetTimestamp: lastSetTimestamp,
      fatigueAnchorTimestamp: fatigueAnchorTimestamp,
      fatigueScore: fatigueScore,
      createdAt: todayStart,
      updatedAt: todayStart,
    );
  }

  void stubTodayRows(List<stimulus_entity.MuscleStimulus> rows) {
    when(
      () => repository.getAllStimulusForDate(todayStart),
    ).thenAnswer((_) async => Right(rows));
  }

  // ---------------------------------------------------------------------------
  // One repository call per period instead of one per muscle
  // ---------------------------------------------------------------------------

  group('one query for every muscle', () {
    void verifyNoPerMuscleReads() {
      verifyNever(
        () => repository.getStimulusByMuscleAndDate(
          muscleGroup: any(named: 'muscleGroup'),
          date: any(named: 'date'),
        ),
      );
      verifyNever(
        () => repository.getTotalVolumeForMuscle(
          any(),
          startDate: any(named: 'startDate'),
          endDate: any(named: 'endDate'),
        ),
      );
    }

    test('today makes a single getAllStimulusForDate call', () async {
      stubTodayRows(<stimulus_entity.MuscleStimulus>[]);

      await usecase(TimePeriod.today);

      verify(() => repository.getAllStimulusForDate(todayStart)).called(1);
      verifyNoPerMuscleReads();
    });

    test('fatigue (week) makes a single getAllStimulusForDate call', () async {
      stubTodayRows(<stimulus_entity.MuscleStimulus>[]);

      await usecase(TimePeriod.week);

      verify(() => repository.getAllStimulusForDate(todayStart)).called(1);
      verifyNoPerMuscleReads();
    });

    test('month makes a single getTotalVolumeByMuscle call over the '
        'calendar month', () async {
      when(
        () => repository.getTotalVolumeByMuscle(
          startDate: monthStart,
          endDate: todayStart,
        ),
      ).thenAnswer((_) async => const Right(<String, double>{}));

      await usecase(TimePeriod.month);

      verify(
        () => repository.getTotalVolumeByMuscle(
          startDate: monthStart,
          endDate: todayStart,
        ),
      ).called(1);
      verifyNoPerMuscleReads();
    });

    test(
      'all-time makes a single unbounded getTotalVolumeByMuscle call',
      () async {
        when(
          () => repository.getTotalVolumeByMuscle(),
        ).thenAnswer((_) async => const Right(<String, double>{}));

        await usecase(TimePeriod.allTime);

        verify(() => repository.getTotalVolumeByMuscle()).called(1);
        verifyNoPerMuscleReads();
      },
    );
  });

  // ---------------------------------------------------------------------------
  // Today: daily stimulus
  // ---------------------------------------------------------------------------

  group('Today', () {
    test(
      'today visuals use daily stimulus instead of decayed last-set stimulus',
      () async {
        stubTodayRows(<stimulus_entity.MuscleStimulus>[
          todayRow(
            muscleGroup: stimulus_constants.MuscleStimulus.quads,
            dailyStimulus: 8.0,
            lastSetTimestamp: fixedNow
                .subtract(const Duration(hours: 6))
                .millisecondsSinceEpoch,
          ),
        ]);

        final result = await usecase(TimePeriod.today);
        final visualData = result.getOrElse(
          () => throw StateError('expected data'),
        );
        final quads = visualData[stimulus_constants.MuscleStimulus.quads]!;

        expect(quads.totalStimulus, 8.0);
        expect(quads.bucket, MuscleVisualBucket.maximum);
        expect(quads.coverageState, MuscleVisualCoverageState.full);
      },
    );

    test(
      'returns untrained data for all muscles when user has no stimulus records',
      () async {
        stubTodayRows(<stimulus_entity.MuscleStimulus>[]);

        final result = await usecase(TimePeriod.today);
        final visualData = result.getOrElse(
          () => throw StateError('expected data'),
        );

        expect(visualData.keys, unorderedEquals(allMuscles));
        expect(
          visualData.values.every((data) => !data.hasTrained),
          isTrue,
          reason: 'a profile with no workouts should show no muscle activity',
        );
      },
    );

    test('a read failure renders every muscle untrained', () async {
      when(
        () => repository.getAllStimulusForDate(todayStart),
      ).thenAnswer((_) async => const Left(DatabaseFailure('db error')));

      final result = await usecase(TimePeriod.today);
      final visualData = result.getOrElse(
        () => throw StateError('expected data'),
      );

      expect(visualData.keys, unorderedEquals(allMuscles));
      expect(visualData.values.every((data) => !data.hasTrained), isTrue);
    });
  });

  // ---------------------------------------------------------------------------
  // Fatigue path (TimePeriod.week → 0–100 fatigue model)
  // ---------------------------------------------------------------------------
  //
  // The rebuild guarantees a today row for every ever-trained muscle, so
  // getAllStimulusForDate(today) is the only repository call this path makes.

  group('Fatigue path (TimePeriod.week)', () {
    test(
      'fatigue_score=70, fatigueAnchorTimestamp=today → current≈70 → heavy bucket (orange)',
      () async {
        const targetMuscle = stimulus_constants.MuscleStimulus.quads;
        stubTodayRows(<stimulus_entity.MuscleStimulus>[
          todayRow(
            muscleGroup: targetMuscle,
            lastSetTimestamp: todayStart.millisecondsSinceEpoch,
            fatigueAnchorTimestamp: todayStart.millisecondsSinceEpoch,
            fatigueScore: 70.0,
          ),
        ]);

        final result = await usecase(TimePeriod.week);
        final data = result.getOrElse(() => throw StateError('expected data'));
        final quads = data[targetMuscle]!;

        // daysSince = 0 → decayFatigue(70, 0) = 70 → 70/100 = 0.7 → [0.6,0.8) → heavy
        expect(quads.hasTrained, isTrue);
        expect(quads.bucket, MuscleVisualBucket.heavy);
      },
    );

    test(
      'fatigue_score=70, fatigueAnchorTimestamp=2 days ago → decayed to ~33 → light bucket (green)',
      () async {
        const targetMuscle = stimulus_constants.MuscleStimulus.lats;
        final twoDaysAgo = DateTime(2026, 6, 13);
        stubTodayRows(<stimulus_entity.MuscleStimulus>[
          todayRow(
            muscleGroup: targetMuscle,
            lastSetTimestamp: twoDaysAgo.millisecondsSinceEpoch,
            fatigueAnchorTimestamp: twoDaysAgo.millisecondsSinceEpoch,
            fatigueScore: 70.0,
          ),
        ]);

        final result = await usecase(TimePeriod.week);
        final data = result.getOrElse(() => throw StateError('expected data'));
        final lats = data[targetMuscle]!;

        // daysSince = 2 → 70 * exp(-(0.25*2 + 0.06*4)) = 70 * exp(-0.74) ≈ 33.4
        // 33.4/100 = 0.334 → [0.2, 0.4) → light
        expect(lats.hasTrained, isTrue);
        expect(lats.bucket, MuscleVisualBucket.light);
      },
    );

    // Regression: lastSetTimestamp (2026-06-13) can sit ahead of the fatigue
    // anchor (2026-06-09) — e.g. a later set that added no fatigue gain. The
    // read must decay from the anchor (6 days), not lastSetTimestamp (2 days).
    test(
      'anchor decoupling: fatigueScore=60, anchor=2026-06-09, lastSetTimestamp=2026-06-13, '
      'today=2026-06-15 → decays from anchor (6 days), not lastSetTimestamp (2 days)',
      () async {
        const targetMuscle = stimulus_constants.MuscleStimulus.chest;
        final anchorDay = DateTime(2026, 6, 9);
        final lastSetDay = DateTime(2026, 6, 13);
        stubTodayRows(<stimulus_entity.MuscleStimulus>[
          todayRow(
            muscleGroup: targetMuscle,
            lastSetTimestamp: lastSetDay.millisecondsSinceEpoch,
            fatigueAnchorTimestamp: anchorDay.millisecondsSinceEpoch,
            fatigueScore: 60.0,
          ),
        ]);

        final result = await usecase(TimePeriod.week);
        final data = result.getOrElse(() => throw StateError('expected data'));

        // decayFatigue(60, 6) ≈ 3.2 → below mild → untrained (recovered).
        // decayFatigue(60, 2) ≈ 28.6 would wrongly show the muscle trained.
        expect(
          data[targetMuscle]!.hasTrained,
          isFalse,
          reason:
              'decay from anchor (6 days) must yield near-zero fatigue → '
              'recovered/gray; decaying from lastSetTimestamp (2 days) would '
              'incorrectly show the muscle as trained',
        );
      },
    );

    test(
      'fatigue_score=10 (below 20 band) → hasTrained false (recovered/gray)',
      () async {
        const targetMuscle = stimulus_constants.MuscleStimulus.biceps;
        stubTodayRows(<stimulus_entity.MuscleStimulus>[
          todayRow(
            muscleGroup: targetMuscle,
            lastSetTimestamp: todayStart.millisecondsSinceEpoch,
            fatigueAnchorTimestamp: todayStart.millisecondsSinceEpoch,
            fatigueScore: 10.0,
          ),
        ]);

        final result = await usecase(TimePeriod.week);
        final data = result.getOrElse(() => throw StateError('expected data'));

        // 10/100 = 0.10 < 0.20 (fatigueBandMild) → hasTrained = false
        expect(data[targetMuscle]!.hasTrained, isFalse);
      },
    );

    test('no rows today → every muscle untrained/gray', () async {
      stubTodayRows(<stimulus_entity.MuscleStimulus>[]);

      final result = await usecase(TimePeriod.week);
      final data = result.getOrElse(() => throw StateError('expected data'));

      expect(data.keys, unorderedEquals(allMuscles));
      expect(
        data.values.every((d) => !d.hasTrained),
        isTrue,
        reason: 'no rows → every muscle untrained',
      );
    });

    test('row with fatigueScore=0 → short-circuits to untrained', () async {
      const targetMuscle = stimulus_constants.MuscleStimulus.triceps;
      stubTodayRows(<stimulus_entity.MuscleStimulus>[
        todayRow(
          muscleGroup: targetMuscle,
          lastSetTimestamp: todayStart.millisecondsSinceEpoch,
          fatigueAnchorTimestamp: todayStart.millisecondsSinceEpoch,
        ),
      ]);

      final result = await usecase(TimePeriod.week);
      final data = result.getOrElse(() => throw StateError('expected data'));

      expect(data[targetMuscle]!.hasTrained, isFalse);
    });

    test(
      'row with fatigueAnchorTimestamp=null → short-circuits to untrained '
      '(even with non-zero fatigueScore and non-null lastSetTimestamp)',
      () async {
        const targetMuscle = stimulus_constants.MuscleStimulus.triceps;
        stubTodayRows(<stimulus_entity.MuscleStimulus>[
          todayRow(
            muscleGroup: targetMuscle,
            lastSetTimestamp: todayStart.millisecondsSinceEpoch,
            fatigueScore: 40.0,
          ),
        ]);

        final result = await usecase(TimePeriod.week);
        final data = result.getOrElse(() => throw StateError('expected data'));

        // fatigueAnchorTimestamp == null → no accumulated fatigue → untrained
        expect(data[targetMuscle]!.hasTrained, isFalse);
      },
    );

    test('a read failure is reported, not hidden as untrained', () async {
      when(
        () => repository.getAllStimulusForDate(todayStart),
      ).thenAnswer((_) async => const Left(DatabaseFailure('db error')));

      final result = await usecase(TimePeriod.week);

      expect(result.isLeft(), isTrue);
      expect(
        result.fold((Failure failure) => failure.message, (_) => null),
        'db error',
      );
    });
  });

  // ---------------------------------------------------------------------------
  // All-time: relative total-volume ranking
  // ---------------------------------------------------------------------------
  //
  // Scenario: quads has 10 000 total volume (the maximum), chest has 2 000,
  // and every other muscle has no rows. Expected outcome:
  //   quads  → maximum bucket (ratio 1.0 → red)
  //   chest  → some trained bucket (ratio 0.2 → green)
  //   others → untrained (gray)

  group('All-time relative total-volume ranking', () {
    setUp(() {
      when(() => repository.getTotalVolumeByMuscle()).thenAnswer(
        (_) async => const Right(<String, double>{
          stimulus_constants.MuscleStimulus.quads: 10000.0,
          stimulus_constants.MuscleStimulus.chest: 2000.0,
        }),
      );
    });

    test('most-trained muscle (quads) reaches maximum bucket', () async {
      final result = await usecase(TimePeriod.allTime);
      final data = result.getOrElse(() => throw StateError('expected data'));

      expect(
        data[stimulus_constants.MuscleStimulus.quads]!.bucket,
        MuscleVisualBucket.maximum,
        reason: 'the muscle with the highest total volume must be maximum/red',
      );
      expect(data[stimulus_constants.MuscleStimulus.quads]!.hasTrained, isTrue);
    });

    test(
      'lightly-trained muscle (chest, 20 % of max) is trained/green',
      () async {
        final result = await usecase(TimePeriod.allTime);
        final data = result.getOrElse(() => throw StateError('expected data'));

        final chest = data[stimulus_constants.MuscleStimulus.chest]!;
        expect(
          chest.hasTrained,
          isTrue,
          reason: 'a muscle with non-zero total volume must be trained',
        );
        expect(
          chest.bucket,
          isNot(MuscleVisualBucket.maximum),
          reason: '20 %% of max must not be the maximum bucket',
        );
      },
    );

    test('muscles with no rows render as untrained (gray)', () async {
      final result = await usecase(TimePeriod.allTime);
      final data = result.getOrElse(() => throw StateError('expected data'));

      expect(data.keys, unorderedEquals(allMuscles));
      for (final m in allMuscles.where(
        (m) =>
            m != stimulus_constants.MuscleStimulus.quads &&
            m != stimulus_constants.MuscleStimulus.chest,
      )) {
        expect(
          data[m]!.hasTrained,
          isFalse,
          reason: '$m has 0 volume and must render as untrained',
        );
      }
    });

    test('no history at all → every muscle untrained', () async {
      when(
        () => repository.getTotalVolumeByMuscle(),
      ).thenAnswer((_) async => const Right(<String, double>{}));

      final result = await usecase(TimePeriod.allTime);
      final data = result.getOrElse(() => throw StateError('expected data'));

      expect(
        data.values.every((d) => !d.hasTrained),
        isTrue,
        reason: 'with no workout history, every muscle must be untrained/gray',
      );
    });

    test('a read failure renders every muscle untrained', () async {
      when(
        () => repository.getTotalVolumeByMuscle(),
      ).thenAnswer((_) async => const Left(DatabaseFailure('db error')));

      final result = await usecase(TimePeriod.allTime);
      final data = result.getOrElse(() => throw StateError('expected data'));

      expect(data.keys, unorderedEquals(allMuscles));
      expect(data.values.every((d) => !d.hasTrained), isTrue);
    });
  });

  // ---------------------------------------------------------------------------
  // Month: current calendar month, relative total-volume ranking
  // ---------------------------------------------------------------------------
  //
  // Scenario: quads has 8 000 in-month volume (maximum), lats has 1 600 (20 %),
  // all others have no rows.

  group('Month relative total-volume ranking', () {
    void stubMonthTotals(Map<String, double> totals) {
      when(
        () => repository.getTotalVolumeByMuscle(
          startDate: monthStart,
          endDate: todayStart,
        ),
      ).thenAnswer((_) async => Right(totals));
    }

    setUp(() {
      stubMonthTotals(const <String, double>{
        stimulus_constants.MuscleStimulus.quads: 8000.0,
        stimulus_constants.MuscleStimulus.lats: 1600.0,
      });
    });

    test('most-trained muscle (quads) reaches maximum bucket', () async {
      final result = await usecase(TimePeriod.month);
      final data = result.getOrElse(() => throw StateError('expected data'));

      expect(
        data[stimulus_constants.MuscleStimulus.quads]!.bucket,
        MuscleVisualBucket.maximum,
        reason: 'highest in-month volume must be maximum/red',
      );
      expect(data[stimulus_constants.MuscleStimulus.quads]!.hasTrained, isTrue);
    });

    test(
      'lightly-trained muscle (lats, 20 % of max) is trained and not maximum',
      () async {
        final result = await usecase(TimePeriod.month);
        final data = result.getOrElse(() => throw StateError('expected data'));

        final lats = data[stimulus_constants.MuscleStimulus.lats]!;
        expect(lats.hasTrained, isTrue);
        expect(
          lats.bucket,
          isNot(MuscleVisualBucket.maximum),
          reason: '20 %% of max must not be the maximum bucket',
        );
      },
    );

    test('muscles with no in-month rows render as untrained (gray)', () async {
      final result = await usecase(TimePeriod.month);
      final data = result.getOrElse(() => throw StateError('expected data'));

      for (final m in allMuscles.where(
        (m) =>
            m != stimulus_constants.MuscleStimulus.quads &&
            m != stimulus_constants.MuscleStimulus.lats,
      )) {
        expect(
          data[m]!.hasTrained,
          isFalse,
          reason: '$m has 0 in-month volume and must render as untrained',
        );
      }
    });

    test(
      'a key outside the 18 canonical muscles does not change the ranking',
      () async {
        stubMonthTotals(const <String, double>{
          stimulus_constants.MuscleStimulus.quads: 8000.0,
          'upper-chest': 99999.0,
        });

        final result = await usecase(TimePeriod.month);
        final data = result.getOrElse(() => throw StateError('expected data'));

        expect(data.keys, unorderedEquals(allMuscles));
        expect(
          data[stimulus_constants.MuscleStimulus.quads]!.bucket,
          MuscleVisualBucket.maximum,
        );
      },
    );

    test('empty month → all muscles untrained', () async {
      stubMonthTotals(const <String, double>{});

      final result = await usecase(TimePeriod.month);
      final data = result.getOrElse(() => throw StateError('expected data'));

      expect(
        data.values.every((d) => !d.hasTrained),
        isTrue,
        reason: 'no in-month sets → every muscle untrained/gray',
      );
    });
  });
}
```

- [ ] **Step 10: Run it against the old use case and watch it fail**

```sh
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
flutter test --reporter expanded test/domain/usecases/muscle_stimulus/get_muscle_visual_data_test.dart
```

Expected: `-25: Some tests failed.` All 25 fail, because the old use case still makes per-muscle calls that the new stubs do not answer.

- [ ] **Step 11: Rewrite the use case to make one call per period**

Replace the whole of `lib/domain/usecases/muscle_stimulus/get_muscle_visual_data.dart` with:

```dart
import 'package:dartz/dartz.dart';

import '../../../core/constants/muscle_stimulus_constants.dart';
import '../../../core/errors/failures.dart';
import '../../../core/time/clock.dart';
import '../../../core/time/system_clock.dart';
import '../../../core/utils/calendar_day.dart';
import '../../entities/muscle_stimulus.dart' as stimulus_entity;
import '../../entities/muscle_visual_data.dart';
import '../../entities/stimulus_calculation_rules.dart';
import '../../entities/time_period.dart';
import '../../muscle_visual/muscle_visual_contract.dart';
import '../../repositories/muscle_stimulus_repository.dart';

class GetMuscleVisualData {
  final MuscleStimulusRepository muscleStimulusRepository;
  final Clock _clock;

  const GetMuscleVisualData(
    this.muscleStimulusRepository, {
    Clock clock = const SystemClock(),
  }) : _clock = clock;

  Future<Either<Failure, Map<String, MuscleVisualData>>> call(
    TimePeriod period,
  ) async {
    try {
      switch (period) {
        case TimePeriod.today:
          return _getTodayVisualData();
        case TimePeriod.week:
          return _getWeekVisualData();
        case TimePeriod.month:
          return _getMonthVisualData();
        case TimePeriod.allTime:
          return _getAllTimeVisualData();
      }
    } catch (e) {
      return Left(UnexpectedFailure('Failed to get visual data: $e'));
    }
  }

  Future<Either<Failure, Map<String, MuscleVisualData>>>
  _getTodayVisualData() async {
    try {
      final today = _clock.now();
      final todayStart = DateTime(today.year, today.month, today.day);
      final aggregationMode = MuscleVisualContract.aggregationModeForPeriod(
        TimePeriod.today,
      );

      // One query for every muscle's row today. A read failure renders every
      // muscle untrained, as the old per-muscle reads did.
      final rowsResult = await muscleStimulusRepository.getAllStimulusForDate(
        todayStart,
      );
      final rowsByMuscle = rowsResult.fold(
        (_) => const <String, stimulus_entity.MuscleStimulus>{},
        _indexByMuscle,
      );

      final visualData = <String, MuscleVisualData>{};
      for (final muscleGroup in MuscleStimulus.allMuscleGroups) {
        final stimulus = rowsByMuscle[muscleGroup];
        visualData[muscleGroup] = stimulus == null
            ? MuscleVisualData.untrained(
                muscleGroup,
                aggregationMode: aggregationMode,
              )
            : _buildVisualData(
                muscleGroup: muscleGroup,
                stimulus: stimulus.dailyStimulus,
                threshold: MuscleStimulus.dailyThreshold,
                aggregationMode: aggregationMode,
              );
      }

      return Right(visualData);
    } catch (e) {
      return Left(UnexpectedFailure('Failed to get today visual data: $e'));
    }
  }

  Future<Either<Failure, Map<String, MuscleVisualData>>>
  _getWeekVisualData() async {
    try {
      final now = _clock.now();
      final todayStart = CalendarDay.startOfDay(now);
      final mode = MuscleVisualContract.aggregationModeForPeriod(
        TimePeriod.week,
      );

      // One query for every muscle's row today.
      final rowsResult = await muscleStimulusRepository.getAllStimulusForDate(
        todayStart,
      );

      // Propagate repository failures — silently treating them as untrained
      // would hide real errors on the default (fatigue) view.
      return rowsResult.fold((failure) => Left(failure), (rows) {
        final rowsByMuscle = _indexByMuscle(rows);
        final visual = <String, MuscleVisualData>{};

        for (final muscle in MuscleStimulus.allMuscleGroups) {
          final row = rowsByMuscle[muscle];

          if (row == null ||
              row.fatigueAnchorTimestamp == null ||
              row.fatigueScore <= 0) {
            visual[muscle] = MuscleVisualData.untrained(
              muscle,
              aggregationMode: mode,
            );
            continue;
          }

          final anchorDay = CalendarDay.startOfDay(
            DateTime.fromMillisecondsSinceEpoch(row.fatigueAnchorTimestamp!),
          );
          final daysSince = CalendarDay.calendarDaysBetween(
            anchorDay,
            todayStart,
          );
          final current = StimulusCalculationRules.decayFatigue(
            row.fatigueScore,
            daysSince,
          );

          visual[muscle] = current <= 0
              ? MuscleVisualData.untrained(muscle, aggregationMode: mode)
              : MuscleVisualData.fromFatigue(
                  muscleGroup: muscle,
                  fatigue: current,
                  aggregationMode: mode,
                );
        }
        return Right(visual);
      });
    } catch (e) {
      return Left(UnexpectedFailure('Failed to get fatigue visual data: $e'));
    }
  }

  Future<Either<Failure, Map<String, MuscleVisualData>>>
  _getMonthVisualData() async {
    try {
      final now = _clock.now();
      // Calendar-month window: 1st of month (local midnight) → today (inclusive).
      final monthStart = DateTime(now.year, now.month, 1);
      final todayStart = CalendarDay.startOfDay(now);

      // One GROUP BY query for every muscle's in-month total.
      final totalsResult = await muscleStimulusRepository
          .getTotalVolumeByMuscle(startDate: monthStart, endDate: todayStart);

      return Right(
        _buildRelativeVolumeData(
          _canonicalTotals(totalsResult),
          MuscleVisualContract.aggregationModeForPeriod(TimePeriod.month),
        ),
      );
    } catch (e) {
      return Left(UnexpectedFailure('Failed to get month visual data: $e'));
    }
  }

  Future<Either<Failure, Map<String, MuscleVisualData>>>
  _getAllTimeVisualData() async {
    try {
      // All-time: each muscle ranked by its lifetime total volume (Σ
      // daily_volume) relative to the most-trained muscle.  Previously used
      // peak single-day daily_stimulus; now uses total volume so heavier,
      // higher-rep muscles correctly outrank lower-volume muscles.
      // One GROUP BY query for every muscle's lifetime total.
      final totalsResult = await muscleStimulusRepository
          .getTotalVolumeByMuscle();

      return Right(
        _buildRelativeVolumeData(
          _canonicalTotals(totalsResult),
          MuscleVisualContract.aggregationModeForPeriod(TimePeriod.allTime),
        ),
      );
    } catch (e) {
      return Left(UnexpectedFailure('Failed to get all time visual data: $e'));
    }
  }

  /// Indexes one day's rows by muscle group. The table is unique on
  /// (owner, muscle, date), so no row is dropped.
  static Map<String, stimulus_entity.MuscleStimulus> _indexByMuscle(
    List<stimulus_entity.MuscleStimulus> rows,
  ) {
    return <String, stimulus_entity.MuscleStimulus>{
      for (final row in rows) row.muscleGroup: row,
    };
  }

  /// One total per canonical muscle group: a muscle with no rows counts as 0,
  /// keys outside [MuscleStimulus.allMuscleGroups] are ignored, and a read
  /// failure counts as no volume anywhere (every muscle renders untrained),
  /// as the old per-muscle reads did.
  static Map<String, double> _canonicalTotals(
    Either<Failure, Map<String, double>> totalsResult,
  ) {
    final totals = totalsResult.getOrElse(() => const <String, double>{});
    return <String, double>{
      for (final muscle in MuscleStimulus.allMuscleGroups)
        muscle: totals[muscle] ?? 0.0,
    };
  }

  /// Builds a relative-volume map: the muscle with the highest total is
  /// normalised to 1.0 (red); all others scale proportionally; 0-volume
  /// muscles render as [MuscleVisualData.untrained] (gray).
  ///
  /// Shared by All-time (full history) and Month (calendar-month window).
  Map<String, MuscleVisualData> _buildRelativeVolumeData(
    Map<String, double> totalsByMuscle,
    MuscleVisualAggregationMode mode,
  ) {
    final maxTotal = totalsByMuscle.values.fold<double>(
      0.0,
      (a, b) => b > a ? b : a,
    );
    // Avoid division by zero when no sets have ever been logged.
    final threshold = maxTotal > 0 ? maxTotal : 1.0;

    return {
      for (final entry in totalsByMuscle.entries)
        entry.key: entry.value <= 0
            ? MuscleVisualData.untrained(entry.key, aggregationMode: mode)
            : MuscleVisualData.fromStimulus(
                muscleGroup: entry.key,
                stimulus: entry.value,
                threshold: threshold,
                aggregationMode: mode,
              ),
    };
  }

  MuscleVisualData _buildVisualData({
    required String muscleGroup,
    required double stimulus,
    required double threshold,
    required MuscleVisualAggregationMode aggregationMode,
  }) {
    return MuscleVisualData.fromStimulus(
      muscleGroup: muscleGroup,
      stimulus: stimulus,
      threshold: threshold,
      aggregationMode: aggregationMode,
    );
  }

  Future<Either<Failure, Map<String, MuscleVisualData>>>
  getVisualDataForMuscles(TimePeriod period, List<String> muscleGroups) async {
    final allDataResult = await call(period);

    return allDataResult.fold((failure) => Left(failure), (allData) {
      final filteredData = <String, MuscleVisualData>{};

      for (final muscleGroup in muscleGroups) {
        if (allData.containsKey(muscleGroup)) {
          filteredData[muscleGroup] = allData[muscleGroup]!;
        }
      }

      return Right(filteredData);
    });
  }
}
```

Behaviour kept from the per-muscle version:
- Today: a read failure renders every muscle untrained.
- Fatigue: a read failure is returned as `Left`.
- Month and all-time: a read failure counts as zero volume.
- The relative ranking only considers the 18 canonical muscle groups.

- [ ] **Step 12: Run the muscle-map suites and watch them pass**

```sh
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
flutter test --reporter expanded test/domain/usecases/muscle_stimulus test/data test/integration test/features/home
flutter analyze --no-fatal-infos lib/domain lib/data | grep -E "^\s*(warning|error) " || echo "no warnings or errors"
```

Expected: `All tests passed!` and `no warnings or errors`.

- [ ] **Step 13: Commit**

```sh
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
dart format lib/data lib/domain test/data test/domain test/integration
dart run tool/check_conventions.dart
git add lib/data/datasources/local/muscle_stimulus_local_datasource.dart \
  lib/domain/repositories/muscle_stimulus_repository.dart \
  lib/data/repositories/muscle_stimulus_repository_impl.dart \
  lib/domain/usecases/muscle_stimulus/get_muscle_visual_data.dart \
  test/data/datasources/local/muscle_stimulus_local_datasource_impl_test.dart \
  test/data/repositories/muscle_stimulus_repository_impl_test.dart \
  test/domain/usecases/muscle_stimulus/get_muscle_visual_data_test.dart \
  test/integration/muscle_map_lifecycle_test.dart
git commit -m "$(cat <<'EOF'
perf(home): load the muscle map with one query instead of one per muscle

Today and fatigue read every muscle's row for today with a single
getAllStimulusForDate call; month and all-time sum daily volume per
muscle with one owner-scoped GROUP BY query
(MuscleStimulusRepository.getTotalVolumeByMuscle). Each period now makes
one repository call instead of 18.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
EOF
)"
```

---

### Task 14: History shows the last day of the month; audit every date-range call

Spec §6.6. `HistoryBloc._loadMonthData` ends the month at `DateTime(month.year, month.month + 1, 0)`, which is 00:00 on the last day. `WorkoutSetLocalDataSourceImpl.getSetsByDateRange` compares that bound, as a UTC ISO string, against each set's full timestamp. So every set logged on the last day of a month after midnight is missing from History. The fix adds `CalendarDay.endOfDay` (23:59:59.999 local) and uses it at every inclusive end bound the audit flags.

**Audit of every date-range call site in `lib/`** (line numbers as on `main` at plan time; Tasks 1–11 may shift them):

| # | Call site | Range it asks for | Verdict |
|---|---|---|---|
| 1 | `lib/features/history/presentation/bloc/history_bloc.dart:174-186` `_loadMonthData` → `GetSetsByDateRange`, `GetLogsByDateRange` | 1st 00:00 → last day **00:00** | **Broken.** Sets after midnight on the last day are dropped; the remote nutrition fetch drops logs too. Fixed: `CalendarDay.endOfDay`. |
| 2 | `lib/data/datasources/local/workout_set_local_datasource_impl.dart:72` `getSetsByDateRange` | caller's bounds, inclusive, as UTC ISO strings | Correct once the caller's end is right. An ffi test pins that an `endOfDay` bound includes a set in the day's last millisecond. |
| 3 | `lib/data/datasources/local/nutrition_log_local_datasource_impl.dart:78` `getLogsByDateRange` | end normalised to **23:59:59** | **Broken (last second).** A log at 23:59:59.5 is dropped. Fixed. |
| 4 | same file `:45` `getLogsByDate` (→ `GetLogsForDate`: Home intake, Log's nutrition day) | 00:00 → **23:59:59** | **Broken (last second).** Fixed. |
| 5 | same file `:509` `getDailyMacros` (→ `GetDailyMacros`: Home intake, Log macros) | 00:00 → **23:59:59** | **Broken (last second).** Fixed. |
| 6 | same file `:453` `deleteLogsByDate` | 00:00 → **23:59:59** | Not called by the app; the repository deletes via `getLogsByDate`. Fixed for consistency. |
| 7 | same file `:154` `getWeeklyLogs` | Monday → now, through #3 | Correct once #3 normalises the end to end of day. Not called by any use case. |
| 8 | `lib/data/repositories/nutrition_log_repository_impl.dart:161` `getLogsByDate`, remote window | 00:00 → **23:59:59** | **Broken (last second)** on the `remoteThenLocal` path. After Task 8 screens no longer select that path, but it still compiles and is tested. Fixed. |
| 9 | same file `:255` `getWeeklyLogs`, remote path | Monday → now | Not called by any use case. No change. |
| 10 | `lib/data/repositories/workout_set_repository_impl.dart:115` `getSetsByDateRange` remote path → `supabase_workout_set_remote_datasource.dart:117` `fetchByDateRange` | caller's bounds, `gte`/`lte` | Correct; picks up #1's fix. |
| 11 | `lib/data/datasources/remote/supabase_nutrition_log_remote_datasource.dart:150` `fetchByDateRange` | caller's bounds, `gte`/`lte` | Correct; picks up #1's and #8's fixes. |
| 12 | same file `:65` `getLogsByDate` / `:73` `getLogsByDateRange` | `[start, start + 1 day)` half-open | Not called; the repository only uses `fetchByDateRange`. No change. |
| 13 | `lib/domain/usecases/workout_sets/get_weekly_sets.dart:17` (→ `WorkoutBloc`: Log's week feed, "today so far", insight) | Monday 00:00 → `DateTime.now()` | **At risk.** A set dated later today, for example synced from a device whose clock runs ahead, stays hidden until this clock catches up. Fixed: end of today; the use case now takes a `Clock`. |
| 14 | `lib/features/home/application/usecases/load_home_dashboard_data.dart:81-94` → `MuscleLoadResolver.getSetCountsByMuscle` / `getTotalSetCount` | Monday 00:00 → `now` | **At risk**, same as #13. Fixed: end of today. |
| 15 | `lib/domain/services/muscle_load_resolver_impl.dart:27, 72, 111` | passes the caller's range to `getSetsByDateRange` | Correct; picks up #14's fix. |
| 16 | `lib/domain/usecases/muscle_stimulus/get_muscle_visual_data.dart` month (`monthStart` → `todayStart`), Task 13's `getTotalVolumeByMuscle` | `YYYY-MM-DD` day strings | Correct: day-granular, today included. |
| 17 | `lib/domain/usecases/muscle_stimulus/record_workout_set.dart:153-160` stimulus lookback | `date − 30 d` → `date − 1 d`, day strings | Correct for this bug: it means "before today". It steps with `subtract(Duration(days: 1))`, which is not DST-safe. That is a different bug and out of scope here; it is reported to the coordinator. |
| 18 | `lib/domain/entities/time_period.dart:33` `TimePeriod.getDateRange` / `DateRange` | day-granular | Not called anywhere in `lib/`. No change. |
| 19 | `lib/domain/usecases/muscle_stimulus/rebuild_muscle_stimulus_from_workout_history.dart` | reads all sets; iterates days with `CalendarDay.nextDay` | No range query. Correct. |
| 20 | Sync `fetchSince` (`gt('updated_at', since)`) in the Supabase remote datasources | a watermark, not a calendar range | Not this bug class. The watermark margin is Task 5. |
| 21 | Forwarders: the `GetSetsByDateRange` / `GetLogsByDateRange` use cases; `getTodayLogs` (local datasource `:147`, repository `:251`); repository `getDailyMacros` (`:378`, which falls back to `getLogsByDate`); `NutritionLogBloc` → `GetDailyMacros(date)` | pass the caller's date or range through | Correct. They pick up the fixes in #1, #4, #5 and #8. |

**Files:**
- Modify: `lib/core/utils/calendar_day.dart` (add `endOfDay`)
- Modify: `lib/features/history/presentation/bloc/history_bloc.dart` (`_loadMonthData`)
- Modify: `lib/data/datasources/local/nutrition_log_local_datasource_impl.dart` (`getLogsByDate`, `getLogsByDateRange`, `deleteLogsByDate`, `getDailyMacros`)
- Modify: `lib/data/repositories/nutrition_log_repository_impl.dart` (`getLogsByDate` remote window)
- Modify: `lib/domain/usecases/workout_sets/get_weekly_sets.dart`
- Modify: `lib/injection/modules/register_workout_module.dart` (`GetWeeklySets` gets `clock: sl()`)
- Modify: `lib/features/home/application/usecases/load_home_dashboard_data.dart` (`_loadWeeklyMuscleLoad`)
- Test: `test/core/utils/calendar_day_test.dart`
- Test: `test/features/history/application/history_bloc_test.dart`
- Test: `test/data/datasources/local/workout_set_local_datasource_impl_test.dart` (sqflite ffi)
- Test: `test/data/datasources/local/nutrition_log_local_datasource_impl_test.dart` (sqflite ffi)
- Test: `test/data/repositories/nutrition_log_repository_impl_test.dart`
- Test: `test/domain/usecases/workout_sets/get_weekly_sets_test.dart`
- Test: `test/features/home/application/usecases/load_home_dashboard_data_test.dart`

**Interfaces:**
- Consumes: `Clock` / `SystemClock` (`lib/core/time/`), registered as a `Clock` lazy singleton in `register_core_module.dart`; `FakeClock` (`test/integration/support/fake_clock.dart`).
- Produces:
  ```dart
  // lib/core/utils/calendar_day.dart
  static DateTime endOfDay(DateTime date); // DateTime(y, m, d, 23, 59, 59, 999), local
  // lib/domain/usecases/workout_sets/get_weekly_sets.dart
  const GetWeeklySets(WorkoutSetRepository repository, {required AuthenticatedDataSourcePreferenceResolver sourcePreferenceResolver, Clock clock = const SystemClock()});
  ```

- [ ] **Step 1: Re-check the audit against the current tree**

```sh
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
grep -rn "getSetsByDateRange\|getLogsByDateRange\|fetchByDateRange\|getLogsByDate(\|getDailyMacros(\|month + 1, 0\|23, 59, 59\|end: now\|endDate = DateTime.now()" lib --include=*.dart
```

Expected: every hit that builds or forwards a date range belongs to one of the 21 rows above. Interface declarations, `noop_*` stubs, DI registrations and field declarations also match the pattern; they are not call sites. If Tasks 1–11 added a new call site, give it a verdict with the same rule before going on: an inclusive end must not stop before the end of the last day it is meant to cover. If it is broken, fix it with `CalendarDay.endOfDay` in this task, with a test.

- [ ] **Step 2: Write the failing `CalendarDay.endOfDay` tests**

In `test/core/utils/calendar_day_test.dart`, insert immediately before `  group('CalendarDay.nextDay', () {`:

```dart
  group('CalendarDay.endOfDay', () {
    test('returns the last millisecond of the calendar day', () {
      expect(
        CalendarDay.endOfDay(DateTime(2026, 6, 3, 14, 30)),
        DateTime(2026, 6, 3, 23, 59, 59, 999),
      );
    });

    test('works on the day-0 month-end idiom', () {
      // DateTime(y, m + 1, 0) is the last day of month m.
      expect(
        CalendarDay.endOfDay(DateTime(2024, 2, 0)),
        DateTime(2024, 1, 31, 23, 59, 59, 999),
      );
    });

    test('a 21:00 timestamp on that day is inside the bound', () {
      final DateTime end = CalendarDay.endOfDay(DateTime(2024, 1, 31));

      expect(DateTime(2024, 1, 31, 21).isAfter(end), isFalse);
      expect(DateTime(2024, 2, 1).isAfter(end), isTrue);
    });
  });

```

- [ ] **Step 3: Run them and watch them fail**

```sh
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
flutter test --reporter expanded test/core/utils/calendar_day_test.dart
```

Expected: FAIL at load time with `Error: Member not found: 'CalendarDay.endOfDay'.`

- [ ] **Step 4: Add `CalendarDay.endOfDay`**

In `lib/core/utils/calendar_day.dart`, replace:

```dart
  static DateTime startOfDay(DateTime date) =>
      DateTime(date.year, date.month, date.day);
```
with
```dart
  static DateTime startOfDay(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  /// Returns the last millisecond (23:59:59.999 local) of [date]'s calendar
  /// day — the inclusive end bound for any range that must cover that whole
  /// day.
  ///
  /// Stored timestamps carry a time of day, so an inclusive end at local
  /// midnight (`DateTime(y, m, d)`) or at `23:59:59` silently drops entries
  /// logged later that day. Compared as UTC ISO strings, `…59.999Z` also
  /// sorts after any stored microsecond value in that last millisecond,
  /// because `Z` sorts after every digit.
  static DateTime endOfDay(DateTime date) =>
      DateTime(date.year, date.month, date.day, 23, 59, 59, 999);
```

- [ ] **Step 5: Run the `CalendarDay` tests and watch them pass**

```sh
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
flutter test --reporter expanded test/core/utils/calendar_day_test.dart
```

Expected: `All tests passed!`

- [ ] **Step 6: Write the failing History tests (a set at 21:00 on the last day)**

In `test/features/history/application/history_bloc_test.dart`, the test `'refreshes the currently loaded month'` pins the old end bound. Update its two `verify` calls:

```dart
          () => mockGetSetsByDateRange(
            startDate: DateTime(2024, 1, 1),
            endDate: DateTime(2024, 1, 31),
          ),
```
becomes
```dart
          () => mockGetSetsByDateRange(
            startDate: DateTime(2024, 1, 1),
            endDate: DateTime(2024, 1, 31, 23, 59, 59, 999),
          ),
```
and
```dart
          () => mockGetLogsByDateRange(
            startDate: DateTime(2024, 1, 1),
            endDate: DateTime(2024, 1, 31),
          ),
```
becomes
```dart
          () => mockGetLogsByDateRange(
            startDate: DateTime(2024, 1, 1),
            endDate: DateTime(2024, 1, 31, 23, 59, 59, 999),
          ),
```

Then insert immediately before `    test(\n      'emits HistoryMutationFailedEffect alongside HistoryError when DeleteSetEvent fails',`. The stub filters like the local datasource: both bounds inclusive, compared against the set's full timestamp.

```dart
    blocTest<HistoryBloc, HistoryState>(
      "includes a set logged at 21:00 on the month's last day",
      build: () {
        final WorkoutSet lastDayEvening = buildWorkoutSet(
          id: 'set-last-day',
          date: DateTime(2024, 1, 31, 21),
          createdAt: DateTime(2024, 1, 31, 21),
        );
        // Mirrors the local datasource: both bounds are inclusive and are
        // compared against the set's full timestamp.
        when(
          () => mockGetSetsByDateRange(
            startDate: any(named: 'startDate'),
            endDate: any(named: 'endDate'),
          ),
        ).thenAnswer((Invocation invocation) async {
          final DateTime start =
              invocation.namedArguments[#startDate] as DateTime;
          final DateTime end = invocation.namedArguments[#endDate] as DateTime;
          return Right<Failure, List<WorkoutSet>>(
            <WorkoutSet>[lastDayEvening]
                .where((s) => !s.date.isBefore(start) && !s.date.isAfter(end))
                .toList(),
          );
        });
        when(
          () => mockGetLogsByDateRange(
            startDate: any(named: 'startDate'),
            endDate: any(named: 'endDate'),
          ),
        ).thenAnswer((_) async => const Right(<NutritionLog>[]));
        return bloc;
      },
      act: (bloc) => bloc.add(LoadMonthSetsEvent(january)),
      expect: () => <Matcher>[
        isA<HistoryLoading>(),
        isA<HistoryLoaded>().having(
          (state) => state.monthSets[DateTime(2024, 1, 31)]?.length,
          'sets on Jan 31',
          1,
        ),
      ],
    );

```

In `test/data/datasources/local/workout_set_local_datasource_impl_test.dart`, add the import after `import 'package:fitness_tracker/core/session/current_user_id_resolver.dart';`:

```dart
import 'package:fitness_tracker/core/utils/calendar_day.dart';
```

and inside `group('WorkoutSetLocalDataSourceImpl getSetsByDateRange UTC bounds', () {`, after the existing `'a set with date = now is returned by a 7-day window'` test, add:

```dart

    test('an end bound at CalendarDay.endOfDay includes a set in the last '
        'millisecond of that day', () async {
      final DateTime lastMoment = DateTime(2026, 3, 31, 23, 59, 59, 999, 500);
      await dataSource.addSet(
        buildSet(id: 'last-moment', exerciseId: 'bench', date: lastMoment),
      );

      final sets = await dataSource.getSetsByDateRange(
        DateTime(2026, 3, 1),
        CalendarDay.endOfDay(DateTime(2026, 3, 31)),
      );

      expect(sets.map((s) => s.id).toList(), contains('last-moment'));
    });
```

- [ ] **Step 7: Run them and watch the History ones fail**

```sh
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
flutter test --reporter expanded test/features/history/application/history_bloc_test.dart test/data/datasources/local/workout_set_local_datasource_impl_test.dart
```

Expected: 2 failures, both in `history_bloc_test.dart`.
- `refreshes the currently loaded month` fails with `No matching calls`, because the bloc still passes `2024-01-31 00:00`.
- `includes a set logged at 21:00 on the month's last day` fails because `sets on Jan 31` is `<null>`.

The new datasource test passes straight away. It pins the ISO-string comparison the fix depends on: a stored `…59.999500Z` sorts before the bound `…59.999Z`.

- [ ] **Step 8: End the History month at the last millisecond of its last day**

In `lib/features/history/presentation/bloc/history_bloc.dart`, add the import after `import '../../../../core/bloc/bloc_effects_mixin.dart';`:

```dart
import '../../../../core/utils/calendar_day.dart';
```

and in `_loadMonthData` replace:

```dart
    final DateTime firstDay = DateTime(month.year, month.month, 1);
    final DateTime lastDay = DateTime(month.year, month.month + 1, 0);

    final dynamic setsResult = await getSetsByDateRange(
      startDate: firstDay,
      endDate: lastDay,
    );

    final dynamic nutritionResult = await getNutritionLogsByDateRange(
      startDate: firstDay,
      endDate: lastDay,
    );
```
with
```dart
    final DateTime firstDay = DateTime(month.year, month.month, 1);
    // Inclusive end: the last millisecond of the month's last day. Sets and
    // logs carry full timestamps, so ending at that day's midnight dropped
    // everything logged on it.
    final DateTime monthEnd = CalendarDay.endOfDay(
      DateTime(month.year, month.month + 1, 0),
    );

    final dynamic setsResult = await getSetsByDateRange(
      startDate: firstDay,
      endDate: monthEnd,
    );

    final dynamic nutritionResult = await getNutritionLogsByDateRange(
      startDate: firstDay,
      endDate: monthEnd,
    );
```

- [ ] **Step 9: Run the History tests and watch them pass**

```sh
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
flutter test --reporter expanded test/features/history test/data/datasources/local/workout_set_local_datasource_impl_test.dart
```

Expected: `All tests passed!`

- [ ] **Step 10: Write the failing nutrition tests (a log in the last second of the day)**

In `test/data/datasources/local/nutrition_log_local_datasource_impl_test.dart`, inside `group('NutritionLogLocalDataSourceImpl UTC date bounds', () {`, after the existing `'a log at 23:30 local is returned by getLogsByDate for that local day'` test (before the group's closing `});`), add:

```dart

    test(
      'getLogsByDate includes a log in the last second of the day',
      () async {
        await dataSource.insertLog(
          buildLog(
            id: 'last-second',
            loggedAt: DateTime(2026, 3, 22, 23, 59, 59, 500),
          ),
        );

        final logs = await dataSource.getLogsByDate(DateTime(2026, 3, 22));

        expect(logs.map((l) => l.id).toList(), contains('last-second'));
      },
    );

    test(
      'getLogsByDateRange includes a log in the last second of the end day',
      () async {
        await dataSource.insertLog(
          buildLog(
            id: 'last-second-range',
            loggedAt: DateTime(2026, 3, 22, 23, 59, 59, 500),
          ),
        );

        final logs = await dataSource.getLogsByDateRange(
          DateTime(2026, 3, 1),
          DateTime(2026, 3, 22),
        );

        expect(logs.map((l) => l.id).toList(), contains('last-second-range'));
      },
    );

    test('getDailyMacros counts a log in the last second of the day', () async {
      await dataSource.insertLog(
        buildLog(
          id: 'last-second-macros',
          loggedAt: DateTime(2026, 3, 22, 23, 59, 59, 500),
        ),
      );

      final macros = await dataSource.getDailyMacros(DateTime(2026, 3, 22));

      expect(macros['logsCount'], 1);
      expect(macros['totalCalories'], 310);
    });

    test(
      'deleteLogsByDate removes a log in the last second of the day',
      () async {
        await dataSource.insertLog(
          buildLog(
            id: 'last-second-delete',
            loggedAt: DateTime(2026, 3, 22, 23, 59, 59, 500),
          ),
        );

        await dataSource.deleteLogsByDate(DateTime(2026, 3, 22));

        expect(await dataSource.getAllLogs(), isEmpty);
      },
    );
```

In `test/data/repositories/nutrition_log_repository_impl_test.dart`, inside `group('NutritionLogRepositoryImpl.getLogsByDate', () {`, insert immediately before `    test('falls back to local getLogsByDate when remote throws', () async {`:

```dart
    test(
      'remoteThenLocal day window ends at the last millisecond of the day',
      () async {
        when(() => remoteDataSource.isConfigured).thenReturn(true);
        when(
          () => localDataSource.getLogsByDate(targetDate),
        ).thenAnswer((_) async => const <NutritionLogModel>[]);
        when(
          () => remoteDataSource.fetchByDateRange(
            startDate: any(named: 'startDate'),
            endDate: any(named: 'endDate'),
          ),
        ).thenAnswer((_) async => const <NutritionLog>[]);
        when(
          () => localDataSource.mergeRemoteLogs(any()),
        ).thenAnswer((_) async {});

        await repository.getLogsByDate(
          targetDate,
          sourcePreference: DataSourcePreference.remoteThenLocal,
        );

        verify(
          () => remoteDataSource.fetchByDateRange(
            startDate: DateTime(2026, 3, 21),
            endDate: DateTime(2026, 3, 21, 23, 59, 59, 999),
          ),
        ).called(1);
      },
    );

```

- [ ] **Step 11: Run them and watch them fail**

```sh
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
flutter test --reporter expanded test/data/datasources/local/nutrition_log_local_datasource_impl_test.dart test/data/repositories/nutrition_log_repository_impl_test.dart
```

Expected: 5 failures, exactly the 5 new tests. The 23:59:59.500 log is outside the old `23:59:59` bound, and the repository verify finds no call with `…23:59:59.999`.

- [ ] **Step 12: End every nutrition day bound at `CalendarDay.endOfDay`**

In `lib/data/datasources/local/nutrition_log_local_datasource_impl.dart`, add the import before `import '../../../core/utils/date_serialization.dart';`:

```dart
import '../../../core/utils/calendar_day.dart';
```

Replace all 3 occurrences of `getLogsByDate`, `deleteLogsByDate` and `getDailyMacros` (Edit with `replace_all: true`):

```dart
      final endOfDay = DateTime(date.year, date.month, date.day, 23, 59, 59);
```
→
```dart
      final endOfDay = CalendarDay.endOfDay(date);
```

and in `getLogsByDateRange` replace:

```dart
      final end = DateTime(
        endDate.year,
        endDate.month,
        endDate.day,
        23,
        59,
        59,
      );
```
with
```dart
      final end = CalendarDay.endOfDay(endDate);
```

In `lib/data/repositories/nutrition_log_repository_impl.dart`, add the import after `import '../../core/sync/local_remote_merge.dart';`:

```dart
import '../../core/utils/calendar_day.dart';
```

and in `getLogsByDate` replace:

```dart
      final endOfDay = DateTime(date.year, date.month, date.day, 23, 59, 59);
```
with
```dart
      final endOfDay = CalendarDay.endOfDay(date);
```

- [ ] **Step 13: Run the nutrition tests and watch them pass**

```sh
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
flutter test --reporter expanded test/data/datasources/local/nutrition_log_local_datasource_impl_test.dart test/data/repositories/nutrition_log_repository_impl_test.dart
grep -rn "23, 59, 59)" lib --include=*.dart
```

Expected: `All tests passed!`. The `grep` prints only `lib/core/utils/input_validators.dart:134`, a "not in the future" validator that is not a range query and is unchanged.

- [ ] **Step 14: Write the failing weekly-range tests (a set at 21:00 today)**

In `test/domain/usecases/workout_sets/get_weekly_sets_test.dart`, add after `import 'package:mocktail/mocktail.dart';`:

```dart

import '../../../integration/support/fake_clock.dart';
```

and before the file's final `}` add:

```dart

  test('the week runs from Monday 00:00 to the end of today, so a set '
      'dated later today (21:00) is inside it', () async {
    // Wednesday 2026-06-17, 20:00 — earlier than the 21:00 set.
    final GetWeeklySets clockedUsecase = GetWeeklySets(
      repository,
      sourcePreferenceResolver: resolver,
      clock: FakeClock(DateTime(2026, 6, 17, 20)),
    );
    when(
      () => resolver.resolveReadPreference(),
    ).thenAnswer((_) async => DataSourcePreference.localOnly);
    when(
      () => repository.getSetsByDateRange(
        any(),
        any(),
        sourcePreference: DataSourcePreference.localOnly,
      ),
    ).thenAnswer((_) async => const Right(<WorkoutSet>[]));

    await clockedUsecase();

    verify(
      () => repository.getSetsByDateRange(
        DateTime(2026, 6, 15),
        DateTime(2026, 6, 17, 23, 59, 59, 999),
        sourcePreference: DataSourcePreference.localOnly,
      ),
    ).called(1);
  });
```

In `test/features/home/application/usecases/load_home_dashboard_data_test.dart`, add after `import 'package:mocktail/mocktail.dart';`:

```dart

import '../../../../integration/support/fake_clock.dart';
```

and insert immediately before `  test('falls back to empty logs when logs loading fails', () async {`:

```dart
  test('the weekly muscle load runs from Monday 00:00 to the end of today, '
      'so a set dated later today (21:00) is counted', () async {
    // Thursday 2026-03-19, 10:00 — earlier than the 21:00 set.
    final LoadHomeDashboardData clockedUsecase = LoadHomeDashboardData(
      getLogsForDate: mockGetLogsForDate,
      getDailyMacros: mockGetDailyMacros,
      muscleLoadResolver: mockMuscleLoadResolver,
      appSessionRepository: mockAppSessionRepository,
      clock: FakeClock(now),
    );
    stubSuccessfulCoreLoads();
    when(
      () => mockGetLogsForDate(any()),
    ).thenAnswer((_) async => const Right(<NutritionLog>[]));
    when(
      () => mockGetDailyMacros(any()),
    ).thenAnswer((_) async => Right(dailyMacros));

    await clockedUsecase();

    final DateTime monday = DateTime(2026, 3, 16);
    final DateTime endOfToday = DateTime(2026, 3, 19, 23, 59, 59, 999);
    verify(
      () => mockMuscleLoadResolver.getSetCountsByMuscle(
        userId: 'user-1',
        start: monday,
        end: endOfToday,
      ),
    ).called(1);
    verify(
      () => mockMuscleLoadResolver.getTotalSetCount(
        userId: 'user-1',
        start: monday,
        end: endOfToday,
      ),
    ).called(1);
  });

```

- [ ] **Step 15: Run them and watch them fail**

```sh
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
flutter test --reporter expanded test/domain/usecases/workout_sets/get_weekly_sets_test.dart test/features/home/application/usecases/load_home_dashboard_data_test.dart
```

Expected:
- `get_weekly_sets_test.dart` fails at load time with `Error: No named parameter with the name 'clock'.`
- `the weekly muscle load runs from Monday 00:00 to the end of today…` fails with `No matching calls`, because the end is still `2026-03-19 10:00`.

- [ ] **Step 16: End both weekly ranges at the end of today**

Replace the whole of `lib/domain/usecases/workout_sets/get_weekly_sets.dart` with:

```dart
import 'package:dartz/dartz.dart';

import '../../../core/errors/failures.dart';
import '../../../core/time/clock.dart';
import '../../../core/time/system_clock.dart';
import '../../../core/utils/calendar_day.dart';
import '../../entities/workout_set.dart';
import '../../repositories/workout_set_repository.dart';
import '../../services/authenticated_data_source_preference_resolver.dart';

class GetWeeklySets {
  final WorkoutSetRepository repository;
  final AuthenticatedDataSourcePreferenceResolver sourcePreferenceResolver;
  final Clock _clock;

  const GetWeeklySets(
    this.repository, {
    required this.sourcePreferenceResolver,
    Clock clock = const SystemClock(),
  }) : _clock = clock;

  /// This week's sets: Monday 00:00 through the end of today (inclusive), so
  /// a set dated later today — e.g. synced from a device whose clock runs
  /// ahead — is not dropped.
  Future<Either<Failure, List<WorkoutSet>>> call() async {
    final now = _clock.now();
    final weekStart = now.subtract(Duration(days: now.weekday - 1));
    final startDate = DateTime(weekStart.year, weekStart.month, weekStart.day);
    final endDate = CalendarDay.endOfDay(now);
    final sourcePreference = await sourcePreferenceResolver
        .resolveReadPreference();

    return repository.getSetsByDateRange(
      startDate,
      endDate,
      sourcePreference: sourcePreference,
    );
  }
}
```

In `lib/injection/modules/register_workout_module.dart` replace:

```dart
    () => GetWeeklySets(sl(), sourcePreferenceResolver: sl()),
```
with
```dart
    () => GetWeeklySets(sl(), sourcePreferenceResolver: sl(), clock: sl()),
```

In `lib/features/home/application/usecases/load_home_dashboard_data.dart`, add the import after `import '../../../../core/time/system_clock.dart';`:

```dart
import '../../../../core/utils/calendar_day.dart';
```

and in `_loadWeeklyMuscleLoad` replace:

```dart
    final now = _clock.now();
    final weekStart = now.subtract(Duration(days: now.weekday - 1));
    final startDate = DateTime(weekStart.year, weekStart.month, weekStart.day);

    final countsResult = await _muscleLoadResolver.getSetCountsByMuscle(
      userId: userId,
      start: startDate,
      end: now,
    );
    final totalResult = await _muscleLoadResolver.getTotalSetCount(
      userId: userId,
      start: startDate,
      end: now,
    );
```
with
```dart
    final now = _clock.now();
    final weekStart = now.subtract(Duration(days: now.weekday - 1));
    final startDate = DateTime(weekStart.year, weekStart.month, weekStart.day);
    // Inclusive end of today, so a set dated later today (another device's
    // clock running ahead) still counts toward this week.
    final endDate = CalendarDay.endOfDay(now);

    final countsResult = await _muscleLoadResolver.getSetCountsByMuscle(
      userId: userId,
      start: startDate,
      end: endDate,
    );
    final totalResult = await _muscleLoadResolver.getTotalSetCount(
      userId: userId,
      start: startDate,
      end: endDate,
    );
```

- [ ] **Step 17: Run the weekly tests and the suites around them**

```sh
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
flutter test --reporter expanded test/domain/usecases/workout_sets test/features/home test/features/log test/features/history test/core/utils test/data test/integration
```

Expected: `All tests passed!` The integration harness builds the real DI graph, so this also covers the new `clock: sl()` wiring.

- [ ] **Step 18: Commit**

```sh
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
dart format lib test
dart run tool/check_conventions.dart
git add lib/core/utils/calendar_day.dart \
  lib/features/history/presentation/bloc/history_bloc.dart \
  lib/data/datasources/local/nutrition_log_local_datasource_impl.dart \
  lib/data/repositories/nutrition_log_repository_impl.dart \
  lib/domain/usecases/workout_sets/get_weekly_sets.dart \
  lib/injection/modules/register_workout_module.dart \
  lib/features/home/application/usecases/load_home_dashboard_data.dart \
  test/core/utils/calendar_day_test.dart \
  test/features/history/application/history_bloc_test.dart \
  test/data/datasources/local/workout_set_local_datasource_impl_test.dart \
  test/data/datasources/local/nutrition_log_local_datasource_impl_test.dart \
  test/data/repositories/nutrition_log_repository_impl_test.dart \
  test/domain/usecases/workout_sets/get_weekly_sets_test.dart \
  test/features/home/application/usecases/load_home_dashboard_data_test.dart
git commit -m "$(cat <<'EOF'
fix(history): include the last day of the month; end day ranges at 23:59:59.999

History ended the month at 00:00 on its last day, so every set logged that
day was missing. CalendarDay.endOfDay (23:59:59.999 local) is now the
inclusive end for the History month, the nutrition day queries (which
stopped at 23:59:59 and dropped the last second) and the weekly ranges on
Log and Home (which stopped at "now" and hid sets dated later today).
GetWeeklySets takes an injected Clock.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
EOF
)"
```

---

### Task 15: Docs, codebase map, full CI gates and the PR

Spec "Docs to update in the same PR". This is a docs-only task apart from the gates, so there are no TDD steps; the checkers are the tests.

**Files:**
- Modify: `KNOWN_ISSUES.md` (table of contents, two new entries, `#supabase-disabled-by-default`, `#auth-gate-must-not-flash-signin-before-session-resolves`)
- Modify: `CLAUDE.md` ("Data / sync architecture", "Feature list")
- Modify: `.claude/reference/repository.md`, `.claude/reference/bloc.md`
- Modify: `.claude/memory/state.json`

**Interfaces:**
- Consumes (cited in the docs; they must exist in `lib/` by now): `AppSession.needsReauthentication`, `AppSessionRepository.watchSessionChanges`, `AppMetadataKeys.cachedUserProfile`, `UserProfileRepository.getCachedProfile`, `AppConstants.remoteRequestTimeout`, `SyncOrchestratorImpl.watermarkMargin`, `SyncOrchestratorImpl.resumeDebounce`, `SessionSyncService.countUnsyncedChanges`, `ReauthBanner`, `MuscleStimulusRepository.replaceStimulusForUser`, `WorkoutSetLocalDataSource.getSetsForExercise`, `MuscleStimulusRepository.getTotalVolumeByMuscle`, `CalendarDay.endOfDay`, `ExerciseState.exercises`, `MuscleVisualLoading.previousMuscleData`.
- Produces: no code.

- [ ] **Step 1: Check that every name the docs cite exists**

```sh
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
for n in _loadProfile needsReauthentication watchSessionChanges cachedUserProfile getCachedProfile remoteRequestTimeout watermarkMargin resumeDebounce countUnsyncedChanges ReauthBanner replaceStimulusForUser getSetsForExercise getTotalVolumeByMuscle endOfDay previousMuscleData; do
  grep -rq "$n" lib || echo "MISSING: $n"
done
test -f lib/app/reauth_banner.dart || echo "MISSING: lib/app/reauth_banner.dart"
```

Expected: no output. If a name is missing, an earlier task deviated from the contract. Stop and report it rather than documenting a name that does not exist.

- [ ] **Step 2: `KNOWN_ISSUES.md` — table of contents**

Replace:

```markdown
7. [timestamps-must-round-trip-as-utc-not-naive-local](#timestamps-must-round-trip-as-utc-not-naive-local)
```
with
```markdown
7. [timestamps-must-round-trip-as-utc-not-naive-local](#timestamps-must-round-trip-as-utc-not-naive-local)
8. [set-logging-blocked-by-stimulus-rebuild-and-awaited-upload](#set-logging-blocked-by-stimulus-rebuild-and-awaited-upload)
```

and replace:

```markdown
10. [body-overlays-are-registered-to-the-base-arts-ink-box](#body-overlays-are-registered-to-the-base-arts-ink-box)
```
with
```markdown
10. [body-overlays-are-registered-to-the-base-arts-ink-box](#body-overlays-are-registered-to-the-base-arts-ink-box)
11. [app-would-not-open-offline-identity-tied-to-gotrue-session](#app-would-not-open-offline-identity-tied-to-gotrue-session)
```

- [ ] **Step 3: `KNOWN_ISSUES.md` — new Sync entry (set logging blocked)**

The Sync section ends with the `timestamps-must-round-trip-as-utc-not-naive-local` entry. Replace its tail:

```markdown
- PR `#NN` — fix

---

## Database
```
with
````markdown
- PR `#NN` — fix

---

### set-logging-blocked-by-stimulus-rebuild-and-awaited-upload

- **Severity:** High
- **Status:** Resolved-but-monitor
- **First observed:** 2026-12-02
- **Last verified:** 2026-12-02
- **Area:** sync

**Symptom**

Tapping "Log set" froze the Log screen behind a spinner, longer the more history the user had and longer again on a slow connection. The new set, the counts and the PR badge only appeared once the whole write chain had finished, and the weekly list then reloaded a second time.

**Root cause**

`WorkoutBloc` emitted `WorkoutLoading` and awaited the full chain. `BaseEntitySyncCoordinator.persistAdded` awaited the Supabase upload before returning. `RebuildMuscleStimulusFromWorkoutHistory` then re-derived every stimulus row from the whole set history and wrote them one awaited insert at a time — about 6,500 inserts after a year of history. The PR badge loaded the full history to find one exercise's sets, and `AppDomainEffectsListener` dispatched a duplicate weekly reload after the add handler had already reloaded.

**Workaround / fix**

1. `WorkoutBloc` add / update / delete never emit `WorkoutLoading`: the loaded state updates at once and is reverted, with an error, if the write fails.
2. `persistAdded` / `persistUpdated` / `persistDeleted` write locally and start the remote push without waiting for it. `markAsSynced` is skipped when the local row's `updatedAt` changed while the push was in flight, so a quick edit is never marked synced without being uploaded.
3. The rebuild writes through `MuscleStimulusRepository.replaceStimulusForUser` — one SQLite transaction that deletes the user's rows and batch-inserts the new ones.
4. The PR badge reads `WorkoutSetLocalDataSource.getSetsForExercise` (`WHERE exercise_id = ?`), and the duplicate weekly reload is gone.

Do not put an awaited upload or a per-row stimulus write back on the logging path.

**References**

- `lib/features/log/application/workout_bloc.dart` — optimistic add / update / delete
- `lib/data/sync/base_entity_sync_coordinator.dart` — background push and the `markAsSynced` guard
- `lib/data/datasources/local/muscle_stimulus_local_datasource.dart` — `replaceStimulusForUser`
- `docs/superpowers/specs/2026-12-02-offline-first-startup-design.md` — sections 6.2 and 6.3

---

## Database
````

- [ ] **Step 4: `KNOWN_ISSUES.md` — new Other entry (app would not open offline)**

The file ends with the `body-overlays-are-registered-to-the-base-arts-ink-box` entry. Replace its last line:

```markdown
- Commit `2aaca8a` — moved the base without the overlays
```
with
````markdown
- Commit `2aaca8a` — moved the base without the overlays

---

### app-would-not-open-offline-identity-tied-to-gotrue-session

- **Severity:** Critical
- **Status:** Resolved-but-monitor
- **First observed:** 2026-12-02
- **Last verified:** 2026-12-02
- **Area:** other

**Symptom**

A signed-in user could not reliably open the app without a working connection to Supabase. On Wi-Fi without internet, or against a server that never answered, the splash (`AuthLoadingView`) spun forever. After the server rejected a token refresh, the user landed on `SignInPage`, which cannot work offline. Signing out offline failed halfway and left the app's own session behind.

**Root cause**

1. `AppSessionRepositoryImpl.getCurrentSession` trusted only gotrue's in-memory `auth.currentUser` whenever remote auth was configured (always, in production builds) and threw `MissingUserContextException` when it was null, ignoring the `session.user` row persisted in `app_metadata`. gotrue drops its session when a refresh gets a non-5xx error (revoked refresh token, paused or misconfigured project).
2. `ProfileCubit._loadProfile` awaited the remote-only `UserProfileRepository.getProfile` before emitting `hasLoaded: true`, and no server request had a timeout (`AppConstants.networkTimeout` was defined but unused).
3. gotrue's `signOut()` removes its local session before the network call. When that call threw, `SessionSyncServiceImpl.signOut` treated it as failure and never cleared the app's own session.

**Workaround / fix**

1. Identity comes from the phone. gotrue has no user but `session.user` exists → `AppSession(needsReauthentication: true)`: the user stays in the app, sync is skipped with reason `sign in again to sync`, and `ReauthBanner` offers a sign-in that keeps the email locked. Only the user's own sign-out leads to `SignInPage`.
2. The splash resolves on the local session lookup. The profile loads from the phone copy (`AppMetadataKeys.cachedUserProfile`), then refreshes from the server in the background.
3. `RemoteDatasourceGuard.run` stops every server request after `AppConstants.remoteRequestTimeout`.
4. Sign-out logs a remote error and still clears the session and the owner's local data. When changes have not synced, a dialog warns first.

Do not put a network call back on the cold-start path, and do not treat a null gotrue user as signed out while `session.user` exists.

**References**

- `lib/data/repositories/app_session_repository_impl.dart` — `getCurrentSession`, the identity table
- `lib/features/profile/application/profile_cubit.dart` — `_loadProfile`
- `lib/data/datasources/remote/remote_datasource_guard.dart` — request timeout
- `lib/core/session/session_sync_service_impl.dart` — offline sign-out, `countUnsyncedChanges`
- `lib/app/reauth_banner.dart` — "Sign in again to sync" notice
- `docs/superpowers/specs/2026-12-02-offline-first-startup-design.md` — sections 1–5
````

- [ ] **Step 5: `KNOWN_ISSUES.md` — fix the stale `#supabase-disabled-by-default`**

`EnvConfig.enableSupabase` has defaulted to `true` since commit `c658ef9` (PR `#196`). Replace the whole entry, from `### supabase-disabled-by-default` up to (not including) the `---` that follows it, with:

```markdown
### supabase-disabled-by-default

- **Severity:** Low
- **Status:** Resolved-but-monitor
- **First observed:** 2026-05-14
- **Last verified:** 2026-12-02
- **Area:** platform

**Symptom**

The app runs, exercises and meals load from local SQLite, but sync never triggers and no error is shown — the app silently runs local-only. Since commit `c658ef9` this only happens in a build made with `--dart-define=ENABLE_SUPABASE=false`.

**Root cause**

`ENABLE_SUPABASE` used to default to `false`, so a plain `flutter run` never initialised the Supabase client. Commit `c658ef9` (PR `#196`) made `EnvConfig.enableSupabase` default to `true` and baked the production project into `EnvConfig.supabaseUrl` / `EnvConfig.supabaseAnonKey`, so a plain `flutter run` now connects to the shared backend.

**Workaround / fix**

Normal runs need no flags. To run with no backend, build with `--dart-define=ENABLE_SUPABASE=false` — CI's `flutter test` step does exactly that. To point at a local stack or another project, override `SUPABASE_URL` and `SUPABASE_ANON_KEY` in `dart_defines.json` (see `CLAUDE.md`). A signed-in user whose server login lapsed is a different case: the app stays open with sync paused — see `app-would-not-open-offline-identity-tied-to-gotrue-session`.

**References**

- `lib/config/env_config.dart` — `EnvConfig.enableSupabase`, `EnvConfig.isSupabaseConfigured`
- `CLAUDE.md` — Flutter compile-time config section
- Commit `c658ef9` — production defaults baked in
```

- [ ] **Step 6: `KNOWN_ISSUES.md` — `#auth-gate-must-not-flash-signin-before-session-resolves`: the splash no longer waits on the profile**

Inside that entry:
- `- **Last verified:** 2026-06-02` → `- **Last verified:** 2026-12-02`
- In **Workaround / fix**, replace the sentences
  ```markdown
  `loadProfile()` sets `hasLoaded: true` in both its success and failure branches, so the splash always resolves and never hangs. Do not reset `hasLoaded` on resume — the splash must only appear at cold start.
  ```
  with
  ```markdown
  `ProfileCubit._loadProfile` sets `hasLoaded: true` as soon as the local session lookup returns, and on its failure branch too. It no longer waits on the profile: that loads afterwards from the phone copy and then from the server in the background. So the splash resolves without any network call and never hangs offline. Do not reset `hasLoaded` on resume — the splash must only appear at cold start. Do not make the splash wait on a server call again.
  ```
- In **References**, replace
  ```markdown
  - `lib/features/profile/application/profile_cubit.dart:287-318` — `hasLoaded` set in both branches
  ```
  with
  ```markdown
  - `lib/features/profile/application/profile_cubit.dart` — `_loadProfile` emits `hasLoaded` right after the local session lookup
  ```
  and add this as the entry's last reference line, after the `PR #107` line:
  ```markdown
  - `docs/superpowers/specs/2026-12-02-offline-first-startup-design.md` — section 2, fast start
  ```

- [ ] **Step 7: Validate `KNOWN_ISSUES.md`**

```sh
export PATH="$HOME/development/flutter/bin:$PATH"
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
dart run tool/check_conventions.dart
grep -c "^### " KNOWN_ISSUES.md
```

Expected: `check_conventions: 12 rules passed.` (the `known-issues-schema` rule checks all nine fields of the three new or rewritten entries). The heading count is 2 higher than before this step.

- [ ] **Step 8: `CLAUDE.md` — describe the new data flow**

In `CLAUDE.md`, section `### Data / sync architecture`, replace:

```markdown
- **Offline-first**: local writes are immediately committed; sync runs in the background.
- **Source of truth**: Supabase for authenticated users (`ConflictResolutionStrategy.serverWins`).
- **SyncOrchestrator** (`core/sync/`) runs on `appLaunch`, `appResume`, `connectivityRestored`, `manualRefresh`, `writeThrough`, and `initialSignIn`.
```
with
```markdown
- **Offline-first**: local writes are immediately committed; write-through uploads (`BaseEntitySyncCoordinator.persistAdded/Updated/Deleted`) start in the background and never make the caller wait. A signed-in user can open and use the app with no connection; only the first sign-in needs internet.
- **Screens read from the phone**: `AuthenticatedDataSourcePreferenceResolver` always returns `localOnly`. Remote changes arrive only through sync, after which `SyncCompletionListener` refreshes the blocs. Pull-to-refresh on Home, History, Library and Profile runs `SessionSyncService.runManualRefresh`.
- **Identity comes from the phone**: `AppSessionRepositoryImpl.getCurrentSession` falls back to the persisted `session.user` row when gotrue has no user and flags `AppSession.needsReauthentication`. Sync is then skipped with reason `sign in again to sync`, and `ReauthBanner` (`lib/app/reauth_banner.dart`) offers a locked-email re-sign-in. Only the user's own sign-out leads to `SignInPage`, and sign-out works offline.
- **Server requests time out** after `AppConstants.remoteRequestTimeout` (10 s) via `RemoteDatasourceGuard.run`: a timed-out read falls back to local, a timed-out write stays `pendingUpload` and is re-pushed on the next sync.
- **Source of truth**: Supabase for authenticated users (`ConflictResolutionStrategy.serverWins`).
- **SyncOrchestrator** (`core/sync/`) runs on `appLaunch`, `appResume`, `connectivityRestored`, `manualRefresh`, `writeThrough`, and `initialSignIn`. A resume-triggered sync is skipped when the last successful sync finished less than `SyncOrchestratorImpl.resumeDebounce` (2 min) ago. The `lastCloudSyncAt` watermark is the sync start minus `SyncOrchestratorImpl.watermarkMargin` (5 min).
```

and replace:

```markdown
- **Post-sync hooks**: after every sync, `MuscleFactorHealHook` runs first (ensures exercise factors are present), then `MuscleStimulusRebuildHook` rebuilds derived stimulus data.
```
with
```markdown
- **Post-sync hooks**: after every sync, `MuscleFactorHealHook` runs first (ensures exercise factors are present), then `MuscleStimulusRebuildHook` rebuilds derived stimulus data in one SQLite transaction (`MuscleStimulusRepository.replaceStimulusForUser`).
- **Day ranges** end at `CalendarDay.endOfDay` (23:59:59.999 local), never at the last day's midnight or at `23:59:59` — stored timestamps carry a time of day.
```

In `### Feature list`, replace:

```markdown
`auth` (sign-in, sign-up, OTP — sign-in is required to use the app; there is no guest mode).
```
with
```markdown
`auth` (sign-in, sign-up, OTP — sign-in is required to use the app; there is no guest mode. After the first sign-in the app opens and works offline).
```

- [ ] **Step 9: Reference docs — keep the canonical walkthroughs true**

`.claude/reference/repository.md`: insert immediately before the line `The \`remoteDataSource.isConfigured\` guard must appear before every remote call.`:

```markdown
**Which branch screens use.** Since the offline-first work (`docs/superpowers/specs/2026-12-02-offline-first-startup-design.md` §6.1), `AuthenticatedDataSourcePreferenceResolver` returns `localOnly` for every screen read, so the `remoteThenLocal` branches are kept but not selected; remote changes reach the phone through `SyncOrchestrator`. Keep those branches compiling and tested — do not delete them.

```

and set its `- **Last verified:**` line to `- **Last verified:** 2026-12-02`.

`.claude/reference/bloc.md`: Task 11 made `WorkoutBloc`'s write path optimistic. Check whether the walkthrough still describes the old path:

```sh
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
grep -n "1. \`emit(WorkoutLoading())\` — optimistic loading state." .claude/reference/bloc.md
```

If it prints a line (Task 11 did not already update it), replace the whole `### Write handler with effect (lines 104–154)` subsection, from that heading down to (not including) the paragraph that starts `` `workout_bloc.dart:127-136` ``, with the text below, and set `- **Last verified:**` to `2026-12-02`. If it prints nothing, leave the file alone.

```markdown
### Write handler with effect

`_onAddWorkoutSet` is the canonical write-path handler. Since the offline-first work (`docs/superpowers/specs/2026-12-02-offline-first-startup-design.md` §6.2) it is optimistic. Sequence:
1. Emit the loaded state with the new set already in it — no `WorkoutLoading`, so the list, counts and PR badge stay on screen.
2. Await the use case (a local write; the upload runs in the background); fold on the result.
3. On failure: restore the previous loaded state and report the error — no success effect.
4. On success: compute UI-display data (muscle groups), reload the list via `_loadWeeklySetsData`, then `emitEffect(WorkoutLoggedEffect(...))`.

The effect is emitted **after** the state update, so the widget has already re-rendered with fresh data before the snackbar appears. Reversing this order can cause a flash of stale data behind the snackbar.

```

- [ ] **Step 10: `.claude/memory/state.json` — wiring notes, tables and fingerprints**

The JSON in this file round-trips byte-for-byte through `json.dumps(indent=2, ensure_ascii=False)` plus a trailing newline, so it is edited with Python. First the notes, the profile table and the date:

```sh
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
python3 - <<'PYEOF'
import json

p = '.claude/memory/state.json'
data = json.load(open(p, encoding='utf-8'))
features = data['features']

data['generatedAt'] = '2026-12-02'

features['auth']['notes'] += (
    ' Identity comes from the phone: AppSessionRepositoryImpl.getCurrentSession'
    ' falls back to the persisted session.user row when gotrue has no user and'
    ' flags AppSession.needsReauthentication; ReauthBanner (lib/app/reauth_banner.dart)'
    ' pushes SignInPage(lockedEmail:) for the re-sign-in. Only the user\'s own'
    ' sign-out leads to SignInPage.'
)
features['history']['notes'] += (
    ' HistoryLoading is emitted only on the first load: changing month or'
    ' refreshing keeps the current month on screen until the new one is ready.'
    ' The month range ends at CalendarDay.endOfDay of the last day (23:59:59.999).'
)
features['home']['notes'] += (
    ' MuscleVisualLoading carries previousMuscleData, so a refresh or period/mode'
    ' switch keeps drawing the last figure; the spinner shows only on the first'
    ' load. GetMuscleVisualData makes one repository call per period'
    ' (getAllStimulusForDate for today/fatigue, getTotalVolumeByMuscle for'
    ' month/all-time) instead of one per muscle.'
)
features['library']['notes'] += (
    ' Every ExerciseState carries the last loaded list (ExerciseState.exercises),'
    ' so Library, Log\'s picker and History\'s exercise names keep it through'
    ' reloads, factor loads and save results.'
)
features['profile']['notes'] = (
    'UserProfileRepository is remote-backed with a phone copy: the signed-in'
    ' user\'s own profile is cached as one app_metadata JSON entry'
    ' (AppMetadataKeys.cachedUserProfile = session.user_profile), read by'
    ' getCachedProfile before the background server fetch. Profile editing stays'
    ' online-only. ProfileCubit also consumes AppSessionRepository (session lookup,'
    ' watchSessionChanges), SessionSyncService (onSessionEstablished,'
    ' countUnsyncedChanges) and AuthSessionService via the injection module.'
)
if 'app_metadata' not in features['profile']['tables']:
    features['profile']['tables'].append('app_metadata')

with open(p, 'w', encoding='utf-8') as f:
    f.write(json.dumps(data, indent=2, ensure_ascii=False) + '\n')
PYEOF
```

The profile now reads and writes `app_metadata`, so its table list and fingerprint change. Tasks 1–11 may also have changed other features' file or class lists. Run the checker, apply exactly the values it prints, and run it again:

```sh
export PATH="$HOME/development/flutter/bin:$PATH"
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
mkdir -p /tmp/claude-1000/-home-istinata--claude-spares-spare-qoPasc/1f6016e8-a943-4d95-881d-dcab24467a95/scratchpad/gates
dart run tool/check_state_freshness.dart > /tmp/claude-1000/-home-istinata--claude-spares-spare-qoPasc/1f6016e8-a943-4d95-881d-dcab24467a95/scratchpad/gates/freshness.txt 2>&1 || true
cat /tmp/claude-1000/-home-istinata--claude-spares-spare-qoPasc/1f6016e8-a943-4d95-881d-dcab24467a95/scratchpad/gates/freshness.txt
python3 - /tmp/claude-1000/-home-istinata--claude-spares-spare-qoPasc/1f6016e8-a943-4d95-881d-dcab24467a95/scratchpad/gates/freshness.txt <<'PYEOF'
import json
import re
import sys

p = '.claude/memory/state.json'
out = open(sys.argv[1], encoding='utf-8').read()
data = json.load(open(p, encoding='utf-8'))

for feature, fp in re.findall(
    r'Update state\.json "\.(\w+)\.fingerprint" to: ([0-9a-f]{16})', out
):
    data['features'][feature]['fingerprint'] = fp
top = re.search(
    r'Update the top-level "fingerprint" field in state\.json to: ([0-9a-f]{16})',
    out,
)
if top:
    data['fingerprint'] = top.group(1)

with open(p, 'w', encoding='utf-8') as f:
    f.write(json.dumps(data, indent=2, ensure_ascii=False) + '\n')
PYEOF
dart run tool/check_state_freshness.dart
```

Expected:
- The first run lists `Fix: Update state.json ".profile.fingerprint" to: <16 hex>`, any other stale features, and `Fix: Update the top-level "fingerprint" field in state.json to: <16 hex>`.
- The last command prints `check_state_freshness: all checks passed.`
- If the first run reports anything other than stale fingerprints, fix that field by hand before re-running. Examples: a BLoC class name that no longer exists, or an unknown table.

Then review the diff. Only `generatedAt`, the five `notes`, `profile.tables`, and fingerprint values should change:

```sh
git diff --stat .claude/memory/state.json
git diff .claude/memory/state.json | grep '^[-+] ' | cut -c1-120
```

- [ ] **Step 11: Commit the docs**

```sh
export PATH="$HOME/development/flutter/bin:$PATH"
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
dart run tool/check_conventions.dart
git add KNOWN_ISSUES.md CLAUDE.md .claude/reference/repository.md .claude/reference/bloc.md .claude/memory/state.json
git commit -m "$(cat <<'EOF'
docs(offline): known issues, codebase map and CLAUDE.md for offline-first startup

KNOWN_ISSUES gains entries for "app would not open offline / identity
tied to the gotrue session" and "set logging blocked by the full stimulus
rebuild and an awaited upload"; the auth-gate entry now says the splash
no longer waits on the profile, and the stale supabase-disabled-by-default
entry reflects that ENABLE_SUPABASE defaults to true. CLAUDE.md, the
repository/BLoC references and state.json describe the new data flow.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
EOF
)"
```

`git add` of an unchanged file is a no-op, so this is safe if Step 9 left `bloc.md` alone.

- [ ] **Step 12: Full CI gates, in CI order**

Run from a clean tree (`git status --short` prints nothing). Each command must pass before the next runs.

```sh
export PATH="$HOME/development/flutter/bin:$PATH" LD_LIBRARY_PATH=<dir containing a libsqlite3.so symlink>
cd /home/istinata/AllInAll/LiftLeagueLegends/repo/fitness_tracker
G=/tmp/claude-1000/-home-istinata--claude-spares-spare-qoPasc/1f6016e8-a943-4d95-881d-dcab24467a95/scratchpad/gates
mkdir -p "$G"
git status --short

dart format --output=none --set-exit-if-changed lib test > "$G/format.txt" 2>&1; echo "format exit $?"; cat "$G/format.txt"

flutter analyze --no-fatal-infos > "$G/analyze.txt" 2>&1; echo "analyze exit $?"; tail -1 "$G/analyze.txt"
grep -cE "^\s*(warning|error) " "$G/analyze.txt"

dart run tool/check_conventions.dart > "$G/conventions.txt" 2>&1; echo "conventions exit $?"; tail -1 "$G/conventions.txt"

dart run tool/check_state_freshness.dart > "$G/freshness.txt" 2>&1; echo "freshness exit $?"; tail -1 "$G/freshness.txt"

flutter test --coverage --dart-define=ENABLE_SUPABASE=false --reporter expanded > "$G/test.txt" 2>&1; echo "flutter test exit $?"; tail -1 "$G/test.txt"

dart run tool/check_coverage.dart > "$G/coverage.txt" 2>&1; echo "coverage exit $?"; tail -1 "$G/coverage.txt"
```

Expected, in order:
1. `git status --short` prints nothing.
2. `format exit 0`, then `Formatted <N> files (0 changed) in <t> seconds.`
3. `analyze exit 0`, then `<N> issues found. (ran in <t>s)`; the `grep -c` prints `0` (info-level notices only, as on `main`).
4. `conventions exit 0`, then `check_conventions: 12 rules passed.`
5. `freshness exit 0`, then `check_state_freshness: all checks passed.`
6. `flutter test exit 0`, then `<mm:ss> +<N>: All tests passed!` with no `-<k>` failure count. N is above 1,904, the count with tasks 12–14 alone, because tasks 1–11 add tests too.
7. `coverage exit 0`, then `check_coverage: all enforced prefixes meet their thresholds.`

If any gate fails, fix it in the task that owns the code (amend with a new `fix(...)` commit) and re-run this whole step.

- [ ] **Step 13: Push the branch and open the PR — ⚠ the coordinator must get the user's explicit go-ahead before running this step**

This publishes the branch and opens a public PR, so ask first. Show the user the branch, the PR title, and `git log --oneline main..HEAD`, and wait for a clear yes. `main` is PR-only (KNOWN_ISSUES `#main-branch-is-pr-only-direct-push-blocked`).

```sh
cd /home/istinata/AllInAll/LiftLeagueLegends/repo
G=/tmp/claude-1000/-home-istinata--claude-spares-spare-qoPasc/1f6016e8-a943-4d95-881d-dcab24467a95/scratchpad/gates
git branch --show-current
git log --oneline main..HEAD

TEST_LINE="$(tail -1 "$G/test.txt" | sed -E 's/^[0-9:]+ //')"
ANALYZE_LINE="$(tail -1 "$G/analyze.txt")"
FORMAT_LINE="$(head -1 "$G/format.txt")"

cat > "$G/pr_body.md" <<'BODYEOF'
## Summary

A signed-in user can now open and use the app with no connection. Screens read from the phone, logging a set never blocks the UI, and a lost server login no longer locks the user out. Spec: `docs/superpowers/specs/2026-12-02-offline-first-startup-design.md`.

- **§1 Identity comes from the phone.** When gotrue has no user but the persisted `session.user` exists, the app keeps the local session and flags `AppSession.needsReauthentication` instead of sending the user to `SignInPage`.
- **§2 Fast start.** The splash resolves as soon as the local session lookup returns. The profile shows from a phone copy (`session.user_profile`) and refreshes from the server in the background.
- **§3 Ten-second limit** on every server request (`AppConstants.remoteRequestTimeout`). A timed-out read falls back to local; a timed-out write stays pending.
- **§4 Lost login: stay in.** Sync is skipped with `sign in again to sync`, and a "Sign in again to sync" banner offers a sign-in with the email locked. The notice updates live from auth state changes.
- **§5 Offline sign-out works.** It clears the session even when the server call fails, and warns first when changes have not synced ("N changes haven't synced and will be lost. Sign out anyway?").
- **§6.1 Screens read from the phone.** Pull-to-refresh runs a real sync, and post-sync refresh covers every bloc. The sync watermark is the sync start minus 5 minutes.
- **§6.2 Logging a set is instant.** `WorkoutBloc` is optimistic, uploads run in the background behind a `markAsSynced` guard, the stimulus rebuild is one SQLite transaction, and the PR badge uses a local SQL query.
- **§6.3 No reload storm on unlock.** A resume sync is skipped within 2 minutes of the last success, and the duplicate weekly reload is gone.
- **§6.4 No blank screens on refresh.** The muscle map keeps its last figure, History keeps the current month, and Library, Log's picker and History's exercise names keep the exercise list.
- **§6.5 Fewer database calls.** The session is cached in memory, and the muscle map makes one query per period instead of one per muscle.
- **§6.6 History shows the last day of the month.** Every date-range call site was audited: day ranges now end at 23:59:59.999, and the weekly ranges on Log and Home end at the end of today.

Not changing: the first sign-in and sign-up still need internet; no guest accounts; profile editing needs internet; no Supabase schema/RLS/edge-function changes and no SQLite migration.

## Test evidence

Run locally in CI order on this branch:

- `dart format --output=none --set-exit-if-changed lib test` → @@FORMAT_LINE@@
- `flutter analyze --no-fatal-infos` → @@ANALYZE_LINE@@ — 0 warnings, 0 errors (info-level notices only, as on `main`)
- `dart run tool/check_conventions.dart` → `check_conventions: 12 rules passed.`
- `dart run tool/check_state_freshness.dart` → `check_state_freshness: all checks passed.`
- `flutter test --coverage --dart-define=ENABLE_SUPABASE=false` → @@TEST_LINE@@
- `dart run tool/check_coverage.dart` → `check_coverage: all enforced prefixes meet their thresholds.`

New and changed tests cover:
- the four rows of the identity table,
- `ProfileCubit` fast start, cached profile and live session reload,
- the request timeout (`fake_async`),
- the reauth sync skip, the watermark and the resume debounce,
- offline sign-out and the unsynced-change count,
- the banner, locked-email sign-in and sign-out dialog widgets,
- background uploads and the `markAsSynced` guard,
- the one-transaction rebuild (sqflite ffi),
- optimistic `WorkoutBloc` writes,
- keep-content-on-refresh for the muscle map, History, Library and `ExerciseBloc`,
- the one-query muscle map,
- a set at 21:00 on the month's last day appearing in History.

## Manual device test (user)

- [ ] Airplane mode on → cold start opens straight to Home (no endless splash, no sign-in page).
- [ ] Still offline → log a set; it appears at once.
- [ ] Restart the app while still offline → it opens to Home and the set is still there.
- [ ] Reconnect → the set syncs (visible on another device or in Supabase).
- [ ] Offline, with an unsynced set → Sign out shows "1 change hasn't synced and will be lost. Sign out anyway?"; Cancel keeps you signed in.

## Docs

- `KNOWN_ISSUES.md`: new `#app-would-not-open-offline-identity-tied-to-gotrue-session` and `#set-logging-blocked-by-stimulus-rebuild-and-awaited-upload`; updated `#auth-gate-must-not-flash-signin-before-session-resolves` (the splash no longer waits on the profile); fixed the stale `#supabase-disabled-by-default` (`ENABLE_SUPABASE` defaults to true).
- `CLAUDE.md` data/sync section, `.claude/reference/` walkthroughs and `.claude/memory/state.json` updated.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
BODYEOF
sed -i "s|@@TEST_LINE@@|${TEST_LINE}|; s|@@ANALYZE_LINE@@|${ANALYZE_LINE}|; s|@@FORMAT_LINE@@|${FORMAT_LINE}|" "$G/pr_body.md"
tail -1 "$G/pr_body.md"

git push -u origin feat/offline-first-startup
gh pr create --base main --head feat/offline-first-startup \
  --title "feat(offline): open and use the app offline; screens read from the phone" \
  --body-file "$G/pr_body.md"
```

Expected:
- `git branch --show-current` prints `feat/offline-first-startup`.
- `tail -1` prints `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- The push sets the upstream.
- `gh pr create` prints the new PR URL. Report that URL to the user, and say that CI (`Flutter CI`) runs on the PR and that the manual device checklist in the PR body is theirs to do.
