import '../../../domain/entities/personal_record.dart';
import 'player_records_remote_datasource.dart';
import 'remote_datasource_guard.dart';
import 'supabase_client_provider.dart';

class SupabasePlayerRecordsRemoteDataSource
    implements PlayerRecordsRemoteDataSource {
  const SupabasePlayerRecordsRemoteDataSource({required this.clientProvider});

  final SupabaseClientProvider clientProvider;

  @override
  bool get isConfigured => clientProvider.isConfigured;

  @override
  Future<List<PersonalRecord>> fetchFor(String userId) {
    return RemoteDatasourceGuard.run(() async {
      if (!isConfigured) return const <PersonalRecord>[];

      final dynamic data = await clientProvider.client.rpc(
        'player_records',
        params: <String, dynamic>{'target': userId},
      );
      return (data as List<dynamic>)
          .map(
            (dynamic row) =>
                personalRecordFromRow(Map<String, dynamic>.from(row as Map)),
          )
          .toList();
    });
  }
}

/// One `player_records` row.
PersonalRecord personalRecordFromRow(Map<String, dynamic> row) {
  return PersonalRecord(
    exerciseName: row['exercise_name'] as String,
    // Postgres sends a whole number without a decimal point.
    weightKg: (row['weight'] as num).toDouble(),
    reps: (row['reps'] as num).toInt(),
    performedAt: DateTime.parse(row['performed_at'] as String).toLocal(),
  );
}
