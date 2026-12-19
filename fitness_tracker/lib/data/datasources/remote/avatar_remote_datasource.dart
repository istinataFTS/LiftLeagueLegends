import 'dart:typed_data';

abstract class AvatarRemoteDataSource {
  bool get isConfigured;

  /// Stores the photo at `<userId>/avatar.jpg` in the `avatars` bucket,
  /// replacing any earlier one, and returns its public link.
  Future<String> upload(String userId, Uint8List jpegBytes);

  Future<void> remove(String userId);
}
