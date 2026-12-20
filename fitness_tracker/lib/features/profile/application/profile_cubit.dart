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

    // The Game's Career can change the photo; show it here too.
    _ownProfileSub = _userProfileRepository.watchOwnProfile().listen((
      UserProfile profile,
    ) {
      if (!_isCurrentUser(profile.id)) return;
      _profileSaves++;
      emit(state.copyWith(userProfile: profile));
    });
  }

  /// Own-profile saves seen so far. A load that was on its way while one
  /// arrived may carry the profile from before it, so its result is
  /// dropped.
  int _profileSaves = 0;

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
  late final StreamSubscription<UserProfile> _ownProfileSub;
  bool _isSigningOut = false;

  @override
  Future<void> close() async {
    await _onSessionEstablishedSub.cancel();
    await _sessionChangesSub.cancel();
    await _ownProfileSub.cancel();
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

  /// How many local changes haven't reached the server. The profile page
  /// asks before signing out when this is above zero, because sign-out
  /// deletes them.
  Future<int> countUnsyncedChanges() =>
      _sessionSyncService.countUnsyncedChanges();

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
    final int savesBefore = _profileSaves;
    bool isCurrent() => _isCurrentUser(userId) && _profileSaves == savesBefore;

    final cachedResult = await _userProfileRepository.getCachedProfile(userId);
    final UserProfile? cached = cachedResult.fold<UserProfile?>(
      (_) => null,
      (profile) => profile,
    );
    if (cached != null && isCurrent()) {
      emit(state.copyWith(userProfile: cached));
    }

    final remoteResult = await _userProfileRepository.getProfile(userId);
    final UserProfile? remote = remoteResult.fold<UserProfile?>(
      (_) => null,
      (profile) => profile,
    );
    if (remote != null && isCurrent()) {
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
