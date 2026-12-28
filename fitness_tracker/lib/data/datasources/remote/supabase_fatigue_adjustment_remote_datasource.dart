import '../../../core/errors/sync_exceptions.dart';
import '../../../domain/entities/fatigue_adjustment.dart';
import '../../dtos/supabase/supabase_fatigue_adjustment_dto.dart';
import 'fatigue_adjustment_remote_datasource.dart';
import 'remote_datasource_guard.dart';
import 'supabase_client_provider.dart';

class SupabaseFatigueAdjustmentRemoteDataSource
    implements FatigueAdjustmentRemoteDataSource {
  static const String _tableName = 'fatigue_adjustments';

  const SupabaseFatigueAdjustmentRemoteDataSource({
    required this.clientProvider,
  });

  final SupabaseClientProvider clientProvider;

  @override
  bool get isConfigured => clientProvider.isConfigured;

  @override
  Future<List<FatigueAdjustment>> fetchSince(String userId, DateTime since) {
    return RemoteDatasourceGuard.run(() async {
      if (!isConfigured) return const <FatigueAdjustment>[];
      final dynamic data = await clientProvider.client
          .from(_tableName)
          .select()
          .eq('user_id', userId)
          .gte('created_at', since.toUtc().toIso8601String())
          .order('created_at', ascending: true);
      return <FatigueAdjustment>[
        for (final dynamic row in data as List<dynamic>)
          SupabaseFatigueAdjustmentDto.fromMap(
            Map<String, dynamic>.from(row as Map),
          ).toEntity(),
      ];
    });
  }

  @override
  Future<FatigueAdjustment> insert(
    String userId, {
    required String muscle,
    required int deltaPoints,
    required DateTime madeAt,
  }) {
    return RemoteDatasourceGuard.run(() async {
      if (!isConfigured) {
        throw RemoteSyncException(
          'Supabase is not configured; cannot insert fatigue_adjustments',
        );
      }
      final dynamic data = await clientProvider.client
          .from(_tableName)
          .insert(<String, dynamic>{
            'user_id': userId,
            'muscle': muscle,
            'delta_points': deltaPoints,
            'made_at': madeAt.toUtc().toIso8601String(),
          })
          .select()
          .single();
      return SupabaseFatigueAdjustmentDto.fromMap(
        Map<String, dynamic>.from(data as Map),
      ).toEntity();
    });
  }
}
