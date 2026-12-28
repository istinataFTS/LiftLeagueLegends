import 'package:dartz/dartz.dart';

import '../../core/errors/failures.dart';
import '../entities/fatigue_adjustment.dart';

abstract class FatigueAdjustmentRepository {
  /// The phone copy for [userId]; empty when there is none or it belongs
  /// to someone else. Never touches the network.
  Future<Either<Failure, List<FatigueAdjustment>>> getCached(String userId);

  /// The last 180 days from the server, kept on the phone.
  Future<Either<Failure, List<FatigueAdjustment>>> fetch(String userId);

  /// Saves one adjustment (needs a connection) and keeps it on the phone.
  Future<Either<Failure, FatigueAdjustment>> add(
    String userId, {
    required String muscle,
    required int deltaPoints,
  });
}
