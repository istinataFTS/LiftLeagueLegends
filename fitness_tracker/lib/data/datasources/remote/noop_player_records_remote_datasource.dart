import '../../../domain/entities/personal_record.dart';
import 'player_records_remote_datasource.dart';

class NoopPlayerRecordsRemoteDataSource
    implements PlayerRecordsRemoteDataSource {
  const NoopPlayerRecordsRemoteDataSource();

  @override
  bool get isConfigured => false;

  @override
  Future<List<PersonalRecord>> fetchFor(String userId) async =>
      const <PersonalRecord>[];
}
