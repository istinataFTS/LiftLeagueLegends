import 'package:dartz/dartz.dart';

import '../../core/errors/failures.dart';
import '../../core/errors/repository_guard.dart';
import '../../domain/entities/personal_record.dart';
import '../../domain/repositories/player_records_repository.dart';
import '../datasources/remote/player_records_remote_datasource.dart';

class PlayerRecordsRepositoryImpl implements PlayerRecordsRepository {
  const PlayerRecordsRepositoryImpl({required this.remoteDataSource});

  final PlayerRecordsRemoteDataSource remoteDataSource;

  @override
  Future<Either<Failure, List<PersonalRecord>>> fetchFor(String userId) {
    return RepositoryGuard.run(() => remoteDataSource.fetchFor(userId));
  }
}
