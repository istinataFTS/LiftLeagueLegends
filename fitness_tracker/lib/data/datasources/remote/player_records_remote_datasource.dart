import '../../../domain/entities/personal_record.dart';

abstract class PlayerRecordsRemoteDataSource {
  bool get isConfigured;

  /// [userId]'s best set per exercise (`player_records` on the server).
  Future<List<PersonalRecord>> fetchFor(String userId);
}
