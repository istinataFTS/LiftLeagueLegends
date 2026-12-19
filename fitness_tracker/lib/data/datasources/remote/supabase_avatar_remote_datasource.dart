import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart' show FileOptions;

import '../../../core/errors/sync_exceptions.dart';
import 'avatar_remote_datasource.dart';
import 'remote_datasource_guard.dart';
import 'supabase_client_provider.dart';

class SupabaseAvatarRemoteDataSource implements AvatarRemoteDataSource {
  static const String bucket = 'avatars';

  const SupabaseAvatarRemoteDataSource({required this.clientProvider});

  final SupabaseClientProvider clientProvider;

  /// The storage policies only let a user write inside their own folder.
  static String pathFor(String userId) => '$userId/avatar.jpg';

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
