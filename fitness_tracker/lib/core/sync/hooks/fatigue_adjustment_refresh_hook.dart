import '../../../domain/repositories/fatigue_adjustment_repository.dart';
import '../../logging/app_logger.dart';
import '../post_sync_hook.dart';

/// Brings the phone copy of the player's fatigue adjustments up to date
/// after every sync, so one made on another phone shows on this figure.
class FatigueAdjustmentRefreshHook implements PostSyncHook {
  const FatigueAdjustmentRefreshHook({required this.repository});

  final FatigueAdjustmentRepository repository;

  @override
  String get name => 'fatigue_adjustment_refresh';

  @override
  Set<String> get triggeringFeatures => const <String>{};

  @override
  Future<void> run(PostSyncContext context) async {
    final result = await repository.fetch(context.userId);
    result.fold(
      (failure) => AppLogger.warning(
        'Post-sync fatigue adjustment refresh failed: ${failure.message}',
        category: 'sync',
      ),
      (_) {},
    );
  }
}
