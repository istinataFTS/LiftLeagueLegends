import 'dart:async';
import 'dart:typed_data';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/errors/failures.dart';
import '../../../core/logging/app_logger.dart';
import '../../../domain/entities/app_session.dart';
import '../../../domain/entities/career_records.dart';
import '../../../domain/entities/personal_record.dart';
import '../../../domain/entities/user_profile.dart';
import '../../../domain/repositories/app_session_repository.dart';
import '../../../domain/repositories/avatar_repository.dart';
import '../../../domain/repositories/user_profile_repository.dart';
import '../../../domain/services/photo_picker.dart';
import '../../../domain/usecases/workout_sets/get_personal_records.dart';
import 'game_messages.dart';

/// Where a new profile photo comes from.
enum PhotoSource { gallery, camera }

class CareerState extends Equatable {
  const CareerState({
    this.profile,
    this.records = CareerRecords.empty,
    this.isUpdatingPhoto = false,
    this.errorMessage,
  });

  final UserProfile? profile;
  final CareerRecords records;
  final bool isUpdatingPhoto;
  final String? errorMessage;

  CareerState copyWith({
    UserProfile? profile,
    CareerRecords? records,
    bool? isUpdatingPhoto,
    String? errorMessage,
    bool clearErrorMessage = false,
  }) {
    return CareerState(
      profile: profile ?? this.profile,
      records: records ?? this.records,
      isUpdatingPhoto: isUpdatingPhoto ?? this.isUpdatingPhoto,
      errorMessage: clearErrorMessage
          ? null
          : (errorMessage ?? this.errorMessage),
    );
  }

  @override
  List<Object?> get props => <Object?>[
    profile,
    records,
    isUpdatingPhoto,
    errorMessage,
  ];
}

/// The signed-in player's own Career: profile, photo and PRs.
class CareerCubit extends Cubit<CareerState> {
  CareerCubit({
    required AppSessionRepository sessionRepository,
    required UserProfileRepository userProfileRepository,
    required AvatarRepository avatarRepository,
    required PhotoPicker photoPicker,
    required GetPersonalRecords getPersonalRecords,
  }) : _sessionRepository = sessionRepository,
       _userProfileRepository = userProfileRepository,
       _avatarRepository = avatarRepository,
       _photoPicker = photoPicker,
       _getPersonalRecords = getPersonalRecords,
       super(const CareerState()) {
    // Training's Profile can rename the player; follow it.
    _ownProfileSub = _userProfileRepository.watchOwnProfile().listen((
      UserProfile profile,
    ) {
      if (isClosed) return;
      _profileSaves++;
      emit(state.copyWith(profile: profile));
    });
  }

  /// Own-profile saves seen so far. A [load] that was on its way while one
  /// arrived may carry the profile from before it, so its result is
  /// dropped.
  int _profileSaves = 0;

  final AppSessionRepository _sessionRepository;
  final UserProfileRepository _userProfileRepository;
  final AvatarRepository _avatarRepository;
  final PhotoPicker _photoPicker;
  final GetPersonalRecords _getPersonalRecords;
  late final StreamSubscription<UserProfile> _ownProfileSub;

  @override
  Future<void> close() async {
    await _ownProfileSub.cancel();
    return super.close();
  }

  /// The profile from the phone copy, then the server; and the PRs.
  Future<void> load() async {
    unawaited(reloadRecords());

    final int savesBefore = _profileSaves;
    bool overtaken() => isClosed || _profileSaves != savesBefore;

    final String? userId = await _userId();
    if (overtaken() || userId == null) return;

    final UserProfile? cached = (await _userProfileRepository.getCachedProfile(
      userId,
    )).fold((_) => null, (UserProfile? profile) => profile);
    if (overtaken()) return;
    if (cached != null) emit(state.copyWith(profile: cached));

    final UserProfile? remote = (await _userProfileRepository.getProfile(
      userId,
    )).fold((_) => null, (UserProfile? profile) => profile);
    if (overtaken() || remote == null) return;
    emit(state.copyWith(profile: remote));
  }

