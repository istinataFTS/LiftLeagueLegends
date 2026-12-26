import 'package:get_it/get_it.dart';

import '../../core/sync/remote_sync_runtime_policy.dart';
import '../../data/datasources/remote/fatigue_adjustment_remote_datasource.dart';
import '../../data/datasources/remote/noop_fatigue_adjustment_remote_datasource.dart';
import '../../data/datasources/remote/supabase_fatigue_adjustment_remote_datasource.dart';
import '../../data/repositories/fatigue_adjustment_repository_impl.dart';
import '../../domain/repositories/fatigue_adjustment_repository.dart';
import '../../domain/usecases/fatigue/get_muscle_fatigue.dart';
import '../../features/home/application/fatigue_adjustment_cubit.dart';

/// The fatigue model: adjustments (server + phone copy), the report the Home
/// figure reads, and the Adjust sheet's cubit. Needs the core, workout,
/// exercise and muscle stimulus modules first.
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
  sl.registerFactory<FatigueAdjustmentCubit>(
    () => FatigueAdjustmentCubit(
      sessionRepository: sl(),
      repository: sl(),
      getMuscleFatigue: sl(),
    ),
  );
}
