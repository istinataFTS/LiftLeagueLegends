import 'package:get_it/get_it.dart';

import '../../core/sync/remote_sync_runtime_policy.dart';
import '../../data/datasources/remote/fatigue_adjustment_remote_datasource.dart';
import '../../data/datasources/remote/noop_fatigue_adjustment_remote_datasource.dart';
import '../../data/datasources/remote/supabase_fatigue_adjustment_remote_datasource.dart';
import '../../data/repositories/fatigue_adjustment_repository_impl.dart';
import '../../domain/repositories/fatigue_adjustment_repository.dart';
import '../../domain/usecases/fatigue/get_muscle_fatigue.dart';

/// The fatigue model: adjustments (server + phone copy) and the report the
/// Home figure reads. Needs the core, workout, exercise and muscle
/// stimulus modules first.
void registerFatigueModule(GetIt sl) {
  final bool remote = sl<RemoteSyncRuntimePolicy>().isRemoteSyncConfigured;

  sl.registerLazySingleton<FatigueAdjustmentRemoteDataSource>(
    () => remote
        ? SupabaseFatigueAdjustmentRemoteDataSource(clientProvider: sl())
        : const NoopFatigueAdjustmentRemoteDataSource(),
  );
  sl.registerLazySingleton<FatigueAdjustmentRepository>(
    () => FatigueAdjustmentRepositoryImpl(
      remoteDataSource: sl(),
      localDataSource: sl(),
      clock: sl(),
    ),
  );
  sl.registerLazySingleton<GetMuscleFatigue>(
    () => GetMuscleFatigue(
      workoutSetRepository: sl(),
      exerciseRepository: sl(),
      muscleFactorRepository: sl(),
      adjustmentRepository: sl(),
      appSessionRepository: sl(),
      clock: sl(),
    ),
  );
}
