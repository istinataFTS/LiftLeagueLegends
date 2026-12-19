import 'package:dartz/dartz.dart';

import '../../core/errors/failures.dart';
import '../entities/body_weight.dart';

/// The player's body weight: kept on the server, with a phone copy of the
/// signed-in user's own so the Game side's weight check works offline.
abstract class BodyWeightRepository {
  /// The phone copy for [userId]; null when there is none or it belongs to
  /// someone else. Never touches the network.
  Future<Either<Failure, BodyWeight?>> getCached(String userId);

  /// [userId]'s own weight from the server (kept on the phone), or null when
  /// they have never set one.
  Future<Either<Failure, BodyWeight?>> fetch(String userId);

  /// Saves the signed-in user's weight and when it was weighed. Needs a
  /// connection. [BodyWeight.isVisible] is not sent: a first weight starts
  /// shown, and a saved one keeps its setting (change it with [setVisible]).
  /// The result carries the setting the server has.
  Future<Either<Failure, BodyWeight>> save(String userId, BodyWeight weight);

  /// Shows or hides the signed-in user's weight from other players.
  Future<Either<Failure, BodyWeight>> setVisible(String userId, bool isVisible);

  /// Another player's weight, or null when they hide it.
  Future<Either<Failure, double?>> fetchVisibleKgFor(String userId);
}
