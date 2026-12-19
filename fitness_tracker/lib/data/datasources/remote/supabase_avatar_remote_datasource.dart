import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart'
    show FileOptions, SupabaseClient;

import '../../../core/errors/sync_exceptions.dart';
import 'avatar_remote_datasource.dart';
import 'remote_datasource_guard.dart';
import 'supabase_client_provider.dart';

class SupabaseAvatarRemoteDataSource implements AvatarRemoteDataSource {
  static const String bucket = 'avatars';

  const SupabaseAvatarRemoteDataSource({required this.clientProvider});

  final SupabaseClientProvider clientProvider;

  /// The one file the storage policies let a user write.
  static String pathFor(String userId) => '$userId/avatar.jpg';

  /// Whether [url] is [userId]'s own photo in [client]'s avatars bucket,
  /// with any query (uploads add `?v=`). A player can write any address
  /// into their profile's photo link; a phone that showed it would fetch it
  /// from wherever it points and tell that server who looked.
  static bool isOwnPhotoUrl(SupabaseClient client, String url, String userId) {
    final Uri expected = Uri.parse(
      client.storage.from(bucket).getPublicUrl(pathFor(userId)),
    );
    final Uri? actual = Uri.tryParse(url);
    return actual != null &&
        actual.scheme == expected.scheme &&
        actual.userInfo.isEmpty &&
        actual.host == expected.host &&
        actual.port == expected.port &&
        actual.path == expected.path &&
        actual.fragment.isEmpty;
  }

  @override
  bool get isConfigured => clientProvider.isConfigured;

  @override
  Future<String> upload(String userId, Uint8List jpegBytes) {
    return RemoteDatasourceGuard.run(() async {
      _requireConfigured();
      final storage = clientProvider.client.storage.from(bucket);
      await storage.uploadBinary(
        pathFor(userId),
        jpegBytes,
        fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: true),
      );
      return storage.getPublicUrl(pathFor(userId));
    });
  }

  @override
  Future<void> remove(String userId) {
    return RemoteDatasourceGuard.run(() async {
      _requireConfigured();
      await clientProvider.client.storage.from(bucket).remove(<String>[
        pathFor(userId),
      ]);
    });
  }

  void _requireConfigured() {
    if (!isConfigured) {
      throw const RemoteSyncException(
        'Supabase is not configured; cannot change the profile photo',
      );
    }
  }
}
