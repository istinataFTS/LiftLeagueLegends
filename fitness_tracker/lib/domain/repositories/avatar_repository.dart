import 'dart:typed_data';

import 'package:dartz/dartz.dart';

import '../../core/errors/failures.dart';

/// The signed-in user's profile photo in server storage.
abstract class AvatarRepository {
  /// Stores [jpegBytes] as [userId]'s photo and returns its public link.
  /// The link changes on every upload so phones fetch the new picture.
  Future<Either<Failure, String>> upload(String userId, Uint8List jpegBytes);

  /// Deletes [userId]'s stored photo.
  Future<Either<Failure, void>> remove(String userId);
}
