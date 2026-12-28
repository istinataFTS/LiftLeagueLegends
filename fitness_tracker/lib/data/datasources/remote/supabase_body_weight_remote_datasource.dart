import '../../../core/errors/sync_exceptions.dart';
import '../../../domain/entities/body_weight.dart';
import '../../dtos/supabase/supabase_body_weight_dto.dart';
import 'body_weight_remote_datasource.dart';
import 'remote_datasource_guard.dart';
import 'supabase_client_provider.dart';

class SupabaseBodyWeightRemoteDataSource implements BodyWeightRemoteDataSource {
  static const String _tableName = 'player_body_weights';

  const SupabaseBodyWeightRemoteDataSource({required this.clientProvider});

  final SupabaseClientProvider clientProvider;

  @override
  bool get isConfigured => clientProvider.isConfigured;

  @override
  Future<BodyWeight?> fetchOwn(String userId) {
    return RemoteDatasourceGuard.run(() async {
      if (!isConfigured) return null;

      final dynamic data = await clientProvider.client
          .from(_tableName)
          .select()
          .eq('user_id', userId)
          .maybeSingle();
      if (data == null) return null;

      return SupabaseBodyWeightDto.fromMap(
        Map<String, dynamic>.from(data as Map),
      ).toEntity();
    });
  }

  @override
  Future<BodyWeight> upsert(String userId, BodyWeight weight) {
    return RemoteDatasourceGuard.run(() async {
      _requireConfigured('upsert');

      // Visibility changes only through updateVisibility: a new row starts
      // shown, an existing one keeps what the player chose. Sending it here
      // could show a hidden weight again when the app didn't know it was
      // hidden (a new install that couldn't reach the server at first).
      final Map<String, dynamic> row = SupabaseBodyWeightDto.fromEntity(
        userId,
        weight,
      ).toMap()..remove('is_visible');

      final dynamic data = await clientProvider.client
          .from(_tableName)
          .upsert(row)
          .select()
          .single();

      return SupabaseBodyWeightDto.fromMap(
        Map<String, dynamic>.from(data as Map),
      ).toEntity();
    });
  }

  @override
  Future<BodyWeight> updateVisibility(String userId, bool isVisible) async {
    // A "show" the app gave up waiting for can still reach the server, even
    // after the player has hidden the weight. So it applies only to the row
    // as it was just before; hiding always applies. The read has its own time
    // limit: when it runs out, nothing is sent at all.
    final String? version = isVisible ? await _version(userId) : null;

    return RemoteDatasourceGuard.run(() async {
      _requireConfigured('updateVisibility');

      var update = clientProvider.client
          .from(_tableName)
          .update(<String, dynamic>{'is_visible': isVisible})
          .eq('user_id', userId);
      if (version != null) update = update.eq('updated_at', version);

      final List<Map<String, dynamic>> rows = await update.select();
      if (rows.isEmpty) {
        throw const RemoteSyncException(
          'The body weight is missing or changed meanwhile; '
          'its visibility was left as it is',
        );
      }
      return SupabaseBodyWeightDto.fromMap(rows.single).toEntity();
    });
  }

  /// The row's `updated_at` exactly as the server wrote it: a parsed date
  /// could lose digits and match nothing.
  Future<String> _version(String userId) {
    return RemoteDatasourceGuard.run(() async {
      _requireConfigured('updateVisibility');

      final List<Map<String, dynamic>> rows = await clientProvider.client
          .from(_tableName)
          .select('updated_at')
          .eq('user_id', userId);
      if (rows.isEmpty) {
        throw const RemoteSyncException('There is no body weight to show');
      }
      return rows.single['updated_at'] as String;
    });
  }

  @override
  Future<double?> fetchVisibleKg(String userId) {
    return RemoteDatasourceGuard.run(() async {
      if (!isConfigured) return null;

      final dynamic data = await clientProvider.client.rpc(
        'player_body_weight',
        params: <String, dynamic>{'target': userId},
      );
      return (data as num?)?.toDouble();
    });
  }

  void _requireConfigured(String operation) {
    if (!isConfigured) {
      throw RemoteSyncException(
        'Supabase is not configured; cannot $operation player_body_weights',
      );
    }
  }
}
