import 'dart:typed_data';

import 'avatar_remote_datasource.dart';

class NoopAvatarRemoteDataSource implements AvatarRemoteDataSource {
  const NoopAvatarRemoteDataSource();

  @override
  bool get isConfigured => false;

  @override
  Future<String> upload(String userId, Uint8List jpegBytes) {
    throw UnsupportedError('NoopAvatarRemoteDataSource does not upload.');
  }

  @override
  Future<void> remove(String userId) {
    throw UnsupportedError('NoopAvatarRemoteDataSource does not remove.');
  }
}
