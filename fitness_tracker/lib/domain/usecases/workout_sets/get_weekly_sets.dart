import 'package:dartz/dartz.dart';

import '../../../core/errors/failures.dart';
import '../../../core/time/clock.dart';
import '../../../core/time/system_clock.dart';
import '../../../core/utils/calendar_day.dart';
import '../../entities/workout_set.dart';
import '../../repositories/workout_set_repository.dart';
import '../../services/authenticated_data_source_preference_resolver.dart';

class GetWeeklySets {
  final WorkoutSetRepository repository;
  final AuthenticatedDataSourcePreferenceResolver sourcePreferenceResolver;
  final Clock _clock;

  const GetWeeklySets(
    this.repository, {
    required this.sourcePreferenceResolver,
    Clock clock = const SystemClock(),
  }) : _clock = clock;

  /// This week's sets: Monday 00:00 through the end of today (inclusive), so
  /// a set dated later today — e.g. synced from a device whose clock runs
  /// ahead — is not dropped.
  Future<Either<Failure, List<WorkoutSet>>> call() async {
    final now = _clock.now();
    final weekStart = now.subtract(Duration(days: now.weekday - 1));
    final startDate = DateTime(weekStart.year, weekStart.month, weekStart.day);
    final endDate = CalendarDay.endOfDay(now);
    final sourcePreference = await sourcePreferenceResolver
        .resolveReadPreference();

    return repository.getSetsByDateRange(
      startDate,
      endDate,
      sourcePreference: sourcePreference,
    );
  }
}
