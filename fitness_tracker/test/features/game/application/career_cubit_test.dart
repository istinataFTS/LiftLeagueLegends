import 'dart:async';
import 'dart:typed_data';

import 'package:bloc_test/bloc_test.dart';
import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/errors/sync_failures.dart';
import 'package:fitness_tracker/domain/entities/app_session.dart';
import 'package:fitness_tracker/domain/entities/app_user.dart';
import 'package:fitness_tracker/domain/entities/career_records.dart';
import 'package:fitness_tracker/domain/entities/personal_record.dart';
import 'package:fitness_tracker/domain/entities/user_profile.dart';
import 'package:fitness_tracker/domain/repositories/app_session_repository.dart';
import 'package:fitness_tracker/domain/repositories/avatar_repository.dart';
import 'package:fitness_tracker/domain/repositories/user_profile_repository.dart';
import 'package:fitness_tracker/domain/services/photo_picker.dart';
import 'package:fitness_tracker/domain/usecases/workout_sets/get_personal_records.dart';
import 'package:fitness_tracker/features/game/application/career_cubit.dart';
import 'package:fitness_tracker/features/game/application/game_messages.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockSessionRepository extends Mock implements AppSessionRepository {}

class _MockUserProfileRepository extends Mock
    implements UserProfileRepository {}

class _MockAvatarRepository extends Mock implements AvatarRepository {}

class _MockPhotoPicker extends Mock implements PhotoPicker {}

class _MockGetPersonalRecords extends Mock implements GetPersonalRecords {}

