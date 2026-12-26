import 'package:fitness_tracker/core/sync/hooks/fatigue_adjustment_refresh_hook.dart';
import 'package:fitness_tracker/core/sync/post_sync_hook.dart';
import 'package:fitness_tracker/domain/usecases/fatigue/get_muscle_fatigue.dart';
import 'package:fitness_tracker/domain/usecases/muscle_stimulus/get_muscle_visual_data.dart';
import 'package:fitness_tracker/features/home/application/fatigue_adjustment_cubit.dart';
import 'package:fitness_tracker/injection/injection_container.dart' as di;
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() => di.init());
  tearDown(di.resetDependencies);

  test('the figure the app builds reads the fatigue report', () {
    expect(
      di.sl<GetMuscleVisualData>().getMuscleFatigue,
      same(di.sl<GetMuscleFatigue>()),
    );
  });

  test('the Adjust sheet gets a cubit of its own each time it opens', () {
    final FatigueAdjustmentCubit first = di.sl<FatigueAdjustmentCubit>();
    final FatigueAdjustmentCubit second = di.sl<FatigueAdjustmentCubit>();
    addTearDown(first.close);
    addTearDown(second.close);
    expect(second, isNot(same(first)));
  });

  test('every sync ends by refreshing the fatigue adjustments', () {
    expect(
      di.sl<List<PostSyncHook>>().last,
      isA<FatigueAdjustmentRefreshHook>(),
    );
  });
}
