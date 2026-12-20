import 'package:get_it/get_it.dart';

import '../../core/sync/remote_sync_runtime_policy.dart';
import '../../data/datasources/remote/avatar_remote_datasource.dart';
import '../../data/datasources/remote/body_weight_remote_datasource.dart';
import '../../data/datasources/remote/noop_avatar_remote_datasource.dart';
import '../../data/datasources/remote/noop_body_weight_remote_datasource.dart';
import '../../data/datasources/remote/noop_player_records_remote_datasource.dart';
import '../../data/datasources/remote/player_records_remote_datasource.dart';
import '../../data/datasources/remote/supabase_avatar_remote_datasource.dart';
import '../../data/datasources/remote/supabase_body_weight_remote_datasource.dart';
import '../../data/datasources/remote/supabase_player_records_remote_datasource.dart';
import '../../data/repositories/avatar_repository_impl.dart';
import '../../data/repositories/body_weight_repository_impl.dart';
import '../../data/repositories/player_records_repository_impl.dart';
import '../../data/services/image_picker_photo_picker.dart';
import '../../domain/repositories/avatar_repository.dart';
import '../../domain/repositories/body_weight_repository.dart';
import '../../domain/repositories/player_records_repository.dart';
import '../../domain/services/photo_picker.dart';
import '../../features/game/application/body_weight_cubit.dart';
import '../../features/game/application/career_cubit.dart';
import '../../features/game/application/player_career_cubit.dart';
import '../../features/game/application/player_search_cubit.dart';

/// The Game side: body weight, Career, player search and other players'
/// Careers. Needs the profile, workout and core modules first.
void registerGameModule(GetIt sl) {
  final bool remote = sl<RemoteSyncRuntimePolicy>().isRemoteSyncConfigured;

  sl.registerLazySingleton<BodyWeightRemoteDataSource>(
    () => remote
        ? SupabaseBodyWeightRemoteDataSource(clientProvider: sl())
        : const NoopBodyWeightRemoteDataSource(),
  );
  sl.registerLazySingleton<PlayerRecordsRemoteDataSource>(
    () => remote
        ? SupabasePlayerRecordsRemoteDataSource(clientProvider: sl())
        : const NoopPlayerRecordsRemoteDataSource(),
  );
  sl.registerLazySingleton<AvatarRemoteDataSource>(
    () => remote
        ? SupabaseAvatarRemoteDataSource(clientProvider: sl())
        : const NoopAvatarRemoteDataSource(),
  );

  sl.registerLazySingleton<BodyWeightRepository>(
    () =>
        BodyWeightRepositoryImpl(remoteDataSource: sl(), localDataSource: sl()),
  );
  sl.registerLazySingleton<PlayerRecordsRepository>(
    () => PlayerRecordsRepositoryImpl(remoteDataSource: sl()),
  );
  sl.registerLazySingleton<AvatarRepository>(
    () => AvatarRepositoryImpl(remoteDataSource: sl(), clock: sl()),
  );
  sl.registerLazySingleton<PhotoPicker>(ImagePickerPhotoPicker.new);

  sl.registerFactory<BodyWeightCubit>(
    () =>
        BodyWeightCubit(sessionRepository: sl(), repository: sl(), clock: sl()),
  );
  sl.registerFactory<CareerCubit>(
    () => CareerCubit(
      sessionRepository: sl(),
      userProfileRepository: sl(),
      avatarRepository: sl(),
      photoPicker: sl(),
      getPersonalRecords: sl(),
    ),
  );
  sl.registerFactory<PlayerSearchCubit>(
    () =>
        PlayerSearchCubit(sessionRepository: sl(), userProfileRepository: sl()),
  );
  sl.registerFactory<PlayerCareerCubit>(
    () => PlayerCareerCubit(
      userProfileRepository: sl(),
      bodyWeightRepository: sl(),
      playerRecordsRepository: sl(),
      getPersonalRecords: sl(),
    ),
  );
}
