import 'dart:typed_data';

import 'package:dartz/dartz.dart';

import '../../core/errors/failures.dart';
import '../../core/errors/repository_guard.dart';
import '../../core/time/clock.dart';
import '../../domain/repositories/avatar_repository.dart';
import '../datasources/remote/avatar_remote_datasource.dart';

class AvatarRepositoryImpl implements AvatarRepository {
  const AvatarRepositoryImpl({
    required this.remoteDataSource,
    required this.clock,
  });

  final AvatarRemoteDataSource remoteDataSource;
  final Clock clock;

  @override
  Future<Either<Failure, String>> upload(String userId, Uint8List jpegBytes) {
    return RepositoryGuard.run(() async {
      final String url = await remoteDataSource.upload(userId, jpegBytes);
      // Every upload lands at the same path. A new query makes the link new,
      // so phones that cached the old picture fetch this one.
      final Uri uri = Uri.parse(url);
      return uri
          .replace(
            queryParameters: <String, String>{
              ...uri.queryParameters,
              'v': '${clock.now().millisecondsSinceEpoch}',
            },
          )
          .toString();
    });
  }

  @override
  Future<Either<Failure, void>> remove(String userId) {
    return RepositoryGuard.run(() => remoteDataSource.remove(userId));
  }
}
