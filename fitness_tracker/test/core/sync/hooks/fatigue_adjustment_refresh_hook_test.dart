import 'package:dartz/dartz.dart';
import 'package:fitness_tracker/core/errors/failures.dart';
import 'package:fitness_tracker/core/sync/hooks/fatigue_adjustment_refresh_hook.dart';
import 'package:fitness_tracker/core/sync/post_sync_hook.dart';
import 'package:fitness_tracker/core/enums/sync_trigger.dart';
import 'package:fitness_tracker/domain/entities/fatigue_adjustment.dart';
import 'package:fitness_tracker/domain/repositories/fatigue_adjustment_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _Repo extends Mock implements FatigueAdjustmentRepository {}

void main() {
  test('refreshes the phone copy for the synced user, every sync', () async {
    final _Repo repo = _Repo();
    when(
      () => repo.fetch('u1'),
    ).thenAnswer((_) async => const Right(<FatigueAdjustment>[]));
    final FatigueAdjustmentRefreshHook hook = FatigueAdjustmentRefreshHook(
      repository: repo,
    );

    expect(hook.triggeringFeatures, isEmpty);
    await hook.run(
      const PostSyncContext(
        userId: 'u1',
        pulledFeatures: <String>{},
        trigger: SyncTrigger.appResume,
      ),
    );
    verify(() => repo.fetch('u1')).called(1);
  });

  test('a failed refresh does not throw', () async {
    final _Repo repo = _Repo();
    when(
      () => repo.fetch('u1'),
    ).thenAnswer((_) async => const Left(ServerFailure('down')));
    await FatigueAdjustmentRefreshHook(repository: repo).run(
      const PostSyncContext(
        userId: 'u1',
        pulledFeatures: <String>{},
        trigger: SyncTrigger.appResume,
      ),
    );
  });
}
