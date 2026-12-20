import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../../core/errors/sync_exceptions.dart';
import '../../../domain/entities/user_profile.dart';
import '../../../domain/entities/user_profile_summary.dart';
import '../../dtos/supabase/supabase_user_profile_dto.dart';
import '../../dtos/supabase/supabase_user_profile_summary_dto.dart';
import 'remote_datasource_guard.dart';
import 'supabase_avatar_remote_datasource.dart';
import 'supabase_client_provider.dart';
import 'user_profile_remote_datasource.dart';

class SupabaseUserProfileRemoteDataSource
    implements UserProfileRemoteDataSource {
  static const String _tableName = 'user_profiles';

  const SupabaseUserProfileRemoteDataSource({required this.clientProvider});

  final SupabaseClientProvider clientProvider;

  @override
  bool get isConfigured => clientProvider.isConfigured;

  @override
  Future<UserProfile?> getProfile(String userId) {
    return RemoteDatasourceGuard.run(() async {
      if (!isConfigured) return null;

      final dynamic data = await clientProvider.client
          .from(_tableName)
          .select()
          .eq('id', userId)
          .maybeSingle();

      if (data == null) return null;

      return _withTrustedPhoto(
        SupabaseUserProfileDto.fromMap(
          Map<String, dynamic>.from(data as Map),
        ).toEntity(),
      );
    });
  }

  @override
  Future<UserProfile> upsertProfile(UserProfile profile) {
    return RemoteDatasourceGuard.run(() async {
      if (!isConfigured) {
        throw const RemoteSyncException(
          'Supabase is not configured; cannot write to user_profiles',
        );
      }

      final dto = SupabaseUserProfileDto.fromEntity(profile);

      try {
        final dynamic data = await clientProvider.client
            .from(_tableName)
            .upsert(dto.toMap())
            .select()
            .single();

        return _withTrustedPhoto(
          SupabaseUserProfileDto.fromMap(
            Map<String, dynamic>.from(data as Map),
          ).toEntity(),
        );
      } on PostgrestException catch (e) {
        if (_isUsernameUniqueViolation(e)) {
          throw const RemoteSyncException(
            'That username is already taken. Please choose another.',
          );
        }
        rethrow;
      }
    });
  }

  @override
  Future<UserProfile> updateAvatarUrl(String userId, String? avatarUrl) {
    return RemoteDatasourceGuard.run(() async {
      if (!isConfigured) {
        throw const RemoteSyncException(
          'Supabase is not configured; cannot write to user_profiles',
        );
      }

      final dynamic data = await clientProvider.client
          .from(_tableName)
          .update(<String, dynamic>{'avatar_url': avatarUrl})
          .eq('id', userId)
          .select()
          .single();

      return _withTrustedPhoto(
        SupabaseUserProfileDto.fromMap(
          Map<String, dynamic>.from(data as Map),
        ).toEntity(),
      );
    });
  }

  /// Postgres raises SQLSTATE 23505 (unique_violation) when the chosen
  /// username collides with the `user_profiles_username_key` constraint.
  bool _isUsernameUniqueViolation(PostgrestException e) {
    if (e.code != '23505') {
      return false;
    }
    final String message = e.message.toLowerCase();
    return message.contains('username') ||
        message.contains('user_profiles_username_key');
  }

  @override
  Future<List<UserProfileSummary>> searchByUsername(
    String query, {
    int limit = 20,
  }) {
    return RemoteDatasourceGuard.run(() async {
      if (!isConfigured) return const <UserProfileSummary>[];

      final String trimmed = query.trim();
      if (trimmed.isEmpty) return const <UserProfileSummary>[];

      final dynamic data = await clientProvider.client
          .from(_tableName)
          .select('id, username, display_name, avatar_url')
          .ilike('username', '%${escapeLikePattern(trimmed)}%')
          .limit(limit);

      return (data as List<dynamic>)
          .map(
            (dynamic row) => _withTrustedSummaryPhoto(
              SupabaseUserProfileSummaryDto.fromMap(
                Map<String, dynamic>.from(row as Map),
              ).toEntity(),
            ),
          )
          .toList();
    });
  }

  /// [profile] without its photo link unless the link is the player's own
  /// file in the avatars bucket (see
  /// [SupabaseAvatarRemoteDataSource.isOwnPhotoUrl]).
  UserProfile _withTrustedPhoto(UserProfile profile) {
    final String? url = profile.avatarUrl;
    if (url == null || _isOwnPhoto(url, profile.id)) return profile;
    return profile.copyWith(clearAvatarUrl: true);
  }

  UserProfileSummary _withTrustedSummaryPhoto(UserProfileSummary summary) {
    final String? url = summary.avatarUrl;
    if (url == null || _isOwnPhoto(url, summary.id)) return summary;
    return UserProfileSummary(
      id: summary.id,
      username: summary.username,
      displayName: summary.displayName,
    );
  }

  bool _isOwnPhoto(String url, String userId) =>
      SupabaseAvatarRemoteDataSource.isOwnPhotoUrl(
        clientProvider.client,
        url,
        userId,
      );
}

/// [text] with the pattern characters of SQL `LIKE` escaped, so it matches
/// literally. Usernames may contain `_`, which `LIKE` reads as "any
/// character".
String escapeLikePattern(String text) {
  return text.replaceAllMapped(
    RegExp(r'[\\%_]'),
    (Match match) => '\\${match[0]}',
  );
}
