import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

import '../../domain/services/photo_picker.dart';

/// [PhotoPicker] on the system photo picker and camera app. Android needs
/// no permission for either: the picker and the camera run as other apps.
class ImagePickerPhotoPicker implements PhotoPicker {
  ImagePickerPhotoPicker({ImagePicker? picker})
    : _picker = picker ?? ImagePicker();

  /// Profile photos are shown at most 100 dp wide; 512 px stays sharp on a
  /// 3.5x screen and keeps the upload around 50 KB.
  static const double maxSidePx = 512;
  static const int jpegQuality = 85;

  final ImagePicker _picker;

  @override
  Future<Uint8List?> pickFromGallery() => _pick(ImageSource.gallery);

  @override
  Future<Uint8List?> takePhoto() => _pick(ImageSource.camera);

  Future<Uint8List?> _pick(ImageSource source) async {
    final XFile? file = await _picker.pickImage(
      source: source,
      maxWidth: maxSidePx,
      maxHeight: maxSidePx,
      imageQuality: jpegQuality,
    );
    return file?.readAsBytes();
  }
}
