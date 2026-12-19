import 'package:dartz/dartz.dart';

import '../../core/errors/failures.dart';
import '../entities/personal_record.dart';

/// Another player's personal records, as of their last sync. Only their best
/// set per exercise leaves the server; the sets themselves stay private.
abstract class PlayerRecordsRepository {
  Future<Either<Failure, List<PersonalRecord>>> fetchFor(String userId);
}
