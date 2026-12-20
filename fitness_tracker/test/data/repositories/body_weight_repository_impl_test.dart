import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/constants/app_metadata_keys.dart';
import 'package:fitness_tracker/core/errors/failures.dart';
import 'package:fitness_tracker/core/errors/sync_exceptions.dart';
import 'package:fitness_tracker/core/errors/sync_failures.dart';
import 'package:fitness_tracker/data/datasources/local/app_metadata_local_datasource.dart';
import 'package:fitness_tracker/data/datasources/remote/body_weight_remote_datasource.dart';
import 'package:fitness_tracker/data/dtos/supabase/supabase_body_weight_dto.dart';
import 'package:fitness_tracker/data/repositories/body_weight_repository_impl.dart';
import 'package:fitness_tracker/domain/entities/body_weight.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockRemote extends Mock implements BodyWeightRemoteDataSource {}

class _MockLocal extends Mock implements AppMetadataLocalDataSource {}

void main() {
  late _MockRemote remote;
  late _MockLocal local;
  late BodyWeightRepositoryImpl sut;

  final BodyWeight weight = BodyWeight(
    weightKg: 82.5,
    weighedAt: DateTime.utc(2026, 12, 1, 9),
  );

  Map<String, dynamic> cacheFor(String userId, BodyWeight w) =>
      SupabaseBodyWeightDto.fromEntity(userId, w).toMap();

  setUpAll(() => registerFallbackValue(weight));

  setUp(() {
    remote = _MockRemote();
    local = _MockLocal();
    when(() => local.writeJsonObject(any(), any())).thenAnswer((_) async {});
    when(
      () => local.readString(AppMetadataKeys.currentAuthenticatedUserId),
    ).thenAnswer((_) async => 'user-1');
    when(
      () => local.readJsonObject(AppMetadataKeys.cachedBodyWeight),
    ).thenAnswer((_) async => null);
    sut = BodyWeightRepositoryImpl(
      remoteDataSource: remote,
      localDataSource: local,
    );
  });

  group('getCached', () {
    test('returns the phone copy for the same user', () async {
      when(
        () => local.readJsonObject(AppMetadataKeys.cachedBodyWeight),
      ).thenAnswer((_) async => cacheFor('user-1', weight));

      expect(
        await sut.getCached('user-1'),
        Right<Failure, BodyWeight?>(weight),
      );
      verifyZeroInteractions(remote);
    });

    test('ignores a copy that belongs to another user', () async {
      when(
        () => local.readJsonObject(AppMetadataKeys.cachedBodyWeight),
      ).thenAnswer((_) async => cacheFor('user-2', weight));

      expect(
        await sut.getCached('user-1'),
        const Right<Failure, BodyWeight?>(null),
      );
    });
  });

  group('fetch', () {
    test('keeps the server value on the phone', () async {
      when(() => remote.fetchOwn('user-1')).thenAnswer((_) async => weight);

      expect(await sut.fetch('user-1'), Right<Failure, BodyWeight?>(weight));
      verify(
        () => local.writeJsonObject(
          AppMetadataKeys.cachedBodyWeight,
          cacheFor('user-1', weight),
        ),
      ).called(1);
    });

    test('returns null and keeps the phone copy when none is stored', () async {
      when(() => remote.fetchOwn('user-1')).thenAnswer((_) async => null);

      expect(
        await sut.fetch('user-1'),
        const Right<Failure, BodyWeight?>(null),
      );
      verifyNever(() => local.writeJsonObject(any(), any()));
    });
  });

  test('an answer that arrives after sign-out leaves no phone copy', () async {
    when(
      () => local.readString(AppMetadataKeys.currentAuthenticatedUserId),
    ).thenAnswer((_) async => null);
    when(() => remote.fetchOwn('user-1')).thenAnswer((_) async => weight);

    expect(await sut.fetch('user-1'), Right<Failure, BodyWeight?>(weight));
    verifyNever(() => local.writeJsonObject(any(), any()));
  });

  group('save', () {
    test('writes to the server, then the phone', () async {
      when(
        () => remote.upsert('user-1', weight),
      ).thenAnswer((_) async => weight);

      expect(
        await sut.save('user-1', weight),
        Right<Failure, BodyWeight>(weight),
      );
      verify(
        () => local.writeJsonObject(
          AppMetadataKeys.cachedBodyWeight,
          cacheFor('user-1', weight),
        ),
      ).called(1);
    });

    test(
      'offline: a network failure, and the phone copy is untouched',
      () async {
        when(
          () => remote.upsert('user-1', weight),
        ).thenThrow(const NetworkSyncException('no route'));

        final result = await sut.save('user-1', weight);

        expect(result.fold((f) => f, (_) => null), isA<NetworkSyncFailure>());
        verifyNever(() => local.writeJsonObject(any(), any()));
      },
    );

    test('waits for a refresh already on its way, so it lands last', () async {
      final BodyWeight older = weight.copyWith(weightKg: 79);
      final Completer<BodyWeight?> slowRefresh = Completer<BodyWeight?>();
      when(
        () => remote.fetchOwn('user-1'),
      ).thenAnswer((_) => slowRefresh.future);
      when(
        () => remote.upsert('user-1', weight),
      ).thenAnswer((_) async => weight);

      final refreshing = sut.fetch('user-1');
      final saving = sut.save('user-1', weight);
      await pumpEventQueue();
      verifyNever(() => remote.upsert(any(), any()));

      slowRefresh.complete(older);
      await refreshing;
      await saving;

      verifyInOrder(<void Function()>[
        () => local.writeJsonObject(
          AppMetadataKeys.cachedBodyWeight,
          cacheFor('user-1', older),
        ),
        () => local.writeJsonObject(
          AppMetadataKeys.cachedBodyWeight,
          cacheFor('user-1', weight),
        ),
      ]);
    });

    test('still runs after a refresh that failed', () async {
      when(
        () => remote.fetchOwn('user-1'),
      ).thenThrow(const NetworkSyncException('no route'));
      when(
        () => remote.upsert('user-1', weight),
      ).thenAnswer((_) async => weight);

      final refreshing = sut.fetch('user-1');
      expect(
        await sut.save('user-1', weight),
        Right<Failure, BodyWeight>(weight),
      );
      expect((await refreshing).isLeft(), isTrue);
    });
  });

  test('setVisible updates the server and the phone copy', () async {
    final BodyWeight hidden = weight.copyWith(isVisible: false);
    when(
      () => remote.updateVisibility('user-1', false),
    ).thenAnswer((_) async => hidden);

    expect(
      await sut.setVisible('user-1', false),
      Right<Failure, BodyWeight>(hidden),
    );
    verify(
      () => local.writeJsonObject(
        AppMetadataKeys.cachedBodyWeight,
        cacheFor('user-1', hidden),
      ),
    ).called(1);
  });

  test('fetchVisibleKgFor asks the server and never caches', () async {
    when(() => remote.fetchVisibleKg('user-2')).thenAnswer((_) async => 90.0);

    expect(
      await sut.fetchVisibleKgFor('user-2'),
      const Right<Failure, double?>(90.0),
    );
    verifyNever(() => local.writeJsonObject(any(), any()));
  });

  test('the phone copy round-trips through its JSON', () {
    final Map<String, dynamic> json = cacheFor('user-1', weight);

    expect(json['user_id'], 'user-1');
    expect(json['weight_kg'], 82.5);
    expect(json['weighed_at'], '2026-12-01T09:00:00.000Z');
    expect(json['is_visible'], isTrue);
    final SupabaseBodyWeightDto back = SupabaseBodyWeightDto.fromMap(json);
    expect(back.userId, 'user-1');
    expect(back.toEntity(), weight);
  });

  test('reads a whole-number weight sent back as an integer', () {
    final SupabaseBodyWeightDto dto =
        SupabaseBodyWeightDto.fromMap(<String, dynamic>{
          'user_id': 'user-1',
          'weight_kg': 80,
          'weighed_at': '2026-12-01T09:00:00+00:00',
          'is_visible': false,
        });

    expect(dto.toEntity().weightKg, 80.0);
    expect(dto.toEntity().isVisible, isFalse);
    expect(dto.toEntity().weighedAt.isAtSameMomentAs(weight.weighedAt), isTrue);
  });
}
