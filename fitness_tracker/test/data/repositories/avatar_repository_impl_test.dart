import 'dart:typed_data';

import 'package:fitness_tracker/core/errors/failures.dart';
import 'package:fitness_tracker/core/errors/sync_exceptions.dart';
import 'package:fitness_tracker/core/errors/sync_failures.dart';
import 'package:fitness_tracker/core/time/clock.dart';
import 'package:fitness_tracker/data/datasources/remote/avatar_remote_datasource.dart';
import 'package:fitness_tracker/data/datasources/remote/supabase_avatar_remote_datasource.dart';
import 'package:fitness_tracker/data/repositories/avatar_repository_impl.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockRemote extends Mock implements AvatarRemoteDataSource {}

class _FixedClock extends Clock {
  const _FixedClock(this.value);

  final DateTime value;

  @override
  DateTime now() => value;
}

void main() {
  late _MockRemote remote;
  late AvatarRepositoryImpl sut;
  final Uint8List bytes = Uint8List.fromList(<int>[1, 2, 3]);
  final DateTime now = DateTime.fromMillisecondsSinceEpoch(1766130000000);

  setUp(() {
    remote = _MockRemote();
    sut = AvatarRepositoryImpl(
      remoteDataSource: remote,
      clock: _FixedClock(now),
    );
  });

  test('stores the photo in the user\'s own folder', () {
    expect(
      SupabaseAvatarRemoteDataSource.pathFor('user-1'),
      'user-1/avatar.jpg',
    );
  });

  test('upload returns a link that changes with every upload', () async {
    when(() => remote.upload('user-1', bytes)).thenAnswer(
      (_) async =>
          'https://x.supabase.co/storage/v1/object/public/avatars/user-1/avatar.jpg',
    );

    final result = await sut.upload('user-1', bytes);

    expect(
      result.getOrElse(() => ''),
      'https://x.supabase.co/storage/v1/object/public/avatars/user-1/avatar.jpg?v=1766130000000',
    );
  });

  test('a failed upload is a failure', () async {
    when(
      () => remote.upload('user-1', bytes),
    ).thenThrow(const NetworkSyncException('no route'));

    final result = await sut.upload('user-1', bytes);

    expect(
      result.fold((Failure f) => f, (_) => null),
      isA<NetworkSyncFailure>(),
    );
  });

  test('remove deletes the stored photo', () async {
    when(() => remote.remove('user-1')).thenAnswer((_) async {});

    final result = await sut.remove('user-1');

    expect(result.isRight(), isTrue);
    verify(() => remote.remove('user-1')).called(1);
  });
}
