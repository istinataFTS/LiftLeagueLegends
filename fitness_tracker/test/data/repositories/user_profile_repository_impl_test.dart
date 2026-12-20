import 'dart:async';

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
    createdAt: DateTime(2025, 2, 2),
    updatedAt: DateTime(2025, 2, 2),
  );

  Map<String, dynamic> cacheEntryFor(UserProfile p) =>
      SupabaseUserProfileDto.fromEntity(p).toMap();

  setUpAll(() => registerFallbackValue(profile));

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

    test('announces the signed-in user\'s saved profile', () async {
      final UserProfile saved = profile.copyWith(avatarUrl: 'https://a/b.jpg');
      when(
        () => mockRemote.upsertProfile(profile),
      ).thenAnswer((_) async => saved);
      final Future<UserProfile> announced = sut.watchOwnProfile().first;

      await sut.upsertProfile(profile);

      expect(await announced, saved);
    });

    test('does not announce another user\'s profile', () async {
      when(
        () => mockRemote.upsertProfile(otherProfile),
      ).thenAnswer((_) async => otherProfile);
      final List<UserProfile> announced = <UserProfile>[];
      final sub = sut.watchOwnProfile().listen(announced.add);

      await sut.upsertProfile(otherProfile);
      await pumpEventQueue();

      expect(announced, isEmpty);
      await sub.cancel();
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
  group('updateAvatarUrl', () {
    test('saves only the link, keeps the result on the phone and announces '
        'it', () async {
      final UserProfile withPhoto = profile.copyWith(avatarUrl: 'https://p');
      when(
        () => mockRemote.updateAvatarUrl('user-1', 'https://p'),
      ).thenAnswer((_) async => withPhoto);
      final Future<UserProfile> announced = sut.watchOwnProfile().first;

      expect(
        await sut.updateAvatarUrl('user-1', 'https://p'),
        Right<dynamic, UserProfile>(withPhoto),
      );
      expect(await announced, withPhoto);
      verify(
        () => mockLocal.writeJsonObject(
          AppMetadataKeys.cachedUserProfile,
          cacheEntryFor(withPhoto),
        ),
      ).called(1);
      verifyNever(() => mockRemote.upsertProfile(any()));
    });
  });

  test('a read on its way during a save does not replace the saved phone '
      'copy', () async {
    final UserProfile withPhoto = profile.copyWith(avatarUrl: 'https://p');
    final Completer<UserProfile?> slowRead = Completer<UserProfile?>();
    when(
      () => mockRemote.getProfile('user-1'),
    ).thenAnswer((_) => slowRead.future);
    when(
      () => mockRemote.updateAvatarUrl('user-1', 'https://p'),
    ).thenAnswer((_) async => withPhoto);

    final reading = sut.getProfile('user-1');
    await sut.updateAvatarUrl('user-1', 'https://p');
    slowRead.complete(profile);
    await reading;

    verify(
      () => mockLocal.writeJsonObject(
        AppMetadataKeys.cachedUserProfile,
        cacheEntryFor(withPhoto),
      ),
    ).called(1);
    verifyNever(
      () => mockLocal.writeJsonObject(
        AppMetadataKeys.cachedUserProfile,
        cacheEntryFor(profile),
      ),
    );
  });

  test('a read that would write after a save\'s own write leaves the saved '
      'copy', () async {
    // Each check of who is signed in waits until the test answers it, so
    // the save's write can be made to land before the read's.
    final List<Completer<String?>> whoIsSignedIn = <Completer<String?>>[];
    when(
      () => mockLocal.readString(AppMetadataKeys.currentAuthenticatedUserId),
    ).thenAnswer((_) {
      final Completer<String?> answer = Completer<String?>();
      whoIsSignedIn.add(answer);
      return answer.future;
    });
    final UserProfile withPhoto = profile.copyWith(avatarUrl: 'https://p');
    final Completer<UserProfile?> slowRead = Completer<UserProfile?>();
    when(
      () => mockRemote.getProfile('user-1'),
    ).thenAnswer((_) => slowRead.future);
    when(
      () => mockRemote.updateAvatarUrl('user-1', 'https://p'),
    ).thenAnswer((_) async => withPhoto);

    final reading = sut.getProfile('user-1');
    final saving = sut.updateAvatarUrl('user-1', 'https://p');
    await pumpEventQueue();
    slowRead.complete(profile);
    await pumpEventQueue();
    expect(whoIsSignedIn, hasLength(2)); // the save's, then the read's

    whoIsSignedIn[0].complete('user-1');
    await saving;
    whoIsSignedIn[1].complete('user-1');
    await reading;

    verify(
      () => mockLocal.writeJsonObject(
        AppMetadataKeys.cachedUserProfile,
        cacheEntryFor(withPhoto),
      ),
    ).called(1);
    verifyNever(
      () => mockLocal.writeJsonObject(
        AppMetadataKeys.cachedUserProfile,
        cacheEntryFor(profile),
      ),
    );
  });

  test('a read that returns while a save is still writing its phone copy '
      'leaves it alone', () async {
    final List<Completer<void>> writes = <Completer<void>>[];
    when(() => mockLocal.writeJsonObject(any(), any())).thenAnswer((_) {
      final Completer<void> done = Completer<void>();
      writes.add(done);
      return done.future;
    });
    final UserProfile withPhoto = profile.copyWith(avatarUrl: 'https://p');
    final Completer<UserProfile?> slowRead = Completer<UserProfile?>();
    when(
      () => mockRemote.getProfile('user-1'),
    ).thenAnswer((_) => slowRead.future);
    when(
      () => mockRemote.updateAvatarUrl('user-1', 'https://p'),
    ).thenAnswer((_) async => withPhoto);

    final reading = sut.getProfile('user-1');
    final saving = sut.updateAvatarUrl('user-1', 'https://p');
    await pumpEventQueue();
    expect(writes, hasLength(1)); // the save's, still going

    slowRead.complete(profile);
    await reading;
    writes.single.complete();
    await saving;

    verifyNever(
      () => mockLocal.writeJsonObject(
        AppMetadataKeys.cachedUserProfile,
        cacheEntryFor(profile),
      ),
    );
  });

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
