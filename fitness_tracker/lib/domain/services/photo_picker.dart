import 'dart:typed_data';

/// Lets the user pick a profile photo. Each call returns a JPEG no larger
/// than 512 × 512 px, or null when the user cancels.
abstract class PhotoPicker {
  Future<Uint8List?> pickFromGallery();

  Future<Uint8List?> takePhoto();
}
