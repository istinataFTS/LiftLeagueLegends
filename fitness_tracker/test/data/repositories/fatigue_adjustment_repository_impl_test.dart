import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/constants/app_metadata_keys.dart';
import 'package:fitness_tracker/core/errors/failures.dart';
import 'package:fitness_tracker/data/datasources/local/app_metadata_local_datasource.dart';
import 'package:fitness_tracker/data/datasources/remote/fatigue_adjustment_remote_datasource.dart';
import 'package:fitness_tracker/data/repositories/fatigue_adjustment_repository_impl.dart';
import 'package:fitness_tracker/domain/entities/fatigue_adjustment.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../integration/support/fake_clock.dart';

class _MockRemote extends Mock implements FatigueAdjustmentRemoteDataSource {}

class _MockLocal extends Mock implements AppMetadataLocalDataSource {}

void main() {
  late _MockRemote remote;
  late _MockLocal local;
  late FatigueAdjustmentRepositoryImpl sut;
  final DateTime now = DateTime.utc(2026, 12, 20, 12);

  FatigueAdjustment adj(String id, DateTime at) =>
      FatigueAdjustment(id: id, muscle: 'chest', deltaPoints: 5, madeAt: at);

  Map<String, dynamic> copy(String userId, List<FatigueAdjustment> items) =>
      <String, dynamic>{
        'user_id': userId,
        'items': <Map<String, dynamic>>[
          for (final FatigueAdjustment a in items)
            <String, dynamic>{
              'id': a.id,
              'user_id': userId,
              'muscle': a.muscle,
              'delta_points': a.deltaPoints,
              'made_at': a.madeAt.toUtc().toIso8601String(),
            },
        ],
      };

  setUpAll(() {
    registerFallbackValue(DateTime(2026));
    registerFallbackValue(<String, dynamic>{});
  });

  setUp(() {
    remote = _MockRemote();
    local = _MockLocal();
    sut = FatigueAdjustmentRepositoryImpl(
      remoteDataSource: remote,
      localDataSource: local,
      clock: FakeClock(now),
    );
    when(
      () => local.readString(AppMetadataKeys.currentAuthenticatedUserId),
    ).thenAnswer((_) async => 'user-1');
    when(() => local.writeJsonObject(any(), any())).thenAnswer((_) async {});
  });

  test('getCached reads the copy for this user only', () async {
    when(
      () => local.readJsonObject(AppMetadataKeys.cachedFatigueAdjustments),
    ).thenAnswer(
      (_) async => copy('user-1', <FatigueAdjustment>[
        adj('a', now.subtract(const Duration(days: 1))),
      ]),
    );
    expect((await sut.getCached('user-1')).getOrElse(() => []).single.id, 'a');
    expect(
      (await sut.getCached('user-2')).getOrElse(() => [adj('x', now)]),
      isEmpty,
    );
  });

  test('fetch reads the last 180 days and keeps them on the phone', () async {
    final List<FatigueAdjustment> server = <FatigueAdjustment>[
      adj('a', now.subtract(const Duration(days: 2))),
    ];
    when(
      () => remote.fetchSince('user-1', any()),
    ).thenAnswer((_) async => server);

    final Either<Failure, List<FatigueAdjustment>> result = await sut.fetch(
      'user-1',
    );

    expect(result.getOrElse(() => []), server);
    verify(
      () =>
          remote.fetchSince('user-1', now.subtract(const Duration(days: 180))),
    ).called(1);
    verify(
      () => local.writeJsonObject(
        AppMetadataKeys.cachedFatigueAdjustments,
        copy('user-1', server),
      ),
    ).called(1);
  });

  test('fetch after sign-out does not write the copy back', () async {
    when(
      () => local.readString(AppMetadataKeys.currentAuthenticatedUserId),
    ).thenAnswer((_) async => null);
    when(
      () => remote.fetchSince('user-1', any()),
    ).thenAnswer((_) async => <FatigueAdjustment>[]);
    await sut.fetch('user-1');
    verifyNever(() => local.writeJsonObject(any(), any()));
  });

  test(
    'add saves, appends to the copy and drops entries past 180 days',
    () async {
      final FatigueAdjustment old = adj(
        'old',
        now.subtract(const Duration(days: 181)),
      );
      final FatigueAdjustment recent = adj(
        'recent',
        now.subtract(const Duration(days: 9)),
      );
      final FatigueAdjustment saved = adj('new', now);
      when(
        () => local.readJsonObject(AppMetadataKeys.cachedFatigueAdjustments),
      ).thenAnswer(
        (_) async => copy('user-1', <FatigueAdjustment>[old, recent]),
      );
      when(
        () => remote.insert(
          'user-1',
          muscle: 'chest',
          deltaPoints: 5,
          madeAt: any(named: 'madeAt'),
        ),
      ).thenAnswer((_) async => saved);

      final result = await sut.add('user-1', muscle: 'chest', deltaPoints: 5);

      expect(result.getOrElse(() => adj('x', now)), saved);
      verify(
        () => local.writeJsonObject(
          AppMetadataKeys.cachedFatigueAdjustments,
          copy('user-1', <FatigueAdjustment>[recent, saved]),
        ),
      ).called(1);
    },
  );

  test('add succeeds even when the phone copy is unreadable: the server '
      'has it', () async {
    final FatigueAdjustment saved = adj('new', now);
    when(() => local.readJsonObject(any())).thenThrow(Exception('corrupt'));
    when(
      () => remote.insert(
        'user-1',
        muscle: 'chest',
        deltaPoints: 5,
        madeAt: any(named: 'madeAt'),
      ),
    ).thenAnswer((_) async => saved);

    final Either<Failure, FatigueAdjustment> result = await sut.add(
      'user-1',
      muscle: 'chest',
      deltaPoints: 5,
    );

    expect(result.isRight(), isTrue);
    verify(
      () => local.writeJsonObject(
        AppMetadataKeys.cachedFatigueAdjustments,
        copy('user-1', <FatigueAdjustment>[saved]),
      ),
    ).called(1);
  });

  test(
    'a slow fetch asked before an add cannot put the old list back',
    () async {
      final Completer<List<FatigueAdjustment>> slow =
          Completer<List<FatigueAdjustment>>();
      final List<Map<String, dynamic>> written = <Map<String, dynamic>>[];
      when(() => local.readJsonObject(any())).thenAnswer((_) async => null);
      when(() => local.writeJsonObject(any(), any())).thenAnswer((i) async {
        written.add(i.positionalArguments[1] as Map<String, dynamic>);
      });
      when(
        () => remote.fetchSince('user-1', any()),
      ).thenAnswer((_) => slow.future);
      when(
        () => remote.insert(
          'user-1',
          muscle: 'chest',
          deltaPoints: 5,
          madeAt: any(named: 'madeAt'),
        ),
      ).thenAnswer((_) async => adj('new', now));

      final Future<Object> fetch = sut.fetch('user-1');
      final Future<Object> add = sut.add(
        'user-1',
        muscle: 'chest',
        deltaPoints: 5,
      );
      await Future<void>.delayed(Duration.zero);
      slow.complete(<FatigueAdjustment>[]);
      await Future.wait(<Future<Object>>[fetch, add]);

      expect(
        written.last,
        copy('user-1', <FatigueAdjustment>[adj('new', now)]),
      );
    },
  );

  test('add sends the time on this phone when it was tapped, even when it '
      'waits for a slow fetch', () async {
    final FakeClock clock = FakeClock(now);
    final Completer<List<FatigueAdjustment>> slow =
        Completer<List<FatigueAdjustment>>();
    when(() => local.readJsonObject(any())).thenAnswer((_) async => null);
    when(
      () => remote.fetchSince('user-1', any()),
    ).thenAnswer((_) => slow.future);
    when(
      () => remote.insert(
        'user-1',
        muscle: 'chest',
        deltaPoints: 5,
        madeAt: any(named: 'madeAt'),
      ),
    ).thenAnswer((_) async => adj('new', now));
    sut = FatigueAdjustmentRepositoryImpl(
      remoteDataSource: remote,
      localDataSource: local,
      clock: clock,
    );

    final Future<Object> fetch = sut.fetch('user-1');
    final Future<Object> add = sut.add(
      'user-1',
      muscle: 'chest',
      deltaPoints: 5,
    );
    clock.advance(const Duration(seconds: 20));
    slow.complete(<FatigueAdjustment>[]);
    await Future.wait(<Future<Object>>[fetch, add]);

    verify(
      () =>
          remote.insert('user-1', muscle: 'chest', deltaPoints: 5, madeAt: now),
    ).called(1);
  });

  test('add returns the failure when the server refuses', () async {
    when(() => local.readJsonObject(any())).thenAnswer((_) async => null);
    when(
      () => remote.insert(
        'user-1',
        muscle: 'chest',
        deltaPoints: 5,
        madeAt: any(named: 'madeAt'),
      ),
    ).thenThrow(Exception('offline'));
    expect(
      (await sut.add('user-1', muscle: 'chest', deltaPoints: 5)).isLeft(),
      isTrue,
    );
    verifyNever(() => local.writeJsonObject(any(), any()));
  });
}