void main() {
  late _MockSessionRepository sessions;
  late _MockUserProfileRepository profiles;
  late _MockAvatarRepository avatars;
  late _MockPhotoPicker picker;
  late _MockGetPersonalRecords getRecords;
  late StreamController<UserProfile> ownProfile;

  final UserProfile profile = UserProfile(
    id: 'user-1',
    username: 'marin',
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );
  final PersonalRecord bench = PersonalRecord(
    exerciseName: 'Bench Press',
    weightKg: 100,
    reps: 5,
    performedAt: DateTime(2026, 12, 1),
  );
  final Uint8List bytes = Uint8List.fromList(<int>[1, 2, 3]);
  const String url = 'https://x/avatars/user-1/avatar.jpg?v=1';

  CareerCubit build() => CareerCubit(
    sessionRepository: sessions,
    userProfileRepository: profiles,
    avatarRepository: avatars,
    photoPicker: picker,
    getPersonalRecords: getRecords,
  );

  setUpAll(() => registerFallbackValue(profile));

  setUp(() {
    sessions = _MockSessionRepository();
    profiles = _MockUserProfileRepository();
    avatars = _MockAvatarRepository();
    picker = _MockPhotoPicker();
    getRecords = _MockGetPersonalRecords();
    ownProfile = StreamController<UserProfile>.broadcast();
    when(() => sessions.getCurrentSession()).thenAnswer(
      (_) async => const Right(
        AppSession(
          user: AppUser(id: 'user-1', email: 'a@b.c'),
        ),
      ),
    );
    when(() => profiles.watchOwnProfile()).thenAnswer((_) => ownProfile.stream);
    when(
      () => getRecords(),
    ).thenAnswer((_) async => Right(<PersonalRecord>[bench]));
  });

  tearDown(() => ownProfile.close());

  blocTest<CareerCubit, CareerState>(
    'load shows the phone copy of the profile, then the server one, and PRs',
    setUp: () {
      when(
        () => profiles.getCachedProfile('user-1'),
      ).thenAnswer((_) async => Right(profile));
      when(
        () => profiles.getProfile('user-1'),
      ).thenAnswer((_) async => Right(profile.copyWith(username: 'marin2')));
    },
    build: build,
    act: (CareerCubit cubit) => cubit.load(),
    verify: (CareerCubit cubit) {
      expect(cubit.state.profile?.username, 'marin2');
      expect(cubit.state.records.forLift(CareerLift.chest), bench);
    },
  );

  blocTest<CareerCubit, CareerState>(
    'a load overtaken by a save keeps the saved profile',
    setUp: () {
      when(
        () => profiles.getCachedProfile('user-1'),
      ).thenAnswer((_) async => const Right(null));
      when(() => profiles.getProfile('user-1')).thenAnswer((_) async {
        // The save lands while the server read is on its way.
        ownProfile.add(profile.copyWith(avatarUrl: url));
        await pumpEventQueue();
        return Right(profile);
      });
    },
    build: build,
    act: (CareerCubit cubit) => cubit.load(),
    verify: (CareerCubit cubit) {
      expect(cubit.state.profile?.avatarUrl, url);
    },
  );

  blocTest<CareerCubit, CareerState>(
    'follows the profile saved from Training',
    build: build,
    act: (CareerCubit cubit) async {
      ownProfile.add(profile);
      await pumpEventQueue();
    },
    expect: () => <CareerState>[CareerState(profile: profile)],
  );

  group('changePhoto', () {
    blocTest<CareerCubit, CareerState>(
      'uploads the picked photo and saves its link on the profile',
      setUp: () {
        when(() => picker.pickFromGallery()).thenAnswer((_) async => bytes);
        when(
          () => avatars.upload('user-1', bytes),
        ).thenAnswer((_) async => const Right(url));
        // Renamed on another phone meanwhile: the server's row comes back.
        when(() => profiles.updateAvatarUrl('user-1', url)).thenAnswer(
          (_) async =>
              Right(profile.copyWith(username: 'marin_new', avatarUrl: url)),
        );
      },
      build: build,
      seed: () => CareerState(profile: profile),
      act: (CareerCubit cubit) => cubit.changePhoto(PhotoSource.gallery),
      verify: (CareerCubit cubit) {
        expect(cubit.state.profile?.avatarUrl, url);
        expect(cubit.state.profile?.username, 'marin_new');
        expect(cubit.state.isUpdatingPhoto, isFalse);
        verifyNever(() => profiles.upsertProfile(any()));
      },
    );

    blocTest<CareerCubit, CareerState>(
      'a picker that fails says so',
      setUp: () {
        when(
          () => picker.takePhoto(),
        ).thenThrow(PlatformException(code: 'no_available_camera'));
      },
      build: build,
      seed: () => CareerState(profile: profile),
      act: (CareerCubit cubit) => cubit.changePhoto(PhotoSource.camera),
      expect: () => <CareerState>[
        CareerState(
          profile: profile,
          errorMessage: GameMessages.photoPickerFailed,
        ),
      ],
      verify: (_) => verifyZeroInteractions(avatars),
    );

    blocTest<CareerCubit, CareerState>(
      'a first photo whose link could not be saved is taken down again',
      setUp: () {
        when(() => picker.pickFromGallery()).thenAnswer((_) async => bytes);
        when(
          () => avatars.upload('user-1', bytes),
        ).thenAnswer((_) async => const Right(url));
        when(
          () => profiles.updateAvatarUrl('user-1', url),
        ).thenAnswer((_) async => const Left(NetworkSyncFailure('no route')));
        when(
          () => avatars.remove('user-1'),
        ).thenAnswer((_) async => const Right(null));
      },
      build: build,
      seed: () => CareerState(profile: profile),
      act: (CareerCubit cubit) => cubit.changePhoto(PhotoSource.gallery),
      verify: (CareerCubit cubit) {
        expect(cubit.state.errorMessage, GameMessages.offlineEdit);
        expect(cubit.state.profile?.avatarUrl, isNull);
        verify(() => avatars.remove('user-1')).called(1);
      },
    );

    blocTest<CareerCubit, CareerState>(
      'a cancelled pick changes nothing',
      setUp: () {
        when(() => picker.takePhoto()).thenAnswer((_) async => null);
      },
      build: build,
      seed: () => CareerState(profile: profile),
      act: (CareerCubit cubit) => cubit.changePhoto(PhotoSource.camera),
      expect: () => <CareerState>[],
      verify: (_) => verifyZeroInteractions(avatars),
    );

    blocTest<CareerCubit, CareerState>(
      'a failed upload keeps the old photo and says why',
      setUp: () {
        when(() => picker.pickFromGallery()).thenAnswer((_) async => bytes);
        when(
          () => avatars.upload('user-1', bytes),
        ).thenAnswer((_) async => const Left(NetworkSyncFailure('no route')));
      },
      build: build,
      seed: () => CareerState(profile: profile),
      act: (CareerCubit cubit) => cubit.changePhoto(PhotoSource.gallery),
      expect: () => <CareerState>[
        CareerState(profile: profile, isUpdatingPhoto: true),
        CareerState(profile: profile, errorMessage: GameMessages.offlineEdit),
      ],
      verify: (_) => verifyNever(() => profiles.updateAvatarUrl(any(), any())),
    );
  });

  blocTest<CareerCubit, CareerState>(
    'removePhoto deletes it and clears the link',
    setUp: () {
      when(
        () => avatars.remove('user-1'),
      ).thenAnswer((_) async => const Right(null));
      when(
        () => profiles.updateAvatarUrl('user-1', null),
      ).thenAnswer((_) async => Right(profile));
    },
    build: build,
    seed: () => CareerState(profile: profile.copyWith(avatarUrl: url)),
    act: (CareerCubit cubit) => cubit.removePhoto(),
    verify: (CareerCubit cubit) {
      expect(cubit.state.profile?.avatarUrl, isNull);
      verify(() => avatars.remove('user-1')).called(1);
      verify(() => profiles.updateAvatarUrl('user-1', null)).called(1);
    },
  );
}