  Future<void>? _recordsInFlight;

  /// Recomputes the PRs from the phone's sets, for a set logged since. A
  /// call while one is running joins it.
  Future<void> reloadRecords() {
    return _recordsInFlight ??= _readRecords().whenComplete(
      () => _recordsInFlight = null,
    );
  }

  Future<void> _readRecords() async {
    final result = await _getPersonalRecords();
    if (isClosed) return;
    result.fold(
      (Failure failure) => AppLogger.warning(
        'Could not read personal records: ${failure.message}',
        category: 'game',
      ),
      (List<PersonalRecord> records) =>
          emit(state.copyWith(records: CareerRecords(records))),
    );
  }

  /// Lets the user pick a photo from [source], uploads it and saves its link
  /// on the profile. A cancelled pick changes nothing.
  Future<void> changePhoto(PhotoSource source) async {
    final UserProfile? profile = state.profile;
    if (profile == null) {
      emit(state.copyWith(errorMessage: GameMessages.profileNotLoaded));
      return;
    }

    final Uint8List? bytes;
    try {
      bytes = switch (source) {
        PhotoSource.gallery => await _photoPicker.pickFromGallery(),
        PhotoSource.camera => await _photoPicker.takePhoto(),
      };
    } on Exception catch (error) {
      // A camera that won't open, a file that can't be read.
      AppLogger.warning('Could not pick a photo: $error', category: 'game');
      if (!isClosed) {
        emit(state.copyWith(errorMessage: GameMessages.photoPickerFailed));
      }
      return;
    }
    if (isClosed || bytes == null) return;

    emit(state.copyWith(isUpdatingPhoto: true, clearErrorMessage: true));
    final uploaded = await _avatarRepository.upload(profile.id, bytes);
    if (isClosed) return;
    final String? url = uploaded.fold((Failure failure) {
      _photoFailed(failure);
      return null;
    }, (String url) => url);
    if (url == null) return;

    final bool linked = await _saveAvatarUrl(profile.id, url);
    if (!linked && profile.avatarUrl == null) {
      // A first photo nobody can see or remove from the app: the profile
      // has no link to it. Take it down again; the error already shows.
      await _avatarRepository.remove(profile.id);
    }
  }

  /// Deletes the stored photo and clears it from the profile.
  Future<void> removePhoto() async {
    final UserProfile? profile = state.profile;
    if (profile == null || profile.avatarUrl == null) return;

    emit(state.copyWith(isUpdatingPhoto: true, clearErrorMessage: true));
    final removed = await _avatarRepository.remove(profile.id);
    if (isClosed) return;
    if (removed.isLeft()) {
      removed.fold(_photoFailed, (_) {});
      return;
    }
    await _saveAvatarUrl(profile.id, null);
  }

  void clearError() {
    if (state.errorMessage == null) return;
    emit(state.copyWith(clearErrorMessage: true));
  }

  /// Saves only the photo link, so a rename made meanwhile isn't undone.
  /// Returns whether it was saved.
  Future<bool> _saveAvatarUrl(String userId, String? url) async {
    final saved = await _userProfileRepository.updateAvatarUrl(userId, url);
    if (isClosed) return saved.isRight();
    return saved.fold(
      (Failure failure) {
        _photoFailed(failure);
        return false;
      },
      (UserProfile profile) {
        emit(state.copyWith(profile: profile, isUpdatingPhoto: false));
        return true;
      },
    );
  }

  void _photoFailed(Failure failure) {
    emit(
      state.copyWith(
        isUpdatingPhoto: false,
        errorMessage: GameMessages.forEdit(failure),
      ),
    );
  }

  Future<String?> _userId() async {
    final result = await _sessionRepository.getCurrentSession();
    return result.fold((_) => null, (AppSession session) => session.user.id);
  }
}
