import 'package:flutter/material.dart';

import '../game_strings.dart';

enum PhotoSheetAction { gallery, camera, remove }

/// Where to get a new profile photo, or remove the current one.
Future<PhotoSheetAction?> showPhotoSourceSheet(
  BuildContext context, {
  required bool hasPhoto,
}) {
  return showModalBottomSheet<PhotoSheetAction>(
    context: context,
    builder: (BuildContext sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text(GameStrings.photoFromGallery),
            onTap: () =>
                Navigator.of(sheetContext).pop(PhotoSheetAction.gallery),
          ),
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text(GameStrings.photoFromCamera),
            onTap: () =>
                Navigator.of(sheetContext).pop(PhotoSheetAction.camera),
          ),
          if (hasPhoto)
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text(GameStrings.removePhoto),
              onTap: () =>
                  Navigator.of(sheetContext).pop(PhotoSheetAction.remove),
            ),
        ],
      ),
    ),
  );
}
